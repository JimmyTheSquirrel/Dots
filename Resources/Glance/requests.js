// requests.js — the shared requests list, on BOTH dashboards.
//
// A plain list instead of word of mouth: Kit-Kat writes down what she'd like
// changed or fixed on her MarsBar, one thing per entry; rock sees the same
// list on Asgard's Requests page, copies what he's taking on (to paste into
// a Claude Code session) and takes it off. No statuses, no threads: an entry
// is on the list until someone removes it.
//
// Painted from requests-list's /events stream (Resources/Requests-List/
// requests-list.py, :9561) into
//   #rq-list   the card.
//              MarsBar: a "Requests" heading with a notepad, the add box,
//              then the entries newest first — tap one to change its words,
//              × to take it off (Undo in the toast).
//              Asgard (data-admin): an add box, Tick all and Copy, the
//              entries each with a tick and a pencil (rock, 2026-12-16:
//              "an edit button … to add context" before he copies it); after
//              a copy, "Copied 3. Take them off the list?" Keep / Remove 3
//              (Undo in the toast).
//   #rq-copy   Asgard only, if the card is there: exactly what Copy puts on
//              the clipboard — the ticked entries, or all of them if none is.
//
// Loaded from document.head with
//   <script src="/assets/requests.js?v=…" data-api-port="9561" data-who="Rock" data-admin defer></script>  (admin)
//   <script src="/assets/requests.js?v=…" data-api="/req-api" data-who="Kit-Kat" defer></script>          (MarsBar)
// data-who is the name stamped on what this dashboard adds; the other one
// shows it on the row.
//
// ── Instant (the same machinery as shopping.js) ─────────────────────────────
// The server's state (`srv`) is never edited; what is drawn is srv with the
// queue of not-yet-confirmed changes replayed on top (`current()`). Changes go
// one at a time, in order; with no network they wait and are retried with
// backoff, and the card's foot says so. Every server write is idempotent
// (see its header), so a retry that had in fact arrived does nothing twice —
// and an add retried after rock took it off can't bring it back.
//
// ⚠ Both Glances are plain http, which is not a secure context, so
// navigator.clipboard is undefined there: copy() falls back to a hidden
// textarea + execCommand("copy"), which still works inside a click.
// ⚠ Glance replaces HTMLElement.prototype.animate (Claude/marsbar.md →
// The garden); the row animation calls Element.prototype.animate.
(function () {
  "use strict";
  var D = window.Dash;
  if (!D) return;
  var esc = D.esc;
  var me = document.currentScript, cfg = (me && me.dataset) || {};
  var API = cfg.api || D.api(cfg.apiPort || "9561");
  var WHO = (cfg.who || "").slice(0, 20);
  var ADMIN = cfg.admin != null;
  var TEXT_LEN = 1000, MAX_ITEMS = 200;   // the server's limits
  var CALM = !!(window.matchMedia && matchMedia("(prefers-reduced-motion: reduce)").matches);

  // ── little helpers ───────────────────────────────────────────────────────
  // ids: the server accepts [a-z0-9]{6,16}; ours are 10
  function rid() {
    var a = new Uint8Array(8), s = "";
    (window.crypto || window.msCrypto).getRandomValues(a);
    for (var i = 0; i < 8; i++) s += (a[i] % 36).toString(36);
    return s + ("0" + (Date.now() % 1296).toString(36)).slice(-2);
  }
  function now() { return Math.floor(Date.now() / 1000); }
  function byId(s, id) { for (var i = 0; i < s.items.length; i++) if (s.items[i].id === id) return s.items[i]; return null; }
  // What the server will keep, near enough: trimmed, at most one blank line
  // in a row, capped. (It cleans properly; this only decides "is there
  // anything here" and what to show before it answers.)
  function tidy(t) {
    return String(t || "").replace(/\r\n?/g, "\n").split("\n").map(function (l) { return l.replace(/\s+$/, ""); })
      .join("\n").replace(/\n{3,}/g, "\n\n").trim().slice(0, TEXT_LEN);
  }
  function short(t) { t = t.replace(/\s+/g, " "); return t.length > 40 ? t.slice(0, 40) : t; }
  function cap(t) { t = String(t || ""); return t.charAt(0).toUpperCase() + t.slice(1); }

  var MONTHS = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split(" ");
  // "6 Dec" (and the year when it isn't this one); with rel, Today/Yesterday.
  function day(at, rel) {
    if (!at) return "";
    var d = new Date(at * 1000), n = new Date();
    if (rel) {
      var gap = Math.round((new Date(n.getFullYear(), n.getMonth(), n.getDate()) -
        new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 86400000);
      if (gap === 0) return "Today";
      if (gap === 1) return "Yesterday";
    }
    return d.getDate() + " " + MONTHS[d.getMonth()] + (d.getFullYear() !== n.getFullYear() ? " " + d.getFullYear() : "");
  }
  // Newest first, everywhere (and so in what gets copied).
  function sorted(s) {
    return s.items.slice().sort(function (a, b) { return (b.at - a.at) || (a.id < b.id ? -1 : 1); });
  }
  function anim(el, frames, ms) {
    if (CALM || !el) return;
    try { Element.prototype.animate.call(el, frames, { duration: ms, easing: "cubic-bezier(.2,.7,.2,1)" }); } catch (_) {}
  }

  function svg(p, w) {
    return '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="' + (w || 2) +
      '" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + p + '</svg>';
  }
  var I = {
    x: svg('<path d="M6 6l12 12M18 6 6 18"/>', 2.2),
    copy: svg('<rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2"/>'),
    pen: svg('<path d="M4 20h4L19 9a2.1 2.1 0 0 0-4-4L4 16z"/><path d="M13.5 6.5l4 4"/>'),
    cloud: svg('<path d="M7 18a4.5 4.5 0 0 1-.6-9 6 6 0 0 1 11.4 1.6A3.8 3.8 0 0 1 17.5 18z"/><path d="M4 4l16 16"/>')
  };

  // ── the heading's drawing: a notepad, a pencil and a little bug ──────────
  // Line art in .sh-ill's classes (cards.css), so it takes the viewer's
  // colours like the shopping headings do; .rq-ill adds the pencil and bug.
  var NOTEPAD = '<svg class="sh-ill rq-ill" viewBox="0 0 170 132" aria-hidden="true">' +
    '<ellipse class="shade" cx="84" cy="124" rx="58" ry="4.5"/>' +
    '<rect class="s f" x="26" y="20" width="88" height="98" rx="9"/>' +
    '<path class="band" d="M26 36h88"/>' +
    '<path class="s" d="M42 12v16M58 12v16M74 12v16M90 12v16"/>' +
    '<path class="wrap" d="M40 52h58M40 66h46M40 80h52M40 94h32"/>' +
    '<path class="heart" d="M84 93c-1.6-2.6-6-2-5.4 1.4.5 2.6 5.4 5.2 5.4 5.2s4.9-2.6 5.4-5.2c.6-3.4-3.8-4-5.4-1.4z"/>' +
    // The pencil's tilt sits on an inner group: a CSS animation's transform
    // on the outer one would otherwise replace it.
    '<g class="pencil"><g transform="rotate(32 132 78)">' +
      '<rect class="wood f" x="126" y="40" width="12" height="54" rx="2"/>' +
      '<path class="grain" d="M130 46v42M134 46v42"/>' +
      '<rect class="s lid" x="126" y="31" width="12" height="10" rx="3"/>' +
      '<path class="s f" d="M126 94h12l-6 15z"/><path class="lid" d="M130.3 104.5h3.4L132 109z"/>' +
    '</g></g>' +
    '<g class="bug"><path class="legs" d="M141 16l-5-4M141 22h-6M142 28l-5 4M157 16l5-4M157 22h6M156 28l5 4M146 9l-2-4M152 9l2-4"/>' +
      '<ellipse cx="149" cy="21" rx="8" ry="10"/><path class="seam" d="M149 12v19"/>' +
      '<circle class="spot" cx="145.5" cy="19" r="1.6"/><circle class="spot" cx="152.5" cy="24" r="1.6"/></g>' +
    '<g class="sp"><path d="M16 52l2.2 5 5 2.2-5 2.2-2.2 5-2.2-5-5-2.2 5-2.2z"/><path d="M160 96l1.8 4.2 4.2 1.8-4.2 1.8-1.8 4.2-1.8-4.2-4.2-1.8 4.2-1.8z"/></g>' +
    '</svg>';
  var SWASH = '<svg class="sh-swash" viewBox="0 0 200 18" preserveAspectRatio="none" aria-hidden="true"><path d="M4 12C40 3 80 4 112 9s58 6 84-4"/></svg>';

  // ── state: the server's, plus our unconfirmed changes on top ─────────────
  var srv = null, queue = [], busy = false, retryT = null, backoff = 1000, offline = false, queued = false;
  var ui = {
    editId: null, editText: "",   // the row being changed (both)
    picks: {},                    // ticked ids (Asgard)
    copied: null,                 // ids just copied, waiting on Keep / Remove (Asgard)
    fresh: {}                     // ids added here, to fade in when first drawn
  };

  function take(s) {
    if (!s || !s.items) return;
    if (srv && s.sid === srv.sid && s.v < srv.v) return; // older than what we have
    srv = s;
    refresh();
  }
  function current() {
    if (!srv) return null;
    var s = { sid: srv.sid, v: srv.v, items: srv.items.map(function (i) { return Object.assign({}, i); }) };
    queue.forEach(function (o) { try { o.apply(s); } catch (_) { /* a stale change: skip it */ } });
    return s;
  }

  function send(path, body, apply) {
    queue.push({ path: path, body: body, apply: apply });
    refresh();
    pump();
  }
  function pump() {
    if (busy || retryT || !queue.length) return;
    busy = true;
    var o = queue[0];
    fetch(API + "/" + o.path, {
      method: "POST",
      headers: { "X-Dash": "1", "Content-Type": "application/json" },
      body: JSON.stringify(o.body)
    }).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (j) { j._status = r.status; return j; });
    }).then(function (j) {
      busy = false;
      // 5xx: the server (or the serve proxy in front of it) is down or
      // restarting — the change is still wanted, so it waits.
      if (j._status >= 500) { later(); return; }
      queue.shift();
      offline = false; backoff = 1000;
      if (j.state) take(j.state);
      if (!j.ok) say(cap(j.error || "that didn't work"), { bad: true });
      refresh();
      pump();
    }, function () { busy = false; later(); });
  }
  function later() {
    offline = true;
    refresh();
    retryT = setTimeout(function () { retryT = null; pump(); }, backoff);
    backoff = Math.min(backoff * 2, 15000);
  }
  function kick() { if (retryT) { clearTimeout(retryT); retryT = null; } pump(); }
  window.addEventListener("online", kick);

  // ── the changes ──────────────────────────────────────────────────────────
  function add(text) {
    var t = tidy(text), s = current();
    if (!t || !s) return false;
    if (s.items.length >= MAX_ITEMS) { say("The list is full — take some off first", { bad: true }); return false; }
    var id = rid(), at = now();
    ui.fresh[id] = 1;
    ui.copied = null;
    send("items/add", { id: id, text: t, by: WHO }, function (s) {
      if (!byId(s, id)) s.items.push({ id: id, text: t, at: at, by: WHO });
    });
    return true;
  }
  function edit(id, text) {
    var t = tidy(text), s = current(), it = s && byId(s, id);
    if (!t || !it) return;
    if (t === it.text) return;
    var at = now();
    send("items/edit", { id: id, text: t }, function (s) {
      var x = byId(s, id);
      if (x) { x.text = t; x.edited = at; }
    });
  }
  function remove(ids) {
    var s = current();
    if (!s) return;
    var want = {};
    ids.forEach(function (i) { want[i] = 1; });
    var gone = s.items.filter(function (i) { return want[i.id]; }).map(function (i) { return Object.assign({}, i); });
    if (!gone.length) return;
    var goneIds = gone.map(function (i) { return i.id; });
    send("items/remove", { ids: goneIds }, function (s) {
      s.items = s.items.filter(function (i) { return !want[i.id]; });
    });
    goneIds.forEach(function (i) { delete ui.picks[i]; });
    ui.copied = null;
    if (want[ui.editId]) ui.editId = null;
    say(gone.length === 1 ? "Taken off the list" : "Took " + gone.length + " off the list", {
      undo: function () { restore(gone); }
    });
  }
  function restore(items) {
    send("items/restore", {
      items: items.map(function (i) {
        var o = { id: i.id, text: i.text, at: i.at };
        if (i.by) o.by = i.by;
        if (i.edited) o.edited = i.edited;
        return o;
      })
    }, function (s) {
      items.forEach(function (i) { if (!byId(s, i.id)) s.items.push(Object.assign({}, i)); });
    });
  }

  // ── what Copy puts on the clipboard ──────────────────────────────────────
  // The ticked ones, or every one when none is ticked, numbered, each with who
  // asked and when — ready to paste into a Claude Code session.
  function picked(s) {
    var list = sorted(s), ticked = list.filter(function (i) { return ui.picks[i.id]; });
    return { list: list, ticked: ticked, sel: ticked.length ? ticked : list };
  }
  function exportText(sel) {
    var d = new Date();
    return "Requests from the dashboards (" + d.getDate() + " " + MONTHS[d.getMonth()] + " " + d.getFullYear() + ")\n\n" +
      sel.map(function (it, i) {
        var n = (i + 1) + ". ", pad = new Array(n.length + 1).join(" ");
        return n + it.text.replace(/\n/g, "\n" + pad) + "\n" + pad + "(" + (it.by || "Someone") + ", " + day(it.at) + ")";
      }).join("\n\n");
  }
  // Glance is http, so the async clipboard API is usually missing: a hidden
  // textarea and execCommand("copy"), inside the click, is what works.
  function copy(text, done) {
    if (navigator.clipboard && window.isSecureContext) {
      navigator.clipboard.writeText(text).then(function () { done(true); }, function () { done(legacyCopy(text)); });
      return;
    }
    done(legacyCopy(text));
  }
  function legacyCopy(text) {
    var ta = document.createElement("textarea"), had = document.activeElement, ok = false;
    ta.value = text;
    ta.setAttribute("readonly", "");
    ta.style.cssText = "position:fixed;top:0;left:0;width:1px;height:1px;padding:0;border:0;opacity:0;";
    document.body.appendChild(ta);
    ta.select();
    try { ta.setSelectionRange(0, text.length); } catch (_) {}
    try { ok = document.execCommand("copy"); } catch (_) { ok = false; }
    document.body.removeChild(ta);
    if (had && had.focus) { try { had.focus({ preventScroll: true }); } catch (_) {} }
    return ok;
  }
  // When even that fails, select the preview so a ctrl+c does it.
  function selectPreview() {
    var pre = document.querySelector("#rq-copy .rq-pre");
    if (!pre || !window.getSelection) return false;
    var r = document.createRange();
    r.selectNodeContents(pre);
    var sel = window.getSelection();
    sel.removeAllRanges();
    sel.addRange(r);
    pre.scrollIntoView({ block: "nearest" });
    return true;
  }
  function doCopy() {
    var s = current();
    if (!s || !s.items.length) return;
    var p = picked(s), ids = p.sel.map(function (i) { return i.id; });
    copy(exportText(p.sel), function (ok) {
      if (ok) { ui.copied = ids; refresh(); return; }
      say(selectPreview() ? "Couldn't reach the clipboard — the text is selected, press Ctrl+C"
        : "Couldn't reach the clipboard", { bad: true });
    });
  }

  // ── drawing ──────────────────────────────────────────────────────────────
  var C = null; // the card's parts, built once (so the add box keeps its text and focus)
  function shell() {
    var root = document.getElementById("rq-list");
    if (!root) { C = null; return null; }
    if (C && C.root === root && root.contains(C.items)) return C;
    var add = ADMIN
      ? '<div class="rq-add row"><label class="rq-sr" for="rq-new">Add a request</label>' +
          '<input id="rq-new" class="sh-in" type="text" maxlength="' + TEXT_LEN + '" autocomplete="off" placeholder="Add one yourself" data-rq-new>' +
          '<button type="button" class="sh-btn go" data-rq-add disabled>Add</button></div>'
      : '<div class="rq-add"><label class="rq-sr" for="rq-new">New request</label>' +
          '<textarea id="rq-new" class="sh-in" rows="3" maxlength="' + TEXT_LEN + '" placeholder="Something to fix, or something you\'d like" data-rq-new></textarea>' +
          '<button type="button" class="sh-btn go rq-go" data-rq-add disabled>Add to the list</button>' +
          '<p class="rq-hint">One thing per entry. Rock takes them off once he\'s on it.</p></div>';
    root.innerHTML = '<div class="rq' + (ADMIN ? " admin" : "") + '">' +
      (ADMIN ? '<p class="rq-sub" data-rq-count></p>'
        : '<header class="sh-hero rq-hero"><div class="sh-hero-t"><h3 class="sh-script">Requests</h3>' + SWASH +
            '<p data-rq-count></p></div>' + NOTEPAD + '</header>') +
      add +
      (ADMIN ? '<div class="rq-bar" data-rq-bar></div>' : '') +
      '<div class="rq-items" data-rq-items></div>' +
      '<div class="sh-foot rq-foot" data-rq-foot></div></div>';
    C = {
      root: root, first: true,
      count: root.querySelector("[data-rq-count]"),
      input: root.querySelector("[data-rq-new]"),
      addBtn: root.querySelector("[data-rq-add]"),
      bar: root.querySelector("[data-rq-bar]"),
      items: root.querySelector("[data-rq-items]"),
      foot: root.querySelector("[data-rq-foot]")
    };
    return C;
  }

  // One row. `sig` is everything the row shows; an unchanged sig isn't
  // touched. The row being changed has a fixed sig, so its textarea keeps
  // what's being typed, the caret and focus while the list moves around it.
  function rowNode(it) {
    var mine = !!WHO && it.by === WHO;
    var when = day(it.at, true) + (it.edited ? " · changed" : "");
    var label = esc(short(it.text));
    if (ui.editId === it.id) {
      return { k: it.id, sig: "edit", html:
        '<div class="rq-row editing" data-k="' + esc(it.id) + '"><div class="rq-ed">' +
          '<label class="rq-sr" for="rq-ed">Change this request</label>' +
          (ADMIN ? '<span class="rq-meta">' + esc(it.by || "Someone") + " · " + esc(day(it.at, true)) + ' · add what Claude should know</span>' : '') +
          '<textarea id="rq-ed" class="sh-in" rows="' + (ADMIN ? 5 : 3) + '" maxlength="' + TEXT_LEN + '" data-rq-edtext>' + esc(ui.editText) + '</textarea>' +
          '<div class="rq-ed-act"><button type="button" class="sh-btn ghost" data-rq-cancel>Cancel</button>' +
          '<button type="button" class="sh-btn go" data-rq-save>Save</button></div></div></div>' };
    }
    var x = '<button type="button" class="sh-x" data-rq-rm="' + esc(it.id) + '" aria-label="Take off the list: ' + label + '">' + I.x + '</button>';
    if (ADMIN) {
      var on = !!ui.picks[it.id], lit = !!ui.copied && ui.copied.indexOf(it.id) >= 0;
      var meta = esc(it.by || "Someone") + " · " + esc(when);
      var html = '<div class="rq-row' + (on ? " on" : "") + (lit ? " lit" : "") + '" data-k="' + esc(it.id) + '">' +
        '<label class="rq-main"><input type="checkbox" class="rq-tick" data-rq-pick="' + esc(it.id) + '"' + (on ? " checked" : "") +
          ' aria-label="Tick: ' + label + '">' +
          '<span class="rq-body"><span class="rq-text">' + esc(it.text) + '</span><span class="rq-meta">' + meta + '</span></span></label>' +
        '<button type="button" class="sh-x rq-pen" data-rq-edit="' + esc(it.id) + '" aria-label="Change: ' + label + '">' + I.pen + '</button>' +
        x + '</div>';
      return { k: it.id, sig: html, html: html };
    }
    var m = mine || !it.by ? esc(when) : "Added by " + esc(it.by) + " · " + esc(when);
    var h = '<div class="rq-row" data-k="' + esc(it.id) + '">' +
      '<button type="button" class="rq-main" data-rq-edit="' + esc(it.id) + '" aria-label="Change: ' + label + '">' +
        '<span class="rq-text">' + esc(it.text) + '</span><span class="rq-meta">' + m + '</span></button>' + x + '</div>';
    return { k: it.id, sig: h, html: h };
  }

  function build(html) { var t = document.createElement("template"); t.innerHTML = html; return t.content.firstElementChild; }
  // Rows keyed by id, so a row that moves is the same element: what's being
  // typed into the open one survives anything else arriving.
  function keyed(box, nodes, animate) {
    var have = {}, prev = null;
    Array.prototype.forEach.call(box.children, function (el) { if (el.dataset.k) have[el.dataset.k] = el; });
    nodes.forEach(function (n) {
      var el = have[n.k], isNew = false;
      if (el) {
        delete have[n.k];
        if (el._sig !== n.sig) {
          var nu = build(n.html);
          // A sig change that keeps the same shape (a tick, new words) is
          // morphed in place — the focused tick box stays focused.
          if (el.className.indexOf("editing") < 0 && nu.className.indexOf("editing") < 0) {
            for (var i = 0; i < nu.attributes.length; i++) { var a = nu.attributes[i]; if (el.getAttribute(a.name) !== a.value) el.setAttribute(a.name, a.value); }
            D.paint(el, nu.innerHTML);
          } else { box.replaceChild(nu, el); el = nu; }
        }
      } else { el = build(n.html); isNew = true; }
      el._sig = n.sig;
      var want = prev ? prev.nextSibling : box.firstChild;
      if (el !== want) box.insertBefore(el, want);
      if (isNew && animate && ui.fresh[n.k]) anim(el, [{ opacity: 0, transform: "translateY(-6px)" }, { opacity: 1, transform: "none" }], 320);
      prev = el;
    });
    Object.keys(have).forEach(function (k) { box.removeChild(have[k]); });
  }

  function countLine(n) {
    if (ADMIN) return n ? "<b>" + n + "</b> on the list, newest first" : "Nothing on the list";
    return n === 0 ? "Nothing on the list" : n === 1 ? "1 on the list" : n + " on the list";
  }

  function drawList(s) {
    var c = shell();
    if (!c) return;
    var list = sorted(s), n = list.length;
    // Picks and a pending copy only ever name what's still on the list.
    var on = {};
    list.forEach(function (i) { on[i.id] = 1; });
    Object.keys(ui.picks).forEach(function (k) { if (!on[k]) delete ui.picks[k]; });
    if (ui.copied) { ui.copied = ui.copied.filter(function (k) { return on[k]; }); if (!ui.copied.length) ui.copied = null; }
    if (ui.editId && !on[ui.editId]) {
      ui.editId = null;
      say("That one was just taken off the list", { bad: true });
    }

    D.paint(c.count, countLine(n));

    var nodes = list.map(rowNode);
    if (!n) {
      var e = ADMIN ? '<div class="sh-empty rq-empty" data-k="empty">The list is empty.</div>'
        : '<div class="sh-empty rq-empty" data-k="empty"><b>Nothing on the list</b>Anything you\'d like changed or fixed, write it above.</div>';
      nodes.push({ k: "empty", sig: e, html: e });
    }
    keyed(c.items, nodes, !c.first);
    c.first = false;
    ui.fresh = {};
    // A click flips a box's own `checked` and from then on it ignores the
    // attribute; set the property so Untick all (or a removal) shows.
    if (ADMIN) Array.prototype.forEach.call(c.items.querySelectorAll("[data-rq-pick]"), function (b) {
      var v = !!ui.picks[b.getAttribute("data-rq-pick")];
      if (b.checked !== v) b.checked = v;
    });

    if (c.bar) {
      var p = picked(s), allOn = n > 0 && p.ticked.length === n;
      var k = ui.copied ? ui.copied.length : 0;
      D.paint(c.bar,
        '<div class="rq-tools">' +
          '<button type="button" class="sh-btn ghost sm" data-rq-all' + (n ? "" : " disabled") + '>' + (allOn ? "Untick all" : "Tick all") + '</button>' +
          '<button type="button" class="sh-btn go" data-rq-copy' + (n ? "" : " disabled") + '>' + I.copy +
            (p.ticked.length ? "Copy " + p.ticked.length : "Copy all " + n) + '</button></div>' +
        (k ? '<div class="rq-copied" role="status"><span>Copied ' + k + '. Take ' + (k === 1 ? "it" : "them") + ' off the list?</span>' +
          '<button type="button" class="sh-btn ghost sm" data-rq-keep>Keep</button>' +
          '<button type="button" class="sh-btn go sm" data-rq-take>Remove ' + k + '</button></div>' : ''));
    }

    var waiting = queue.length;
    D.paint(c.foot, offline && waiting
      ? '<span class="sh-sync">' + I.cloud + 'Offline — ' + waiting + ' change' + (waiting === 1 ? "" : "s") + ' waiting, sent when you\'re back</span>'
      : '');
    syncAdd();
  }

  // Asgard's second card: what Copy will put on the clipboard.
  function drawPreview(s) {
    var el = document.getElementById("rq-copy");
    if (!el) return;
    var p = picked(s), n = p.list.length;
    D.paint(el, '<div class="rq-prev">' +
      '<p class="rq-note">' + (!n ? "Nothing on the list, so nothing to copy."
        : (p.ticked.length ? "The " + p.ticked.length + " ticked." : "Nothing ticked, so all of them.") +
          " Paste it into Claude Code, then take them off the list.") + '</p>' +
      (n ? '<pre class="rq-pre" tabindex="0">' + esc(exportText(p.sel)) + '</pre>' : '') + '</div>');
  }

  function render() {
    queued = false;
    var s = current();
    if (!s) return;
    drawList(s);
    drawPreview(s);
  }
  function refresh() { if (!queued) { queued = true; requestAnimationFrame(render); } }

  // ── the toast (one at a time, with Undo when there is something to undo) ─
  // On <body>, like shopping.js's: a backdrop-filter on a card would trap
  // position:fixed. Styled by .sh-toast (cards.css).
  var toast = null, toastT = null, undoFn = null;
  function say(msg, o) {
    o = o || {};
    if (!toast) {
      toast = document.createElement("div");
      toast.className = "sh-toast rq-toast";
      toast.setAttribute("role", "status");
      document.body.appendChild(toast);
      toast.addEventListener("click", function (e) {
        if (e.target.closest("[data-rq-undo]") && undoFn) { var f = undoFn; undoFn = null; f(); hide(); }
      });
    }
    undoFn = o.undo || null;
    toast.className = "sh-toast rq-toast" + (o.bad ? " bad" : "");
    toast.innerHTML = '<span>' + esc(msg) + '</span>' + (undoFn ? '<button type="button" data-rq-undo>Undo</button>' : '');
    // Above Glance's phone bar when it's showing — from the bar's TOP edge
    // (its box also holds the ☰ drawer parked below the screen).
    var nav = document.querySelector(".mobile-navigation"), lift = 0;
    if (nav && getComputedStyle(nav).display !== "none") lift = Math.max(0, window.innerHeight - nav.getBoundingClientRect().top);
    toast.style.bottom = Math.round(lift + 14) + "px";
    toast.classList.add("show");
    clearTimeout(toastT);
    toastT = setTimeout(hide, undoFn ? 6500 : o.bad ? 6000 : 3000);
  }
  function hide() { clearTimeout(toastT); if (toast) toast.classList.remove("show"); undoFn = null; }

  // ── input ────────────────────────────────────────────────────────────────
  function syncAdd() {
    if (C && C.input && C.addBtn) C.addBtn.disabled = !tidy(C.input.value);
  }
  function submitNew() {
    if (!C || !C.input) return;
    if (add(C.input.value)) { C.input.value = ""; syncAdd(); }
  }
  function openEdit(id) {
    var s = current(), it = s && byId(s, id);
    if (!it) return;
    ui.editId = id;
    ui.editText = it.text;
    render();
    var ta = document.getElementById("rq-ed");
    if (ta) {
      ta.focus({ preventScroll: true });
      ta.setSelectionRange(ta.value.length, ta.value.length);
      ta.scrollIntoView({ block: "nearest" });
    }
  }
  function closeEdit(save) {
    var id = ui.editId;
    if (!id) return;
    if (save) {
      if (!tidy(ui.editText)) return;  // Save is disabled; × is how one comes off
      edit(id, ui.editText);
    }
    ui.editId = null;
    render();
    var back = C && C.items.querySelector('[data-rq-edit="' + id + '"]');
    if (back) back.focus({ preventScroll: true });
  }

  function onClick(e) {
    var t = e.target;
    if (!t.closest || !t.closest("#rq-list")) return;
    var b;
    if (t.closest("[data-rq-add]")) { submitNew(); return; }
    if ((b = t.closest("[data-rq-rm]"))) { remove([b.getAttribute("data-rq-rm")]); return; }
    if ((b = t.closest("[data-rq-edit]"))) { if (ui.editId) closeEdit(false); openEdit(b.getAttribute("data-rq-edit")); return; }
    if (t.closest("[data-rq-cancel]")) { closeEdit(false); return; }
    if (t.closest("[data-rq-save]")) { closeEdit(true); return; }
    if (t.closest("[data-rq-all]")) {
      var s = current();
      if (!s) return;
      var all = s.items.length && s.items.every(function (i) { return ui.picks[i.id]; });
      ui.picks = {};
      if (!all) s.items.forEach(function (i) { ui.picks[i.id] = true; });
      ui.copied = null;
      refresh();
      return;
    }
    if (t.closest("[data-rq-copy]")) { doCopy(); return; }
    if (t.closest("[data-rq-keep]")) { ui.copied = null; refresh(); return; }
    if (t.closest("[data-rq-take]")) { if (ui.copied) remove(ui.copied.slice()); return; }
  }
  function onChange(e) {
    var t = e.target;
    if (!t.matches || !t.matches("#rq-list [data-rq-pick]")) return;
    var id = t.getAttribute("data-rq-pick");
    if (t.checked) ui.picks[id] = true; else delete ui.picks[id];
    ui.copied = null;
    refresh();
  }
  function onInput(e) {
    var t = e.target;
    if (!t.matches) return;
    if (t.matches("#rq-list [data-rq-new]")) { syncAdd(); return; }
    if (t.matches("#rq-list [data-rq-edtext]")) {
      ui.editText = t.value;
      var save = C && C.items.querySelector("[data-rq-save]");
      if (save) save.disabled = !tidy(t.value);
    }
  }
  function onKey(e) {
    var t = e.target;
    if (!t.matches || e.isComposing) return;
    var mod = e.ctrlKey || e.metaKey;
    if (t.matches("#rq-list [data-rq-new]") && e.key === "Enter" && (mod || (ADMIN && !e.shiftKey))) {
      e.preventDefault(); submitNew(); return;
    }
    if (t.matches("#rq-list [data-rq-edtext]")) {
      if (e.key === "Escape") { e.preventDefault(); closeEdit(false); }
      else if (e.key === "Enter" && mod) { e.preventDefault(); closeEdit(true); }
    }
  }

  D.ready("#rq-list", function () {
    D.stream(API + "/events", { state: function (s) { take(s); kick(); } }, "rq-live");
    document.addEventListener("click", onClick);
    document.addEventListener("change", onChange);
    document.addEventListener("input", onInput);
    document.addEventListener("keydown", onKey);
    // rAF doesn't run in a hidden tab; draw what came in while it was hidden.
    document.addEventListener("visibilitychange", function () { if (!document.hidden) render(); });
  });
})();
