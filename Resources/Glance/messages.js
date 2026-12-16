// messages.js — little messages between rock and Kit-Kat, on both apps.
//
// Kit-Kat's request (2026-12-08): "a lil floating icon in the bottom left of
// the screen that can be pressed" to send each other little messages. The
// first go was a chat; rock (2026-12-11): too formal. "A little popup where
// messages are fleeting. Press and hold a lil icon and you can drag up to
// send a heart, left to send I love you, right to send a boop and down to
// exit." Then: "short tap still lets us send a small message which does have
// short history (2 days?)". So a message pops up under the bar, stays a few
// seconds and floats away, and the box behind a tap keeps two days of them.
// 2026-12-16, rock: the round button went from both apps into the TOP BAR
// (from the corner, "I love you" meant dragging off the screen's left edge).
// Holding it opened a half-circle under the bar for a day; then Kit-Kat: "the
// circle in the middle with the top side of the circle being the close", and
// rock wanted the same. So holding the bar opens a circle in the middle of
// the screen, and it stays open for a tap when let go with nothing picked.
//
//   loadScript("messages.js", { api: "msg-api", who: "Kit-Kat", them: "Rock", call: "My Honey ❤️", into: "tb-msg" })
//
// `who` is the name stamped on what this app sends and `them` the other
// person, as stored; `call` is what the screen calls them (rock: "My Honey
// ❤️" both ways). The backend is Resources/Messages/messages.py behind the
// app's /msg-api mount (its stream comes down the app's one-connection mux).
//
// Draws:
//   .ms-fab   in the slot `into` names, in the app's top bar: a bar with the
//             other person's name (.ms-bar) and a count of ones not yet shown
//             · hold it (or start dragging): .ms-ring, a circle in the
//               middle of the screen in four parts (.ms-fan): ✕ on top,
//               "I love you" left, "Boop!" right, ❤️ at the bottom. Slide
//               onto one and let go to send it (✕ closes). Let go on none
//               and it stays open: tap one, or ✕ or anywhere else to close.
//             · tap it: .ms-box, dropping down from the bar: the last two
//               days of messages (.ms-log) and a line to type one. In the
//               phone app it also has the notifications bell, and a line when
//               Android is in the way.
// and on <body>:
//   .ms-pop   a message that came in: under the bar for a few seconds, then
//             it floats off. Several come one after another. Tap to skip.
//             With the box open they go straight into its list instead.
//   .ms-air   hearts floating up from the bottom of the screen, for a heart
//             or an I love you, on both phones; a boop squishes the bar and
//             buzzes the phone
//   .ms-cheer fireworks and "100 hearts" when the hearts the two of them have
//             sent reach a milestone (Kit-Kat, 2026-12-16), and the same for
//             I love yous and boops (rock, the same day: each its own count).
//             messages.py keeps the counts, a secret (no number is shown
//             anywhere, and only the last milestone of each, `cheer`, comes
//             down). Each phone sets each off once (localStorage "ms-cheer",
//             "ms-cheer-love", "ms-cheer-boop").
//
// A message counts as read once it has popped up, or shown in the open box,
// on a phone that's looking: that is what clears the other phone's
// notification. Ones that came while the app was shut pop up when it next
// opens (the last five). The server forgets messages after two days.
//
// Sends are optimistic and queued: they go to the server one at a time and
// wait and retry with no network (every write on the server is idempotent,
// so a retry that had in fact landed does nothing twice).
//
// window.AsgardMessages = { open, phone } is for the phone app: open() from
// a tapped notification (or window.__asgardOpenChat, set before this loads)
// opens the box, unless messages are popping up already; phone() looks again
// at what Android allows (window.AsgardPhone).
(function () {
  "use strict";
  var D = window.Dash;
  if (!D || window.__asgardMessages) return;
  window.__asgardMessages = true;
  var esc = D.esc;
  var me = document.currentScript, cfg = (me && me.dataset) || {};
  var API = cfg.api || "msg-api";
  var WHO = (cfg.who || "").slice(0, 20), THEM = (cfg.them || "").slice(0, 20);
  var CALL = cfg.call || THEM;                       // shown, never stored
  var INTO = cfg.into ? document.getElementById(cfg.into) : null;   // the top bar's slot
  var HEAD = INTO && (INTO.closest("header") || INTO);
  var TEXT_LEN = 1000;
  var HOLD_MS = 240, DRAG_PX = 12;                   // when a press becomes the circle
  var REACH = 28;                                    // a slide past a part's edge still picks it
  var BACKLOG = 5;                                   // missed ones shown on opening
  var CHEER_KEY = "ms-cheer";                        // + "-love", "-boop": the last milestone this phone has celebrated
  var KEEP_S = 2 * 86400;                            // the box shows two days; messages.py forgets older ones
  var CALM = !!(window.matchMedia && matchMedia("(prefers-reduced-motion: reduce)").matches);
  var LOVE_RE = /^\s*i\s+love\s+(you|u)\b[\s!.❤️♥]*$/i;
  var LOVE = /❤|💕|💖|💗|💓|💞|💘|😘|🥰|😍|💜|🩷|🧡|💛|💚|💙|🤍|🖤/u;
  var BOOP_RE = /^\s*boo+p\b[\s!.👉]*$/i;
  // The four parts of the circle, a quarter each round its middle `at`, in
  // degrees (0 is right, 90 straight down, as on the screen). `send` null:
  // ✕, which only closes it.
  var WAYS = {
    top: { send: null, label: "Close", at: -90 },
    right: { send: "Boop!", face: "Boop!", label: "a boop", word: true, at: 0 },
    bottom: { send: "❤️", face: "❤️", label: "a heart", at: 90 },
    left: { send: "I love you", face: "I love you", label: "I love you", word: true, at: 180 }
  };
  // What the fireworks' note calls each count.
  var KIND_NOTE = { heart: "hearts ❤️", love: "I love yous", boop: "boops" };
  // a - b, as an angle from -180 to 180
  function off(a, b) { return ((a - b) % 360 + 540) % 360 - 180; }
  // The part under a point on the screen: in its quarter, from a little way
  // into the hole in the middle to REACH past the edge. Nowhere else is one.
  function wayAt(x, y) {
    var g = E.fan && E.fan._geo;
    if (!g) return null;
    var dx = x - g.cx, dy = y - g.cy, d = Math.hypot(dx, dy);
    if (d < g.r0 * 0.7 || d > g.R + REACH) return null;
    var a = Math.atan2(dy, dx) * 180 / Math.PI;
    for (var k in WAYS) if (Math.abs(off(a, WAYS[k].at)) <= 45) return k;
    return null;
  }

  function rid() {
    var a = new Uint8Array(8), s = "";
    (window.crypto || window.msCrypto).getRandomValues(a);
    for (var i = 0; i < 8; i++) s += (a[i] % 36).toString(36);
    return s + ("0" + (Date.now() % 1296).toString(36)).slice(-2);
  }
  function svg(d) {
    return '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + d + "</svg>";
  }
  var IC = {
    chat: svg('<path d="M4.5 5.5h15v10.5h-9l-5 4v-4h-1z"/><path d="M12 13.2l-2.3-2.2a1.4 1.4 0 0 1 2.3-1.6 1.4 1.4 0 0 1 2.3 1.6z" fill="currentColor" stroke-width="1.2"/>'),
    x: svg('<path d="M6 6l12 12M18 6L6 18"/>'),
    send: svg('<path d="M4 12l16-7-6 16-3-7z"/><path d="M11 14l9-9"/>'),
    bell: svg('<path d="M6 16.5v-5a6 6 0 0 1 12 0v5l1.5 2h-15z"/><path d="M10 21a2 2 0 0 0 4 0"/>'),
    bellOff: svg('<path d="M6 16.5v-5a6 6 0 0 1 12 0v5l1.5 2h-15z"/><path d="M10 21a2 2 0 0 0 4 0"/><path d="M4 3.5l16 17"/>')
  };
  // Only emoji (and the joiners that hold them together), three at most: drawn big.
  function bigEmoji(t) {
    if (!/^[\p{Extended_Pictographic}\p{Emoji_Component}‍️\s]+$/u.test(t) || /^[\d#*\s]+$/.test(t)) return false;
    var n = (t.match(/\p{Extended_Pictographic}/gu) || []).length;
    return n > 0 && n <= 3;
  }
  function loving(t) { return LOVE.test(t) || LOVE_RE.test(t); }
  function wordy(t) { return LOVE_RE.test(t) || BOOP_RE.test(t); }   // drawn in the handwriting
  function buzz(ms) { try { if (navigator.vibrate) navigator.vibrate(ms); } catch (e) { /* not allowed */ } }

  // ── state ─────────────────────────────────────────────────────────────────
  var srv = null, queue = [], busy = false, offline = false, delay = 2000, retryT = null;
  var ui = { lastN: null, pops: [], popping: null, popT: null, queued: {}, box: false, logSig: "", phone: null, note: "", noteT: null,
    cheer: [], cheered: {}, cheering: false, ring: null, pick: null, ringHist: false, backing: false };
  // ui.ring: null, "held" (the bar is held) or "open" (let go, waiting for a tap)
  var G = null;                                      // a press on the bar, while it lasts
  var T = null;                                      // a press on the open circle

  function current() {
    var s = { msgs: srv ? srv.msgs.slice() : [], read: Object.assign({}, srv ? srv.read : {}) };
    queue.forEach(function (o) { if (o.apply) o.apply(s); });
    return s;
  }
  function topN(s) { var n = 0; s.msgs.forEach(function (m) { if (m.n > n) n = m.n; }); return n; }
  function unread(s) {
    var seen = +(s.read[WHO] || 0);
    return s.msgs.filter(function (m) { return m.by !== WHO && m.n && m.n > seen; });
  }

  function take(s) {
    if (!s || !s.msgs) return;
    if (srv && s.sid === srv.sid && s.v < srv.v) return; // older than what we have
    var fresh = !srv || s.sid !== srv.sid;
    srv = s;
    var top = topN(s);
    var news = fresh ? unread(current()).slice(-BACKLOG)                 // missed while shut
      : s.msgs.filter(function (m) { return m.n > ui.lastN && m.by !== WHO; });
    ui.lastN = Math.max(fresh ? 0 : ui.lastN, top);
    if (ui.box && !document.hidden) {          // the open box lists them as they come: nothing to pop
      news.forEach(function (m) { effects(m.text || ""); });
      seenAll();
    } else {
      news.forEach(queuePop);
    }
    if (s.cheer) Object.keys(KIND_NOTE).forEach(function (k) { milestone(k, s.cheer[k]); });
    paint();
    nextPop();
  }
  // A milestone this phone hasn't celebrated yet waits until nothing is
  // popping up, then goes off (nextPop). One that's two days old by now (a
  // phone that was away, a fresh install) is only noted.
  function milestone(kind, c) {
    if (!c || !(c.m > 0)) return;
    if (!(kind in ui.cheered)) { try { ui.cheered[kind] = +localStorage.getItem(cheerKey(kind)) || 0; } catch (e) { ui.cheered[kind] = 0; } }
    if (c.m <= ui.cheered[kind] || ui.cheer.some(function (q) { return q.kind === kind && q.m >= c.m; })) return;
    if (c.at && c.at < Date.now() / 1000 - KEEP_S) { cheered(kind, c.m); return; }
    ui.cheer = ui.cheer.filter(function (q) { return q.kind !== kind; });
    ui.cheer.push({ kind: kind, m: c.m, at: c.at });
  }
  function cheerKey(kind) { return kind === "heart" ? CHEER_KEY : CHEER_KEY + "-" + kind; }
  function cheered(kind, m) {
    ui.cheered[kind] = Math.max(ui.cheered[kind] || 0, m);
    try { localStorage.setItem(cheerKey(kind), String(ui.cheered[kind])); } catch (e) { /* private */ }
  }

  // ── sending: one at a time, retried with no network ──────────────────────
  function send(path, body, apply) {
    queue.push({ path: path, body: body, apply: apply });
    paint();
    pump();
  }
  function pump() {
    if (busy || !queue.length) return;
    busy = true;
    var o = queue[0];
    fetch(API + "/" + o.path, { method: "POST", headers: { "X-Dash": "1", "Content-Type": "application/json" }, body: JSON.stringify(o.body) })
      .then(function (r) { return r.json().catch(function () { return {}; }).then(function (j) { j._status = r.status; return j; }); })
      .then(function (j) {
        busy = false;
        if (j._status >= 500) throw new Error("server");
        queue.shift();                          // done, or refused for good (4xx): either way off the queue
        offline = false; delay = 2000;
        if (j.state) take(j.state); else paint();
        pump();
      })
      .catch(function () {
        busy = false;
        offline = true;
        paint();
        clearTimeout(retryT);
        retryT = setTimeout(pump, delay);
        delay = Math.min(delay * 2, 30000);
      });
  }
  window.addEventListener("online", function () { delay = 2000; pump(); });

  function say(text) {
    text = String(text || "").replace(/\r\n?/g, "\n").trim().slice(0, TEXT_LEN);
    if (!text) return;
    var m = { id: rid(), by: WHO, text: text, at: Math.floor(Date.now() / 1000), pending: true };
    send("send", { id: m.id, by: WHO, text: text }, function (s) {
      if (!s.msgs.some(function (x) { return x.id === m.id; })) s.msgs.push(m);
    });
    if (loving(text)) hearts();
  }
  function markRead(n) {
    var s = current();
    if (n > +(s.read[WHO] || 0)) send("read", { by: WHO, n: n }, function (x) { x.read[WHO] = Math.max(+(x.read[WHO] || 0), n); });
  }
  function seenAll() { var n = topN(current()); if (n) markRead(n); }

  // ── the parts on the page ─────────────────────────────────────────────────
  var E = {};
  function build() {
    document.documentElement.classList.add("has-ms");
    var fab = el("button", "ms-fab ms-bar");
    fab.type = "button";
    fab.innerHTML = IC.chat + '<span class="ms-bar-name">' + esc(CALL) + '</span><i class="ms-badge" hidden></i>';
    var pop = el("button", "ms-pop");
    pop.type = "button";
    pop.hidden = true;
    var air = el("div", "ms-air");
    air.setAttribute("aria-hidden", "true");
    var ring = el("div", "ms-ring");
    ring.hidden = true;
    ring.setAttribute("aria-hidden", "true");
    ring.innerHTML = '<div class="ms-fan"><svg class="ms-fan-bg" aria-hidden="true"></svg>' + Object.keys(WAYS).map(function (k) {
      var w = WAYS[k];
      return '<div class="ms-way ms-' + k + (w.word ? " word" : "") + (w.send ? "" : " close") + '" data-way="' + k + '">' +
        '<span class="ms-face">' + (w.send ? esc(w.face) : IC.x) + '</span></div>';
    }).join("") + '</div>';
    var box = el("div", "ms-box");
    box.hidden = true;
    box.setAttribute("role", "dialog");
    box.setAttribute("aria-label", "Message " + CALL);
    box.innerHTML =
      '<div class="ms-box-top"><span class="ms-hint" data-ms-hint></span>' +
        '<button type="button" class="ms-x ms-bell" data-ms-bell hidden></button>' +
        '<button type="button" class="ms-x" data-ms-close aria-label="Close">' + IC.x + '</button></div>' +
      '<div class="ms-tip" data-ms-tip hidden></div>' +
      '<div class="ms-log" data-ms-log aria-live="polite"></div>' +
      '<form class="ms-compose" data-ms-form>' +
        '<textarea class="ms-in" rows="1" maxlength="' + TEXT_LEN + '" enterkeyhint="send" autocapitalize="sentences" placeholder="Message ' + esc(CALL) + '" aria-label="Message ' + esc(CALL) + '"></textarea>' +
        '<button type="submit" class="ms-send" aria-label="Send">' + IC.send + '</button>' +
      '</form>';
    var said = el("div", "ms-said");               // read out to a screen reader: "Sent", "From My Honey ❤️: …"
    said.setAttribute("aria-live", "polite");
    [air, ring, pop, box, said].forEach(function (x) { document.body.appendChild(x); });
    INTO.appendChild(fab);
    INTO.hidden = false;
    E = { fab: fab, badge: fab.querySelector(".ms-badge"), pop: pop, air: air, ring: ring, fan: ring.firstElementChild,
      bg: ring.querySelector(".ms-fan-bg"), box: box, hint: box.querySelector("[data-ms-hint]"), form: box.querySelector("[data-ms-form]"),
      input: box.querySelector(".ms-in"), bell: box.querySelector("[data-ms-bell]"), tip: box.querySelector("[data-ms-tip]"),
      log: box.querySelector("[data-ms-log]"), said: said };

    fab.addEventListener("pointerdown", press);
    fab.addEventListener("pointermove", drag);
    fab.addEventListener("pointerup", function (e) { release(e, false); });
    fab.addEventListener("pointercancel", function (e) { release(e, true); });
    fab.addEventListener("lostpointercapture", function (e) { release(e, true); });
    fab.addEventListener("contextmenu", function (e) { e.preventDefault(); });
    // A press must not move focus onto the button, off the box's line just
    // focused (so no keyboard on a phone): no focus on a mouse press, and no
    // mouse events at all after a touch, since the box has moved over the
    // button by then and they would land on it. Tab still reaches the button.
    fab.addEventListener("mousedown", function (e) { e.preventDefault(); });
    fab.addEventListener("touchend", function (e) { if (e.cancelable) e.preventDefault(); });
    fab.addEventListener("click", function (e) { if (e.detail === 0) openBox(); });   // Enter / Space
    ring.addEventListener("pointerdown", tapDown);
    ring.addEventListener("pointermove", tapMove);
    ring.addEventListener("pointerup", tapUp);
    ring.addEventListener("pointercancel", function (e) { if (T === e.pointerId) { T = null; hilite(null); } });
    ring.addEventListener("contextmenu", function (e) { e.preventDefault(); });
    // no click after a touch: the circle is gone by then, and it would land
    // on whatever the page has under it
    ring.addEventListener("touchend", function (e) { if (e.cancelable) e.preventDefault(); });
    pop.addEventListener("click", function () { endPop(true); });
    box.addEventListener("click", onBoxClick);
    // Its buttons keep the focus (and the keyboard) on the line: otherwise the
    // line's blur moves the box out from under the finger and the tap is lost.
    box.addEventListener("mousedown", function (e) { if (e.target.closest("button")) e.preventDefault(); });
    E.form.addEventListener("submit", function (e) { e.preventDefault(); sendBox(); });
    E.input.addEventListener("keydown", function (e) {
      if (e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); sendBox(); }
    });
    E.input.addEventListener("input", grow);
    E.input.addEventListener("focus", fit);
    E.input.addEventListener("blur", function () { setTimeout(fit, 200); });   // after a tap lands, not under it
    document.addEventListener("pointerdown", function (e) {
      if (ui.box && !E.box.contains(e.target) && !E.fab.contains(e.target)) closeBox();
      // the open circle: a press on the top bar (over it) closes it, and on
      // the bar itself does nothing else
      if (ui.ring === "open" && !E.ring.contains(e.target)) {
        closeRing(null);
        if (E.fab.contains(e.target)) e.stopPropagation();
      }
    }, true);
    document.addEventListener("keydown", function (e) {
      if (e.key !== "Escape") return;
      if (ui.ring) closeRing(null);
      else if (ui.box) closeBox();
    });
    document.addEventListener("visibilitychange", function () {
      if (document.hidden) return;
      if (ui.box && ui.pops.length) { ui.pops = []; seenAll(); }   // came while away: they're in the open list
      nextPop();
      phone();
    });
    window.addEventListener("popstate", function () {
      if (ui.backing) { ui.backing = false; return; }   // the circle's own step back
      if (ui.ring) closeRing(null, true);
      else if (ui.box) closeBox(true);
    });
    if (window.visualViewport) visualViewport.addEventListener("resize", fit);
    under();
    window.addEventListener("resize", function () { under(); if (ui.ring) circle(); });
    snug();
    // after the frame, not in it: a size it changes is the observer's again
    if (window.ResizeObserver) new ResizeObserver(function () { requestAnimationFrame(snug); }).observe(fab);
    if (document.fonts && document.fonts.status !== "loaded") document.fonts.ready.then(snug);
  }
  // The bar's name, whole or not at all: half a name reads as broken. Short
  // of room (Kit-Kat's top bar at 360 px, both at 320), the top bar first
  // gets .ms-tight, which each app's app.css answers by dropping its own name
  // and keeping its dot or flower; still short, the bar is just its icon.
  // Tried afresh whenever the bar's room changes (a rotation, the clock).
  function snug() {
    var name = E.fab.querySelector(".ms-bar-name"), cut = function () { return name.scrollWidth > name.clientWidth + 0.5; };
    E.fab.classList.remove("snug");
    if (HEAD) HEAD.classList.remove("ms-tight");
    if (cut() && HEAD) HEAD.classList.add("ms-tight");
    if (cut()) E.fab.classList.add("snug");
  }
  // Where the box, the pops and the circle start: just under the top bar.
  function underY() { return HEAD.getBoundingClientRect().bottom || E.fab.getBoundingClientRect().bottom; }
  function under() {
    document.documentElement.style.setProperty("--ms-under", Math.round(underY() + 8) + "px");
  }
  function el(tag, cls) { var x = document.createElement(tag); x.className = cls; return x; }

  // ── hold the bar: the circle ──────────────────────────────────────────────
  function press(e) {
    if (G || ui.ring || (e.button && e.button > 0)) return;
    G = { id: e.pointerId, x: e.clientX, y: e.clientY, t: setTimeout(openRing, HOLD_MS) };
    try { E.fab.setPointerCapture(e.pointerId); } catch (x) { /* old browser */ }
    E.fab.classList.add("press");
  }
  function drag(e) {
    if (!G || e.pointerId !== G.id) return;
    if (!ui.ring && Math.hypot(e.clientX - G.x, e.clientY - G.y) > DRAG_PX) openRing();
    if (ui.ring !== "held") return;
    e.preventDefault();
    hilite(wayAt(e.clientX, e.clientY));
  }
  // Let go: on a part, that (✕ closes); on none, the circle stays for a tap.
  function release(e, cancel) {
    if (!G || e.pointerId !== G.id) return;
    clearTimeout(G.t);
    G = null;
    E.fab.classList.remove("press");
    if (ui.ring === "held") {
      var k = cancel ? null : wayAt(e.clientX, e.clientY);
      if (cancel) closeRing(null);
      else if (k) closeRing(k);
      else stay();
    } else if (!ui.ring && !cancel) openBox();
  }
  function hilite(k) {
    if (k === ui.pick) return;
    ui.pick = k;
    E.ring.querySelectorAll("[data-way]").forEach(function (w) { w.classList.toggle("on", w.getAttribute("data-way") === k); });
    E.ring.classList.toggle("picking", !!k);
    if (k) buzz(8);
  }
  function openRing() {
    if (!G || ui.ring) return;
    clearTimeout(G.t);
    ui.ring = "held";
    if (ui.box) closeBox();
    ui.pick = "";
    hilite(null);
    E.ring.classList.remove("going", "stay");
    E.ring.hidden = false;                         // laid out (not yet seen), so circle() can measure
    circle();
    if (document.fonts && document.fonts.status !== "loaded") document.fonts.ready.then(settle);
    E.fab.classList.add("lifted");
    HEAD.classList.add("ms-over");                 // the bar stays bright, over the dimmed page
    void E.ring.offsetWidth;
    E.ring.classList.add("open");
    buzz(14);
  }
  // Let go with nothing picked: it stays, taking taps itself, and Back closes it.
  function stay() {
    ui.ring = "open";
    hilite(null);
    E.ring.classList.add("stay");
    try { history.pushState({ msRing: 1 }, "", location.href); ui.ringHist = true; } catch (e) { /* sandboxed */ }
  }
  function tapDown(e) {
    if (ui.ring !== "open" || T !== null) return;
    T = e.pointerId;
    try { E.ring.setPointerCapture(e.pointerId); } catch (x) { /* old browser */ }
    hilite(wayAt(e.clientX, e.clientY));
  }
  function tapMove(e) { if (T === e.pointerId) hilite(wayAt(e.clientX, e.clientY)); }
  // a part sends; ✕, the middle or anywhere else closes
  function tapUp(e) {
    if (T !== e.pointerId) return;
    T = null;
    closeRing(wayAt(e.clientX, e.clientY));
  }
  function closeRing(k, fromHistory) {
    if (!ui.ring) return;
    var way = k && WAYS[k];
    if (way && way.send) {
      say(way.send);
      fly(E.ring.querySelector(".ms-" + k + " .ms-face"));
      E.said.textContent = "Sent " + (way.label || way.send) + " to " + CALL;
      buzz(30);
    }
    var back = ui.ringHist && !fromHistory;
    ui.ring = null;
    ui.ringHist = false;
    T = null;
    E.ring.classList.remove("open", "stay");
    E.ring.classList.add("going");
    E.fab.classList.remove("lifted");
    if (back) { ui.backing = true; try { history.back(); } catch (e) { ui.backing = false; } }
    setTimeout(function () {
      if (ui.ring) return;                         // opened again meanwhile
      E.ring.hidden = true;
      E.ring.classList.remove("going");
      HEAD.classList.remove("ms-over");
      nextPop();
    }, CALM ? 0 : 220);
  }
  // The circle: in the middle of the screen (lower, under the top bar, on a
  // short one), as big as the phone allows. Its four parts are drawn here, as
  // its size follows the screen's: each a quarter ring, gaps between, corners
  // rounded by a stroke of its own colour.
  function circle() {
    var vv = window.visualViewport, H = vv ? vv.height : innerHeight, W = innerWidth, top = underY() + 12;
    var R = Math.round(Math.max(90, Math.min(176, (W - 24) / 2, (H - top - 12) / 2)));
    var r0 = Math.round(R * 0.3), gap = 6, s = 10;
    var cx = Math.round(W / 2), cy = Math.round(Math.max(H / 2, top + R));
    E.fan.style.left = cx + "px";
    E.fan.style.top = cy + "px";
    E.fan.style.setProperty("--fk", Math.min(1.05, R / 168).toFixed(3));   // the words grow and shrink with it (settle() makes sure they fit)
    var mid = (r0 + R) / 2, h = "";
    function pt(r, a) { a *= Math.PI / 180; return (r * Math.cos(a)).toFixed(1) + " " + (r * Math.sin(a)).toFixed(1); }
    Object.keys(WAYS).forEach(function (k) {
      var w = WAYS[k], ro = R - s / 2, ri = r0 + s / 2;
      var o = (gap + s) / 2 / ro * 180 / Math.PI, i = (gap + s) / 2 / ri * 180 / Math.PI;
      var a0 = w.at - 45, a1 = w.at + 45;
      // a picked part steps out along its middle, its word with it
      var step = "--nx:" + pt(6, w.at).replace(" ", "px;--ny:") + "px";
      h += '<path class="ms-wedge' + (w.send ? "" : " close") + '" data-way="' + k + '" style="' + step + '" d="M' + pt(ro, a0 + o) +
        " A" + ro + " " + ro + " 0 0 1 " + pt(ro, a1 - o) + " L" + pt(ri, a1 - i) +
        " A" + ri + " " + ri + " 0 0 0 " + pt(ri, a0 + i) + 'Z"/>';
      var el = E.fan.querySelector(".ms-" + k);
      el.style.cssText = step;
      el._home = { r: mid, a: w.at };
    });
    E.fan._geo = { cx: cx, cy: cy, R: R, r0: r0, inner: r0 + 8, outer: R - 12, side: gap / 2 + 8 };
    E.bg.setAttribute("viewBox", -R + " " + -R + " " + 2 * R + " " + 2 * R);
    E.bg.style.width = E.bg.style.height = 2 * R + "px";
    E.bg.style.left = E.bg.style.top = -R + "px";
    E.bg.innerHTML = h;
    settle();
  }
  // Each word (or the heart, or ✕), kept wholly inside its part: clear of the
  // outer edge, of the hole in the middle and of the sides, even grown as a
  // picked one is. Tried from the middle of the part outwards, nearest first;
  // when no spot will do, a size smaller and again (--sk).
  function settle() {
    var geo = E.fan._geo;
    if (!geo || E.ring.hidden) return;
    Object.keys(WAYS).forEach(function (k) {
      var el = E.fan.querySelector(".ms-" + k), sk = 1, best = null;
      el.style.setProperty("--sk", "1");
      for (var tries = 0; tries < 9; tries++) {
        best = place(k, el);
        if (!best || best.v === 0) break;
        sk *= 0.9;
        el.style.setProperty("--sk", sk.toFixed(3));
      }
      if (!best) return;
      var t = best.a * Math.PI / 180;
      el.style.left = (best.r * Math.cos(t)).toFixed(1) + "px";
      el.style.top = (best.r * Math.sin(t)).toFixed(1) + "px";
    });
  }
  // The best spot for one part's word at its size now: the first that clears
  // everything, nearest the middle of the part, else the least overlap.
  function place(k, el) {
    var geo = E.fan._geo, w = WAYS[k], home = el._home, W = el.offsetWidth, H = el.offsetHeight;
    if (!home || !W) return null;
    // the face as drawn (emoji and the handwriting reach past their boxes:
    // 3 px more all round), from the middle, and 12% bigger as a picked one is
    var parts = [].filter.call(el.children, function (c) { return !c.hidden && c.offsetWidth; }).map(function (c) {
      return { dx: (c.offsetLeft + c.offsetWidth / 2 - W / 2) * 1.12, dy: (c.offsetTop + c.offsetHeight / 2 - H / 2) * 1.12,
        hw: (c.offsetWidth / 2 + 3) * 1.12, hh: (c.offsetHeight / 2 + 3) * 1.12 };
    });
    function over(r, a) {
      var t = a * Math.PI / 180, X = r * Math.cos(t), Y = r * Math.sin(t), worst = 0;
      parts.forEach(function (b) {
        var x = X + b.dx, y = Y + b.dy, hw = b.hw, hh = b.hh;
        worst = Math.max(worst, Math.hypot(Math.abs(x) + hw, Math.abs(y) + hh) - geo.outer);
        worst = Math.max(worst, geo.inner - Math.hypot(Math.max(0, Math.abs(x) - hw), Math.max(0, Math.abs(y) - hh)));
        [[x - hw, y - hh], [x + hw, y - hh], [x - hw, y + hh], [x + hw, y + hh]].forEach(function (c) {
          var rc = Math.hypot(c[0], c[1]), d = geo.side / Math.max(rc, 1) * 180 / Math.PI;
          worst = Math.max(worst, (Math.abs(off(Math.atan2(c[1], c[0]) * 180 / Math.PI, w.at)) - (45 - d)) * rc * Math.PI / 180);
        });
      });
      return worst;
    }
    var best = null;
    for (var dr = 0; dr <= 70; dr += 2) {
      for (var j = 0; j <= 20; j++) {
        var da = (j % 2 ? 1 : -1) * Math.ceil(j / 2) * 2;
        [home.r - dr, home.r + dr].forEach(function (r) {
          var v = Math.max(0, over(r, home.a + da)), cost = dr + 2 * Math.abs(da);
          if (!best || v < best.v || (v === best.v && cost < best.cost)) best = { v: v, cost: cost, r: r, a: home.a + da };
        });
      }
      if (best && best.v === 0 && best.cost <= dr) break;
    }
    return best;
  }
  // What was sent lifts off and fades, so it's clear it went.
  function fly(from) {
    if (!from || CALM) return;
    var r = from.getBoundingClientRect(), f = from.cloneNode(true);
    f.setAttribute("class", "ms-fly" + (from.parentNode.classList.contains("word") ? " word" : ""));
    f.style.left = (r.left + r.width / 2) + "px";
    f.style.top = (r.top + r.height / 2) + "px";
    E.air.appendChild(f);
    setTimeout(function () { f.remove(); }, 1300);
  }

  // ── tap: the last two days, and a line to type one ───────────────────────
  // `quiet`: from a notification, so no keyboard.
  function openBox(quiet) {
    if (ui.box) { closeBox(); return; }
    ui.box = true;
    ui.pops = [];                              // what was waiting to pop up is in the list
    if (ui.popping) endPop(true);
    E.box.hidden = false;
    try { history.pushState({ msOpen: 1 }, "", location.href); } catch (e) { /* sandboxed */ }
    void E.box.offsetWidth;
    E.box.classList.add("open");
    ui.logSig = "";
    paint();
    scrollLog();
    seenAll();
    phone();
    if (quiet !== true) E.input.focus();
    fit();
  }
  function closeBox(fromHistory) {
    if (!ui.box) return;
    ui.box = false;
    E.box.classList.remove("open");
    E.input.blur();
    setTimeout(function () { if (!ui.box) E.box.hidden = true; }, CALM ? 0 : 200);
    if (!fromHistory && history.state && history.state.msOpen) { try { history.back(); } catch (e) { /* */ } }
    placePop();
  }
  function onBoxClick(e) {
    var t = e.target, x;
    if (t.closest("[data-ms-close]")) { closeBox(); return; }
    if (t.closest("[data-ms-bell]")) { bell(); return; }
    if ((x = t.closest("[data-ms-allow]"))) allow(x.getAttribute("data-ms-allow"));
  }
  function grow() {
    E.input.style.height = "auto";
    E.input.style.height = Math.min(E.input.scrollHeight, 96) + "px";
  }
  function sendBox() {
    var t = E.input.value;
    if (!t.trim()) { E.input.focus(); return; }
    say(t);
    E.input.value = "";
    grow();
    E.said.textContent = "Sent to " + CALL;
    scrollLog();
    E.input.focus();
  }
  // The box's list: the last two days, theirs left and yours right in the
  // accent, a day name where the day changes. Drawn again only when it differs.
  function renderLog() {
    var now = Date.now() / 1000, day = null, h = "";
    var list = current().msgs.filter(function (m) { return !m.at || m.at > now - KEEP_S; });
    list.forEach(function (m) {
      var d = dayName(m.at || now), text = m.text || "";
      if (d !== day) { day = d; h += '<div class="ms-day"><span>' + esc(d) + '</span></div>'; }
      h += '<div class="ms-m' + (m.by === WHO ? " mine" : "") + (m.pending ? " pending" : "") +
        (bigEmoji(text) ? " big" : wordy(text) ? " word" : "") + '"><span class="ms-t">' + esc(text).replace(/\n/g, "<br>") +
        '</span><time>' + esc(clock(m.at || now)) + '</time></div>';
    });
    if (!list.length) h = '<p class="ms-empty">Nothing in the last two days.</p>';
    if (h === ui.logSig) return;
    var L = E.log, atEnd = L.scrollHeight - L.scrollTop - L.clientHeight < 48;
    ui.logSig = h;
    L.innerHTML = h;
    if (atEnd) L.scrollTop = L.scrollHeight;
  }
  function scrollLog() { if (E.log) E.log.scrollTop = E.log.scrollHeight; }
  function dayName(at) {
    var d = new Date(at * 1000), t = new Date(), y = new Date();
    y.setDate(t.getDate() - 1);
    if (d.toDateString() === t.toDateString()) return "Today";
    if (d.toDateString() === y.toDateString()) return "Yesterday";
    return d.toLocaleDateString([], { weekday: "long" });
  }
  function clock(at) {
    return new Date(at * 1000).toLocaleTimeString([], { hour: "numeric", minute: "2-digit" }).replace(/\s+/g, " ").toLowerCase();
  }
  // The box hangs from the top bar, so the keyboard is never in its way:
  // this only follows the bar (the window shrinks for the keyboard in the
  // phone app, and a rotation moves things).
  function fit() {
    if (!ui.box) return;
    under();
    placePop();
  }

  // ── what comes in: pops that float away ──────────────────────────────────
  function queuePop(m) {
    if (ui.queued[m.id]) return;
    ui.queued[m.id] = 1;
    ui.pops.push(m);
  }
  function nextPop() {
    paint();
    if (ui.popping || document.hidden || ui.ring || !E.pop) return;
    if (ui.box || !ui.pops.length) { if (ui.cheer.length) cheer(); return; }
    var m = ui.pops.shift(), text = m.text || "";
    var big = bigEmoji(text), word = wordy(text);
    ui.popping = m;
    E.pop.className = "ms-pop" + (big ? " big" : "") + (word ? " word" : "") + (BOOP_RE.test(text) ? " boop" : "");
    E.pop.innerHTML = '<b>' + esc(CALL) + '</b><span>' + esc(text).replace(/\n/g, "<br>") + '</span>';
    E.pop.setAttribute("aria-label", "From " + CALL + ": " + text + ". Tap to close.");
    E.said.textContent = "From " + CALL + ": " + text;
    E.pop.hidden = false;
    placePop();
    void E.pop.offsetWidth;
    E.pop.classList.add("show");
    effects(text);
    if (m.n) markRead(m.n);
    var ms = big || word ? 4500 : Math.min(12000, 4000 + 55 * text.length);
    clearTimeout(ui.popT);
    ui.popT = setTimeout(endPop, ms);
    paint();
  }
  function endPop(tapped) {
    clearTimeout(ui.popT);
    if (!ui.popping) return;
    ui.popping = null;
    E.pop.classList.remove("show");
    E.pop.classList.add("away");
    setTimeout(function () {
      if (ui.popping) return;
      E.pop.hidden = true;
      E.pop.classList.remove("away");
      nextPop();
    }, CALM || tapped === true ? 150 : 650);
  }
  // Under the bar, or under the box while it's open.
  function placePop() {
    if (!E.pop) return;
    E.pop.style.top = ui.box && !E.box.hidden ? (E.box.getBoundingClientRect().bottom + 10) + "px" : "";
  }
  // What a message does as it arrives: hearts for a heart, a squish for a boop.
  function effects(text) {
    if (loving(text)) hearts();
    if (BOOP_RE.test(text)) booped();
  }
  function booped() {
    buzz([18, 70, 18]);
    if (CALM || !E.fab) return;
    E.fab.classList.remove("booped");
    void E.fab.offsetWidth;
    E.fab.classList.add("booped");
    setTimeout(function () { E.fab.classList.remove("booped"); }, 700);
  }
  // Hearts float up from the bottom of the screen (from the bar they'd be
  // off the top at once).
  function hearts() {
    if (CALM || !E.air) return;
    var r = { left: innerWidth / 2 - 60, width: 120, top: innerHeight - 200, height: 0 };
    var pick = ["❤️", "💕", "💖", "💗", "🩷"];
    for (var i = 0; i < 12; i++) {
      var h = document.createElement("i");
      h.textContent = pick[i % pick.length];
      h.style.left = (r.left + r.width / 2 + (Math.random() * 160 - 80)) + "px";
      h.style.top = (r.top + r.height / 2) + "px";
      h.style.setProperty("--dx", (Math.random() * 120 - 60).toFixed(0) + "px");
      h.style.setProperty("--s", (0.8 + Math.random() * 0.9).toFixed(2));
      h.style.animationDelay = (i * 70) + "ms";
      E.air.appendChild(h);
      setTimeout(function (x) { x.remove(); }.bind(null, h), 2600 + i * 70);
    }
  }

  // ── the counts: fireworks at 10, 20, 50, 100 … of each ────────────────────
  // A moment after the message that got there (its own hearts float up
  // first), fireworks over the whole screen and a note in the middle. Tap the
  // note to close it early. Under reduce motion: the note alone. Two at once
  // (an "I love you ❤️") go one after the other.
  var CHEER_COLOURS = ["#ff5c8a", "#ff8fb3", "#ffd166", "#ffffff", "#ff3b5c", "#c58bff", "#7fd3ff"];
  function cheer() {
    if (ui.cheering || !ui.cheer.length) return;
    var c = ui.cheer.shift(), what = KIND_NOTE[c.kind] || KIND_NOTE.heart;
    ui.cheering = true;
    cheered(c.kind, c.m);
    setTimeout(function () {
      var note = el("button", "ms-cheer-note");
      note.type = "button";
      note.innerHTML = '<b>' + c.m.toLocaleString() + '</b><span>' + esc(what) + '</span><small>sent between you two</small>';
      note.setAttribute("aria-label", c.m + " " + what + " sent between you two. Tap to close.");
      E.said.textContent = c.m + " " + what + " sent between you two";
      var sky = null;
      if (!CALM) { sky = el("canvas", "ms-cheer"); sky.setAttribute("aria-hidden", "true"); document.body.appendChild(sky); }
      document.body.appendChild(note);
      void note.offsetWidth;
      note.classList.add("show");
      buzz([40, 80, 40, 80, 120]);
      var stop = sky ? fireworks(sky) : function () {};
      var done = false;
      function finish() {
        if (done) return;
        done = true;
        note.classList.remove("show");
        note.classList.add("away");
        if (sky) sky.classList.add("away");
        stop();
        setTimeout(function () { stop(true); note.remove(); if (sky) sky.remove(); ui.cheering = false; nextPop(); }, CALM ? 0 : 700);
      }
      note.addEventListener("click", finish);
      setTimeout(finish, CALM ? 4500 : 6500);
    }, CALM ? 0 : 900);
  }
  // Rockets from the bottom that burst into sparks; the last one bursts into
  // a heart. Returns a function that lets the sparks in the air fade out.
  function fireworks(cv) {
    var dpr = Math.min(window.devicePixelRatio || 1, 2), W = innerWidth, H = innerHeight;
    cv.width = Math.round(W * dpr);
    cv.height = Math.round(H * dpr);
    var g = cv.getContext("2d");
    if (!g) return function () {};
    g.scale(dpr, dpr);
    var accent = getComputedStyle(document.documentElement).getPropertyValue("--ag-accent").trim();
    var colours = accent ? CHEER_COLOURS.concat([accent, accent]) : CHEER_COLOURS;
    var rockets = [], sparks = [], t0 = performance.now(), last = t0, launched = 0, raf = 0, ending = false;
    var PLAN = [0, 350, 800, 1150, 1600, 2000, 2500, 3300];   // ms after the start; the last is the heart
    var unit = Math.min(1.5, Math.min(W, H) / 400);          // the size of a burst: a phone's width, not a desktop's
    function launch(i) {
      var heart = i === PLAN.length - 1;
      var x = heart ? W / 2 : W * (0.18 + Math.random() * 0.64);
      var top = heart ? H * 0.27 : H * (0.12 + Math.random() * 0.3);   // the heart above the note (top 64%)
      rockets.push({ x: x, y: H + 10, vy: -Math.sqrt(2 * 900 * (H + 10 - top)), top: top, heart: heart,
        c: heart ? "#ff4d7d" : colours[(Math.random() * colours.length) | 0] });
    }
    function burst(r) {
      var n = r.heart ? 110 : 64 + ((Math.random() * 28) | 0), c2 = colours[(Math.random() * colours.length) | 0];
      for (var i = 0; i < n; i++) {
        var a = (i / n) * Math.PI * 2, vx, vy;
        if (r.heart) {               // the heart curve, scaled to a speed
          var hx = 16 * Math.pow(Math.sin(a), 3), hy = -(13 * Math.cos(a) - 5 * Math.cos(2 * a) - 2 * Math.cos(3 * a) - Math.cos(4 * a));
          vx = hx * 9 * unit; vy = hy * 9 * unit;
        } else {
          var sp = (120 + Math.random() * 110) * unit;
          vx = Math.cos(a) * sp; vy = Math.sin(a) * sp;
        }
        sparks.push({ x: r.x, y: r.y, px: r.x, py: r.y, vx: vx, vy: vy, life: 0, max: r.heart ? 1.9 : 1.2 + Math.random() * 0.6,
          c: r.heart ? (i % 3 ? "#ff4d7d" : "#ffb3c8") : (i % 4 ? r.c : c2), heart: r.heart });
      }
    }
    function frame(now) {
      var dt = Math.min(0.05, (now - last) / 1000), since = now - t0;
      last = now;
      while (!ending && launched < PLAN.length && since >= PLAN[launched]) launch(launched++);
      g.globalCompositeOperation = "destination-out";       // trails: what was drawn fades
      g.fillStyle = "rgba(0,0,0,0.2)";
      g.fillRect(0, 0, W, H);
      g.globalCompositeOperation = "lighter";
      rockets = rockets.filter(function (r) {
        var py = r.y;
        r.vy += 900 * dt;
        r.y += r.vy * dt;
        line(r.x, py, r.x, r.y, r.c, 2.6, 1);
        if (r.vy >= 0 || r.y <= r.top) { burst(r); return false; }
        return true;
      });
      sparks = sparks.filter(function (p) {
        p.life += dt;
        if (p.life >= p.max) return false;
        var drag = Math.pow(p.heart ? 0.985 : 0.97, dt * 60);   // per 60th of a second, whatever the refresh
        p.vx *= drag; p.vy = p.vy * drag + (p.heart ? 40 : 120) * dt;
        p.px = p.x; p.py = p.y;
        p.x += p.vx * dt; p.y += p.vy * dt;
        var k = 1 - p.life / p.max;
        line(p.px, p.py, p.x, p.y, p.c, p.heart ? 3.4 : 3, Math.min(1, 1.6 * k * k));
        return true;
      });
      if (rockets.length || sparks.length || (!ending && launched < PLAN.length)) raf = requestAnimationFrame(frame);
      else g.clearRect(0, 0, W, H);
    }
    function line(x1, y1, x2, y2, c, w, a) {
      g.globalAlpha = a;
      g.strokeStyle = c;
      g.lineWidth = w;
      g.lineCap = "round";
      g.beginPath();
      g.moveTo(x1, y1);
      g.lineTo(x2 + 0.01, y2);
      g.stroke();
      g.globalAlpha = 1;
    }
    raf = requestAnimationFrame(frame);
    return function (kill) { ending = true; if (kill) cancelAnimationFrame(raf); };
  }

  // ── painting ──────────────────────────────────────────────────────────────
  function paint() {
    if (!E.fab) return;
    var waiting = ui.pops.length, held = offline && queue.length;
    E.badge.hidden = !waiting;
    E.badge.textContent = waiting > 9 ? "9+" : String(waiting);
    E.fab.classList.toggle("unread", !!waiting);
    E.fab.classList.toggle("waiting", !!held);
    E.fab.setAttribute("aria-label", "Messages with " + CALL + (waiting ? ", " + waiting + " new" : "") +
      ". Tap for the last two days, or hold for a circle: slide onto a heart (below), I love you (left) or a boop (right) and let go, or let go and tap one.");
    if (ui.box) {
      E.hint.innerHTML = held ? "Waiting for Asgard. It sends when it's back."
        : ui.note ? esc(ui.note) : "<b>Last two days</b> Hold the bar for ❤️, I love you or Boop!";
      renderLog();
    }
  }

  // ── the phone app: notifications while it is shut ─────────────────────────
  // Only in the Android app (Resources/Phone-App), which answers notifyState()
  // with { able, on, allowed, unrestricted, link }: built for messages, the bell
  // on, Android letting it notify, out of battery optimisation, and its "Ready
  // for messages" notification still showing (1.4 on; Kit-Kat didn't want it).
  function phone() {
    var P = window.AsgardPhone;
    if (!P || !P.notifyState) return;
    try { ui.phone = JSON.parse(P.notifyState()) || null; } catch (e) { ui.phone = null; }
    paintPhone();
  }
  function bell() {
    var p = ui.phone;
    if (!p || !window.AsgardPhone) return;
    var on = !p.on;
    window.AsgardPhone.setNotify(on);
    p.on = on;
    note(on ? "Notifications on for this phone" : "Notifications off for this phone");
    paintPhone();
  }
  function allow(what) {
    var P = window.AsgardPhone;
    if (!P) return;
    if (what === "later" || what === "keep") {
      try { localStorage.setItem(what === "later" ? "ms-bg-later" : "ms-link-keep", "1"); } catch (e) { /* private */ }
      paintPhone();
      return;
    }
    if (what === "link") { if (P.hideLink) P.hideLink(); return; }
    if (what === "notify") P.allowNotify();
    else P.allowBackground();
  }
  function note(t) {
    ui.note = t;
    clearTimeout(ui.noteT);
    ui.noteT = setTimeout(function () { ui.note = ""; paint(); }, 2600);
    paint();
  }
  function paintPhone() {
    var p = ui.phone;
    if (!E.bell) return;
    var able = !!(p && p.able);
    E.bell.hidden = !able;
    if (able) {
      var lit = p.on && p.allowed;
      E.bell.innerHTML = lit ? IC.bell : IC.bellOff;
      E.bell.classList.toggle("on", lit);
      E.bell.setAttribute("aria-pressed", p.on ? "true" : "false");
      E.bell.setAttribute("aria-label", p.on ? "Notifications on. Tap to turn them off." : "Notifications off. Tap to turn them on.");
    }
    var later = false, keep = false;
    try {
      later = localStorage.getItem("ms-bg-later") === "1";
      keep = localStorage.getItem("ms-link-keep") === "1";
    } catch (e) { /* private */ }
    var h = "";
    if (able && p.on && !p.allowed) {
      h = '<span>Android has notifications off for this app, so messages only show while it\'s open.</span>' +
        '<button type="button" class="ms-tip-go" data-ms-allow="notify">Turn on</button>';
    } else if (able && p.on && !p.unrestricted && !later) {
      h = '<span>So messages reach you while the phone sleeps, let this app run in the background.</span>' +
        '<button type="button" class="ms-tip-go" data-ms-allow="background">Allow</button>' +
        '<button type="button" class="ms-tip-later" data-ms-allow="later">Not now</button>';
    } else if (able && p.on && p.allowed && p.link && !keep) {
      h = '<span>The \u201cReady for messages\u201d notification can go: switch it off and messages still come through.</span>' +
        '<button type="button" class="ms-tip-go" data-ms-allow="link">Hide it</button>' +
        '<button type="button" class="ms-tip-later" data-ms-allow="keep">Keep it</button>';
    }
    if (E.tip.innerHTML !== h) E.tip.innerHTML = h;
    E.tip.hidden = !h;
    placePop();
  }

  // From a tapped notification: whatever is waiting pops up by itself; if
  // nothing is, open the box (no keyboard) to show the last two days.
  function fromNotification() {
    if (!ui.popping && !ui.pops.length && !ui.box) openBox(true);
  }
  window.AsgardMessages = {
    open: function () { if (E.fab && srv) fromNotification(); else window.__asgardOpenChat = 1; },
    phone: phone
  };

  // ── start ─────────────────────────────────────────────────────────────────
  function boot() {
    if (!WHO || !THEM || !INTO) return;          // no slot in the top bar, nowhere to put it
    build();
    paint();
    phone();
    D.stream(API + "/events", {
      state: function (s) {
        var first = !srv;
        take(s);
        if (first && window.__asgardOpenChat) { window.__asgardOpenChat = 0; fromNotification(); }
      }
    });
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot);
  else boot();
})();
