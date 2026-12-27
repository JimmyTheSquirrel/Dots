// ════════════════════════════════════════════════════════════════════════════
// app.js — the Asgard phone app: five tabs (Home, Server, House, Eclipse,
// Lists) and Settings, drawn live from the backends Glance already uses, all
// through this app's own origin (asgard-app.py proxies them; mux.js carries
// every stream down one connection).
//
// What draws what:
//   Home, Server, House, Settings, the top bar   this file
//   the lights' switches, swatches and sliders  lights.js (shared, unchanged):
//                                               this file writes the markup
//                                               with its data-ha-* contract
//                                               and lights.js owns their state
//   Eclipse                                     eclipse.js (shared, unchanged)
//   the Minecraft drop-down (Server)            minecraft.js (the old Glance
//                                               page's, moved here)
//   Lists                                       shopping.js, requests.js (shared)
//
// Streams (Dash.stream → mux.js → /app-api/mux):
//   /stats-api/stream     asgard-stats: CPU, memory, temps, fans, drives,
//                         Jellyfin streams, SABnzbd — every 2 s
//   /net-api/events       network-panel: throughput every 1 s, latency,
//                         speed tests and their history
//   /eclipse-api/events   eclipse-control: Wolf's streams, for Home's Watching
//   /mc-api/events        minecraft-panel: the Minecraft drop-down's summary
//                         line (minecraft.js draws the rest), only while a
//                         server is set up
//   /ha/events            (opened by lights.js) every watched HA entity, read
//                         here from its `ha:state` events
// Fetched while their screen is open:
//   /app-api/services     every service and the containers, every minute
//   /ts-api/status        the tailnet, every minute
//   /ha/history           24 h of every plug's draw, every five minutes
//   /net-api/history?day= one day's speed tests, when that day is opened
//
// Rendering: every view is a string of HTML morphed into place by
// Dash.paint (only what changed is touched), batched to one pass a frame and
// only for the screen that is showing. House is the exception: its controls
// belong to lights.js, so it is built once and then only its text and the
// parts without controls are repainted.
//
// This is rock's dashboard: it replaced the admin Glance at asgard:8888, so
// what it adds to the shared lists is stamped "Rock", and the requests list
// opens as Kit-Kat's list with Copy. Kit-Kat has MarsBar (marsbar:1111).
//
// Every URL here is relative to the page's folder.
//
// Settings live in localStorage ("asgard-app"), per phone.
// ════════════════════════════════════════════════════════════════════════════
(function () {
  "use strict";
  var D = window.Dash;
  if (!D) return;
  var esc = D.esc, root = document.documentElement;
  function $(id) { return document.getElementById(id); }
  function each(sel, fn, el) { Array.prototype.forEach.call((el || document).querySelectorAll(sel), fn); }

  // ── settings, per phone ────────────────────────────────────────────────────
  var KEY = "asgard-app";
  // watching … tailnet: what Home shows (Settings → Home page). Past Network,
  // all off: Home stays as rock likes it until he turns one on (2026-12-11).
  var DEF = { theme: "cove", glass: 0.55, text: "m", rain: true, temp: "c", speed: "mbit", clock: "12", watching: true, network: true,
    lights: false, services: false, downloads: false, drives: false, power: false, tailnet: false };
  var P = (function () {
    var s = {}, o = {};
    try { s = JSON.parse(localStorage.getItem(KEY) || "{}") || {}; } catch (e) { s = {}; }
    Object.keys(DEF).forEach(function (k) { o[k] = s[k] !== undefined ? s[k] : DEF[k]; });
    return o;
  })();
  function save() { try { localStorage.setItem(KEY, JSON.stringify(P)); } catch (e) { /* private window */ } }

  // The pictures: a new one is walls/<k>.jpg, a line here and a .th-<k> in app.css.
  var THEMES = [
    { k: "cove", name: "Cove", pri: "#a9c7c1", onpri: "#14302c", sec: "#bfcac6", ter: "#b6c6d4", fg: "#e8eceb", surf: "rgba(14,21,23,.62)", base: "#0e1719", pos: "50% 52%" },
    { k: "autumn", name: "Autumn", pri: "#f2ab84", onpri: "#4a1f0a", sec: "#e2c48e", ter: "#93cbc9", fg: "#f4e8e1", surf: "rgba(30,16,12,.6)", base: "#1d0f0b", pos: "50% 22%" },
    { k: "jungle", name: "Jungle", pri: "#8fcad3", onpri: "#003640", sec: "#a9c6a3", ter: "#e3d4a6", fg: "#e5eff0", surf: "rgba(6,22,26,.6)", base: "#071a1e", pos: "50% 40%" },
    { k: "aurora", name: "Aurora", pri: "#7fdcb5", onpri: "#00382a", sec: "#c9d08c", ter: "#f0b27c", fg: "#e6f0ea", surf: "rgba(7,19,16,.6)", base: "#07140f", pos: "50% 45%" },
    { k: "lavender", name: "Lavender", pri: "#c9b8ec", onpri: "#2f2350", sec: "#f0c39a", ter: "#96c6cf", fg: "#eeeaf3", surf: "rgba(19,19,32,.6)", base: "#12131f", pos: "50% 62%" },
    { k: "sunset", name: "Sunset", pri: "#ffa694", onpri: "#551a10", sec: "#f3c288", ter: "#8fd0cb", fg: "#f8e9e6", surf: "rgba(36,14,20,.6)", base: "#210d12", pos: "50% 55%" },
    { k: "starry", name: "Starry", pri: "#a5c9ea", onpri: "#12324b", sec: "#f2cdb8", ter: "#c3bfe8", fg: "#e9eaf2", surf: "rgba(20,20,31,.6)", base: "#12121c", pos: "50% 45%" },
    { k: "neon", name: "Neon", pri: "#86b8ff", onpri: "#04285a", sec: "#a9bad0", ter: "#f3a0d0", fg: "#e6ecf6", surf: "rgba(10,15,25,.6)", base: "#080c14", pos: "50% 25%" },
    { k: "jellyfish", name: "Jellyfish", pri: "#f5b1b8", onpri: "#4f1c28", sec: "#b3b9ec", ter: "#f0cc8f", fg: "#f3e9ef", surf: "rgba(23,18,38,.6)", base: "#141022", pos: "50% 18%" },
    { k: "snow", name: "Snow", pri: "#f2bda6", onpri: "#4a2415", sec: "#b9c3e2", ter: "#d3b5d2", fg: "#f2ebec", surf: "rgba(30,24,32,.6)", base: "#1a151c", pos: "50% 45%" },
    { k: "pines", name: "Pines", pri: "#dcc275", onpri: "#3a2d00", sec: "#a9c4bb", ter: "#e0a987", fg: "#eeece2", surf: "rgba(19,24,19,.6)", base: "#11150f", pos: "50% 70%" },
    { k: "clouds", name: "Clouds", pri: "#9ccbf0", onpri: "#07334f", sec: "#f1c5a3", ter: "#f0a095", fg: "#eaeff3", surf: "rgba(14,25,35,.6)", base: "#0d1720", pos: "50% 62%" }
  ];
  function theme() { return THEMES.filter(function (t) { return t.k === P.theme; })[0] || THEMES[0]; }

  // ── line icons (24 grid) ───────────────────────────────────────────────────
  var LI = {
    home: '<path d="M3.5 10.5L12 3.5l8.5 7"/><path d="M5.5 9v11h13V9"/><path d="M10 20v-5.5h4V20"/>',
    home2: '<path d="M3.5 11L12 4l8.5 7"/><path d="M6 9.5V20h12V9.5"/>',
    server: '<rect x="3.5" y="4" width="17" height="7" rx="2"/><rect x="3.5" y="13" width="17" height="7" rx="2"/><path d="M7.5 7.5h.01M7.5 16.5h.01"/>',
    bulb: '<path d="M9.5 18h5M10.5 21h3"/><path d="M12 3a6 6 0 0 0-3.6 10.8c.7.6 1.1 1.3 1.1 2.2h5c0-.9.4-1.6 1.1-2.2A6 6 0 0 0 12 3z"/>',
    tv: '<rect x="3" y="5" width="18" height="12" rx="2"/><path d="M8 21h8M12 17v4"/>',
    cpu: '<rect x="6" y="6" width="12" height="12" rx="2"/><rect x="9.5" y="9.5" width="5" height="5" rx="1"/><path d="M9 3v3M15 3v3M9 18v3M15 18v3M3 9h3M3 15h3M18 9h3M18 15h3"/>',
    drive: '<rect x="3" y="13" width="18" height="7" rx="2"/><path d="M5 13.5L7.6 5h8.8l2.6 8.5"/><path d="M7 16.5h.01M10.5 16.5h.01"/>',
    wifi: '<path d="M2.5 9a14 14 0 0 1 19 0"/><path d="M5.5 12.5a9.5 9.5 0 0 1 13 0"/><path d="M8.7 16a5 5 0 0 1 6.6 0"/><path d="M12 19.5h.01"/>',
    down: '<path d="M12 4v15"/><path d="M6.5 13.5L12 19l5.5-5.5"/>',
    up: '<path d="M12 20V5"/><path d="M6.5 10.5L12 5l5.5 5.5"/>',
    play: '<path d="M8 5v14l11-7z"/>',
    pause: '<path d="M8 5v14M16 5v14"/>',
    mesh: '<circle cx="5.5" cy="6" r="2"/><circle cx="18.5" cy="6" r="2"/><circle cx="12" cy="18.5" r="2"/><circle cx="12" cy="11" r="2"/><path d="M7.3 7l3 2.6M16.7 7l-3 2.6M12 13v3.5"/>',
    box: '<path d="M12 3l8 4.5v9L12 21l-8-4.5v-9z"/><path d="M12 12l8-4.5M12 12L4 7.5M12 12v9"/>',
    bolt: '<path d="M13 3L5 13.5h6L10 21l8-10.5h-6z"/>',
    check: '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
    drop: '<path d="M12 3.5s6 6.4 6 10.5a6 6 0 0 1-12 0c0-4.1 6-10.5 6-10.5z"/>',
    fan: '<circle cx="12" cy="12" r="1.8"/><path d="M12 10.2C11 6 12.5 3.5 15 4.2c2 .6 1.3 3.8-3 6zM13.6 12.9c3.9 1.6 5.4 4.2 3.5 5.9-1.5 1.4-4-.8-3.5-5.9zM10.4 12.9c-3.3 2.6-6.3 2.4-6.6-.1-.2-2.1 3-2.8 6.6.1z"/>',
    mem: '<rect x="3" y="7" width="18" height="10" rx="1.5"/><path d="M7 10.5v3M11 10.5v3M15 10.5v3M7 17v2.5M12 17v2.5M17 17v2.5"/>',
    speed: '<path d="M4 17a8 8 0 1 1 16 0"/><path d="M12 17l4-5"/>',
    clock: '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>',
    chev: '<path d="M9 6l6 6-6 6"/>',
    back: '<path d="M15 6l-6 6 6 6"/>',
    power: '<path d="M12 3v8"/><path d="M6.4 7a8 8 0 1 0 11.2 0"/>',
    restart: '<path d="M4 12a8 8 0 1 0 2.4-5.7"/><path d="M4 4v4.5h4.5"/>',
    pad: '<path d="M7.5 7h9a4.5 4.5 0 0 1 4.4 5.4l-.9 4.3a2.3 2.3 0 0 1-4 1L14 15.5h-4L8 17.7a2.3 2.3 0 0 1-4-1l-.9-4.3A4.5 4.5 0 0 1 7.5 7z"/><path d="M7.5 10v3M6 11.5h3M15.5 11h.01M17.5 12.5h.01"/>',
    phone: '<rect x="7" y="3" width="10" height="18" rx="2.5"/><path d="M11 18h2"/>',
    monitor: '<rect x="3" y="4" width="18" height="12" rx="2"/><path d="M9 20h6M12 16v4"/>',
    plug: '<path d="M9 3v5M15 3v5"/><path d="M6.5 8h11v3a5.5 5.5 0 0 1-11 0z"/><path d="M12 16.5V21"/>',
    globe: '<circle cx="12" cy="12" r="8.5"/><path d="M3.5 12h17M12 3.5c2.5 2.4 3.6 5.2 3.6 8.5s-1.1 6.1-3.6 8.5c-2.5-2.4-3.6-5.2-3.6-8.5s1.1-6.1 3.6-8.5z"/>',
    cloud: '<path d="M7 17a4.5 4.5 0 0 1-.6-9 6 6 0 0 1 11.5 1.6A3.8 3.8 0 0 1 17.5 17z"/><path d="M9 20l1-2M13 21l1-2.5"/>',
    palette: '<path d="M12 3a9 9 0 0 0 0 18c1.2 0 1.8-.9 1.4-1.9-.5-1.2.3-2.4 1.6-2.4H17a4 4 0 0 0 4-4c0-5.2-4-9.7-9-9.7z"/><path d="M7.5 11.5h.01M10 7.5h.01M14.5 7.5h.01"/>',
    stream: '<path d="M3 8V6a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-6"/><path d="M3 12a8 8 0 0 1 8 8M3 16a4 4 0 0 1 4 4M3 20h.01"/>',
    type: '<path d="M5 7V5h14v2M12 5v14M9 19h6"/>',
    sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2.5v2M12 19.5v2M4.6 4.6l1.4 1.4M18 18l1.4 1.4M2.5 12h2M19.5 12h2M4.6 19.4L6 18M18 6l1.4-1.4"/>',
    lock: '<rect x="5" y="10.5" width="14" height="10" rx="2"/><path d="M8 10.5V8a4 4 0 0 1 8 0v2.5"/>',
    spark: '<path d="M12 3v18M4.2 7.5l15.6 9M4.2 16.5l15.6-9"/>',
    user: '<circle cx="12" cy="8" r="4"/><path d="M4.5 20.5a7.5 7.5 0 0 1 15 0"/>',
    dl: '<path d="M12 4v11"/><path d="M7 10.5l5 5 5-5"/><path d="M5 20h14"/>',
    info: '<circle cx="12" cy="12" r="8.5"/><path d="M12 11v5.5M12 7.5h.01"/>'
  };
  function ic(n) { return '<svg class="i" viewBox="0 0 24 24" aria-hidden="true">' + (LI[n] || "") + "</svg>"; }

  // ── formatting ────────────────────────────────────────────────────────────
  var DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
  var MON = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
  function pad(n) { return (n < 10 ? "0" : "") + n; }
  function num(v) { var n = parseFloat(v); return isFinite(n) ? n : null; }
  function clamp(v, a, b) { return Math.max(a, Math.min(b, v)); }
  function hm(d) {
    var h = d.getHours(), m = d.getMinutes();
    return P.clock === "24" ? pad(h) + ":" + pad(m) : (h % 12 || 12) + ":" + pad(m) + " " + (h < 12 ? "am" : "pm");
  }
  function ymd(d) { return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate()); }
  function dayWord(key, long) {
    var t = new Date(), y = new Date(t.getFullYear(), t.getMonth(), t.getDate() - 1);
    if (key === ymd(t)) return "Today";
    if (key === ymd(y)) return "Yesterday";
    var p = key.split("-"), d = new Date(+p[0], +p[1] - 1, +p[2]);
    return long ? DAYS[d.getDay()] + " " + d.getDate() + " " + MON[d.getMonth()] : DAYS[d.getDay()].slice(0, 3) + " " + d.getDate() + " " + MON[d.getMonth()];
  }
  function deg(c) { return c == null ? "–" : String(Math.round(P.temp === "f" ? c * 9 / 5 + 32 : c)); }
  function rate(mbit) { return mbit == null ? "–" : D.mbps(P.speed === "mbyte" ? mbit / 8 : mbit); }
  function rateU() { return P.speed === "mbyte" ? "MB/s" : "Mb/s"; }
  function gib(b) { return b == null ? "–" : (b / 1073741824).toFixed(1); }
  function upFor(s) {
    if (s == null) return "";
    var d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60);
    return d ? d + " d " + h + " h" : h ? h + " h " + m + " min" : m + " min";
  }
  function left(s) {
    if (s == null) return "";
    var h = Math.floor(s / 3600), m = Math.round(s % 3600 / 60);
    return h ? h + " h " + m + " min" : m + " min";
  }
  function ago(ms) {
    var s = (Date.now() - ms) / 1000;
    return s < 60 ? "just now" : s < 5400 ? Math.round(s / 60) + " min ago" : s < 172800 ? Math.round(s / 3600) + " h ago" : Math.round(s / 86400) + " days ago";
  }
  function money(x) { return x == null ? "–" : "$" + (x < 100 ? x.toFixed(2) : Math.round(x).toLocaleString()); }
  function lvl(v, warn, bad) { return v == null ? "ok" : v >= bad ? "bad" : v >= warn ? "warn" : "ok"; }
  function hue(level, ok) { return level === "bad" ? "var(--bad)" : level === "warn" ? "var(--warn)" : ok; }

  // ── drawing atoms ─────────────────────────────────────────────────────────
  // A ring as in the design: the arc, then a gap, then the track.
  function ring(frac, size, sw, color, inner) {
    frac = clamp(frac || 0, 0, 1);
    var c = size / 2, r = (size - sw) / 2, circ = 2 * Math.PI * r, on = circ * frac;
    var g = frac > 0 && frac < 1 ? sw * 1.5 : 0, rot = ' transform="rotate(-90 ' + c + " " + c + ')"';
    var tr = frac < 1 ? '<circle cx="' + c + '" cy="' + c + '" r="' + r.toFixed(2) + '" stroke-width="' + sw + '" stroke-dasharray="' +
      Math.max(0, circ - on - 2 * g).toFixed(2) + " " + circ.toFixed(2) + '" stroke-dashoffset="' + (-(on + g)).toFixed(2) + '"' + rot + ' style="stroke:var(--track)"></circle>' : "";
    var a = frac > 0 ? '<circle cx="' + c + '" cy="' + c + '" r="' + r.toFixed(2) + '" stroke-width="' + sw + '" stroke-dasharray="' + on.toFixed(2) + " " +
      circ.toFixed(2) + '"' + rot + ' style="stroke:' + color + '"></circle>' : "";
    return '<div class="ring" style="width:' + size / 10 + "rem;height:" + size / 10 + 'rem"><svg viewBox="0 0 ' + size + " " + size +
      '" width="100%" height="100%" aria-hidden="true">' + tr + a + '</svg><div class="ring-in">' + inner + "</div></div>";
  }
  function gauge(o) {
    var size = o.size || 64, l = o.lvl || "ok";
    var inner = '<span class="ring-n">' + o.num + "<small>" + (o.unit || "") + "</small></span>" + (o.sub ? '<span class="ring-s">' + o.sub + "</span>" : "");
    return '<div class="gauge' + (l !== "ok" ? " " + l : "") + '">' + ring(o.frac, size, o.sw || 6, hue(l, o.color), inner) +
      '<span class="gauge-l">' + o.label + "</span>" + (o.foot ? '<span class="gauge-s">' + o.foot + "</span>" : "") + "</div>";
  }
  function bar(pct, cls, thick) {
    return '<div class="bar' + (thick ? " thick" : "") + '"><i class="' + (cls || "") + '" style="width:' + clamp(pct || 0, 0, 100).toFixed(1) + '%"></i></div>';
  }
  // series: [{ vals, max, color, fill, sw }], all drawn across the full width
  function chart(key, series, h, label) {
    var w = 300, defs = "", body = "";
    series.forEach(function (s, k) {
      if (!s.vals || s.vals.length < 2) return;
      var p = D.line(s.vals, s.max, w, h);
      if (s.fill) {
        var gid = "g-" + key + "-" + k;
        defs += '<linearGradient id="' + gid + '" x1="0" y1="0" x2="0" y2="1"><stop offset="0" style="stop-color:' + s.color + ";stop-opacity:" + s.fill +
          '"></stop><stop offset="1" style="stop-color:' + s.color + ';stop-opacity:0"></stop></linearGradient>';
        body += '<path class="ar" d="' + p.area + '" fill="url(#' + gid + ')"></path>';
      }
      body += '<path class="ln" d="' + p.line + '" style="stroke:' + s.color + (s.sw ? ";stroke-width:" + s.sw : "") + '"></path>';
    });
    return '<div class="chart"><svg viewBox="0 0 ' + w + " " + h + '" preserveAspectRatio="none" style="height:' + h / 10 + 'rem" role="img" aria-label="' +
      esc(label) + '"><defs>' + defs + "</defs>" + body + "</svg></div>";
  }
  function head(icon, title, small, right, rcls) {
    return '<div class="head"><span class="head-l">' + ic(icon) + "<b>" + title + "</b>" + (small ? "<small>" + small + "</small>" : "") + "</span>" +
      (right != null ? '<span class="head-r' + (rcls ? " " + rcls : "") + '">' + right + "</span>" : "") + "</div>";
  }
  function card(inner, extra) { return '<article class="card"' + (extra || "") + ">" + inner + "</article>"; }
  function empty(text, icon) { return '<div class="empty">' + ic(icon || "info") + "<span>" + text + "</span></div>"; }
  function sw(label, on, attrs) {
    return '<button type="button" class="sw" role="switch" aria-checked="' + (on ? "true" : "false") + '" aria-label="' + esc(label) + '"' + (attrs || "") + "><span></span></button>";
  }
  function seg(name, opts, cur, small) {
    return '<div class="seg' + (small ? " sm" : "") + '">' + opts.map(function (o) {
      return '<button type="button" data-opt="' + name + '" data-val="' + o[0] + '" aria-pressed="' + (String(cur) === o[0] ? "true" : "false") + '">' + o[1] + "</button>";
    }).join("") + "</div>";
  }

  // ── state ─────────────────────────────────────────────────────────────────
  var CFG = null;
  var CPU_MAX = 900, NET_MAX = 1800;   // 30 min of 2 s / 1 s samples, while the app is open
  var st = {
    view: "home", server: "system", lists: "shopping", settings: false,
    stats: null, statsAt: 0, cpu: [],
    net: null, down: [], up: [], lat: null, speed: null, running: false, sent: false, days: null,
    hist: { range: "30", metric: "down", more: false, cache: {}, loading: {}, failed: {}, arm: 0, note: "" },
    open: {},
    ha: {}, wolf: null,
    ts: null, tsAt: 0, tsMore: false,
    svc: null, svcAt: 0,
    power: null, powerAt: 0,
    bulb: 0
  };
  var busy = {};

  function getJSON(url) {
    return fetch(url, { cache: "no-store" }).then(function (r) { if (!r.ok) throw new Error("HTTP " + r.status); return r.json(); });
  }
  function poll(what, url, every, done) {
    if (busy[what] || Date.now() - (st[what + "At"] || 0) < every) return;
    busy[what] = true;
    getJSON(url).then(function (j) { st[what] = j; st[what + "At"] = st[what + "Ok"] = Date.now(); st[what + "Err"] = false; done(); })
      .catch(function (e) {
        st[what + "At"] = Date.now() - every + 10000;   // try again in 10 s
        // Asgard answered, and it was a no. A phone with no signal proves nothing.
        if (/^HTTP/.test(e && e.message)) { st[what + "Err"] = true; done(); }
      })
      .then(function () { busy[what] = false; });
  }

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
    if (v === "home") renderHome();
    else if (v === "server") { renderServerHead(); if (st.server === "system") renderSystem(); else renderNetwork(); }
    else if (v === "house") updateHouse();
    else if (v === "settings" && (all || d.settings)) renderSettings();
    if (v !== "house" && (all || d.ha)) syncSwitches();
  }

  // ── the top bar ───────────────────────────────────────────────────────────
  function renderTop() {
    var fresh = st.stats && Date.now() - st.statsAt < 15000;
    $("tb-dot").className = "tb-dot" + (fresh ? " ok" : st.statsAt ? " bad" : "");
    $("tb-clock").textContent = hm(new Date()).toUpperCase();
  }

  // ══ HOME ══════════════════════════════════════════════════════════════════
  function svcLine() {
    var v = st.svc && st.svc.services;
    if (!v) return st.svcErr ? { text: "couldn't check", cls: "warn" } : { text: "checking", cls: "" };
    var up = v.filter(function (x) { return x.up; }).length;
    return { text: up + " of " + v.length + " up", cls: up === v.length ? "ok" : up >= v.length - 1 ? "warn" : "bad" };
  }
  function roomNow() {
    var R = CFG && CFG.room;
    if (!R) return null;
    var t = num(st.ha[R.temp]), h = num(st.ha[R.humidity]);
    return { t: st.ha[R.online] === "off" ? null : t, h: h, R: R };
  }
  function renderHome() {
    var now = new Date(), s = st.stats;
    var hero = '<div class="hero"><div class="hero-d">' + DAYS[now.getDay()].toUpperCase() + '</div><div class="hero-t">' +
      hm(now).toUpperCase() + " · " + now.getDate() + " " + MON[now.getMonth()].toUpperCase() + "</div></div>";

    var cpu = s && s.cpu ? s.cpu.total : null, ct = s && s.temps ? s.temps.cpu : null;
    var mem = s && s.mem && s.mem.total ? 100 * s.mem.used / s.mem.total : null, rm = roomNow();
    var sv = svcLine();
    var rings = '<div class="gauges">' +
      gauge({ frac: (cpu || 0) / 100, num: cpu == null ? "–" : Math.round(cpu), unit: "%", label: "CPU", color: "var(--pri)", lvl: lvl(cpu, 70, 90) }) +
      gauge({ frac: (ct || 0) / 90, num: deg(ct), unit: "°", label: "CPU temp", color: "var(--ter)", lvl: lvl(ct, 75, 85) }) +
      gauge({ frac: (mem || 0) / 100, num: mem == null ? "–" : Math.round(mem), unit: "%", label: "Memory", color: "var(--sec)", lvl: lvl(mem, 85, 95) }) +
      (rm ? gauge({ frac: rm.t == null ? 0 : (rm.t - rm.R.floor) / (rm.R.ceiling - rm.R.floor), num: rm.t == null ? "–" : (P.temp === "f" ? deg(rm.t) : rm.t.toFixed(1)),
        unit: "°", label: "Room temp", color: "var(--ok)", sub: rm.h == null ? "" : Math.round(rm.h) + "%", lvl: lvl(rm.t, rm.R.warn, rm.R.bad) }) : "") +
      "</div>";
    var asg = '<button type="button" class="card" data-go="server/system" aria-label="Asgard. Open System">' +
      '<div class="head"><span class="head-l">' + ic("server") + "<b>Asgard</b><small>" + (s ? "up " + upFor(s.uptime) : "connecting") + "</small></span>" +
      '<span class="head-r ' + sv.cls + '">' + (sv.cls === "ok" ? ic("check") : "") + sv.text + ic("chev") + "</span></div>" + rings + "</button>";

    var out = asg;
    if (P.watching) out += watchCard();
    if (P.network) out += netCard();
    var n = attention();
    D.paint($("home"), hero + (n.length ? attentionCard(n) : "") + out);

    // The extras turned on in Settings → Home page, under the rest, in that
    // order: Lights in a box of their own (buildHomeLights), then these.
    var more = "";
    if (P.services) more += svcCard(true);
    if (P.downloads && s) more += dlCard(s.downloads, s.media);
    if (P.drives && s) more += drivesCard(s);
    if (P.power && CFG) more += powerCard("home-power");
    if (P.tailnet) more += tsCard();
    D.paint($("home-more"), more);
    updateHomeLights();
  }

  // ── Needs attention ───────────────────────────────────────────────────────
  // On Home only while something is wrong, worst first; a tap opens the page
  // that has it. Only what a reading really says: a feed that hasn't answered
  // yet adds nothing.
  var SPEED_LATE = 13 * 3600000;     // one runs every 6 hours, so two were missed
  var SMART_LATE = 1800;             // s; it is read every 5 minutes
  var KEY_SOON = 14 * 86400000;
  var POOL_FULL = 90;
  // The drive's own warnings, short of failing its check. null: nothing.
  function driveTrouble(d) {
    if (d.healthy === false) return ["failing its health check", "bad"];
    var n = (d.pending || 0) + (d.uncorrectable || 0);
    if (n) return [n + (n === 1 ? " unreadable sector" : " unreadable sectors"), "warn"];
    if (d.nvme && (d.nvme.warning || d.nvme.media_errors)) return ["reporting errors", "warn"];
    return null;
  }
  function speedLate() {
    var t = st.speed && st.speed.ok ? Date.parse(st.speed.timestamp) : NaN;
    return isFinite(t) && Date.now() - t > SPEED_LATE ? t : 0;
  }
  // When a sign-in runs out: "" if it never does.
  function keyEnd(n) { var t = Date.parse(n.expires || ""); return isFinite(t) ? t : 0; }
  function keyWord(n) {
    var t = keyEnd(n), d = new Date(t);
    if (!t) return n.expired ? "Sign-in has run out" : "Sign-in never runs out";
    return (n.expired || t < Date.now() ? "Sign-in ran out " : "Sign-in runs out ") + d.getDate() + " " + MON[d.getMonth()] + " " + d.getFullYear();
  }
  function keySoon(n) { var t = keyEnd(n); return t && Math.abs(t - Date.now()) < KEY_SOON; }
  function unitName(u) {
    var m = /^(.+?)-backup(?:@(.+))?\.service$/.exec(u);
    if (m) return "The " + ((m[2] ? m[1] + " " + m[2] : m[1]).replace(/-/g, " ")) + " backup";
    return u.replace(/\.service$/, "").replace(/^podman-/, "");
  }
  function attention() {
    var out = [], s = st.stats, sys = "server/system", net = "server/network";
    var add = function (lv, icon, title, sub, go) { out.push({ lv: lv, icon: icon, title: title, sub: sub, go: go }); };
    if (s) {
      (s.disks || []).forEach(function (d) {
        var name = d.label || d.id, t = driveTrouble(d);
        if (d.mounted === false) add("bad", "drive", name, "not mounted", sys);
        if (t) add(t[1], "drive", name, t[0], sys);
        if (d.mount === "/" && d.size && 100 * d.used / d.size > POOL_FULL) add("bad", "drive", name, Math.round(100 * d.used / d.size) + "% full", sys);
      });
      var p = s.pool || {};
      if (p.mounted === false) add("bad", "drive", "The media pool", "not mounted", sys);
      else if (p.size && 100 * p.used / p.size > POOL_FULL) add("bad", "drive", "The media pool", Math.round(100 * p.used / p.size) + "% full", sys);
      if (s.smart_at && s.ts - s.smart_at > SMART_LATE) add("warn", "drive", "Drive health", "last read " + ago(s.smart_at * 1000), sys);
    }
    var failed = st.svc && st.svc.failed || [];
    (st.svc && st.svc.services || []).forEach(function (x) { if (!x.up) add("bad", "server", x.title, "not answering", sys); });
    failed.forEach(function (u) { if (u !== "speedtest.service") add("bad", "server", unitName(u), "failed", sys); });
    var late = speedLate();
    if (failed.indexOf("speedtest.service") >= 0 || late) add("warn", "speed", "Speed tests", failed.indexOf("speedtest.service") >= 0 ? "the last one failed" : "the last one was " + ago(late), net);
    (st.ts && st.ts.nodes || []).forEach(function (n) {
      if (keySoon(n)) add(keyEnd(n) < Date.now() ? "bad" : "warn", "mesh", n.name, keyWord(n), net);
    });
    if (st.tsErr) add("warn", "mesh", "Tailscale", "not answering", net);
    return out.sort(function (a, b) { return (a.lv === "bad" ? 0 : 1) - (b.lv === "bad" ? 0 : 1); });
  }
  function attentionCard(items) {
    var bad = items[0].lv === "bad";
    return card(head("info", "Needs attention", "", String(items.length), bad ? "bad" : "warn") + '<div style="margin-top:.4rem">' + items.map(function (x) {
      return '<button type="button" class="row att ' + x.lv + '" data-go="' + x.go + '"><span class="ti">' + ic(x.icon) + '</span><span class="row-b"><span class="row-t">' + esc(x.title) +
        '</span><span class="row-s">' + esc(x.sub) + '</span></span><span class="chev">' + ic("chev") + "</span></button>";
    }).join("") + "</div>", ' style="padding-bottom:.6rem"');
  }

  // ── Home's Lights (Settings → Home page) ──────────────────────────────────
  // Built once, and again only when the setting changes: lights.js flips a
  // switch the moment it is tapped, before Home Assistant answers, and a
  // repaint from st.ha (every second, for the network) would flick it back.
  // updateHomeLights() keeps the words beside them; syncSwitches() the
  // switches. A name opens House.
  function haState(e) { var v = st.ha[e]; return v === undefined ? "unknown" : v; }
  function buildHomeLights() {
    var box = $("home-lights"), C = CFG;
    if (!box) return;
    if (!P.lights || !C) { box.innerHTML = ""; return; }
    var row = function (key, icon, name, label, entity, members) {
      return '<div class="lrow" data-hl="' + key + '"><button type="button" class="hl-go" data-go="house" aria-label="' + esc(name) + '. Open House">' +
        '<span class="ti">' + ic(icon) + '</span><span class="row-b"><span class="row-t">' + esc(name) + '</span><span class="row-s" data-hl-line="' + key + '"></span></span></button>' +
        '<button type="button" class="sw" role="switch" aria-checked="' + isOn(entity) + '" aria-label="' + esc(label) + '" data-ha-entity="' + entity +
        '" data-ha-state="' + haState(entity) + '" data-ha-toggle' + (members ? ' data-ha-members="' + members.join(" ") + '"' : "") + "><span></span></button></div>";
    };
    var rows = row("grp", "home2", "Lounge room", "All lounge room lights", C.group.entity, C.group.members);
    if (C.bedGroup) rows += row("bed", "bulb", "Bedroom", C.bulbs.length === 2 ? "Both bedroom lamps" : "All bedroom lamps", C.bedGroup.entity, C.bedGroup.members);
    else C.bulbs.forEach(function (b, i) { rows += row("b" + i, "bulb", b.name, b.name, b.entity); });
    box.innerHTML = card('<div class="head"><span class="head-l">' + ic("bulb") + "<b>Lights</b></span>" +
      '<button type="button" class="btn glass sm" data-act="alloff">' + ic("power") + "All off</button></div>" +
      '<div style="margin-top:.6rem">' + rows + "</div>", ' style="padding-bottom:.6rem"');
    updateHomeLights();
  }
  function updateHomeLights() {
    var C = CFG, H = st.ha;
    if (!C || !P.lights || !q("[data-hl]")) return;
    var lights = C.plugs.filter(function (p) { return p.light; }), nOn = 0, w = 0, bOn = 0, glow = "";
    lights.forEach(function (p) { if (isOn(p.entity)) { nOn++; w += num(H[p.power]) || 0; } });
    var gRow = q('[data-hl="grp"]');
    setText(q('[data-hl-line="grp"]'), H[C.group.entity] === undefined ? "connecting" : nOn + " of " + lights.length + " on" + (nOn ? " · " + Math.round(w) + " W" : ""));
    setFlag(gRow, "data-on", nOn > 0);
    if (gRow && gRow.style.getPropertyValue("--lc") !== LAMP_C[0]) gRow.style.setProperty("--lc", LAMP_C[0]);
    C.bulbs.forEach(function (b, i) {
      var v = H[b.entity], on = v === "on";
      if (on) { bOn++; glow = glow || presetCss(H[b.preset]); }
      var r = q('[data-hl="b' + i + '"]');
      setFlag(r, "data-on", on);
      setText(q('[data-hl-line="b' + i + '"]'), v === undefined ? "connecting" : v === "unavailable" ? "off at the lamp" : on ? "on" : "off");
    });
    var bRow = q('[data-hl="bed"]');
    setText(q('[data-hl-line="bed"]'), H[C.bulbs[0] && C.bulbs[0].entity] === undefined ? "connecting" : bOn + " of " + C.bulbs.length + " on");
    setFlag(bRow, "data-on", bOn > 0);
    if (bRow && glow && bRow.style.getPropertyValue("--lc") !== glow) bRow.style.setProperty("--lc", glow);
  }

  // A service on Asgard, by the name this page was opened with.
  function svcUrl(port) { return location.protocol + "//" + location.hostname + ":" + port + "/"; }
  function jf() { return (CFG && CFG.jellyfin) || location.protocol + "//" + location.hostname + ":8096"; }
  function watchItems() {
    var items = [];
    (st.stats && st.stats.streams || []).forEach(function (p) {
      // Jellyfin's PlayMethod is wrong until something plays: a client that says
      // "Transcode" with no transcode running for it is written down as
      // DirectPlay, so a TV stuck before its first frame read "direct"
      // (2026-12-26, Claude/server-info.md). At 0 nothing has played, so say that.
      var idle = p.progress === 0 && p.method !== "Transcode";
      var how = idle ? "not started" : p.method === "Transcode" ? "transcode" : p.method === "DirectStream" ? "stream" : "direct";
      items.push({
        poster: p.poster ? jf() + "/Items/" + encodeURIComponent(p.poster) + "/Images/Primary?fillHeight=150&quality=80" : "",
        icon: "play", title: p.title, tag: how, warn: how === "transcode",
        who: p.user || "", whoIcon: "user", dev: p.device || "", line: p.sub || "",
        pct: 100 * (p.progress || 0), end: p.paused ? (idle ? "" : "paused") : p.remaining_s != null ? left(p.remaining_s) + " left" : "", paused: p.paused
      });
    });
    (st.wolf && st.wolf.wolf === "up" && st.wolf.sessions || []).forEach(function (x) {
      var mode = (x.video || "").replace("x", "×").replace(/@\s*([\d.]+).*/, " · $1 Hz");
      items.push({
        poster: "", icon: "pad", title: x.app, tag: "Wolf" + (mode ? " · " + mode : ""),
        who: x.client_label || x.client || "", whoIcon: "phone", dev: "", line: "", pct: 100, end: x.started ? upFor(Date.now() / 1000 - x.started) : "", wolf: true
      });
    });
    return items;
  }
  // Who is watching leads each row, in a pill of its own (rock, 2026-12-11:
  // at the end of the line a long series name swallowed it), then what, in
  // full: the title and the series wrap rather than being cut off.
  function watchCard() {
    var items = watchItems(), s = st.stats;
    // `media`: asgard-stats asks Jellyfin only while a page is open, so its
    // first reading may be from before it asked. After that, no list means
    // no answer, which is not the same as nothing playing.
    var asked = s && s.media, down = asked && !s.streams;
    var rows = items.map(function (w) {
      return '<div class="watch' + (w.paused ? " paused" : "") + '"><span class="poster' + (w.wolf ? " sq" : "") + '"' +
        (w.poster ? ' style="background-image:url(\'' + esc(w.poster) + '\')"' : "") + ">" + (w.poster ? "" : ic(w.icon)) + "</span>" +
        '<div class="watch-b"><div class="watch-top">' +
        (w.who ? '<span class="watch-who">' + ic(w.whoIcon) + "<b>" + esc(w.who) + "</b></span>" : "") +
        (w.dev ? '<span class="watch-dev">on ' + esc(w.dev) + "</span>" : "") +
        '<span class="watch-tag' + (w.warn ? " warn" : "") + '">' + esc(w.tag) + "</span></div>" +
        '<b class="watch-t">' + esc(w.title) + "</b>" +
        (w.line ? '<div class="watch-s">' + esc(w.line) + "</div>" : "") +
        '<div class="watch-p">' + bar(w.pct, w.wolf ? "ter" : "") + "<span>" + esc(w.end) + "</span></div></div></div>";
    }).join("");
    return card(head("play", "Watching", "", items.length ? items.length + " now" : "") +
      (items.length ? '<div style="margin-top:1.1rem">' + rows + "</div>" : "") +
      (down ? empty("Jellyfin isn't answering", "info") : items.length ? "" : !asked ? empty("Asking Jellyfin", "clock")
        : empty(st.wolf && st.wolf.wolf === "up" ? "Nothing playing on Jellyfin or Wolf" : "Nothing playing on Jellyfin", "play")));
  }
  function lastSpeedWhen() {
    var t = st.speed && st.speed.timestamp ? Date.parse(st.speed.timestamp) : NaN;
    if (!isFinite(t)) return "";
    var d = new Date(t), today = ymd(new Date()) === ymd(d);
    return (today ? "" : dayWord(ymd(d)) + " ") + hm(d);
  }
  function netCard() {
    var l = st.net && st.net.live, sp = st.speed && st.speed.ok ? st.speed : null;
    var max = D.nice(Math.max.apply(null, st.down.slice(-600).concat([1])));
    var umax = D.nice(Math.max.apply(null, st.up.slice(-600).concat([0.5])));
    var trio = sp ? [[rate(sp.down), "↓"], [rate(sp.up), "↑"], [Math.round(sp.ping), "ms"]].map(function (x) {
      return "<span><b>" + x[0] + '</b> <span class="unit">' + x[1] + "</span></span>";
    }).join("") : '<span class="mut">no result yet</span>';
    return '<button type="button" class="card" data-go="server/network" aria-label="Network. Open Network">' +
      '<div class="head"><span class="head-l">' + ic("wifi") + "<b>Network</b></span>" +
      '<span class="net-now"><span>' + ic("down") + "<b>" + (l ? rate(l.down) : "–") + '</b></span><span style="color:var(--ter)">' + ic("up") + '</span><span><b>' +
      (l ? rate(l.up) : "–") + '</b><span class="unit">' + rateU() + "</span></span></span></div>" +
      chart("home-net", [{ vals: st.down.slice(-600), max: max, color: "var(--pri)", fill: 0.35 }, { vals: st.up.slice(-600), max: umax, color: "var(--ter)", sw: 1.4 }], 26,
        "Download and upload over the last few minutes") +
      '<div class="trio-strip"><span>' + ic("speed") + "Speed test" + (lastSpeedWhen() ? " · " + lastSpeedWhen() : "") + '</span><span class="trio">' + trio + "</span></div></button>";
  }

  // ══ SERVER ════════════════════════════════════════════════════════════════
  function renderServerHead() {
    var s = st.stats, bits = ["Asgard"];
    if (CFG && CFG.cpu) bits.push(CFG.cpu);
    if (CFG && CFG.nixos) bits.push("NixOS " + CFG.nixos);
    if (s) bits.push("up " + upFor(s.uptime));
    var t = bits.join(" · ");
    if ($("srv-sub").textContent !== t) $("srv-sub").textContent = t;
  }

  function renderSystem() {
    var s = st.stats;
    if (!s) { D.paint($("srv-system"), card(empty("Waiting for Asgard's first reading", "server"))); return; }
    var cpu = s.cpu.total, ct = s.temps.cpu, m = s.mem, memPct = m.total ? 100 * m.used / m.total : 0;
    var hot = lvl(ct, 75, 85), busyL = lvl(cpu, 70, 90), memL = lvl(memPct, 85, 95);
    var word = [busyL, hot, memL].indexOf("bad") >= 0 ? ["working hard", "bad"] : [busyL, hot, memL].indexOf("warn") >= 0 ? ["busy", "warn"] : ["all normal", ""];
    var fans = s.fans || [], fmax = Math.max.apply(null, fans.map(function (f) { return f.rpm; }).concat([1500]));
    var fanRows = fans.map(function (f) {
      return '<div class="fan"><span class="ti">' + ic("fan") + '</span><div class="fan-b"><b>' + esc(f.label) + "</b>" + bar(100 * f.rpm / fmax) +
        '</div><span class="fan-v">' + f.rpm + ' <span class="unit">rpm</span></span></div>';
    }).join("");
    var now = card(head("server", "Right now", "", word[0], word[1]) +
      '<div class="big-rings">' +
      gauge({ frac: cpu / 100, num: Math.round(cpu), unit: "%", label: "CPU", foot: "load " + (s.load[0] || 0).toFixed(2), color: "var(--pri)", size: 88, sw: 7.5, lvl: busyL }) +
      gauge({ frac: (ct || 0) / 90, num: deg(ct), unit: "°" + (P.temp === "f" ? "F" : "C"), label: "CPU temp", foot: "package", color: "var(--ter)", size: 88, sw: 7.5, lvl: hot }) +
      gauge({ frac: memPct / 100, num: Math.round(memPct), unit: "%", label: "Memory", foot: gib(m.used) + " of " + gib(m.total) + " GiB", color: "var(--sec)", size: 88, sw: 7.5, lvl: memL }) +
      "</div>" + (fans.length ? '<div class="hr" style="margin:0.8rem 0 0.2rem"></div>' + head("fan", "Fans", "", fans.length + (fans.length === 1 ? " fan" : " fans")) + fanRows : ""));

    var span = st.cpu.length * 2, mins = Math.max(1, Math.round(span / 60));
    var cores = s.cpu.cores || [], busiest = Math.max.apply(null, cores.concat([0]));
    var threads = cores.map(function (v) { return '<i style="height:' + Math.max(10, v).toFixed(0) + '%;opacity:' + (0.45 + v / 160).toFixed(2) + '"></i>'; }).join("");
    var cpuCard = card(head("cpu", "CPU", CFG && CFG.cpu, "last " + mins + " min") +
      chart("cpu", [{ vals: st.cpu, max: Math.max(40, D.nice(Math.max.apply(null, st.cpu.concat([1])))), color: "var(--pri)", fill: 0.38 }], 52, "CPU over the last " + mins + " minutes") +
      '<div class="axis"><span>' + mins + ' min ago</span><span>now</span></div>' +
      '<div class="kv"><div><span>Load</span><b>' + s.load.map(function (x) { return x.toFixed(2); }).slice(0, 2).join(" · ") + "</b></div>" +
      "<div><span>Package</span><b>" + deg(ct) + "°</b></div><div><span>NVMe</span><b>" + deg(s.temps.nvme) + "°</b></div></div>" +
      (cores.length ? '<div class="head" style="margin:1.1rem 0 0.6rem"><span class="head-l"><b style="font-size:1.15rem;font-weight:500">' + cores.length +
        ' threads</b></span><span class="head-r">busiest ' + Math.round(busiest) + '%</span></div><div class="threads">' + threads + "</div>" : ""));

    var apps = m.used, cache = Math.min(m.cached || 0, Math.max(0, m.total - m.used)), free = Math.max(0, m.total - apps - cache);
    var memCard = card(head("mem", "Memory", "", gib(m.used) + " of " + gib(m.total) + " GiB") +
      '<div class="memseg"><i style="flex:' + apps + ';background:var(--sec)"></i><i style="flex:' + cache + ';background:var(--sec);opacity:.45"></i><i style="flex:' + free + ';background:var(--track)"></i></div>' +
      '<div class="legend"><span><i style="background:var(--sec)"></i>apps <b>' + gib(apps) + '</b></span><span><i style="background:var(--sec);opacity:.45"></i>cache <b>' + gib(cache) +
      '</b></span><span><i style="background:var(--track)"></i>free <b>' + gib(free) + " GiB</b></span><span>swap " + (m.swap_used ? gib(m.swap_used) + " GiB" : "0 B") + "</span></div>");

    D.paint($("srv-system"), now + cpuCard + memCard + drivesCard(s) + svcCard() + dlCard(s.downloads, s.media));
  }

  // The pool and each drive (System, and Home when it is turned on there).
  function drivesCard(s) {
    var disks = s.disks || [], count = function (f) { return disks.filter(f).length; };
    var failing = count(function (d) { return d.healthy === false; }), gone = count(function (d) { return d.mounted === false; });
    var iffy = count(driveTrouble), unknown = count(function (d) { return d.healthy == null; });
    // "SMART ok" only when every drive said so.
    var word = failing ? [failing + " failing", "bad"] : gone ? [gone + " not mounted", "bad"] : iffy ? [iffy + " with errors", "warn"]
      : unknown || !disks.length ? ["health unknown", "warn"] : ["SMART ok", ""];
    var pool = s.pool || {};
    var poolPct = pool.size ? 100 * pool.used / pool.size : 0;
    var drows = disks.map(function (d) {
      var pct = d.size ? 100 * d.used / d.size : 0;
      var state = d.healthy === false ? ["failing", "bad"] : driveTrouble(d) ? driveTrouble(d) : d.state === "standby" ? ["asleep", "asleep"] : d.ssd ? ["solid state", ""] : d.state === "active" ? ["spinning", ""] : ["", ""];
      var bits = [];
      if (d.size) bits.push(D.tb(d.used) + " of " + D.tb(d.size));
      if (d.temp != null) bits.push(deg(d.temp) + "°");
      if (d.hours != null) bits.push(Number(d.hours).toLocaleString() + " h");
      return '<div class="drive"><span class="ti">' + ic("drive") + '</span><div class="drive-b"><div class="drive-top"><span><b>' + esc(d.label || d.id) + "</b>" +
        (d.model ? "<small>" + esc(d.model) + "</small>" : "") + "</span><span>" + (d.mounted === false ? "not mounted" : Math.round(pct) + "%") + "</span></div>" +
        bar(pct, pct > 90 ? "bad" : pct > 80 ? "warn" : "") + '<div class="drive-sub"><span>' + bits.join(" · ") + '</span><span class="st ' + state[1] + '">' + state[0] + "</span></div></div></div>";
    }).join("");
    return card(head("drive", "Drives", "", word[0], word[1]) +
      (pool.size ? '<div class="pool"><div><span>Pool · ' + esc(pool.fstype || "mergerfs") + "</span><b>" + D.tb(pool.used) + " of " + D.tb(pool.size) + " · " +
        Math.round(poolPct) + "%</b></div>" + bar(poolPct, poolPct > 90 ? "bad" : "", true) + "</div>" : "") + drows +
      (s.smart_at ? '<span class="note" style="margin-top:.2rem">SMART read ' + ago(s.smart_at * 1000) + "</span>" : ""));
  }

  // On Home (`home`), the logos only: the containers stay on System.
  function svcCard(home) {
    var v = st.svc;
    if (!v) return st.svcErr ? card(head("check", "Services") + empty("Couldn't check the services"))
      : card(head("check", "Services", "", "checking") + empty("Asking each service", "clock"));
    var sv = svcLine();
    // Two to a row, each with its logo (services/, named by asgard-app.nix's
    // `icon`) and a dot on it for up or down. Each opens the service, as
    // Glance's monitor rows did.
    var chips = v.services.map(function (x) {
      var logo = /^[a-z0-9-]+\.(svg|png)$/.test(x.icon || "") ? '<img src="services/' + x.icon + '" alt="" decoding="async">' : ic("globe");
      return '<a class="' + (x.up ? "" : "down") + '" href="' + esc(svcUrl(x.port)) + '" target="_blank" rel="noopener">' +
        '<span class="svc-ic">' + logo + '<i class="dot' + (x.up ? "" : " bad") + '"></i></span>' +
        '<span class="svc-t"><b>' + esc(x.title) + "</b><small>" + (x.up ? x.ms + " ms" : "down") + "</small></span></a>";
    }).join("");
    var c = v.containers || [], running = c.filter(function (x) { return x.active === "active"; }).length;
    var rows = c.map(function (x) {
      var on = x.active === "active", bad = x.active === "failed";
      return '<div class="' + (on ? "" : "off") + '"><i class="dot' + (on ? "" : bad ? " bad" : " off") + '"></i><span style="min-width:0"><b>' + esc(x.name) +
        "</b><small>" + esc(on ? x.sub : bad ? "failed" : "stopped") + "</small></span></div>";
    }).join("");
    return card(head("check", "Services", "", sv.text, sv.cls) + '<div class="svc">' + chips + "</div>" +
      (c.length && !home ? '<div class="hr"></div>' + head("box", "Containers", "", running + " of " + c.length + " running") + '<div class="ctr">' + rows + "</div>" : ""));
  }

  function dlCard(d, asked) {
    if (d === undefined) return "";
    if (!d && !asked) return card(head("dl", "Downloads") + empty("Asking SABnzbd", "clock"));
    if (!d) return card(head("dl", "Downloads", '<a href="' + esc(svcUrl((CFG && CFG.sabPort) || 8080)) + '" target="_blank" rel="noopener">SABnzbd</a>') + empty("SABnzbd isn't answering", "dl"));
    var state = d.paused ? "paused" : d.count ? "downloading" : "idle";
    var rows = (d.slots || []).map(function (x) {
      return '<div class="dl"><div class="dl-b"><b>' + esc(x.name) + "</b>" + bar(x.pct) + '</div><span class="dl-v">' + Math.round(x.pct) + "%" +
        (x.eta_s ? " · " + left(x.eta_s) : "") + "</span></div>";
    }).join("");
    var right = state === "downloading" ? rate(d.mbps) + " " + rateU() : state;
    var hist = d.history ? '<span class="note" style="margin-top:.6rem">Today ' + esc(d.history.day || "0 B") + " · this week " + esc(d.history.week || "0 B") + "</span>" : "";
    return card(head("dl", "Downloads", '<a href="' + esc(svcUrl((CFG && CFG.sabPort) || 8080)) + '" target="_blank" rel="noopener">SABnzbd</a>', right, state === "paused" ? "warn" : "") +
      (rows ? '<div style="margin-top:.6rem">' + rows + "</div>" : empty(d.count ? d.count + " waiting" : "Nothing downloading", "check")) + hist);
  }

  // ══ NETWORK ═══════════════════════════════════════════════════════════════
  function renderNetwork() {
    var l = st.net && st.net.live;
    var n = Math.min(st.down.length, NET_MAX), mins = Math.max(1, Math.round(n / 60));
    var max = D.nice(Math.max.apply(null, st.down.concat(st.up).concat([1])));
    var lat = st.lat, latTxt = lat ? "Internet " + (lat.inet != null ? Math.round(lat.inet) + " ms" : "–") + " · router " + (lat.gw != null ? Math.round(lat.gw) + " ms" : "–") : "";
    var traffic = card(head("wifi", "Traffic", "", n < 90 ? "last minute" : "last " + mins + " min") +
      '<div class="traffic"><span>' + ic("down") + "<b>" + (l ? rate(l.down) : "–") + '</b><span class="unit">' + rateU() + '</span></span><span><span style="color:var(--ter);display:flex">' +
      ic("up") + "</span><b>" + (l ? rate(l.up) : "–") + '</b><span class="unit">' + rateU() + "</span></span></div>" +
      chart("net", [{ vals: st.down, max: max, color: "var(--pri)", fill: 0.35 }, { vals: st.up, max: max, color: "var(--ter)", fill: 0.15, sw: 1.5 }], 64, "Download and upload") +
      '<div class="axis"><span>' + (n < 90 ? "a minute ago" : mins + " min ago") + "</span><span>now</span></div>" +
      '<div class="foot"><span>' + (l ? "Tailscale ↓ " + rate(l.ts_down) + " · ↑ " + rate(l.ts_up) : "") + "</span><span>" + (l ? esc(l.iface) : "") + "</span></div>" +
      (latTxt ? '<div class="foot" style="margin-top:.3rem"><span>' + latTxt + "</span></div>" : ""));
    D.paint($("srv-network"), traffic + speedCard() + tsCard());
  }

  function speedCard() {
    var sp = st.speed && st.speed.ok ? st.speed : null, running = st.running || st.sent;
    var trio = [["Download", sp && rate(sp.down), rateU()], ["Upload", sp && rate(sp.up), rateU()], ["Ping", sp && Math.round(sp.ping), "ms"]].map(function (x) {
      return "<div><span>" + x[0] + "</span><b>" + (x[1] == null ? "–" : x[1]) + ' <span class="unit">' + x[2] + "</span></b></div>";
    }).join("");
    var when = lastSpeedWhen();
    var top = '<div class="head"><span class="head-l">' + ic("speed") + "<b>Speed tests</b></span>" +
      (running ? '<span class="speed-run"><span class="spin"></span>Testing now</span>'
        : '<button type="button" class="btn sm" data-act="run">' + ic("restart") + "Run now</button>") + "</div>" +
      '<div class="speed3">' + trio + "</div>" +
      '<span class="note">' + (when ? "Last run " + when + " · " : "") + "one every 6 hours" +
      (sp ? " · " + esc(sp.server) + (sp.jitter != null ? " · jitter " + sp.jitter + " ms" : "") : "") + "</span>";
    var late = speedLate();
    if (late && !running) top += '<div class="empty late">' + ic("info") + "<span>Tests have stopped. The last one was " + ago(late) + "</span></div>";
    return card(top + histBlock());
  }

  function histBlock() {
    var H = st.hist, sum = st.days;
    if (!sum) return "";
    var open = !!st.open.hist, days = sum.days || [];
    var spanDays = sum.first ? Math.max(1, Math.round((Date.now() / 1000 - sum.first) / 86400) + 1) : days.length;
    var s = '<details class="drop" data-k="hist"' + (open ? " open" : "") + '><summary class="hist-sum"><span class="ti">' + ic("clock") +
      '</span><span style="flex:1;min-width:0"><b>Past results</b><small>' + sum.count + " tests over " + spanDays + (spanDays === 1 ? " day" : " days") +
      ' · kept across reboots</small></span><span class="chev">' + ic("chev") + "</span></summary>";
    if (!open) return s + "</details>";
    if (!days.length) return s + empty("No tests recorded yet", "clock") + "</details>";
    var ranges = [["7", "7 d"], ["30", "30 d"], ["all", "All"]], mets = [["down", "↓ Down"], ["up", "↑ Up"], ["ping", "Ping"]];
    s += '<div class="hist-chips"><span class="chips">' + ranges.map(function (r) {
      return '<button type="button" class="chip" data-hist="range:' + r[0] + '" aria-pressed="' + (H.range === r[0]) + '">' + (H.range === r[0] ? ic("check") : "") + r[1] + "</button>";
    }).join("") + '</span><span class="chips">' + mets.map(function (r) {
      return '<button type="button" class="chip" data-hist="metric:' + r[0] + '" aria-pressed="' + (H.metric === r[0]) + '">' + (H.metric === r[0] ? ic("check") : "") + r[1] + "</button>";
    }).join("") + "</span></div>";
    s += histChart(H.range === "all" ? Math.max(7, Math.min(400, spanDays)) : +H.range, H.metric);
    var shown = H.more ? days : days.slice(0, 6);
    s += '<div style="margin-top:.8rem">' + shown.map(dayRow).join("") + "</div>";
    var armed = H.arm > Date.now();
    s += '<div class="btn-row">' + (days.length > 6 && !H.more ? '<button type="button" class="btn glass sm" data-hist="more">Show all ' + days.length + " days</button>" : "<span></span>") +
      '<span><a class="btn glass sm" href="net-api/history.csv" download>Export CSV</a><button type="button" class="btn ' + (armed ? "warn" : "glass") +
      ' sm" data-hist="clear">' + (armed ? "Tap again to clear" : "Clear") + "</button></span></div>" +
      (H.note ? '<span class="note" style="margin-top:.6rem">' + esc(H.note) + "</span>" : "");
    return s + "</details>";
  }

  function mv(v, metric) { return metric === "ping" || P.speed !== "mbyte" ? v : v / 8; }
  function histChart(n, metric) {
    var M = { down: ["Download", rateU(), "var(--pri)"], up: ["Upload", rateU(), "var(--ter)"], ping: ["Ping", "ms", "var(--sec)"] }[metric];
    var by = {};
    (st.days.days || []).forEach(function (d) { by[d.d] = d; });
    var t = new Date(), cols = [];
    for (var i = n - 1; i >= 0; i--) cols.push(ymd(new Date(t.getFullYear(), t.getMonth(), t.getDate() - i)));
    var top = D.nice(Math.max.apply(null, cols.map(function (c) { return by[c] ? mv(by[c][metric][2], metric) : 0; }).concat([1])));
    var w = 300, h = 72, step = w / n, bw = Math.max(1.4, step * (n <= 30 ? 0.62 : 0.72)), o = "";
    o += '<line x1="0" y1="' + (h - 0.5) + '" x2="' + w + '" y2="' + (h - 0.5) + '" stroke-width="1" style="stroke:var(--line)"></line>';
    cols.forEach(function (c, k) {
      var x = k * step + (step - bw) / 2, d = by[c];
      if (!d) { o += '<rect x="' + x.toFixed(1) + '" y="' + (h - 3) + '" width="' + bw.toFixed(1) + '" height="2" rx="1" style="fill:var(--track)"></rect>'; return; }
      var av = mv(d[metric][0], metric), lo = mv(d[metric][1], metric), hi = mv(d[metric][2], metric), y = h - av / top * h;
      o += '<rect x="' + (x + bw / 2 - 0.6).toFixed(1) + '" y="' + (h - hi / top * h).toFixed(1) + '" width="1.2" height="' + Math.max(0, (hi - lo) / top * h).toFixed(1) +
        '" style="fill:var(--fg);opacity:.35"></rect>';
      o += '<rect x="' + x.toFixed(1) + '" y="' + y.toFixed(1) + '" width="' + bw.toFixed(1) + '" height="' + (h - y).toFixed(1) + '" rx="' + Math.min(2, bw / 2).toFixed(1) +
        '" style="fill:' + M[2] + ";opacity:" + (k === n - 1 ? 1 : 0.62) + '"></rect>';
    });
    return '<div class="hist-chart"><span class="top">' + top + " " + M[1] + '</span><svg viewBox="0 0 ' + w + " " + h + '" preserveAspectRatio="none" style="display:block;width:100%;height:7.2rem" role="img" aria-label="' +
      M[0] + ", daily average over " + n + ' days, each day from lowest to highest">' + o + '</svg></div><div class="axis"><span>' + dayWord(cols[0]) + "</span><span>" +
      M[0] + " · daily average, low to high</span><span>today</span></div>";
  }

  function dayRow(x) {
    var open = !!st.open["day:" + x.d], runs = st.hist.cache[x.d];
    var sub = x.n + (x.n === 1 ? " test" : " tests") + (x.manual ? " · " + x.manual + " manual" : "");
    var body = "";
    if (open) {
      if (runs && runs.length) body = '<ol class="runs">' + runs.slice().reverse().map(runRow).join("") + "</ol>";
      else if (runs) body = empty("No tests recorded that day", "clock");
      else body = st.hist.failed[x.d] ? empty("Couldn't load that day's tests. Close it and open it again to retry.") : empty("Loading", "clock");
    }
    return '<details class="drop day" data-k="day:' + x.d + '"' + (open ? " open" : "") + '><summary><span class="day-b"><b>' + dayWord(x.d) + "</b><small>" + sub +
      '</small></span><span class="day-v"><span>' + rate(x.down[0]) + ' <span class="unit">↓</span></span><span>' + rate(x.up[0]) + ' <span class="unit">↑</span></span><span>' +
      Math.round(x.ping[0]) + ' <span class="unit">ms</span></span></span><span class="chev">' + ic("chev") + "</span></summary>" + body + "</details>";
  }

  // One test in full. Only what was recorded: the oldest runs have just the
  // three figures, and the ping under load, data used and result page started
  // on 2026-12-27.
  function runRow(r) {
    function ms(v) { return Math.round(v * 10) / 10 + " ms"; }
    function data(mb) { return mb >= 1000 ? (mb / 1000).toFixed(2) + " GB" : Math.round(mb) + " MB"; }
    var figs = [["Download", rate(r.down), rateU()], ["Upload", rate(r.up), rateU()], ["Ping", Math.round(r.ping), "ms"]].map(function (x) {
      return "<div><span>" + x[0] + "</span><b>" + x[1] + ' <span class="unit">' + x[2] + "</span></b></div>";
    }).join("");
    var more = [];
    if (r.ping_low != null && r.ping_high != null) more.push(["Ping, lowest to highest", ms(r.ping_low) + " to " + ms(r.ping_high)]);
    if (r.jitter != null) more.push(["Jitter", ms(r.jitter)]);
    if (r.down_ping != null) more.push(["Ping while downloading", ms(r.down_ping)]);
    if (r.up_ping != null) more.push(["Ping while uploading", ms(r.up_ping)]);
    if (r.loss != null || r.jitter != null) more.push(["Packet loss", r.loss == null ? "not measured" : r.loss ? r.loss + "%" : "none"]);
    if (r.bg != null) more.push(["Other downloads as it started", rate(r.bg) + " " + rateU()]);
    if (r.down_mb != null && r.up_mb != null) more.push(["Data used", data(r.down_mb) + " down, " + data(r.up_mb) + " up"]);
    if (r.server) more.push(["Test server", esc(r.server)]);
    if (r.isp) more.push(["Provider", esc(r.isp)]);
    return '<li><div class="run"><b>' + hm(new Date(r.at * 1000)) + "</b>" +
      (r.manual == null ? "" : '<span class="tag' + (r.manual ? "" : " auto") + '">' + (r.manual ? "Run by hand" : "Scheduled") + "</span>") + "</div>" +
      '<div class="speed3">' + figs + "</div>" +
      (more.length ? '<dl class="run-more">' + more.map(function (m) { return "<div><dt>" + m[0] + "</dt><dd>" + m[1] + "</dd></div>"; }).join("") + "</dl>" : "") +
      (/^https:\/\//.test(r.url || "") ? '<a class="run-link" href="' + esc(r.url) + '" target="_blank" rel="noopener">Open on speedtest.net</a>' : "") + "</li>";
  }

  function fetchDay(d) {
    if (st.hist.loading[d]) return;
    st.hist.loading[d] = true;
    st.hist.failed[d] = false;
    getJSON("net-api/history?day=" + encodeURIComponent(d))
      .then(function (j) { st.hist.cache[d] = j.tests; })
      .catch(function () { st.hist.failed[d] = true; })   // not cached, so opening it again retries
      .then(function () { st.hist.loading[d] = false; soon("net"); });
  }

  function osIcon(n) {
    var os = (n.os || "").toLowerCase();
    if (n.self) return "server";
    if (/android|ios/.test(os)) return "phone";
    if (/linux|windows|macos|freebsd/.test(os)) return "monitor";
    return "globe";
  }
  function tsCard() {
    var t = st.ts;
    var banner = '<div class="ygg" role="img" aria-label="Yggdrasil, the world tree"></div>';
    var title = '<div class="ygg-t"><h4>YGGDRASIL</h4><div class="ygg-n"><span class="ok"><b>' + (t ? t.online : "–") + "</b>online</span><span><b>" + (t ? t.offline : "–") +
      "</b>offline</span></div></div>";
    if (!t) return card(head("mesh", "Tailnet") + banner + title + (st.tsErr ? empty("Tailscale isn't answering") : empty("Asking Tailscale", "clock")));
    var nodes = t.nodes || [], shown = st.tsMore ? nodes : nodes.slice(0, 10);
    var rows = shown.map(function (n) {
      var colr = !n.online ? "var(--bad)" : n.self ? "var(--pri)" : /^relay/.test(n.link) ? "var(--ter)" : "var(--ok)";
      var right = n.online ? (n.self ? "this machine" : n.link) : n.seen ? "seen " + ago(Date.parse(n.seen)) : "offline";
      return '<div class="row"><span class="ti" style="color:' + colr + (n.self ? ";background:color-mix(in srgb, var(--pri) 16%, transparent)" : "") + '">' + ic(osIcon(n)) +
        '</span><span class="row-b"><span class="row-t">' + esc(n.name) + '</span><span class="row-s">' + esc([n.ip, n.os].filter(Boolean).join(" · ")) +
        '</span><span class="row-s key' + (keySoon(n) ? (keyEnd(n) < Date.now() ? " bad" : " warn") : "") + '">' + keyWord(n) +
        '</span></span><span class="row-v' + (n.online ? (n.self ? " mut" : "") : " bad") + '">' + esc(right) + "</span></div>";
    }).join("");
    return card(head("mesh", "Tailnet", "", "MagicDNS") + banner + title +
      (st.tsErr ? '<div class="empty late">' + ic("info") + "<span>Tailscale isn't answering. This is from " + ago(st.tsOk) + "</span></div>" : "") + '<div style="margin-top:1rem">' + rows + "</div>" +
      (nodes.length > 10 && !st.tsMore ? '<button type="button" class="ts-more" data-act="tsmore">Show ' + (nodes.length - 10) + " more</button>" : ""));
  }

  // ══ HOUSE ═════════════════════════════════════════════════════════════════
  var LAMP_C = ["#ffc480", "#ffd9a8", "#ffe28a", "#ffcf9a", "#ffe0b8"];
  var CHAN_C = { red: "#ff5a4a", green: "#5ad86a", blue: "#5a8cff", cold: "#e8f0ff", warm: "#ffc47a" };
  function plugIcon(p) {
    if (!p.light) return /eclipse|tv/i.test(p.slug + p.name) ? "tv" : "server";
    return /christmas|fairy/i.test(p.slug + p.name) ? "spark" : "bulb";
  }
  function isOn(e) { return st.ha[e] === "on"; }

  function buildHouse() {
    var C = CFG, G = C.group, lights = C.plugs.filter(function (p) { return p.light; });
    var h = '<div class="ptitle"><div class="ptitle-row"><h2>HOUSE</h2><button type="button" class="btn glass sm" data-act="alloff">' + ic("power") +
      'All off</button></div><p>Home Assistant · <span id="h-line">connecting</span></p></div>';

    h += card('<div class="grp" id="grp"><span class="ti big">' + ic("home2") + '</span><div class="grp-b"><b>Lounge room</b><small id="grp-line"></small></div>' +
      '<button type="button" class="sw" role="switch" aria-checked="false" aria-label="All lounge room lights" data-ha-entity="' + G.entity + '" data-ha-toggle data-ha-members="' +
      G.members.join(" ") + '"><span></span></button></div>' +
      '<span class="note" style="margin:1rem 0 .2rem">The switch turns all ' + lights.length + ' on or off together</span><div class="hr" style="margin:.8rem 0 0"></div>' +
      lights.map(function (p, k) {
        return '<div class="lrow" data-lamp="' + p.slug + '" style="--lc:' + LAMP_C[k % LAMP_C.length] + '"><span class="ti">' + ic(plugIcon(p)) + '</span><span class="row-b"><span class="row-t">' +
          esc(p.name) + '</span><span class="row-s" data-lsub="' + p.slug + '"></span></span>' +
          '<button type="button" class="sw" role="switch" aria-checked="false" aria-label="' + esc(p.name) + '" data-ha-entity="' + p.entity + '" data-ha-toggle><span></span></button></div>';
      }).join(""), ' style="padding-bottom:.6rem"');

    // The bedroom: one switch for both bulbs (Kit-Kat's request, 2026-12-11;
    // the HA light group in _plugs.nix → bedGroup), then each.
    var BG = C.bedGroup;
    h += card('<div class="grp" id="bed"><span class="ti big">' + ic("bulb") + '</span><div class="grp-b"><b>Bedroom</b><small id="bed-line"></small></div>' +
      (BG ? '<button type="button" class="sw" role="switch" aria-checked="false" aria-label="Both bedroom lamps" data-ha-entity="' + BG.entity + '" data-ha-toggle data-ha-members="' +
        BG.members.join(" ") + '"><span></span></button>' : "") + "</div>" +
      (BG ? '<span class="note" style="margin:1rem 0 .2rem">The switch turns ' + (C.bulbs.length === 2 ? "both lamps" : "all " + C.bulbs.length) +
        " on or off together. A lamp switched off at its base stays off.</span>" : "") +
      '<div class="hr" style="margin:' + (BG ? ".8rem" : "1.2rem") + ' 0 0"></div>' +
      C.bulbs.map(function (b) {
        return '<div class="lrow" data-bulb-row="' + b.slug + '"><span class="ti">' + ic("bulb") + '</span><span class="row-b"><span class="row-t">' + esc(b.name) +
          '</span><span class="row-s" data-bsub="' + b.slug + '"></span></span><button type="button" class="sw" role="switch" aria-checked="false" aria-label="' + esc(b.name) +
          '" data-ha-entity="' + b.entity + '" data-ha-toggle><span></span></button></div>';
      }).join(""), ' style="padding-bottom:.6rem"');

    var sws = function () {
      return C.presets.map(function (p) {
        return '<button type="button" class="swatch" data-ha-preset="' + esc(p.name) + '" aria-label="' + esc(p.name) + '" aria-pressed="false"><i style="background:' + p.css +
          '"></i><span>' + esc(p.name) + "</span></button>";
      }).join("") + '<button type="button" class="swatch custom" data-ha-preset="' + esc(C.customName) + '" aria-label="' + esc(C.customName) +
        '" aria-pressed="false"><i></i><span>' + esc(C.customName) + "</span></button>";
    };
    h += card(head("bulb", "Colour and brightness", "", "") +
      (C.bulbs.length > 1 ? '<div class="seg sm bulb-pick">' + C.bulbs.map(function (b, i) {
        return '<button type="button" data-bulb="' + i + '" aria-pressed="' + (i === st.bulb) + '">' + esc(b.short || b.name) + "</button>";
      }).join("") + "</div>" : "") +
      C.bulbs.map(function (b, i) {
        return '<div data-bulb-ctl="' + i + '"' + (i === st.bulb ? "" : " hidden") + ' data-ha-light="' + b.entity + '" data-ha-preset-of="' + b.preset + '" data-ha-bright-of="' + b.bright + '">' +
          '<div class="swatches">' + sws() + "</div>" +
          '<label class="slide" data-fill="' + b.slug + '"><i></i><input type="range" min="1" max="100" step="1" value="' + C.defaultBrightness + '" data-ha-bright aria-label="' +
          esc(b.name) + ' brightness"><span><span>' + ic("sun") + 'Brightness</span><b data-ha-bright-label>–</b></span></label>' +
          '<span class="note" style="margin-top:.8rem" data-bfoot="' + b.slug + '"></span></div>';
      }).join("") +
      '<details class="drop mix" data-ha-mix><summary><span>Mix your own</span><span>' + C.customChannels.length + " channels" +
      '<span class="chev">' + ic("chev") + '</span></span></summary><div class="mix-rows">' +
      C.customChannels.map(function (c) {
        return '<div data-ha-chan-of="' + c.entity + '"><label class="slide sm" style="--fill:' + (CHAN_C[c.key] || "var(--pri)") + '"><i></i><input type="range" min="0" max="255" step="1" value="' +
          c.defaultValue + '" data-ha-chan aria-label="' + esc(c.label) + '"><span><span>' + esc(c.label) + "</span><b data-ha-chan-label>–</b></span></label></div>";
      }).join("") + '<span class="note">One mix for both lamps. A lamp on ' + esc(C.customName) + " shows it as you move it.</span></div></details>");

    h += '<div id="power-card"></div>';
    h += card(head("plug", "Plugs", "", "tap one for everything") + '<div style="margin-top:.4rem">' + C.plugs.map(function (p) {
      return '<details class="drop plug" data-plug="' + p.slug + '"><summary><span class="ti">' + ic(plugIcon(p)) + '</span><span class="plug-b"><b>' + esc(p.name) +
        '</b><small data-psub="' + p.slug + '"></small></span><span class="plug-w"><span data-pw="' + p.slug + '">–</span><span class="chev">' + ic("chev") + "</span></span></summary>" +
        '<div class="plug-body"><div data-plive="' + p.slug + '"></div>' +
        (p.light ? '<div class="plug-sw"><span>Switch</span><button type="button" class="sw" role="switch" aria-checked="false" aria-label="' + esc(p.name) + '" data-ha-entity="' + p.entity +
          '" data-ha-toggle><span></span></button></div>'
          : '<div class="lock">' + ic("lock") + "<span>Monitored only. " + (plugIcon(p) === "server" ? "Asgard runs from this plug, so there is no switch for it here."
            : "Restart Kodi or the Pi from the Eclipse tab instead.") + "</span></div>") + "</div></details>";
    }).join("") + "</div>", ' style="padding-bottom:.4rem"');
    h += '<div id="room-card"></div>';

    $("house").innerHTML = h;
    // lights.js opens the Home Assistant stream once it sees this markup.
    loadScript("lights.js", { api: "ha" });
  }

  function syncSwitches() {
    each(".sw[data-ha-entity]", function (b) {
      var on = b.getAttribute("data-ha-state") === "on" ? "true" : "false";
      if (b.getAttribute("aria-checked") !== on) b.setAttribute("aria-checked", on);
    });
  }
  function setText(el, t) { if (el && el.textContent !== t) el.textContent = t; }
  function setFlag(el, name, on) { if (!el) return; if (on) { if (!el.hasAttribute(name)) el.setAttribute(name, ""); } else el.removeAttribute(name); }
  function q(sel) { return document.querySelector(sel); }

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

  function updateHouse() {
    if (!CFG || !$("grp")) return;
    var C = CFG, H = st.ha;
    syncSwitches();
    var lights = C.plugs.filter(function (p) { return p.light; }), nOn = 0, w = 0;
    lights.forEach(function (p) {
      var on = isOn(p.entity), off = H[p.online] === "off" || H[p.entity] === "unavailable", watts = num(H[p.power]);
      if (on) { nOn++; w += watts || 0; }
      setFlag(q('[data-lamp="' + p.slug + '"]'), "data-on", on);
      setText(q('[data-lsub="' + p.slug + '"]'), p.sub + " · " + (off ? "offline" : on ? (watts != null ? Math.round(watts) + " W" : "on") : "off"));
    });
    setText($("grp-line"), H[C.group.entity] === undefined ? "connecting" : nOn + " of " + lights.length + " on" + (nOn ? " · " + Math.round(w) + " W" : ""));
    setFlag($("grp"), "data-on", nOn > 0);

    var bOn = 0;
    C.bulbs.forEach(function (b, i) {
      var s = H[b.entity], on = s === "on", preset = H[b.preset], br = num(H[b.bright]);
      if (on) bOn++;
      var row = q('[data-bulb-row="' + b.slug + '"]'), css = presetCss(preset);
      setFlag(row, "data-on", on);
      if (row && css && row.style.getPropertyValue("--lc") !== css) row.style.setProperty("--lc", css);
      setText(q('[data-bsub="' + b.slug + '"]'), "bedside bulb · " + (s === "unavailable" ? "off at the lamp" : on ? [preset, br != null ? Math.round(br) + "%" : ""].filter(Boolean).join(" · ") : "off"));
      var fill = q('[data-fill="' + b.slug + '"]');
      if (fill && css) fill.style.setProperty("--fill", css);
      var po = H[b.powerOn], wifi = num(H["sensor." + b.slug + "_wifi_signal_percent"]);
      var foot = po === undefined ? "" : po === C.restoreState ? "Comes back as " + (preset || "it was") + (br != null ? " at " + Math.round(br) + "%" : "") + " after the lamp is switched off at the base"
        : "⚠ Power-on is set to " + po + ", so it won't keep its colour after the lamp is switched off at the base";
      if (wifi != null) foot += (foot ? " · " : "") + "Wi-Fi " + Math.round(wifi) + "%";
      setText(q('[data-bfoot="' + b.slug + '"]'), foot);
    });
    setText($("bed-line"), H[C.bulbs[0] && C.bulbs[0].entity] === undefined ? "connecting" : bOn + " of " + C.bulbs.length + " on");
    var total = lights.length + C.bulbs.length;
    setText($("h-line"), Object.keys(H).length ? (nOn + bOn) + " of " + total + " lights on" : "connecting");
    each("[data-bulb]", function (b) { b.setAttribute("aria-pressed", String(+b.getAttribute("data-bulb") === st.bulb)); });
    each("[data-bulb-ctl]", function (el) { el.hidden = +el.getAttribute("data-bulb-ctl") !== st.bulb; });
    each(".slide input", fillSlide);

    C.plugs.forEach(function (p) {
      var watts = num(H[p.power]), on = p.light ? isOn(p.entity) : watts != null && watts > 0.5, off = H[p.online] === "off";
      setFlag(q('[data-plug="' + p.slug + '"]'), "data-on", on && !off);
      setText(q('[data-pw="' + p.slug + '"]'), watts == null ? "–" : (watts >= 10 ? Math.round(watts) : watts.toFixed(1)) + " W");
      var sub = q('[data-psub="' + p.slug + '"]');
      if (sub) D.paint(sub, esc(p.room || p.sub.split(" · ")[0]) + " · " + (off ? '<span class="bad">offline</span>' : p.light ? (on ? '<span class="on">on</span>' : "off")
        : '<span style="display:inline-flex;align-items:center;gap:.4rem">' + ic("lock") + "monitor only</span>"));
      var d = q('[data-plug="' + p.slug + '"]');
      if (d && d.open) D.paint(q('[data-plive="' + p.slug + '"]'), plugLive(p));
    });
    D.paint($("power-card"), powerCard());
    D.paint($("room-card"), roomCard());
  }

  function fillSlide(r) {
    var lo = +r.min || 0, hi = +r.max || 100, v = clamp(((+r.value) - lo) / (hi - lo) * 100, 0, 100);
    var box = r.closest(".slide");
    if (box && box.style.getPropertyValue("--v") !== String(v)) box.style.setProperty("--v", v);
  }

  function powerSeries(entity) { return st.power && st.power.series ? st.power.series[entity] || null : null; }
  // `key` names the chart's gradient: Home's copy needs its own, since a
  // gradient inside the hidden House view doesn't paint.
  function powerCard(key) {
    var C = CFG, H = st.ha, tot = 0, today = 0, any = false, max = 1;
    C.plugs.forEach(function (p) {
      var w = num(H[p.power]), e = num(H[p.energy]);
      if (w != null) { tot += w; any = true; max = Math.max(max, w); }
      if (e != null) today += e;
    });
    var sum = null;
    if (st.power && st.power.series) {
      var len = 0;
      C.plugs.forEach(function (p) { var s = powerSeries(p.power); if (s) len = Math.max(len, s.length); });
      sum = [];
      for (var i = 0; i < len; i++) {
        var v = null;
        C.plugs.forEach(function (p) { var s = powerSeries(p.power); if (s && s[i] != null) v = (v || 0) + s[i]; });
        sum.push(v);
      }
    }
    var mach = 0, lamps = 0;
    var rows = C.plugs.map(function (p) {
      var w = num(H[p.power]);
      if (w != null) { if (p.light) lamps += w; else mach += w; }
      return '<div class="pw-row"><span>' + esc(p.name) + "</span>" + bar(w ? 100 * w / max : 0, "", true) + "<b>" + (w == null ? "–" : w < 0.5 ? "off" : Math.round(w) + " W") + "</b></div>";
    }).join("");
    var peak = sum ? Math.max.apply(null, sum.filter(function (v) { return v != null; }).concat([1])) : 1;
    return card(head("bolt", "Power", "", "all " + C.plugs.length + " plugs") +
      '<div class="pw-now"><span><b>' + (any ? Math.round(tot) : "–") + '</b><span class="mut">W now</span></span><span>' + today.toFixed(2) + " kWh today<small>" +
      money(today * C.rate) + " so far at " + (C.rate * 100).toFixed(1) + "c a kWh</small></span></div>" +
      '<span class="note">machines ' + Math.round(mach) + " W · lights " + Math.round(lamps) + " W</span>" +
      (sum && sum.length > 1 ? chart(key || "power", [{ vals: sum, max: D.nice(peak * 1.05), color: "var(--ter)", fill: 0.3 }], 40, "All plugs, the last 24 hours") +
        '<div class="axis" style="margin-bottom:.8rem"><span>24 h ago</span><span>peak ' + Math.round(peak) + " W</span><span>now</span></div>" : '<div style="height:.6rem"></div>') + rows +
      costBlock(any ? tot : null));
  }

  // What the house costs if it keeps drawing what it draws now — the old
  // Power page's Cost Outlook. The supply charge is shown apart from it: it is
  // billed whether or not anything is plugged in.
  function costBlock(w) {
    var C = CFG, open = !!st.open.cost, kwhDay = w == null ? null : w * 24 / 1000;
    var at = function (days) { return kwhDay == null ? "–" : money(kwhDay * days * C.rate); };
    var s = '<details class="drop cost" data-k="cost"' + (open ? " open" : "") + '><summary><span>Cost outlook</span><span>' +
      (kwhDay == null ? "" : at(365) + " a year at this draw") + '<span class="chev">' + ic("chev") + "</span></span></summary>";
    if (!open) return s + "</details>";
    var line = function (k, v, small) { return '<div class="line"><span>' + k + "</span><b>" + v + (small ? "<small>" + small + "</small>" : "") + "</b></div>"; };
    return s + '<div class="cost-b">' +
      line("A day", at(1)) + line("A week", at(7)) + line("A month", at(30.44), kwhDay == null ? "" : (kwhDay * 30.44).toFixed(1) + " kWh") +
      line("A year", at(365)) + line("Rate", "$" + C.rate.toFixed(4) + " a kWh") +
      line("Supply charge", money(C.supplyDaily * 365) + " a year", "$" + C.supplyDaily.toFixed(2) + " a day, fixed") + "</div></details>";
  }

  function plugLive(p) {
    var H = st.ha, w = num(H[p.power]), v = num(H[p.voltage]), a = num(H[p.current]), e = num(H[p.energy]);
    var wifi = num(H[p.wifi]), db = num(H[p.wifiDb]), online = H[p.online];
    var s = powerSeries(p.power), g = "";
    if (s && s.length > 1) {
      var vals = s.filter(function (x) { return x != null; }), hi = Math.max.apply(null, vals.concat([w || 0, 1]));
      g = chart("plug-" + p.slug, [{ vals: s.concat([w]), max: D.nice(hi * 1.1), color: isOn(p.entity) || !p.light ? "var(--pri)" : "var(--mut)", fill: 0.3, sw: 1.6 }], 40, p.name + ", the last 24 hours") +
        '<div class="axis"><span>24 h ago</span><span>' + (vals.some(function (x) { return x > 0.5; }) ? "peak " + Math.round(hi) + " W" : "off all day") + "</span><span>now</span></div>";
    }
    var stat = function (k, val, unit) { return "<div><span>" + k + "</span><b>" + val + (unit ? ' <span class="unit">' + unit + "</span>" : "") + "</b></div>"; };
    var day = w != null ? w * 24 / 1000 : null;
    var line = function (k, val, small) { return '<div class="line"><span>' + k + "</span><b>" + val + (small ? "<small>" + small + "</small>" : "") + "</b></div>"; };
    return g + '<div class="kv">' + stat("Power", w == null ? "–" : w.toFixed(1), "W") + stat("Voltage", v == null ? "–" : v.toFixed(1), "V") + stat("Current", a == null ? "–" : a.toFixed(2), "A") +
      stat("Wi-Fi", wifi == null ? "–" : Math.round(wifi), "%") + stat("Signal", db == null ? "–" : Math.round(db), "dBm") +
      stat("Plug", online === "on" ? "online" : online === "off" ? "offline" : "–", "") + "</div>" +
      '<div style="margin-top:.8rem">' +
      line("Used today", e == null ? "–" : e.toFixed(2) + " kWh", e == null ? "" : money(e * CFG.rate)) +
      line("At this draw", day == null ? "–" : day > 0.005 ? day.toFixed(2) + " kWh a day" : "nothing", day > 0.005 ? "about " + money(day * 365 * CFG.rate) + " a year" : day != null ? "it is off" : "") +
      "</div>";
  }

  function roomCard() {
    var R = CFG.room, H = st.ha, t = num(H[R.temp]), hu = num(H[R.humidity]), on = H[R.online];
    var l = lvl(t, R.warn, R.bad);
    var word = on === "off" ? ["The sensor isn't answering", "bad"] : t == null ? ["Waiting for a reading", ""] : l === "bad" ? ["Hot", "bad"] : l === "warn" ? ["Warm", "warn"] : ["Comfortable", "ok"];
    return card(head("drop", esc(R.name), "", word[0], word[1]) +
      '<div class="clim">' +
      gauge({ frac: t == null ? 0 : (t - R.floor) / (R.ceiling - R.floor), num: t == null ? "–" : (P.temp === "f" ? deg(t) : t.toFixed(1)), unit: "°", label: "Temperature", color: "var(--ok)", lvl: l }) +
      gauge({ frac: (hu || 0) / 100, num: hu == null ? "–" : Math.round(hu), unit: "%", label: "Humidity", color: "var(--pri)" }) +
      '<div class="clim-b">Warm from <b>' + deg(R.warn) + "°</b>, hot from <b>" + deg(R.bad) + "°</b>. The Home ring reads the same sensor.</div></div>");
  }

  function allOff() {
    var C = CFG, ents = [];
    if (isOn(C.group.entity)) ents.push(C.group.entity);
    else C.group.members.forEach(function (m) { if (isOn(m)) ents.push(m); });
    C.bulbs.forEach(function (b) { if (isOn(b.entity)) ents.push(b.entity); });
    ents.forEach(function (e) {
      var b = q('#house .lrow [data-ha-toggle][data-ha-entity="' + e + '"], #house .grp [data-ha-toggle][data-ha-entity="' + e + '"]');
      if (b) b.click();
    });
  }

  // ── the Minecraft drop-down's summary line ────────────────────────────────
  var MC_WORD = { up: ["Running", "ok"], starting: ["Starting", ""], restarting: ["Crashed, restarting", "bad"], deaf: ["Not answering", "warn"],
    stopping: ["Stopping", ""], saving: ["Backing up", ""], failed: ["Failed", "bad"], crashed: ["Crashed", "bad"], off: ["Off", ""] };
  function mcShow() {
    var c = $("mc-card");
    if (c) c.hidden = !(CFG && CFG.minecraft) || st.server !== "system";
  }
  function mcLine(d) {
    var v = d && d.servers || [];
    var on = function (x) { return x.ping ? x.ping.online : 0; };
    var t;
    if (!v.length) t = "no servers";
    else if (v.length === 1) {
      var w = MC_WORD[v[0].phase] || MC_WORD.off;
      t = esc(v[0].name) + ' · <span class="' + w[1] + '">' + w[0] + "</span>" + (v[0].ping ? " · " + on(v[0]) + " of " + v[0].ping.max + " on" : "");
    } else {
      var up = v.filter(function (x) { return x.phase === "up"; }).length, bad = v.filter(function (x) { return (MC_WORD[x.phase] || [])[1] === "bad"; }).length;
      t = v.length + " servers · " + up + " running" + (bad ? ' · <span class="bad">' + bad + " in trouble</span>" : "") +
        " · " + v.reduce(function (n, x) { return n + on(x); }, 0) + " on";
    }
    D.paint($("mc-line"), t);
  }

  // ══ SETTINGS ══════════════════════════════════════════════════════════════
  // Home page: [setting, name, what it shows]. HOME_MORE are off until turned
  // on, and sit on Home in this order (renderHome, buildHomeLights).
  var HOME_MAIN = [["watching", "Watching", "Jellyfin and Wolf streams"], ["network", "Network and speed test", ""]];
  var HOME_MORE = [
    ["lights", "Lights", "the lounge room and the bedroom"],
    ["services", "Services", "each one's logo; a tap opens it"],
    ["downloads", "Downloads", "what SABnzbd is fetching"],
    ["drives", "Drives", "the pool, and each drive's health"],
    ["power", "Power", "what the plugs draw, and what it costs"],
    ["tailnet", "Tailnet", "every device on Tailscale"]
  ];
  function renderSettings() {
    var top = '<div class="ptitle"><div class="ptitle-row"><h2>SETTINGS</h2><button type="button" class="btn glass sm" data-act="done">' + ic("back") +
      'Done</button></div><p>For this phone</p></div>';
    var pics = THEMES.map(function (t) {
      var on = t.k === P.theme;
      return '<button type="button" class="pic" data-theme="' + t.k + '" aria-pressed="' + on + '" aria-label="' + t.name + ' theme" style="--pic:url(\'walls/' + t.k + '.jpg\');--pos:' + t.pos + '">' +
        '<span class="pic-l" style="background:' + t.surf + ";color:" + t.fg + '"><b>' + t.name + "</b><span>" + [t.pri, t.sec, t.ter].map(function (c) { return '<i style="background:' + c + '"></i>'; }).join("") +
        '</span></span><span class="pic-on" style="background:' + t.pri + ";color:" + t.onpri + '">' + ic("check") + "</span></button>";
    }).join("");
    var g = Math.round(P.glass * 100);
    var look = card(head("palette", "Colours") + '<span class="note" style="margin-top:.8rem">Pick one of your pictures. Each brings its own colours.</span>' +
      '<div class="pics">' + pics + "</div>" +
      '<div class="set-row"><span>Glass</span><div><input type="range" min="0" max="100" step="1" value="' + g + '" id="set-glass" aria-label="Glass"></div><output id="set-glass-v">' + g + "%</output></div>" +
      '<div class="set-row"><span>Text size</span><div>' + seg("text", [["s", "S"], ["m", "M"], ["l", "L"]], P.text, true) + "</div></div>");
    var rain = card('<div class="row last" style="padding:.2rem 0"><span class="ti" style="color:var(--pri)">' + ic("cloud") + '</span><span class="row-b"><span class="row-t">Rain on the glass</span>' +
      '<span class="row-s">your Rainglass shader, behind the cards</span></span>' + sw("Rain on the glass", P.rain, ' data-pref="rain"') + "</div>", ' style="padding:1.1rem 1.5rem"');
    var hrow = function (x, last) {
      return '<div class="row' + (last ? " last" : "") + '"><span class="row-b"><span class="row-t">' + x[1] + "</span>" + (x[2] ? '<span class="row-s">' + x[2] + "</span>" : "") +
        "</span>" + sw(x[1], P[x[0]], ' data-pref="' + x[0] + '"') + "</div>";
    };
    var home = card(head("home", "Home page") +
      HOME_MAIN.map(function (x, i) { return hrow(x, i === HOME_MAIN.length - 1); }).join("") +
      '<span class="note" style="margin-top:.4rem">More you can add. Each sits under the rest, in this order.</span>' +
      HOME_MORE.map(function (x, i) { return hrow(x, i === HOME_MORE.length - 1); }).join(""));
    var units = card(head("type", "Units") +
      '<div class="set-row" style="padding-top:1rem"><span>Temperature</span><div>' + seg("temp", [["c", "°C"], ["f", "°F"]], P.temp, true) + "</div></div>" +
      '<div class="set-row"><span>Speeds</span><div>' + seg("speed", [["mbit", "Mb/s"], ["mbyte", "MB/s"]], P.speed, true) + "</div></div>" +
      '<div class="set-row"><span>Clock</span><div>' + seg("clock", [["12", "12 h"], ["24", "24 h"]], P.clock, true) + "</div></div>");
    var about = card('<div class="head"><span class="head-l">' + ic("info") + "<b>Asgard</b></span>" +
      '<span class="head-r">' + esc(location.host) + "</span></div>" +
      '<span class="note" style="margin-top:.6rem">Settings here are kept on this phone. What you add to the shopping list and requests is marked Rock.</span>');
    D.paint($("settings"), top + look + rain + home + units + phoneCard() + about);
  }

  // ── the phone app (Modules/Server/phone-apps.nix) ─────────────────────────
  // In an Android browser: offer it. Inside the app (its user agent ends
  // "AsgardPhoneApp/<code>"): offer a newer build once the server has one.
  function phoneCard() {
    var A = CFG && CFG.phoneApp, ua = navigator.userAgent;
    if (!A) return "";
    var inApp = /AsgardPhoneApp\/(\d+)/.exec(ua);
    var get = '<a class="btn filled" style="margin-top:1.1rem" href="' + esc(A.file) + '" download>' + ic("dl") + "Download</a>";
    if (inApp) {
      if (+inApp[1] >= A.code) return "";
      return card(head("phone", "A new version of the app", "", "version " + esc(A.version)) +
        '<span class="note" style="margin-top:.6rem">Download it, open it from the notification and tap Update. Your settings stay.</span>' + get);
    }
    if (!/Android/i.test(ua)) return "";
    return card(head("phone", "Asgard as an app") +
      '<span class="note" style="margin-top:.6rem">Its own icon and its own window, with no address bar. Download it, open it, and let your browser install it when Android asks. The app keeps its own settings, so set your picture again there.</span>' + get);
  }

  function applyLook() {
    THEMES.forEach(function (t) { root.classList.toggle("th-" + t.k, t.k === P.theme); });
    if (P.text === "m") root.removeAttribute("data-text"); else root.setAttribute("data-text", P.text);
    root.style.setProperty("--glass", P.glass);
    var m = document.querySelector('meta[name="theme-color"]');
    if (m) m.setAttribute("content", theme().base);
    if (rain) rain.set({ wall: P.theme, active: P.rain });
  }

  // ── navigation ────────────────────────────────────────────────────────────
  var TABS = ["home", "server", "house", "eclipse", "lists"], scrolls = {};
  function where() { return st.settings ? "settings" : st.view + (st.view === "server" ? "/" + st.server : st.view === "lists" ? "/" + st.lists : ""); }
  function tabHash() { return st.view + (st.view === "server" ? "/" + st.server : st.view === "lists" ? "/" + st.lists : ""); }
  function apply(hash) {
    var before = where(), p = (hash || "").replace(/^#/, "").split("/");
    scrolls[before] = window.scrollY;
    st.settings = p[0] === "settings";
    if (!st.settings && TABS.indexOf(p[0]) >= 0) {
      st.view = p[0];
      if (p[0] === "server" && (p[1] === "system" || p[1] === "network")) st.server = p[1];
      if (p[0] === "lists" && (p[1] === "shopping" || p[1] === "requests")) st.lists = p[1];
    }
    var v = st.settings ? "settings" : st.view;
    each(".view", function (el) { el.hidden = el.getAttribute("data-view") !== v; });
    each("#navbar [data-tab]", function (b) {
      if (b.getAttribute("data-tab") === st.view) b.setAttribute("aria-current", "page"); else b.removeAttribute("aria-current");
    });
    root.classList.toggle("in-settings", st.settings);
    $("tb-cog").setAttribute("aria-pressed", String(st.settings));
    each("#srv-seg [data-sub]", function (b) { b.setAttribute("aria-selected", String(b.getAttribute("data-sub") === st.server)); });
    $("srv-system").hidden = st.server !== "system";
    $("srv-network").hidden = st.server !== "network";
    each("#lists-seg [data-sub]", function (b) { b.setAttribute("aria-selected", String(b.getAttribute("data-sub") === st.lists)); });
    $("lists-shopping").hidden = st.lists !== "shopping";
    $("lists-requests").hidden = st.lists !== "requests";
    mcShow();
    if (where() !== before) {
      dirty.all = 1;
      if (raf) { cancelAnimationFrame(raf); raf = 0; }
      flush();
      window.scrollTo(0, scrolls[where()] || 0);
      tick();
    }
  }
  function nav(h, push) {
    if (location.hash === "#" + h) { apply(h); return; }
    if (push) history.pushState({ settings: 1 }, "", "#" + h);
    else history.replaceState(history.state, "", "#" + h);
    apply(h);
  }
  window.addEventListener("popstate", function () { apply(location.hash); });

  // ── input ─────────────────────────────────────────────────────────────────
  document.addEventListener("click", function (e) {
    var t = e.target && e.target.closest ? e.target.closest("[data-tab],[data-sub],[data-go],#tb-cog,[data-act],[data-pref],[data-theme],[data-opt],[data-bulb],[data-hist]") : null;
    if (!t) return;
    if (t.hasAttribute("data-tab")) {
      var tab = t.getAttribute("data-tab");
      if (tab === st.view && !st.settings) { window.scrollTo({ top: 0, behavior: "smooth" }); return; }
      st.view = tab;
      return nav(tabHash());
    }
    if (t.hasAttribute("data-sub")) {
      if (t.closest("#srv-seg")) st.server = t.getAttribute("data-sub"); else st.lists = t.getAttribute("data-sub");
      return nav(tabHash());
    }
    if (t.hasAttribute("data-go")) return nav(t.getAttribute("data-go"));
    if (t.id === "tb-cog") return st.settings ? closeSettings() : nav("settings", true);
    if (t.hasAttribute("data-act")) {
      var a = t.getAttribute("data-act");
      if (a === "done") closeSettings();
      else if (a === "alloff") allOff();
      else if (a === "tsmore") { st.tsMore = true; soon(); }
      else if (a === "run" && !st.running && !st.sent) {
        st.sent = true; soon();
        D.post("net-api/run").catch(function () { /* the stream says if it started */ }).then(function () {
          setTimeout(function () { if (st.sent) { st.sent = false; soon(); } }, 6000);
        });
      }
      return;
    }
    if (t.hasAttribute("data-pref")) {
      var k = t.getAttribute("data-pref");
      P[k] = !P[k]; save();
      t.setAttribute("aria-checked", String(P[k]));
      if (k === "rain") applyLook();
      if (k === "lights") buildHomeLights();
      soon("settings");
      return;
    }
    if (t.hasAttribute("data-theme")) { P.theme = t.getAttribute("data-theme"); save(); applyLook(); soon("settings"); return; }
    if (t.hasAttribute("data-opt")) {
      var o = t.getAttribute("data-opt"), v = t.getAttribute("data-val");
      P[o] = v; save(); applyLook(); soon();
      dirty.settings = 1;
      return;
    }
    if (t.hasAttribute("data-bulb")) { st.bulb = +t.getAttribute("data-bulb"); updateHouse(); return; }
    if (t.hasAttribute("data-hist")) {
      var hh = t.getAttribute("data-hist").split(":"), H = st.hist;
      if (hh[0] === "range") { H.range = hh[1]; H.more = false; }
      else if (hh[0] === "metric") H.metric = hh[1];
      else if (hh[0] === "more") H.more = true;
      else if (hh[0] === "clear") {
        if (H.arm > Date.now()) {
          H.arm = 0;
          D.post("net-api/history/clear").then(function (j) {
            H.note = j && j.cleared != null ? "Cleared " + j.cleared + " tests." : "Couldn't clear the history.";
            H.cache = {}; soon();
            setTimeout(function () { H.note = ""; soon(); }, 6000);
          }).catch(function () { H.note = "Couldn't clear the history."; soon(); });
        } else {
          H.arm = Date.now() + 4000;
          setTimeout(function () { soon(); }, 4100);
        }
      }
      soon();
    }
  });
  function closeSettings() {
    if (history.state && history.state.settings) history.back();
    else nav(tabHash());
  }

  document.addEventListener("toggle", function (e) {
    var d = e.target;
    if (!d || !d.matches) return;
    if (d.matches("details[data-k]")) {
      var k = d.getAttribute("data-k");
      if (!!st.open[k] === d.open) return;
      st.open[k] = d.open;
      if (d.open && k.indexOf("day:") === 0 && !st.hist.cache[k.slice(4)]) fetchDay(k.slice(4));
      soon();
    } else if (d.matches("details.plug") && d.open) {
      updateHouse();
    }
  }, true);

  document.addEventListener("input", function (e) {
    var r = e.target;
    if (!r || !r.matches) return;
    if (r.matches(".slide input")) fillSlide(r);
    if (r.id === "set-glass") {
      P.glass = +r.value / 100;
      root.style.setProperty("--glass", P.glass);
      setText($("set-glass-v"), r.value + "%");
      clearTimeout(input.t);
      input.t = setTimeout(save, 300);
    }
  });
  var input = {};

  document.addEventListener("ha:state", function (e) {
    var d = e.detail || {};
    st.ha[d.entity] = d.state;
    soon("ha");
  });

  // ── the lists, once we know whose phone this is ───────────────────────────

  function loadScript(src, data) {
    var s = document.createElement("script");
    s.src = src;
    Object.keys(data || {}).forEach(function (k) { if (data[k] !== false) s.setAttribute("data-" + k, data[k] === true ? "" : data[k]); });
    document.body.appendChild(s);
  }
  function loadLists() {
    // The name the shared lists stamp on what is added from here — the same
    // as the admin Glance used, so the history reads the same.
    loadScript("shopping.js", { api: "shop-api", who: "Rock" });
    loadScript("requests.js", { api: "req-api", who: "Rock", admin: true });
    // the little messages to and from Kit-Kat: a bar in the top bar (hers too)
    loadScript("messages.js", { api: "msg-api", who: "Rock", them: "Kit-Kat", call: "My Honey ❤️", into: "tb-msg" });
  }

  // ── the clock and the slow fetches ────────────────────────────────────────
  function tick() {
    if (document.hidden) return;
    var v = st.settings ? "settings" : st.view;
    if (v === "home" || (v === "server" && st.server === "system")) poll("svc", "app-api/services", 60000, function () { soon(); });
    if ((v === "server" && st.server === "network") || v === "home") poll("ts", "ts-api/status", 60000, function () { soon(); });
    if (v === "house" || (v === "home" && P.power)) poll("power", "ha/history", 300000, function () { soon(); });
    soon("top");
  }

  // ── start ─────────────────────────────────────────────────────────────────
  var rain = null;
  function start(cfg) {
    CFG = cfg;
    buildHouse();
    buildHomeLights();
    loadScript("eclipse.js", { api: "eclipse-api", jellyfin: jf() });
    if (cfg.minecraft) {
      loadScript("minecraft.js", { api: "mc-api" });
      D.stream("mc-api/events", { init: mcLine, state: mcLine });
    }
    mcShow();
    loadLists();
    soon();
  }

  root.classList.toggle("th-" + P.theme, true);
  applyLook();
  if (window.AppRain) {
    try {
      rain = window.AppRain($("rain"), function (ok) { root.classList.toggle("rain-on", ok); });
    } catch (e) { rain = null; }
    if (rain) rain.set({ wall: P.theme, active: P.rain });
  }
  apply(location.hash || "#home");

  D.stream("stats-api/stream", {
    history: function (h) { st.cpu = (h.cpu || []).slice(-CPU_MAX); soon(); },
    snapshot: function (s) {
      st.stats = s; st.statsAt = Date.now();
      st.cpu.push(s.cpu ? s.cpu.total : null);
      if (st.cpu.length > CPU_MAX) st.cpu.splice(0, st.cpu.length - CPU_MAX);
      soon();
    }
  });
  D.stream("net-api/events", {
    init: function (d) {
      st.net = d; st.down = (d.live.hist_down || []).slice(); st.up = (d.live.hist_up || []).slice();
      st.lat = d.latency; st.speed = d.speedtest; st.running = d.running; st.days = d.history;
      soon();
    },
    tick: function (d) {
      if (!st.net) return;
      var l = st.net.live;
      l.down = d.d; l.up = d.u; l.ts_down = d.td; l.ts_up = d.tu;
      st.down.push(d.d); st.up.push(d.u);
      if (st.down.length > NET_MAX) { st.down.shift(); st.up.shift(); }
      var v = st.settings ? "" : st.view;
      if (v === "home" || (v === "server" && st.server === "network")) soon();
    },
    latency: function (d) { st.lat = d; },
    speedtest: function (d) {
      st.speed = d.speedtest; st.running = d.running; st.sent = false;
      if (d.history) {
        st.days = d.history;
        st.hist.cache = {};
        Object.keys(st.open).forEach(function (k) { if (st.open[k] && k.indexOf("day:") === 0) fetchDay(k.slice(4)); });
      }
      soon();
    }
  });
  D.stream("eclipse-api/events", { wolf: function (d) { st.wolf = d; soon(); } });

  getJSON("config.json").then(start).catch(function () {
    $("house").innerHTML = card(empty("Couldn't load the house's setup (config.json). Pull down to try again.", "info"));
  });

  tick();
  setInterval(tick, 5000);
  document.addEventListener("visibilitychange", function () { if (!document.hidden) { dirty.all = 1; tick(); soon(); } });
})();
