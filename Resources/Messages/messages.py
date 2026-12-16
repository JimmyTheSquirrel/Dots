#!/usr/bin/env python3
"""
messages — little messages between rock and Kit-Kat, on both dashboards.

Kit-Kat asked for it on 2026-12-08 ("a lil messaging system for Asgard and
MarsBar to send lil messages"): a floating button bottom-left on both apps,
hearts and emoji. rock made them fleeting (2026-12-11): they pop up by the
button and float away, and the box behind it keeps two days, so this server
forgets a message two days after it was sent (KEEP_SECONDS). Messages show
while an app is open, and the phone apps hold this stream open themselves to
put a message in the notifications (Resources/Phone-App/Notify.java,
Claude/messages.md).

One small process holds the conversation in memory, writes it to one JSON
file on every change, and pushes the whole thing to every open dashboard the
moment it changes. Both apps run the same client (Resources/Glance/
messages.js): rock's app through its /msg-api mount; MarsBar through its own
`tailscale serve` mount at /msg-api, so her phone never needs a grant on this
port.

  GET  /events      Server-Sent Events: `state` (everything) on connect and
                    after every change, `ping` every 15 s so a half-open
                    stream can be noticed and reopened.
                    `?ping=N` (15 to 600) pings every N s instead: the phone
                    apps ask for 270, since a ping wakes a sleeping phone
  GET  /state       the same snapshot, once

  POST /send        {id, by, text}   one message; `id` is the client's own
  POST /read        {by, n}          `by` has seen everything up to message n
  POST /remove      {ids: [...]}     take messages back (nothing in the apps
                                     offers it since the chat went)

Every POST answers {ok, state} (or {ok: false, error, state}) and needs
`X-Dash: 1`.

Every write is IDEMPOTENT, as the shopping and requests lists' are: the client
queues what it couldn't deliver (a phone on one bar of signal) and retries, so
the same request can arrive twice. A send carries the client's id and does
nothing if that id is already here or was removed (`gone`); read only ever
moves forward; remove names ids.

Counts (Kit-Kat, 2026-12-16: hearts, "a secret feature"; rock the same day:
boops and I love yous too, each its own): every message either of them sends
adds one to each of `counts` it is (KINDS: a heart in it, an "I love you" in
it, a boop in it), kept on disk. At 10, 20, 50, 100, 200, 500, 1000, …
(`milestone()`) that kind's `cheer` becomes {m, at}, and both apps set off
fireworks and "100 hearts" once. The counts outlive the two days: forgetting
a message doesn't take its heart away. The snapshot carries each as
`counts: {kind: {n, last, next}}`, which the apps show only while the bar is
held (rock: "the next milestone for each … where we're at").

Each message gets `n`, a number that only goes up, so "read up to n" means
the same thing on both phones whatever has been removed or forgotten since.
Messages older than KEEP_SECONDS are forgotten (on start, on every send and
by an hourly sweep), and never more than the last MAX_MSGS are kept. A
forgotten id goes into `gone` like a removed one, so a very late retry of
its send can't bring it back.

Security is the same as the other dashboard backends (Modules/Server/
_origins.nix): CORS only for the dashboard origins, never `*`; a POST without
`X-Dash: 1` is refused (the custom header forces a CORS preflight, which only
those origins pass); bodies are capped at 64 KB; text is cleaned (control
characters and bidi overrides out, length capped, the zero-width joiner that
holds an emoji together kept) and ids checked against a pattern. The client
escapes everything it draws. Tailnet-only: the port is not in
allowedTCPPorts and only tailscale0 is trusted.

State lives in $STATE_DIRECTORY/state.json, written to a temp file and
renamed. It is user data: Modules/Server/messages.nix backs it up to the data
drive and restores it on a fresh install.
"""

import http.server
import json
import os
import re
import secrets
import socketserver
import threading
import time
import unicodedata
from urllib.parse import parse_qs, urlsplit

PORT = int(os.environ.get("MSG_PORT", "9562"))
STATE = os.environ.get("MSG_STATE") or os.path.join(
    os.environ.get("STATE_DIRECTORY", "/var/lib/messages").split(":")[0], "state.json")

# Mirrors Modules/Server/_origins.nix, which messages.nix passes in.
DASH_ORIGINS = frozenset(o.strip() for o in os.environ.get(
    "DASH_ORIGINS",
    "http://marsbar:1111,http://marsbar.tailb54b82.ts.net:1111",
).split(",") if o.strip())

MAX_MSGS = 300
KEEP_SECONDS = 2 * 24 * 3600   # two days (rock); messages.js shows the same
SWEEP_SECONDS = 3600
MAX_GONE = 400
TEXT_LEN = 1000
WHO_LEN = 20
BODY_MAX = 64 * 1024
PING_SECONDS = 15
PING_MIN, PING_MAX = 15, 600   # what ?ping= may ask for

ID_RE = re.compile(r"^[a-z0-9]{6,16}$")
# A heart, any colour. One per message however many it holds, so a row of
# them is one heart sent. Faces (😘 🥰 😍) are love but not hearts.
HEART_RE = re.compile("[❤♥❣💓💕-💟🖤🤍🤎🧡🩵-🩷]")   # 💔 (U+1F494) left out on purpose
# "I love you" anywhere ("I love you so much"), or a message that starts
# "love you". Not "I love your …".
LOVE_RE = re.compile(r"\bi\s+love\s+(?:you|u)\b|^\W*love\s+(?:you|u|ya)\b", re.I)
BOOP_RE = re.compile(r"\bboo+p", re.I)
# What is counted, each on its own: one per message whatever it holds.
KINDS = {"heart": HEART_RE, "love": LOVE_RE, "boop": BOOP_RE}

_lock = threading.Condition()
_state = {}


# ── cleaning (as requests-list) ─────────────────────────────────────────────
_BIDI = set("‪‫‬‭‮⁦⁧⁨⁩")


def clean_line(value, limit):
    if not isinstance(value, str):
        return ""
    value = "".join(ch for ch in value
                    if ch in " \t" or (unicodedata.category(ch) not in ("Cc", "Cs", "Co", "Cn") and ch not in _BIDI))
    return " ".join(value.split())[:limit].strip()


def clean_text(value):
    """Line breaks kept, each line cleaned, never more than one blank line."""
    if not isinstance(value, str):
        return ""
    lines = [clean_line(line, TEXT_LEN) for line in value.replace("\r\n", "\n").replace("\r", "\n").split("\n")]
    return re.sub(r"\n{3,}", "\n\n", "\n".join(lines)).strip()[:TEXT_LEN].strip()


def clean_id(value):
    return value if isinstance(value, str) and ID_RE.match(value) else None


def new_id():
    return secrets.token_hex(5)


# ── state ───────────────────────────────────────────────────────────────────
def empty():
    return {"sid": new_id(), "v": 0, "next": 1, "msgs": [], "read": {}, "gone": [],
            "counts": {k: 0 for k in KINDS}, "cheer": {k: {"m": 0, "at": 0} for k in KINDS}}


def kinds(text):
    """What a message counts as: none, one or several of KINDS."""
    return [k for k, rx in KINDS.items() if rx.search(text or "")]


def milestones():
    """10, 20, 50, 100, 200, 500, 1000, 2000, … for ever."""
    m = 10
    while True:
        yield m
        m = m * 5 // 2 if str(m)[0] == "2" else m * 2


def milestone(count):
    """The last milestone at or below count; 0 below 10."""
    best = 0
    for m in milestones():
        if m > count:
            return best
        best = m


def next_milestone(count):
    """The first milestone above count."""
    for m in milestones():
        if m > count:
            return m


def load():
    global _state
    try:
        with open(STATE) as fh:
            st = json.load(fh)
        if not isinstance(st, dict) or not isinstance(st.get("msgs"), list):
            raise ValueError("not a state file")
        st.setdefault("sid", new_id())
        st.setdefault("v", 0)
        st.setdefault("read", {})
        st.setdefault("gone", [])
        st.setdefault("next", 1 + max([m.get("n", 0) for m in st["msgs"]] or [0]))
        # The counts started 2026-12-16 with the messages still kept (two days'
        # worth). The hearts' count came first, as `hearts` and a `cheer` of its own.
        counts = st.setdefault("counts", {})
        if "hearts" in st:
            counts.setdefault("heart", int(st.pop("hearts") or 0))
        cheer = st.get("cheer")
        if not isinstance(cheer, dict) or "m" in cheer:
            st["cheer"] = cheer = {"heart": cheer if isinstance(cheer, dict) else {"m": 0, "at": 0}}
        for k in KINDS:
            counts.setdefault(k, sum(1 for m in st["msgs"] if k in kinds(m.get("text"))))
            cheer.setdefault(k, {"m": 0, "at": 0})
        _state = st
        if forget_old():
            save()
        return
    except FileNotFoundError:
        _state = empty()
    except (OSError, ValueError) as exc:
        aside = "%s.broken-%d" % (STATE, int(time.time()))
        try:
            os.replace(STATE, aside)
        except OSError:
            pass
        print("state file unreadable (%s); kept as %s, starting empty" % (exc, aside), flush=True)
        _state = empty()
    save()


def save():
    os.makedirs(os.path.dirname(STATE) or ".", exist_ok=True)
    tmp = STATE + ".tmp"
    with open(tmp, "w") as fh:
        json.dump(_state, fh, ensure_ascii=False, separators=(",", ":"))
        fh.flush()
        os.fsync(fh.fileno())
    os.replace(tmp, STATE)


def forget_old():
    """Drop messages older than KEEP_SECONDS. True if any went."""
    cutoff = int(time.time()) - KEEP_SECONDS
    old = [m["id"] for m in _state["msgs"] if int(m.get("at") or 0) < cutoff]
    if not old:
        return False
    _state["msgs"] = [m for m in _state["msgs"] if int(m.get("at") or 0) >= cutoff]
    _state["gone"] = (_state["gone"] + old)[-MAX_GONE:]
    return True


def sweeper():
    """Forget old messages even when nobody writes, and tell the open apps."""
    while True:
        time.sleep(SWEEP_SECONDS)
        with _lock:
            try:
                if forget_old():
                    changed()
            except OSError as exc:
                print("could not save: %s" % exc, flush=True)


def snapshot():
    counts = {}
    for k in KINDS:
        n = int(_state["counts"].get(k) or 0)
        counts[k] = {"n": n, "last": milestone(n), "next": next_milestone(n)}
    return {"sid": _state["sid"], "v": _state["v"], "msgs": _state["msgs"], "read": _state["read"],
            "cheer": _state["cheer"], "counts": counts}


def changed():
    _state["v"] += 1
    save()
    _lock.notify_all()


class Refused(Exception):
    def __init__(self, code, msg):
        super().__init__(msg)
        self.code = code


# ── the three writes ────────────────────────────────────────────────────────
def op_send(body):
    mid, text, who = clean_id(body.get("id")), clean_text(body.get("text")), clean_line(body.get("by"), WHO_LEN)
    if not mid:
        raise Refused(400, "bad id")
    if not text:
        raise Refused(400, "nothing written")
    if not who:
        raise Refused(400, "from whom?")
    if mid in _state["gone"] or any(m["id"] == mid for m in _state["msgs"]):
        return {}  # a retry of a send that already landed (and maybe was since taken back)
    n, now = _state["next"], int(time.time())
    _state["next"] = n + 1
    _state["msgs"].append({"id": mid, "n": n, "by": who, "text": text, "at": now})
    for k in kinds(text):
        c = _state["counts"][k] = int(_state["counts"].get(k) or 0) + 1
        m = milestone(c)
        if m > int(_state["cheer"][k].get("m") or 0):
            _state["cheer"][k] = {"m": m, "at": now}
    del _state["msgs"][:-MAX_MSGS]
    forget_old()
    # Sending is reading: you've seen everything up to your own message.
    _state["read"][who] = max(int(_state["read"].get(who, 0)), n)
    return {}


def op_read(body):
    who, n = clean_line(body.get("by"), WHO_LEN), body.get("n")
    if not who or not isinstance(n, int) or n < 0:
        raise Refused(400, "read what?")
    n = min(n, _state["next"] - 1)
    if n > int(_state["read"].get(who, 0)):
        _state["read"][who] = n
    return {}


def op_remove(body):
    ids = body.get("ids")
    if not isinstance(ids, list):
        raise Refused(400, "no ids")
    want = {i for i in (clean_id(x) for x in ids[:MAX_MSGS]) if i}
    gone = [m["id"] for m in _state["msgs"] if m["id"] in want]
    _state["msgs"] = [m for m in _state["msgs"] if m["id"] not in want]
    _state["gone"] = (_state["gone"] + gone)[-MAX_GONE:]
    return {"removed": gone}


OPS = {"send": op_send, "read": op_read, "remove": op_remove}


# ── HTTP (as requests-list) ─────────────────────────────────────────────────
class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _cors(self):
        origin = self.headers.get("Origin")
        if origin and origin in DASH_ORIGINS:
            self.send_header("Access-Control-Allow-Origin", origin)
        self.send_header("Vary", "Origin")

    def _send(self, code, payload):
        body = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self._cors()
        self.end_headers()
        self.wfile.write(body)

    def events(self, ping=PING_SECONDS):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.send_header("Cache-Control", "no-cache")
        self._cors()
        self.end_headers()

        def send(event, payload):
            data = json.dumps(payload, ensure_ascii=False, separators=(",", ":"))
            self.wfile.write(("event: %s\ndata: %s\n\n" % (event, data)).encode())
            self.wfile.flush()

        try:
            with _lock:
                snap, seen = snapshot(), _state["v"]
            send("state", snap)
            while True:
                with _lock:
                    moved = _lock.wait_for(lambda: _state["v"] != seen, timeout=ping)
                    if moved:
                        snap, seen = snapshot(), _state["v"]
                if moved:
                    send("state", snap)
                else:
                    send("ping", {})
        except (BrokenPipeError, ConnectionResetError, OSError):
            pass

    def do_GET(self):
        url = urlsplit(self.path)
        path = url.path.rstrip("/")
        if path == "/events":
            try:
                ping = int(parse_qs(url.query).get("ping", [PING_SECONDS])[0])
            except ValueError:
                ping = PING_SECONDS
            self.events(min(PING_MAX, max(PING_MIN, ping)))
        elif path in ("", "/state"):
            with _lock:
                snap = snapshot()
            self._send(200, snap)
        else:
            self._send(404, {"ok": False, "error": "not found"})

    def do_POST(self):
        path = urlsplit(self.path).path.strip("/")
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = 0
        if length > BODY_MAX:
            self.close_connection = True
            self._send(413, {"ok": False, "error": "too big"})
            return
        raw = self.rfile.read(length) if length > 0 else b""
        op = OPS.get(path)
        if not op:
            self._send(404, {"ok": False, "error": "not found"})
            return
        if self.headers.get("X-Dash") != "1":
            self._send(403, {"ok": False, "error": "missing X-Dash header"})
            return
        try:
            body = json.loads(raw.decode("utf-8")) if raw else {}
            if not isinstance(body, dict):
                raise ValueError
        except (ValueError, UnicodeDecodeError):
            self._send(400, {"ok": False, "error": "bad request body"})
            return
        global _state
        with _lock:
            before = json.dumps(_state)
            try:
                extra = op(body)
                changed()
                code, out = 200, {"ok": True, "state": snapshot()}
                out.update(extra)
            except Refused as exc:
                _state = json.loads(before)
                code, out = exc.code, {"ok": False, "error": str(exc), "state": snapshot()}
            except OSError as exc:
                print("could not save: %s" % exc, flush=True)
                _state = json.loads(before)
                code, out = 500, {"ok": False, "error": "couldn't save on the server", "state": snapshot()}
        self._send(code, out)

    def do_OPTIONS(self):
        origin = self.headers.get("Origin")
        allowed = bool(origin) and origin in DASH_ORIGINS
        self.send_response(204 if allowed else 403)
        self._cors()
        if allowed:
            self.send_header("Access-Control-Allow-Methods", "GET, POST")
            self.send_header("Access-Control-Allow-Headers", "X-Dash, Content-Type")
            self.send_header("Access-Control-Max-Age", "600")
        self.send_header("Content-Length", "0")
        self.end_headers()

    def log_message(self, *args):
        pass


class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


if __name__ == "__main__":
    with _lock:
        load()
    threading.Thread(target=sweeper, name="sweeper", daemon=True).start()
    print("messages on :%d, state %s" % (PORT, STATE), flush=True)
    Server(("0.0.0.0", PORT), Handler).serve_forever()
