"""The home screen: one list, one box.

  top    the logo · this machine · one sentence about what matters right now
  list   machines (Sisyphus, Elektra, Asgard, Apollo) and tools (Control,
         Maintain, History, Help) — ↑↓, 1-4, or a click
  box    whatever the list has selected. The keys it takes are drawn along its
         bottom as buttons (they click too); the hints under it are only the
         keys that work everywhere.

Deploying a machine happens IN the box, in three steps — deploy.py, the same
pipeline the noctalia panel drives through jsonmode.py:

  1 Build    here, as you: no password, and nothing changes anywhere
  2 Review   every package that changes (dix), the kernel called out
  3 Switch   or Next boot — only now does sudo ask, in a box of its own

esc at the review keeps the build (deploy.py keeps it as a GC root), so ⏎ on
that machine later — here or in the panel — goes straight back to the
changes. Cancelling the password box does the same.

While a deploy runs the list is locked to its machine; esc stops a build
(nothing has changed yet), but an activation can't be stopped halfway.
"""
from __future__ import annotations

import asyncio
import getpass
import shutil
import time
from collections import deque
from dataclasses import dataclass, field

from rich.console import Group
from rich.padding import Padding
from rich.text import Text
from textual import events, work
from textual.app import ComposeResult
from textual.containers import Horizontal, Vertical, VerticalScroll
from textual.screen import ModalScreen, Screen
from textual.widget import Widget
from textual.widgets import Input, Static

from . import control as C
from . import deploy as D
from . import history as HIST
from . import hosts as H
from . import probe as P
from .runner import plain
from .ui import (AQUA, BG, BLUE, DIM, FAINT, FG, GREEN, HL, LINE, LOGO_BIG, ORANGE, RED,
                 YELLOW, ChoiceModal, Hints, bar, fade_in, grad, mix, sparkline, spinner)

TOOLS = ["Control", "Maintain", "History", "Help"]
TOOL_ICON = {"Control": "◐", "Maintain": "≡", "History": "◷", "Help": "?"}
TOOL_NOTE = {"Control": "this desktop", "Maintain": "the repo and the store", "History": "newest first",
             "Help": "how this works"}
MODE_WORD = {"build": "building", "review": "review the changes", "switch": "switching", "done": "done",
             "failed": "didn't finish"}
# Green for what goes up or arrives, red for what goes down or away; a rebuild of
# the same version is neither. (The panel's diff uses the same rule: lib/ui.luau.)
KIND = {"U": ("↑", GREEN), "D": ("↓", RED), "A": ("+", GREEN), "R": ("−", RED), "C": ("~", DIM)}
SELFG = "#fbf1c7"


def when(t: float | None) -> str:
    return P.ago(t) if t else "—"


def took(s: float | None) -> str:
    if not s:
        return "–"
    s = int(round(s))
    return f"{s // 60}:{s % 60:02d}" if s < 3600 else f"{s // 3600}h {s % 3600 // 60:02d}m"


def lr(left, right, w: int) -> Text:
    """LEFT, then RIGHT flush with the right edge of W cells."""
    left = left if isinstance(left, Text) else Text(str(left))
    right = right if isinstance(right, Text) else Text(str(right))
    room = w - right.cell_len - 1
    if left.cell_len > room:
        left.truncate(max(0, room), overflow="ellipsis")
    return Text.assemble(left, " " * max(1, w - left.cell_len - right.cell_len), right)


def cut(t: Text | str, w: int, style: str = "") -> Text:
    t = t if isinstance(t, Text) else Text(str(t), style)
    if t.cell_len > w:
        t.truncate(max(0, w), overflow="ellipsis")
    return t


def you(h: H.Host) -> str:
    return "your" if D.is_here(h) else f"{h.user}'s"


def stepper(cur: int, verb: str = "switch", caps: list[str] | None = None, w: int = 72) -> list[Text]:
    """1 Build ──── 2 Review changes ──── 3 Switch, as chips: done ones green
    with a tick, the current one lit, the rest quiet. CUR: the active step,
    3 = all done, -1 = not started."""
    names = ["Build", "Review changes" if w >= 52 else "Review",
             "Next boot" if verb == "boot" and cur >= 2 else "Switch"]
    base = sum(len(n) + 4 for n in names) + 4
    conn = max(1, min(9, (w - base) // 2))
    t = Text()
    starts = []
    for i, nm in enumerate(names):
        starts.append(t.cell_len)
        done, on, idle = i < cur, i == cur, cur < 0
        chip = f" {'✔' if done else i + 1} "
        if done:
            t.append(chip, f"bold {BG} on {GREEN}")
        elif on:
            t.append(chip, f"bold {BG} on {AQUA}")
        else:
            t.append(chip, f"bold {FG if idle else DIM} on {LINE}")
        t.append(" " + nm, f"bold {SELFG}" if on else (GREEN if done else (f"bold {FG}" if idle else FAINT)))
        if i < 2:
            t.append(" " + ("━" if done else "─") * conn + " ", GREEN if done else LINE)
    out = [t]
    if caps:
        c = Text()
        for i, s in enumerate(caps):
            c.append(" " * max(0, starts[i] - c.cell_len))
            c.append(s, FAINT)
        out.append(c)
    return out


# ── the pieces ────────────────────────────────────────────────────────────────
class Logo(Widget):
    """The DOTS logo along the gradient; a shine sweeps it now and then, and
    while it rains on the glass, so does it rain down the letters."""

    DEFAULT_CSS = "Logo { width: 39; height: 7; padding: 1 0 0 3; }"
    DROPS = [(2, 3, 0), (9, 4, 5), (15, 3, 2), (22, 5, 7), (28, 4, 3), (32, 3, 8)]

    def __init__(self) -> None:
        super().__init__()
        self.frame = 0
        self.raining = False

    def tick(self) -> None:
        self.frame += 1
        cyc = self.frame % 70
        if cyc < 20 or self.raining:
            self.refresh()

    def render(self) -> Text:
        width, out = 34, Text()
        cyc = self.frame % 70
        shine = cyc / 18 * 1.4 - 0.2 if cyc < 18 else None
        for y, row in enumerate(LOGO_BIG):
            for x, ch in enumerate(row):
                if ch == " ":
                    out.append(" ")
                    continue
                c = grad(x / (width - 1))
                solid = ch == "█"
                if not solid:
                    c = mix(c, BG, 0.55)
                if shine is not None:
                    d = abs((x + y * 2) / (width + 12) - shine)
                    if d < 0.07:
                        c = mix(c, "#ffffff", 0.5 * (1 - d / 0.07))
                if solid and self.raining:
                    for dx, sp, o in self.DROPS:
                        if x not in (dx, dx + 1):
                            continue
                        dy = y - ((self.frame // sp + o) % 10 - 2)
                        if dy == 0:
                            c = mix(c, "#ffffff", 0.3)
                        elif dy in (-1, -2):
                            c = mix(c, "#ffffff", 0.09)
                out.append(ch, c)
            if y < len(LOGO_BIG) - 1:
                out.append("\n")
        return out


class TopText(Widget):
    DEFAULT_CSS = "TopText { width: 1fr; height: 7; padding: 1 7 0 3; }"

    def __init__(self) -> None:
        super().__init__()
        self.lines: list[Text] = []

    def render(self) -> Text:
        return Text("\n").join(self.lines)


class SideList(Widget):
    """machines, then tools. y=0 is blank (it lines up with the box's border)."""

    DEFAULT_CSS = "SideList { width: 35; height: 1fr; margin: 0 2 0 2; }"

    def __init__(self) -> None:
        super().__init__()
        self.rows: list[tuple[str, Text, str, Text]] = []    # key, glyph, name, right
        self.sel = 0
        self.locked: str | None = None                       # a deploy holds the list on its machine

    @staticmethod
    def y_of(i: int) -> int:
        return 2 + i if i < 4 else 4 + i

    def render(self) -> Text:
        w = self.size.width
        lines = [Text(""), Text("  machines", FAINT)]
        for i, (key, glyph, name, right) in enumerate(self.rows):
            if i == 4:
                lines += [Text(""), Text("  tools", FAINT)]
            on = (key == self.locked) if self.locked else i == self.sel
            dimmed = self.locked is not None and key != self.locked
            t = Text()
            t.append("▌" if on else " ", AQUA)
            t.append(" ")
            t.append_text(Text(glyph.plain, FAINT) if dimmed else glyph)
            t.append(" ")
            t.append(name, FAINT if dimmed else (f"bold {SELFG}" if on else f"bold {FG}"))
            r = Text(right.plain, FAINT) if dimmed else right
            t = lr(t, r + Text("  "), w)
            if on:
                t.stylize(f"on {HL}")
            lines.append(t)
        return Text("\n").join(lines)

    def on_click(self, event: events.Click) -> None:
        if self.locked:
            return
        for i in range(len(self.rows)):
            if self.y_of(i) == event.y:
                self.screen.select(i)
                return


class KeyButton(Static):
    """A bordered button along the bottom of the box: its key in yellow, then
    what it does. The primary one is lit."""

    DEFAULT_CSS = """
    KeyButton { width: auto; height: 3; border: round #504945; padding: 0; margin: 0 1 0 0; }
    KeyButton.primary { border: round #8ec07c; }
    KeyButton:hover { border: round #83a598; }
    """

    def __init__(self, key: str, label: str, primary: bool = False, show: str = ""):
        bg = f" on {HL}" if primary else ""
        super().__init__(Text.assemble((" ", bg), (show or key, f"bold {YELLOW}{bg}"), (" ", bg),
                                       (label, (f"bold {SELFG}" if primary else FG) + bg), (" ", bg)),
                         classes="primary" if primary else "")
        self.key = key

    def on_click(self) -> None:
        self.screen.press(self.key)


class SudoModal(ModalScreen):
    """sudo wants a password — after you've seen what it will do. It's typed
    straight into that command's terminal and never shown, logged or kept."""

    DEFAULT_CSS = """
    SudoModal { align: center middle; background: #1d2021 72%; }
    SudoModal > Vertical { width: 62; height: auto; padding: 1 2 0 2; background: #282828;
                           border: round #8ec07c; border-title-color: #8ec07c; border-title-style: bold; }
    SudoModal Static { background: #282828; }
    SudoModal .gap { margin-bottom: 1; }
    """

    def __init__(self, title: str, summary: Text, user: str, where: str, enter: str, esc: str, retry: bool):
        super().__init__()
        self.title_, self.summary, self.user, self.where = title, summary, user, where
        self.enter, self.esc, self.retry = enter, esc, retry

    def compose(self) -> ComposeResult:
        with Vertical() as v:
            v.border_title = f" {self.title_} "
            yield Static(Text("✘ That wasn't it — try again.", f"bold {RED}") if self.retry else self.summary,
                         classes="gap")
            yield Static(Text.assemble(("sudo password for ", DIM), (self.user, f"bold {FG}"),
                                       (f" {self.where}", DIM)))
            yield Input(password=True)
            yield Static(Text.assemble((self.enter[0], f"bold {YELLOW}"), (f" {self.enter[1]}    ", FG),
                                       ("esc", f"bold {YELLOW}"), (f" {self.esc}", DIM)), classes="gap")
            yield Static(Text(f"typed into sudo {'here' if self.where == 'on this machine' else self.where}"
                              " · never shown, never kept", FAINT), classes="gap")

    def on_mount(self) -> None:
        fade_in(self.query_one(Vertical), 0.15)
        self.query_one(Input).focus()

    def on_input_submitted(self, event: Input.Submitted) -> None:
        self.dismiss(event.value)

    def on_key(self, event: events.Key) -> None:
        if event.key == "escape":
            event.stop()
            self.dismiss(None)


# ── a deploy in progress ──────────────────────────────────────────────────────
@dataclass
class Flow:
    host: H.Host
    mode: str = "build"                # build · review · switch · done · failed
    verb: str = "switch"
    t0: float = field(default_factory=time.monotonic)
    sink: "TuiSink | None" = None
    steps: dict = field(default_factory=dict)     # name → [state, what, t0, t1]
    kept: D.Kept | None = None
    review: D.Review | None = None
    act: D.Activation | None = None
    err: D.BuildResult | None = None
    lines: deque = field(default_factory=lambda: deque(maxlen=400))
    took: float = 0.0
    title: str = ""                    # a failure's headline
    modal: bool = False


class TuiSink:
    """deploy.Sink for the box."""

    def __init__(self, screen: "HomeScreen", flow: Flow):
        self.screen, self.flow = screen, flow
        self.nixlog = None
        self.cancellable = True
        flow.sink = self

    def step(self, name: str, state: str, what: str = "") -> None:
        s = self.flow.steps.setdefault(name, [state, what, time.monotonic(), None])
        s[0], s[1] = state, what or s[1]
        if state == "running":
            s[2] = time.monotonic()
        elif state in ("done", "failed"):
            s[3] = time.monotonic()

    def line(self, text: str) -> None:
        t = plain(text).rstrip()
        if t.strip():
            self.flow.lines.append(t)

    def partial(self, text: str) -> None:
        pass

    def note(self, kind: str, text: str) -> None:
        self.flow.lines.append(text)

    async def ask(self, kind: str, prompt: str) -> str | None:
        return await self.screen.ask(self.flow, kind, prompt)


# ── the screen ────────────────────────────────────────────────────────────────
class HomeScreen(Screen):
    DEFAULT_CSS = """
    HomeScreen { background: #1d2021; }
    #top { height: 8; }
    #row { height: 1fr; margin-bottom: 1; }
    #box { width: 1fr; height: 1fr; margin-right: 3; border: round #504945; padding: 1 2 0 2;
           border-title-color: #8ec07c; border-title-style: bold; border-subtitle-color: #665c54; }
    #pane { height: 1fr; scrollbar-size-vertical: 1; }
    #panetext { width: 1fr; }
    #buttons { height: 3; margin-bottom: 0; }
    #buttons Static.aside { width: auto; height: 3; padding: 1 0 0 1; color: #665c54; }
    """

    def __init__(self) -> None:
        super().__init__()
        self.flow: Flow | None = None
        self.sub: str | None = None                       # "gens" in a machine's generations
        self.gsel = 1
        self.looks: dict[str, D.State] = {}
        self.looked: dict[str, float] = {}
        self.waiting: dict[str, list | None] = {}         # the commits since it was last switched
        self.verdicts: dict[str, D.Verdict] = {}          # …and whether it needs anything
        self.asking = False                               # Nix is working some of them out
        self.ref = ""                                     # the commit the checkout was on (watch_repo)
        self.kept: dict[str, D.Kept | None] = {}
        self.gens: dict[str, list[D.Generation]] = {}
        self.ctl: dict = {}
        self.disk: tuple[int, int] | None = None
        self.button_spec: tuple = ()
        self.toast_text, self.toast_until = "", 0.0

    # layout ───────────────────────────────────────────────────────────────────
    def compose(self) -> ComposeResult:
        with Horizontal(id="top"):
            yield Logo()
            yield TopText()
        with Horizontal(id="row"):
            yield SideList()
            with Vertical(id="box"):
                with VerticalScroll(id="pane"):
                    yield Static(id="panetext")
                yield Horizontal(id="buttons")
        yield Hints()

    @property
    def rows(self) -> list[str]:
        tools = [t for t in TOOLS if t != "Control" or self.has_control()]
        return [h.name for h in H.HOSTS] + tools

    def has_control(self) -> bool:
        return C.have_rain() or C.have_wallpaper() or bool(self.ctl.get("stream"))

    def on_resize(self, event: events.Resize) -> None:
        narrow = event.size.width < 104
        self.query_one(Logo).display = not narrow
        self.query_one(SideList).styles.width = 26 if narrow else 35
        self.query_one(TopText).styles.padding = (1, 7, 0, 32 if narrow else 3)
        self.redraw()

    def on_mount(self) -> None:
        sl = self.query_one(SideList)
        sl.sel = next((i for i, h in enumerate(H.HOSTS) if D.is_here(h)), 0)
        self.redraw()
        fade_in(self.query_one("#row"), 0.25)
        self.set_interval(1 / 8, self.tick)
        self.set_interval(30, self.refresh_data)
        self.ref = D.repo_ref(self.app.repo)
        self.set_interval(2, self.watch_repo)
        self.refresh_data(force=True)

    def on_screen_resume(self) -> None:
        self.app.set_title("system-rebuild")
        self.refresh_data()
        self.redraw()

    def watch_repo(self) -> None:
        """A pull or a commit is looked at as it happens, not at the next look."""
        ref = D.repo_ref(self.app.repo)
        if ref and ref != self.ref:
            self.ref = ref
            self.refresh_data()

    # data ─────────────────────────────────────────────────────────────────────
    @work(exclusive=True, group="home-data")
    async def refresh_data(self, force: bool = False) -> None:
        net = self.app.tailnet
        now = time.monotonic()
        todo = []
        for h in H.HOSTS:
            if h.mode == "stick":
                continue
            due = force or now - self.looked.get(h.name, 0) > (30 if D.is_here(h) else 180)
            reach = D.is_here(h) or (net.peer(h.ssh).state in ("online", "unknown") if net.ok else True)
            if due and reach:
                todo.append(h)
        looks = await asyncio.gather(*(D.look(h) for h in todo))
        for h, st in zip(todo, looks):
            if st.ok or h.name not in self.looks:
                self.looks[h.name] = st
            self.looked[h.name] = now
        key = await D.tree_key(self.app.repo)
        for h in H.HOSTS:
            if h.mode == "stick":
                continue
            st = self.looks.get(h.name) or D.State()
            self.kept[h.name] = D.load_kept(h.name)
            self.waiting[h.name] = await D.waiting(self.app.repo, h, st)
            self.verdicts[h.name] = D.verdict(h, st, key)
        self.ctl = await C.status()
        try:
            du = shutil.disk_usage("/nix/store")
            self.disk = (du.free, du.total)
        except OSError:
            self.disk = None
        self.query_one(Logo).raining = bool((self.ctl.get("rain") or {}).get("raining"))
        self.redraw()
        if not self.asking and not self.flow:
            self.work_out()

    @work(group="home-needs")
    async def work_out(self) -> None:
        """Whatever the look couldn't say needs a rebuild or not, every machine at
        once, each shown as its answer comes. The answer is kept until the repo
        changes (deploy.check)."""
        async def one(h: H.Host) -> None:
            await D.check(self.app.repo, h)
            st = self.looks.get(h.name) or D.State()
            self.verdicts[h.name] = D.verdict(h, st, await D.tree_key(self.app.repo))
            self.redraw()

        todo = [h for h in H.HOSTS if self.need(h.name) == "checking"]
        if not todo or self.asking:
            return
        self.asking = True
        try:
            await asyncio.gather(*(one(h) for h in todo))
        finally:
            self.asking = False
        if any(self.need(h.name) == "checking" for h in todo):
            self.refresh_data()             # the repo moved meanwhile, so ask about it as it is now

    def need(self, name: str) -> str:
        """rebuild · reboot · fine · checking · unsure · "" (deploy.Verdict)."""
        v = self.verdicts.get(name)
        return v.needs if v else ""

    # the frame ────────────────────────────────────────────────────────────────
    def tick(self) -> None:
        self.query_one(Logo).tick()
        if self.flow and self.flow.mode in ("build", "switch"):
            self.redraw()
        elif int(time.monotonic() * 8) % 8 == 0:          # the clock, the toast
            self.draw_top()

    def toast(self, text: str) -> None:
        self.toast_text, self.toast_until = text, time.monotonic() + 3.5
        self.notify(text, timeout=3.5)

    def selected(self) -> str:
        if self.flow:
            return self.flow.host.name
        rows = self.rows
        sl = self.query_one(SideList)
        sl.sel = min(sl.sel, len(rows) - 1)
        return rows[sl.sel]

    def redraw(self) -> None:
        if not self.is_mounted:
            return
        self.draw_top()
        self.draw_list()
        self.draw_box()
        self.draw_hints()

    # top ──────────────────────────────────────────────────────────────────────
    def sentence(self) -> tuple[Text, Text]:
        f = self.flow
        if f:
            h, n = f.host, f.host.name
            if f.modal:
                return (Text.assemble(("● ", YELLOW), (f"{'Sudo' if D.is_here(h) else n} needs {you(h)} password.",
                                                         f"bold {FG}")),
                        Text("It goes straight to sudo; nothing shows it or keeps it.", DIM))
            if f.mode == "build":
                return (Text.assemble((f"{spinner()} ", AQUA), (f"Building {n} here.", f"bold {FG}")),
                        Text(f"Nothing changes on {n} until you've seen what would.", DIM))
            if f.mode == "review":
                if f.review and f.review.same:
                    return (Text.assemble(("✔ ", GREEN), (f"{n} is built, and it's identical to what it runs.",
                                                          f"bold {FG}")), Text("Nothing to switch.", DIM))
                # short, so it fits beside the logo (the box says why, and whose password)
                return (Text.assemble(("◉ ", YELLOW), (f"{n} is built. Here's what would change.", f"bold {FG}")),
                        Text.assemble(("▲ ", ORANGE), ("Next boot is safer this time.", DIM))
                        if f.review and f.review.risks else
                        Text(f"Switching asks for {you(h)} password{'' if D.is_here(h) else f' on {n}'}.", DIM))
            if f.mode == "switch":
                return (Text.assemble((f"{spinner()} ", AQUA),
                                      (f"Setting {n} for its next boot." if f.verb == "boot" else f"Switching {n}.",
                                       f"bold {FG}")),
                        Text("Activating it now." if D.is_here(h) else "Copying what's new, then activating it.", DIM))
            if f.mode == "done" and f.act:
                more = f"Took {took(f.took)}."
                if f.act.kernel_stale and f.verb == "switch":
                    more += " Its new kernel waits for a reboot."
                return Text.assemble(("✔ ", GREEN), (f.act.title + ".", f"bold {FG}")), Text(more, DIM)
            if f.mode == "failed":
                return (Text.assemble(("✘ ", RED), (f.title + ".", f"bold {FG}")),
                        Text("Nothing changed on any machine." if not f.act else
                             "The build is kept; nothing it would change has changed.", DIM))
        need = {w: [h.name for h in H.HOSTS if self.need(h.name) == w] for w in ("rebuild", "reboot", "checking", "unsure")}
        kept = [n for n, k in self.kept.items() if k]
        if need["rebuild"]:
            n, *more = need["rebuild"]
            first = Text.assemble(("▲ ", ORANGE), (f"{n} needs a rebuild.", f"bold {FG}"))
            if more:
                second = f"So {'does' if len(more) == 1 else 'do'} {' and '.join(more)}."
            elif kept:
                second = f"{kept[0]}'s build is kept: ⏎ on it goes straight back to the changes."
            elif need["checking"]:
                second = "Still checking the rest."
            elif need["reboot"]:
                second = f"{need['reboot'][0]} needs a reboot."
            else:
                second = "⏎ on it builds it here, then shows what would change."
            return first, Text(second, DIM)
        if kept:
            return (Text.assemble(("◉ ", YELLOW), (f"{kept[0]} is built and waiting for you.", f"bold {FG}")),
                    Text("⏎ on it goes straight back to the changes.", DIM))
        if need["reboot"]:
            n = need["reboot"][0]
            return (Text.assemble(("▲ ", ORANGE), (f"{n} needs a reboot.", f"bold {FG}")),
                    Text("Its new build starts at the next boot." if self.looks[n].next_boot else
                         "Its new kernel waits for one; everything else is live.", DIM))
        if need["unsure"]:
            return (Text.assemble(("▲ ", ORANGE), (f"Couldn't tell whether {need['unsure'][0]} needs a rebuild.", f"bold {FG}")),
                    Text("Its box says why.", DIM))
        if need["checking"]:
            return (Text.assemble(("◌ ", AQUA), ("Checking what needs a rebuild.", f"bold {FG}")),
                    Text("Nix works them all out at once: ten seconds or more.", DIM))
        if not any(self.need(h.name) for h in H.HOSTS):
            return (Text.assemble(("✔ ", GREEN), ("Nothing to do that I know of.", f"bold {FG}")),
                    Text("" if self.app.repo.path else "There's no checkout here to compare the machines with.", DIM))
        return (Text.assemble(("✔ ", GREEN), ("Everything is up to date.", f"bold {FG}")),
                Text("Building any machine it could reach would change nothing.", DIM))

    def draw_top(self) -> None:
        tt = self.query_one(TopText)
        w = max(20, tt.size.width - 10)
        app = self.app
        st = app.repo_st
        here = Text.assemble((H.THIS.name if H.THIS else "this machine", f"bold {AQUA}"),
                             (f" · {getpass.getuser()}", DIM))
        ver = H.os_version()
        if ver:
            here.append(f" · NixOS {ver}", DIM)
        if st:
            here.append(" · ", DIM)
            here.append(st.branch or "detached", BLUE)
            here.append(" ✔ clean" if not st.dirty else f" ● {st.dirty} uncommitted",
                        GREEN if not st.dirty else YELLOW)
            if st.behind:
                here.append(f" · ↓{st.behind}", ORANGE)
        elif not app.repo.path:
            here.append(" · no checkout · builds github main", DIM)
        a, b = self.sentence()
        right = Text(f"◷ {time.strftime('%H:%M')}", DIM)
        if self.toast_text and time.monotonic() < self.toast_until:
            right = Text.assemble(("▌", GREEN), (f" {self.toast_text} ", FG))
        tt.lines = [lr(Text("system-rebuild", f"bold {FG}"), right, w), cut(here, w), Text(""), cut(a, w), cut(b, w)]
        tt.refresh()

    # list ─────────────────────────────────────────────────────────────────────
    def machine_glyph(self, h: H.Host) -> Text:
        # online green, offline red (as the panel's dots); not looked at yet, grey
        if D.is_here(h):
            return Text("●", f"bold {GREEN}")
        p = self.app.tailnet.peer(h.ssh or h.name)
        # the stick is there to use when it's booted on the tailnet or plugged in here
        if p.state == "online" or (h.mode == "stick" and getattr(self.app, "stick_disk", "")):
            return Text("●", f"bold {GREEN}")
        if p.state == "offline" or h.mode == "stick":
            return Text("●", f"bold {RED}")
        return Text("◌", FAINT)

    def row_right(self, key: str) -> Text:
        f = self.flow
        if f and f.host.name == key:
            word = {"build": f"{spinner()} building {int(self.build_frac() * 100)}%", "review": "◉ review",
                    "switch": f"{spinner()} switching", "done": "✔ done", "failed": "✘ didn't finish"}[f.mode]
            return Text(word, {"build": AQUA, "review": YELLOW, "switch": AQUA, "done": GREEN, "failed": RED}[f.mode])
        h = H.BY_NAME.get(key)
        if h:
            if h.mode == "stick":
                p = self.app.tailnet.peer("apollo")
                return Text("online" if p.state == "online" else "asleep", GREEN if p.state == "online" else FAINT)
            if self.kept.get(key):
                return Text("◉ built", YELLOW)
            need = self.need(key)
            if need == "rebuild":
                return Text("▲ rebuild", f"bold {ORANGE}")
            st = self.looks.get(key)
            if not st or not st.ok:
                p = self.app.tailnet.peer(h.ssh)
                return Text("asleep" if p.state == "offline" else "", FAINT)
            if need == "reboot":
                return Text("▲ reboot", ORANGE)
            return Text({"fine": "up to date", "checking": "checking", "unsure": "couldn't check"}.get(
                need, f"gen {st.generation}"), FAINT)
        if key == "Control":
            r = self.ctl.get("rain") or {}
            return Text("≋ raining", BLUE) if r.get("raining") else Text("dry" if self.ctl.get("rain") is not None
                                                                        else "", FAINT)
        if key == "Maintain":
            return Text(f"{P.human_bytes(self.disk[0])} free", FAINT) if self.disk else Text("")
        if key == "History":
            r = HIST.last()
            return Text.assemble(("✔ " if r.ok else "✘ ", GREEN if r.ok else RED), (P.ago(r.t), FAINT)) if r else Text("")
        return Text("")

    def draw_list(self) -> None:
        sl = self.query_one(SideList)
        rows = []
        for key in self.rows:
            h = H.BY_NAME.get(key)
            glyph = self.machine_glyph(h) if h else Text(TOOL_ICON[key], f"bold {DIM}")
            rows.append((key, glyph, key, self.row_right(key)))
        sl.rows = rows
        sl.locked = self.flow.host.name if self.flow else None
        sl.refresh()

    def select(self, i: int) -> None:
        sl = self.query_one(SideList)
        if self.flow or not 0 <= i < len(self.rows):
            return
        if i != sl.sel:
            sl.sel = i
            self.sub = None
            self.query_one("#pane", VerticalScroll).scroll_home(animate=False)
        self.redraw()

    # box ──────────────────────────────────────────────────────────────────────
    def draw_box(self) -> None:
        box = self.query_one("#box")
        key = self.selected()
        h = H.BY_NAME.get(key)
        w = max(30, box.content_region.width - 1)
        f = self.flow
        if f:
            body, buttons, note = {"build": self.pane_build, "review": self.pane_review, "switch": self.pane_switch,
                                   "done": self.pane_done, "failed": self.pane_failed}[f.mode](f, w)
            title = f"{h.icon}  {key} · " + ("next boot" if f.mode == "switch" and f.verb == "boot" else MODE_WORD[f.mode])
            colour = {"review": mix(LINE, YELLOW, 0.45), "done": mix(LINE, GREEN, 0.55),
                      "failed": mix(LINE, RED, 0.55)}.get(f.mode, mix(LINE, AQUA, 0.55))
            tcol = YELLOW if f.mode == "review" else RED if f.mode == "failed" else AQUA
        elif h:
            body, buttons, note = (self.pane_apollo(w) if h.mode == "stick" else self.pane_machine(h, w))
            title = f"{h.icon}  {key}"
            colour = mix(LINE, ORANGE, 0.5) if self.need(key) in ("rebuild", "reboot") else LINE
            tcol = AQUA
        else:
            body, buttons, note = {"Control": self.pane_control, "Maintain": self.pane_maint,
                                   "History": self.pane_history, "Help": self.pane_help}[key](w)
            title = f"{TOOL_ICON[key]}  {key}"
            colour, tcol = LINE, AQUA
        box.styles.border = ("round", colour)
        box.styles.border_title_color = tcol
        box.border_title = f" {title} "
        box.border_subtitle = f" {note} " if note else ""
        self.query_one("#panetext", Static).update(Group(*body))
        self.set_buttons(buttons)

    def set_buttons(self, spec: list) -> None:
        spec = tuple(tuple(b) for b in spec)
        if spec == self.button_spec:
            return
        self.button_spec = spec
        row = self.query_one("#buttons", Horizontal)
        row.remove_children()
        widgets = []
        for b in spec:
            if b[0] == "aside":
                widgets.append(Static(Text(b[1], FAINT), classes="aside"))
            else:
                key, label, primary = b[0], b[1], b[2] if len(b) > 2 else False
                widgets.append(KeyButton(key, label, primary, show=b[3] if len(b) > 3 else ""))
        row.mount(*widgets)
        row.display = bool(widgets)

    # the panes: each gives (lines, buttons, note) ─────────────────────────────
    def pane_machine(self, h: H.Host, w: int):
        st = self.looks.get(h.name)
        here = D.is_here(h)
        p = self.app.tailnet.peer(h.ssh)
        out: list = []
        if here:
            net = Text.assemble(("● ", AQUA), ("this machine", DIM), (f" · up {P.uptime_text(st.uptime)}" if st and st.uptime else "", DIM))
        elif p.state == "online":
            net = Text.assemble(("● ", GREEN), (f"online · {p.path.split()[0]}", DIM),
                                (f" · up {P.uptime_text(st.uptime)}" if st and st.ok and st.uptime else "", DIM))
        elif p.state == "offline":
            net = Text.assemble(("○ ", FAINT), (f"asleep · {p.seen_text()}", DIM))
        else:
            net = Text.assemble(("◌ ", FAINT), ("not on the tailnet" if p.state == "missing" else "tailscale unavailable", DIM))
        gen = Text(f"generation {st.generation} · {when(st.gen_time)}" if st and st.ok and st.generation else
                   ("generation —" if not (st and st.ok) else ""), DIM)
        out.append(lr(net, gen, w))
        sysl = []
        if st and st.ok:
            if st.os:
                sysl.append(f"NixOS {st.os}")
            if st.kernel:
                sysl.append(f"kernel {st.kernel}")
            if st.failed:
                sysl.append(f"{st.failed} failed unit{'s' if st.failed > 1 else ''}")
            if st.kernel_stale:
                sysl.append("a newer kernel waits for a reboot")
        else:
            sysl.append("can't see what it runs right now" if not here else "")
        out.append(cut(" · ".join(s for s in sysl if s), w, FAINT))
        out.append(Text(""))
        out += stepper(-1, caps=["here · no password", "every package that changes",
                                 "asks your password" if here else f"asks {h.user}'s password"] if w >= 66 else None, w=w)
        out.append(Text(""))
        if self.sub == "gens":
            return self.pane_gens(h, w, out)
        k = self.kept.get(h.name)
        wait = self.waiting.get(h.name)
        need = self.need(h.name)
        what = {"rebuild": (("▲ a rebuild", f"bold {ORANGE}"), (" · building it now would change it", DIM)),
                "reboot": (("▲ a reboot", f"bold {ORANGE}"),
                           (" · its new build starts then" if st and st.next_boot else " · its new kernel waits for it", DIM)),
                "fine": (("✔ nothing", GREEN), (" · building it now would change nothing", DIM)),
                "checking": (("checking", AQUA), (" · ten seconds or so", DIM)),
                "unsure": (("couldn't tell", f"bold {ORANGE}"),)}.get(need, (("can't tell from here", DIM),))
        out.append(lr(Text.assemble(("needs     ", FAINT), *what), Text("◉ built · not switched yet" if k else "", YELLOW), w))
        pad = Text(" " * 10)
        if need == "unsure":
            for line in Text(self.verdicts[h.name].why, RED).wrap(self.app.console, max(20, w - 10))[:3]:
                out.append(Text.assemble(pad, line))
        elif wait and need == "rebuild":
            # what's new in the repo, whoever it's for: the line above says if it matters here
            out.append(Text.assemble(pad, (f"{len(wait)} commit{'s' if len(wait) > 1 else ''} since it was last switched:", DIM)))
            for hsh, msg in wait[:5]:
                out.append(cut(Text.assemble(pad, (f"{hsh}  ", f"bold {YELLOW}"), (msg, DIM)), w))
            if len(wait) > 5:
                out.append(Text.assemble(pad, (f"plus {len(wait) - 5} more", FAINT)))
        elif wait and need == "fine":
            out.append(Text.assemble(pad, ("the commit since it was last switched doesn't change it" if len(wait) == 1 else
                                           f"the {len(wait)} commits since it was last switched don't change it", FAINT)))
        out.append(Text(""))
        usual = HIST.typical(h.name, ("build",))
        spark = HIST.durations(h.name, 16)
        u = Text.assemble(("usually   ", FAINT), (f"builds in {took(usual)}" if usual else "no builds from here yet", FG))
        if spark:
            u.append("  ")
            u.append_text(sparkline(spark, 16))
        out.append(u)
        if st and st.ok and st.gens:
            out.append(Text.assemble(("clean up  ", FAINT), (f"{max(0, st.gens - 1)} old generation"
                                                            f"{'s' if st.gens - 1 != 1 else ''} kept", DIM)))
        buttons = [("enter", "Review the changes" if k else "Build & review", True, "⏎"),
                   ("g", "Generations"), ("x", "Clean up")]
        if not here:
            buttons.append(("s", "SSH"))
        return out, buttons, h.role

    def pane_gens(self, h: H.Host, w: int, out: list):
        gens = self.gens.get(h.name)
        if gens is None:
            out.append(Text(f"{spinner()} reading {h.name}'s generations", DIM))
            return out, [("g", "Back")], h.role
        if not gens:
            out.append(Text("couldn't read its generations", DIM))
            return out, [("g", "Back")], h.role
        self.gsel = max(0, min(self.gsel, len(gens) - 1))
        lo = max(0, min(self.gsel - 3, len(gens) - 8))
        out.append(Text("generations", FAINT))
        for i, g in enumerate(gens[lo:lo + 8], lo):
            on = i == self.gsel
            t = Text.assemble(("▌" if on else " ", AQUA), " ",
                              (f"{g.number:<6}", f"bold {GREEN}" if g.current else (f"bold {SELFG}" if on else FG)),
                              (f"{time.strftime('%d %b %H:%M', time.localtime(g.t)):<14}", DIM),
                              (f"kernel {g.kernel}" if g.kernel else "", FAINT))
            right = Text("● running", GREEN) if g.current else (Text("⏎ boot into it", YELLOW) if on else Text(""))
            t = lr(t, right + Text(" "), w)
            if on:
                t.stylize(f"on {HL}")
            out.append(t)
        out.append(Text(""))
        out.append(Text(f"Booting an older one asks {you(h)} password.", FAINT))
        out.append(Text("It only changes what comes up at the next boot.", FAINT))
        g = gens[self.gsel]
        buttons = [] if g.current else [("enter", f"Boot into {g.number}", True, "⏎")]
        return out, buttons + [("g", "Back")], h.role

    def pane_apollo(self, w: int):
        p = self.app.tailnet.peer("apollo")
        disk = getattr(self.app, "stick_disk", "")
        out = [lr(Text.assemble(("● " if p.state == "online" else "○ ", GREEN if p.state == "online" else FAINT),
                                ("booted · on the tailnet" if p.state == "online" else
                                 f"not booted · {p.seen_text()}", DIM)),
                  Text(f"stick plugged in · {disk}" if disk else "stick not plugged in", FAINT), w),
               Text(""),
               Text("The rescue stick: boot any machine from it to fix or install it.", DIM),
               Text("It joins the tailnet by itself and turns up here as online.", DIM),
               Text("")]
        if not getattr(self.app, "has_apollo", False):
            out.append(Text("The apollo tools live on Sisyphus.", FAINT))
            return out, [], "rescue USB"
        for k, name, d in (("d", "Deploy a machine", "install Asgard or Elektra from the stick"),
                           ("s", "SSH into the stick", "apollo-connect"),
                           ("i", "Put it on the stick", "update the one plugged in, or make one")):
            out.append(cut(Text.assemble((f" {k} ", f"bold {YELLOW} on {LINE}"), ("  ", ""), (f"{name:<21}", f"bold {FG}"),
                                         (d, DIM)), w))
            out.append(Text(""))
        out.append(Text("Installing wipes its disks, so it asks you to type the machine's name.", FAINT))
        return out, [], "rescue USB"

    def pane_control(self, w: int):
        out: list = []
        rain = self.ctl.get("rain")

        def keys(*ks) -> Text:
            t = Text(" " * 16)
            for k, label in ks:
                t.append(f" {k} ", f"bold {YELLOW} on {LINE}")
                t.append(f" {label}   ", FAINT)
            return t

        if rain is not None:
            if rain.get("raining"):
                v = Text.assemble(("raining", BLUE), (f" · {rain.get('preset') or 'custom'} · lightning "
                                                      f"{'on' if rain.get('lightning') else 'off'} · drift "
                                                      f"{'on' if rain.get('drift') else 'off'}", DIM))
            else:
                v = Text.assemble(("dry", DIM), (" · the glass is clear", FAINT))
            out += [Text.assemble(("≋  ", f"bold {DIM}"), (f"{'Rain':<13}", f"bold {FG}"), v),
                    keys(("r", "on/off"), ("1-4", "preset"), ("l", "lightning"), ("d", "drift"), ("f", "flash")),
                    Text("")]
        if self.ctl.get("wallpaper"):
            out += [Text.assemble(("▣  ", f"bold {DIM}"), (f"{'Wallpaper':<13}", f"bold {FG}"), ("skwd", FG),
                                  (" · both screens", DIM)),
                    keys(("w", "open the picker")), Text("")]
        s = self.ctl.get("stream")
        if s:
            for name, key, about, note in (("Wolf", "T", "games on the TV", " · asks your password"),
                                           ("Sunshine", "t", "this desktop, on your phone", "")):
                if not s.get(name.lower()):
                    continue
                on = s.get("on") in (name.lower(), "both")
                out += [Text.assemble(("▶  ", f"bold {DIM}"), (f"{name:<13}", f"bold {FG}"),
                                      ("on" if on else "off", FG if on else DIM), (f" · {about}", DIM)),
                        keys((key, f"{'off' if on else 'on'}{note}")), Text("")]
        if not out:
            out.append(Text("Nothing to control on this machine.", DIM))
        else:
            out.append(Text("The rain's presets never touch its drop size, lightning or drift.", FAINT))
        return out, [], TOOL_NOTE["Control"]

    def pane_maint(self, w: int):
        app = self.app
        st = app.repo_st

        def row(k: str, name: str, val: Text) -> list:
            return [cut(Text.assemble((f" {k} ", f"bold {YELLOW} on {LINE}"), "  ", (f"{name:<18}", f"bold {FG}"), val), w),
                    Text("")]

        out: list = []
        if app.repo.path:
            if st:
                v = Text.assemble((st.branch or "detached", BLUE),
                                  (" ✔ clean" if not st.dirty else f" ● {st.dirty} uncommitted", GREEN if not st.dirty else YELLOW),
                                  (f" · ↑{st.ahead} ↓{st.behind}", DIM))
            else:
                v = Text("—", DIM)
            out += row("g", "Git sync", v)
            age = H.lock_age(app.repo)
            out += row("u", "Update inputs", Text(f"nixpkgs is {P.ago(age).removesuffix(' ago')} old" if age else "—", DIM))
        else:
            out += row("c", "Get the repo", Text("clone it to ~/Dots", DIM))
        if self.disk:
            free, total = self.disk
            v = bar(1 - free / total if total else 0, 12)
            v.append(f"  {P.human_bytes(free)} free", FG)
            v.append(f" of {P.human_bytes(total)}", DIM)
        else:
            v = Text("—", DIM)
        out += row("x", "Clean up", v)
        last = HIST.last("", ("check",))
        out += row("c" if app.repo.path else "C", "Check hosts",
                   Text.assemble(("✔ all evaluate" if last.ok else "✘ some didn't", GREEN if last.ok else RED),
                                 (f" · {P.ago(last.t)}", FAINT)) if last else Text("evaluate every host · builds nothing", DIM))
        if H.THIS and H.THIS.name == "Sisyphus":
            last = HIST.last("", ("books",))
            out += row("k", "Sync books", Text.assemble((f"from {H.BOOKS_HOST}", DIM),
                                                         (f" · last {P.ago(last.t)}" if last else "", FAINT)))
        if app.repo.path:
            out += row("R", "Reset to GitHub", Text.assemble(("overwrite ~/Dots with GitHub's main", DIM),
                                                              (" · asks first", FAINT)))
        out.append(Text("Clean up and reset ask first.", FAINT))
        return out, [], TOOL_NOTE["Maintain"]

    def pane_history(self, w: int):
        runs = HIST.recent(16)[::-1]
        out: list = []
        if not runs:
            out.append(Text("Nothing has run from here yet.", DIM))
        for r in runs:
            what = {"switch": "switched", "boot": "set for next boot", "build": "built"}.get(r.kind, r.kind)
            label = f"{r.host} {what}" if r.host else what
            if not r.ok:
                label = f"{r.host + ' ' if r.host else ''}{r.kind} failed"
            d = " · ".join(x for x in (took(r.took) if r.took else "", r.result if r.result not in (what, "built") else "") if x)
            out.append(lr(Text.assemble((f"{time.strftime('%d %b %H:%M', time.localtime(r.t)):<14}", FAINT),
                                        ("✔ " if r.ok else "✘ ", f"bold {GREEN if r.ok else RED}"), (label, FG)),
                          Text(d, DIM), w))
        out.append(Text(""))
        out.append(Text("From ~/.local/state/system-rebuild, the same file the panel reads.", FAINT))
        return out, [("enter", "Everything", False, "⏎")], TOOL_NOTE["History"]

    def pane_help(self, w: int):
        out = [Text("Deploying is always three steps, in this box:", f"bold {FG}"), Text("")]
        for n, a, b in (("1", "Build", f"on {H.THIS.name if H.THIS else 'this machine'} · no password, and nothing changes anywhere"),
                        ("2", "Review", "every package that changes · the kernel is called out"),
                        ("3", "Switch", "or set it for the next boot · only now does it ask for a password")):
            out.append(cut(Text.assemble((f"  {n} ", f"bold {AQUA}"), (f"{a:<9}", f"bold {FG}"), (b, DIM)), w))
        out += [Text(""), Text("esc at the review keeps the build, so ⏎ later goes straight back to it.", DIM),
                Text("So does closing the password box.", DIM), Text("")]
        keys = Text()
        for k, l in (("↑↓", "move"), ("⏎", "build & review"), ("1-4", "machines"), ("ctrl+p", "jump to anything"),
                     ("q", "quit")):
            keys.append(f" {k} ", f"bold {YELLOW} on {LINE}")
            keys.append(f" {l}   ", DIM)
        out += [cut(keys, w), Text(""),
                Text("The bar's rebuild button opens the same thing as a panel.", FAINT),
                Text("From the shell: system-rebuild rock Asgard · system-rebuild help", FAINT)]
        return out, [("enter", "All the help pages", False, "⏎")], TOOL_NOTE["Help"]

    # the deploy panes ─────────────────────────────────────────────────────────
    def build_frac(self) -> float:
        f = self.flow
        log = f.sink.nixlog if f and f.sink else None
        if f and f.mode != "build":
            return 1.0
        if log is None:
            return 0.0
        fr = log.fraction()
        return 0.04 if log.phase == "evaluating" else max(0.05, min(0.97, fr))

    def step_rows(self, f: Flow, rows: list[tuple[str, str, str, str]], w: int) -> list[Text]:
        """rows: (name, state, what, took) → ✔/⠋/· lines."""
        out = []
        for name, state, what, t in rows:
            g = {"done": ("✔", GREEN), "running": (spinner(), AQUA), "failed": ("✘", RED)}.get(state, ("·", FAINT))
            left = Text.assemble((g[0] + " ", f"bold {g[1]}"),
                                 (f"{name:<10}", f"bold {FG}" if state == "running" else (FG if state == "done" else FAINT)),
                                 what if isinstance(what, Text) else Text(what, DIM if state == "done" else
                                                                          (FG if state == "running" else FAINT)))
            out.append(lr(left, Text(t if state == "done" else "", FAINT), w))
        return out

    def pane_build(self, f: Flow, w: int):
        h = f.host
        log = f.sink.nixlog if f.sink else None
        p = self.build_frac()
        usual = HIST.typical(h.name, ("build",))
        el = time.monotonic() - f.t0
        out = stepper(0, w=w) + [Text("")]
        head = Text(f"Building {h.name} here on {H.THIS.name if H.THIS else 'this machine'}", f"bold {FG}")
        right = Text.assemble((f"{took(el)}" + (f" of about {took(usual)}" if usual else ""), DIM),
                              (f"   {int(p * 100)}%", f"bold {AQUA}"))
        out += [lr(head, right, w), bar(p, w, glint=(time.monotonic() * 0.4) % 1.2), Text("")]
        phase = log.phase if log else "evaluating"
        ev = "done" if phase != "evaluating" else "running"
        if log and phase != "evaluating":
            fetch_state = "done" if log.transfers_expected == log.transfers_done else "running"
            fetch_what = (f"{log.transfers_done}/{log.transfers_expected} paths from the cache"
                          + (f" · {P.human_bytes(log.bytes_done)}" if log.bytes_done else "")
                          if log.transfers_expected else "nothing to fetch")
            builds = (f"{log.builds_done}/{log.builds_expected} derivations" if log.builds_expected
                      else "nothing to build · it's all in the store")
            run = sorted(log.running_builds, key=lambda b: b.started)
            what = Text(builds, FG)
            if run:
                what.append("  " + run[-1].name, YELLOW)
            build_state = "done" if phase == "done" else "running"
        else:
            fetch_state, fetch_what, build_state, what = "", "", "", Text("")
        cmp_state = self.flow.steps.get("compare", [""])[0]
        out += self.step_rows(f, [("evaluate", ev, h.key, took(log.build_started - log.started) if log and log.build_started else ""),
                                  ("fetch", fetch_state, fetch_what, ""),
                                  ("build", build_state, what, ""),
                                  ("compare", cmp_state, f"with what {h.name} runs", "")], w)
        out.append(Text(""))
        tail: list[str] = []
        if log:
            tail = [b.last_line for b in sorted(log.running_builds, key=lambda b: b.started) if b.last_line][-4:]
            if not tail:
                d = log.detail(stale_after=6.0)
                tail = [d] if d else []
        for i, l in enumerate(tail):
            out.append(cut(Text(l, DIM if i == len(tail) - 1 else FAINT), w))
        out += [Text("")] * max(0, 4 - len(tail))
        out.append(Text(f"Nothing on {h.name} changes until you've read the changes.", FAINT))
        return out, [("escape", "Stop", False, "esc")], f"usually {took(usual)}" if usual else "a first build"

    def pane_review(self, f: Flow, w: int):
        h, rv, k = f.host, f.review, f.kept
        out = stepper(1, w=w) + [Text("")]
        if rv is None:
            out.append(Text(f"{spinner()} comparing with what {h.name} runs", DIM))
            return out, [], ""
        note = f"built in {took(k.took)}" if k else ""
        if rv.same:
            out += [Text(f"✔ Identical to what {h.name} runs.", f"bold {GREEN}"),
                    Text("Nothing to switch: it was all in the store." if k and k.took < 30 else
                         "Nothing to switch.", DIM)]
            return out, [("enter", "Done", True, "⏎")], note
        counts = Text()
        for kind, word in (("U", "upgraded"), ("D", "downgraded"), ("A", "added"), ("R", "removed"), ("C", "changed")):
            if rv.counts.get(kind):
                counts.append(f"{KIND[kind][0]}{rv.counts[kind]} {word}", f"bold {KIND[kind][1]}")
                counts.append("  ")
        size = Text(f"closure {rv.size_diff}" if rv.size_diff else "", DIM)
        if rv.size_old and rv.size_new:
            size = Text(f"{rv.size_old} → {rv.size_new}", DIM)
        if rv.risks:
            # before the list, where it can't be missed: each reason's headline
            # over its sentence (deploy.py's live_risks), and ⏎ becomes Next boot
            out.append(Text.assemble(("▲ ", ORANGE), ("Next boot is safer this time", f"bold {ORANGE}")))
            for r in rv.risks:
                out += [Padding(Text(r.what, f"bold {FG}"), (0, 0, 0, 2)), Padding(Text(r.why, DIM), (0, 0, 0, 2))]
            out.append(Text(""))
        out += [lr(counts, size, w), Text("")]
        if not rv.readable:
            out.append(Text(f"No package list: {rv.note}.", DIM))
        for r in rv.rows:
            g, col = KIND[r.kind]
            name = cut(Text(r.name, FG), 24)
            t = Text.assemble((g + " ", f"bold {col}"), name, " " * (24 - name.cell_len))
            if r.kind in "UD":                     # the build's side wears the colour
                t.append_text(Text.assemble((f"{r.old:<12}", DIM), ("→  ", col), (r.new, f"bold {col}")))
            elif r.kind == "A":
                t.append_text(Text.assemble((f"{'—':<12}", FAINT), ("   ", ""), (r.new or "added", f"bold {col}")))
            elif r.kind == "R":
                t.append_text(Text.assemble((f"{r.old:<12}", DIM), ("   ", ""), ("removed", f"bold {col}")))
            else:
                t.append("same version, rebuilt", FAINT)
            out.append(lr(t, Text(r.note, ORANGE if r.kind == "U" else FAINT), w))
        if rv.config:
            # dix only knows names and versions, so a config change — a unit, a
            # start script, /etc, a generated JSON — shows up as nothing at all.
            # Most changes in this repo are that kind, and a review that says
            # "0 packages" for them reads as "your edit didn't land".
            out.append(Text(""))
            if rv.rows:
                out.append(Text(f"Rebuilt with no version change ({len(rv.config)}):", DIM))
            else:
                out += [Text("No package changed version — this is a config change.", f"bold {FG}"),
                        Text(f"{len(rv.config)} things were rebuilt. What they are:", DIM)]
            for n in rv.config[:10]:
                out.append(Padding(Text(n, FG if n not in D.PLUMBING else FAINT), (0, 0, 0, 2)))
            if len(rv.config) > 10:
                out.append(Padding(Text(f"and {len(rv.config) - 10} more", FAINT), (0, 0, 0, 2)))
        if rv.commits:
            # one a line, whole: three on one line cut each subject at 28
            # characters with an ellipsis, which reads as text that didn't fit
            out.append(Text(""))
            for i, (hsh, msg) in enumerate(rv.commits[:3]):
                out.append(cut(Text.assemble(("from  " if i == 0 else "      ", FAINT), (hsh, YELLOW), (f" {msg}", DIM)), w))
            if len(rv.commits) > 3:
                out.append(Text(f"      plus {len(rv.commits) - 3} more", FAINT))
        elif k and k.dirty:
            out += [Text(""), Text(f"from  {k.rev or 'the checkout'} + {k.dirty} uncommitted change"
                                   f"{'s' if k.dirty > 1 else ''}", FAINT)]
        first, second = (("enter", "Next boot", True, "⏎"), ("s", "Switch now")) if rv.risks else \
                        (("enter", "Switch now", True, "⏎"), ("b", "Next boot"))
        buttons = [first, second, ("escape", "Not now", False, "esc"), ("aside", f"asks {you(h)} password")]
        return out, buttons, note

    def pane_switch(self, f: Flow, w: int):
        h = f.host
        boot = f.verb == "boot"
        el = time.monotonic() - f.t0
        out = stepper(2, f.verb, w=w) + [Text("")]
        steps = f.steps
        names = (["copy"] if not D.is_here(h) else []) + (["boot"] if boot else ["activate"])
        done = sum(1 for n in names if steps.get(n, [""])[0] == "done")
        p = min(0.97, (done + 0.5) / len(names))
        out += [lr(Text(f"Setting {h.name} for its next boot" if boot else f"Switching {h.name}", f"bold {FG}"),
                   Text.assemble((took(el), DIM), (f"   {int(p * 100)}%", f"bold {AQUA}")), w),
                bar(p, w, glint=(time.monotonic() * 0.4) % 1.2), Text("")]
        rows = []
        for n in names:
            s = steps.get(n, ["", "", 0, None])
            t = took((s[3] or time.monotonic()) - s[2]) if s[0] == "done" else ""
            what = {"copy": s[1] or f"what's new, to {h.name}",
                    "activate": "restart what changed",
                    "boot": "make it the default boot entry"}[n]
            rows.append((n, s[0], what, t))
        out += self.step_rows(f, rows, w)
        out.append(Text(""))
        units = self.units_from(f)
        for label, us, col in (("stopping", units["stopped"], DIM), ("restarting", units["restarted"], FG),
                               ("starting", units["started"], GREEN)):
            if us:
                out.append(cut(Text.assemble((f"  {label:<12}", FAINT), ("  ".join(us), col)), w))
        tail = [l for l in list(f.lines)[-3:]]
        if not any(units.values()):
            for i, l in enumerate(tail):
                out.append(cut(Text(l, DIM if i == len(tail) - 1 else FAINT), w))
        out.append(Text(""))
        out.append(Text("Activation can't be stopped halfway, and it's quick.", FAINT))
        return out, [], "about a minute" if D.is_here(h) else "copying, then activating"

    @staticmethod
    def units_from(f: Flow) -> dict[str, list[str]]:
        """The units the activation has named so far (deploy.Activation
        collects them too, but only hands them over at the end)."""
        out = {"stopped": [], "restarted": [], "started": [], "failed": []}
        for l in f.lines:
            for rx, kind in D._UNITS:
                m = rx.match(l.strip())
                if m:
                    out[kind] += [u.strip() for u in m.group(1).split(",") if u.strip()]
        return out

    def pane_done(self, f: Flow, w: int):
        h, act, rv, k = f.host, f.act, f.review, f.kept
        boot = f.verb == "boot"
        out = stepper(3, f.verb, w=w) + [Text("")]
        out.append(lr(Text("✔ " + act.title, f"bold {GREEN}"), Text(f"took {took(f.took)}", DIM), w))
        out.append(Text(""))
        tiles = [("built", f"{k.built} built" if k and k.built else "nothing built",
                  f"{k.fetched if k else 0} fetched"),
                 # With no package change there can still be a config one, and
                 # "0 packages" alone reads as "nothing happened" — say which.
                 ("changes",
                  D.counts_text(rv.counts) if rv and rv.counts
                  else (str(len(rv.config)) if rv and rv.config else "–"),
                  f"{sum(rv.counts.values())} packages" if rv and rv.counts
                  else ("rebuilt, no version moved" if rv and rv.config else "")),
                 ("closure", rv.size_new if rv and rv.size_new else "–", rv.size_diff if rv else ""),
                 ("generation", str(act.gen_after or "–"), f"was {act.gen_before}" if act.gen_before else "")]
        tw = max(14, (w - 3) // 4)
        top, mid, low, bot = Text(), Text(), Text(), Text()
        for title, v, s in tiles:
            inner = tw - 2
            head = f"─ {title} "
            top.append("╭" + head + "─" * max(0, inner - len(head)) + "╮ ", LINE)
            mid.append_text(Text.assemble(("│ ", LINE), cut(Text(v, f"bold {FG}"), inner - 2),
                                          " " * max(0, inner - 2 - min(len(v), inner - 2)), (" │ ", LINE)))
            low.append_text(Text.assemble(("│ ", LINE), cut(Text(s, DIM), inner - 2),
                                          " " * max(0, inner - 2 - min(len(s), inner - 2)), (" │ ", LINE)))
            bot.append("╰" + "─" * inner + "╯ ", LINE)
        out += [top, mid, low, bot, Text("")]
        if boot:
            out.append(Text(f"Nothing on {h.name} has changed yet: the new generation and its kernel come up "
                            "together at the next boot.", DIM))
            out.append(Text("Restart it when nobody's in the middle of something.", FAINT))
        else:
            units = act.restarted + act.started
            line, label = Text(), "restarted  "
            for u in units:
                if line.cell_len and line.cell_len + len(u) + 3 > w - 11:
                    out.append(Text.assemble((label, FAINT), line))
                    line, label = Text(), " " * 11
                if line.cell_len:
                    line.append(" · ", FAINT)
                line.append(u, DIM)
            if line.cell_len:
                out.append(Text.assemble((label, FAINT), line))
            if act.failed:
                out.append(cut(Text.assemble(("✘ failed   ", f"bold {RED}"), (" · ".join(act.failed), FG)), w))
            if act.kernel_stale:
                kern = f"kernel {rv.kernel[1]}" if rv and rv.kernel else "the new kernel"
                out.append(Text.assemble((f"▲ {kern} waits for a reboot", f"bold {ORANGE}"),
                                         (" · everything else is live", DIM)))
        # A reboot is the next step after Next boot, and the fix for a kernel that
        # waits; after a plain switch it's there but not the point. It asks first.
        buttons = [("enter", "Done", True, "⏎"), ("r", f"Reboot {h.name}")]
        return out, buttons, h.role

    def pane_failed(self, f: Flow, w: int):
        h = f.host
        out = stepper(0 if not f.act else 2, f.verb, w=w) + [Text("")]
        out.append(Text("✘ " + f.title, f"bold {RED}"))
        if f.err:
            for e in f.err.errors[:3]:
                for l in e.splitlines()[:4]:
                    out.append(cut(Text(l, FG), w))
            if f.err.log_tail:
                out += [Text(""), Text("the build's last lines", FAINT)]
                out += [cut(Text(l, DIM), w) for l in f.err.log_tail[-10:]]
            out += [Text(""), Text(f"Nothing changed on {h.name} or anywhere else.", FAINT)]
            return out, [("enter", "Back", True, "⏎"), ("b", "Build again")], "nothing changed"
        out.append(Text(f.act.nxt if f.act else "", DIM))
        out += [Text(""), Text("what it said", FAINT)] + [cut(Text(l, DIM), w) for l in list(f.lines)[-10:]]
        return out, [("enter", "Back to the changes", True, "⏎")], "the build is kept"

    # hints ───────────────────────────────────────────────────────────────────
    def draw_hints(self) -> None:
        hints = self.query_one(Hints)
        if self.flow:
            hints.keys = (("↑↓", "scroll the changes"),) if self.flow.mode == "review" else ()
        elif self.sub == "gens":
            hints.keys = (("↑↓", "pick a generation"), ("⏎", "boot into it"), ("g", "back"))
        else:
            hints.keys = (("↑↓", "move"), ("1-4", "machines"), ("ctrl+p", "jump to anything"), ("?", "help"),
                          ("q", "quit"))

    # keys ─────────────────────────────────────────────────────────────────────
    def press(self, key: str) -> None:
        """A key, or a click on a button that shows it."""
        f = self.flow
        if f:
            self.flow_key(f, key)
            return
        name = self.selected()
        h = H.BY_NAME.get(name)
        if self.sub == "gens" and h:
            self.gens_key(h, key)
        elif h and h.mode == "stick":
            self.apollo_key(key)
        elif h:
            self.machine_key(h, key)
        else:
            {"Control": self.control_key, "Maintain": self.maint_key, "History": self.history_key,
             "Help": self.help_key}[name](key)

    def on_key(self, event: events.Key) -> None:
        k = event.key
        f = self.flow
        pane = self.query_one("#pane", VerticalScroll)
        if not f and self.sub != "gens":
            sl = self.query_one(SideList)
            if k in ("up", "k"):
                self.select(sl.sel - 1)
            elif k in ("down", "j"):
                self.select(sl.sel + 1)
            elif k in ("1", "2", "3", "4") and not (self.selected() == "Control" and self.ctl.get("rain") is not None):
                self.select(int(k) - 1)
            elif k in ("ctrl+p", "slash", "colon"):
                self.app.jump()
            elif k == "question_mark":
                self.app.do_action("help:basics")
            elif k == "q":
                self.app.exit()
            elif k in ("pageup", "pagedown"):
                (pane.scroll_page_up if k == "pageup" else pane.scroll_page_down)()
            else:
                self.press(k)
                return
        elif f and f.mode == "review" and k in ("up", "down", "k", "j", "pageup", "pagedown"):
            {"up": pane.scroll_up, "k": pane.scroll_up, "down": pane.scroll_down, "j": pane.scroll_down,
             "pageup": pane.scroll_page_up, "pagedown": pane.scroll_page_down}[k]()
        elif k == "q" and not f:
            self.app.exit()
        else:
            self.press(k)
            return
        event.stop()

    def machine_key(self, h: H.Host, key: str) -> None:
        if key == "enter":
            k = self.kept.get(h.name)
            if k:
                self.open_review(h, k)
            else:
                self.start_build(h)
        elif key == "g":
            self.sub, self.gsel = "gens", 1
            self.gens.pop(h.name, None)
            self.load_gens(h)
            self.redraw()
        elif key == "x":
            self.app.do_action(f"job:gc:{h.name}")
        elif key == "s" and not D.is_here(h):
            self.app.do_action(f"ssh:{h.name}")

    def gens_key(self, h: H.Host, key: str) -> None:
        gens = self.gens.get(h.name) or []
        if key in ("up", "k"):
            self.gsel = max(0, self.gsel - 1)
        elif key in ("down", "j"):
            self.gsel = min(len(gens) - 1, self.gsel + 1)
        elif key in ("g", "escape", "left"):
            self.sub = None
        elif key == "enter" and gens and not gens[self.gsel].current:
            self.boot_gen(h, gens[self.gsel].number)
        self.redraw()

    def apollo_key(self, key: str) -> None:
        if not getattr(self.app, "has_apollo", False):
            return
        if key == "d":
            self.app.do_action("go:apollo-deploy")
        elif key in ("s", "i"):
            self.app.do_action({"s": "out:apollo-connect", "i": "out:apollo-install"}[key])

    def control_key(self, key: str) -> None:
        rain = self.ctl.get("rain")
        if rain is not None and key in ("r", "1", "2", "3", "4", "l", "d", "f"):
            if key == "r":
                argv = ["rainglass", "toggle"]
            elif key in "1234":
                argv = ["rainglass", "preset", C.PRESETS[int(key) - 1]]
            elif key == "l":
                argv = ["rainglass", "set", "lightning", "off" if rain.get("lightning") else "on"]
            elif key == "d":
                argv = ["rainglass", "set", "drift", "off" if rain.get("drift") else "on"]
            else:
                argv = ["rainglass", "flash"]
            self.run_quiet(argv)
        elif key == "w" and self.ctl.get("wallpaper"):
            self.run_quiet(["skwd-wall-v2"], detach=True)
        elif key in ("t", "T") and self.ctl.get("stream"):
            which, s = {"t": "sunshine", "T": "wolf"}[key], self.ctl["stream"]
            if s.get(which):
                self.set_stream(which, s.get("on") not in (which, "both"))

    def maint_key(self, key: str) -> None:
        repo = bool(self.app.repo.path)
        act = {"g": "job:sync", "u": "job:update", "x": "job:gc", "R": "job:reset", "k": "job:books",
               "c": "job:check" if repo else "job:clone", "C": "job:check"}.get(key)
        if not act or (not repo and key in ("g", "u", "R")):
            return
        if key == "k" and not (H.THIS and H.THIS.name == "Sisyphus"):
            return
        self.app.do_action(act)

    def history_key(self, key: str) -> None:
        if key == "enter":
            self.app.do_action("go:history")

    def help_key(self, key: str) -> None:
        if key == "enter":
            self.app.do_action("go:help")

    # the little commands ──────────────────────────────────────────────────────
    @work(group="quiet")
    async def run_quiet(self, argv: list[str], detach: bool = False) -> None:
        if detach:
            try:
                await asyncio.create_subprocess_exec(*argv, stdin=asyncio.subprocess.DEVNULL,
                                                     stdout=asyncio.subprocess.DEVNULL,
                                                     stderr=asyncio.subprocess.DEVNULL, start_new_session=True)
            except OSError as e:
                self.toast(f"{argv[0]}: {e.strerror}")
            return
        rc, out, err = await P.run(argv, timeout=10)
        if rc != 0:
            self.toast((err or out).strip().splitlines()[-1][:60] if (err or out).strip() else f"{argv[0]} failed")
        await asyncio.sleep(0.4)
        self.ctl = await C.status()
        self.query_one(Logo).raining = bool((self.ctl.get("rain") or {}).get("raining"))
        self.redraw()

    @work(exclusive=True, group="gens")
    async def load_gens(self, h: H.Host) -> None:
        self.gens[h.name] = await D.generations(h)
        cur = next((i for i, g in enumerate(self.gens[h.name]) if g.current), 0)
        self.gsel = min(len(self.gens[h.name]) - 1, cur + 1)
        self.redraw()

    # asking ───────────────────────────────────────────────────────────────────
    async def ask(self, flow: Flow, kind: str, prompt: str) -> str | None:
        loop = asyncio.get_running_loop()
        fut = loop.create_future()
        h = flow.host
        if kind == "password":
            retry = "try again" in (flow.lines[-1].lower() if flow.lines else "")
            title, summary, enter, esc = self.modal_text(flow)
            where = "on this machine" if D.is_here(h) else f"on {h.name}"
            user = getpass.getuser() if D.is_here(h) else h.user
            screen = SudoModal(title, summary, user, where, enter, esc, retry)
        else:
            screen = ChoiceModal(prompt, [("yes", "Yes"), ("no", "No")], AQUA)
        flow.modal = True
        self.draw_top()
        self.app.push_screen(screen, callback=lambda r: fut.done() or fut.set_result(r))
        self.app.alert("system-rebuild", f"{h.name} needs a password", True)
        try:
            return await fut
        finally:
            flow.modal = False
            self.draw_top()

    def modal_text(self, f: Flow) -> tuple[str, Text, tuple[str, str], str]:
        h, rv = f.host, f.review
        kind = getattr(f, "job", "deploy")
        if kind == "reboot":
            return (f"Reboot {h.name}", Text.assemble(("restarts it", FG), (" · back in about a minute", DIM)),
                    ("⏎", "reboot"), "cancel")
        if kind == "bootgen":
            return (f"Boot {h.name} into {f.title}", Text.assemble((f"generation {f.title}", f"bold {FG}"),
                                                                   (f" comes up the next time {h.name} starts", DIM)),
                    ("⏎", "set it"), "cancel")
        if kind == "stream":
            return ("Streaming", Text.assemble((f"{f.title}", f"bold {FG}"), (" · until the next boot", DIM)),
                    ("⏎", "go ahead"), "cancel")
        # A config-only change counts too, or this confirmation says "0 changes"
        # about a switch that does plenty (deploy.py's rebuilt()).
        n = sum(rv.counts.values()) if rv else 0
        if rv and not n:
            n = len(rv.config)
        g = rv.generation if rv else None
        s = Text.assemble((f"{n} change{'s' if n != 1 else ''}", f"bold {FG}"),
                          (f" · generation {g} → {g + 1}" if g else "", DIM),
                          (" · nothing restarts now" if f.verb == "boot" else "", FAINT))
        return ((f"{h.name} at next boot" if f.verb == "boot" else f"Switch {h.name}"), s,
                ("⏎", "set it" if f.verb == "boot" else "switch"), "back to the changes")

    # from elsewhere (the jump palette, a job's card) ─────────────────────────
    def select_name(self, name: str) -> None:
        if name in self.rows and not self.flow:
            self.select(self.rows.index(name))

    def deploy(self, h: H.Host) -> None:
        """Build & review H — or, if its build is kept, straight to the changes."""
        if self.flow:
            if self.flow.host is not h:
                self.toast(f"{self.flow.host.name} is {MODE_WORD[self.flow.mode]} — finish that first")
            return
        self.select_name(h.name)
        k = D.load_kept(h.name)
        if k:
            self.open_review(h, k)
        else:
            self.start_build(h)

    def show_gens(self, h: H.Host) -> None:
        if self.flow:
            return
        self.select_name(h.name)
        self.machine_key(h, "g")

    # the deploy ──────────────────────────────────────────────────────────────
    def start_build(self, h: H.Host) -> None:
        self.flow = Flow(h)
        self.sub = None
        self.app.set_title(f"building {h.name}")
        self.run_build(self.flow)
        self.redraw()

    @work(exclusive=True, group="deploy")
    async def run_build(self, f: Flow) -> None:
        sink = TuiSink(self, f)
        t0 = time.time()
        try:
            res = await D.build(sink, self.app.repo, f.host)
        except asyncio.CancelledError:
            D.record("build", f.host, False, t0, time.monotonic() - f.t0, "stopped")
            self.flow = None
            self.toast("Stopped — nothing changed")
            self.redraw()
            raise
        if not res.ok:
            D.record("build", f.host, False, t0, time.monotonic() - f.t0, "build failed")
            f.mode, f.err, f.title = "failed", res, f"{f.host.name} didn't build"
            self.app.alert("system-rebuild", f.title, False)
            self.redraw()
            return
        sink.step("compare", "running")
        f.kept = res.kept
        rv = await D.review(self.app.repo, f.host, res.kept)
        sink.step("compare", "done")
        D.record("build", f.host, True, t0, res.kept.took, "identical" if rv.same else "built", res.kept, rv)
        if rv.same:
            D.discard(f.host.name)
        f.review, f.mode = rv, "review"
        self.kept[f.host.name] = None if rv.same else res.kept
        self.app.set_title(f"{f.host.name} · review")
        self.app.alert("system-rebuild", f"{f.host.name} is built — here's what would change", True)
        self.query_one("#pane", VerticalScroll).scroll_home(animate=False)
        self.redraw()

    def open_review(self, h: H.Host, k: D.Kept) -> None:
        self.flow = Flow(h, mode="review", kept=k)
        self.flow.sink = None
        self.sub = None
        self.load_review(self.flow)
        self.redraw()

    @work(exclusive=True, group="deploy")
    async def load_review(self, f: Flow) -> None:
        rv = await D.review(self.app.repo, f.host, f.kept)
        if self.flow is not f:
            return
        f.review = rv
        if rv.same:
            D.discard(f.host.name)
            self.kept[f.host.name] = None
        self.redraw()

    def flow_key(self, f: Flow, key: str) -> None:
        if f.mode == "build" and key == "escape":
            self.workers.cancel_group(self, "deploy")
        elif f.mode == "review" and f.review:
            if f.review.same and key in ("enter", "escape"):
                self.finish()
            elif not f.review.same and key == "enter":    # the highlighted one: Next boot when it's safer
                self.start_activate(f, "boot" if f.review.risks else "switch")
            elif not f.review.same and key in ("b", "s"):
                self.start_activate(f, "boot" if key == "b" else "switch")
            elif key == "escape":
                self.kept[f.host.name] = f.kept
                self.toast(f"{f.host.name}'s build is kept")
                self.finish()
        elif f.mode == "done":
            if key in ("enter", "escape"):
                self.finish()
            elif key == "r":
                self.reboot(f.host)
        elif f.mode == "failed":
            if key in ("enter", "escape"):
                if f.act and f.kept:                      # an activation failed: back to its review
                    f.mode, f.act = "review", None
                    self.redraw()
                else:
                    self.finish()
            elif key == "b" and not f.act:
                self.flow = None
                self.start_build(f.host)

    def finish(self) -> None:
        self.flow = None
        self.app.set_title("system-rebuild")
        self.app.refresh_state()
        self.refresh_data(force=True)
        self.redraw()

    def start_activate(self, f: Flow, verb: str) -> None:
        f.verb, f.mode, f.t0 = verb, "switch", time.monotonic()
        f.steps, f.lines = {}, deque(maxlen=400)
        self.run_activate(f)
        self.redraw()

    @work(exclusive=True, group="deploy")
    async def run_activate(self, f: Flow) -> None:
        sink = TuiSink(self, f)
        self.app.set_title(f"{'switching' if f.verb == 'switch' else 'setting next boot'} · {f.host.name}")
        t0 = time.time()
        act = await D.activate(sink, self.app.repo, f.host, f.kept, f.verb)
        f.took = time.monotonic() - f.t0
        f.act = act
        D.record(f.verb, f.host, act.ok, t0, f.took,
                 ("switched" if f.verb == "switch" else "boot set") if act.ok else "activation failed", f.kept, f.review)
        if act.ok:
            f.mode = "done"
            self.kept[f.host.name] = None
            self.looked.pop(f.host.name, None)
            self.app.alert("system-rebuild", act.title, True)
        elif "closed the password box" in act.title:
            f.mode, f.act = "review", None              # back to the changes; the build is kept
            self.toast("Not switched — the build is kept")
        else:
            f.mode, f.title = "failed", act.title
            self.app.alert("system-rebuild", act.title, False)
        self.app.set_title("system-rebuild")
        self.redraw()

    # reboot, a generation, streaming ─────────────────────────────────────────
    @work(group="side")
    async def reboot(self, h: H.Host) -> None:
        # Always asked, this machine or another: r sits beside Done after every
        # deploy, and a stray key mustn't take a machine down — least of all
        # one someone else is using.
        fut = asyncio.get_running_loop().create_future()
        self.app.push_screen(ChoiceModal(f"Reboot {h.name} now?", [("no", "Not now"), ("go", "Reboot")], RED,
                                         detail="Anything unsaved on this machine is lost." if D.is_here(h) else
                                         f"Whatever {h.name} is doing stops for a minute or two.", danger=True),
                             callback=lambda r: fut.done() or fut.set_result(r))
        if await fut != "go":
            return
        f = Flow(h, mode="switch")
        f.job = "reboot"                                       # type: ignore[attr-defined]
        ok = await D.reboot(TuiSink(self, f), h)
        self.toast(f"{h.name} is rebooting" if ok else f"{h.name} didn't reboot")
        if ok:
            self.finish()

    @work(group="side")
    async def boot_gen(self, h: H.Host, number: int) -> None:
        f = Flow(h, mode="switch", title=str(number))
        f.job = "bootgen"                                      # type: ignore[attr-defined]
        ok = await D.boot_generation(TuiSink(self, f), h, number)
        self.toast(f"{h.name} boots generation {number} next time" if ok else "That didn't take")
        if ok:
            self.sub = None
            HIST.record(HIST.Run(kind="boot", host=h.name, ok=True, t=time.time(), result=f"generation {number}"))
        self.redraw()

    @work(group="side")
    async def set_stream(self, which: str, on: bool) -> None:
        name = which.title()
        f = Flow(H.THIS or H.HOSTS[0], mode="switch", title=f"{name} {'starts' if on else 'stops'}")
        f.job = "stream"                                       # type: ignore[attr-defined]
        ok = await C.set_stream(TuiSink(self, f), which, on)
        self.toast(f"{name} is {'on' if on else 'off'}" if ok else f"{name} didn't {'start' if on else 'stop'}")
        self.ctl = await C.status()
        self.redraw()
