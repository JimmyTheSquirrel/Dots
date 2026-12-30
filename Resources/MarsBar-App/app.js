// ════════════════════════════════════════════════════════════════════════════
// app.js — Kit-Kat's MarsBar app: five tabs (Home, Lights, Shopping, Eclipse,
// Requests) and Settings, the "Night garden" design. Served on her own
// tailnet node, marsbar:1111 (Modules/Server/marsbar.nix), by the same server
// as rock's app (Resources/Asgard-App/asgard-app.py), and every stream goes
// down one connection through its mux.js.
//
// What draws what:
//   Home, Lights, Settings, the top bar         this file
//   the lights' switches, swatches and sliders  lights.js (shared, unchanged):
//                                               this file writes the markup
//                                               with its data-ha-* contract and
//                                               lights.js owns their state
//   Shopping                                    shopping.js (shared)
//   Eclipse                                     eclipse.js + net.js, read-only
//                                               (shared)
//   Requests                                    requests.js (shared)
//
// ⚠ The Lights tab is the SAME set of controls as rock's House tab
// (Resources/Asgard-App/app.js → buildHouse), against the same contract.
// Add a control to one and add it to the other, or the two drift.
//
// Home shows the lights she picks (Edit, or Settings → Lights on Home), kept
// on this phone; config.json says which to start with. Every light is always
// on the Lights tab.
//
// Settings live in localStorage ("marsbar-app"), per phone; index.html reads
// the look from there before the first paint.
// ════════════════════════════════════════════════════════════════════════════
(function () {
  "use strict";
  var D = window.Dash;
  if (!D) return;
  var esc = D.esc, root = document.documentElement;
  function $(id) { return document.getElementById(id); }
  function q(sel) { return document.querySelector(sel); }
  function each(sel, fn, el) { Array.prototype.forEach.call((el || document).querySelectorAll(sel), fn); }

  // ── her settings, per phone ────────────────────────────────────────────────
  var KEY = "marsbar-app";
  var DEF = { theme: "lavender", font: "plain", text: "m", clock: "12", bfly: true, ff: true, sway: true, vine: true, vineStyle: "classic", glass: 0.55, home: null, photo: false, tint: "lavender", photoPos: 50, photoDim: 0, col: "", own: null, look: null };
  var P = (function () {
    var s = {}, o = {};
    try { s = JSON.parse(localStorage.getItem(KEY) || "{}") || {}; } catch (e) { s = {}; }
    Object.keys(DEF).forEach(function (k) { o[k] = s[k] !== undefined ? s[k] : DEF[k]; });
    return o;
  })();
  function save() { try { localStorage.setItem(KEY, JSON.stringify(P)); } catch (e) { /* private window */ } }

  // Her gardens (a drawn sky, garden/sky-<k>.svg), then the pictures (`wall`: a
  // file of rock's walls/; `pos` is where the Settings tile crops it). Each is
  // also a .g-<k> block in app.css, and a frame- and bloom-<k>.svg in garden/.
  // a, b, c are the three dots on its tile.
  var THEMES = [
    { k: "lavender", name: "Lavender", a: "#ca99f5", b: "#8fd6b0", c: "#f4b8f2", base: "#121014" },
    { k: "cherry", name: "Cherry blossom", a: "#ffa6c9", b: "#b5e6a0", c: "#f5bfb8", base: "#141012" },
    { k: "cotton", name: "Cotton candy", a: "#ffadd2", b: "#9fd0ff", c: "#f5bbb8", base: "#131014" },
    { k: "lagoon", name: "Lagoon", a: "#7ee0e6", b: "#c8a8ff", c: "#b8d3f5", base: "#101414" },
    { k: "moon", name: "Moonlight", a: "#b9d4ff", b: "#d8b8ff", c: "#bfb8f5", base: "#101214" },
    { k: "aurora", name: "Aurora", wall: "aurora", pos: "50% 45%", a: "#8fe6c0", b: "#c3dc8c", c: "#f5c6a0", base: "#101412" },
    { k: "meadow", name: "Meadow", wall: "lavender", pos: "50% 62%", a: "#cdb8f5", b: "#a9d6c0", c: "#f5c7a0", base: "#111014" },
    { k: "sunset", name: "Sunset", wall: "sunset", pos: "50% 55%", a: "#ffab99", b: "#8fd6cf", c: "#f7c98f", base: "#141010" },
    { k: "starry", name: "Starry", wall: "starry", pos: "50% 45%", a: "#a9cdf2", b: "#c6bdf2", c: "#f3cdb5", base: "#101114" },
    { k: "jellyfish", name: "Jellyfish", wall: "jellyfish", pos: "50% 18%", a: "#ffb3cb", b: "#b5bdf7", c: "#f5d094", base: "#141012" },
    { k: "snow", name: "Snow", wall: "snow", pos: "50% 45%", a: "#f6c0b0", b: "#b4c6ee", c: "#dcb9e0", base: "#141110" },
    { k: "clouds", name: "Clouds", wall: "clouds", pos: "50% 62%", a: "#a3d3f7", b: "#a9d69c", c: "#f7bfa6", base: "#101214" }
  ];
  var FONTS = [
    { k: "plain", name: "Plain", sub: "the same font as the rest, in bold" },
    { k: "round", name: "Rounded", sub: "soft and friendly" },
    { k: "serif", name: "Serif", sub: "like a cookbook" },
    { k: "script", name: "Handwritten", sub: "the cursive one" }
  ];
  // Her text size: the root's font size in app.css (html[data-text]), so
  // everything on every tab grows with it, not the words alone.
  var SIZES = [["s", "Small"], ["m", "Normal"], ["l", "Large"], ["xl", "Largest"]];
  function textSize() { return SIZES.some(function (s) { return s[0] === P.text; }) ? P.text : "m"; }
  // The vine: the first is each theme's garden/frame-<theme>.svg, the rest are
  // drawn by vines.py (garden/vine-<style>-<theme>.svg). "None" is P.vine off.
  var VINES = [["classic", "Classic"], ["wisteria", "Wisteria"], ["roses", "Roses"], ["moonflower", "Moonflower"], ["blossom", "Blossom"], ["bells", "Bells"]];
  function vineStyle() { return VINES.some(function (v) { return v[0] === P.vineStyle; }) ? P.vineStyle : "classic"; }
  function vineUrl(style) { return art(look(), style === "classic" ? "frame" : "vine-" + style); }
  function named(k) { return THEMES.filter(function (t) { return t.k === k; })[0] || THEMES[0]; }
  // The theme behind it all. Her photo borrows the nearest one's.
  function theme() { return named(photoOn() ? P.tint : P.theme); }

  // ── colours ───────────────────────────────────────────────────────────────
  // P.col: "" follows the background, a theme's name wears that theme's, a name
  // from COLOURS wears those, and "own" is P.own, three she took from a picture.
  // Of the three, a is the main one (and the flowers), b the leaves, c the
  // second. Themes have their pictures drawn; for the rest the Lavender ones are
  // recoloured here (tinted()).
  var COLOURS = [
    { k: "redrose", name: "Red roses", a: "#e8485f", b: "#7cc48a", c: "#f7a3a0" },
    { k: "coral", name: "Coral reef", a: "#ff8f7a", b: "#63d0d6", c: "#ffc7a0" },
    { k: "autumn", name: "Autumn", a: "#ee9150", b: "#c9a94e", c: "#f2c04b" },
    { k: "peach", name: "Peaches", a: "#ffb98f", b: "#a8d8a0", c: "#ffd9a0" },
    { k: "buttercup", name: "Buttercup", a: "#f7cf5e", b: "#9ccf84", c: "#ffe9a8" },
    { k: "sage", name: "Sage", a: "#b9d3a4", b: "#8fbf9a", c: "#ead9a8" },
    { k: "mint", name: "Mint", a: "#8ce8c4", b: "#8fc7f0", c: "#c9f2a8" },
    { k: "cornflower", name: "Cornflower", a: "#7fb2ff", b: "#8edbb0", c: "#b9b4ff" },
    { k: "violet", name: "Violet", a: "#a47bff", b: "#5fd6d0", c: "#e08bff" },
    { k: "berry", name: "Berries", a: "#d2609d", b: "#8fc77a", c: "#f09ab8" },
    { k: "hotpink", name: "Hot pink", a: "#ff6fb5", b: "#6fd6c0", c: "#ffb0e0" },
    { k: "pearl", name: "Pearl", a: "#eae5f0", b: "#a9c7b5", c: "#f5dfe6" }
  ];
  function pick(list, k) { return list.filter(function (t) { return t.k === k; })[0]; }
  function look() {
    if (P.col === "own" && P.own) return { k: "own", name: "From a picture", a: P.own.a, b: P.own.b, c: P.own.c, made: true };
    var c = pick(COLOURS, P.col);
    return c ? { k: c.k, name: c.name, a: c.a, b: c.b, c: c.c, made: true } : pick(THEMES, P.col) || theme();
  }
  function hsl(hex) {
    var v = parseInt(hex.slice(1), 16), r = v >> 16, g = v >> 8 & 255, b = v & 255, x = Math.max(r, g, b) / 255, n = Math.min(r, g, b) / 255, l = (x + n) / 2;
    return { h: hue(r, g, b), s: x === n ? 0 : (x - n) / (1 - Math.abs(2 * l - 1)), l: l };
  }
  function hex(h, s, l) {
    var a = clamp(s, 0, 1) * Math.min(l, 1 - l);
    return "#" + [0, 8, 4].map(function (n) {
      var k = (n + ((h % 360) + 360) % 360 / 30) % 12;
      return ("0" + Math.round(255 * (l - a * Math.max(-1, Math.min(k - 3, 9 - k, 1)))).toString(16)).slice(-2);
    }).join("");
  }
  // the short way round from one hue to another
  function turn(from, to) { return ((to - from + 540) % 360) - 180; }
  // Light enough to read as text, whatever she picked.
  function bright(c) { var v = hsl(c); return hex(v.h, Math.min(v.s, 0.95), clamp(v.l, 0.74, 0.88)); }
  // app.css's tokens for colours that aren't a theme's.
  function tokens(c) {
    var v = hsl(c.a);
    return { "--h": String(Math.round(v.s < 0.08 ? hsl(theme().a).h : v.h)), "--pri": bright(c.a), "--ter": bright(c.b), "--sec": bright(c.c), "--ok": "hsl(140 48% 70%)" };
  }
  // Lavender's drawing in her colours: petals from the main one, leaves from the
  // leaves', each keeping its own light and shade. Gold hearts, bark and the
  // near-greys stay as drawn.
  function recolour(svg, c) {
    var a = hsl(c.a), b = hsl(c.b), lean = clamp(turn(a.h, hsl(c.c).h), -30, 30), done = {};
    function of(x) {
      var v = hsl(x), petal = v.h > 230 && v.h < 335, leaf = v.h > 100 && v.h < 190;
      if (v.s < 0.25 || !petal && !leaf) return x;
      var to = petal ? a : b, h = to.h, deep = 1 - v.l;
      if (petal && v.h > 290) h += lean;                              // the light side leans to the second colour
      if (h > 35 && h < 75) h -= deep * 26;                           // yellow in shadow goes amber, not olive
      var l = v.l + (petal ? clamp(a.l - 0.8, -0.2, 0.08) * (v.l > 0.9 ? 0.5 : 1) : clamp(b.l - 0.7, -0.12, 0.08));
      return hex(h, Math.min(v.s, 0.8) * clamp(to.s / (petal ? 0.8 : 0.46), 0.08, 1.35), clamp(l, 0.16, 0.97));
    }
    return svg.replace(/#[0-9a-f]{6}/g, function (x) { return done[x] || (done[x] = of(x)); });
  }
  var drawn = {}, made = {}, madeFor = "";
  // A url() for one of garden/'s pictures in these colours: "" until it is ready,
  // and then the page is painted again.
  function art(c, name) {
    if (!c.made) return "url(garden/" + name + "-" + c.k + ".svg)";
    var key = c.a + c.b + c.c;
    if (key !== madeFor) {
      var old = made;
      made = {}; madeFor = key;
      setTimeout(function () { Object.keys(old).forEach(function (n) { URL.revokeObjectURL(old[n]); }); }, 3000);
    }
    if (made[name]) return "url(" + made[name] + ")";
    if (typeof drawn[name] === "string") {
      made[name] = URL.createObjectURL(new Blob([recolour(drawn[name], c)], { type: "image/svg+xml" }));
      return "url(" + made[name] + ")";
    }
    if (!drawn[name]) {
      drawn[name] = fetch("garden/" + name + "-lavender.svg").then(function (x) { if (!x.ok) throw 0; return x.text(); }).then(function (t) {
        drawn[name] = t; applyLook(); soon("settings");
      }).catch(function () { setTimeout(function () { drawn[name] = null; applyLook(); }, 5000); });
    }
    return "";
  }

  // ── colours from a picture ────────────────────────────────────────────────
  // The background she has on, or any picture from her phone (kept only while
  // the page is open; the three colours are what is saved).
  var SLOTS = [["a", "Main"], ["c", "Second"], ["b", "Leaves"]];
  var eye = { src: "", from: "", busy: false, note: "", slot: "a", at: {}, found: [], px: null };
  function backdrop() { return photoOn() ? (photoCss(), photoSrc) : theme().wall ? "walls/" + theme().wall + ".jpg" : "garden/sky-" + theme().k + ".svg"; }
  function pixels(img) {
    var w = img.naturalWidth || 390, h = img.naturalHeight || 844, k = Math.min(1, 400 / Math.max(w, h)), c = document.createElement("canvas");
    c.width = Math.max(1, Math.round(w * k)); c.height = Math.max(1, Math.round(h * k));
    var x = c.getContext("2d"); x.drawImage(img, 0, 0, c.width, c.height);
    return { w: c.width, h: c.height, d: x.getImageData(0, 0, c.width, c.height).data };
  }
  function spot(px, x, y) {
    var t = [0, 0, 0], n = 0, cx = Math.round(x * (px.w - 1)), cy = Math.round(y * (px.h - 1));
    for (var j = Math.max(0, cy - 2); j <= Math.min(px.h - 1, cy + 2); j++) for (var i = Math.max(0, cx - 2); i <= Math.min(px.w - 1, cx + 2); i++) {
      var o = (j * px.w + i) * 4; n++;
      t[0] += px.d[o]; t[1] += px.d[o + 1]; t[2] += px.d[o + 2];
    }
    return "#" + t.map(function (v) { return ("0" + Math.round(v / n).toString(16)).slice(-2); }).join("");
  }
  // Up to six colours that stand out in it, strongest first. [] when it is grey.
  function standOut(px) {
    var bins = [], i, step = Math.max(1, Math.floor(px.w * px.h / 20000));
    for (i = 0; i < 24; i++) bins.push([0, 0, 0, 0]);
    for (i = 0; i < px.d.length; i += 4 * step) {
      var r = px.d[i], g = px.d[i + 1], b = px.d[i + 2], x = Math.max(r, g, b), w = (x - Math.min(r, g, b)) / 255;
      if (w < 0.12 || x < 60) continue;
      w = w * w * w * (x / 255);
      var n = bins[Math.floor(hue(r, g, b) / 15) % 24];
      n[0] += r * w; n[1] += g * w; n[2] += b * w; n[3] += w;
    }
    var most = Math.max.apply(null, bins.map(function (n) { return n[3]; })), out = [];
    if (most < px.w * px.h / step * 0.0002) return [];
    bins.filter(function (n) { return n[3] > most * 0.0015; }).sort(function (a, b) { return b[3] - a[3]; }).forEach(function (n) {
      var c = "#" + [0, 1, 2].map(function (k) { return ("0" + Math.round(n[k] / n[3]).toString(16)).slice(-2); }).join(""), v = hsl(c), h = v.h;
      c = hex(h, clamp(v.s * 1.5, 0.3, 0.9), clamp(v.l * 1.12, 0.3, 0.85));   // an average is duller than the picture looks
      if (out.length < 6 && out.every(function (o) { return Math.abs(turn(hsl(o).h, h)) > 18; })) out.push(c);
    });
    return out;
  }
  // Main is the strongest, the leaves the greenest of the rest (or a soft
  // green), and the second the next one along.
  function three(found) {
    var a = found[0], rest = found.slice(1), v = hsl(a);
    var green = rest.filter(function (c) { var h = hsl(c).h; return h > 70 && h < 190; })[0];
    var b = green || (v.h > 70 && v.h < 190 ? rest[0] : "") || "#8fd6b0";
    return { a: a, b: b, c: rest.filter(function (c) { return c !== b; })[0] || hex(v.h + 28, v.s, clamp(v.l + 0.08, 0, 0.9)) };
  }
  function read(src, from, then) {
    var img = new Image();
    eye.busy = true; eye.note = "";
    function fail() { eye.busy = false; eye.note = "That picture couldn't be opened. Try another one."; soon("settings"); }
    img.onerror = function () { if (from) URL.revokeObjectURL(src); fail(); };
    img.onload = function () {
      try { var px = pixels(img); } catch (e) { return fail(); }
      if (eye.from) URL.revokeObjectURL(eye.from);
      eye.busy = false; eye.px = px; eye.src = src; eye.from = from ? src : ""; eye.at = {}; eye.found = standOut(px);
      if (then && eye.found.length) { P.own = three(eye.found); P.col = "own"; save(); applyLook(); }
      else if (then) eye.note = "There's not much colour in that one. Tap a spot to use it anyway.";
      soon("settings");
    };
    img.src = src;
  }
  function setOwn(c) {
    var o = P.own || { a: look().a, b: look().b, c: look().c };
    P.own = { a: o.a, b: o.b, c: o.c }; P.own[eye.slot] = c; P.col = "own";
    save(); applyLook(); soon("settings");
  }
  function coloursPart() {
    var now = look(), cur = P.col === "own" && P.own ? "own" : pick(COLOURS, P.col) || pick(THEMES, P.col) ? P.col : "";
    var dot = function (k, name, c, inside) {
      return '<button type="button" data-col="' + k + '" aria-label="' + name + '" aria-pressed="' + (k === cur) + '"><i' +
        (c ? ' style="background:linear-gradient(135deg,' + c.a + " 50%," + c.b + ' 50%)"' : "") + ">" + (inside || "") + "</i></button>";
    };
    var out = '<span class="pics-h">Colours<b>' + (cur ? now.name : "Match the background") + '</b></span><div class="tints">' +
      dot("", "Match the background", theme(), ic("check")) + dot("own", "From a picture", P.own, ic("drop")) +
      COLOURS.concat(THEMES).map(function (t) { return dot(t.k, t.name, t); }).join("") + "</div>";
    if (cur !== "own") return out;
    // opened again after a reload, or on another background
    if (!eye.busy && !eye.note && !eye.from && eye.src !== backdrop()) { read(backdrop(), "", false); }
    out += '<div class="seg slots" style="margin-top:1.4rem">' + SLOTS.map(function (o) {
      return '<button type="button" data-slot="' + o[0] + '" aria-pressed="' + (o[0] === eye.slot) + '"><i style="background:' + P.own[o[0]] + '"></i><span>' + o[1] + "</span></button>";
    }).join("") + "</div>";
    if (eye.src) out += '<span class="note" style="margin-top:1rem">Tap a colour in the picture.</span><div class="eye" data-eye><img src="' + eye.src + '" alt="The picture to take colours from" draggable="false">' +
      SLOTS.map(function (o) {
        var at = eye.at[o[0]];
        return at ? '<i style="left:' + (at[0] * 100).toFixed(1) + "%;top:" + (at[1] * 100).toFixed(1) + "%;background:" + P.own[o[0]] + '"' + (o[0] === eye.slot ? ' class="on"' : "") + "></i>" : "";
      }).join("") + "</div>";
    if (eye.found.length) out += '<div class="tints found">' + eye.found.map(function (c) {
      return '<button type="button" data-found="' + c + '" aria-label="A colour from the picture" aria-pressed="' + (P.own[eye.slot] === c) + '"><i style="background:' + c + '"></i></button>';
    }).join("") + "</div>";
    if (canPick()) out += '<div class="mine-btns"><label class="btn">' + (eye.busy ? "One moment" : "Use another picture") +
      '<input type="file" accept="image/*" id="set-eye" aria-label="Use another picture"></label></div>';
    return out + (eye.note ? '<span class="note" role="status" style="margin-top:.8rem">' + eye.note + "</span>" : "");
  }

  // ── her own photo ─────────────────────────────────────────────────────────
  // Made small enough to keep on this phone (localStorage, as a JPEG data: URL);
  // it never leaves it. index.html puts it up before the first paint.
  var PHOTO = "marsbar-photo", photoNote = "", photoBusy = false;
  var photo = "", photoSrc = window.photoNow || "";   // photoSrc: its blob: URL, made once per photo
  try { photo = localStorage.getItem(PHOTO) || ""; if (photo) photoCss(); } catch (e) { photo = photoSrc = ""; }
  function photoOn() { return !!(P.photo && photo); }
  function photoCss() {
    if (photo && !photoSrc) photoSrc = window.photoUrl(photo);
    return "url(" + photoSrc + ")";
  }
  function hue(r, g, b) {
    var x = Math.max(r, g, b), d = x - Math.min(r, g, b);
    if (!d) return 0;
    var h = x === r ? (g - b) / d : x === g ? 2 + (b - r) / d : 4 + (r - g) / d;
    return (h * 60 + 360) % 360;
  }
  // How bright it is, and the theme nearest its main colour.
  function readPhoto(img) {
    var n = 40, c = document.createElement("canvas"); c.width = c.height = n;
    var x = c.getContext("2d"); x.drawImage(img, 0, 0, n, n);
    var d = x.getImageData(0, 0, n, n).data, light = 0, bins = [], i;
    for (i = 0; i < 36; i++) bins.push(0);
    for (i = 0; i < d.length; i += 4) {
      light += (0.2126 * d[i] + 0.7152 * d[i + 1] + 0.0722 * d[i + 2]) / 255;
      bins[Math.floor(hue(d[i], d[i + 1], d[i + 2]) / 10) % 36] += Math.max(d[i], d[i + 1], d[i + 2]) - Math.min(d[i], d[i + 1], d[i + 2]);
    }
    light /= n * n;
    var smooth = bins.map(function (v, k) { return v + (bins[(k + 1) % 36] + bins[(k + 35) % 36]) / 2; });
    var top = smooth.indexOf(Math.max.apply(null, smooth)), grey = smooth[top] < n * n * 4, h = top * 10 + 5;
    var near = THEMES.map(function (t) {
      var v = parseInt(t.a.slice(1), 16), a = Math.abs(hue(v >> 16, v >> 8 & 255, v & 255) - h);
      return { k: t.k, d: Math.min(a, 360 - a) };
    }).sort(function (a, b) { return a.d - b.d; })[0].k;
    return { tint: grey ? "moon" : near, dim: +clamp((light - 0.3) * 0.9, 0, 0.55).toFixed(2) };
  }
  function shrink(img, tall, wide, q) {
    var k = Math.min(1, tall / img.naturalHeight, wide / img.naturalWidth), c = document.createElement("canvas");
    c.width = Math.max(1, Math.round(img.naturalWidth * k)); c.height = Math.max(1, Math.round(img.naturalHeight * k));
    var x = c.getContext("2d");
    x.fillStyle = "#000"; x.fillRect(0, 0, c.width, c.height);   // a see-through PNG
    x.drawImage(img, 0, 0, c.width, c.height);
    return c.toDataURL("image/jpeg", q);
  }
  function usePhoto(file) {
    if (!file || photoBusy) return;
    var url = URL.createObjectURL(file), img = new Image();
    photoBusy = true; photoNote = ""; soon("settings");
    function done(note) { URL.revokeObjectURL(url); photoBusy = false; photoNote = note || ""; applyLook(); soon("settings"); }
    img.onerror = function () { done("That picture couldn't be opened. Try another one."); };
    img.onload = function () {
      try {
        var seen = readPhoto(img), data = "";
        // a smaller copy if the phone won't keep the first
        var ok = [[2000, 2800, 0.82], [1500, 2000, 0.72], [1100, 1400, 0.6]].some(function (s) {
          data = shrink(img, s[0], s[1], s[2]);
          try { localStorage.setItem(PHOTO, data); return true; } catch (e) { return false; }
        });
        if (!ok) return done("This phone has no room to keep that picture.");
        if (photoSrc) URL.revokeObjectURL(photoSrc);
        photo = data; photoSrc = "";
        P.photo = true; P.photoPos = 50; P.photoDim = seen.dim; P.tint = seen.tint; P.col = ""; save();
        done();
        read(backdrop(), "", true);   // and its colours
      } catch (e) { done("That picture couldn't be opened. Try another one."); }
    };
    img.src = url;
  }
  function dropPhoto() {
    try { localStorage.removeItem(PHOTO); } catch (e) { /* private window */ }
    if (photoSrc) URL.revokeObjectURL(photoSrc);
    photo = photoSrc = photoNote = ""; P.photo = false; if (P.col !== "own") P.col = ""; save(); applyLook(); soon("settings");
  }
  // The phone app opens the photo picker from build 7 on; before that a tap
  // on it does nothing, so say what to do instead.
  function canPick() { var m = /AsgardPhoneApp\/(\d+)/.exec(navigator.userAgent); return !m || +m[1] >= 7; }
  function photoPart() {
    var out = '<span class="pics-h">Your photo</span>';
    if (photo) out += '<button type="button" class="pic mine" style="margin-top:.7rem;--pic:' + photoCss() + '" data-act="photo" aria-label="Your photo" aria-pressed="' + photoOn() + '"><span class="pic-on" style="background:var(--pri)">' + ic("check") + "</span></button>";
    if (photoOn()) out += '<label class="set-glass"><span>Position</span><input type="range" min="0" max="100" step="1" value="' + P.photoPos + '" id="set-photo"></label>';
    if (canPick()) out += '<div class="mine-btns"><label class="btn' + (photo ? "" : " filled") + '">' + (photoBusy ? "One moment" : photo ? "Change photo" : "Choose a photo") +
      '<input type="file" accept="image/*" id="set-file" aria-label="Choose a photo"></label>' + (photo ? '<button type="button" class="btn" data-act="nophoto">Remove</button>' : "") + "</div>";
    else out += '<span class="note" style="margin-top:.7rem">To use a photo, update the app first: the new version is near the bottom of this page.</span>';
    return out + (photoNote ? '<span class="note" role="status" style="margin-top:.8rem">' + photoNote + "</span>" : "");
  }

  // ── line icons (24 grid) ───────────────────────────────────────────────────
  var LI = {
    home: '<path d="M3.5 11L12 4l8.5 7"/><path d="M6 9.5V20h12V9.5"/>',
    bulb: '<path d="M9.5 18h5M10.5 21h3"/><path d="M12 3a6 6 0 0 0-3.6 10.8c.7.6 1.1 1.3 1.1 2.2h5c0-.9.4-1.6 1.1-2.2A6 6 0 0 0 12 3z"/>',
    spark: '<path d="M12 3v18M4.2 7.5l15.6 9M4.2 16.5l15.6-9"/>',
    tv: '<rect x="3" y="5" width="18" height="12" rx="2"/><path d="M8 21h8M12 17v4"/>',
    play: '<path d="M8 5v14l11-7z"/>',
    pause: '<path d="M8 5v14M16 5v14"/>',
    film: '<rect x="3.5" y="5" width="17" height="14" rx="3"/><path d="M10 9.2v5.6l4.8-2.8z"/>',
    ask: '<path d="M4 6.5A2.5 2.5 0 0 1 6.5 4h11A2.5 2.5 0 0 1 20 6.5v8a2.5 2.5 0 0 1-2.5 2.5H11l-4.5 3.5V17A2.5 2.5 0 0 1 4 14.5z"/><path d="M12 7.5v6M9 10.5h6"/>',
    book: '<path d="M5 4.5h5.5A2.5 2.5 0 0 1 13 7v13a2 2 0 0 0-2-2H5z"/><path d="M19 4.5h-3.5A2.5 2.5 0 0 0 13 7v13a2 2 0 0 1 2-2h4z"/>',
    music: '<path d="M9 17.5V6l11-2v11.5"/><circle cx="6.5" cy="17.5" r="2.5"/><circle cx="17.5" cy="15.5" r="2.5"/>',
    power: '<path d="M12 3v8"/><path d="M6.4 7a8 8 0 1 0 11.2 0"/>',
    pencil: '<path d="M15.5 5.5l3 3L8 19H5v-3z"/><path d="M13.5 7.5l3 3"/>',
    sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2.5v2M12 19.5v2M4.6 4.6l1.4 1.4M18 18l1.4 1.4M2.5 12h2M19.5 12h2M4.6 19.4L6 18M18 6l1.4-1.4"/>',
    chev: '<path d="M9 6l6 6-6 6"/>',
    back: '<path d="M15 6l-6 6 6 6"/>',
    drop: '<path d="M4 20l1-4 8.5-8.5 3 3L8 19z"/><path d="M12 6l6 6M15 9l2.6-2.6a2.1 2.1 0 0 0-3-3L12 6"/>',
    check: '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
    type: '<path d="M5 7V5h14v2M12 5v14M9 19h6"/>',
    palette: '<path d="M12 3a9 9 0 0 0 0 18c1.2 0 1.8-.9 1.4-1.9-.5-1.2.3-2.4 1.6-2.4H17a4 4 0 0 0 4-4c0-5.2-4-9.7-9-9.7z"/><path d="M7.5 11.5h.01M10 7.5h.01M14.5 7.5h.01"/>',
    flower: '<circle cx="12" cy="10" r="2.2"/><path d="M12 7.8c-1-3.3 2-3.3 1.2-.2M14.1 9.3c3.1-1.3 3.4 1.7.3 1.6M13.4 12c1.9 2.8-.9 3.8-1.4.8M10.6 12c-1.9 2.8.9 3.8 1.4.8M9.9 9.3c-3.1-1.3-3.4 1.7-.3 1.6"/><path d="M12 12.5V21M12 17c-2-2.2-4.5-2.2-5.5-1.5M12 18.5c2-2.2 4.5-2.2 5.5-1.5"/>',
    fly: '<path d="M12 7v12"/><path d="M12 9C9 4.5 4 4 4.2 8.2c.2 3 3.6 3.8 7.8 3.3"/><path d="M12 9c3-4.5 8-5 7.8-.8-.2 3-3.6 3.8-7.8 3.3"/><path d="M12 12c-3 .5-6 2.4-5 5 .9 2 3.6.6 5-2.5"/><path d="M12 12c3 .5 6 2.4 5 5-.9 2-3.6.6-5-2.5"/>',
    glow: '<circle cx="12" cy="12" r="2.5"/><path d="M12 3v3M12 18v3M3 12h3M18 12h3M5.6 5.6l2 2M16.4 16.4l2 2M5.6 18.4l2-2M16.4 7.6l2-2"/>',
    clock: '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>',
    info: '<circle cx="12" cy="12" r="8.5"/><path d="M12 11v5.5M12 7.5h.01"/>',
    phone: '<rect x="7" y="3" width="10" height="18" rx="2.5"/><path d="M11 18h2"/>',
    dl: '<path d="M12 4v11"/><path d="M7 10.5l5 5 5-5"/><path d="M5 20h14"/>'
  };
  function ic(n) { return '<svg class="i" viewBox="0 0 24 24" aria-hidden="true">' + (LI[n] || "") + "</svg>"; }

  // ── formatting ────────────────────────────────────────────────────────────
  var DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
  var MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
  function pad(n) { return (n < 10 ? "0" : "") + n; }
  function num(v) { var n = parseFloat(v); return isFinite(n) ? n : null; }
  function clamp(v, a, b) { return Math.max(a, Math.min(b, v)); }
  function hm(d) {
    var h = d.getHours(), m = d.getMinutes();
    return P.clock === "24" ? pad(h) + ":" + pad(m) : (h % 12 || 12) + ":" + pad(m) + " " + (h < 12 ? "am" : "pm");
  }

  function card(inner, extra) { return '<article class="card"' + (extra || "") + ">" + inner + "</article>"; }
  function head(icon, title, right) {
    return '<div class="head"><span class="head-l">' + ic(icon) + "<b>" + title + "</b></span>" + (right ? '<span class="head-r">' + right + "</span>" : "") + "</div>";
  }
  function empty(text, icon) { return '<div class="empty">' + ic(icon || "info") + "<span>" + text + "</span></div>"; }
  function sw(label, on, attrs) {
    return '<button type="button" class="sw" role="switch" aria-checked="' + (on ? "true" : "false") + '" aria-label="' + esc(label) + '"' + (attrs || "") + "><span></span></button>";
  }
  function setText(el, t) { if (el && el.textContent !== t) el.textContent = t; }
  function setFlag(el, name, on) { if (!el) return; if (on) { if (!el.hasAttribute(name)) el.setAttribute(name, ""); } else el.removeAttribute(name); }

  // ── state ─────────────────────────────────────────────────────────────────
  var CFG = null;
  var st = { view: "home", settings: false, ha: {}, tv: null, tvBusy: false, tvNote: "", bulb: 0, minute: "", drops: {} };

  // ── rendering, batched ────────────────────────────────────────────────────
  var dirty = {}, raf = 0;
  function soon(what) {
    (what || "all").split(" ").forEach(function (k) { dirty[k] = 1; });
    if (!raf) raf = requestAnimationFrame(flush);
  }
  function flush() {
    raf = 0;
    if (document.hidden) return;   // repainted in full when it is shown again
    var d = dirty, all = d.all, v = st.settings ? "settings" : st.view;
    dirty = {};
    renderTop();
    if (CFG && (all || d.ha)) updateLights();
    if (v === "home") { renderHero(); if (all || d.tv) renderTv(); }
    else if (v === "settings" && (all || d.settings)) renderSettings();
  }

  // ── the top bar ───────────────────────────────────────────────────────────
  // The clock. The middle is the messages bar (messages.js), which took the
  // place of what's on the TV: Home's On the TV card has that.
  function renderTop() {
    setText($("tb-clock"), hm(new Date()).toUpperCase());
  }

  // ══ HOME ══════════════════════════════════════════════════════════════════
  function renderHero() {
    var now = new Date(), key = now.toDateString() + hm(now);
    if (key === st.minute) return;
    st.minute = key;
    D.paint($("hero"), '<div class="hero"><div class="hero-d">' + DAYS[now.getDay()] + '</div><div class="hero-t"><span>' + hm(now) +
      "<i></i>" + now.getDate() + " " + MONTHS[now.getMonth()] + "</span></div></div>");
  }

  // Every light Home can show, in the Lights tab's order: the lounge room's
  // switch, each lamp, then the bedroom's switch and the bedside bulbs.
  // Settings can paint before config.json has arrived (a reload on #settings):
  // these must answer "nothing yet" then, not throw — a throw here stopped the
  // whole page before it ever asked for the config.
  function homeChoices() {
    if (!CFG) return [];
    var C = CFG, out = [{ e: C.group.entity, kind: "group", name: C.group.name, room: "all " + C.lights.length + " together" }];
    C.lights.forEach(function (p) { out.push({ e: p.entity, kind: "light", name: p.name, room: p.room, p: p }); });
    if (C.bedGroup) out.push({ e: C.bedGroup.entity, kind: "bed", name: C.bedGroup.name, room: C.bulbs.length === 2 ? "both lamps together" : "all " + C.bulbs.length + " together" });
    C.bulbs.forEach(function (b) { out.push({ e: b.entity, kind: "bulb", name: b.name, room: b.room, b: b }); });
    return out;
  }
  function homePicks() {
    var all = homeChoices().map(function (c) { return c.e; });
    var picks = Array.isArray(P.home) ? P.home : (CFG && CFG.home) || [];
    return picks.filter(function (e) { return all.indexOf(e) >= 0; });
  }
  function haState(e) { var s = st.ha[e]; return s === undefined ? "unknown" : s; }

  // One light's row: the same on Home and on the Lights tab. lights.js paints
  // the switch; updateLights() the line under the name and the glowing tile.
  // With `drop` (Home only) the icon and name are one button that opens what
  // sits under the row: a group's lamps, or a bulb's colours.
  function dropId(key) { return "dr-" + key.replace(/[^a-z0-9]+/gi, "-"); }
  function tapOpen(key, inner) {
    var open = !!st.drops[key];
    return '<button type="button" class="ltap" data-drop="' + esc(key) + '" aria-expanded="' + open + '" aria-controls="' + dropId(key) + '">' + inner + "</button>";
  }
  function dropBody(key, inner, cls, extra) {
    return '<div class="ldrop' + (cls ? " " + cls : "") + '" id="' + dropId(key) + '"' + (st.drops[key] ? "" : " hidden") + (extra || "") + ">" + inner + "</div>";
  }
  function lampRow(c, k, drop) {
    var icon = c.kind === "bulb" ? "bulb" : /christmas|fairy/i.test(c.e + c.name) ? "spark" : "bulb";
    var who = '<span class="ti">' + ic(icon) + '</span><span class="row-b"><span class="row-t">' + esc(c.name) +
      (drop ? '<span class="chev dchev">' + ic("chev") + "</span>" : "") + '</span><span class="row-s" data-lsub="' + c.e + '"></span></span>';
    return '<div class="lrow" data-lrow="' + c.e + '"' + (c.kind === "light" ? ' style="--lc:' + LAMP_C[k % LAMP_C.length] + '"' : "") + ">" +
      (drop ? tapOpen(drop, who) : who) +
      '<button type="button" class="sw" role="switch" aria-checked="' + (st.ha[c.e] === "on") + '" aria-label="' + esc(c.name) + '" data-ha-entity="' + c.e +
      '" data-ha-state="' + haState(c.e) + '" data-ha-toggle><span></span></button></div>';
  }
  // A group's header: its icon, name and line, and the one switch for all of
  // it. `g` is the lounge room's (CFG.group) or the bedroom's (CFG.bedGroup);
  // `drop` and `body` give it a drop-down of its lamps (Home).
  function groupBox(g, note, drop, body) {
    var bed = g === CFG.bedGroup;
    var who = '<span class="ti big">' + ic(bed ? "bulb" : "home") + '</span><div class="grp-b"><b>' + esc(g.name) +
      (drop ? '<span class="chev dchev">' + ic("chev") + "</span>" : "") + "</b><small " + (bed ? "data-bline" : "data-gline") + "></small></div>";
    return '<div class="grp-box"><div class="grp" ' + (bed ? "data-bed" : "data-grp") + ">" + (drop ? tapOpen(drop, who) : who) +
      '<button type="button" class="sw" role="switch" aria-checked="' + (st.ha[g.entity] === "on") + '" aria-label="All ' +
      esc(g.name.toLowerCase()) + ' lights" data-ha-entity="' + g.entity + '" data-ha-state="' + haState(g.entity) + '" data-ha-toggle data-ha-members="' +
      g.members.join(" ") + '"><span></span></button></div>' +
      (note ? '<span class="note">' + note + "</span>" : "") + (drop ? dropBody(drop, body, "grp-drop") : "") + "</div>";
  }
  function loungeNote() { return "The switch turns all " + CFG.lights.length + " on or off together"; }
  function bedNote() {
    return "The switch turns " + (CFG.bulbs.length === 2 ? "both lamps" : "all " + CFG.bulbs.length) + " on or off together. A lamp switched off at its base stays off.";
  }

  // A bulb's colours and brightness: the same controls as the Lights tab's
  // Colour and brightness card, for one bulb (lights.js paints every copy).
  // Drawn with the remembered choice already lit, since a Home rebuild comes
  // after the stream's first snapshot.
  function swatchesHtml(active) {
    var sw = function (name, css, cls) {
      var on = name === active;
      return '<button type="button" class="swatch' + (cls ? " " + cls : "") + (on ? " is-active" : "") + '" data-ha-preset="' + esc(name) + '" aria-label="' + esc(name) +
        '" aria-pressed="' + on + '"><i' + (css ? ' style="background:' + css + '"' : "") + "></i><span>" + esc(name) + "</span></button>";
    };
    return CFG.presets.map(function (p) { return sw(p.name, p.css); }).join("") + sw(CFG.customName, "", "custom");
  }
  function brightHtml(b) {
    var v = num(st.ha[b.bright]);
    return '<label class="slide" data-fill="' + b.entity + '"><i></i><input type="range" min="1" max="100" step="1" value="' + (v != null ? Math.round(v) : CFG.defaultBrightness) +
      '" data-ha-bright aria-label="' + esc(b.name) + ' brightness"><span><span>' + ic("sun") + 'Brightness</span><b data-ha-bright-label>' + (v != null ? Math.round(v) + "%" : "–") + "</b></span></label>";
  }
  function bulbBlock(b, key) {
    return '<div class="lwrap">' + lampRow({ e: b.entity, kind: "bulb", name: b.name, b: b }, 0, key) +
      dropBody(key, '<div class="swatches">' + swatchesHtml(st.ha[b.preset]) + "</div>" + brightHtml(b), "bulb-drop",
        ' data-ha-light="' + b.entity + '" data-ha-preset-of="' + b.preset + '" data-ha-bright-of="' + b.bright + '"') + "</div>";
  }

  // Open or shut one of Home's drop-downs. Remembered while the page is open,
  // so Edit (which rebuilds Home) keeps what was open.
  function toggleDrop(btn) {
    var key = btn.getAttribute("data-drop"), open = !st.drops[key];
    st.drops[key] = open;
    btn.setAttribute("aria-expanded", String(open));
    var body = document.getElementById(dropId(key));
    if (body) body.hidden = !open;
    if (open) each(".slide input", fillSlide, body);
  }

  // Home's lights, her picks. A group opens into its lamps and a bulb into
  // its colours (her request, 2026-12-11); each switch still works on its own.
  function buildHomeLights() {
    var picks = homePicks(), rows = "", C = CFG;
    homeChoices().forEach(function (c, k) {
      if (picks.indexOf(c.e) < 0) return;
      if (c.kind === "group") {
        rows += groupBox(C.group, "", c.e, C.lights.map(function (p, i) {
          return lampRow({ e: p.entity, kind: "light", name: p.name, room: p.room, p: p }, i);
        }).join(""));
      } else if (c.kind === "bed") {
        rows += groupBox(C.bedGroup, "", c.e, C.bulbs.map(function (b) { return bulbBlock(b, c.e + ">" + b.entity); }).join(""));
      } else if (c.kind === "bulb") rows += bulbBlock(c.b, c.e);
      else rows += lampRow(c, k - 1);
    });
    $("home-lights").innerHTML = card(
      '<div class="head"><span class="head-l">' + ic("bulb") + "<b>Lights</b></span>" +
      '<span class="btns"><button type="button" class="btn" data-act="edit">Edit</button><button type="button" class="btn" data-act="alloff">' + ic("power") + "All off</button></span></div>" +
      '<div style="margin-top:1.2rem">' + (rows || '<span class="home-empty">No lights on Home yet. Tap Edit to pick some.</span>') + "</div>",
      ' style="padding-bottom:.8rem"');
    updateLights();
  }

  function jf() { return (CFG && CFG.links && CFG.links.jellyfin) || "http://asgard:8096"; }
  function renderTv() {
    var T = st.tv, body;
    if (!T) body = empty("Connecting to the TV box", "tv");
    else if (!T.ok) body = empty("Jellyfin isn't answering", "tv");
    else if (!(T.playing || []).length) body = empty("Nothing playing on the TV", "tv");
    else {
      var p = T.playing[0], pct = p.progress == null ? 0 : 100 * p.progress;
      var poster = p.poster ? ' style="background-image:url(\'' + esc(jf() + "/Items/" + encodeURIComponent(p.poster) + "/Images/Primary?fillHeight=280&quality=85") + '\')"' : "";
      body = '<div class="tv' + (p.paused ? " paused" : "") + '"><span class="poster"' + poster + ">" + (p.poster ? "" : ic("film")) + "</span>" +
        '<div class="tv-b"><b>' + esc(p.title) + "</b><small>" + esc(p.sub || "") + "</small>" +
        '<div class="bar"><i style="width:' + clamp(pct, 0, 100).toFixed(1) + '%"></i></div>' +
        '<div class="tv-p"><span>' + (p.paused ? "paused" : "playing") + "</span><span>" + (p.remaining_s != null ? D.dur(p.remaining_s) + " left" : "") + "</span></div></div></div>" +
        '<button type="button" class="btn tv-btn" data-act="tvpp"' + (st.tvBusy ? " disabled" : "") + ">" + ic(p.paused ? "play" : "pause") + (p.paused ? "Play" : "Pause") + "</button>" +
        (st.tvNote ? '<span class="note" style="margin-top:.8rem">' + esc(st.tvNote) + "</span>" : "") +
        (T.playing.length > 1 ? '<span class="note" style="margin-top:.8rem">and ' + (T.playing.length - 1) + " more on Eclipse</span>" : "");
    }
    D.paint($("home-tv"), card('<div class="head"><span class="head-l">' + ic("tv") + "<b>On the TV</b></span>" +
      '<button type="button" class="more" data-go="eclipse">Eclipse' + ic("chev") + "</button></div>" + body));
  }

  // Pause or play what's on the TV. It asks for the one the button says, so a
  // tap on a page that is a moment behind can't do the opposite.
  function tvPlayPause() {
    var p = st.tv && (st.tv.playing || [])[0];
    if (!p || st.tvBusy) return;
    st.tvBusy = true; st.tvNote = ""; soon("tv");
    D.post("eclipse-api/act/" + (p.paused ? "tv-play" : "tv-pause"))
      .then(function (j) { return j.ok ? "" : j.message || "The TV didn't answer"; }, function () { return "Couldn't reach the TV box"; })
      .then(function (note) {
        st.tvBusy = false; st.tvNote = note; soon("tv");
        clearTimeout(st.tvT);
        if (note) st.tvT = setTimeout(function () { st.tvNote = ""; soon("tv"); }, 8000);
      });
  }

  function buildWatch() {
    var L = CFG.links || {};
    var app = function (url, icon, name, sub, colour) {
      return '<a class="app" href="' + esc(url) + '" target="_blank" rel="noopener"><span style="color:' + colour + '">' + ic(icon) + "</span><b>" + name + "</b><small>" + sub + "</small></a>";
    };
    $("home-watch").innerHTML = card(head("play", "Watch") + '<div class="apps">' +
      app(L.jellyfin || jf(), "film", "Jellyfin", "films and shows", "var(--pri)") +
      (L.jellyseerr ? app(L.jellyseerr, "ask", "Jellyseerr", "ask for one", "var(--ter)") : "") +
      (L.aurral ? app(L.aurral, "music", "Music", "Aurral", "var(--pri)") : "") +
      (L.shelfarr ? app(L.shelfarr, "book", "Shelfarr", "books", "var(--sec)") : "") + "</div>");
  }

  // ══ LIGHTS ════════════════════════════════════════════════════════════════
  // The same cards as rock's House tab: the lounge room (one switch for all,
  // then each lamp), the bedroom, then colour and brightness for the bulbs.
  var LAMP_C = ["#ffc480", "#ffd9a8", "#ffe28a", "#ffcf9a", "#ffe0b8"];
  var CHAN_C = { red: "#ff5a4a", green: "#5ad86a", blue: "#5a8cff", cold: "#e8f0ff", warm: "#ffc47a" };

  function buildLights() {
    var C = CFG, ch = homeChoices();
    var h = '<div class="ptitle"><div class="ptitle-row"><h2>Lights</h2><button type="button" class="btn" data-act="alloff">' + ic("power") +
      'All off</button></div><p>Home Assistant · <span id="l-line">connecting</span></p></div>';

    h += card(groupBox(C.group, loungeNote()) + ch.filter(function (c) { return c.kind === "light"; }).map(function (c, k) { return lampRow(c, k); }).join(""), ' style="padding-bottom:.6rem"');

    // The bedroom: its switch for both lamps (her request, 2026-12-11), then each.
    h += card((C.bedGroup ? groupBox(C.bedGroup, bedNote())
      : '<div class="grp-box"><div class="grp" data-bed><span class="ti big">' + ic("bulb") + '</span><div class="grp-b"><b>Bedroom</b><small data-bline></small></div></div></div>') +
      ch.filter(function (c) { return c.kind === "bulb"; }).map(function (c) { return lampRow(c, 0); }).join(""), ' style="padding-bottom:.6rem"');

    var swatches = swatchesHtml(null);
    h += card(head("bulb", "Colour and brightness") +
      (C.bulbs.length > 1 ? '<div class="seg bulb-pick">' + C.bulbs.map(function (b, i) {
        return '<button type="button" data-bulb="' + i + '" aria-pressed="' + (i === st.bulb) + '">' + ic("check") + "<span>" + esc(b.short || b.name) + "</span></button>";
      }).join("") + "</div>" : "") +
      C.bulbs.map(function (b, i) {
        return '<div data-bulb-ctl="' + i + '"' + (i === st.bulb ? "" : " hidden") + ' data-ha-light="' + b.entity + '" data-ha-preset-of="' + b.preset + '" data-ha-bright-of="' + b.bright + '">' +
          '<div class="swatches">' + swatches + "</div>" +
          '<label class="slide" data-fill="' + b.entity + '"><i></i><input type="range" min="1" max="100" step="1" value="' + C.defaultBrightness + '" data-ha-bright aria-label="' +
          esc(b.name) + ' brightness"><span><span>' + ic("sun") + 'Brightness</span><b data-ha-bright-label>–</b></span></label>' +
          '<span class="note" style="margin-top:.8rem" data-bfoot="' + b.entity + '"></span></div>';
      }).join("") +
      '<details class="drop mix" data-ha-mix><summary><span><b>+</b>Mix your own</span><span>' + C.customChannels.length + " channels" +
      '<span class="chev">' + ic("chev") + '</span></span></summary><div class="mix-rows">' +
      C.customChannels.map(function (c) {
        return '<div data-ha-chan-of="' + c.entity + '"><label class="slide sm" style="--fill:' + (CHAN_C[c.key] || "var(--pri)") + '"><i></i><input type="range" min="0" max="255" step="1" value="' +
          c.defaultValue + '" data-ha-chan aria-label="' + esc(c.label) + '"><span><span>' + esc(c.label) + "</span><b data-ha-chan-label>–</b></span></label></div>";
      }).join("") + '<span class="note">One mix for both lamps. A lamp on ' + esc(C.customName) + " shows it as you move it.</span></div></details>");

    $("lights").innerHTML = h;
  }

  function presetCss(name) {
    var p = CFG.presets.filter(function (x) { return x.name === name; })[0];
    if (p) return p.css;
    if (name !== CFG.customName) return null;
    var v = CFG.customChannels.map(function (c) { return num(st.ha[c.entity]) || 0; });
    // rgb, lifted towards white by the two white dies
    var wh = Math.min(255, (v[3] || 0) + (v[4] || 0)) / 255;
    var mixc = function (c, w) { return Math.round(c + (w - c) * wh * 0.6); };
    return "rgb(" + mixc(v[0], 255) + "," + mixc(v[1], 236) + "," + mixc(v[2], v[3] > v[4] ? 255 : 200) + ")";
  }
  function fillSlide(r) {
    var lo = +r.min || 0, hi = +r.max || 100, v = clamp(((+r.value) - lo) / (hi - lo) * 100, 0, 100);
    var box = r.closest(".slide");
    if (box && box.style.getPropertyValue("--v") !== String(v)) box.style.setProperty("--v", v);
  }

  // The words and glows around the switches, on Home and Lights alike. The
  // switches themselves are lights.js's; this only mirrors their state into
  // aria-checked.
  function updateLights() {
    if (!CFG) return;
    var C = CFG, H = st.ha, nOn = 0, w = 0, bOn = 0;
    each(".sw[data-ha-entity]", function (b) {
      var on = b.getAttribute("data-ha-state") === "on" ? "true" : "false";
      if (b.getAttribute("aria-checked") !== on) b.setAttribute("aria-checked", on);
    });
    C.lights.forEach(function (p) {
      var on = H[p.entity] === "on", off = H[p.online] === "off" || H[p.entity] === "unavailable", watts = num(H[p.power]);
      if (on) { nOn++; w += watts || 0; }
      each('[data-lrow="' + p.entity + '"]', function (el) { setFlag(el, "data-on", on); });
      var t = (p.room ? p.room + " · " : "") + (off ? "offline" : on ? (watts != null ? Math.round(watts) + " W" : "on") : "off");
      each('[data-lsub="' + p.entity + '"]', function (el) { setText(el, t); });
    });
    var gl = H[C.group.entity] === undefined ? "connecting" : nOn + " of " + C.lights.length + " on" + (nOn ? " · " + Math.round(w) + " W" : "");
    each("[data-gline]", function (el) { setText(el, gl); });
    each("[data-grp]", function (el) { setFlag(el, "data-on", nOn > 0); });

    C.bulbs.forEach(function (b) {
      var s = H[b.entity], on = s === "on", preset = H[b.preset], br = num(H[b.bright]), css = presetCss(preset);
      if (on) bOn++;
      each('[data-lrow="' + b.entity + '"]', function (row) {
        setFlag(row, "data-on", on);
        if (css && row.style.getPropertyValue("--lc") !== css) row.style.setProperty("--lc", css);
      });
      var t = (b.room ? b.room + " · " : "") + (s === "unavailable" ? "off at the lamp" : on ? [preset, br != null ? Math.round(br) + "%" : ""].filter(Boolean).join(" · ") : "off");
      each('[data-lsub="' + b.entity + '"]', function (el) { setText(el, t); });
      if (css) each('[data-fill="' + b.entity + '"]', function (fill) { if (fill.style.getPropertyValue("--fill") !== css) fill.style.setProperty("--fill", css); });
      var po = H[b.powerOn], wifi = num(H[b.wifi]);
      var foot = po === undefined ? "" : po === C.restoreState ? "Comes back as " + (preset || "it was") + (br != null ? " at " + Math.round(br) + "%" : "") + " after the lamp is switched off at the base"
        : "Power-on is set to " + po + ", so it won't keep its colour after the lamp is switched off at the base";
      if (wifi != null) foot += (foot ? " · " : "") + "Wi-Fi " + Math.round(wifi) + "%";
      setText(q('[data-bfoot="' + b.entity + '"]'), foot);
    });
    var bl = H[C.bulbs[0] && C.bulbs[0].entity] === undefined ? "connecting" : bOn + " of " + C.bulbs.length + " on";
    each("[data-bline]", function (el) { setText(el, bl); });
    each("[data-bed]", function (el) { setFlag(el, "data-on", bOn > 0); });
    setText($("l-line"), Object.keys(H).length ? (nOn + bOn) + " of " + (C.lights.length + C.bulbs.length) + " lights on" : "connecting");
    each("[data-bulb]", function (b) { b.setAttribute("aria-pressed", String(+b.getAttribute("data-bulb") === st.bulb)); });
    each("[data-bulb-ctl]", function (el) { el.hidden = +el.getAttribute("data-bulb-ctl") !== st.bulb; });
    each(".slide input", fillSlide);
  }

  // Every light that is on goes off: the lounge room's switch if it is on
  // (that takes the lamps with it), each lamp on its own otherwise, and the
  // bedside bulbs. Through the Lights tab's own switches, so lights.js does
  // the work exactly as for a tap.
  function allOff() {
    var C = CFG, ents = [];
    if (st.ha[C.group.entity] === "on") ents.push(C.group.entity);
    else C.group.members.forEach(function (m) { if (st.ha[m] === "on") ents.push(m); });
    C.bulbs.forEach(function (b) { if (st.ha[b.entity] === "on") ents.push(b.entity); });
    ents.forEach(function (e) {
      var b = q('#lights [data-ha-toggle][data-ha-entity="' + e + '"]');
      if (b) b.click();
    });
  }

  // ── Edit: which lights Home shows ─────────────────────────────────────────
  var pickFrom = null;
  function renderPick() {
    var picks = homePicks();
    D.paint($("pick"), '<div class="grab"></div><div class="sheet-h"><div><h3 id="pick-t">Lights on Home</h3>' +
      "<p>Tick the ones you want on Home. Every light is always on the Lights tab.</p></div>" +
      '<button type="button" class="btn filled" data-act="pickdone">Done</button></div><div style="margin-top:1rem">' +
      homeChoices().map(function (c) {
        var on = picks.indexOf(c.e) >= 0;
        return '<button type="button" class="check" role="checkbox" aria-checked="' + on + '" data-pick="' + c.e + '"><i>' + ic("check") + "</i><span><b>" +
          esc(c.name) + "</b><small>" + esc(c.room || "") + "</small></span></button>";
      }).join("") + "</div>");
  }
  function openPick() {
    pickFrom = document.activeElement;
    renderPick();
    $("scrim").hidden = false;
    $("pick").hidden = false;
    var first = q("#pick [data-pick]");
    if (first) first.focus({ preventScroll: true });
  }
  function closePick() {
    if ($("pick").hidden) return;
    $("scrim").hidden = true;
    $("pick").hidden = true;
    if (pickFrom && pickFrom.focus && document.contains(pickFrom)) pickFrom.focus({ preventScroll: true });
  }
  function togglePick(e) {
    var picks = homePicks(), i = picks.indexOf(e);
    if (i >= 0) picks.splice(i, 1); else picks.push(e);
    P.home = picks; save();
    renderPick();
    buildHomeLights();
    soon("settings");
  }

  // ══ SETTINGS ══════════════════════════════════════════════════════════════
  function homeLine() {
    if (!CFG) return "";
    var picks = homePicks();
    if (!picks.length) return "none yet";
    var names = homeChoices().filter(function (c) { return picks.indexOf(c.e) >= 0; }).map(function (c) { return c.name; });
    return names.length > 2 ? names.slice(0, 2).join(", ") + " and " + (names.length - 2) + " more" : names.join(" and ");
  }
  function renderSettings() {
    var top = '<div class="ptitle"><div class="ptitle-row"><h2>Settings</h2><button type="button" class="btn" data-act="done">' + ic("back") +
      "Done</button></div><p>For this phone</p></div>";
    var sizes = card(head("type", "Text size") + '<div class="seg sizes" style="margin-top:1.2rem">' + SIZES.map(function (o) {
      return '<button type="button" data-text-size="' + o[0] + '" aria-pressed="' + (o[0] === textSize()) + '"><span>' + o[1] + "</span></button>";
    }).join("") + "</div>");
    var fonts = card(head("type", "Headings") + '<span class="note" style="margin-top:.6rem">How the page titles and card names look. Tap one to try it on every page.</span>' +
      FONTS.map(function (f) {
        return '<button type="button" class="pickrow hf-' + f.k + '" data-font="' + f.k + '" aria-pressed="' + (f.k === P.font) + '"><span class="pick-b">' +
          '<span class="sample" style="font-family:var(--hf);font-weight:var(--hw);font-size:calc(var(--hk) * 2.2rem);letter-spacing:var(--hls)">Shopping</span>' +
          "<small>" + f.name + " · " + f.sub + '</small></span><span class="tick">' + ic("check") + "</span></button>";
      }).join("") + '<span class="note" style="margin-top:1rem">The date on Home stays handwritten.</span>');
    var tiles = function (list) {
      return '<div class="pics">' + list.map(function (t) {
        return '<button type="button" class="pic" data-theme="' + t.k + '" aria-pressed="' + (!photoOn() && t.k === theme().k) + '" style="--pic:url(\'' + (t.wall ? "walls/" + t.wall + ".jpg" : "garden/sky-" + t.k + ".svg") +
          (t.wall ? "" : "');--vine:url('garden/frame-" + t.k + ".svg") + "');--pos:" + (t.pos || "50% 0") + '"><span class="pic-l"><b>' + t.name + "</b><span>" +
          [t.a, t.b, t.c].map(function (c) { return '<i style="background:' + c + '"></i>'; }).join("") +
          '</span></span><span class="pic-on" style="background:' + t.a + '">' + ic("check") + "</span></button>";
      }).join("") + "</div>";
    };
    var g = Math.round(P.glass * 100);
    var colours = card(head("palette", "Your colours") + '<span class="note" style="margin-top:.6rem">Each background brings its own colours, or pick any below.</span>' +
      photoPart() + '<span class="pics-h">Gardens</span>' + tiles(THEMES.filter(function (t) { return !t.wall; })) +
      '<span class="pics-h">Pictures</span>' + tiles(THEMES.filter(function (t) { return t.wall; })) + coloursPart() +
      '<label class="set-glass"><span>Glass</span><input type="range" min="0" max="100" step="1" value="' + g + '" id="set-glass"><output id="set-glass-v">' + g + "%</output></label>" +
      '<span class="note">Lower shows more of the background through the cards.</span>');
    var home = card(head("home", "Home") + '<button type="button" class="linkrow" data-act="edit"><span class="ti">' + ic("bulb") +
      '</span><span class="row-b"><span class="row-t">Lights on Home</span><span class="row-s">' + esc(homeLine()) + '</span></span><span class="chev">' + ic("chev") + "</span></button>",
      ' style="padding-bottom:1.2rem"');
    var grow = function (icon, name, sub, k) {
      return '<div class="row"><span class="ti">' + ic(icon) + '</span><span class="row-b"><span class="row-t">' + name + '</span><span class="row-s">' + sub + "</span></span>" +
        sw(name, P[k], ' data-pref="' + k + '"') + "</div>";
    };
    var sky = photoOn() ? photoCss() : "url(" + (theme().wall ? "walls/" + theme().wall + ".jpg" : "garden/sky-" + theme().k + ".svg") + ")";
    var vines = '<span class="pics-h">Vine</span><div class="pics vines">' + VINES.concat([["none", "None"]]).map(function (v) {
      var on = v[0] === (P.vine ? vineStyle() : "none");
      return '<button type="button" class="pic" data-vine="' + v[0] + '" aria-pressed="' + on + '" style="--pos:50% 30%;--pic:' + sky + (v[0] === "none" ? "" : ";--vine:" + (vineUrl(v[0]) || "none")) +
        '"><span class="pic-l"><b>' + v[1] + '</b></span><span class="pic-on" style="background:var(--pri)">' + ic("check") + "</span></button>";
    }).join("") + "</div>";
    var garden = card(head("flower", "The garden") + vines + '<div style="margin-top:1rem">' + grow("fly", "Butterfly", "one visits now and then", "bfly") +
      grow("glow", "Fireflies", "drifting about", "ff") + grow("flower", "Breeze", "the vine sways a little", "sway") + "</div>", ' style="padding-bottom:.6rem"');
    var clock = card(head("clock", "Clock") + '<div class="seg" style="margin-top:1.2rem">' + [["12", "12 hour"], ["24", "24 hour"]].map(function (o) {
      return '<button type="button" data-clock="' + o[0] + '" aria-pressed="' + (P.clock === o[0]) + '"><span>' + o[1] + "</span></button>";
    }).join("") + "</div>");
    var about = card('<div class="head"><span class="head-l">' + ic("info") + "<b>MarsBar</b></span><span class=\"head-r\">" + esc(location.host) + "</span></div>" +
      '<span class="note" style="margin-top:.6rem">Settings here are kept on this phone. What you add to the shopping list and requests is marked Kit-Kat.</span>');
    D.paint($("settings"), top + sizes + fonts + colours + home + garden + clock + phoneCard() + about);
  }

  // ── her phone app (Modules/Server/phone-apps.nix) ─────────────────────────
  // In an Android browser: offer it. Inside the app (its user agent ends
  // "AsgardPhoneApp/<code>"): offer a newer build once the server has one.
  function phoneCard() {
    var A = CFG && CFG.phoneApp, ua = navigator.userAgent;
    if (!A) return "";
    var inApp = /AsgardPhoneApp\/(\d+)/.exec(ua);
    var get = '<a class="btn filled" style="margin-top:1.1rem" href="' + esc(A.file) + '" download>' + ic("dl") + "Download</a>";
    if (inApp) {
      if (+inApp[1] >= A.code) return "";
      return card(head("phone", "A new version of the app", "version " + esc(A.version)) +
        '<span class="note" style="margin-top:.6rem">Download it, open it from the notification and tap Update. Your settings stay.</span>' + get);
    }
    if (!/Android/i.test(ua)) return "";
    return card(head("phone", "MarsBar as an app") +
      '<span class="note" style="margin-top:.6rem">Its own icon and its own window, with no address bar. Download it, open it, and let your browser install it when Android asks. The app keeps its own settings, so pick your colours again there.</span>' + get);
  }

  var kept = JSON.stringify(P.look);
  function applyLook() {
    // The class brings a theme's colours and pictures; what she changed goes on top.
    // P.look keeps all that for index.html, to put up before the first paint.
    var c = look(), wears = c.made ? theme() : c, set = c.made ? tokens(c) : {};
    if (wears !== theme()) {
      set["--sky"] = "url(" + (theme().wall ? "walls/" + theme().wall + ".jpg" : "garden/sky-" + theme().k + ".svg") + ")";
      set["--solid"] = theme().wall ? "0.12" : "0";
    }
    if (photoOn()) delete set["--solid"];
    P.look = { k: wears.k, set: set };
    ["--h", "--pri", "--ter", "--sec", "--ok", "--sky", "--solid"].forEach(function (n) { if (set[n]) root.style.setProperty(n, set[n]); else root.style.removeProperty(n); });
    root.style.setProperty("--frame", P.vine ? vineUrl(vineStyle()) || "none" : "none");
    root.style.setProperty("--bloom", art(c, "bloom") || "none");
    THEMES.forEach(function (t) { root.classList.toggle("g-" + t.k, t === wears); });
    FONTS.forEach(function (f) { root.classList.toggle("hf-" + f.k, f.k === P.font); });
    if (!FONTS.some(function (f) { return f.k === P.font; })) root.classList.add("hf-plain");
    root.classList.toggle("own-photo", photoOn());
    if (photoOn()) {
      root.style.setProperty("--photo", photoCss());
      root.style.setProperty("--photo-pos", P.photoPos + "%");
      root.style.setProperty("--dim", P.photoDim);
    }
    root.classList.toggle("no-bfly", !P.bfly);
    root.classList.toggle("no-ff", !P.ff);
    root.classList.toggle("no-sway", !P.sway);
    root.classList.toggle("no-vine", !P.vine);
    root.setAttribute("data-text", textSize());
    root.style.setProperty("--glass", P.glass);
    var m = q('meta[name="theme-color"]');
    if (m) m.setAttribute("content", theme().base);
    if (JSON.stringify(P.look) !== kept) { kept = JSON.stringify(P.look); save(); }
  }

  // ── navigation ────────────────────────────────────────────────────────────
  var TABS = ["home", "lights", "shopping", "eclipse", "requests"], scrolls = {};
  function where() { return st.settings ? "settings" : st.view; }
  function apply(hash) {
    var before = where(), h = (hash || "").replace(/^#/, "");
    scrolls[before] = window.scrollY;
    st.settings = h === "settings";
    if (!st.settings && TABS.indexOf(h) >= 0) st.view = h;
    var v = where();
    each(".view", function (el) { el.hidden = el.getAttribute("data-view") !== v; });
    each("#navbar [data-tab]", function (b) {
      if (b.getAttribute("data-tab") === st.view) b.setAttribute("aria-current", "page"); else b.removeAttribute("aria-current");
    });
    root.classList.toggle("in-settings", st.settings);
    $("tb-cog").setAttribute("aria-pressed", String(st.settings));
    if (v !== before) {
      closePick();
      dirty.all = 1;
      if (raf) { cancelAnimationFrame(raf); raf = 0; }
      flush();
      window.scrollTo(0, scrolls[v] || 0);
    }
  }
  function nav(h, push) {
    if (location.hash === "#" + h) { apply(h); return; }
    if (push) history.pushState({ settings: 1 }, "", "#" + h);
    else history.replaceState(history.state, "", "#" + h);
    apply(h);
  }
  function closeSettings() {
    if (history.state && history.state.settings) history.back();
    else nav(st.view);
  }
  window.addEventListener("popstate", function () { apply(location.hash); });

  // ── input ─────────────────────────────────────────────────────────────────
  document.addEventListener("click", function (e) {
    var d = e.target && e.target.closest ? e.target.closest("[data-drop]") : null;
    if (d) { toggleDrop(d); return; }
    var t = e.target && e.target.closest ? e.target.closest("[data-tab],[data-go],#tb-cog,#scrim,[data-act],[data-pref],[data-col],[data-slot],[data-found],[data-eye],[data-vine],[data-theme],[data-font],[data-text-size],[data-clock],[data-bulb],[data-pick]") : null;
    if (!t) return;
    if (t.hasAttribute("data-tab")) {
      var tab = t.getAttribute("data-tab");
      if (tab === st.view && !st.settings) { window.scrollTo({ top: 0, behavior: "smooth" }); return; }
      return nav(tab);
    }
    if (t.hasAttribute("data-go")) return nav(t.getAttribute("data-go"));
    if (t.id === "tb-cog") return st.settings ? closeSettings() : nav("settings", true);
    if (t.id === "scrim") return closePick();
    if (t.hasAttribute("data-act")) {
      var a = t.getAttribute("data-act");
      if (a === "done") closeSettings();
      else if (a === "alloff") allOff();
      else if (a === "tvpp") tvPlayPause();
      else if (a === "edit") openPick();
      else if (a === "photo") { P.photo = true; save(); applyLook(); soon("settings"); }
      else if (a === "nophoto") dropPhoto();
      else if (a === "pickdone") closePick();
      return;
    }
    if (t.hasAttribute("data-pick")) return togglePick(t.getAttribute("data-pick"));
    if (t.hasAttribute("data-pref")) {
      var k = t.getAttribute("data-pref");
      P[k] = !P[k]; save(); applyLook();
      t.setAttribute("aria-checked", String(P[k]));
      return;
    }
    if (t.hasAttribute("data-vine")) {
      var vine = t.getAttribute("data-vine");
      P.vine = vine !== "none";
      if (P.vine) P.vineStyle = vine;
      save(); applyLook(); soon("settings");
      return;
    }
    if (t.hasAttribute("data-col")) {
      P.col = t.getAttribute("data-col");
      if (P.col === "own" && !P.own) read(eye.src || backdrop(), "", true);
      if (P.col === "own" && !P.own) P.own = { a: theme().a, b: theme().b, c: theme().c };
      applyLook(); save(); soon("settings");
      return;
    }
    if (t.hasAttribute("data-slot")) { eye.slot = t.getAttribute("data-slot"); soon("settings"); return; }
    if (t.hasAttribute("data-found")) { delete eye.at[eye.slot]; setOwn(t.getAttribute("data-found")); return; }
    if (t.hasAttribute("data-eye")) {
      var box = t.getBoundingClientRect(), x = clamp((e.clientX - box.left) / box.width, 0, 1), y = clamp((e.clientY - box.top) / box.height, 0, 1);
      if (!eye.px) return;
      eye.at[eye.slot] = [x, y];
      setOwn(spot(eye.px, x, y));
      return;
    }
    if (t.hasAttribute("data-theme")) { P.theme = t.getAttribute("data-theme"); P.photo = false; P.col = ""; applyLook(); save(); soon("settings"); return; }
    if (t.hasAttribute("data-font")) { P.font = t.getAttribute("data-font"); save(); applyLook(); soon("settings"); return; }
    if (t.hasAttribute("data-text-size")) {
      P.text = t.getAttribute("data-text-size"); save(); applyLook(); soon("settings");
      window.dispatchEvent(new Event("resize"));   // messages.js measures the top bar
      return;
    }
    if (t.hasAttribute("data-clock")) { P.clock = t.getAttribute("data-clock"); save(); st.minute = ""; soon("settings"); return; }
    if (t.hasAttribute("data-bulb")) { st.bulb = +t.getAttribute("data-bulb"); updateLights(); }
  });
  document.addEventListener("keydown", function (e) { if (e.key === "Escape") closePick(); });
  var glassT = 0;
  document.addEventListener("input", function (e) {
    var r = e.target;
    if (r && r.matches && r.matches(".slide input")) fillSlide(r);
    if (r && r.id === "set-photo") {
      P.photoPos = +r.value;
      root.style.setProperty("--photo-pos", P.photoPos + "%");
      clearTimeout(glassT);
      glassT = setTimeout(save, 300);
    }
    if (r && r.id === "set-glass") {
      P.glass = +r.value / 100;
      root.style.setProperty("--glass", P.glass);
      $("set-glass-v").textContent = r.value + "%";
      clearTimeout(glassT);
      glassT = setTimeout(save, 300);
    }
  });
  document.addEventListener("change", function (e) {
    var f = e.target;
    if (f && f.id === "set-file" && f.files && f.files[0]) { usePhoto(f.files[0]); f.value = ""; }
    if (f && f.id === "set-eye" && f.files && f.files[0]) { read(URL.createObjectURL(f.files[0]), "phone", true); f.value = ""; }
  });
  document.addEventListener("ha:state", function (e) {
    var d = e.detail || {};
    st.ha[d.entity] = d.state;
    soon("ha");
  });

  // ── the shared scripts ────────────────────────────────────────────────────
  function loadScript(src, data) {
    var s = document.createElement("script");
    s.src = src;
    Object.keys(data || {}).forEach(function (k) { if (data[k] !== false) s.setAttribute("data-" + k, data[k] === true ? "" : data[k]); });
    document.body.appendChild(s);
  }

  // ── start ─────────────────────────────────────────────────────────────────
  function start(cfg) {
    CFG = cfg;
    buildLights();
    buildHomeLights();
    buildWatch();
    // lights.js opens the Home Assistant stream once it sees the switches.
    loadScript("lights.js", { api: "ha" });
    loadScript("eclipse.js", { api: "eclipse-api", jellyfin: jf() });
    // read-only: a speed test pauses the downloads, so that is rock's call
    loadScript("net.js", { api: "net-api", readonly: true });
    // what she adds is stamped Kit-Kat, as it always was on MarsBar
    loadScript("shopping.js", { api: "shop-api", who: "Kit-Kat" });
    loadScript("requests.js", { api: "req-api", who: "Kit-Kat" });
    // the little messages to and from rock: a bar in the top bar, like his
    loadScript("messages.js", { api: "msg-api", who: "Kit-Kat", them: "Rock", call: "My Honey ❤️", into: "tb-msg" });
    soon();
  }

  applyLook();
  apply(location.hash || "#home");
  // Home's On the TV, from the same stream as the Eclipse tab (mux.js carries both down one connection).
  D.stream("eclipse-api/events", { tv: function (d) { st.tv = d; soon("tv"); } });

  fetch("config.json", { cache: "no-store" }).then(function (r) { if (!r.ok) throw new Error("HTTP " + r.status); return r.json(); }).then(start).catch(function () {
    $("home-lights").innerHTML = card(empty("Couldn't load the lights (config.json). Pull down to try again.", "info"));
    $("lights").innerHTML = $("home-lights").innerHTML;
  });

  setInterval(function () { soon("top"); }, 5000);
  document.addEventListener("visibilitychange", function () { if (!document.hidden) { st.minute = ""; dirty.all = 1; soon(); } });
})();
