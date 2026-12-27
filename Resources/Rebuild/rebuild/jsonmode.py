"""system-rebuild-tui --json …: the app with no screen, for the noctalia panel
(Resources/Noctalia-Plugins/rebuild). Every line it prints is one JSON object
whose "ev" says what it is, so the panel reads it a line at a time.

  status [--local]              everything the panel shows, in one go
                                (--local: don't ssh to the other machines)
  needs <Host>…                 what those machines need, worked out if `status`
                                had to say "checking" (ten seconds or so); all at
                                once, one "needs" line each as its answer comes
  build <Host>                  build it here and keep it, then its review
  review <Host>                 the kept build's review, again
  activate <Host> switch|boot   the only step that asks for a password
  discard <Host>                forget the kept build
  generations <Host>            its generations, newest first
  bootgen <Host> <N>            boot generation N next time
  reboot <Host>
  stream wolf|sunshine on|off   start or stop a streaming server (Sisyphus)
  stick update|wipe <id>        put Apollo on the USB drive with that id (`status`
                                lists them): built first, then the password, and
                                before anything is erased the word `apollo`
  link <file>                   the PC booted from the stick, a "link" line a second
                                for as long as <file> exists. Not a job
  gc [Host] · sync · update · check · books · reset    the maintenance jobs
  stop                          stop the running job (refused mid-activation)

--detach runs the job in a session of its own and returns at once with
{"ev":"detached","pid":…,"log":…}. The job writes its events to that log,
which the panel follows with `tail -F --pid`; it survives the panel closing or
the shell reloading, and current.json names the running job so a fresh panel
picks it up again. One job at a time: a second --detach while one runs gets
{"ev":"busy", …} back.

A question — a sudo password, ssh's yes/no, "go ahead?" — arrives as
{"ev":"ask", …, "answer": <path>}. The panel writes {"answer": …} or
{"cancel": true} to <path>.tmp and renames it over <path>, so it is never
read half-written; the job takes it at once and deletes it. It all lives in
$XDG_RUNTIME_DIR/system-rebuild (0700, tmpfs): a password is on disk for at
most a tenth of a second, readable only by you, and never in a log.
"""
from __future__ import annotations

import asyncio
import fcntl
import json
import os
import signal
import subprocess
import sys
import time
from dataclasses import asdict
from pathlib import Path

from . import control as C
from . import deploy as D
from . import history as HIST
from . import hosts as H
from . import probe as P
from . import stick as S
from .runner import PtyRun, plain

REPO: H.Repo = H.Repo(None, H.DOTS_FLAKE, "github main")   # set in main()


def emit(ev: str, **kw) -> None:
    sys.stdout.write(json.dumps({"ev": ev, **kw}, default=str, ensure_ascii=False) + "\n")
    sys.stdout.flush()


def rundir() -> Path:
    base = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    d = Path(base) / "system-rebuild"
    d.mkdir(mode=0o700, parents=True, exist_ok=True)
    return d


def current_job() -> dict | None:
    """The job that runs now ({id, pid, log, verb, args, t}), if one does."""
    try:
        d = json.loads((rundir() / "current.json").read_text())
        os.kill(int(d["pid"]), 0)
        return d
    except (OSError, ValueError, KeyError, TypeError):
        return None


def _host(name: str) -> H.Host:
    h = next((h for h in H.HOSTS if h.name.lower() == name.lower()), None)
    if h is None or h.mode == "stick":
        raise SystemExit(f"no machine called {name!r}")
    return h


# ── a job's voice ─────────────────────────────────────────────────────────────
class Asker:
    """Ask the panel something and wait for the answer file."""

    def __init__(self, jid: str):
        self.jid, self.n = jid, 0

    async def __call__(self, kind: str, prompt: str, *, patience: int = 15, **extra) -> str | None:
        self.n += 1
        path = rundir() / f"answer-{self.jid}-{self.n}"
        emit("ask", kind=kind, prompt=prompt, answer=str(path), n=self.n, **extra)
        deadline = time.monotonic() + patience * 60
        try:
            while time.monotonic() < deadline:
                try:
                    raw = path.read_text()
                except FileNotFoundError:
                    await asyncio.sleep(0.1)
                    continue
                path.unlink(missing_ok=True)
                try:
                    d = json.loads(raw)
                except ValueError:
                    d = {"cancel": True}
                emit("asked", n=self.n)
                return None if not isinstance(d, dict) or d.get("cancel") else str(d.get("answer", ""))
        finally:
            path.unlink(missing_ok=True)
            path.with_name(path.name + ".tmp").unlink(missing_ok=True)
        emit("asked", n=self.n, timeout=True, patience=patience)
        return None


class JsonSink:
    """deploy.Sink, as events."""

    def __init__(self, asker: Asker):
        self.nixlog = None
        self.cancellable = True
        self.asker = asker
        self.patience = 15                  # minutes it waits for an answer
        self.write = None                   # a stick.Write, while a stick is written
        self.last = ""
        self.last_t = 0.0                   # when it last printed a line (monotonic)
        self.who: dict = {}

    def step(self, name: str, state: str, what: str = "") -> None:
        emit("step", name=name, state=state, what=what)

    def line(self, text: str) -> None:
        t = plain(text).rstrip()
        if t.strip():
            self.last, self.last_t = t, time.monotonic()
            emit("line", text=t)

    def partial(self, text: str) -> None:
        pass

    def note(self, kind: str, text: str) -> None:
        emit("note", kind=kind, text=text)

    async def ask(self, kind: str, prompt: str) -> str | None:
        retry = kind == "password" and "try again" in self.last.lower()
        return await self.asker(kind, prompt, retry=retry, patience=self.patience, **self.who)


def progress(log) -> dict:
    """The build, right now — what the panel's build view draws."""
    now = log.clock()
    run = sorted(log.running_builds, key=lambda b: b.started)
    # The last few lines of each package that's being built, ten in all, with its name when there's more than one.
    each = 10 // max(1, len(run[:4]))
    tail = [f"{b.name}> {t}" if len(run) > 1 else t
            for b in run[:4] for t in [x for x in list(b.lines or ()) if x.strip()][-each:]]
    tail = tail or [t for t in list(log.plain)[-10:] if t.strip()]
    return dict(phase=log.phase, frac=round(log.fraction(), 4),
                builds=[log.builds_done, log.builds_expected], fetch=[log.transfers_done, log.transfers_expected],
                bytes=[log.bytes_done, log.bytes_expected], failed=log.builds_failed,
                running=[{"name": b.name, "phase": b.phase_label, "secs": round(b.duration(now))} for b in run[:4]],
                fetching=[t.name for t in log.downloads[:3]],
                detail=log.detail(stale_after=4.0), elapsed=round(log.elapsed(), 1), tail=tail)


async def _poll_progress(sink: JsonSink) -> None:
    while True:
        if sink.write is not None:
            emit("progress", **sink.write.as_dict())
        elif sink.nixlog is not None:
            emit("progress", **progress(sink.nixlog))
        await asyncio.sleep(0.5)


def maint_progress(sink: JsonSink, job: "JsonJob") -> dict:
    """A maintenance job, right now: how long it has run, how long since it
    last printed anything, and — while a flake update runs — its inputs."""
    now = time.monotonic()
    d = dict(kind="maint", elapsed=round(now - job.t0, 1),
             quiet=round(now - (sink.last_t or job.t0), 1), last=sink.last[-200:])
    log = sink.nixlog
    if log is not None and hasattr(log, "as_dict"):
        d.update(now=log.now(), frac=round(log.fraction(), 4), flake=log.as_dict())
    elif log is not None:
        d.update(now=log.detail(stale_after=4.0))
    return d


async def _poll_maint(sink: JsonSink, job: "JsonJob") -> None:
    """Every half second while something moves, every two while it's quiet —
    so a long silent step still shows its clock ticking."""
    last, sent = None, 0.0
    while True:
        d = maint_progress(sink, job)
        key = (d.get("now"), json.dumps(d.get("flake"), sort_keys=True), d["last"])
        if key != last or time.monotonic() - sent >= 2:
            emit("progress", **d)
            last, sent = key, time.monotonic()
        await asyncio.sleep(0.5)


# ── status ────────────────────────────────────────────────────────────────────
async def host_status(h: H.Host, net: P.Tailnet, local_only: bool, key: str) -> dict:
    d = {"name": h.name, "user": h.user, "role": h.role, "mode": h.mode, "here": D.is_here(h),
         "target": h.target if h.ssh else ""}
    if h.mode == "stick":
        d["state"] = "stick"
        # booted somewhere and on the tailnet, where apollo-connect can reach it
        peer = net.peer(h.name)
        d["online"], d["ip"] = peer.state == "online", peer.ip
        d["drives"], d["written"], d["pc"] = await asyncio.gather(
            S.drives(REPO.path), S.written(REPO), S.ask_pc(peer.ip) if d["online"] and not local_only else asyncio.sleep(0))
        d["stick"] = next((x["dev"] for x in d["drives"] if x["apollo"]), "")
        d["usual"] = HIST.typical(h.name, ("stick",))
        return d
    if D.is_here(h):
        state = "here"
    else:
        peer = net.peer(h.ssh) if net.ok else P.Peer()
        state = peer.state
        d["seen"] = peer.seen
    st = D.State()
    if state == "here" or (state in ("online", "unknown") and not local_only):
        st = await D.look(h)
        if state != "here":
            state = "online" if st.ok else ("unreachable" if state == "online" else "offline")
    k = D.load_kept(h.name)
    d.update(state=state, looked=st.ok, generation=st.generation, gen_time=st.gen_time, current=st.current,
             uptime=st.uptime, kernel=st.kernel, kernel_stale=st.kernel_stale, failed=st.failed, os=st.os,
             next_boot=st.next_boot, gens=st.gens, disk=st.disk, mem=st.mem, mem_all=st.mem_all,
             **asdict(D.verdict(h, st, key)),
             kept=(asdict(k) | {"same": bool(st.current) and k.path == st.current}) if k else None,
             waiting=await D.waiting(REPO, h, st),
             deployed=D.load_deployed(h.name) or None)
    last = HIST.last(h.name, ("switch", "boot", "build"))
    d["last"] = asdict(last) if last else None
    d["usual"] = HIST.typical(h.name, ("build",)) or HIST.typical(h.name)
    d["spark"] = HIST.durations(h.name, 16)
    return d


async def _commit_time(*path: str) -> int:
    """When the repo's last commit (that touched PATH) was made, or 0."""
    if not REPO.path:
        return 0
    rc, out, _ = await P.run(["git", "log", "-1", "--format=%ct", "--", *path], cwd=REPO.path)
    return int(out) if rc == 0 and out.strip().isdigit() else 0


async def status(local_only: bool) -> None:
    net, key = await asyncio.gather(P.tailnet(), D.tree_key(REPO))
    hosts, rs, free, head, ctl = await asyncio.gather(
        asyncio.gather(*(host_status(h, net, local_only, key) for h in H.HOSTS)),
        P.repo_status(REPO), P.store_free(), D.repo_head(REPO), C.status())
    made, locked = await asyncio.gather(_commit_time(), _commit_time("flake.lock"))
    repo = {"label": REPO.label, "path": str(REPO.path or ""), "head": head[0], "subject": head[1],
            "t": made, "locked": locked}         # when the last commit was made, and the last one that moved the inputs
    if rs:
        repo.update(branch=rs.branch, dirty=rs.dirty, ahead=rs.ahead, behind=rs.behind)
    emit("status", t=time.time(), here=H.THIS.name if H.THIS else "", user=os.environ.get("USER", ""),
         os=H.os_version(), repo=repo, store={"free": free, "human": P.human_bytes(free) if free else ""},
         inputs=H.lock_age(REPO),
         locks=[{"name": k, "rev": rev, "t": t} for k, (rev, t) in P.lock_table(REPO.path / "flake.lock").items()]
         if REPO.path else [],
         hosts=list(hosts), control=ctl, job=current_job(),
         history=[asdict(r) for r in HIST.recent(60)], tailnet=net.ok)


async def needs(name: str) -> None:
    """One machine's answer, worked out first when nobody has yet."""
    h = _host(name)
    st = await D.look(h)
    v = D.verdict(h, st, await D.tree_key(REPO))
    if v.needs == "checking":
        await D.check(REPO, h)
        v = D.verdict(h, st, await D.tree_key(REPO))
    emit("needs", host=h.name, **asdict(v))


async def needs_all(names: list[str]) -> None:
    await asyncio.gather(*(needs(n) for n in names))


# ── the jobs ──────────────────────────────────────────────────────────────────
async def v_build(sink: JsonSink, name: str) -> bool:
    h = _host(name)
    t0, m0 = time.time(), time.monotonic()
    emit("start", job="build", host=h.name, title=f"Building {h.name} here", local=D.is_here(h),
         usual=HIST.typical(h.name, ("build",)))
    poll = asyncio.ensure_future(_poll_progress(sink))
    try:
        res = await D.build(sink, REPO, h)
    finally:
        poll.cancel()
        if sink.nixlog is not None:
            emit("progress", **progress(sink.nixlog))
    if not res.ok:
        D.record("build", h, False, t0, time.monotonic() - m0, "build failed")
        emit("end", ok=False, title=f"{h.name} didn't build", errors=res.errors, broke=res.broke, tail=res.log_tail,
             next="nothing changed on any machine")
        return False
    sink.step("review", "running")
    rv = await D.review(REPO, h, res.kept)
    sink.step("review", "done")
    D.record("build", h, True, t0, res.kept.took, "identical" if rv.same else "built", res.kept, rv)
    if rv.same:
        D.discard(h.name)                  # nothing to keep: it IS what runs
    emit("review", **rv.as_dict())
    emit("end", ok=True, title=f"{h.name} is identical to what it runs" if rv.same else f"{h.name} is built",
         next="done" if rv.same else "review")
    return True


async def v_review(sink: JsonSink, name: str) -> bool:
    h = _host(name)
    k = D.load_kept(h.name)
    if k is None:
        emit("end", ok=False, title=f"No build of {h.name} is kept", next="build")
        return False
    rv = await D.review(REPO, h, k)
    if rv.same:
        D.discard(h.name)
    emit("review", **rv.as_dict())
    emit("end", ok=True, title="review", next="done" if rv.same else "review")
    return True


async def v_activate(sink: JsonSink, name: str, action: str = "switch") -> bool:
    h = _host(name)
    if action not in ("switch", "boot"):
        raise SystemExit("activate takes switch or boot")
    k = D.load_kept(h.name)
    if k is None:
        emit("end", ok=False, title=f"Nothing to {action} to — build {h.name} first", next="build")
        return False
    sink.who = {"user": h.user, "host": h.name}
    emit("start", job=action, host=h.name, local=D.is_here(h), kept=asdict(k),
         title=f"Switching {h.name}" if action == "switch" else f"Setting {h.name}'s next boot")
    t0, m0 = time.time(), time.monotonic()
    act = await D.activate(sink, REPO, h, k, action)
    result = ("switched" if action == "switch" else "boot set") if act.ok else "activation failed"
    D.record(action, h, act.ok, t0, time.monotonic() - m0, result, k)
    emit("end", ok=act.ok, title=act.title, next=act.nxt, activation=act.as_dict(), kept=asdict(k))
    return act.ok


async def v_discard(sink: JsonSink, name: str) -> bool:
    D.discard(_host(name).name)
    emit("end", ok=True, title="discarded")
    return True


async def v_generations(sink: JsonSink, name: str) -> bool:
    h = _host(name)
    gens = await D.generations(h)
    emit("generations", host=h.name, generations=[asdict(g) for g in gens])
    return bool(gens)


async def v_bootgen(sink: JsonSink, name: str, number: str) -> bool:
    h = _host(name)
    sink.who = {"user": h.user, "host": h.name}
    emit("start", job="bootgen", host=h.name, title=f"Booting {h.name} into {number} next time")
    ok = await D.boot_generation(sink, h, int(number))
    emit("end", ok=ok, title=f"{h.name} boots generation {number} next time" if ok else "That didn't take",
         next="nothing changes until it reboots" if ok else "its next boot is as it was")
    return ok


async def v_reboot(sink: JsonSink, name: str) -> bool:
    h = _host(name)
    sink.who = {"user": h.user, "host": h.name}
    emit("start", job="reboot", host=h.name, title=f"Rebooting {h.name}")
    ok = await D.reboot(sink, h)
    emit("end", ok=ok, title=f"{h.name} is rebooting" if ok else f"{h.name} didn't reboot")
    return ok


async def v_stream(sink: JsonSink, which: str = "", to: str = "") -> bool:
    if which not in ("wolf", "sunshine") or to not in ("on", "off"):
        raise SystemExit("stream takes wolf or sunshine, then on or off")
    on, name = to == "on", which.title()
    sink.who = {"user": os.environ.get("USER", ""), "host": H.THIS.name if H.THIS else ""}
    emit("start", job="stream", host=sink.who["host"], title=f"{'Starting' if on else 'Stopping'} {name}")
    ok = await C.set_stream(sink, which, on)
    emit("end", ok=ok, title=f"{name} is {to}" if ok else f"{name} didn't {'start' if on else 'stop'}",
         stream=await C.stream())
    return ok


async def v_stick(sink: JsonSink, how: str = "", drive_id: str = "") -> bool:
    """Apollo onto a USB drive: built, then written (stick.py)."""
    if how not in ("update", "wipe"):
        raise SystemExit("stick takes update or wipe, then the drive's id")
    h, drive = H.BY_NAME["Apollo"], next((d for d in await S.drives(REPO.path) if d["id"] == drive_id), None)
    if drive is None:
        emit("end", ok=False, title="That drive isn't plugged in any more", next="nothing was changed")
        return False
    if how == "update" and not drive["apollo"]:
        emit("end", ok=False, title="Apollo isn't on that drive, so there's nothing to update", next="nothing was changed")
        return False
    wipe = how == "wipe"
    sink.who, sink.patience = {"user": os.environ.get("USER", ""), "host": H.THIS.name if H.THIS else ""}, 12 * 60
    t0, m0 = time.time(), time.monotonic()
    emit("start", job="stick", host=h.name, title="Updating Apollo" if not wipe else "Putting Apollo on a drive", wipe=wipe,
         drive=drive, usual=HIST.typical(h.name, ("stick",)))

    def over(ok: bool, title: str, nxt: str, **more) -> bool:
        if more.pop("keep", True):
            HIST.record(HIST.Run(kind="stick", host=h.name, ok=ok, t=t0, took=round(time.monotonic() - m0, 1), result=title))
        emit("end", ok=ok, title=title, next=nxt, **more)
        return ok

    poll = asyncio.ensure_future(_poll_progress(sink))
    try:
        res = await D.build(sink, REPO, h)
        emit("progress", **progress(sink.nixlog))
        if not res.ok:
            return over(False, "Apollo didn't build", "nothing on the drive was changed", errors=res.errors, broke=res.broke, tail=res.log_tail)
        sink.nixlog = None
        ok, w, why = await S.put(sink, drive, wipe, res.kept, lambda kind, prompt, **kw: sink.asker(
            kind, prompt, patience=sink.patience, **kw))
    finally:
        poll.cancel()
    if ok:
        S.remember(res.kept, drive, w.used)
        return over(True, "Apollo is on it", "", bytes=w.done, took=round(time.monotonic() - m0, 1), rev=res.kept.rev)
    if w.untouched or w.step in ("", "look"):
        if why == "cancelled" or why.startswith("aborted"):
            return over(False, "Not written", "nothing on the drive was changed", stopped=True, keep=False)
        return over(False, why or "It couldn't look at the drive", "nothing on the drive was changed")
    if wipe:
        S.forget(drive)
    return over(False, why or "The drive was only partly written",
                "it won't start like this: run it again" if wipe else "the version it had should still start: run it again")


# ── the maintenance jobs (jobs.py), as events ─────────────────────────────────
def _text(v) -> str:
    return v.plain if hasattr(v, "plain") else str(v or "")


def _widget(w) -> None:
    """A ui.Line (ok/bad/warn/info) a job mounted → a note."""
    text = _text(getattr(w, "content", "")).strip()
    if not text:
        return
    kind = {"✔": "ok", "✘": "bad", "!": "warn", "·": "info"}.get(text[:1], "line")
    emit("note", kind=kind, text=text[1:].strip() if kind != "line" else text)


class _Section:
    async def mount(self, *widgets) -> None:
        for w in widgets:
            _widget(w)


class _Spin:
    n = 0

    def __init__(self, text: str):
        _Spin.n += 1
        self.id = _Spin.n
        emit("spin", id=self.id, text=text)

    def finish(self, good: bool, label: str, extra: str = "") -> None:
        emit("spun", id=self.id, ok=good, label=label.strip(), extra=extra)


class _App:
    def __init__(self):
        self.repo = REPO

    def reload_repo(self) -> None:
        self.repo = H.find_repo()


class JsonJob:
    """What jobs.py expects of app.JobScreen, as events."""

    def __init__(self, sink: JsonSink):
        self.sink, self.app, self.stats = sink, _App(), {}
        self.title, self.good, self.next, self.host = "", None, "", ""
        self.t0 = time.monotonic()

    @property
    def cancellable(self) -> bool:
        return self.sink.cancellable

    @cancellable.setter
    def cancellable(self, v: bool) -> None:
        self.sink.cancellable = v

    def begin(self, stages, accent, tag, title, sub, right, kind="", host="") -> None:
        self.host = host
        emit("start", job=kind, host=host, stages=list(stages), title=title, sub=sub, right=right)

    def stage(self, name: str, state: str) -> None:
        emit("step", name=name, state=state)

    async def section(self, title: str, accent: str = "", icon: str = "") -> _Section:
        emit("section", title=title)
        return _Section()

    async def spin_line(self, sec, text: str) -> _Spin:
        return _Spin(text)

    async def add(self, w):
        _widget(w)
        return w

    async def run(self, sec, argv: list[str], where: str = "") -> int:
        return await PtyRun(argv, on_line=self.sink.line, ask=self.sink.ask).run()

    async def watch(self, sec, argv: list[str], log) -> int:
        """A nix command read live (app.JobScreen.watch's twin): the log goes on
        the sink, so _poll_maint sends what it's doing as progress."""
        from .nixmon import nix_build
        self.sink.nixlog = log
        rc, _ = await nix_build(argv, log)
        if rc != 0:
            for e in (log.error_summaries or log.errors)[-2:]:
                for line in e.strip().splitlines()[-12:]:
                    self.sink.line(line)
        return rc

    async def choose(self, question: str, choices, detail: str = "", danger: bool = False):
        return await self.sink.asker("choice", question, choices=[list(c) for c in choices],
                                     detail=detail, danger=danger)

    async def ask_text(self, prompt: str, default: str = ""):
        return await self.sink.asker("text", prompt, default=default)

    def offer_deploy(self, h: H.Host) -> None:
        self.next = f"build:{h.name}"

    def card(self, good: bool, title: str, rows=(), tiles=None) -> None:
        self.title, self.good = title, good
        emit("card", ok=good, title=title, rows=[[k, _text(v)] for k, v in rows],
             tiles=[list(t) for t in (tiles or [])])


async def v_maint(sink: JsonSink, verb: str, *args: str) -> bool:
    from . import jobs as J                 # Textual comes with it: only these need it
    job, ok, t0 = JsonJob(sink), False, time.time()
    poll = asyncio.ensure_future(_poll_maint(sink, job))
    try:
        if verb == "gc":
            ok = await J.collect_garbage(job, _host(args[0]) if args else None)
        else:
            ok = await {"sync": J.sync_repo, "update": J.update_inputs, "check": J.check_hosts,
                        "books": J.sync_books, "reset": J.reset_repo}[verb](job)
    finally:
        poll.cancel()
        emit("progress", **maint_progress(sink, job))
        if job.title != "Nothing done":      # said no to: nothing to remember
            HIST.record(HIST.Run(kind=verb, host=job.host, ok=bool(ok), t=t0, took=round(time.monotonic() - job.t0, 1),
                                 result=job.title or "stopped", changed=job.stats.get("changed", 0)))
    emit("end", ok=bool(ok), title=job.title, next=job.next)
    return bool(ok)


VERBS = {"build": v_build, "review": v_review, "activate": v_activate, "discard": v_discard,
         "generations": v_generations, "bootgen": v_bootgen, "reboot": v_reboot, "stream": v_stream,
         "stick": v_stick}
MAINT = {"gc", "sync", "update", "check", "books", "reset"}


async def run_job(verb: str, args: list[str], jid: str) -> int:
    sink = JsonSink(Asker(jid))
    task = asyncio.current_task()
    loop = asyncio.get_running_loop()

    def on_term() -> None:
        if sink.cancellable:
            task.cancel()
        else:
            emit("note", kind="warn", text="It's writing to the drive, and half a system on it wouldn't start."
                 if sink.write else "An activation can't be stopped halfway — it's nearly done.")

    for sig in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        loop.add_signal_handler(sig, on_term)
    try:
        ok = await (v_maint(sink, verb, *args) if verb in MAINT else VERBS[verb](sink, *args))
    except asyncio.CancelledError:
        emit("end", ok=False, stopped=True, title="Stopped", next="nothing changed")
        return 1
    except SystemExit as e:
        emit("end", ok=False, title=str(e))
        return 2
    except Exception as e:                  # the panel must always get an end
        emit("end", ok=False, title=f"{type(e).__name__}: {e}")
        return 1
    return 0 if ok else 1


# ── detaching ─────────────────────────────────────────────────────────────────
def _prune(d: Path) -> None:
    now = time.time()
    for p in d.iterdir():
        try:
            age = now - p.stat().st_mtime
            if (p.name.startswith("job-") and age > 2 * 86400) or (p.name.startswith("answer-") and age > 3600):
                p.unlink()
        except OSError:
            pass


def detach(argv: list[str]) -> int:
    d = rundir()
    with open(d / "lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)      # two clicks at once still start one job
        cur = current_job()
        if cur:
            emit("busy", **cur)
            return 1
        _prune(d)
        jid = time.strftime("%Y%m%d-%H%M%S") + f"-{os.getpid()}"
        log, err = d / f"job-{jid}.jsonl", d / f"job-{jid}.err"
        with open(log, "w") as out, open(err, "w") as e:
            p = subprocess.Popen([sys.executable, "-m", "rebuild", "--json", "--job-id", jid, *argv],
                                 stdin=subprocess.DEVNULL, stdout=out, stderr=e, start_new_session=True)
        meta = {"id": jid, "pid": p.pid, "log": str(log), "verb": argv[0], "args": argv[1:], "t": time.time()}
        tmp = d / "current.json.tmp"
        tmp.write_text(json.dumps(meta))
        tmp.replace(d / "current.json")
    emit("detached", **meta)
    return 0


def stop() -> int:
    cur = current_job()
    if not cur:
        emit("end", ok=False, title="Nothing is running")
        return 1
    os.kill(int(cur["pid"]), signal.SIGTERM)
    emit("end", ok=True, title="Asked it to stop", job=cur)
    return 0


def main(argv: list[str]) -> int:
    global REPO
    args = list(argv)
    detached = "--detach" in args
    local_only = "--local" in args
    jid = ""
    if "--job-id" in args:
        i = args.index("--job-id")
        jid = args[i + 1]
        del args[i:i + 2]
    args = [a for a in args if a not in ("--detach", "--local")]
    if not args:
        print(__doc__, file=sys.stderr)
        return 2
    verb, rest = args[0], args[1:]
    if verb not in VERBS and verb not in MAINT and verb not in ("status", "needs", "link", "stop"):
        print(f"unknown: {verb}", file=sys.stderr)
        return 2
    if detached:
        return detach(args)
    REPO = H.find_repo()
    if REPO.path:
        os.chdir(REPO.path)                 # nix build "." and git run from the checkout
    if verb == "status":
        asyncio.run(status(local_only))
        return 0
    if verb == "needs":
        if not rest:
            print("needs which machine?", file=sys.stderr)
            return 2
        asyncio.run(needs_all(rest))
        return 0
    if verb == "link":
        if not rest:
            print("link while which file is there?", file=sys.stderr)
            return 2
        try:
            asyncio.run(S.link(emit, Path(rest[0]).exists))
        except BrokenPipeError:             # the shell that was reading has gone
            os.dup2(os.open(os.devnull, os.O_WRONLY), sys.stdout.fileno())
        return 0
    if verb == "stop":
        return stop()
    try:
        return asyncio.run(run_job(verb, rest, jid or f"fg-{os.getpid()}"))
    finally:
        if jid:                             # a detached job: it isn't running any more
            cur = rundir() / "current.json"
            try:
                if json.loads(cur.read_text()).get("id") == jid:
                    cur.unlink()
            except (OSError, ValueError):
                pass
