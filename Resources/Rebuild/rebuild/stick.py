"""Apollo, the rescue USB: the drive that's plugged in here, the PC that's booted
from one, and putting Apollo on a drive.

Three things for the noctalia panel (jsonmode.py):

  drives()   the USB drives plugged in here, and which of them have Apollo on them
  link()     the PC booted from the stick, watched for as long as its page is open:
             what it is, and how well it answers, once a second
  put()      Apollo onto a drive. The build is deploy.build(), as for any machine:
             as you, no password, nothing written. Only then does apollo-install
             run, which has every check on the drive in it (USB, not the one this
             runs from, no second Apollo, a key that opens the secrets) and asks for
             the word before it erases one. So there is one copy of those checks,
             and the terminal and the panel go through the same ones.

⚠ /dev/sda is whatever is plugged in now. The build takes minutes, and a stick can be
swapped for another drive meanwhile, so a drive is remembered by its serial, size and
name (`id`) and apollo-install refuses one that isn't it any more (--is).
"""
from __future__ import annotations

import asyncio
import json
import os
import re
import time
from collections import deque
from pathlib import Path
from typing import Awaitable, Callable

from . import deploy as D
from . import hosts as H
from . import probe as P
from .runner import PtyRun, plain

ROOT = Path("/mnt/disko-install-root")       # where disko-install has the drive open
GIB = 1024 ** 3
SYSTEM = {"/", "/nix", "/nix/store", "/boot"}
# The stick makes a new host key at every boot (Claude/deploy.md → Things that will bite).
SSH = ["ssh", "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null",
       "-o", "GlobalKnownHostsFile=/dev/null", *P.SSH_QUIET]


def _words(*parts) -> str:
    return " ".join(" ".join(str(p) for p in parts if p).split())


def _tree(d: dict) -> list[dict]:
    """A disk and everything on it, flat."""
    return [d] + [x for c in d.get("children") or [] for x in _tree(c)]


def _lsblk(out: str) -> list[dict]:
    """⚠ lsblk puts a disk's partitions under it only when NAME is among the columns."""
    try:
        return json.loads(out).get("blockdevices") or []
    except (ValueError, AttributeError):
        return []


def _part(parts: list[dict], name: str) -> dict | None:
    """One of an Apollo stick's partitions. `used` is there only while it's mounted."""
    for x in parts:
        if x.get("partlabel") == f"disk-apollo-{name}":
            return {"size": x.get("size") or 0, "used": int(x["fsused"]) if x.get("fsused") else None}
    return None


# ── the drives plugged in here ────────────────────────────────────────────────
def usb_drives(out: str) -> list[dict]:
    """lsblk's JSON → the USB drives in it that could take Apollo."""
    found = []
    for d in _lsblk(out):
        parts = _tree(d)
        mounts = [m for x in parts for m in x.get("mountpoints") or [] if m]
        if d.get("tran") != "usb" or not d.get("size") or SYSTEM & set(mounts):
            continue
        found.append({
            "dev": d["path"], "size": d["size"], "name": _words(d.get("vendor"), d.get("model")) or "USB drive",
            # word for word what apollo-install's identity() prints
            "id": _words(d.get("serial"), d["size"], d.get("vendor"), d.get("model")),
            "apollo": any(x.get("partlabel") == "disk-apollo-nix" for x in parts),
            "holds": [_words(x.get("label") or x.get("partlabel"), f"({x['fstype']})")
                      for x in parts if x.get("fstype")],
            "mounts": mounts,
            # an Apollo stick's two parts: Apollo itself, and the ordinary USB drive
            "system": sum(p["size"] for p in (_part(parts, "ESP"), _part(parts, "nix")) if p),
            "storage": _part(parts, "storage"),
        })
    return found


def usb_speed(dev: str) -> int:
    """How fast the port has it, in Mbit/s (480 is USB 2, 5000 and up USB 3), or 0."""
    p = Path(os.path.realpath(f"/sys/block/{Path(dev).name}"))
    for up in p.parents:
        try:
            return int(float((up / "speed").read_text()))
        except (OSError, ValueError):
            continue
    return 0


def takes(repo_path) -> int:
    """How much of a stick Apollo itself takes, from its layout: the rest is Storage.
    0 when that can't be told. apollo-install reads it the same way."""
    try:
        text = Path(repo_path, "Hosts/Apollo/_disko.nix").read_text()
    except (OSError, TypeError):
        return 0
    return sum(int(n) for n in re.findall(r'^ *size = "(\d+)G";', text, re.M)) * GIB


async def drives(repo_path=None) -> list[dict]:
    rc, out, _ = await P.run(["lsblk", "-Jbo", "NAME,PATH,TRAN,SIZE,VENDOR,MODEL,SERIAL,FSTYPE,FSUSED,LABEL,PARTLABEL,MOUNTPOINTS"],
                             timeout=5)
    found = usb_drives(out) if rc == 0 else []
    own = takes(repo_path)
    for d in found:
        d["speed"] = usb_speed(d["dev"])
        d["leaves"] = max(0, d["size"] - own) if own else None      # what a wipe would make its Storage
        d["takes"] = own
        d["needs"] = own + GIB if own and d["size"] < own + GIB else 0   # set when it's too small
    return found


async def written(repo: H.Repo) -> dict | None:
    """What was last put on a stick from here: {rev, t, drive, dirty}, and the
    commits since ("waiting", None when that can't be told); "used" is how much
    of it Apollo took, read then because it isn't mounted here afterwards."""
    dep = D.load_deployed("Apollo")
    if not dep.get("drive"):
        return None
    return {k: dep.get(k) for k in ("rev", "t", "drive", "dirty", "used")} | {"waiting": await D.commits_since(repo, dep.get("rev", ""))}


# ── the PC booted from it ─────────────────────────────────────────────────────
# Sent to the stick as text, so it works on one that was written before this was.
ASK = r"""
say() { printf '%s\t%s\n' "$1" "$2"; }
dmi() { cat "/sys/class/dmi/id/$1" 2>/dev/null; }
for f in sys_vendor product_name product_version board_vendor board_name chassis_type; do say $f "$(dmi $f)"; done
say cpu "$(sed -n 's/^model name[^:]*: //p' /proc/cpuinfo | head -n 1)"
say threads "$(nproc)"
awk '/^MemTotal/ {t=$2} /^MemAvailable/ {a=$2} END {printf "mem\t%d\nmem_all\t%d\n", (t-a)*1024, t*1024}' /proc/meminfo
say uptime "$(cut -d' ' -f1 /proc/uptime)"
if command -v lspci >/dev/null; then lspci | sed -nE 's/^[^ ]+ (VGA compatible|3D|Display) controller: /gpu\t/p'; fi
for b in /sys/class/power_supply/BAT*; do
  [ -e "$b/capacity" ] && { say battery "$(cat "$b/capacity")"; say charging "$(cat "$b/status")"; break; }
done
for h in /sys/class/hwmon/hwmon*; do
  case "$(cat "$h/name" 2>/dev/null)" in coretemp|k10temp|zenpower) say temp "$(cat "$h/temp1_input" 2>/dev/null)"; break ;; esac
done
dev=$(ip route show default 2>/dev/null | sed -nE 's/.* dev ([^ ]+).*/\1/p' | head -n 1)
if [ -n "$dev" ] && [ -d "/sys/class/net/$dev/wireless" ]; then
  say wifi "$(nmcli -t -f IN-USE,SIGNAL,SSID dev wifi list --rescan no 2>/dev/null | sed -n 's/^\*://p' | head -n 1)"
elif [ -n "$dev" ]; then
  say wired "$(cat "/sys/class/net/$dev/speed" 2>/dev/null)"
fi
[ -d /run/secrets ] && say secrets yes
if [ -d "$HOME/Dots/.git" ]; then say unsaved "$(git -C "$HOME/Dots" status --porcelain 2>/dev/null | wc -l)"; fi
echo @disks
lsblk -Jbo NAME,PATH,TYPE,TRAN,SIZE,VENDOR,MODEL,FSTYPE,LABEL,PARTLABEL,MOUNTPOINTS
"""

_JUNK = re.compile(r"(?i)^$|to be filled|system (manufacturer|product|version)|default string|o\.?e\.?m|"
                   r"not (applicable|specified|available)|^(none|invalid|unknown|0+|1\.0|x\.x)$")
_FIRM = re.compile(r"(?i)[ ,]+(inc|corp|corporation|co|ltd|llc|gmbh|computer|computers|technology|electronics|international)\b\.?")


def pc_name(d: dict) -> str:
    """ "Dell XPS 15 9520": the maker's names, less what no maker filled in."""
    def ok(k: str) -> str:
        v = _words(d.get(k))
        return "" if _JUNK.search(v) else v
    maker, model = ok("sys_vendor"), ok("product_name")
    if maker.lower() == "lenovo" and ok("product_version"):
        model = ok("product_version")                    # its product_name is an order number
    if not model:                                        # one built at home: the board is all there is
        maker, model = ok("board_vendor") or maker, ok("board_name")
    maker = _FIRM.sub("", maker).strip(" ,.")
    maker = {"asustek": "ASUS", "hewlett-packard": "HP", "micro-star": "MSI", "lenovo": "Lenovo"}.get(maker.lower(), maker)
    return model if model.lower().startswith(maker.lower()) else _words(maker, model)


def disk_holds(d: dict) -> str:
    """What is on a disk, in a word or two."""
    parts = _tree(d)
    fs = {(x.get("fstype") or "").lower() for x in parts}
    labels = [x.get("partlabel") or "" for x in parts]
    held = [name for name, yes in (
        ("Windows", bool(fs & {"ntfs", "bitlocker"}) or any("Microsoft" in x for x in labels)),
        ("NixOS", any(x.startswith("disk-main-") for x in labels) or any(x.get("label") == "nixos" for x in parts)),
    ) if yes]
    if not held and fs & {"ext4", "btrfs", "xfs", "f2fs", "crypto_luks", "zfs_member", "bcachefs", "lvm2_member"}:
        held = ["Linux"]
    if not held:
        held = ["files"] if fs - {""} else ["partitions"] if len(parts) > 1 else ["empty"]
    return " and ".join(held)


def parse_pc(out: str) -> dict | None:
    """What ASK printed → what the panel shows."""
    head, mark, disks = out.partition("@disks\n")
    if not mark:
        return None
    d: dict = {}
    for line in head.splitlines():
        k, tab, v = line.partition("\t")
        if tab and v.strip() and k not in d:
            d[k] = v.strip()

    def num(k: str) -> float | None:
        try:
            return float(d[k])
        except (KeyError, ValueError):
            return None
    signal, _, ssid = d.get("wifi", "").partition(":")
    speed, temp = num("wired"), num("temp")
    cpu = re.sub(r"\((R|TM)\)|\bCPU\b|@.*$|\b\d+-Core Processor\b|\bProcessor\b", "", d.get("cpu", ""))
    gpu = re.search(r"\[([^\]]*[a-z][^\]]*)\]", re.sub(r"\[AMD/ATI\]", "", d.get("gpu", "")))
    pc = {
        "name": pc_name(d) or "a PC with no name",
        "laptop": d.get("chassis_type") in ("8", "9", "10", "14", "30", "31", "32") or "battery" in d,
        "cpu": _words(cpu), "threads": num("threads"), "gpu": gpu.group(1) if gpu else re.sub(r" \(rev .*", "", d.get("gpu", "")),
        "mem": num("mem"), "mem_all": num("mem_all"), "uptime": num("uptime"),
        "battery": num("battery"), "charging": d.get("charging", "") in ("Charging", "Full", "Not charging"),
        "temp": round(temp / 1000) if temp else None,
        "net": "wifi" if "wifi" in d else "wired" if "wired" in d else "",
        "ssid": ssid.replace("\\:", ":"), "signal": int(signal) if signal.isdigit() else None,
        "speed": speed if speed and speed > 0 else None,
        "secrets": "secrets" in d, "unsaved": num("unsaved"),
        "disks": [],
    }
    for x in _lsblk(disks):
        parts = _tree(x)
        if x.get("type") != "disk" or not x.get("size") or (x.get("path") or "").startswith(("/dev/zram", "/dev/loop", "/dev/ram")) \
                or any(p.get("partlabel") == "disk-apollo-nix" for p in parts):
            continue
        pc["disks"].append({"dev": x["path"], "size": x["size"], "name": _words("" if (x.get("vendor") or "").strip() == "ATA" or x.get("tran") == "nvme" else x.get("vendor"), x.get("model")),
                            "usb": x.get("tran") == "usb", "holds": disk_holds(x),
                            "open": any(m for p in parts for m in p.get("mountpoints") or [])})
    return pc


async def ask_pc(ip: str) -> dict | None:
    rc, out, _ = await P.run([*SSH, f"rock@{ip}", "bash -s"], timeout=12, stdin=ASK.encode())
    return parse_pc(out) if rc == 0 else None


# ── how well it answers ───────────────────────────────────────────────────────
KEEP = 60           # a minute of it


class Trace:
    """The last minute of pings: ms each, None for one with no answer."""

    def __init__(self):
        self.got: deque[list] = deque(maxlen=KEEP)          # [seq, ms | None]

    def line(self, text: str) -> bool:
        """A line `ping -O` printed; True if it said something."""
        m = re.search(r"icmp_seq=(\d+)", text)
        if not m:
            return False
        seq, t = int(m[1]), re.search(r"time=([\d.]+)", text)
        for g in self.got:
            if g[0] == seq:                                  # "no answer yet", and now there is one
                if t and g[1] is None:
                    g[1] = float(t[1])
                return True
        self.got.append([seq, float(t[1]) if t else None])
        return True

    def lost(self) -> None:
        """A second in which there was nothing to ping."""
        self.got.append([-1, None])

    def as_dict(self) -> dict:
        ms = [g[1] for g in self.got]
        there = [m for m in ms if m is not None]
        lost, of = len(ms) - len(there), len(ms)
        avg = sum(there) / len(there) if there else None
        # how much one answer differs from the next, on average: what makes a shell feel jerky
        jitter = sum(abs(a - b) for a, b in zip(there, there[1:])) / (len(there) - 1) if len(there) > 1 else 0.0
        if of < 5:
            word, tone = ("Listening", "dim") if there or not of else ("No answer yet", "warn")
        elif not any(m is not None for m in ms[-4:]):
            word, tone = "Not answering", "bad"
        elif lost >= max(2, of * 0.05):
            word, tone = "Dropping out", "bad" if lost > of * 0.2 else "warn"
        elif jitter > max(20.0, avg * 0.6):
            word, tone = "Uneven", "warn"
        elif avg > 150:
            word, tone = "Slow, but steady", "warn"
        else:
            word, tone = "Steady", "good"
        r = lambda v: None if v is None else round(v, 1)
        return {"word": word, "tone": tone, "now": r(ms[-1]) if ms else None, "avg": r(avg), "worst": r(max(there, default=None)),
                "lost": lost, "of": of, "trace": [-1 if m is None else round(m, 1) for m in ms]}


async def link(emit: Callable, wanted: Callable[[], bool]) -> None:
    """Watch the booted stick while wanted(): a "link" event a second, a "pc" one
    every ten. Goes on through a drop, and finds it again if it comes back as a new
    node (its name on the tailnet is new at every boot)."""
    trace, peer, pinging, asking = Trace(), P.Peer(), None, None
    heard = looked = asked = 0.0

    async def listen(proc) -> None:
        nonlocal heard
        async for raw in proc.stdout:
            if trace.line(raw.decode(errors="replace")):
                heard = time.monotonic()

    async def tell(ip: str) -> None:
        pc = await ask_pc(ip)
        if pc:
            emit("pc", pc=pc)

    def hang_up() -> None:
        nonlocal pinging
        if pinging:
            pinging[1].cancel()
            if pinging[0].returncode is None:
                pinging[0].kill()
            pinging = None

    try:
        while wanted():
            now = time.monotonic()
            if now - looked >= 5 or not looked:
                looked, was = now, peer.ip
                peer = (await P.tailnet()).peer("apollo")
                if peer.ip != was:
                    hang_up()
                    asked = 0.0
            if peer.state == "online" and (not pinging or pinging[0].returncode is not None):
                hang_up()
                proc = await asyncio.create_subprocess_exec("ping", "-n", "-O", "-i", "1", peer.ip, stdin=asyncio.subprocess.DEVNULL,
                                                            stdout=asyncio.subprocess.PIPE, stderr=asyncio.subprocess.DEVNULL)
                pinging, heard = (proc, asyncio.ensure_future(listen(proc))), now
            if peer.state != "online":
                hang_up()
            if now - heard > 2.5:                            # gone, or ping has nothing to say
                trace.lost()
            if peer.state == "online" and now - asked >= 10 and (not asking or asking.done()):
                asked, asking = now, asyncio.ensure_future(tell(peer.ip))
            emit("link", online=peer.state == "online", ip=peer.ip, path=peer.path, **trace.as_dict())
            await asyncio.sleep(1)
    finally:
        hang_up()
        if asking:
            asking.cancel()


# ── putting Apollo on a drive ─────────────────────────────────────────────────
class Write:
    """How far the writing is: what disko-install and nixos-install say as they go,
    and what the drive has on it by now."""

    def __init__(self, dev: str, wipe: bool, sizes: dict[str, int]):
        self.dev, self.wipe, self.sizes = dev, wipe, sizes
        self.step, self.t0 = "", time.monotonic()
        self.total = self.start = self.done = 0
        self.rate = 0.0
        self.seen: deque[tuple[float, int]] = deque(maxlen=20)
        self.left0 = 0
        self.used = 0                                        # of the whole /nix, versions it keeps included
        self.untouched = False                               # it stopped before it began on the drive

    def measure(self) -> None:
        nix = ROOT / "nix"
        if self.step not in ("open", "copy", "start") or not os.path.ismount(nix):
            return
        st = os.statvfs(nix)
        used = self.used = (st.f_blocks - st.f_bfree) * st.f_frsize
        if self.step == "start":
            return
        if not self.total:                                   # just opened: what of it is there already?
            new = self.sizes if self.wipe else {p: n for p, n in self.sizes.items() if not os.path.exists(f"{ROOT}{p}")}
            self.start = 0 if self.wipe else used            # an erased one is all new, however late this looks
            self.total = max(1, sum(new.values()))
        self.done = min(max(self.done, used - self.start), self.total)
        self.seen.append((time.monotonic(), used))
        (t1, a), (t2, b) = self.seen[0], self.seen[-1]
        self.rate = max(0.0, (b - a) / (t2 - t1)) if t2 - t1 > 2 else 0.0

    def as_dict(self) -> dict:
        self.measure()
        d = dict(kind="stick", phase=self.step, elapsed=round(time.monotonic() - self.t0, 1), wipe=self.wipe)
        if self.step == "copy" and self.total:
            d.update(frac=round(min(self.done / self.total, 0.99), 4), bytes=[self.done, self.total], rate=round(self.rate))
            if self.rate > 1e5:
                d["left"] = round((self.total - self.done) / self.rate)
        elif self.step == "finish":
            n = unwritten()                                  # the copy is in memory first: this is what the drive hasn't got
            self.left0 = max(self.left0, n)
            d.update(unwritten=n, frac=round(1 - n / self.left0, 4) if self.left0 else 0.99)
        return d


def unwritten() -> int:
    """Bytes that are still only in memory, for any disk."""
    try:
        return sum(int(m) for m in re.findall(r"^(?:Dirty|Writeback): +(\d+) kB", Path("/proc/meminfo").read_text(), re.M)) * 1024
    except OSError:
        return 0


async def closure(path: str) -> dict[str, int]:
    """Every store path of a system → its size."""
    rc, out, _ = await P.run(["nix", "path-info", "-rs", path], timeout=60)
    rows = [l.split() for l in out.splitlines()] if rc == 0 else []
    return {r[0]: int(r[1]) for r in rows if len(r) == 2 and r[1].isdigit()}


# what disko-install and nixos-install print → the step that has begun
_SAYS = [(re.compile(r"^Copying store paths"), "copy"),
         (re.compile(r"^installing the boot loader"), "start"),
         (re.compile(r"^installation finished"), "finish")]
_BAR = re.compile(r"^\[#*>?-*\]$|\| +\d+% \|")  # the copying's own progress bar, a line at a time
_DISKO = re.compile(r"^\++ ")                 # disko's script shows every command it runs: it has begun
_LISTS = re.compile(r"^\++ lsblk\b")
# disko-install works its own copy of the system out first, and builds the little that
# differs: a minute in which it says nothing and the drive is as it was.
_UNTOUCHED = re.compile(r"^Failed to (build NixOS configuration|resolve flake metadata)")
STEPS = ("look", "ready", "erase", "open", "copy", "start", "finish")


async def put(sink, drive: dict, wipe: bool, k: D.Kept, ask: Callable[..., Awaitable["str | None"]]) -> tuple[bool, Write, str]:
    """Run apollo-install on DRIVE, with the system already built. Returns whether it
    went well, how far it got, and what stopped it."""
    w = Write(drive["dev"], wipe, await closure(k.path))
    found: list[list[str]] = []
    why = ""
    listing = False                                          # disko lists every disk in the PC on its way

    def step(name: str) -> None:
        if w.step == name or (w.step and STEPS.index(name) < STEPS.index(w.step)):
            return                                           # nix copies a path or two later on as well
        if w.step:
            sink.step(w.step, "done")
        w.step = name
        sink.step(name, "running")

    def line(text: str) -> None:
        nonlocal why, listing
        t = plain(text).strip()
        if t.startswith("::step "):
            step(t[7:])
            if t[7:] == "ready":
                sink.cancellable = False                     # half a system on it from here on: never stop
            return
        if t.startswith("::found "):
            found.append(t[8:].split("|", 1))
            return
        if t.startswith(("❌", "aborted")):
            why = t.lstrip("❌ ").split(". ")[0].rstrip(".")
        if not sink.cancellable:
            if _UNTOUCHED.search(t):
                w.untouched = True
            if w.step == "ready" and _DISKO.search(t):
                step("erase" if wipe else "open")
            # An update copies with nix alone, which also says this about what it fetches for `ready`.
            if w.step == "open" and t.startswith("copying path '"):
                step("copy")
            for rx, name in _SAYS:
                if rx.search(t):
                    step(name)
        if _DISKO.search(t):
            listing = bool(_LISTS.search(t))
        elif listing:
            return
        if not (_BAR.search(t) or _DISKO.search(t) or "\b" in t):
            sink.line(re.sub(r"^(copying) path '/nix/store/[^-]+-(.*?)'.*", r"\1 \2", t).rstrip("."))

    async def answer(kind: str, prompt: str) -> str | None:
        if kind == "word":
            return await ask("word", prompt, word="apollo", drive=drive, found=found, danger=True)
        return await sink.ask(kind, prompt)

    cmd = ["apollo-install", *(["--wipe"] if wipe else ["--update"]), "--is", drive["id"], drive["dev"]]
    run = PtyRun(cmd, on_line=line, on_partial=sink.partial, ask=answer, env={**os.environ, "APOLLO_STEPS": "1"})
    sink.write = w
    try:
        rc = await run.run()
    finally:
        sink.cancellable = True
        sink.write = None
    if rc == 0:
        w.done = w.total                                     # the last look at it was before its end
    if w.step:
        sink.step(w.step, "done" if rc == 0 else "failed")
    if rc != 0 and run.cancelled:
        why = "cancelled"
    return rc == 0, w, why


def remember(k: D.Kept, drive: dict, used: int) -> None:
    """What is on the stick now, for its page; and the build isn't waiting any more."""
    D._save_deployed(k, "stick", drive=drive["id"], used=used)
    D.discard(k.host)


def forget(drive: dict) -> None:
    """An erased drive that wasn't finished: what was on it isn't any more."""
    meta = D._deployed_meta("Apollo")
    try:
        if json.loads(meta.read_text()).get("drive") == drive["id"]:
            meta.unlink()
    except (OSError, ValueError):
        pass
