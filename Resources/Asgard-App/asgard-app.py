#!/usr/bin/env python3
"""asgard-app — the Asgard phone app's server (Modules/Server/asgard-app.nix).

Four jobs, stdlib only, like the other backends here:

  * the app itself: every file under APP_DIR (a Nix store linkFarm: the page,
    its script and stylesheet, the rain shader, the three wallpapers, the
    shared clients it reuses from Resources/Glance/, the fonts, config.json)
  * one origin for every backend: a request under a mount in APP_PROXY
    (/stats-api, /ha, /shop-api, ...) is passed through to that backend on
    loopback. The app never talks to another port, so it needs no CORS entry
    anywhere — the same idea as MarsBar's `tailscale serve` mounts, without a
    second tailnet node.
  * GET /app-api/mux?s=/stats-api/stream&s=/ha/events&... — every stream the
    page wants, down ONE connection. A browser keeps at most six HTTP/1.1
    connections to one origin, and the app holds six live streams (stats,
    network, Home Assistant, Eclipse, shopping, requests): opened one by one
    they would take every connection, and a tap's POST would queue behind
    them for ever. Here each backend stream is read on its own thread and
    every event is forwarded as one unnamed SSE message, {"s": index, "e":
    event name, "d": data}; the page's mux.js hands each to the script that
    asked for that stream as if it had its own EventSource. A backend that
    drops is retried here, and the page is told (`"e": "_down"`) so its badge
    can say so; when it comes back its first events (a full snapshot — every
    backend here starts with one) flow through like any other.
  * GET /app-api/services — the "14 of 14 up" check: an HTTP GET to every
    service in APP_SERVICES (Modules/Server/asgard-app.nix) plus the state of
    every podman-*.service, cached for 30 s so any number of open phones cost
    one sweep. Not there at all (404) when APP_SERVICES is empty.

The same server runs Kit-Kat's MarsBar app (Modules/Server/marsbar.nix), on
loopback behind her `marsbar` node's serve proxy, with her mounts and no
APP_SERVICES.

Safety: this adds no new verbs. A write still has to carry `X-Dash: 1`, which
the backend checks, and this server never answers a CORS preflight, so a page
from any other origin cannot add that header. Origin and Referer are not
passed on.

Only the tailnet and this machine may use it (APP_CLIENTS). Not for privacy —
for the backends: everything here reaches them from 127.0.0.1, and
minecraft-panel trusts loopback. podman0 is a TRUSTED firewall interface on
Asgard, so without this check any container (a public, modded Minecraft
server among them) could reach :8888 and drive the panel through /mc-api,
round the panel's own tailnet-only check.
"""

import hashlib
import http.client
import ipaddress
import http.server
import json
import mimetypes
import os
import queue
import socket
import socketserver
import subprocess
import threading
import time
import urllib.parse
from concurrent.futures import ThreadPoolExecutor

PORT = int(os.environ.get("APP_PORT", "8892"))
HOST = os.environ.get("APP_HOST", "0.0.0.0")
APP_DIR = os.path.realpath(os.environ.get("APP_DIR", os.path.join(os.path.dirname(__file__), "www")))
# {"/stats-api": 9552, ...}: mount → loopback port
PROXY = {k.rstrip("/"): int(v) for k, v in json.loads(os.environ.get("APP_PROXY", "{}")).items()}
# [{"title": "Jellyfin", "port": 8096, "tab": "Media"}, ...]
SERVICES = json.loads(os.environ.get("APP_SERVICES", "[]"))
# Who may use it at all: the tailnet (Tailscale's CGNAT range and its IPv6
# prefix) and the machine itself — see the docstring.
CLIENTS = [ipaddress.ip_network(n.strip()) for n in os.environ.get(
    "APP_CLIENTS", "100.64.0.0/10,fd7a:115c:a1e0::/48,127.0.0.0/8,::1/128").split(",") if n.strip()]
SERVICES_TTL = 30.0
STREAM_IDLE = 75   # s; every backend stream sends something at least every 15 s
# A stream proxied on its own rather than down the mux: the phone app's
# messages stream, which asks for a ping only every 270 s (a ping wakes a
# sleeping phone). A dead backend still ends it at once by closing.
STREAM_IDLE_ALONE = 660
MUX_MAX = 8        # streams one mux may carry
MUX_PING = 15      # s; a comment down the mux when nothing else has gone

# Request headers worth passing on. Not Origin/Referer (a backend's CORS
# answer is meaningless here), not Host (rewritten), not hop-by-hop ones.
PASS_UP = ("Content-Type", "Content-Length", "X-Dash", "Accept", "Last-Event-ID", "Cache-Control")
PASS_DOWN = ("Content-Type", "Content-Length", "Cache-Control", "Content-Disposition", "Last-Modified", "ETag")

mimetypes.add_type("application/manifest+json", ".webmanifest")
mimetypes.add_type("text/plain", ".fs")
mimetypes.add_type("font/ttf", ".ttf")
# the phone apps (Modules/Server/phone-apps.nix): this type is what makes a
# phone offer to install the download rather than just keep it
mimetypes.add_type("application/vnd.android.package-archive", ".apk")


def mount_of(path):
    for m in PROXY:
        if path == m or path.startswith(m + "/"):
            return m
    return None


# ── /app-api/services ────────────────────────────────────────────────────────

_svc = {"at": 0.0, "body": None}
_svc_lock = threading.Lock()


def probe(s):
    t0 = time.monotonic()
    try:
        c = http.client.HTTPConnection("127.0.0.1", int(s["port"]), timeout=4)
        c.request("GET", s.get("path", "/"), headers={"User-Agent": "asgard-app"})
        code = c.getresponse().status
        c.close()
        # Anything that answers is up (a login page's 401, a redirect); a 5xx
        # is a service that is running but broken.
        up = code < 500
    except (OSError, http.client.HTTPException):
        code, up = None, False
    return {"title": s["title"], "tab": s.get("tab", ""), "icon": s.get("icon", ""), "port": s["port"], "up": up,
            "code": code, "ms": round((time.monotonic() - t0) * 1000)}


def containers():
    try:
        out = subprocess.run(
            ["systemctl", "list-units", "--type=service", "--all", "--plain", "--no-legend", "--no-pager", "podman-*.service"],
            capture_output=True, text=True, timeout=5).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    rows = []
    for line in out.splitlines():
        f = line.split(None, 4)
        if len(f) >= 4 and f[0].startswith("podman-") and f[0].endswith(".service"):
            rows.append({"name": f[0][len("podman-"):-len(".service")], "load": f[1], "active": f[2], "sub": f[3]})
    return sorted(rows, key=lambda r: r["name"])


def failed_units():
    """Units systemd gave up on, for Home's Needs attention. None = couldn't ask."""
    try:
        p = subprocess.run(
            ["systemctl", "list-units", "--state=failed", "--plain", "--no-legend", "--no-pager"],
            capture_output=True, text=True, timeout=5)
    except (OSError, subprocess.SubprocessError):
        return None
    if p.returncode != 0:
        return None
    return sorted(line.split(None, 1)[0] for line in p.stdout.splitlines() if line.strip())


def services_body():
    with _svc_lock:
        if _svc["body"] is not None and time.monotonic() - _svc["at"] < SERVICES_TTL:
            return _svc["body"]
        with ThreadPoolExecutor(max_workers=max(1, len(SERVICES))) as ex:
            rows = list(ex.map(probe, SERVICES))
        body = json.dumps({"at": int(time.time()), "services": rows, "containers": containers(),
                           "failed": failed_units()},
                          separators=(",", ":")).encode()
        _svc.update(at=time.monotonic(), body=body)
        return body


# ── the mux ──────────────────────────────────────────────────────────────────

def pump(i, port, path, out, stop, conns):
    """Read one backend's SSE stream and put each event on `out`, for ever:
    a stream that ends or fails is reported (`_down`) and retried."""

    def offer(item):
        while not stop.is_set():
            try:
                out.put(item, timeout=1)
                return
            except queue.Full:
                continue

    delay = 1.0
    while not stop.is_set():
        c = http.client.HTTPConnection("127.0.0.1", port, timeout=STREAM_IDLE)
        conns[i] = c
        got = False
        try:
            c.request("GET", path, headers={"Accept": "text/event-stream", "Host": "127.0.0.1:%d" % port,
                                            "User-Agent": "asgard-app mux"})
            r = c.getresponse()
            if r.status != 200 or not (r.getheader("Content-Type") or "").startswith("text/event-stream"):
                raise http.client.HTTPException("HTTP %d" % r.status)
            event, data = "", []
            while not stop.is_set():
                raw = r.readline(1 << 20)
                if not raw:
                    break
                line = raw.decode("utf-8", "replace")
                if line.endswith("\n"):
                    line = line[:-1]
                if line.endswith("\r"):
                    line = line[:-1]
                if line == "":
                    if data:
                        offer((i, event or "message", "\n".join(data)))
                        got = True
                        delay = 1.0
                    event, data = "", []
                    continue
                if line.startswith(":"):
                    continue
                field, _, value = line.partition(":")
                if value.startswith(" "):
                    value = value[1:]
                if field == "event":
                    event = value
                elif field == "data":
                    data.append(value)
        except (OSError, http.client.HTTPException, ValueError):
            pass
        finally:
            c.close()
        if stop.is_set():
            return
        offer((i, "_down", None))
        if not got:
            delay = min(delay * 2, 15.0)
        stop.wait(delay)


def kill(conns):
    for c in list(conns.values()):
        try:
            if c.sock is not None:
                c.sock.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        try:
            c.close()
        except OSError:
            pass


# ── static files ─────────────────────────────────────────────────────────────

_etags = {}


def etag(path, st):
    key = (path, st.st_size, st.st_mtime_ns)
    if key not in _etags:
        h = hashlib.sha256()
        with open(path, "rb") as fh:
            for chunk in iter(lambda: fh.read(1 << 16), b""):
                h.update(chunk)
        _etags[key] = '"%s"' % h.hexdigest()[:20]
    return _etags[key]


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "asgard-app"

    def log_message(self, *a):
        pass

    def _plain(self, code, body=b"", ctype="text/plain; charset=utf-8", extra=None):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    # ── routing ──
    def do_GET(self):
        self._route()

    def do_HEAD(self):
        self._route()

    def do_POST(self):
        self._route()

    def do_OPTIONS(self):
        # Never a CORS answer: same-origin pages don't preflight, and every
        # other origin must stay unable to send X-Dash.
        self._plain(405, b"no\n")

    def _allowed(self):
        try:
            a = ipaddress.ip_address(self.client_address[0])
        except ValueError:
            return False
        if a.version == 6 and a.ipv4_mapped:
            a = a.ipv4_mapped
        return any(a in n for n in CLIENTS)

    def _route(self):
        if not self._allowed():
            return self._plain(403, b"tailnet only\n")
        path = urllib.parse.urlsplit(self.path).path
        m = mount_of(path)
        if m:
            return self._proxy(m)
        if self.command == "POST":
            n = int(self.headers.get("Content-Length") or 0)
            if 0 < n <= 1 << 20:
                self.rfile.read(n)
            return self._plain(405, b"no\n")
        # Only where APP_SERVICES is set: MarsBar runs this same server with
        # none, and her page has no business listing Asgard's containers.
        if path == "/app-api/services" and SERVICES:
            return self._plain(200, services_body(), "application/json", {"Cache-Control": "no-store"})
        if path == "/app-api/mux":
            return self._mux()
        return self._static(path)

    def _static(self, path):
        parts = [p for p in urllib.parse.unquote(path).split("/") if p not in ("", ".")]
        if any(p == ".." or p.startswith(".") or "\\" in p for p in parts):
            return self._plain(404, b"not found\n")
        full = os.path.join(APP_DIR, *parts) if parts else APP_DIR
        if os.path.isdir(full):
            full = os.path.join(full, "index.html")
        try:
            st = os.stat(full)
        except OSError:
            return self._plain(404, b"not found\n")
        tag = etag(full, st)
        ctype = mimetypes.guess_type(full)[0] or "application/octet-stream"
        if ctype.startswith("text/") or ctype in ("application/javascript", "application/json", "application/manifest+json"):
            ctype += "; charset=utf-8"
        # Revalidate every time: an ETag hit costs one tiny round trip, and a
        # deploy is never hidden behind a cache.
        if self.headers.get("If-None-Match") == tag:
            self.send_response(304)
            self.send_header("Cache-Control", "no-cache")
            self.send_header("ETag", tag)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(st.st_size))
        self.send_header("Cache-Control", "no-cache")
        self.send_header("ETag", tag)
        self.end_headers()
        if self.command == "HEAD":
            return
        with open(full, "rb") as fh:
            while True:
                chunk = fh.read(1 << 16)
                if not chunk:
                    break
                self.wfile.write(chunk)

    # ── one request through to a backend ──
    def _proxy(self, mount):
        port = PROXY[mount]
        rest = self.path[len(mount):] or "/"
        if not rest.startswith("/"):
            rest = "/" + rest
        body = None
        n = int(self.headers.get("Content-Length") or 0)
        if n:
            if n > 1 << 20:
                return self._plain(413, b"too large\n")
            body = self.rfile.read(n)
        headers = {k: self.headers[k] for k in PASS_UP if self.headers.get(k) is not None}
        headers["Host"] = "127.0.0.1:%d" % port
        if body is None and self.command == "POST":
            headers["Content-Length"] = "0"
        # Generous: some actions answer only once they are done (an Eclipse
        # restart, a Bluetooth pair).
        up = http.client.HTTPConnection("127.0.0.1", port, timeout=120)
        try:
            up.request(self.command, rest, body=body, headers=headers)
            resp = up.getresponse()
        except (OSError, http.client.HTTPException) as exc:
            up.close()
            msg = json.dumps({"error": "backend unreachable", "detail": type(exc).__name__}).encode()
            return self._plain(502, msg, "application/json")
        streaming = (resp.getheader("Content-Type") or "").startswith("text/event-stream")
        length = resp.getheader("Content-Length")
        self.send_response(resp.status)
        for k in PASS_DOWN:
            v = resp.getheader(k)
            if v is not None and not (k == "Content-Length" and streaming):
                self.send_header(k, v)
        if streaming or length is None:
            # Unknown length (a stream, or a backend that just closes): end it
            # by closing, so nothing has to be re-chunked here.
            self.send_header("Connection", "close")
            self.close_connection = True
        self.end_headers()
        if self.command == "HEAD":
            up.close()
            return
        try:
            if streaming and up.sock is not None:
                up.sock.settimeout(STREAM_IDLE_ALONE)
            while True:
                chunk = resp.read1(1 << 15)
                if not chunk:
                    break
                self.wfile.write(chunk)
                if streaming:
                    self.wfile.flush()
        except (OSError, http.client.HTTPException):
            self.close_connection = True
        finally:
            up.close()

    # ── every stream down one connection ──
    def _mux(self):
        query = urllib.parse.parse_qs(urllib.parse.urlsplit(self.path).query)
        wanted = query.get("s", [])
        if not wanted or len(wanted) > MUX_MAX:
            return self._plain(400, b"name 1 to %d streams as ?s=\n" % MUX_MAX)
        ups = []
        for s in wanted:
            m = mount_of(urllib.parse.urlsplit(s).path) if s.startswith("/") else None
            if not m:
                return self._plain(400, b"not a stream this app carries\n")
            ups.append((PROXY[m], s[len(m):] or "/"))
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True
        out = queue.Queue(maxsize=512)
        stop = threading.Event()
        conns = {}
        for i, (port, path) in enumerate(ups):
            threading.Thread(target=pump, args=(i, port, path, out, stop, conns), daemon=True).start()
        try:
            self.wfile.write(b"retry: 2000\n\n")
            self.wfile.flush()
            while True:
                try:
                    batch = [out.get(timeout=MUX_PING)]
                except queue.Empty:
                    self.wfile.write(b": ping\n\n")
                    self.wfile.flush()
                    continue
                while len(batch) < 64:
                    try:
                        batch.append(out.get_nowait())
                    except queue.Empty:
                        break
                self.wfile.write(b"".join(
                    b"data: " + json.dumps({"s": i, "e": e, "d": d}, separators=(",", ":")).encode() + b"\n\n"
                    for i, e, d in batch))
                self.wfile.flush()
        except OSError:
            pass
        finally:
            stop.set()
            kill(conns)


class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


if __name__ == "__main__":
    print("asgard-app on %s:%d, %d mounts, %d services, files in %s"
          % (HOST, PORT, len(PROXY), len(SERVICES), APP_DIR), flush=True)
    Server((HOST, PORT), Handler).serve_forever()
