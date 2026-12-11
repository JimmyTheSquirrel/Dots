// messages.js — little messages between rock and Kit-Kat, on both apps.
//
// Kit-Kat's request (2026-12-08): "a lil floating icon in the bottom left of
// the screen that can be pressed" to send each other little messages, hearts
// and emoji. They show here while the page is open; in the phone apps they
// also come as Android notifications while it is shut (2026-12-11:
// Resources/Phone-App/Notify.java holds this same stream open).
//
//   loadScript("messages.js", { api: "msg-api", who: "Kit-Kat", them: "Rock", call: "My Honey ❤️" })
//
// `who` is the name stamped on what this app sends and `them` the other
// person, as stored; `call` is what the chat calls them on screen (rock,
// 2026-12-11: "My Honey ❤️" both ways), its emoji the avatar; the backend is Resources/Messages/messages.py behind the app's
// /msg-api mount (its stream comes down the app's one-connection mux).
//
// Draws, on <body>:
//   .ms-fab     the round button bottom-left, with a count of unread ones
//   .ms-pop     a message that arrives while the chat is shut, for a few
//               seconds beside the button (tap it to open the chat); a heart
//               sends hearts floating up from the button
//   .ms-scrim   the chat: a sheet from the bottom, the messages as bubbles
//               (yours on the right), a box and Send. Emoji come from the
//               phone's own keyboard (a row of quick ones was dropped:
//               rock, 2026-12-11).
//               Tap one of your own to take it back. In the phone app the
//               header has a bell (notifications on/off for this phone) and,
//               when Android is in the way, a line saying what to allow.
//
// window.AsgardMessages = { open, phone } is for the phone app: open() from
// a tapped notification (or window.__asgardOpenChat, set before this loads),
// phone() to look again at what Android allows (window.AsgardPhone).
//
// Sends are optimistic and queued: they show at once, go to the server one
// at a time, and wait and retry with no network (every write on the server is
// idempotent, so a retry that had in fact landed does nothing twice).
// Opening the chat while the page is visible marks everything read.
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
  var MARK = (CALL.match(/\p{Extended_Pictographic}\uFE0F?/u) || [(CALL[0] || "?").toUpperCase()])[0];
  function shown(by) { return by === THEM ? CALL : by; }
  var TEXT_LEN = 1000;
  var CALM = !!(window.matchMedia && matchMedia("(prefers-reduced-motion: reduce)").matches);
  var LOVE = /❤|💕|💖|💗|💓|💞|💘|😘|🥰|😍|💜|🩷|🧡|💛|💚|💙|🤍|🖤/u;

  function rid() {
    var a = new Uint8Array(8), s = "";
    (window.crypto || window.msCrypto).getRandomValues(a);
    for (var i = 0; i < 8; i++) s += (a[i] % 36).toString(36);
    return s + ("0" + (Date.now() % 1296).toString(36)).slice(-2);
  }
  function now() { return Math.floor(Date.now() / 1000); }
  function svg(d) {
    return '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + d + "</svg>";
  }
  var IC = {
    chat: svg('<path d="M4.5 5.5h15v10.5h-9l-5 4v-4h-1z"/><path d="M12 13.2l-2.3-2.2a1.4 1.4 0 0 1 2.3-1.6 1.4 1.4 0 0 1 2.3 1.6z" fill="currentColor" stroke-width="1.2"/>'),
    x: svg('<path d="M6 6l12 12M18 6L6 18"/>'),
    send: svg('<path d="M4 12l16-7-6 16-3-7z"/><path d="M11 14l9-9"/>'),
    back: svg('<path d="M9 14l-4-4 4-4"/><path d="M5 10h9a5 5 0 0 1 0 10h-2"/>'),
    bell: svg('<path d="M6 16.5v-5a6 6 0 0 1 12 0v5l1.5 2h-15z"/><path d="M10 21a2 2 0 0 0 4 0"/>'),
    bellOff: svg('<path d="M6 16.5v-5a6 6 0 0 1 12 0v5l1.5 2h-15z"/><path d="M10 21a2 2 0 0 0 4 0"/><path d="M4 3.5l16 17"/>')
  };

  // Only emoji (and the joiners that hold them together), three at most: drawn big.
  function bigEmoji(t) {
    if (!/^[\p{Extended_Pictographic}\p{Emoji_Component}‍️\s]+$/u.test(t) || /^[\d#*\s]+$/.test(t)) return false;
    var n = (t.match(/\p{Extended_Pictographic}/gu) || []).length;
    return n > 0 && n <= 3;
  }
  function hm(ts) {
    var d = new Date(ts * 1000), h = d.getHours(), m = d.getMinutes();
    return (h % 12 || 12) + ":" + (m < 10 ? "0" : "") + m + (h < 12 ? " am" : " pm");
  }
  function dayLabel(ts) {
    var d = new Date(ts * 1000), t = new Date();
    var a = new Date(d.getFullYear(), d.getMonth(), d.getDate()), b = new Date(t.getFullYear(), t.getMonth(), t.getDate());
    var days = Math.round((b - a) / 86400000);
    if (days === 0) return "Today";
    if (days === 1) return "Yesterday";
    return d.toLocaleDateString(undefined, days < 7 ? { weekday: "long" } : { weekday: "short", day: "numeric", month: "long" });
  }

  // ── state ─────────────────────────────────────────────────────────────────
  var srv = null, queue = [], busy = false, offline = false, delay = 2000, retryT = null;
  var ui = { open: false, sel: null, lastN: null, popT: null, phone: null, note: "", noteT: null };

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
    srv = s;
    var top = topN(s), fresh = [];
    if (ui.lastN == null) ui.lastN = top;          // the first look: nothing pops
    else fresh = s.msgs.filter(function (m) { return m.n > ui.lastN && m.by !== WHO; });
    ui.lastN = Math.max(ui.lastN, top);
    if (fresh.length) arrived(fresh[fresh.length - 1]);
    paint();
    markRead();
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
    var m = { id: rid(), by: WHO, text: text, at: now(), pending: true };
    send("send", { id: m.id, by: WHO, text: text }, function (s) {
      if (!s.msgs.some(function (x) { return x.id === m.id; })) s.msgs.push(m);
    });
    if (LOVE.test(text)) hearts();
  }
  function markRead() {
    if (!ui.open || document.hidden || !srv) return;
    var s = current(), top = topN(s);
    if (top > +(s.read[WHO] || 0) && unread(s).length) {
      send("read", { by: WHO, n: top }, function (x) { x.read[WHO] = Math.max(+(x.read[WHO] || 0), top); });
    }
  }

  // ── the parts on the page ─────────────────────────────────────────────────
  var E = {};
  function build() {
    document.documentElement.classList.add("has-ms");
    var fab = document.createElement("button");
    fab.type = "button";
    fab.className = "ms-fab";
    fab.setAttribute("aria-label", "Messages with " + CALL);
    fab.innerHTML = IC.chat + '<i class="ms-badge" hidden></i>';
    var pop = document.createElement("button");
    pop.type = "button";
    pop.className = "ms-pop";
    pop.hidden = true;
    var air = document.createElement("div");
    air.className = "ms-air";
    air.setAttribute("aria-hidden", "true");
    var scrim = document.createElement("div");
    scrim.className = "ms-scrim";
    scrim.hidden = true;
    scrim.innerHTML =
      '<div class="ms-sheet" role="dialog" aria-modal="true" aria-labelledby="ms-t">' +
        '<div class="ms-grip" aria-hidden="true"></div>' +
        '<div class="ms-head"><span class="ms-av" aria-hidden="true">' + esc(MARK) + '</span>' +
          '<span class="ms-tt"><b id="ms-t">' + esc(CALL) + '</b><small data-ms-sub></small></span>' +
          '<button type="button" class="ms-x ms-bell" data-ms-bell hidden></button>' +
          '<button type="button" class="ms-x" data-ms-close aria-label="Close">' + IC.x + '</button></div>' +
        '<div class="ms-tip" data-ms-tip hidden></div>' +
        '<div class="ms-list" role="log" aria-live="polite" data-ms-list></div>' +
        '<form class="ms-compose" data-ms-form>' +
          '<textarea class="ms-in" rows="1" maxlength="' + TEXT_LEN + '" enterkeyhint="send" autocapitalize="sentences" placeholder="Message ' + esc(CALL) + '" aria-label="Message ' + esc(CALL) + '"></textarea>' +
          '<button type="submit" class="ms-send" aria-label="Send">' + IC.send + '</button>' +
        '</form>' +
      '</div>';
    document.body.appendChild(air);
    document.body.appendChild(pop);
    document.body.appendChild(fab);
    document.body.appendChild(scrim);
    E = { fab: fab, badge: fab.querySelector(".ms-badge"), pop: pop, air: air, scrim: scrim, sheet: scrim.firstElementChild,
      list: scrim.querySelector("[data-ms-list]"), sub: scrim.querySelector("[data-ms-sub]"), form: scrim.querySelector("[data-ms-form]"),
      input: scrim.querySelector(".ms-in"), bell: scrim.querySelector("[data-ms-bell]"), tip: scrim.querySelector("[data-ms-tip]") };

    fab.addEventListener("click", function () { openChat(); });
    pop.addEventListener("click", function () { hidePop(); openChat(); });
    scrim.addEventListener("click", onClick);
    E.form.addEventListener("submit", function (e) { e.preventDefault(); sendBox(); });
    E.input.addEventListener("keydown", function (e) {
      if (e.key === "Enter" && !e.shiftKey && !e.isComposing) { e.preventDefault(); sendBox(); }
    });
    E.input.addEventListener("input", grow);
    document.addEventListener("keydown", function (e) { if (e.key === "Escape" && ui.open) closeChat(); });
    document.addEventListener("visibilitychange", function () { markRead(); if (!document.hidden) phone(); });
    // Android's back button (the phone app goes back in the page's history)
    window.addEventListener("popstate", function () { if (ui.open) closeChat(true); });
    if (window.visualViewport) visualViewport.addEventListener("resize", fit);
  }
  function grow() {
    E.input.style.height = "auto";
    E.input.style.height = Math.min(E.input.scrollHeight, 120) + "px";
  }
  // Keep the sheet above a phone's keyboard in a browser (in the phone app
  // the window itself shrinks, and this does nothing).
  function fit() {
    if (!ui.open || !window.visualViewport) return;
    var vv = window.visualViewport, kb = Math.max(0, window.innerHeight - vv.height - vv.offsetTop);
    E.sheet.style.marginBottom = kb + "px";
    E.sheet.style.maxHeight = Math.max(240, vv.height - 24) + "px";
  }
  function sendBox() {
    var t = E.input.value;
    if (!t.trim()) { E.input.focus(); return; }
    say(t);
    E.input.value = "";
    grow();
    E.input.focus();
  }

  function onClick(e) {
    var t = e.target, el;
    if (t === E.scrim || t.closest("[data-ms-close]")) { closeChat(); return; }
    if (t.closest("[data-ms-bell]")) { bell(); return; }
    if ((el = t.closest("[data-ms-allow]"))) { allow(el.getAttribute("data-ms-allow")); return; }
    if ((el = t.closest("[data-ms-takeback]"))) {
      var id = el.getAttribute("data-ms-takeback");
      ui.sel = null;
      send("remove", { ids: [id] }, function (s) { s.msgs = s.msgs.filter(function (m) { return m.id !== id; }); });
      return;
    }
    if ((el = t.closest(".ms-b.mine[data-id]"))) {
      var mid = el.getAttribute("data-id");
      ui.sel = ui.sel === mid ? null : mid;
      paint();
      return;
    }
    if (ui.sel) { ui.sel = null; paint(); }
  }

  function openChat() {
    if (ui.open) return;
    ui.open = true;
    hidePop();
    E.scrim.hidden = false;
    document.documentElement.classList.add("ms-locked");
    try { history.pushState({ msOpen: 1 }, "", location.href); } catch (e) { /* sandboxed */ }
    void E.scrim.offsetWidth;
    E.scrim.classList.add("open");
    paint(true);
    phone();
    fit();
    markRead();
    if (matchMedia("(hover: hover)").matches) E.input.focus();
  }
  function closeChat(fromHistory) {
    if (!ui.open) return;
    ui.open = false;
    ui.sel = null;
    E.scrim.classList.remove("open");
    document.documentElement.classList.remove("ms-locked");
    E.input.blur();
    setTimeout(function () { if (!ui.open) E.scrim.hidden = true; }, CALM ? 0 : 260);
    if (!fromHistory && history.state && history.state.msOpen) { try { history.back(); } catch (e) { /* */ } }
    paint();
  }

  function arrived(m) {
    if (LOVE.test(m.text)) hearts();
    if (ui.open && !document.hidden) return;
    E.pop.innerHTML = '<b>' + esc(shown(m.by)) + '</b><span class="' + (bigEmoji(m.text) ? "big" : "") + '">' + esc(m.text).replace(/\n/g, "<br>") + '</span>';
    E.pop.setAttribute("aria-label", "New message from " + shown(m.by) + ": " + m.text + ". Tap to open.");
    E.pop.hidden = false;
    E.pop.classList.remove("show");
    void E.pop.offsetWidth;
    E.pop.classList.add("show");
    clearTimeout(ui.popT);
    ui.popT = setTimeout(hidePop, 7000);
  }
  function hidePop() {
    clearTimeout(ui.popT);
    if (!E.pop) return;
    E.pop.classList.remove("show");
    setTimeout(function () { if (!E.pop.classList.contains("show")) E.pop.hidden = true; }, 250);
  }
  // Hearts float up from the button (or from the chat when it's open).
  function hearts() {
    if (CALM || !E.air) return;
    var r = (ui.open ? E.input : E.fab).getBoundingClientRect(), pick = ["❤️", "💕", "💖", "💗", "🩷"];
    for (var i = 0; i < 12; i++) {
      var h = document.createElement("i");
      h.textContent = pick[i % pick.length];
      h.style.left = (r.left + r.width / 2 + (Math.random() * 60 - 30)) + "px";
      h.style.top = (r.top + r.height / 2) + "px";
      h.style.setProperty("--dx", (Math.random() * 120 - 60).toFixed(0) + "px");
      h.style.setProperty("--s", (0.8 + Math.random() * 0.9).toFixed(2));
      h.style.animationDelay = (i * 70) + "ms";
      E.air.appendChild(h);
      setTimeout(function (x) { x.remove(); }.bind(null, h), 2600 + i * 70);
    }
  }

  // ── painting ──────────────────────────────────────────────────────────────
  function paint(jump) {
    if (!E.fab) return;
    var s = current(), un = unread(s).length;
    E.badge.hidden = !un;
    E.badge.textContent = un > 9 ? "9+" : String(un);
    E.fab.classList.toggle("unread", !!un);
    E.fab.setAttribute("aria-label", "Messages with " + CALL + (un ? ", " + un + " new" : ""));
    if (!ui.open) return;

    E.sub.textContent = offline && queue.length ? "Offline: " + queue.length + " waiting, sent when you're back" : ui.note || "Just the two of you";
    var nearBottom = E.list.scrollHeight - E.list.scrollTop - E.list.clientHeight < 80;
    var h = "", day = "";
    if (!s.msgs.length) {
      h = '<div class="ms-empty"><span aria-hidden="true">💌</span><b>No messages yet</b>Say hello, or send a heart.</div>';
    }
    var theirRead = +(s.read[THEM] || 0), lastMine = null;
    s.msgs.forEach(function (m) { if (m.by === WHO) lastMine = m; });
    s.msgs.forEach(function (m) {
      var d = dayLabel(m.at);
      if (d !== day) { day = d; h += '<div class="ms-day"><span>' + esc(d) + '</span></div>'; }
      var mine = m.by === WHO, big = bigEmoji(m.text), sel = mine && ui.sel === m.id;
      h += '<div class="ms-row' + (mine ? " mine" : "") + '">' +
        '<div class="ms-b' + (mine ? " mine" : "") + (big ? " big" : "") + (m.pending ? " pending" : "") + (sel ? " sel" : "") + '" data-id="' + esc(m.id) + '"' +
          (mine ? ' role="button" tabindex="0" aria-label="' + esc("You: " + m.text + ". Tap to take it back.") + '"' : '') + '>' +
          '<span class="ms-text">' + esc(m.text).replace(/\n/g, "<br>") + '</span>' +
          '<time>' + (m.pending ? "sending" : hm(m.at)) + '</time></div>' +
        (sel ? '<button type="button" class="ms-take" data-ms-takeback="' + esc(m.id) + '">' + IC.back + 'Take it back</button>' : '') +
        (mine && lastMine === m && !m.pending && m.n && m.n <= theirRead ? '<small class="ms-seen">Seen</small>' : '') +
      '</div>';
    });
    if (E.list.innerHTML !== h) {
      E.list.innerHTML = h;
      if (jump || nearBottom) E.list.scrollTop = E.list.scrollHeight;
    }
  }

  // ── the phone app: notifications while it is shut ─────────────────────────
  // Only in the Android app (Resources/Phone-App), which answers notifyState()
  // with { able, on, allowed, unrestricted }: built for messages, the bell on,
  // Android letting it notify, and out of battery optimisation.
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
    if (what === "later") { try { localStorage.setItem("ms-bg-later", "1"); } catch (e) { /* private */ } paintPhone(); return; }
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
    var later = false;
    try { later = localStorage.getItem("ms-bg-later") === "1"; } catch (e) { /* private */ }
    var h = "";
    if (able && p.on && !p.allowed) {
      h = '<span>Android has notifications off for this app, so messages only show while it\'s open.</span>' +
        '<button type="button" class="ms-tip-go" data-ms-allow="notify">Turn on</button>';
    } else if (able && p.on && !p.unrestricted && !later) {
      h = '<span>So messages reach you while the phone sleeps, let this app run in the background.</span>' +
        '<button type="button" class="ms-tip-go" data-ms-allow="background">Allow</button>' +
        '<button type="button" class="ms-tip-later" data-ms-allow="later">Not now</button>';
    }
    if (E.tip.innerHTML !== h) E.tip.innerHTML = h;
    E.tip.hidden = !h;
  }

  window.AsgardMessages = {
    open: function () { if (E.fab) openChat(); else window.__asgardOpenChat = 1; },
    phone: phone
  };

  // ── start ─────────────────────────────────────────────────────────────────
  function boot() {
    if (!WHO || !THEM) return;
    build();
    paint();
    phone();
    D.stream(API + "/events", { state: take });
    if (window.__asgardOpenChat) { window.__asgardOpenChat = 0; openChat(); }
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot);
  else boot();
})();
