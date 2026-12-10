// ════════════════════════════════════════════════════════════════════════════
// rain.js — rain on the glass behind the app's cards: Rainglass's shader
// (rain.fs, a WebGL2 port of Resources/Rainglass/rain.frag) drawn over the
// picked picture, on one full-screen canvas.
//
//   var rg = AppRain(canvas, onGlass);   // null if the phone has no WebGL2
//   rg.set({ wall: "cove", active: true });
//
// `wall` is one of the pictures in walls/. It is fetched, uploaded as a
// mipmapped texture, and changes fade across (1.4 s). Until the first picture
// is in, and whenever the glass is not drawing, onGlass(false) says so and the
// page shows its plain CSS picture instead — the same file, so nothing jumps.
//
// One setting only, on or off, with Rainglass's own defaults: rain .55, fog
// .5, wind .1, the rain outside .5, gloom .25, drops 1.05, drift on, no
// lightning. Off dries the glass the way Rainglass does; once it is dry the
// loop stops and the canvas fades out, so a phone with the rain off spends
// nothing on it. A hidden page draws nothing (requestAnimationFrame stops),
// and it runs at about 30 frames a second, which rain does not need more of.
// ════════════════════════════════════════════════════════════════════════════
(function () {
  "use strict";

  var VS = "#version 300 es\nvoid main() {\n  vec2 p = vec2(float((gl_VertexID << 1) & 2), float(gl_VertexID & 2));\n  gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);\n}\n";

  window.AppRain = function (canvas, onGlass) {
    var gl = canvas.getContext("webgl2", { alpha: false, premultipliedAlpha: false, antialias: false, powerPreference: "low-power" });
    if (!gl) return null;

    var prog = null, U = {};
    var reduce = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    var pics = {}, want = null, wall = null, stopped = false;
    var A, B, mix = 0, mixing = false;
    var target = { size: 1.05, rain: 0.55, fog: 0.5, speed: 1.0, wind: 0.1, outside: 0.5, gloom: 0.25 };
    var active = true, live = { rain: target.rain, fog: target.fog, outside: target.outside, gloom: target.gloom, wind: target.wind };
    var sim = 37, driftT = 0, raf = 0, last = 0, glassShown = false;

    function show(ok) {
      if (ok === glassShown) return;
      glassShown = ok;
      if (onGlass) onGlass(ok);
    }

    function compile(type, src) {
      var sh = gl.createShader(type);
      gl.shaderSource(sh, src);
      gl.compileShader(sh);
      if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(sh));
      return sh;
    }

    function slot() {
      var tex = gl.createTexture();
      gl.bindTexture(gl.TEXTURE_2D, tex);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
      return { tex: tex, w: 1, h: 1 };
    }
    function upload(s, src) {
      gl.bindTexture(gl.TEXTURE_2D, s.tex);
      gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, src);
      gl.generateMipmap(gl.TEXTURE_2D);
      s.w = src.width; s.h = src.height;
    }
    function lod(s) { return Math.max(0, Math.log2(s.h / Math.max(1, canvas.height))); }
    function bind() {
      if (!prog) return;
      gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, A.tex);
      gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, B.tex);
      gl.uniform2f(U.uSizeA, A.w, A.h); gl.uniform2f(U.uSizeB, B.w, B.h);
      gl.uniform1f(U.uLodA, lod(A)); gl.uniform1f(U.uLodB, lod(B));
    }

    // ── the pictures ──
    function load(n) {
      if (pics[n]) return pics[n];
      var p = pics[n] = { c: null, failed: false };
      fetch("walls/" + n + ".jpg")
        .then(function (r) { if (!r.ok) throw new Error("HTTP " + r.status); return r.blob(); })
        .then(function (b) { return createImageBitmap(b); })
        .then(function (bm) {
          var c = document.createElement("canvas");
          c.width = bm.width; c.height = bm.height;
          c.getContext("2d").drawImage(bm, 0, 0);
          if (bm.close) bm.close();
          p.c = c;
          if (want === n && !stopped) setWall(n);
        })
        .catch(function () { p.failed = true; if (want === n) show(false); });
      return p;
    }
    function setWall(n) {
      want = n;
      if (!prog) return;
      if (n === wall) { wake(); return; }
      var p = pics[n];
      if (!p || !p.c) { if (load(n).failed) show(false); return; }
      // First picture, or the glass is dry and hidden: no fade, just swap.
      if (!wall || dry()) { upload(A, p.c); wall = n; mix = 0; mixing = false; bind(); draw(); wake(); return; }
      if (mixing) { var t = A; A = B; B = t; mixing = false; mix = 0; }
      upload(B, p.c); wall = n; mix = 0; mixing = true; bind();
      wake();
    }

    // ── the loop ──
    function chase(cur, to, dt, tau) { return cur + (to - cur) * (1 - Math.exp(-dt / tau)); }
    function resize() {
      var dpr = Math.min(window.devicePixelRatio || 1, 2);
      var w = Math.max(2, Math.round(canvas.clientWidth * dpr)), h = Math.max(2, Math.round(canvas.clientHeight * dpr));
      if (w !== canvas.width || h !== canvas.height) { canvas.width = w; canvas.height = h; gl.viewport(0, 0, w, h); bind(); }
    }
    function draw() {
      if (!prog || !wall) return;
      gl.uniform2f(U.uRes, canvas.width, canvas.height);
      gl.uniform1f(U.uTime, sim);
      gl.uniform1f(U.uRain, live.rain); gl.uniform1f(U.uFog, live.fog);
      gl.uniform1f(U.uSize, target.size); gl.uniform1f(U.uWind, live.wind);
      gl.uniform1f(U.uOutside, live.outside); gl.uniform1f(U.uGloom, live.gloom);
      gl.uniform1f(U.uFlash, 0); gl.uniform1f(U.uMix, mix);
      // Drift: the view through the glass wanders on its own, 20 s a swing.
      var w = 2 * Math.PI / 20, amt = 0.009;
      gl.uniform2f(U.uShift, amt * 0.85 * Math.sin(w * driftT) * canvas.height / canvas.width, -amt * 0.6 * Math.sin(w * driftT / 0.67));
      gl.uniform1f(U.uDepth, 0.35);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    }
    function step(dt) {
      var k = active ? 1 : 0;
      live.rain = chase(live.rain, target.rain * k, dt, active ? 2.0 : 3.2);
      live.fog = chase(live.fog, target.fog * k, dt, active ? 3.5 : 5.0);
      live.outside = chase(live.outside, target.outside * k, dt, 1.5);
      live.gloom = chase(live.gloom, target.gloom * k, dt, 2.5);
      live.wind = chase(live.wind, target.wind, dt, 0.6);
      if (mixing) {
        mix = Math.min(1, mix + dt / 1.4);
        if (mix >= 1) { var t = A; A = B; B = t; mix = 0; mixing = false; bind(); }
      }
      sim += dt * target.speed;
      driftT += dt;
    }
    function dry() { return !active && live.rain < 0.004 && live.fog < 0.004 && live.outside < 0.004 && !mixing; }
    function frame(now) {
      raf = 0;
      if (stopped) return;
      var dt = Math.min(0.1, (now - last) / 1000);
      if (dt < 0.03) { raf = requestAnimationFrame(frame); return; }
      last = now;
      step(dt);
      draw();
      // Dry glass is just the picture: hand back to the CSS one and rest.
      if (dry()) { show(false); return; }
      raf = requestAnimationFrame(frame);
    }
    function wake() {
      if (stopped || !wall) return;
      if (reduce) {
        // One still frame of wet (or dry) glass, no animation.
        for (var i = 0; i < 60; i++) step(0.1);
        mix = 0; mixing = false; bind();
        draw();
        show(active);
        return;
      }
      if (dry()) { show(false); return; }
      show(true);
      if (!raf) { last = performance.now(); raf = requestAnimationFrame(frame); }
    }

    // ── start: the shader is a file of its own ──
    A = slot(); B = slot();
    var ready = fetch("rain.fs")
      .then(function (r) { if (!r.ok) throw new Error("HTTP " + r.status); return r.text(); })
      .then(function (fs) {
        var p = gl.createProgram();
        gl.attachShader(p, compile(gl.VERTEX_SHADER, VS));
        gl.attachShader(p, compile(gl.FRAGMENT_SHADER, fs));
        gl.linkProgram(p);
        if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
        gl.useProgram(p);
        gl.bindVertexArray(gl.createVertexArray());
        ["uTexA", "uTexB", "uSizeA", "uSizeB", "uLodA", "uLodB", "uMix", "uRes", "uTime", "uRain", "uFog", "uSize",
          "uWind", "uOutside", "uGloom", "uFlash", "uShift", "uDepth"].forEach(function (n) { U[n] = gl.getUniformLocation(p, n); });
        gl.uniform1i(U.uTexA, 0);
        gl.uniform1i(U.uTexB, 1);
        prog = p;
        resize();
        if (want) setWall(want);
      })
      .catch(function (e) { stopped = true; show(false); if (window.console) console.warn("rain:", e); });

    if (window.ResizeObserver) new ResizeObserver(function () { if (prog) { resize(); draw(); } }).observe(canvas);
    canvas.addEventListener("webglcontextlost", function (e) { e.preventDefault(); stopped = true; show(false); });

    var preload = 0;
    return {
      ready: ready,
      set: function (o) {
        if (stopped) return;
        active = !!o.active;
        setWall(o.wall);
        if (!pics[o.wall]) load(o.wall);
        // The other pictures, once this one is in, so a pick fades at once.
        if (!preload) preload = setTimeout(function () { ["cove", "autumn", "jungle"].forEach(load); }, 4000);
        wake();
      }
    };
  };
})();
