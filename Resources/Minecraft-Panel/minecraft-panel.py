#!/usr/bin/env python3
"""
minecraft-panel — the live feed and the buttons behind the Minecraft page on
Asgard's Glance (Resources/Glance/minecraft.js). Admin dashboard only: MarsBar
has no Minecraft card.

What it knows about each server (the list comes from Nix: MCPANEL_SERVERS is
the same catalogue the `minecraft` command reads, built in
Modules/Server/minecraft.nix):

  * its unit   podman-minecraft-<name>.service — running, starting, stopping,
               saving its stop backup (ExecStopPost), failed, crash-looping
  * a ping     Minecraft's own status ping (Server List Ping), the same one
               the game's multiplayer list sends: players on (and their
               names), the version, the MOTD, the round trip. The unit says
               "active" the moment the container starts; only the ping says
               the world has finished loading and players can join.
  * its load   memory and CPU of the container's cgroup, read from cgroupfs
               (the path is asked of podman once per container, then cached)
  * its log    a `journalctl -f` per server, always running, so a page opened
               mid-start shows how far it got
  * its mods   the jars in /var/lib/minecraft/<name>/mods — what players need
  * backups    /data/.state/backups/minecraft/<name> (minecraft.nix makes them)
  * the public address  from the last speed test (Ookla records the IP the
               internet sees), for "what do friends type"

  GET  /events          Server-Sent Events: `init` (everything), then `state`
                        whenever anything changes (at most ~once a second),
                        `ping` every 15 s otherwise
  GET  /api             one JSON snapshot, the same shape
  GET  /mods/NAME.zip   the server's mod jars in one zip, to hand to players
  POST /start/NAME   /stop/NAME   /restart/NAME   (systemctl, --no-block)
  POST /backup/NAME     back that world up now (minecraft-backup@NAME.service)
  POST /probe/NAME      ping the server through the PUBLIC address — answers
                        only if the router forwards the port (and, from inside
                        the house, does NAT loopback)
  POST /cmd/NAME        one console command, the body as text (rcon-cli)
  Every POST needs `X-Dash: 1` (see _origins.nix for why).

Unit state, load and the ping are only polled while a page is watching; the
log followers are a `journalctl -f` each, idle until the server writes.

Runs as root, like network-panel: it starts and stops units, execs into the
containers, and reads the worlds (0750 minecraft). Tailnet-only: 9559 is not
in any allowedTCPPorts, and on top of that every request from outside the
tailnet and loopback is refused — podman0 is a TRUSTED firewall interface on
Asgard, so without that check any container (a public, modded Minecraft
server among them) could drive this.
"""

import http.server
import ipaddress
import json
import os
import re
import socket
import socketserver
import struct
import subprocess
import threading
import time
import zipfile
from collections import deque
from urllib.parse import urlsplit

PORT = int(os.environ.get("MCPANEL_PORT", "9559"))
SERVERS = os.environ.get("MCPANEL_SERVERS", "minecraft-servers.json")
TAILNET_IP = os.environ.get("MCPANEL_TAILNET_IP", "100.126.205.100")
DATA_ROOT = os.environ.get("MC_DATA_ROOT", "/var/lib/minecraft")
BACKUP_MOUNT = os.environ.get("MC_BACKUP_MOUNT", "/data/.state")
BACKUP_ROOT = os.environ.get("MC_BACKUP_ROOT", "/data/.state/backups/minecraft")
SPEEDTEST = os.environ.get("MCPANEL_SPEEDTEST", "/var/lib/speedtest/latest.json")
CGROUP_ROOT = os.environ.get("MCPANEL_CGROUP_ROOT", "/sys/fs/cgroup")
RUN_DIR = os.environ.get("MCPANEL_RUN_DIR", "/run")  # oci-containers' /run/<container>/ctr-id

# Mirrors Modules/Server/_origins.nix, passed in by the unit; this default is
# only for running it by hand.
DASH_ORIGINS = frozenset(o.strip() for o in os.environ.get(
    "DASH_ORIGINS",
    "http://asgard:8888,http://asgard.tailb54b82.ts.net:8888,http://100.126.205.100:8888",
).split(",") if o.strip())

# Who may talk to it at all: the tailnet (Tailscale's CGNAT range) and the
# machine itself. Not podman0's 10.88/16 — see the docstring.
CLIENTS = [ipaddress.ip_network(n) for n in os.environ.get(
    "MCPANEL_CLIENTS", "100.64.0.0/10,127.0.0.0/8,::1/128").split(",") if n.strip()]

POLL = 3.0          # unit state + load, while watched
PING_EVERY = 6.0    # the status ping
FILES_EVERY = 20.0  # mods + backups listings
LOG_LINES = 60      # kept per server; the newest 40 are sent
CMD_MAX = 300

with open(SERVERS) as fh:
    CATALOGUE = json.load(fh)
NAMES = sorted(CATALOGUE)
NCPU = os.cpu_count() or 1

_cond = threading.Condition()   # guards everything below; notified on change
_ver = {"n": 0}
_watchers = {"n": 0}
_wake = threading.Event()
_live = {n: {"unit": None, "phase": "off", "since": None, "ping": None, "mem": None,
             "cpu": None, "mods": None, "backups": None, "backing": False,
             "probe": None, "ready_at": 0.0, "crash_at": 0.0} for n in NAMES}
_logs = {n: deque(maxlen=LOG_LINES) for n in NAMES}
_extra = {"publicIp": None, "publicAt": None, "mounted": None, "nightly": False}
_polled = {"at": 0.0}  # monotonic time the poller last finished a round
_ping_host = {}        # name → the address that last answered its ping
_cg = {}        # container id → cgroup dir
_cpu_prev = {}  # name → (usage_usec, monotonic)

ANSI = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]")
READY = re.compile(r"\bDone \([0-9.,]+s\)!")
# A server that cannot load its mods logs this and then exits ZERO — mc-server-runner
# reports "Done" and systemd calls it a clean stop. So the unit alone cannot tell a
# crash from `minecraft stop`, and the log is the only witness. (2026-12-04: Book of
# Dragons' missing library read as "Off" on the dashboard.)
CRASHED = re.compile(r"Failed to start the minecraft server"
                     r"|ModLoadingException"
                     r"|Mod resolution failed"
                     r"|Incompatible mod set"
                     r"|Exception in server tick loop"
                     r"|This crash report has been saved to")
SECTION = re.compile(r"§.")


def bump():
    """Something changed: wake every stream. Caller holds _cond."""
    _ver["n"] += 1
    _cond.notify_all()


_epochs = {}


def mono_to_epoch(usec):
    """systemd's *TimestampMonotonic (CLOCK_MONOTONIC, µs) → epoch seconds.
    Remembered per value: worked out afresh each poll it would wobble by a
    few ms and look like a change every time."""
    if not usec:
        return None
    if usec not in _epochs:
        if len(_epochs) > 64:
            _epochs.clear()
        _epochs[usec] = round(time.time() - (time.monotonic() - usec / 1e6))
    return _epochs[usec]


# ── units ─────────────────────────────────────────────────────────────────────
UNIT_PROPS = ["Id", "ActiveState", "SubState", "Result", "ActiveEnterTimestampMonotonic",
              "InactiveExitTimestampMonotonic", "NRestarts"]


def unit_name(n):
    return "podman-minecraft-%s.service" % n


def show_units(units):
    """`systemctl show` for several units in one go → {unit: {prop: value}}."""
    try:
        out = subprocess.run(["systemctl", "show", "-p", ",".join(UNIT_PROPS), "--", *units],
                             capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.SubprocessError):
        return {}
    res = {}
    for block in out.strip().split("\n\n"):
        props = dict(line.split("=", 1) for line in block.splitlines() if "=" in line)
        if props.get("Id"):
            res[props["Id"]] = props
    return res


def phase_of(a, s, ping_ok, ready, crashed=False):
    if a == "active":
        if ping_ok:
            return "up"
        return "deaf" if ready else "starting"
    if a in ("activating", "reloading"):
        return "restarting" if s == "auto-restart" else "starting"
    if a == "deactivating":
        return "saving" if s in ("stop-post", "final-sigterm", "final-sigkill") else "stopping"
    if a == "failed":
        return "failed"
    return "crashed" if crashed else "off"


# ── the status ping (Server List Ping, Minecraft 1.7+) ────────────────────────
def varint(v):
    v &= 0xFFFFFFFF
    out = bytearray()
    while True:
        b = v & 0x7F
        v >>= 7
        if v:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def read_varint(f):
    n = shift = 0
    for _ in range(5):
        b = f.read(1)
        if not b:
            raise EOFError("closed")
        n |= (b[0] & 0x7F) << shift
        shift += 7
        if not b[0] & 0x80:
            return n
    raise ValueError("varint too long")


def flat(desc):
    """A MOTD (a string, or a chat component with `extra`) → plain text."""
    if isinstance(desc, str):
        return SECTION.sub("", desc)
    if isinstance(desc, dict):
        return SECTION.sub("", (desc.get("text") or "") + "".join(flat(x) for x in desc.get("extra") or []))
    if isinstance(desc, list):
        return "".join(flat(x) for x in desc)
    return ""


def slp(host, port, timeout=2.5):
    """One status ping. → dict, or None if nothing answered like Minecraft."""
    t0 = time.monotonic()
    try:
        with socket.create_connection((host, port), timeout=timeout) as s:
            s.settimeout(timeout)
            addr = host.encode()
            hs = b"\x00" + varint(-1) + varint(len(addr)) + addr + struct.pack(">H", port) + varint(1)
            s.sendall(varint(len(hs)) + hs + varint(1) + b"\x00")
            f = s.makefile("rb")
            read_varint(f)
            if read_varint(f) != 0:
                return None
            n = read_varint(f)
            if n > 4 * 1024 * 1024:
                return None
            raw = f.read(n)
        ms = round((time.monotonic() - t0) * 1000, 1)
        j = json.loads(raw.decode("utf-8", "replace"))
    except (OSError, EOFError, ValueError):
        return None
    pl = j.get("players") or {}
    names = [SECTION.sub("", p["name"]) for p in pl.get("sample") or []
             if isinstance(p, dict) and p.get("name")
             and p.get("id") != "00000000-0000-0000-0000-000000000000"]
    return {
        "ms": ms,
        "online": int(pl.get("online") or 0),
        "max": int(pl.get("max") or 0),
        "players": names[:24],
        "version": str((j.get("version") or {}).get("name") or ""),
        "motd": flat(j.get("description"))[:200],
        "icon": j.get("favicon") if isinstance(j.get("favicon"), str) and len(j["favicon"]) < 40000 else None,
    }


def ping_server(n):
    """A public server listens everywhere, so loopback is enough — unless
    podman's port forward won't take it, hence the tailnet address after it.
    A private one is bound to the tailnet address only."""
    c = CATALOGUE[n]
    hosts = ["127.0.0.1", TAILNET_IP] if c.get("public") else [TAILNET_IP]
    if _ping_host.get(n) in hosts:
        hosts.remove(_ping_host[n])
        hosts.insert(0, _ping_host[n])
    for h in hosts:
        r = slp(h, int(c["port"]))
        if r:
            _ping_host[n] = h
            return r
    return None


# ── load: the container's cgroup ──────────────────────────────────────────────
def read(path):
    try:
        with open(path) as fh:
            return fh.read().strip()
    except OSError:
        return ""


def cgroup_dir(n):
    cid = read(os.path.join(RUN_DIR, "minecraft-%s" % n, "ctr-id"))
    if not cid:
        return None
    if cid in _cg:
        return _cg[cid]
    d = None
    try:
        p = subprocess.run(["podman", "container", "inspect", "-f", "{{.State.CgroupPath}}", cid],
                           capture_output=True, text=True, timeout=10).stdout.strip()
        if p and os.path.isfile(os.path.join(CGROUP_ROOT, p.lstrip("/"), "memory.current")):
            d = os.path.join(CGROUP_ROOT, p.lstrip("/"))
    except (OSError, subprocess.SubprocessError):
        pass
    if d is None:  # the usual places, if podman wouldn't say
        for p in ("machine.slice/libpod-%s.scope" % cid,
                  "system.slice/%s/libpod-payload-%s" % (unit_name(n), cid)):
            if os.path.isfile(os.path.join(CGROUP_ROOT, p, "memory.current")):
                d = os.path.join(CGROUP_ROOT, p)
                break
    if d:
        _cg[cid] = d
    return d


def load(n, running):
    """(mem, cpu) — {used, cap} bytes and % of the whole machine — or Nones."""
    if not running:
        _cpu_prev.pop(n, None)
        return None, None
    d = cgroup_dir(n)
    if not d:
        return None, None
    try:
        used = int(read(os.path.join(d, "memory.current")) or 0)
    except ValueError:
        return None, None
    # Less the page cache it could drop (inactive_file) — the working set, as
    # `podman stats` counts it. A world being read fills the cache up to the
    # cap without the server being anywhere near out of memory.
    for line in read(os.path.join(d, "memory.stat")).splitlines():
        if line.startswith("inactive_file "):
            used = max(0, used - int(line.split()[1]))
    cap = read(os.path.join(d, "memory.max"))
    mem = {"used": used, "cap": int(cap) if cap.isdigit() else None}
    usage = None
    for line in read(os.path.join(d, "cpu.stat")).splitlines():
        if line.startswith("usage_usec "):
            usage = int(line.split()[1])
    cpu = None
    now = time.monotonic()
    if usage is not None:
        prev = _cpu_prev.get(n)
        if prev and now > prev[1] and usage >= prev[0]:
            cpu = round((usage - prev[0]) / ((now - prev[1]) * 1e6) / NCPU * 100, 1)
        _cpu_prev[n] = (usage, now)
    return mem, cpu


# ── files: mods, backups, the public address ──────────────────────────────────
def mods(n):
    d = os.path.join(DATA_ROOT, n, "mods")
    try:
        jars = sorted(({"n": e.name, "s": e.stat().st_size} for e in os.scandir(d)
                       if e.is_file() and e.name.endswith(".jar")), key=lambda j: j["n"].lower())
    except OSError:
        return None
    return {"jars": jars, "size": sum(j["s"] for j in jars)}


def backups(n):
    d = os.path.join(BACKUP_ROOT, n)
    pre = n + "-"
    try:
        files = sorted(((e.name, e.stat()) for e in os.scandir(d)
                        if e.is_file() and e.name.startswith(pre) and e.name.endswith(".tar.zst")),
                       key=lambda x: x[0])
    except OSError:
        return {"count": 0, "total": 0, "list": []}
    return {
        "count": len(files),
        "total": sum(s.st_size for _, s in files),
        "list": [{"f": f, "t": int(s.st_mtime), "s": s.st_size} for f, s in files[-6:]][::-1],
    }


_ip_cache = {"mtime": None}


def public_ip():
    try:
        m = os.path.getmtime(SPEEDTEST)
    except OSError:
        return None, None
    if _ip_cache["mtime"] != m:
        ip, at = None, None
        try:
            with open(SPEEDTEST) as fh:
                raw = json.load(fh)
            ip = (raw.get("interface") or {}).get("externalIp") or None
            at = raw.get("timestamp") or None
        except (OSError, ValueError, AttributeError):
            pass
        _ip_cache.update(mtime=m, ip=ip, at=at)
    return _ip_cache.get("ip"), _ip_cache.get("at")


# ── the poller ────────────────────────────────────────────────────────────────
def poller():
    last_ping = last_files = 0.0
    while True:
        if _watchers["n"] > 0:
            now = time.monotonic()
            do_ping = now - last_ping >= PING_EVERY
            do_files = now - last_files >= FILES_EVERY
            units = show_units([unit_name(n) for n in NAMES]
                               + ["minecraft-backup@%s.service" % n for n in NAMES]
                               + ["minecraft-backup.service"])
            fresh = {}
            for n in NAMES:
                u = units.get(unit_name(n), {})
                b = units.get("minecraft-backup@%s.service" % n, {})
                running = u.get("ActiveState") == "active"
                f = {"unit": {"active": u.get("ActiveState"), "sub": u.get("SubState"),
                              "result": u.get("Result"), "restarts": int(u.get("NRestarts") or 0)},
                     "backing": b.get("ActiveState") in ("activating", "active", "deactivating")}
                if u.get("ActiveState") in ("active", "deactivating"):
                    f["since"] = mono_to_epoch(int(u.get("ActiveEnterTimestampMonotonic") or 0))
                elif u.get("ActiveState") == "activating":
                    f["since"] = mono_to_epoch(int(u.get("InactiveExitTimestampMonotonic") or 0))
                else:
                    f["since"] = None
                # Kept by systemd after the unit stops, unlike `since`: when this run —
                # or, once it is dead, the last one — began. It gates the log's Done and
                # crash lines, so an earlier run's cannot colour this one.
                f["started"] = mono_to_epoch(int(u.get("ActiveEnterTimestampMonotonic") or 0)) or 0
                f["mem"], f["cpu"] = load(n, running)
                if not running:
                    f["ping"] = None
                elif do_ping:
                    f["ping"] = ping_server(n)
                if do_files:
                    f["mods"] = mods(n)
                    f["backups"] = backups(n)
                fresh[n] = f
            nightly = units.get("minecraft-backup.service", {}).get("ActiveState") in ("activating", "active")
            ip, at = public_ip()
            mounted = os.path.ismount(BACKUP_MOUNT)
            with _cond:
                changed = False
                for n, f in fresh.items():
                    cur = _live[n]
                    for k, v in f.items():
                        if cur.get(k) != v:
                            cur[k] = v
                            changed = True
                    started = cur.get("started") or 0
                    ready = bool(cur["ready_at"]) and started - 2 <= cur["ready_at"]
                    crashed = bool(cur["crash_at"]) and started - 2 <= cur["crash_at"]
                    ph = phase_of(f["unit"]["active"], f["unit"]["sub"], bool(cur["ping"]),
                                  ready, crashed)
                    if cur["phase"] != ph:
                        cur["phase"] = ph
                        changed = True
                for k, v in (("publicIp", ip), ("publicAt", at), ("mounted", mounted), ("nightly", nightly)):
                    if _extra[k] != v:
                        _extra[k] = v
                        changed = True
                if changed:
                    bump()
                _polled["at"] = time.monotonic()
                _cond.notify_all()
            if do_ping:
                last_ping = now
            if do_files:
                last_files = now
        _wake.wait(POLL)
        if _wake.is_set():
            _wake.clear()
            last_ping = last_files = 0.0  # a new watcher or a button: everything, now


# ── the logs ──────────────────────────────────────────────────────────────────
def follow(n):
    """One `journalctl -f` for the server, for as long as we run: its unit's
    own lines (the restore, the stop backup), systemd's about it, and the
    game's — matched by container name too, so they are caught whichever
    cgroup podman leaves conmon in."""
    u = unit_name(n)
    while True:
        try:
            p = subprocess.Popen(["journalctl", "-f", "-n", str(LOG_LINES), "-o", "json",
                                  "--output-fields=MESSAGE,PRIORITY",
                                  "_SYSTEMD_UNIT=" + u, "+", "UNIT=" + u, "+",
                                  "CONTAINER_NAME=minecraft-" + n],
                                 stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
            for raw in p.stdout:
                try:
                    e = json.loads(raw)
                except ValueError:
                    continue
                msg = e.get("MESSAGE")
                if isinstance(msg, list):  # journald sends non-UTF-8 as bytes
                    msg = bytes(x for x in msg if isinstance(x, int)).decode("utf-8", "replace")
                if not isinstance(msg, str):
                    continue
                msg = ANSI.sub("", msg).rstrip()
                if not msg:
                    continue
                try:
                    t = int(e.get("__REALTIME_TIMESTAMP", 0)) / 1e6
                    pr = int(e.get("PRIORITY", 6))
                except ValueError:
                    t, pr = time.time(), 6
                with _cond:
                    _logs[n].append([round(t, 1), msg[:400], pr])
                    if READY.search(msg):
                        _live[n]["ready_at"] = t
                    elif CRASHED.search(msg):
                        _live[n]["crash_at"] = t
                    bump()
            p.wait()
        except OSError:
            pass
        time.sleep(5)


# ── the snapshot every page gets ──────────────────────────────────────────────
def snapshot():
    with _cond:
        servers = []
        for n in NAMES:
            c, l = CATALOGUE[n], _live[n]
            s = dict(c)
            s.update(name=n, phase=l["phase"], since=l["since"], unit=l["unit"], ping=l["ping"],
                     mem=l["mem"], cpu=l["cpu"], mods=l["mods"], backups=l["backups"],
                     backing=l["backing"] or _extra["nightly"], probe=l["probe"],
                     log=list(_logs[n])[-40:])
            servers.append(s)
        return {"servers": servers, "publicIp": _extra["publicIp"], "publicAt": _extra["publicAt"],
                "mounted": _extra["mounted"], "cpus": NCPU, "now": round(time.time(), 1)}


# ── actions ───────────────────────────────────────────────────────────────────
def systemctl(*args):
    r = subprocess.run(["systemctl", *args], capture_output=True, text=True, timeout=15)
    return r.returncode == 0, (r.stderr or r.stdout).strip()


def probe(n):
    ip, _ = public_ip()
    if not ip:
        res = {"ok": False, "why": "noip", "at": round(time.time())}
    else:
        r = slp(ip, int(CATALOGUE[n]["port"]), timeout=4)
        res = {"ok": bool(r), "ms": r and r["ms"], "ip": ip, "at": round(time.time())}
    with _cond:
        _live[n]["probe"] = res
        bump()
    return res


def console(n, cmd):
    try:
        r = subprocess.run(["podman", "exec", "minecraft-%s" % n, "rcon-cli", cmd],
                           capture_output=True, text=True, timeout=20)
    except subprocess.TimeoutExpired:
        return False, "no answer in 20 s"
    except OSError as exc:
        return False, str(exc)
    out = ANSI.sub("", SECTION.sub("", (r.stdout or "") + (r.stderr or ""))).strip()
    return r.returncode == 0, out[:4000]


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _allowed(self):
        try:
            a = ipaddress.ip_address(self.client_address[0])
        except ValueError:
            return False
        if a.version == 6 and a.ipv4_mapped:
            a = a.ipv4_mapped
        return any(a in net for net in CLIENTS)

    def _cors(self):
        origin = self.headers.get("Origin")
        if origin and origin in DASH_ORIGINS:
            self.send_header("Access-Control-Allow-Origin", origin)
        self.send_header("Vary", "Origin")

    def _send(self, code, payload):
        body = json.dumps(payload, separators=(",", ":")).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self._cors()
        self.end_headers()
        self.wfile.write(body)

    def _refuse(self):
        self.send_response(403)
        self.send_header("Content-Length", "0")
        self.end_headers()

    def events(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self._cors()
        self.end_headers()

        def send(event, payload):
            self.wfile.write(("event: %s\ndata: %s\n\n" % (event, json.dumps(payload, separators=(",", ":")))).encode())
            self.wfile.flush()

        t0 = time.monotonic()
        with _cond:
            _watchers["n"] += 1
        _wake.set()
        try:
            # Nothing is polled while nobody watches, so let the first round
            # land first: a page should never flash "off" at a running server.
            with _cond:
                _cond.wait_for(lambda: _polled["at"] >= t0, timeout=6)
                seen = _ver["n"]
            send("init", snapshot())
            sent_at = time.monotonic()
            while True:
                with _cond:
                    _cond.wait_for(lambda: _ver["n"] != seen, timeout=15)
                    changed = _ver["n"] != seen
                if not changed:
                    send("ping", {})
                    continue
                # A start can log hundreds of lines a second: one frame a second is plenty.
                gap = 0.9 - (time.monotonic() - sent_at)
                if gap > 0:
                    time.sleep(gap)
                with _cond:
                    seen = _ver["n"]
                send("state", snapshot())
                sent_at = time.monotonic()
        except (BrokenPipeError, ConnectionResetError, OSError):
            pass
        finally:
            with _cond:
                _watchers["n"] -= 1

    def mods_zip(self, n):
        d = os.path.join(DATA_ROOT, n, "mods")
        try:
            jars = sorted(e.name for e in os.scandir(d) if e.is_file() and e.name.endswith(".jar"))
        except OSError:
            jars = []
        if not jars:
            self._send(404, {"error": "no mods yet"})
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/zip")
        self.send_header("Content-Disposition", 'attachment; filename="%s-mods.zip"' % n)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True
        # Jars are zips already: stored, not deflated. Streamed — a pack's
        # mods can run to hundreds of MB.
        with zipfile.ZipFile(self.wfile, "w", zipfile.ZIP_STORED) as z:
            for j in jars:
                z.write(os.path.join(d, j), "mods/" + j)

    def do_GET(self):
        if not self._allowed():
            return self._refuse()
        path = urlsplit(self.path).path.rstrip("/")
        if path == "/events":
            return self.events()
        if path in ("", "/api"):
            return self._send(200, snapshot())
        m = re.fullmatch(r"/mods/([a-z0-9][a-z0-9-]*)\.zip", path)
        if m and m.group(1) in CATALOGUE:
            try:
                return self.mods_zip(m.group(1))
            except (BrokenPipeError, ConnectionResetError, OSError):
                return
        self._send(404, {"error": "not found"})

    def do_POST(self):
        if not self._allowed():
            return self._refuse()
        m = re.fullmatch(r"/(start|stop|restart|backup|probe|cmd)/([a-z0-9][a-z0-9-]*)",
                         urlsplit(self.path).path.rstrip("/"))
        if not m or m.group(2) not in CATALOGUE:
            return self._send(404, {"error": "not found"})
        # See _origins.nix: the header is what forces a CORS preflight.
        if self.headers.get("X-Dash") != "1":
            return self._send(403, {"error": "missing X-Dash header"})
        act, n = m.group(1), m.group(2)
        try:
            length = int(self.headers.get("Content-Length") or 0)
        except ValueError:
            length = 0
        if length > 4096:  # nothing here takes more; don't leave the rest on the wire
            self.close_connection = True
            length = 4096
        body = self.rfile.read(length).decode("utf-8", "replace") if length else ""
        try:
            if act in ("start", "stop", "restart"):
                ok, err = systemctl(act, "--no-block", unit_name(n))
                res = {"ok": ok, "error": err or None}
            elif act == "backup":
                ok, err = systemctl("start", "--no-block", "minecraft-backup@%s.service" % n)
                res = {"ok": ok, "error": err or None}
            elif act == "probe":
                res = probe(n)
            else:
                cmd = " ".join(body.split())[:CMD_MAX].lstrip("/")
                if not cmd:
                    return self._send(400, {"ok": False, "out": "type a command"})
                # Asked of systemd now, not the poller's last look (it only polls while watched).
                if show_units([unit_name(n)]).get(unit_name(n), {}).get("ActiveState") != "active":
                    return self._send(409, {"ok": False, "out": "%s isn't running" % n})
                ok, out = console(n, cmd)
                res = {"ok": ok, "cmd": cmd, "out": out}
        except (OSError, subprocess.SubprocessError) as exc:
            res = {"ok": False, "error": str(exc)}
        _wake.set()
        self._send(200, res)

    def do_OPTIONS(self):
        origin = self.headers.get("Origin")
        allowed = self._allowed() and bool(origin) and origin in DASH_ORIGINS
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
    threading.Thread(target=poller, daemon=True).start()
    for name in NAMES:
        threading.Thread(target=follow, args=(name,), daemon=True).start()
    Server(("0.0.0.0", PORT), Handler).serve_forever()
