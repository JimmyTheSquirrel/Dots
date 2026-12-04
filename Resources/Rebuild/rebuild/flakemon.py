"""`nix flake update`, live: which input it's on, which ones moved, the download.

`nix flake update` says nothing while it works (the progress bar it draws in a
terminal is in no log), so the update job runs it with nix's JSON log and
reads the activities. What one input looks like (nix 2.34, 2026-12-03):

  101  downloading 'https://api.github.com/repos/O/R/commits/REF'  asks GitHub for the newest commit
  0    unpacking 'github:O/R/REV' into the Git cache               only when that commit is new here,
  101    downloading 'https://github.com/O/R/archive/REV.tar.gz'   and it holds the tarball: a byte
                                                                   count, never a total (no length)
  msg 1  warning: updating lock file "…": • Updated input 'x': 'old' (date) → 'new' (date)

FlakeLog turns that into one row per input of flake.lock's root, on top of
nixmon's NixLog, which keeps the errors, the warnings and whatever else nix is
doing. When nix is done it reads flake.lock again, so the final rows are the
truth even where the activities said too little.

Both front ends draw it: FlakeMonitor in the terminal's job screen, and
jsonmode's progress events for the noctalia panel (as_dict()).
"""
from __future__ import annotations

import json
import re
import time
from collections import deque
from dataclasses import dataclass, field
from pathlib import Path

from rich.cells import cell_len
from rich.text import Text
from textual.widget import Widget

from .nixmon import ACT_FILE_TRANSFER, ACT_UNKNOWN, NixLog, fmt_bytes, strip_ansi

_API = re.compile(r"https://api\.github\.com/repos/([^/]+)/([^/]+)/commits/([^?#]+)")
_UNPACK = re.compile(r"unpacking '(?:github|gitlab|sourcehut):([^/]+)/([^/]+)/([0-9a-f]{7,40})'")
_TARBALL = re.compile(r"https://github\.com/([^/]+)/([^/]+)/archive/([0-9a-f]{40})\.tar\.gz")
_LOCKMSG = re.compile(r"• (Updated|Added|Removed) input '([^']+)':\n\s*'[^']*'(?: \(([0-9-]+)\))?"
                      r"(?:\n\s*→ '[^']*'(?: \(([0-9-]+)\))?)?")
_FAILED_INPUT = re.compile(r"while (?:updating|fetching) the (?:flake )?input '([^':]+)")

FINAL = ("same", "moved", "pinned", "failed")


@dataclass
class Input:
    name: str
    owner: str = ""              # GitHub's owner/repo, when it is a GitHub input
    repo: str = ""
    ref: str = ""                # "" asks for the default branch (nix says HEAD)
    old_rev: str = ""
    old_time: int = 0            # the locked commit's date, seconds
    state: str = "waiting"       # waiting · asking · fetching · same · moved · pinned · failed
    new_rev: str = ""
    new_time: int = 0
    old_day: str = ""            # dates as nix printed them, when it did
    new_day: str = ""
    bytes: int = 0               # the new commit's tarball, so far
    dl: int | None = None        # that download's activity id
    since: float = 0.0           # when it entered its state
    samples: deque = field(default_factory=lambda: deque(maxlen=24))


def day(t: int) -> str:
    return time.strftime("%Y-%m-%d", time.localtime(t)) if t else ""


def read_inputs(lock: Path) -> list[Input]:
    """flake.lock's root inputs, in its order. A follows is not an input of its own."""
    try:
        data = json.loads(lock.read_text())
        nodes = data["nodes"]
        root = nodes[data.get("root", "root")]
    except (OSError, ValueError, KeyError, TypeError):
        return []
    out = []
    for name, ref in (root.get("inputs") or {}).items():
        if not isinstance(ref, str):
            continue
        node = nodes.get(ref) or {}
        orig, locked = node.get("original") or {}, node.get("locked") or {}
        i = Input(name, old_rev=str(locked.get("rev") or ""), old_time=int(locked.get("lastModified") or 0))
        if orig.get("type") in ("github", "gitlab", "sourcehut"):
            i.owner, i.repo, i.ref = str(orig.get("owner") or ""), str(orig.get("repo") or ""), str(orig.get("ref") or "")
        if orig.get("rev"):
            i.state = "pinned"               # a rev in flake.nix: nothing to ask
        out.append(i)
    return out


class FlakeLog(NixLog):
    """NixLog plus a row per input. Feed it `nix flake update`'s stderr."""

    def __init__(self, lock: Path, clock=time.monotonic):
        super().__init__(clock)
        self.lock = Path(lock)
        self.inputs = read_inputs(self.lock)
        self._asking: dict[int, list[Input]] = {}      # commit query → its inputs
        self._unpacks: dict[int, list[Input]] = {}     # unpack → its inputs
        self._last: dict[tuple[str, str], list[Input]] = {}
        self.writing = False                           # the lock file message came

    # ── matching ─────────────────────────────────────────────────────────────
    def _match(self, owner: str, repo: str, ref: str | None) -> list[Input]:
        o, r = owner.lower(), repo.lower()
        hits = [i for i in self.inputs if i.owner.lower() == o and i.repo.lower() == r]
        if ref is not None:
            exact = [i for i in hits if (i.ref or "HEAD") == ref]
            hits = exact or hits
        return hits

    def _set(self, inputs: list[Input], state: str) -> None:
        now = self.clock()
        for i in inputs:
            if i.state != "pinned":
                i.state, i.since = state, now

    # ── the activities ───────────────────────────────────────────────────────
    def _on_start(self, d: dict) -> None:
        super()._on_start(d)
        aid, typ = d.get("id"), d.get("type", 0)
        fields = d.get("fields") or ()
        text = d.get("text") if isinstance(d.get("text"), str) else ""
        if typ == ACT_FILE_TRANSFER and fields:
            url = str(fields[0])
            m = _API.match(url)
            if m:
                owner, repo, ref = m.groups()
                hits = self._match(owner, repo, ref)
                self._set(hits, "asking")
                self._asking[aid] = hits
                self._last[(owner.lower(), repo.lower())] = hits
                return
            parent = self._unpacks.get(d.get("parent") or 0)
            m = _TARBALL.match(url)
            if parent is None and m:
                parent = [i for i in self._match(m.group(1), m.group(2), None) if i.state == "fetching"]
            for i in parent or ():
                i.dl, i.bytes = aid, 0
        elif typ == ACT_UNKNOWN and text:
            m = _UNPACK.search(text)
            if m:
                owner, repo, rev = m.groups()
                hits = self._last.get((owner.lower(), repo.lower())) or self._match(owner, repo, None)
                self._set(hits, "fetching")
                for i in hits:
                    i.new_rev, i.bytes = rev, 0
                    i.samples.clear()
                self._unpacks[aid] = hits

    def _on_stop(self, aid) -> None:
        for i in self._asking.pop(aid, ()):
            if i.state == "asking":
                i.state, i.since = "same", self.clock()   # until something says it moved
        for i in self._unpacks.pop(aid, ()):
            if i.state == "fetching":
                i.state = "moved" if i.new_rev and not i.old_rev.startswith(i.new_rev) else "same"
                i.since = self.clock()
        super()._on_stop(aid)

    def _on_progress(self, aid, done: int, expected: int, running: int, failed: int) -> None:
        super()._on_progress(aid, done, expected, running, failed)
        now = self.clock()
        for i in self.inputs:
            if i.dl == aid and i.state == "fetching":
                i.bytes = done
                i.samples.append((now, done))

    def _on_msg(self, d: dict) -> None:
        msg = d.get("msg")
        if d.get("level") == 1 and isinstance(msg, str) and "lock file" in msg:
            self.writing = True
            for verb, name, old, new in _LOCKMSG.findall(strip_ansi(msg)):
                for i in self.inputs:
                    if i.name == name:
                        if verb == "Updated":
                            i.state, i.old_day, i.new_day = "moved", old, new or i.new_day
                        elif verb == "Added":
                            i.state, i.new_day = "moved", old
            return                           # "updating lock file" is the news, not a warning
        super()._on_msg(d)

    def end(self, returncode: int | None) -> None:
        super().end(returncode)
        if returncode == 0:
            after = {i.name: i for i in read_inputs(self.lock)}
            for i in self.inputs:
                a = after.get(i.name)
                if a is None or i.state == "pinned":
                    continue
                i.new_rev, i.new_time = a.old_rev, a.old_time
                i.state = "moved" if a.old_rev != i.old_rev else "same"
        else:
            failed = {n for e in self.errors for n in _FAILED_INPUT.findall(strip_ansi(e))}
            for i in self.inputs:
                if i.name in failed or i.state in ("asking", "fetching"):
                    i.state = "failed"

    # ── reading it ───────────────────────────────────────────────────────────
    def rate(self, i: Input) -> float:
        s = i.samples
        if len(s) < 2:
            return 0.0
        (t0, b0), (t1, b1) = s[0], s[-1]
        return (b1 - b0) / (t1 - t0) if t1 - t0 >= 0.5 else 0.0

    @property
    def done(self) -> int:
        return sum(1 for i in self.inputs if i.state in FINAL)

    @property
    def moved(self) -> list[Input]:
        return [i for i in self.inputs if i.state == "moved"]

    def fraction(self) -> float:
        if self.phase == "done":
            return 1.0
        return self.done / len(self.inputs) if self.inputs else 0.0

    def now(self) -> str:
        """What it is doing this second, in words."""
        if self.phase == "done":
            return ""
        for i in self.inputs:
            if i.state == "fetching":
                s = f"Downloading {i.name}'s new commit"
                if i.bytes:
                    s += f" · {fmt_bytes(i.bytes)}"
                r = self.rate(i)
                if r > 1024:
                    s += f" · {fmt_bytes(r)}/s"
                return s
        asking = [i.name for i in self.inputs if i.state == "asking"]
        if asking:
            more = f" (and {len(asking) - 1} more)" if len(asking) > 1 else ""
            return f"Asking GitHub for the newest {asking[0]}{more}"
        if self.writing:
            return "Writing flake.lock"
        d = self.detail(stale_after=3.0)
        if d.endswith(".nix") and "«" not in d:
            return f"Reading {d}"                     # an input's flake.nix, for its own inputs
        if d and "«" not in d:                        # «nix-internal»: nix's own files, noise
            return d
        return "Starting nix" if self.lines_fed < 3 else "Working out the new lock file"

    def as_dict(self) -> dict:
        """For the panel: the counts, and the rows worth a line (not the quiet ones)."""
        rows = []
        for i in self.inputs:
            if i.state in ("asking", "fetching", "moved", "failed"):
                rows.append(dict(name=i.name, state=i.state, old=i.old_day or day(i.old_time),
                                 new=i.new_day or day(i.new_time), rev=i.new_rev[:7], bytes=i.bytes,
                                 rate=round(self.rate(i)) if i.state == "fetching" else 0))
        return dict(total=len(self.inputs), done=self.done, moved=len(self.moved), rows=rows)


# ── the terminal's view ───────────────────────────────────────────────────────
GREEN, RED, YELLOW, AQUA, FG, DIM, LINE = "#b8bb26", "#fb4934", "#fabd2f", "#8ec07c", "#ebdbb2", "#928374", "#504945"
SPIN = "⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏"


class FlakeMonitor(Widget):
    """A FlakeLog, drawn: what it's doing now, a bar of inputs checked, and a
    row per input (moved ones in green, the one in flight spinning)."""

    DEFAULT_CSS = "FlakeMonitor { height: auto; width: 1fr; padding: 0 1; }"

    def __init__(self, log: FlakeLog, **kw):
        super().__init__(**kw)
        self.flake = log
        self.finished = False
        self._timer = None

    def on_mount(self) -> None:
        self._timer = self.set_interval(1 / 8, lambda: self.refresh(layout=True))

    def finish(self, ok: bool) -> None:
        self.finished = True
        if self._timer is not None:
            self._timer.stop()
        self.refresh(layout=True)

    def get_content_height(self, container, viewport, width: int) -> int:
        return len(self._lines(width))

    def render(self) -> Text:
        return Text("\n").join(self._lines(self.content_size.width or 80))

    def _lines(self, width: int) -> list[Text]:
        log, now = self.flake, self.flake.clock()
        spin = SPIN[int(now * 10) % len(SPIN)]
        out = []
        n, total = log.done, len(log.inputs)
        if not self.finished:
            out.append(Text.assemble((f"{spin} ", f"bold {YELLOW}"), (log.now(), f"bold {FG}")))
        w = max(10, min(48, width - 24))
        filled = round(log.fraction() * w)
        out.append(Text.assemble(("━" * filled, YELLOW), ("━" * (w - filled), LINE),
                                 (f"  {n} of {total} checked", DIM),
                                 (f" · {len(log.moved)} moved" if log.moved else "", GREEN)))
        for i in log.inputs:
            if i.state == "moved":
                out.append(Text.assemble(("↑ ", f"bold {GREEN}"), (f"{i.name:<18}", f"bold {FG}"),
                                         (f"{i.old_day or day(i.old_time)} → ", DIM),
                                         (i.new_day or day(i.new_time) or i.new_rev[:7], GREEN)))
            elif i.state == "fetching":
                r = log.rate(i)
                out.append(Text.assemble((f"{spin} ", YELLOW), (f"{i.name:<18}", f"bold {FG}"),
                                         (f"new commit {i.new_rev[:7]} · {fmt_bytes(i.bytes) if i.bytes else 'starting'}", FG),
                                         (f" · {fmt_bytes(r)}/s" if r > 1024 else "", DIM)))
            elif i.state == "asking":
                out.append(Text.assemble((f"{spin} ", YELLOW), (f"{i.name:<18}", FG), ("asking GitHub", DIM)))
            elif i.state == "failed":
                out.append(Text.assemble(("✘ ", f"bold {RED}"), (f"{i.name:<18}", f"bold {FG}"), ("didn't update", RED)))
        quiet = [i.name for i in log.inputs if i.state in ("same", "pinned")]
        if quiet:
            # wrapped at the width, never cut: an ellipsis at the edge reads
            # as a list that didn't fit (rock's word for it)
            lead = "✔ unchanged: "
            line, has = lead, False
            for k, name in enumerate(quiet):
                word = name + ("," if k < len(quiet) - 1 else "")
                if has and cell_len(line + word) > width:
                    out.append(Text(line.rstrip(), style=DIM))
                    line, has = " " * cell_len(lead), False
                line += word + " "
                has = True
            out.append(Text(line.rstrip(), style=DIM))
        # only a terminal narrower than a row is cut now (the rows are columns)
        return [t if t.cell_len <= width else t[:max(1, width - 1)] + Text("…", DIM) for t in out]
