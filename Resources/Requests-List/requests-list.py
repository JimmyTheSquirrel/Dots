#!/usr/bin/env python3
"""
requests-list — the shared list of requests behind both dashboards.

A plain list: Kit-Kat writes down what she'd like changed or fixed, one thing
per entry, on her MarsBar; rock sees it on his Asgard Requests page, copies
what he's taking on into a Claude Code session, and takes those entries off.
No statuses, no threads — an entry is on the list until someone removes it.

One small process holds the list in memory, writes it to one JSON file on
every change, and pushes the whole thing to every open dashboard the moment
it changes. Both dashboards run the same client (Resources/Glance/requests.js):
the admin Glance on asgard:8888 calls this directly over the tailnet; MarsBar
reaches it through its own `tailscale serve` mount at /req-api, so her browser
never needs a grant on this port.

  GET  /events          Server-Sent Events: `state` (everything) on connect and
                        after every change, `ping` every 15 s so a half-open
                        stream can be noticed and reopened
  GET  /state           the same snapshot, once

  POST /items/add       {id, text, by?}       one entry; `id` is the client's own
  POST /items/edit      {id, text}            the entry's new text, whole
  POST /items/remove    {ids: [...]}
  POST /items/restore   {items: [{id, text, by?, at?}]}   put removed ones back (Undo)

Every POST answers {ok, state} (or {ok: false, error, state}) and needs `X-Dash: 1`.

Every write is IDEMPOTENT, on purpose: the client queues what it could not
deliver (her phone on one bar of signal) and retries, so the same request can
arrive twice. An add carries the client's id and does nothing if that id is
on the list — or was on it and has since been removed (`gone`), so a retried
add can never bring back an entry rock has already taken off; Undo goes
through restore, which is allowed to. Edit sends the whole text, remove names
ids. Replaying a request never doubles anything.

Security is the same as the other dashboard backends (see
Modules/Server/_origins.nix): CORS only for the dashboard origins, never `*`;
a POST without `X-Dash: 1` is refused (the custom header forces a CORS
preflight, which only those origins pass); bodies are capped at 64 KB; text is
cleaned (control characters and bidi overrides out, length capped) and ids
checked against a pattern. The client escapes everything it draws.
Tailnet-only: :9561 is not in allowedTCPPorts and only tailscale0 is trusted.

State lives in $STATE_DIRECTORY/state.json (the unit's StateDirectory, so it
survives reboots and rebuilds), written to a temp file and renamed, so a crash
mid-write can never leave a half file. It is user data: Modules/Server/
requests.nix backs it up to the data drive and restores it on a fresh install.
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
from urllib.parse import urlsplit

PORT = int(os.environ.get("REQ_PORT", "9561"))
STATE = os.environ.get("REQ_STATE") or os.path.join(
    os.environ.get("STATE_DIRECTORY", "/var/lib/requests-list").split(":")[0], "state.json")

# Mirrors Modules/Server/_origins.nix, which Modules/Server/requests.nix passes
# in as DASH_ORIGINS; this default only applies when run by hand.
DASH_ORIGINS = frozenset(o.strip() for o in os.environ.get(
    "DASH_ORIGINS",
    "http://asgard:8888,http://asgard.tailb54b82.ts.net:8888,"
    "http://100.126.205.100:8888,http://marsbar:1111,"
    "http://marsbar.tailb54b82.ts.net:1111",
).split(",") if o.strip())

MAX_ITEMS = 200
MAX_GONE = 400         # removed ids remembered, so a late retried add stays removed
TEXT_LEN = 1000
WHO_LEN = 20
BODY_MAX = 64 * 1024
PING_SECONDS = 15

ID_RE = re.compile(r"^[a-z0-9]{6,16}$")

_lock = threading.Condition()
_state = {}


# ── cleaning ────────────────────────────────────────────────────────────────
# Bidi overrides and isolates: invisible, and only good for making text lie
# about its own order.
_BIDI = set("‪‫‬‭‮⁦⁧⁨⁩")


def clean_line(value, limit):
    """One line: no control characters, whitespace collapsed, capped. Format
    characters other than bidi controls stay — the zero-width joiner holds a
    composite emoji together."""
    if not isinstance(value, str):
        return ""
    value = "".join(ch for ch in value
                    if ch in " \t" or (unicodedata.category(ch) not in ("Cc", "Cs", "Co", "Cn") and ch not in _BIDI))
    return " ".join(value.split())[:limit].strip()


def clean_text(value):
    """An entry keeps its line breaks (she may write a few lines about one
    thing), each line cleaned as above, never more than one blank line in a row."""
    if not isinstance(value, str):
        return ""
    lines = [clean_line(line, TEXT_LEN) for line in value.replace("\r\n", "\n").replace("\r", "\n").split("\n")]
    return re.sub(r"\n{3,}", "\n\n", "\n".join(lines)).strip()[:TEXT_LEN].strip()


def clean_id(value):
    return value if isinstance(value, str) and ID_RE.match(value) else None


def new_id():
    return secrets.token_hex(5)  # 10 chars of [0-9a-f] — matches ID_RE


# ── state ───────────────────────────────────────────────────────────────────
def empty():
    # sid: changes only when the file is created afresh (or restored from a
    # backup), so a client holding an older list takes the new one at once.
    return {"sid": new_id(), "v": 0, "items": [], "gone": []}


def load():
    global _state
    try:
        with open(STATE) as fh:
            st = json.load(fh)
        if not isinstance(st, dict) or not isinstance(st.get("items"), list):
            raise ValueError("not a state file")
        st.setdefault("sid", new_id())
        st.setdefault("v", 0)
        st.setdefault("gone", [])
        _state = st
        return
    except FileNotFoundError:
        _state = empty()
    except (OSError, ValueError) as exc:
        # Keep the unreadable file for a human to look at, and start empty
        # rather than refuse to run.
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


def snapshot():
    return {"sid": _state["sid"], "v": _state["v"], "items": _state["items"]}


def changed():
    """Call with _lock held, after a mutation: persist, bump, wake the streams."""
    _state["v"] += 1
    save()
    _lock.notify_all()


def find(item_id):
    for it in _state["items"]:
        if it["id"] == item_id:
            return it
    return None


def forget_gone(ids):
    _state["gone"] = [g for g in _state["gone"] if g not in ids]


class Refused(Exception):
    def __init__(self, code, msg):
        super().__init__(msg)
        self.code = code


# ── the four writes ─────────────────────────────────────────────────────────
def op_add(body):
    iid, text = clean_id(body.get("id")), clean_text(body.get("text"))
    if not iid:
        raise Refused(400, "bad id")
    if not text:
        raise Refused(400, "nothing written")
    if find(iid) or iid in _state["gone"]:
        return {}  # a retry of an add that already landed (and maybe was since removed)
    if len(_state["items"]) >= MAX_ITEMS:
        raise Refused(409, "the list is full (%d)" % MAX_ITEMS)
    it = {"id": iid, "text": text, "at": int(time.time())}
    who = clean_line(body.get("by"), WHO_LEN)
    if who:
        it["by"] = who
    _state["items"].append(it)
    return {}


def op_edit(body):
    it = find(clean_id(body.get("id")))
    if not it:
        raise Refused(404, "that one has been taken off the list")
    text = clean_text(body.get("text"))
    if not text:
        raise Refused(400, "nothing written")
    if text != it["text"]:
        it["text"] = text
        it["edited"] = int(time.time())
    return {}


def op_remove(body):
    ids = body.get("ids")
    if not isinstance(ids, list):
        raise Refused(400, "no ids")
    want = {i for i in (clean_id(x) for x in ids[:MAX_ITEMS]) if i}
    gone = [it for it in _state["items"] if it["id"] in want]
    _state["items"] = [it for it in _state["items"] if it["id"] not in want]
    _state["gone"] = (_state["gone"] + [it["id"] for it in gone])[-MAX_GONE:]
    return {"removed": gone}


def op_restore(body):
    entries = body.get("items")
    if not isinstance(entries, list):
        raise Refused(400, "nothing to restore")
    back = []
    for e in entries[:MAX_ITEMS]:
        if not isinstance(e, dict):
            continue
        iid, text = clean_id(e.get("id")), clean_text(e.get("text"))
        if not iid or not text or find(iid) or len(_state["items"]) >= MAX_ITEMS:
            continue
        it = {"id": iid, "text": text,
              "at": int(e["at"]) if isinstance(e.get("at"), int) else int(time.time())}
        who = clean_line(e.get("by"), WHO_LEN)
        if who:
            it["by"] = who
        if isinstance(e.get("edited"), int):
            it["edited"] = int(e["edited"])
        _state["items"].append(it)
        back.append(iid)
    forget_gone(back)
    # Back where it was in time, not at the end.
    _state["items"].sort(key=lambda x: x.get("at", 0))
    return {"restored": back}


OPS = {
    "items/add": op_add,
    "items/edit": op_edit,
    "items/remove": op_remove,
    "items/restore": op_restore,
}


# ── HTTP ────────────────────────────────────────────────────────────────────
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

    def events(self):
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
                    moved = _lock.wait_for(lambda: _state["v"] != seen, timeout=PING_SECONDS)
                    if moved:
                        snap, seen = snapshot(), _state["v"]
                if moved:
                    send("state", snap)
                else:
                    send("ping", {})
        except (BrokenPipeError, ConnectionResetError, OSError):
            pass

    def do_GET(self):
        path = urlsplit(self.path).path.rstrip("/")
        if path == "/events":
            self.events()
        elif path in ("", "/state"):
            with _lock:
                snap = snapshot()
            self._send(200, snap)
        else:
            self._send(404, {"ok": False, "error": "not found"})

    def do_POST(self):
        path = urlsplit(self.path).path.strip("/")
        # Always drain the body: this is a keep-alive server, and an unread body
        # would be parsed as the next request on the connection.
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
        # Decide under the lock, answer outside it. All or nothing: a request
        # refused halfway, or one that cannot be written to disk, leaves memory
        # exactly as it was, so memory and the file never disagree.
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
    print("requests-list on :%d, state %s" % (PORT, STATE), flush=True)
    Server(("0.0.0.0", PORT), Handler).serve_forever()
