// minecraft.js — the Minecraft drop-down at the foot of the app's Server tab,
// drawn from minecraft-panel's /events stream
// (Resources/Minecraft-Panel/minecraft-panel.py, :9559, through the app's
// /mc-api mount). Moved here from the admin Glance's Minecraft page when the
// app replaced it; MarsBar has no Minecraft card. One block per server, in
// name order:
//
//   the hero    running / starting / saving / failed…, what it runs, for how
//               long, how many are on (the game's own status ping: the unit
//               says "active" the moment the container starts, only the ping
//               says players can join)
//   addresses   what friends type — the home's public IP, from the last speed
//               test — and the tailnet one; Copy each, and Test: a ping
//               through the public address, which answers only if the router
//               forwards the port
//   load        players, memory against the container's cap, CPU, ping
//   buttons     Start · Stop · Restart · Back up now. Stop and Restart want a
//               second tap while anyone is on.
//   console     one server command at a time (say, op, whitelist…) and its answer
//   folds       Log (opens by itself while it starts or fails), Mods (the jars,
//               and all of them as a zip to hand to players), Backups
//
// Restore is deliberately NOT a button: it replaces a world. On Asgard,
// `minecraft restore NAME latest` does it and keeps the old one aside.
// Colours are the picture's roles only (minecraft.css), so each theme recolours it.
(function () {
  "use strict";
  var D = window.Dash;
  if (!D) return;
  var esc = D.esc;
  var me = document.currentScript, cfg = (me && me.dataset) || {};
  var API = cfg.api || D.api(cfg.apiPort || "9559");
  var st = null, queued = false;

  // per server, by name
  var arm = {}, busy = {}, reply = {}, sending = {}, probing = {}, copied = {};
  // Which folds are open: remembered per browser. The log also opens by itself
  // while a server is in trouble, until it is toggled by hand on this visit.
  var FOLDS = "mc-folds", folds = {}, touched = {};
  try { folds = JSON.parse(localStorage.getItem(FOLDS) || "{}") || {}; } catch (_) { folds = {}; }
  function keepFolds() { try { localStorage.setItem(FOLDS, JSON.stringify(folds)); } catch (_) {} }

  var PHASE = {
    up:         { w: "Running",                 c: "ok" },
    starting:   { w: "Starting",                c: "go" },
    restarting: { w: "Crashed — restarting",    c: "bad" },
    deaf:       { w: "Running, not answering",  c: "warn" },
    stopping:   { w: "Stopping",                c: "go" },
    saving:     { w: "Stopped — backing up",    c: "go" },
    failed:     { w: "Failed",                  c: "bad" },
    // It exited cleanly as far as systemd saw, but its log says it crashed — a
    // mod that could not load is the usual reason. Without this it read "Off".
    crashed:    { w: "Crashed",                 c: "bad" },
    off:        { w: "Off",                     c: "off" }
  };
  var LOADER = { neoforge: "NeoForge", forge: "Forge", fabric: "Fabric", quilt: "Quilt", paper: "Paper", purpur: "Purpur", vanilla: "Vanilla" };
  var ICON = {
    start: '<path d="M8 5l11 7-11 7z"/>',
    stop: '<rect x="6" y="6" width="12" height="12" rx="2"/>',
    restart: '<path d="M20 12a8 8 0 1 1-2.34-5.66"/><path d="M20 4v5h-5"/>',
    backup: '<path d="M4 7h16v4H4zM6 11v8h12v-8M10 15h4"/>'
  };
  function ico(k) {
    return '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + ICON[k] + '</svg>';
  }

  function now() { return Date.now() / 1000; }
  function gb(b) { return b == null ? "–" : (b / 1073741824).toFixed(b >= 10737418240 ? 0 : 1) + " GB"; }
  function size(b) { return D.tb(b); }
  function hhmmss(t) { return new Date(t * 1000).toLocaleTimeString(undefined, { hour: "2-digit", minute: "2-digit", second: "2-digit" }); }
  function when(t) {
    var d = new Date(t * 1000);
    return d.toLocaleDateString(undefined, { weekday: "short", day: "numeric", month: "short" }) + " " +
      d.toLocaleTimeString(undefined, { hour: "numeric", minute: "2-digit" });
  }
  function players(s) { return s.ping ? s.ping.online : 0; }
  function running(s) { return s.phase === "up" || s.phase === "deaf" || s.phase === "starting" || s.phase === "restarting"; }
  function trouble(s) { return s.phase === "starting" || s.phase === "restarting" || s.phase === "failed" || s.phase === "deaf" || s.phase === "crashed"; }
  function addr(host, port) { return host + (+port === 25565 ? "" : ":" + port); }
  function what(s) {
    if (s.modpack) return s.modpack.site + " pack " + s.modpack.slug;
    var src = s.sources || {}, n = s.mods ? s.mods.jars.length : (src.modrinth || []).length + (src.curseforge || []).length;
    return (LOADER[s.loader] || s.loader) + " " + s.version + (n ? " · " + n + (n === 1 ? " mod" : " mods") : "");
  }
  function folded(n, k) {
    var key = n + ":" + k;
    if (k === "log" && !touched[key] && trouble(st.servers.filter(function (x) { return x.name === n; })[0] || {})) return true;
    return !!folds[key];
  }

  // ── pieces ──────────────────────────────────────────────────────────────────
  function hero(s) {
    var p = PHASE[s.phase] || PHASE.off, sub = [p.w];
    if (s.since && (s.phase === "up" || s.phase === "deaf")) sub.push("up " + D.dur(now() - s.since));
    else if (s.since && s.phase === "starting") sub.push(D.dur(now() - s.since) + " in");
    sub.push("Java " + s.java, s.memory + " GB heap");
    var on = s.ping, icon = s.ping && s.ping.icon;
    return '<div class="mc-hero">' +
      '<span class="mc-orb ' + p.c + '"' + (icon ? ' style="background-image:url(&quot;' + esc(icon) + '&quot;)"' : "") + '><i></i></span>' +
      '<div class="mc-id"><div class="mc-name">' + esc(s.name) + '<em>' + esc(what(s)) + '</em></div>' +
        '<div class="mc-sub"><b class="' + p.c + '">' + esc(sub[0]) + '</b>' + sub.slice(1).map(function (x) { return " · " + esc(x); }).join("") + '</div>' +
        '<div class="mc-motd">' + esc((on && on.motd) || s.motd) + '</div></div>' +
      '<div class="mc-count">' + (on ? '<b>' + on.online + '</b><span>of ' + on.max + ' on</span>' : '<b>–</b><span>' + (s.phase === "crashed" ? "down" : s.phase === "off" ? "off" : "players") + '</span>') + '</div>' +
    '</div>';
  }

  function warning(s) {
    var u = s.unit || {}, t = "";
    if (s.phase === "failed") t = "<b>It stopped with an error</b>" + (u.result && u.result !== "success" ? " (" + esc(u.result) + ")" : "") +
      ". The log below says why — on a modded server, most often a mod that needs another one.";
    else if (s.phase === "restarting") t = "<b>It keeps crashing</b> and systemd keeps restarting it" + (u.restarts ? " (" + u.restarts + " so far)" : "") + ". The log below says why.";
    else if (s.phase === "crashed") t = "<b>It crashed as it started</b> and stayed down. The log below says why — on a modded server, " +
      "most often a mod that needs another one. CurseForge mods do not bring their dependencies, so the missing one has to be added to the list by hand.";
    else if (s.phase === "deaf") t = "<b>It says it's running but doesn't answer</b> a ping on port " + s.port + " — frozen, or still loading a big world.";
    else if (s.phase === "starting" && s.since && now() - s.since > 120) t = "A first start installs the loader and downloads every mod — several minutes is normal. The log shows how far it is.";
    return '<div class="mc-alert' + (t ? (s.phase === "starting" ? " info" : s.phase === "deaf" ? " warn" : " bad") : " none") + '">' + t + '</div>';
  }

  function copyBtn(n, k, text) {
    var on = copied[n + k] > Date.now();
    return '<button type="button" class="mc-mini' + (on ? " done" : "") + '" data-mc-copy="' + esc(text) + '" data-mc-key="' + esc(n + k) + '">' + (on ? "Copied" : "Copy") + '</button>';
  }
  function addrs(s) {
    var h = '<div class="mc-addrs">', host = location.hostname;
    if (s.public) {
      var ip = st.publicIp, pr = s.probe, testing = probing[s.name];
      h += '<div class="mc-addr pub"><span class="mc-k">Friends type</span>' +
        (ip ? '<code>' + esc(addr(ip, s.port)) + '</code>' + copyBtn(s.name, "pub", addr(ip, s.port)) +
          '<button type="button" class="mc-mini" data-mc-probe="' + esc(s.name) + '"' + (testing || !running(s) ? " disabled" : "") + '>' + (testing ? "Testing" : "Test") + '</button>'
          : '<span class="mc-none">the home\'s public IP — not known until a speed test runs (Server → Network → Run now)</span>') +
        '</div>';
      if (pr && ip) {
        h += '<div class="mc-probe ' + (pr.ok ? "ok" : "bad") + '">' + (pr.ok
          ? "<b>Reachable</b> through the public address (" + pr.ms + " ms) — the port forward works. " + esc(D.ago(pr.at))
          : "<b>No answer</b> through the public address. From inside the house that is also what a router without NAT loopback does — try a phone on mobile data. " + esc(D.ago(pr.at))) + '</div>';
      }
    }
    h += '<div class="mc-addr"><span class="mc-k">On the tailnet</span><code>' + esc(addr(host, s.port)) + '</code>' + copyBtn(s.name, "ts", addr(host, s.port)) + '</div>';
    h += '<div class="mc-access">' + (s.public
      ? (s.whitelist ? "Open to the internet · whitelist on: only the players listed in minecraft-servers.nix"
        : '<b class="warn">No whitelist</b> — anyone who has the address can join (online mode: real Minecraft accounts only)')
      : "Tailnet only — friends without Tailscale can't reach it") + '</div>';
    return h + '</div>';
  }

  function stat(k, v, sub, cls, bar) {
    return '<div class="mc-stat' + (cls ? " " + cls : "") + '"><span class="mc-k">' + k + '</span><b>' + v + '</b>' +
      (bar != null ? '<span class="mc-bar"><i style="width:' + Math.round(D.clamp(bar, 0, 1) * 100) + '%"></i></span>' : "") +
      '<span class="mc-ss">' + sub + '</span></div>';
  }
  function stats(s) {
    var m = s.mem, on = s.ping, cap = m && m.cap, f = cap ? m.used / cap : null;
    return '<div class="mc-stats">' +
      stat("Players", on ? on.online + "<u>/" + on.max + "</u>" : "–", on ? (on.online ? "on now" : "nobody on") : running(s) ? "not answering yet" : "not running") +
      stat("Memory", m ? gb(m.used) : "–", m ? (cap ? "of " + gb(cap) + " cap" : "no cap") + " · " + s.memory + " GB heap" : "not running",
        f != null && f >= 0.9 ? "bad" : f != null && f >= 0.8 ? "warn" : "", f) +
      stat("CPU", s.cpu != null ? Math.round(s.cpu) + "<u>%</u>" : "–", s.cpu != null ? "of Asgard · " + (s.cpu * (st.cpus || 1) / 100).toFixed(1) + " cores" : "not running") +
      stat("Ping", on ? on.ms + "<u>ms</u>" : "–", on ? "version " + esc(on.version || s.version) : "status ping") +
    '</div>';
  }

  function who(s) {
    var on = s.ping;
    if (!on) return '<div class="mc-who none"></div>';
    var names = on.players || [], more = on.online - names.length;
    return '<div class="mc-who">' + (on.online
      ? names.map(function (p) { return '<span class="mc-p"><i></i>' + esc(p) + '</span>'; }).join("") +
        (more > 0 ? '<span class="mc-more">+' + more + ' more</span>' : "")
      : '<span class="mc-empty">Nobody on right now</span>') + '</div>';
  }

  function btn(n, act, label, on, extra) {
    var b = busy[n] && busy[n].act === act, a = arm[n] && arm[n].act === act && arm[n].until > Date.now();
    return '<button type="button" class="ag-btn mc-b-' + act + (b ? " busy" : "") + (a ? " armed" : "") + (extra || "") + '" data-mc-act="' + act + '" data-mc="' + esc(n) + '"' +
      (on && !b ? "" : " disabled") + '>' + ico(act) + '<span>' + (a ? "Tap again" : label) + '</span>' +
      (a ? '<small>' + players(st.servers.filter(function (x) { return x.name === n; })[0]) + ' on — they\'ll be kicked</small>' : "") + '</button>';
  }
  function actions(s) {
    var n = s.name, ph = s.phase, backing = s.backing;
    return '<div class="mc-actions">' +
      btn(n, "start", ph === "starting" || ph === "restarting" ? "Starting" : "Start", ph === "off" || ph === "failed" || ph === "crashed", " primary") +
      btn(n, "stop", ph === "stopping" || ph === "saving" ? "Stopping" : "Stop", ph === "up" || ph === "deaf" || ph === "starting" || ph === "restarting", " danger") +
      btn(n, "restart", "Restart", ph === "up" || ph === "deaf" || ph === "starting") +
      btn(n, "backup", backing ? "Backing up" : "Back up now", st.mounted !== false && !backing && ph !== "saving" && ph !== "stopping") +
    '</div>';
  }

  function consoleForm(s) {
    var up = s.phase === "up" || s.phase === "deaf", r = reply[s.name];
    return '<form class="mc-cmd" data-mc-form="' + esc(s.name) + '" autocomplete="off">' +
        '<span class="mc-slash" aria-hidden="true">/</span>' +
        '<input type="text" name="cmd" maxlength="300" spellcheck="false" autocapitalize="off" enterkeyhint="send" aria-label="Server command"' +
          ' placeholder="' + (up ? "say hello · op Steve · whitelist add Alex · list" : "the console opens once the server is up") + '"' + (up ? "" : " disabled") + '>' +
        '<button type="submit" class="ag-pill"' + (up && !sending[s.name] ? "" : " disabled") + '>' + (sending[s.name] ? "Sending" : "Send") + '</button>' +
      '</form>' +
      '<div class="mc-reply' + (r ? (r.ok ? "" : " bad") : " none") + '">' + (r
        ? '<span class="mc-rq">/' + esc(r.cmd || "") + '</span><pre>' + esc(r.out || (r.ok ? "(no answer — done)" : "failed")) + '</pre>'
        : "") + '</div>';
  }

  function fold(n, k, title, end, body) {
    var open = folded(n, k);
    return '<div class="mc-fold' + (open ? " open" : "") + '">' +
      '<button type="button" class="mc-fold-h" data-mc-fold="' + esc(n + ":" + k) + '" aria-expanded="' + open + '">' +
        '<i class="mc-chev" aria-hidden="true"></i>' + title + '<span>' + end + '</span></button>' +
      (open ? '<div class="mc-fold-b">' + body() + '</div>' : "") + '</div>';
  }
  function logBody(s) {
    if (!s.log || !s.log.length) return '<div class="mc-dim">Nothing logged yet.</div>';
    // column-reverse: newest last on screen, and the box stays scrolled to it.
    return '<ol class="mc-log">' + s.log.slice().reverse().map(function (l) {
      var t = l[1], c = l[2] <= 3 || /\/(ERROR|FATAL)\]|Exception|^Error/.test(t) ? "e" : l[2] === 4 || /\/WARN\]/.test(t) ? "w" : /Done \([0-9.,]+s\)!/.test(t) ? "ok" : "";
      return '<li' + (c ? ' class="' + c + '"' : "") + '><time>' + hhmmss(l[0]) + '</time><span>' + esc(t) + '</span></li>';
    }).join("") + '</ol>';
  }
  function modsBody(s) {
    var m = s.mods, src = s.sources || {}, h = "";
    src = { modrinth: src.modrinth || [], curseforge: src.curseforge || [] };
    var from = [];
    if (s.modpack) from.push("the " + esc(s.modpack.site) + " pack <code>" + esc(s.modpack.slug) + "</code>");
    if (src.modrinth.length) from.push("Modrinth: " + src.modrinth.map(function (x) { return "<code>" + esc(x) + "</code>"; }).join(" "));
    if (src.curseforge.length) from.push("CurseForge: " + src.curseforge.map(function (x) { return "<code>" + esc(x) + "</code>"; }).join(" "));
    if (from.length) h += '<div class="mc-dim">Asked for in minecraft-servers.nix — ' + from.join(" · ") + '</div>';
    if (!m) return h + '<div class="mc-dim">No mods folder yet: the first start makes it.</div>';
    if (!m.jars.length) return h + '<div class="mc-dim">No mod jars installed.</div>';
    h += '<ul class="mc-jars">' + m.jars.map(function (j) { return '<li><span>' + esc(j.n) + '</span><em>' + size(j.s) + '</em></li>'; }).join("") + '</ul>';
    return h + '<div class="mc-jar-foot"><span>Players need the same, in a ' + esc((LOADER[s.loader] || s.loader) + " " + s.version) +
      ' instance — plus any client-side extras they like.</span><a class="ag-pill" href="' + API + '/mods/' + encodeURIComponent(s.name) + '.zip" download>Download all (' + size(m.size) + ' zip)</a></div>';
  }
  function backupsBody(s) {
    var b = s.backups || { count: 0, list: [] }, h = "";
    if (st.mounted === false) h += '<div class="mc-alert bad"><b>The data drive isn\'t mounted</b> — no backups are being made (they would land on the NVMe).</div>';
    if (!b.count) h += '<div class="mc-dim">None yet — the first is made when the server stops, or tonight at 04:41.</div>';
    else h += '<ul class="mc-baks">' + b.list.map(function (x) {
      return '<li><span>' + esc(when(x.t)) + '</span><em>' + D.ago(x.t) + '</em><b>' + size(x.s) + '</b></li>';
    }).join("") + '</ul>';
    return h + '<div class="mc-dim">Kept: the newest 14, on the 8 TB drive. Every stop and every night at 04:41 adds one. To put one back: <code>minecraft restore ' + esc(s.name) + ' latest</code> on Asgard — it keeps the world it replaces.</div>';
  }

  function server(s) {
    var b = s.backups, m = s.mods, n = s.name, logEnd = s.log && s.log.length ? "last " + D.ago(s.log[s.log.length - 1][0]) : "";
    return '<section class="mc-srv p-' + s.phase + '" data-mc-srv="' + esc(n) + '">' +
      hero(s) + warning(s) + addrs(s) + stats(s) + who(s) + actions(s) + consoleForm(s) +
      '<div class="mc-folds">' +
        fold(n, "log", "Log", logEnd, function () { return logBody(s); }) +
        fold(n, "mods", "Mods", m ? m.jars.length + (m.jars.length === 1 ? " jar · " : " jars · ") + size(m.size) : "none yet", function () { return modsBody(s); }) +
        fold(n, "backups", "Backups", s.backing ? "backing up now" : b && b.count ? "last " + D.ago(b.list[0].t) + " · " + b.count + " kept · " + size(b.total) : "none yet", function () { return backupsBody(s); }) +
      '</div>' +
    '</section>';
  }

  function render() {
    queued = false;
    var el = D.$("mc");
    if (!el || !st) return;
    var nowMs = Date.now();
    Object.keys(busy).forEach(function (n) { if (busy[n].until < nowMs) delete busy[n]; });
    D.paint(el, '<div class="mc">' + (st.servers.length ? st.servers.map(server).join("")
      : '<div class="mc-dim">No servers — add one in Modules/Server/minecraft-servers.nix.</div>') + '</div>');
  }
  function soon() { if (!queued) { queued = true; requestAnimationFrame(render); } }
  setInterval(function () { if (st) soon(); }, 15000); // the "up 3h", "2m ago" read-outs

  function byName(n) { return st && st.servers.filter(function (x) { return x.name === n; })[0]; }

  function act(n, a) {
    busy[n] = { act: a, until: Date.now() + 20000, from: (byName(n) || {}).phase };
    delete arm[n];
    soon();
    D.post(API + "/" + a + "/" + encodeURIComponent(n)).then(function (j) {
      if (!j || !j.ok) { delete busy[n]; reply[n] = { ok: false, cmd: a, out: (j && (j.error || j.out)) || "refused" }; }
      soon();
    }).catch(function () { delete busy[n]; reply[n] = { ok: false, cmd: a, out: "couldn't reach minecraft-panel" }; soon(); });
  }

  function copy(text, key) {
    function shown(ok) { if (ok) { copied[key] = Date.now() + 1600; setTimeout(soon, 1700); } soon(); }
    function fallback() {
      // Clipboard API needs a secure context, and this page is plain http.
      var ta = document.createElement("textarea"), ok = false;
      ta.value = text; ta.setAttribute("readonly", "");
      ta.style.position = "fixed"; ta.style.opacity = "0"; ta.style.top = "0";
      document.body.appendChild(ta); ta.select();
      try { ok = document.execCommand("copy"); } catch (_) { ok = false; }
      document.body.removeChild(ta);
      shown(ok);
    }
    if (navigator.clipboard && window.isSecureContext) navigator.clipboard.writeText(text).then(function () { shown(true); }, fallback);
    else fallback();
  }

  D.ready("#mc", function () {
    D.stream(API + "/events", {
      init: function (d) { st = d; soon(); },
      state: function (d) {
        st = d;
        // A button's spinner stops once its server has moved on from where it was.
        Object.keys(busy).forEach(function (n) {
          var s = byName(n);
          if (!s || s.phase !== busy[n].from || (busy[n].act === "backup" && s.backing)) delete busy[n];
        });
        soon();
      }
    }, "mc-live");

    document.addEventListener("click", function (e) {
      var t = e.target && e.target.closest ? e.target.closest("[data-mc-act], [data-mc-copy], [data-mc-probe], [data-mc-fold]") : null;
      if (!t || !st || t.disabled) return;
      if (t.hasAttribute("data-mc-fold")) {
        var k = t.getAttribute("data-mc-fold"), n0 = k.split(":")[0];
        folds[k] = !folded(n0, k.split(":")[1]);
        touched[k] = true;
        keepFolds();
        return soon();
      }
      if (t.hasAttribute("data-mc-copy")) return copy(t.getAttribute("data-mc-copy"), t.getAttribute("data-mc-key"));
      if (t.hasAttribute("data-mc-probe")) {
        var pn = t.getAttribute("data-mc-probe");
        probing[pn] = true; soon();
        D.post(API + "/probe/" + encodeURIComponent(pn)).catch(function () {}).then(function () { delete probing[pn]; soon(); });
        return;
      }
      var n = t.getAttribute("data-mc"), a = t.getAttribute("data-mc-act"), s = byName(n);
      if (!s) return;
      // Kicking people off wants a second tap within 4 s.
      if ((a === "stop" || a === "restart") && players(s) > 0 && !(arm[n] && arm[n].act === a && arm[n].until > Date.now())) {
        arm[n] = { act: a, until: Date.now() + 4000 };
        setTimeout(soon, 4100);
        return soon();
      }
      act(n, a);
    });

    document.addEventListener("submit", function (e) {
      var f = e.target && e.target.closest ? e.target.closest("form[data-mc-form]") : null;
      if (!f) return;
      e.preventDefault();
      var n = f.getAttribute("data-mc-form"), input = f.querySelector("input"), cmd = (input.value || "").trim().replace(/^\//, "");
      if (!cmd || sending[n]) return;
      sending[n] = true; soon();
      fetch(API + "/cmd/" + encodeURIComponent(n), { method: "POST", headers: { "X-Dash": "1", "Content-Type": "text/plain" }, body: cmd })
        .then(function (r) { return r.json().catch(function () { return { ok: false, out: "HTTP " + r.status }; }); })
        .then(function (j) {
          reply[n] = { ok: !!j.ok, cmd: j.cmd || cmd, out: j.out || j.error || "" };
          if (j.ok) input.value = "";
        })
        .catch(function () { reply[n] = { ok: false, cmd: cmd, out: "couldn't reach minecraft-panel" }; })
        .then(function () { sending[n] = false; soon(); });
    });
  });
})();
