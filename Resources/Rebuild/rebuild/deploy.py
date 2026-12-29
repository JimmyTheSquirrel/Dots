"""Deploying a machine: build it here, review what would change, then switch
it or set it for the next boot. The one pipeline both front ends drive — the
terminal app (app.py) and the noctalia panel (through jsonmode.py) — each
handing it a Sink that is told what is happening and asked for passwords.

  build     nix build <flake>#nixosConfigurations.<user>-<Host>…toplevel
              --out-link ~/.local/state/system-rebuild/kept/<Host>
  review    dix <what it runs> <the build>, parsed into rows
  activate  nixos-rebuild <switch|boot> --no-reexec --store-path <the build>
              [-p <profile>] [--target-host user@host --sudo|--ask-sudo-password]

⭐ The out-link is a GC root, so a finished build is KEPT until it is
activated or thrown away. That is what makes the review a real stop: "Not
now" loses nothing, and the review can be opened again later — from either
front end — without building again. A switch or boot drops it (the new
generation roots the system from then on); a failed activation keeps it, so
a retry is one keypress.

Nothing here asks for a password until you have chosen Switch or Next boot
at the review: the build runs as you, and sudo only appears in activate().

When a deploy works, the commit it was built from is written to
deployed/<Host>.json. That is how both front ends can list the commits since.
Whether a machine NEEDS a rebuild is another question, and commits can't answer
it: see "would a rebuild change it?" below.
"""
from __future__ import annotations

import asyncio
import hashlib
import json
import os
import re
import time
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import TYPE_CHECKING, Callable, Protocol

from . import history as HIST
from . import hosts as H
from . import probe as P
from .runner import PtyRun, plain

if TYPE_CHECKING:                     # nixmon pulls in Textual: only a build needs it
    from .nixmon import NixLog


# Tests point this at a fake root: SYSTEM_REBUILD_ROOT=/tmp/x reads
# /tmp/x/run/current-system and /tmp/x/nix/var/nix/profiles/… instead.
ROOT = os.environ.get("SYSTEM_REBUILD_ROOT", "")


def profile(h: H.Host) -> str:
    return ROOT + str(H.profile_link(h.profile or "system"))


# ── where things are kept ─────────────────────────────────────────────────────
def state_dir() -> Path:
    return HIST.path().parent


def kept_link(host: str) -> Path:
    return state_dir() / "kept" / host


def _kept_meta(host: str) -> Path:
    return state_dir() / "kept" / f"{host}.json"


def _deployed_meta(host: str) -> Path:
    return state_dir() / "deployed" / f"{host}.json"


def _target_meta(host: str) -> Path:
    return state_dir() / "target" / f"{host}.json"


def _load(p: Path) -> dict:
    try:
        d = json.loads(p.read_text())
        return d if isinstance(d, dict) else {}
    except (OSError, ValueError):
        return {}


@dataclass
class Kept:
    """A finished build waiting at its review."""
    host: str
    key: str
    path: str                 # the system's store path
    t: float                  # when it finished (epoch)
    rev: str = ""             # the commit it was built from ("" without a checkout)
    subject: str = ""
    dirty: int = 0            # files that were uncommitted when it was built
    took: float = 0.0         # seconds the build took
    built: int = 0            # derivations built
    fetched: int = 0          # paths fetched
    fetched_bytes: int = 0


def load_kept(host: str) -> Kept | None:
    """HOST's kept build, if there is one and its GC root still points at it."""
    try:
        d = json.loads(_kept_meta(host).read_text())
        k = Kept(**{f: d[f] for f in Kept.__dataclass_fields__ if f in d})
    except (OSError, ValueError, TypeError):
        return None
    try:
        if os.path.realpath(kept_link(host)) != k.path or not os.path.exists(k.path):
            return None
    except OSError:
        return None
    return k


def save_kept(k: Kept) -> None:
    p = _kept_meta(k.host)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps(asdict(k)))


def discard(host: str) -> None:
    """Forget HOST's kept build (its store paths go at the next GC)."""
    for p in (kept_link(host), _kept_meta(host)):
        try:
            p.unlink()
        except FileNotFoundError:
            pass


def load_deployed(host: str) -> dict:
    return _load(_deployed_meta(host))


def _save_deployed(k: Kept, action: str, **more) -> None:
    p = _deployed_meta(k.host)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(json.dumps({"rev": k.rev, "dirty": k.dirty, "path": k.path, "action": action, "t": time.time(), **more}))


# ── the repo ──────────────────────────────────────────────────────────────────
async def repo_head(repo: H.Repo) -> tuple[str, str, int]:
    """(short commit, subject, uncommitted files) of the checkout; ("", "", 0) without one."""
    if not repo.path:
        return "", "", 0
    (rc, out, _), (rs, st, _) = await asyncio.gather(
        P.run(["git", "log", "-1", "--format=%h%x1f%s"], cwd=repo.path),
        P.run(["git", "status", "--porcelain"], cwd=repo.path))
    head, _, subject = out.strip().partition("\x1f") if rc == 0 else ("", "", "")
    dirty = len([l for l in st.splitlines() if l.strip()]) if rs == 0 else 0
    return head, subject, dirty


async def commits_since(repo: H.Repo, rev: str, limit: int = 30) -> list[tuple[str, str]] | None:
    """[(short hash, subject)] on HEAD that REV doesn't have, newest first;
    None when that can't be told (no checkout, or a commit this clone lacks)."""
    if not repo.path or not rev:
        return None
    rc, out, _ = await P.run(["git", "log", f"-{limit}", "--format=%h%x1f%s", f"{rev}..HEAD"], cwd=repo.path)
    if rc != 0:
        return None
    return [tuple(l.split("\x1f", 1)) for l in out.splitlines() if "\x1f" in l]   # type: ignore[misc]


# ── a machine, right now ──────────────────────────────────────────────────────
@dataclass
class State:
    """What a machine runs, in one look (one ssh for a remote one)."""
    ok: bool = False
    generation: int | None = None
    gen_time: float | None = None
    current: str = ""          # /run/current-system's store path
    uptime: float = 0.0
    kernel: str = ""           # uname -r
    kernel_stale: bool = False # booted kernel ≠ the current system's: a reboot is due
    failed: int = 0            # units in the failed state
    os: str = ""
    gens: int = 0              # generations kept (what a clean-up would delete, but one)
    booted_kernel: str = ""    # the kernel it booted, as a store path (…-linux-6.18.44/bzImage)
    current_kernel: str = ""   # the current system's kernel, likewise
    boots: str = ""            # the system its next boot starts: its profile's newest
    disk: int = 0              # free bytes where /nix/store is
    mem: int = 0               # memory in use and fitted, bytes
    mem_all: int = 0

    @property
    def next_boot(self) -> bool:
        """Set to boot something other than what it runs (Next boot, or Boot into)."""
        return bool(self.current and self.boots and self.boots != self.current)


_LOOK = ("p={profile}; echo \"gen=$(readlink $p)\"; echo \"gent=$(stat -c %Y \"$(dirname $p)/$(readlink $p)\" 2>/dev/null)\";"
         " echo \"cur=$(readlink -f {root}/run/current-system)\"; echo \"nxt=$(readlink -f $p)\"; echo \"up=$(cut -d' ' -f1 /proc/uptime)\";"
         " echo \"bk=$(readlink -f {root}/run/booted-system/kernel)\"; echo \"ck=$(readlink -f {root}/run/current-system/kernel)\";"
         " echo \"failed=$(systemctl --failed --no-legend --plain --no-pager 2>/dev/null | grep -c .)\";"
         " echo \"kv=$(uname -r)\"; echo \"gens=$(ls -1d $p-*-link 2>/dev/null | wc -l)\";"
         " echo \"disk=$(df -B1 --output=avail /nix/store 2>/dev/null | tail -n 1)\";"
         " while read -r k v _; do case $k in MemTotal:) echo \"mt=$v\";; MemAvailable:) echo \"ma=$v\";; esac;"
         " done < /proc/meminfo;"
         " . /etc/os-release 2>/dev/null; echo \"os=$VERSION_ID\"")


def is_here(h: H.Host) -> bool:
    return H.THIS is not None and h.name == H.THIS.name


async def look(h: H.Host) -> State:
    """Generation, what runs, uptime, kernel, failed units — here, or over ssh
    in batch mode (a machine that would ask for anything just says no)."""
    cmd = _LOOK.format(profile=profile(h), root=ROOT)
    if is_here(h):
        rc, out, _ = await P.run(["sh", "-c", cmd], timeout=5)
    elif h.ssh:
        rc, out, _ = await P.run(["ssh", *P.SSH_QUIET, h.target, cmd], timeout=9)
    else:
        return State()
    kv = dict(l.split("=", 1) for l in out.splitlines() if "=" in l)
    if rc != 0 or not kv.get("cur"):
        return State()
    gen = kv.get("gen", "").removesuffix("-link").rsplit("-", 1)[-1]

    def num(k: str) -> float:
        try:
            return float(kv.get(k) or 0)
        except ValueError:
            return 0.0

    return State(True, int(gen) if gen.isdigit() else None, num("gent") or None, kv["cur"], num("up"),
                 kv.get("kv", ""), bool(kv.get("bk")) and kv.get("bk") != kv.get("ck"), int(num("failed")),
                 kv.get("os", ""), int(num("gens")), kv.get("bk", ""), kv.get("ck", ""), kv.get("nxt", ""),
                 int(num("disk")), int(num("mt") - num("ma")) * 1024, int(num("mt")) * 1024)


@dataclass
class Generation:
    number: int
    t: float
    kernel: str
    current: bool = False


async def generations(h: H.Host) -> list[Generation]:
    """HOST's generations, newest first."""
    prof = Path(profile(h))
    cmd = (f"cd {prof.parent} && for l in {prof.name}-*-link; do printf '%s|%s|%s\\n' \"$l\" "
           f"\"$(stat -c %Y \"$l\")\" \"$(readlink -f \"$l/kernel\")\"; done; echo \"now=$(readlink {prof.name})\"")
    if is_here(h):
        rc, out, _ = await P.run(["sh", "-c", cmd], timeout=8)
    else:
        rc, out, _ = await P.run(["ssh", *P.SSH_QUIET, h.target, cmd], timeout=12)
    if rc != 0:
        return []
    now = ""
    gens: list[Generation] = []
    for line in out.splitlines():
        if line.startswith("now="):
            now = line[4:].strip()
            continue
        name, _, rest = line.partition("|")
        t, _, kernel = rest.partition("|")
        n = name.removesuffix("-link").rsplit("-", 1)[-1]
        if not n.isdigit():
            continue
        m = re.search(r"-linux-([0-9][^/]*)/", kernel)
        gens.append(Generation(int(n), float(t or 0), m.group(1) if m else ""))
    for g in gens:
        g.current = now == f"{prof.name}-{g.number}-link"
    return sorted(gens, key=lambda g: -g.number)


# ── what the front ends implement ─────────────────────────────────────────────
class Sink(Protocol):
    """How the pipeline talks to whoever is showing it."""
    nixlog: NixLog | None      # set while the build runs: everything the build view needs
    cancellable: bool          # False while activating: nothing may stop it halfway

    def step(self, name: str, state: str, what: str = "") -> None: ...
    def line(self, text: str) -> None: ...                       # one line of a command's output
    def partial(self, text: str) -> None: ...                    # the line being written
    def note(self, kind: str, text: str) -> None: ...            # ok · warn · info · bad
    async def ask(self, kind: str, prompt: str) -> str | None: ...   # a pty prompt: password / yesno


# ── would a rebuild change it? ────────────────────────────────────────────────
# Counting commits can't say: most of them are notes, or meant for another
# machine. So it's worked out for real. Nix evaluates the machine from the
# checkout as it is, uncommitted changes and all, and names the exact system a
# build would make. When that is the one it runs, there's nothing to do.
#
# It builds nothing and, with --read-only, writes nothing to the store. It does
# take ten seconds or so a machine, so it runs behind the screen, every machine at
# once, and the answer is kept in target/<Host>.json until the checkout moves.
# A build writes it too: it knows the system already.
#
# ⚠ nice 5, not 19: with a build on every core, 19 gets next to nothing and never
# finishes inside the limit. 5 takes three times as long and gets there.
EVAL_LIMIT = 240.0            # seconds: after an input update Nix downloads the new ones first
EVAL_RETRY = 1800.0           # …before a checkout that wouldn't evaluate is tried again
EVAL_SOON = 300.0             # …and one that only ran out of time (a busy machine, a cold disk)


def system_attr(repo: H.Repo, h: H.Host) -> str:
    return f"{repo.flake}#nixosConfigurations.{h.key}.config.system.build.toplevel"


async def tree_key(repo: H.Repo) -> str:
    """What the checkout holds right now: its commit, and a hash of whatever
    isn't committed. The same key makes the same systems. "" without a checkout."""
    if not repo.path:
        return ""
    (rh, head, _), (rd, diff, _) = await asyncio.gather(
        P.run(["git", "rev-parse", "HEAD"], cwd=repo.path),
        P.run(["git", "diff", "--binary", "--no-ext-diff", "--no-textconv", "HEAD"], cwd=repo.path))
    if rh != 0 or rd != 0:
        return ""
    return head.strip() + (f"+{hashlib.sha256(diff.encode()).hexdigest()[:16]}" if diff else "")


def repo_ref(repo: H.Repo) -> str:
    """The commit the checkout is on, read straight from .git: cheap enough to ask
    every two seconds, so a pull or a commit is looked at as it happens. "" when
    it can't be read, and then the regular look is what notices. The panel's
    service.luau does the same (repoRef): keep them in step."""
    if not repo.path:
        return ""
    git = repo.path / ".git"
    try:
        head = (git / "HEAD").read_text().strip()
        return (git / head[5:]).read_text().strip() if head.startswith("ref: ") else head
    except (OSError, ValueError):
        return ""


def save_target(host: str, key: str, path: str = "", why: str = "", again: float = 0.0) -> None:
    """HOST comes out as PATH; or it couldn't be told, WHY, and it's worth trying AGAIN in so many seconds."""
    p = _target_meta(host)
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_name(f"{p.name}.{os.getpid()}")      # the panel and the terminal may both be writing
    tmp.write_text(json.dumps({"key": key, "path": path, "why": why, "again": time.time() + again}))
    tmp.replace(p)


@dataclass
class Verdict:
    """What a machine needs, in the one word both front ends show:
      rebuild    building it now would change it
      reboot     it has been built and set, and a reboot is all that's left
      fine       building it now would change nothing
      checking   nobody has worked it out yet: check() does
      unsure     it couldn't be worked out, and `why` says why
      ""         nobody could look at it (offline), or there's no checkout"""
    needs: str = ""
    why: str = ""


def verdict(h: H.Host, st: State, key: str) -> Verdict:
    """What's known already. Quick: it evaluates nothing."""
    if not st.current:
        return Verdict()
    done = "reboot" if st.next_boot or st.kernel_stale else "fine"
    if not key:
        return Verdict("reboot" if done == "reboot" else "")
    t = _load(_target_meta(h.name))
    if t.get("key") != key:
        return Verdict("checking")
    if not t.get("path"):
        if time.time() > t.get("again", 0):
            return Verdict("checking")
        return Verdict("unsure", t.get("why") or "It couldn't be worked out.")
    return Verdict(done if t["path"] in (st.current, st.boots) else "rebuild")


async def check(repo: H.Repo, h: H.Host) -> None:
    """Work out which system the checkout makes for H, and write it down."""
    key = await tree_key(repo)
    if not key:
        return
    rc, out, err = await P.run(["nice", "-n", "5", "nix", "eval", "--raw", "--read-only", "--no-eval-cache",
                                system_attr(repo, h)], timeout=EVAL_LIMIT, cwd=repo.path)
    if await tree_key(repo) != key:
        return                    # it moved meanwhile, so this is about neither the old tree nor the new
    path = out.strip()
    if rc == 0 and path.startswith("/nix/store/"):
        save_target(h.name, key, path)
    elif rc == 124:
        save_target(h.name, key, why="It took too long, so it's tried again in a few minutes.", again=EVAL_SOON)
    else:
        save_target(h.name, key, why=_why(err, str(repo.path)), again=EVAL_RETRY)


def _why(err: str, repo: str) -> str:
    """Nix's own reason in a line: its last "error:", and where in the repo."""
    lines = [l.strip() for l in plain(err).splitlines()]
    at = [i for i, l in enumerate(lines) if re.match(r"error: \S", l)]
    if not at:
        return next((l for l in reversed(lines) if l), "nix eval failed")
    why = lines[at[-1]].removeprefix("error: ")
    why = why[:1].upper() + why[1:]
    for l in lines[at[-1] + 1:]:
        m = re.match(r"at (.+?):(\d+):\d+:$", l)
        if m:
            return f"{why} ({m.group(1).split('»/')[-1].removeprefix(repo + '/')}, line {m.group(2)})"
    return why


# ── build ─────────────────────────────────────────────────────────────────────
@dataclass
class BuildResult:
    ok: bool
    kept: Kept | None = None
    errors: list[str] = field(default_factory=list)   # what nix said, the first failure first
    broke: str = ""                                    # the package that didn't build, if it was one
    log_tail: list[str] = field(default_factory=list)  # its last lines


async def build(sink: Sink, repo: H.Repo, h: H.Host) -> BuildResult:
    """Build H's system here and keep it for the review. Runs as you: no
    password, and nothing changes on any machine."""
    from .nixmon import NixLog, nix_build
    link = kept_link(h.name)
    link.parent.mkdir(parents=True, exist_ok=True)
    (head, subject, dirty), key = await asyncio.gather(repo_head(repo), tree_key(repo))
    log = NixLog()
    sink.nixlog = log
    sink.step("build", "running")
    t0 = time.monotonic()
    rc, out = await nix_build(["nix", "build", system_attr(repo, h), "--out-link", str(link), "--print-out-paths"], log)
    if rc != 0:
        sink.step("build", "failed")
        fb = log.failed_build()
        return BuildResult(False, errors=[_strip(e) for e in log.root_errors()], broke=fb.name if fb else "",
                           log_tail=log.failed_log(12))
    built = (out[-1].strip() if out else "") or os.path.realpath(link)
    sink.step("build", "done")
    k = Kept(h.name, h.key, built, time.time(), head, subject, dirty, time.monotonic() - t0,
             log.builds_done, log.transfers_done, log.bytes_done)
    save_kept(k)
    if key:
        save_target(h.name, key, built)       # which also answers whether it needs a rebuild
    return BuildResult(True, k)


def _strip(s: str) -> str:
    return plain(s).strip()


# ── review ────────────────────────────────────────────────────────────────────
@dataclass
class Row:
    kind: str                 # U upgraded · D downgraded · A added · R removed · C changed
    name: str
    old: str = ""
    new: str = ""
    note: str = ""


@dataclass
class Risk:
    """One reason Next boot is safer than switching live."""
    what: str                 # "Kernel 6.18.44 → 6.18.45"
    why: str                  # what a switch now would leave half done


@dataclass
class Review:
    host: str
    kept: Kept
    current: str = ""         # what it runs ("" if that couldn't be read)
    same: bool = False        # the build IS what it runs
    readable: bool = True     # dix could compare them
    rows: list[Row] = field(default_factory=list)
    counts: dict[str, int] = field(default_factory=dict)
    size_old: str = ""        # dix's own SIZE line, as it prints it
    size_new: str = ""
    size_diff: str = ""
    kernel: tuple[str, str] | None = None     # (running, built) when the kernel changes
    generation: int | None = None             # the generation it runs
    commits: list[tuple[str, str]] | None = None   # what's in the build that the machine doesn't run
    note: str = ""            # why there's no diff, when there isn't one
    risks: list[Risk] = field(default_factory=list)   # non-empty: Next boot is safer this time
    config: list[str] = field(default_factory=list)   # rebuilt, but no version moved — see rebuilt()

    def as_dict(self) -> dict:
        """For the panel. After an input update everything is rebuilt, thousands
        of things: it gets how many, and the first few hundred by name."""
        d = asdict(self)
        d["rows"] = [asdict(r) for r in self.rows]
        d["config"], d["config_n"] = self.config[:300], len(self.config)
        return d


_DIX_ROW = re.compile(r"^\s*\[([A-Z])[^\]]*\]\s+(\S+)\s*(.*)$")


def parse_dix(text: str) -> tuple[list[Row], dict[str, str]]:
    """dix's text → rows, plus {"old", "new", "diff"} from its SIZE/DIFF lines.

    dix prints sections (ADDED, REMOVED, CHANGED…) of rows like
        [U.] linux        6.12.58 -> 6.12.61
        [A.] python3.13-pillow  12.0.0
    then  SIZE: 6.41 GiB -> 6.45 GiB  and  DIFF: 38 MiB."""
    rows: list[Row] = []
    size: dict[str, str] = {}
    for raw in text.splitlines():
        line = plain(raw).rstrip()
        if line.startswith("SIZE:"):
            old, _, new = line[5:].partition("->")
            size["old"], size["new"] = old.strip(), new.strip()
            continue
        if line.startswith("DIFF:"):
            size["diff"] = line[5:].strip()
            continue
        m = _DIX_ROW.match(line)
        if not m:
            continue
        kind, name, rest = m.group(1), m.group(2), m.group(3).strip()
        old = new = ""
        if "->" in rest:
            old, _, new = (s.strip() for s in rest.partition("->"))
        elif kind == "R":
            old = rest
        else:
            new = rest
        if kind not in "UDAR":
            kind = "C"
        if kind in "UD" and old == new:
            kind = "C"
        rows.append(Row(kind, name, old, new))
    order = {"U": 0, "D": 1, "A": 2, "R": 3, "C": 4}
    rows.sort(key=lambda r: (order.get(r.kind, 5), r.name != "linux", r.name.lower()))
    return rows, size


# ── when Next boot is safer ──────────────────────────────────────────────────
# A switch changes the system under programs that are already running. They
# keep what they started with, whatever starts afterwards gets the new
# versions, and the kernel doesn't change at all until a restart. Most updates
# don't mind that. These leave a running desktop half old and half new in a way
# that can misbehave until it restarts, so the review says Next boot is safer
# this time and makes it the default; Switch now stays one key away.
#
# Matched on dix's names (everything before the first "-<digit>"), for an
# upgrade, a downgrade or both. Not on the list, on purpose: dbus (a switch
# only reloads it), firmware (it's read at boot), and ordinary libraries — a
# Nix program carries its own, so only what's reached through a shared path
# (/run/opengl-driver, /etc/pam.d, the PATH) can mix.
_LIVE: dict[str, tuple[str, str]] = {
    "mesa": ("Graphics driver (mesa)",
             "Windows that are already open keep the old driver while new ones load the new, until you log out."),
    "nvidia-x11": ("NVIDIA driver",
                   "Its kernel half only changes at a restart, and until then programs that start can't use the GPU."),
    "glibc": ("C library (glibc)",
              "Programs that are already running keep the old one while whatever they start or load gets the new, "
              "the lock screen's password check included."),
    "linux-pam": ("Login modules (linux-pam)",
                  "The running lock screen loads the new modules into an old program and may not take your password."),
    "systemd": ("systemd",
                "It restarts underneath the session, while logins and your session keep the old one until a restart."),
    "niri": ("niri",
             "The niri you're in keeps running the old version until you log out, while niri msg and everything "
             "else that talks to it is the new one."),
    "hyprland": ("Hyprland",
                 "The Hyprland you're in keeps running the old version until you log out, while hyprctl and its "
                 "settings move on."),
    "noctalia": ("noctalia",
                 "The bar you're using keeps running the old version until you log out, while its keybinds call "
                 "the new one."),
}
_LIVE["nvidia-open"] = _LIVE["nvidia-x11"]       # the open kernel modules: same driver, same rule
_NVIDIA = re.compile(r"(?<![\d.])\d{3}\.\d+(?:\.\d+)?")    # 580.95.05, not the 6.18.44 it was built for
_KVER = re.compile(r"-linux(?:-[a-z]+)?-(\d[^/]*)/")


def kernel_of(system: str) -> str:
    """SYSTEM's kernel as a store path, or "" when it has none here."""
    k = os.path.join(system, "kernel")
    return os.path.realpath(k) if system and os.path.exists(k) else ""


def kver(path: str) -> str:
    """6.18.44, from /nix/store/…-linux-6.18.44/bzImage."""
    m = _KVER.search(path)
    return m.group(1) if m else ""


def _versions(s: str) -> str:
    """dix's version list, less its "<others>" (the versions both sides share)."""
    return ", ".join(v for v in (x.strip() for x in s.split(",")) if v and v != "<others>")


def live_risks(rv: Review, name: str) -> list[Risk]:
    """Why Next boot is safer for this review — [] when a switch is fine."""
    out: list[Risk] = []
    if rv.kernel:
        old, new = rv.kernel
        if old and new and old != new:
            out.append(Risk(f"Kernel {old} → {new}",
                            f"A switch can't change the kernel that's running: {name} stays on {old} until it "
                            f"restarts, under a system built for {new}."))
        else:                       # the same version built again, or one we couldn't read
            out.append(Risk(f"Kernel {old}, rebuilt" if old and old == new else "A new kernel",
                            f"A switch can't change the kernel that's running: {name} keeps the one it booted "
                            "until it restarts."))
    seen: set[str] = set()
    for r in rv.rows:
        if r.name not in _LIVE or r.kind not in "UDC":
            continue
        what, why = _LIVE[r.name]
        old, new = _versions(r.old), _versions(r.new)
        if r.name.startswith("nvidia"):
            # its version carries the kernel's, so a kernel bump alone moves it:
            # only a different driver counts
            o, n = sorted(set(_NVIDIA.findall(r.old))), sorted(set(_NVIDIA.findall(r.new)))
            if o == n:
                continue
            old, new = ", ".join(o), ", ".join(n)
        if what in seen:
            continue
        seen.add(what)
        r.note = "safer at boot"
        out.append(Risk(f"{what} {old} → {new}" if old and new else what, why))
    return out


async def review(repo: H.Repo, h: H.Host, k: Kept) -> Review:
    """What would change if K were activated on H."""
    rv = Review(h.name, k)
    st = await look(h)
    rv.current, rv.generation = st.current, st.generation
    rv.same = bool(st.current) and st.current == k.path
    if rv.same:
        return rv
    if not st.current:
        rv.readable, rv.note = False, f"couldn't reach {h.name} to see what it runs"
    elif not os.path.exists(st.current):
        rv.readable, rv.note = False, f"{h.name} runs a system this machine never built, so there's no package diff"
    else:
        rc, out, _ = await P.run(["dix", "--color", "never", st.current, k.path], timeout=120)
        if rc != 0:
            rv.readable, rv.note = False, "dix couldn't compare the two systems"
        else:
            rv.rows, size = parse_dix(out)
            rv.size_old, rv.size_new, rv.size_diff = size.get("old", ""), size.get("new", ""), size.get("diff", "")
        # Whether or not dix found anything: a config-only change is invisible
        # to it, and on this repo that is the usual kind.
        rv.config = await rebuilt(st.current, k.path, {r.name for r in rv.rows})
    for r in rv.rows:
        rv.counts[r.kind] = rv.counts.get(r.kind, 0) + 1
        if r.name == "linux" and r.kind in "UDC":
            rv.kernel = (_versions(r.old), _versions(r.new))
    # Better than dix's row, when they're known: the build's kernel by store
    # path, against the one it booted and the one its system has. Only a kernel
    # that's neither is new. So a same-version rebuild counts; a kernel an
    # earlier switch already left waiting doesn't (this deploy changes nothing
    # there, and the home screen already says a reboot is due); nor does going
    # back to the kernel that's running, which is as safe as a switch gets.
    built = kernel_of(k.path)
    if built and st.booted_kernel:
        if built in (st.booted_kernel, st.current_kernel):
            rv.kernel = None
        else:
            rv.kernel = (kver(st.booted_kernel) or st.kernel, kver(built) or (rv.kernel[1] if rv.kernel else ""))
    for r in rv.rows:
        if r.name == "linux" and rv.kernel:
            r.note = "after a reboot"
    rv.risks = live_risks(rv, h.name)
    dep = load_deployed(h.name)
    if dep.get("path") == st.current and dep.get("rev") and k.rev:
        rv.commits = await commits_since(repo, dep["rev"])
    return rv


# The store paths that are structure rather than news: they change whenever
# anything else does, so they go at the END of the list, never at the top.
PLUMBING = ("etc", "system-path", "system-units", "user-units", "dbus-1", "sw")


def _name(p: str) -> str:
    """A store path without its hash: "mesa-26.1.4"."""
    return os.path.basename(p).split("-", 1)[-1]


def _package(name: str) -> str:
    """The package in it, as dix reads one: all before the first "-<digit>"."""
    return re.split(r"-(?=\d)", name, maxsplit=1)[0]


async def _closure(p: str) -> set[str]:
    rc, out, _ = await P.run(["nix-store", "-qR", p], timeout=90)
    return set(out.split()) if rc == 0 else set()


async def rebuilt(current: str, built: str, listed: set[str] | frozenset = frozenset()) -> list[str]:
    """What the build has that the running system doesn't, by name, at the same
    version. A package that's new or moved is in dix's rows already (LISTED,
    their names): it isn't counted twice.

    ⛔ This is the half `dix` cannot show. dix compares package NAMES and
    VERSIONS, so a change that only rewrites a config derivation — a systemd
    unit, a unit's start script, /etc, a generated JSON — is invisible to it:
    the name is unchanged and there is no version. On THIS repo that is most
    changes, and a review reading "0 packages · nothing of that kind" for them
    reads as "your edit didn't land". (2026-12-05: a Minecraft server's memory,
    world and mod list moved and the review showed nothing but "72 bytes".)

    Both closures have to be in this machine's store. They are: the caller only
    gets here once it has checked that the running system's path exists here,
    and the build is one we just made.
    """
    cur, new = await _closure(current), await _closure(built)
    if not cur or not new:
        return []
    had = {_name(p) for p in cur}
    names = set()
    for n in map(_name, new - cur):
        # The toplevel always differs when anything does, and says nothing.
        if not n.startswith("nixos-system-") and (n in had or _package(n) not in listed):
            names.add(n)
    return sorted(names, key=lambda n: (n in PLUMBING, n))


async def waiting(repo: H.Repo, h: H.Host, st: State) -> list[tuple[str, str]] | None:
    """The commits since H was last deployed, whoever they're for (verdict() says
    whether they change it). Known only when what it runs, or boots next, was
    deployed from here (deployed/<Host>.json). None when it can't tell."""
    dep = load_deployed(h.name)
    if not st.current or dep.get("path") not in (st.current, st.boots):
        return None
    return await commits_since(repo, dep.get("rev", ""))


# ── activate ──────────────────────────────────────────────────────────────────
@dataclass
class Activation:
    ok: bool
    action: str
    title: str
    nxt: str = ""
    stopped: list[str] = field(default_factory=list)
    restarted: list[str] = field(default_factory=list)
    started: list[str] = field(default_factory=list)
    failed: list[str] = field(default_factory=list)
    kernel_stale: bool = False
    gen_before: int | None = None
    gen_after: int | None = None
    copied: int = 0
    retry: str = ""

    def as_dict(self) -> dict:
        return asdict(self)


_UNITS = [
    (re.compile(r"^stopping the following units: (.*)$"), "stopped"),
    (re.compile(r"^restarting the following units: (.*)$"), "restarted"),
    (re.compile(r"^reloading the following units: (.*)$"), "restarted"),
    (re.compile(r"^starting the following units: (.*)$"), "started"),
    (re.compile(r"^the following new units were started: (.*)$"), "started"),
    (re.compile(r"^warning: the following units failed: (.*)$"), "failed"),
]
# The point where the copy is over and the machine itself is changing.
_ACTIVATING = re.compile(r"activating the configuration|stopping the following units|setting up /etc|"
                         r"updating GRUB|installing the GRUB|switch-to-configuration|Copied|"
                         r"restarting the following units|starting the following units")
_COPYING = re.compile(r"^copying path '|^copying \d+ paths")


def ssh_target(h: H.Host) -> str:
    return f"{h.user}@{h.ssh}"


async def activate(sink: Sink, repo: H.Repo, h: H.Host, k: Kept, action: str,
                   started: Callable[[PtyRun], None] | None = None) -> Activation:
    """Switch to K (action "switch") or make it what H boots next ("boot").
    This is the only step that asks for a password."""
    local = is_here(h)
    target = None if local else ssh_target(h)
    pflag = ["-p", h.profile] if h.profile not in ("system", "") else []
    before = await look(h)
    act = Activation(False, action, "", gen_before=before.generation)
    if local:
        cmd = ["sudo", "nixos-rebuild", action, *pflag, "--no-reexec", "--store-path", k.path]
        sink.step("activate" if action == "switch" else "boot", "running")
    else:
        # Passwordless sudo still needs --sudo: --ask-sudo-password is what
        # turns remote sudo on (system-rebuild.sh, 2026-10-06).
        quiet = await P.passwordless_sudo(target)
        cmd = ["nixos-rebuild", action, *pflag, "--no-reexec", "--store-path", k.path,
               "--target-host", target, "--sudo" if quiet else "--ask-sudo-password"]
        sink.step("copy", "running", f"to {h.name}")
    act.retry = " ".join(cmd)
    phase = ["copy" if not local else ("activate" if action == "switch" else "boot")]

    def line(text: str) -> None:
        sink.line(text)
        p = plain(text).strip()
        if _COPYING.search(p) and p.startswith("copying path"):
            act.copied += 1
        if phase[0] == "copy" and _ACTIVATING.search(p):
            sink.step("copy", "done", f"{act.copied} paths to {h.name}" if act.copied else f"to {h.name}")
            phase[0] = "activate" if action == "switch" else "boot"
            sink.step(phase[0], "running")
        for rx, kind in _UNITS:
            m = rx.match(p)
            if m:
                getattr(act, kind).extend(u.strip() for u in m.group(1).split(",") if u.strip())

    sink.cancellable = False                  # never stop an activation halfway
    run = PtyRun(cmd, on_line=line, on_partial=sink.partial, ask=sink.ask)
    if started:
        started(run)
    try:
        rc = await run.run()
    finally:
        sink.cancellable = True
    after = await look(h)
    act.gen_after = after.generation
    if rc != 0:
        # ⚠ A non-zero exit here does NOT mean the switch failed.
        # switch-to-configuration exits 4 when the system switched perfectly
        # well but some unit failed to START, and nixos-rebuild passes that
        # straight out. Against a remote host nixos-rebuild also logs "did you
        # forget to use --ask-sudo-password?" for ANY non-zero remote sudo
        # command (nixos_rebuild/process.py), so one unit that would not start
        # reads as a permissions problem on a deploy that never ran. Both
        # readings are wrong, so don't believe the exit code — ask the machine.
        if action != "switch" or not after.current or after.current != k.path:
            if run.cancelled:
                act.title = "Not activated — you closed the password box"
                act.nxt = "the build is kept: the review is one keypress away"
            else:
                act.title = f"Activation failed — {h.name}"
                act.nxt = "the build is kept; nothing it would change has changed"
            sink.step(phase[0], "failed")
            return act
        act.failed = act.failed or await P.failed_units(target)
    sink.step(phase[0], "done")
    act.ok = True
    act.kernel_stale = after.kernel_stale
    _save_deployed(k, action)
    discard(h.name)
    gen = after.generation                    # a boot makes the new one the profile's newest too
    if action == "switch":
        act.title = f"{h.name} is on generation {gen}" if gen else f"{h.name} switched"
        if act.failed:
            act.nxt = (f"{len(act.failed)} unit{'s' if len(act.failed) > 1 else ''} failed to start"
                       + (" — the kernel changed, so a reboot should clear it" if act.kernel_stale else ""))
        elif act.kernel_stale:
            act.nxt = "its new kernel waits for a reboot · everything else is live"
        else:
            act.nxt = "everything is live"
    else:
        act.title = f"{h.name} boots into generation {gen} next time" if gen else f"{h.name} is ready for its next boot"
        act.nxt = "nothing restarted; it all happens at the next boot"
    return act


# ── generations, reboot ───────────────────────────────────────────────────────
async def boot_generation(sink: Sink, h: H.Host, number: int) -> bool:
    """Make generation NUMBER what H starts next time. Changes nothing now."""
    prof = profile(h)
    sh = (f"set -e; sudo nix-env --profile {prof} --switch-generation {number}; "
          f"sudo {prof}/bin/switch-to-configuration boot")
    cmd = ["sh", "-c", sh] if is_here(h) else ["ssh", "-tt", "-o", "ConnectTimeout=5", ssh_target(h), sh]
    sink.cancellable = False
    try:
        rc = await PtyRun(cmd, on_line=sink.line, on_partial=sink.partial, ask=sink.ask).run()
    finally:
        sink.cancellable = True
    return rc == 0


async def reboot(sink: Sink, h: H.Host) -> bool:
    """Reboot H (this machine needs no password: logind lets the seat's user)."""
    if is_here(h):
        rc, _, _ = await P.run(["systemctl", "reboot"], timeout=10)
        return rc == 0
    rc = await PtyRun(["ssh", "-tt", "-o", "ConnectTimeout=5", ssh_target(h), "sudo systemctl reboot"],
                      on_line=sink.line, on_partial=sink.partial, ask=sink.ask).run()
    # The connection drops as it goes down: 255 from ssh is the reboot working.
    return rc in (0, 255)


# ── numbers for the summary ───────────────────────────────────────────────────
KIND_MARK = {"U": "↑", "D": "↓", "A": "+", "R": "−", "C": "~"}


def counts_text(counts: dict[str, int]) -> str:
    return " ".join(f"{KIND_MARK[k]}{counts[k]}" for k in "UDARC" if counts.get(k))


def record(kind: str, h: H.Host, ok: bool, t0: float, took: float, result: str, k: Kept | None = None,
           rv: Review | None = None) -> None:
    HIST.record(HIST.Run(kind=kind, host=h.name, ok=ok, t=t0, took=round(took, 1),
                         build=round(k.took, 1) if k else 0.0, result=result,
                         changed=sum(rv.counts.values()) if rv else 0, built=k.built if k else 0))

