// ════════════════════════════════════════════════════════════════════════════
// mux.js — every stream the app holds, down ONE connection to Asgard.
//
// A browser keeps at most six HTTP/1.1 connections to one origin, and this
// page listens to six streams (asgard-stats, network-panel, ha-bridge,
// eclipse-control, shopping-list, requests-list). Opened as six EventSources
// they would hold every connection, and the next tap's POST would wait behind
// them for ever. So this replaces window.EventSource, before any other script
// runs, with one that hands out stand-ins for this origin's streams: each
// behaves like an EventSource (addEventListener, onopen/onerror, readyState,
// close), and all of them are fed from a single real one on
// app-api/mux?s=<stream>&s=<stream>… (asgard-app.py), which sends every
// event of every stream as {s: which, e: event name, d: data}.
//
// The scripts that read the streams — lights.js, eclipse.js, shopping.js,
// requests.js (shared with the Glance dashboards, unchanged) and app.js — need
// to know nothing about it.
//
// What a script expects of an EventSource, and how a stand-in keeps it:
//   * a full snapshot first. Every backend here opens with one, so a stand-in
//     for a stream the mux already carries makes the mux reconnect (each
//     stream starts over, and every script just repaints). Reconnects are
//     gathered for a moment, so the scripts starting together cost one.
//   * readyState 2 only when it is closed for good — that is what makes a
//     script start its own retry. A backend that is down is readyState 0
//     (EventSource's "reconnecting") until its events come again: the server
//     is already retrying it.
//   * pings: every backend pings at least every 15 s and the mux passes them
//     on, so each script's own watchdog keeps working.
// ════════════════════════════════════════════════════════════════════════════
(function () {
  "use strict";
  var Native = window.EventSource;
  if (!Native) return;

  var GATHER_MS = 40;      // stand-ins created this close together share one reconnect
  var IDLE_CLOSE_MS = 1500; // the last stand-in closed: let the mux go after this

  // The path prefixes the mux may carry: asgard-app.py's mounts, named on
  // this script's own tag (data-mounts="/stats-api /ha …"), relative to the
  // page's folder (BASE), as every URL in the app is.
  var me = document.currentScript;
  var mounts = ((me && me.getAttribute("data-mounts")) || "").split(/\s+/).filter(Boolean);
  var BASE = location.pathname.replace(/\/[^\/]*$/, "");
  var subs = [];            // live stand-ins
  var es = null, paths = [], live = {}, timer = null, idle = null, delay = 1000, retry = null, heard = 0;

  function carried(url) {
    var u;
    try { u = new URL(url, location.href); } catch (e) { return null; }
    if (u.origin !== location.origin || u.pathname.indexOf(BASE + "/") !== 0) return null;
    var path = u.pathname.slice(BASE.length);
    for (var i = 0; i < mounts.length; i++) {
      if (path === mounts[i] || path.indexOf(mounts[i] + "/") === 0) return path + u.search;
    }
    return null;
  }

  function fire(src, type, ev) {
    if (type === "open" && src.onopen) src.onopen(ev);
    if (type === "error" && src.onerror) src.onerror(ev);
    if (type === "message" && src.onmessage) src.onmessage(ev);
    var l = src._l[type];
    if (l) l.slice().forEach(function (fn) { try { fn.call(src, ev); } catch (x) { if (window.console) console.error(x); } });
  }

  function Stand(path, url) {
    this.url = url;
    this.withCredentials = false;
    this.readyState = 0;
    this.onopen = this.onerror = this.onmessage = null;
    this._path = path;
    this._l = {};
    attach(this);
  }
  Stand.prototype.addEventListener = function (t, fn) { (this._l[t] = this._l[t] || []).push(fn); };
  Stand.prototype.removeEventListener = function (t, fn) {
    var l = this._l[t]; if (!l) return;
    var i = l.indexOf(fn); if (i >= 0) l.splice(i, 1);
  };
  Stand.prototype.dispatchEvent = function () { return true; };
  Stand.prototype.close = function () {
    if (this.readyState === 2) return;
    this.readyState = 2;
    detach(this);
  };
  Stand.prototype._open = function () {
    if (this.readyState === 1) return;
    this.readyState = 1;
    fire(this, "open", { type: "open", target: this });
  };
  Stand.prototype._lost = function () {
    if (this.readyState === 2) return;
    this.readyState = 0;
    fire(this, "error", { type: "error", target: this });
  };
  Stand.prototype._event = function (name, data) {
    this._open();
    fire(this, name, { type: name, data: data, lastEventId: "", origin: location.origin, target: this });
  };

  function attach(s) {
    clearTimeout(idle); idle = null;
    subs.push(s);
    // A stream the mux does not carry yet, or one that is up (this script
    // wants its snapshot): reconnect. One that is down will send its snapshot
    // when it comes back, so there is nothing to do.
    if (!es || paths.indexOf(s._path) < 0 || live[s._path]) gather();
  }

  function detach(s) {
    var i = subs.indexOf(s);
    if (i >= 0) subs.splice(i, 1);
    if (!subs.length) {
      clearTimeout(idle);
      idle = setTimeout(function () { if (!subs.length) shut(); }, IDLE_CLOSE_MS);
    }
  }

  function gather() {
    clearTimeout(timer);
    timer = setTimeout(open, GATHER_MS);
  }

  function shut() {
    clearTimeout(retry); retry = null;
    if (es) { es.close(); es = null; }
    paths = []; live = {};
    setLink("idle");
  }

  function each(path, fn) {
    subs.slice().forEach(function (s) { if (s._path === path) fn(s); });
  }

  function setLink(state) {
    if (document.documentElement.getAttribute("data-link") !== state) {
      document.documentElement.setAttribute("data-link", state);
      document.dispatchEvent(new CustomEvent("mux:link", { detail: { state: state } }));
    }
  }

  function open() {
    timer = null;
    clearTimeout(retry); retry = null;
    var want = [];
    subs.forEach(function (s) { if (want.indexOf(s._path) < 0) want.push(s._path); });
    if (!want.length) { shut(); return; }
    if (es) es.close();
    var mine = want, src;
    paths = want; live = {};
    src = es = new Native(BASE + "/app-api/mux?" + want.map(function (p) { return "s=" + encodeURIComponent(p); }).join("&"));
    heard = Date.now();
    setLink("connecting");
    src.onopen = function () { if (es === src) { heard = Date.now(); delay = 1000; setLink("live"); } };
    src.onmessage = function (e) {
      if (es !== src) return;
      heard = Date.now();
      var m;
      try { m = JSON.parse(e.data); } catch (x) { return; }
      var path = mine[m.s];
      if (!path) return;
      if (m.e === "_down") {
        live[path] = false;
        each(path, function (s) { s._lost(); });
        document.dispatchEvent(new CustomEvent("mux:down", { detail: { path: path } }));
        return;
      }
      live[path] = true;
      each(path, function (s) { s._event(m.e, m.d); });
    };
    src.onerror = function () {
      if (es !== src) return;
      live = {};
      subs.slice().forEach(function (s) { s._lost(); });
      setLink("reconnecting");
      // EventSource retries a network error itself; an HTTP error (the app
      // restarting mid-deploy answers nothing, or a 502) closes it for good.
      if (src.readyState === 2) {
        es = null;
        retry = setTimeout(open, delay);
        delay = Math.min(delay * 2, 15000);
      }
    };
  }

  // A phone that changed networks can leave the mux half-open: nothing
  // arrives and nothing errors. Every backend pings at least every 15 s and
  // the mux passes the pings on, so a quiet minute means a dead link.
  setInterval(function () {
    if (!es || document.hidden) return;
    if (Date.now() - heard > 60000) open();
  }, 10000);

  function EventSourceShim(url, opts) {
    var path = carried(url);
    if (path === null) return new Native(url, opts);
    return new Stand(path, String(url));
  }
  EventSourceShim.CONNECTING = 0;
  EventSourceShim.OPEN = 1;
  EventSourceShim.CLOSED = 2;
  EventSourceShim.prototype = Native.prototype;
  window.EventSource = EventSourceShim;

  window.AppMux = { reconnect: gather };
})();
