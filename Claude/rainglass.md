# Rainglass: rain on the glass, over the wallpaper

**Module:** `Modules/Desktop/rainglass.nix` (`nixosModules.rainglass`)
**Files:** `Resources/Rainglass/`
**Used on:** Sisyphus only
**Toggle:** `Mod+Shift+R` → `rainglass toggle`
**At login:** on (`my.rainglass.atLogin`, since 2026-12-04)
**Drift:** the view through the glass wanders slowly on its own (`my.rainglass.drift`, 2026-12-08) — [below](#drift-the-view-wanders)
**Lock screen:** Rainlock, the same rain behind the password (`my.rainglass.lock`, 2026-12-04) — [below](#rainlock-the-lock-screen)

Rain running down the monitor as if it were a window, behind the windows,
over whatever wallpaper skwd has on each monitor. Built 2026-12-02. The look
was settled first on a WebGL page (`Resources/Rainglass/preview.html`) over
nine drafts; the shader that ships is that page's shader, ported.

The longer-term plan is to drive it from the weather (`rainglass preset storm`
when it storms, `rainglass off` when it clears). Not built yet; the CLI is the
seam it will use.

## Pieces

| File | What it is |
|---|---|
| `rain.frag` | The shader (GLSL 440). Compiled to `rain.frag.qsb` by `qsb` at build time |
| `shell.qml` | A Quickshell program: one surface per monitor, wallpaper crossfade, fade in/out, lightning, IPC |
| `rainglass-sources.sh` | Asks skwd which picture is on each monitor; prints `{output: {image, fill}}` |
| `rainglass.sh` | The `rainglass` CLI |
| `preview.html` | The look-dev page: WebGL copy of the shader with sliders |
| `lock.qml` | Rainlock, the lock screen: its own Quickshell program, same shader |
| `greeter/Main.qml` | The SDDM greeter: the same look at the login screen, in plain Qt Quick |
| `greeter-wall.sh` | Keeps a world-readable copy of the wallpaper for the greeter |
| `grub/still.qml` | Renders one frame of the rain, for the GRUB background |
| `grub/theme.txt` | The GRUB gfxmenu theme |
| `grub-still.sh` | Runs `grub/still.qml` under headless sway. **By hand, never in a rebuild** |

The Nix module builds a store directory holding `shell.qml`, `rain.frag.qsb`
and a generated `defaults.js` (from `my.rainglass`), and runs it as
`qs --no-duplicate --path <that dir>` in `rainglass.service`, which starts with
the session.

## Why not niri

niri's `custom-shader` exists only for the window-open / close / resize
animations (the fluid open/close in `Modules/Desktop/niri.nix` is one). It runs
on the window being animated, for as long as the animation lasts. There is no
screen shader and no shader for layer surfaces, so nothing in niri can run a
shader continuously behind the windows. (Hyprland has `decoration:screen_shader`;
niri has no equivalent.)

## Why it draws the wallpaper itself

Drops refract what is behind them, and a Wayland client cannot read another
client's surface. So rainglass loads the same picture skwd is showing, fits it
the same way (`fill` = crop to cover, also `fit`, `stretch`, `center`, `tile`),
and draws the glass over it. **While it rains, rainglass is the wallpaper.**
With no rain and no fog the shader outputs that picture unchanged, which is
what lets it fade in over `skwd-paper` and away again without a seam.

Consequences:

- **Video / Wallpaper Engine wallpapers freeze while it rains.** The glass
  needs a still to bend, so `rainglass-sources` grabs one frame with ffmpeg
  (cached in `$XDG_RUNTIME_DIR/rainglass/`, keyed by path). A Wallpaper Engine
  *scene* has no file to grab; it falls back to skwd's own thumbnail
  (`~/.cache/skwd-wall-v2/last-wallpaper.json`) when that is the same item,
  otherwise that monitor gets no rain (logged, not guessed).
- Anything that is not JPEG/PNG (WebP, AVIF, GIF) is also turned into a JPEG
  still, so Qt never needs an image-format plugin it might lack.
- Windows are never rained on. Rain over windows was declined: the drops
  could not bend window contents, and it would sit on games and video.

## Following the wallpaper

`skwd-helm outputs --json` gives each output's `type` (`static` / `video` /
`we`), `path`, `we_id` and `fill`. `skwd-helm watch` streams daemon events;
every apply broadcasts **`skwd.wall.applied`**. shell.qml keeps a `watch`
running, re-reads the pictures 150 ms after each event (and again at 1.5 s)
and crossfades the new one in under the rain (1.4 s). skwd publishes the event
**after** the change is committed, so its outputs already name the new picture;
it writes `last-wallpaper.json` (the Wallpaper Engine fallback) just after, which
the second read catches. Re-reading the same picture does nothing. If the
daemon is down, `watch` exits and is retried every 5 s; each reconnect re-reads
the pictures, and an empty answer after a good one keeps what is on the glass
rather than dropping the rain.

This needs **no skwd integration and no change to `Modules/Desktop/skwd.nix`.**

## Drift: the view wanders

Built 2026-12-08. The view through the glass wanders very slowly on its own:
about 10 px at the end of a swing, one sideways swing every 20 s and the
up-and-down at two thirds of that, so the path is a slow figure that only
repeats every two swings. No mouse is involved. rock's words: "really like that
just as a slow passive effect".

The glass **never moves**, and that is the whole effect. The wallpaper slides,
the rain outside slides less, and the drops, their trails and the condensation
stay nailed to the monitor: four planes at different depths, which is what
makes it read as a window rather than a sliding picture.

| Plane | Moves |
|---|---|
| drops, trails, condensation | **not at all** (they are computed from the pixel, not from the picture) |
| the inside of each drop | 1.5 × the wallpaper (a lens held off-axis moves its image more) |
| rain falling outside | `drift.depth` × the wallpaper (0.35), because it is nearer |
| the wallpaper | the full `drift.travel` |

In the shader this is **one `vec2 uShift` added at the top of `scene()`**, the
single place the picture behind the glass is read, plus the streaks' own term
and the drops' half-again. The shader didn't change for the drift: it is the
uniform the mouse parallax used, fed from a different source.

**Every monitor follows the same path**, as one pane of glass would. Travel is
a fraction of each monitor's height, so both are 1080 lines and move the same
number of pixels, and a 21:9 feels like a 16:9.

### Holding still behind windows

`drift.desktopOnly` (on): a monitor whose current workspace has a window on it
eases home and holds still. Most windows here are see-through (kitty 70%, the
rest 75–90% from niri's window rules), and a wallpaper wandering behind text is
a distraction, not depth. Floating windows count too.

shell.qml runs **`niri msg --json event-stream`** (niri's own binary, from
`programs.niri.package`, so the IPC always matches the running compositor). On
connect niri sends the whole state (`WorkspacesChanged`, `WindowsChanged`), then
each change (`WorkspaceActivated`, `WindowOpenedOrChanged`, `WindowClosed`).
From those it keeps which workspace is active on each output and which
workspace each window is on; `covered` in `rainglass status` is the result. If
niri can't be reached, the program says so once in the journal, drifts on
every monitor, and tries again every 5 s.

### Easing

Each monitor's surface follows the wander on a **critically damped spring**
(`drift.settle`, 2 s). It eases out of rest as well as into it, so a window
opening or closing never starts or stops the view with a kick. When the target
is home and the spring has stopped, the offset is set to exactly 0.

**The seam over skwd-paper stays exact.** With no rain and no fog the shader's
output is the picture unchanged, which is what lets rainglass fade in over
`skwd-paper` and away again with no visible step. A drifted picture would break
that, so the drift only starts once the fade-in has finished (`waveOn` in
shell.qml), and `off` sends it home over 2 s, long before the ~25 s dry-off
ends in the fade-out.

At the end of a swing the shader samples up to ~9 px off the edge of the
texture, which `ShaderEffectSource` clamps: a smear along one edge, under the
fog and the rain (the top edge is under the bar anyway). ⛔ **Don't "fix" that
by zooming the picture** to leave headroom: a zoomed picture breaks the seam.

**Frame pacing doesn't matter for this one.** At its fastest the drift moves
about 3 px a second, so the 60 Hz clock's uneven holds on DP-2's 144 Hz, which
made the mouse parallax stutter, can't show.

### Turning it off

| How | Lasts |
|---|---|
| `my.rainglass.drift.enable = false` | for good |
| `rainglass set drift off` | until the rain next stops |
| `d` on system-rebuild's Control tab | until the rain next stops |
| the **Drift** switch on the noctalia panel's Control page | until the rain next stops |

Like lightning: the switches change the running program, a rebuild changes
the default.

### The mouse parallax it replaced (2026-12-08, same day)

The first version followed the mouse: the view slid against the pointer like
looking through a real window. Built and measured headless the morning of
2026-12-08, it **felt sloppy** on Sisyphus ("it's working but it's not the
subtle effect I was looking for"). Reading the code, five things stacked up:

1. **Stutter.** The view stepped on a 16 ms QML timer, on a 144 Hz monitor.
   144 isn't a multiple of 60, so each step was held for 2, then 3, then 2
   refreshes. Rain hides that; a whole picture sliding is the most
   stutter-visible motion there is. (The preview page stepped every frame, so
   it looked smoother there.)
2. **Bolted to the hand.** A 0.12 s catch-up tracks the mouse almost one to
   one, and an exponential chase starts at full speed the moment the mouse
   moves. Behind see-through windows the wallpaper slid every time the mouse
   was touched.
3. **Both monitors moved.** The other monitor leaned, by design.
4. **It could rest crooked.** The position was dead-reckoned (below), starting
   from the middle of the first monitor, and only corrected at a left/right
   and a top/bottom edge. A game that captures the mouse ran it to an edge,
   and so would Wolf's virtual mouse, which lands in `/dev/input/mice` whatever
   seat it is on.
5. **Sub-pixel softening, maybe.** 12 px of travel moved mostly in fractions of
   a pixel.

A workshop page (a WebGL copy of the shader on a mock of both monitors, five
styles side by side) went through **Today, Glide** (a heavy spring), **Lean**
(still in the middle, leans at the edges), **Sway** (movement nudges it, it
settles home) and **Drift** (no mouse at all). rock picked Drift, on both
monitors, holding still behind windows, no overview backdrop. The page wasn't
kept in the repo.

**Keep these findings if the mouse ever comes back:**

- **Nothing tells a Wayland client where the cursor is** (checked 2026-12-08).
  niri 26.04's IPC has no cursor command and no pointer event (its event enum
  is workspaces, windows, keyboard layouts, overview, config). Quickshell 0.3.0
  has no cursor API. A Bottom-layer surface only gets motion where no window
  covers it, and Wayland's input region is all or nothing, so there is no
  "motion but not clicks" tracker.
- The kernel was the only global source: `rainglass-pointer.py` (deleted; it
  is in git history) read **`/dev/input/mice`**, mousedev's aggregate. Three
  bytes a packet, so it **cannot carry a keystroke**, unlike an `event*` node a
  combo receiver shares with a keyboard. rock is in the `input` group.
- Dead reckoning from it was exact only because **niri sets
  `accel-profile "flat"`** (counts pass through 1:1) and **clamping to the
  outputs resyncs at every edge**. The outputs' union is not a rectangle here.
- Rainlock was the one place it was exact: a session lock holds the pointer,
  so a `MouseArea` gets the true position.
- Ideas that came up but weren't built: gate on niri's focused output (exact,
  and every monitor crossing is a free resync of the reckoning), frame-locked
  stepping at half refresh, and a velocity-only sway, which needs no position
  at all.

### What it measured

Headless (sway 1.12, two outputs 960×540 and 1280×540, software GL, the pinned
quickshell 0.3.0), with the rain turned off so a screenshot *is* the shifted
wallpaper, and stand-ins for skwd and niri. At `drift.travel = 0.05`,
`period = 8`, `settle = 1` (exaggerated, to measure), phase-correlated against
the unshifted picture:

| | Predicted | Measured |
|---|---|---|
| sideways at the end of a swing | 0.05 × 540 × 0.85 ≈ 23 px (22.4 after the spring) | ±22 px, every 8 s |
| up and down | 0.05 × 540 × 0.6 ≈ 16 px | ±15 px, every 5.4 s |
| the two monitors | the same path | within a pixel or two of each other |
| a window opens on HEADLESS-2's workspace | that monitor home, the other carries on | HEADLESS-2 at 0,0 within a second; HEADLESS-1 still swinging |
| the window closes / the workspace switches | out again / followed | yes / `covered` tracked both ways |
| `set drift off` | both home, exactly | 0,0 on both |
| `stop` | home before the fade-out | 0,0, then the program exited |
| niri unreachable | one warning, retries quietly | one warning in 13 s, `covered` empty |

Rainlock was checked the same way: it locked, drew the clock, and drifted
±23 px / ±16 px on both surfaces in step (no spring there; see below).

## Layering: the Bottom layer, and why

| Layer | Who |
|---|---|
| Top / Overlay | noctalia bar, panels, OSD |
| *windows* | |
| Bottom | **`rainglass`**; noctalia's desktop widgets would live here (`desktop_widgets_host.cpp`), but there are none |
| Background | `skwd-paper` (the wallpaper, a NEW surface per change), `skwd-paper-backdrop` (placed in the overview by a layer-rule) |

⚠️ **Within one layer the newest surface draws on top**, and skwd starts a new
renderer surface for every wallpaper change. Rainglass started on Background
(2026-12-02), where each change put skwd's new wallpaper over the rain; it then
unmapped and remapped itself to get back on top. On niri that showed as a
**flick**: the new wallpaper with no rain for ~0.4 s, back to the old one with
rain (the remap, before the new picture had loaded), then the crossfade, and a
blink 2.5 s later from a second remap. With skwd's own transition on, that
played in the gap too, so the change "flipped twice". Same day it moved to
**Bottom**, which is above every Background surface whatever its age, so skwd's
surfaces can never cover it, nothing is ever remapped, and a change is only
rainglass's crossfade. skwd's own transition still runs, unseen underneath, so
it can stay on for when rainglass is off.

The cost of Bottom is noctalia's **desktop widgets**: they share the layer, and
rainglass, started later, would draw over them. There are none:
`desktop_widgets.widget_order = [ ]` is locked in `Modules/Desktop/noctalia.nix`.
⚠️ If widgets are ever added there, they will be under the rain while it
rains. The widget editor (`Mod+M`) is a newer Bottom surface, so it opens on top.

Verified on a headless sway: two background surfaces created after rainglass
(one at the moment of the change) never showed, and the change was one smooth
fade with no step back, in four runs out of four. (The Background flick was
rock's report from niri; the Bottom fix was verified on sway when it was made.)

## Lifecycle

- `rainglass.service` **starts with the session** (`wantedBy =
  graphical-session.target`, like skwd's daemon), because rock wants the
  desktop to come up raining (2026-12-04). `my.rainglass.atLogin = false` puts
  it back to on-demand only. After an `off`, `rainglass toggle`/`on` starts it
  again.
- The glass starts dry and rain builds over a few seconds, **once skwd has said
  what is on a monitor**. At login the program can be up before skwd answers;
  until then it draws nothing (a monitor with no picture has no surface) and
  keeps the glass dry (`seen` in `shell.qml`), so the rain never pops in
  already heavy. `skwd-helm watch` is retried every 5 s until skwd is up.
- `rainglass off` (or toggle while raining) lets the drops run off and the
  condensation clear (~25 s at the defaults), then the program **exits by
  itself**. `Restart=no`, because that exit is the normal end. Nothing runs
  while rainglass is off.
- Toggle while it is drying brings the rain back.
- 60 fps regardless of refresh rate (DP-2 is 144 Hz): a 16 ms QML timer drives
  the uniforms and Qt Quick only redraws when they change.

## CLI

```
rainglass [toggle]        start, or let the glass dry off (Mod+Shift+R)
rainglass on | off
rainglass preset NAME     drizzle, rain, downpour, storm (starts it if needed)
rainglass set KEY VALUE   rain fog dropSize speed wind outside gloom | lightning on/off
                          drift on/off | driftDesktopOnly on/off
                          driftTravel driftPeriod driftSettle driftDepth
rainglass flash           a lightning flash now
rainglass reload          re-read the wallpaper on each monitor
rainglass status          JSON: preset, settings, which picture per monitor
```

It talks to the running program with `qs ipc --pid <the service's MainPID> call
rainglass …`. **By pid, not by path**: a switch doesn't restart user units, so
after one that changes the `shell` store path the service is still running the
old copy until it next stops. Asked by the new path, `qs` finds no instance and
exits 255, which would leave Mod+Shift+R waiting 5 s and then doing nothing
until the next login. With the rain on from login, every such switch would hit it. (The path
is only used when the service isn't running, and then nothing is asked.)

`set` changes the running program only; a rebuild changes the defaults.

The same commands are buttons in `system-rebuild`'s **Control** tab (r on/off, 1–4
presets, l lightning, d drift, f flash) and in the noctalia panel's Control page
(the Rain card's Lightning and Drift switches). Both read
`rainglass status` and only show the rain where `rainglass` exists. See
`Resources/Rebuild/rebuild/control.py` and `Claude/deploy.md`.

## Settings: `my.rainglass`

Defaults are rock's tuning, settled on the preview page (draft 9). They are
also the **rain** preset.

| Option | Default | |
|---|---|---|
| `atLogin` | true | start raining with the session |
| `rain` | 0.40 | water on the glass |
| `fog` | 0.55 | condensation |
| `dropSize` | 0.75 | scale of every drop |
| `speed` | 1.00 | how fast drops form, run and fade |
| `wind` | 0.10 | slant, -1 to 1 |
| `outside` | 0.45 | rain streaks behind the glass |
| `gloom` | 0.30 | overcast dimming |
| `lightning` | **false** | double flash every 6–18 s, rarer in light rain. Off by default since 2026-12-08 (rock's call) |
| `drift.enable` | true | the slow wander |
| `drift.travel` | 0.009 | how far at the end of a swing, as a fraction of a monitor's height (~10 px on 1080 lines) |
| `drift.period` | 20 | seconds for one sideways swing; up and down runs at two thirds of it. Picked as 15 on the workshop page, slowed to 20 the same day ("a tad slower") |
| `drift.settle` | 2.0 | seconds to ease home when windows cover a monitor (or it is turned off), and back out |
| `drift.depth` | 0.35 | how much of it the rain outside takes (it is nearer than the wallpaper) |
| `drift.desktopOnly` | true | hold still on a monitor whose workspace has windows on it |
| `lock.enable` | true | Rainlock for the idle lock and the session menu's Lock |
| `lock.idleSeconds` | 270 | lock after this long idle (screens go off at 300) |
| `lock.atBoot` | **false** | boot straight to Rainlock: SDDM logs in on its own and the lock is the login screen (below). Sisyphus sets it |
| `greeter.enable` | **false** | build the SDDM greeter theme and keep the wallpaper copy. Sisyphus sets it; `my.sddm.theme = "rainglass"` is what puts it on screen |
| `greeter.wallpaper` | null | a picture baked into the theme, for a machine that has never had a session behind the greeter |
| `greeter.output` | null | whose monitor's wallpaper the greeter shows (Sisyphus: `DP-2`); null takes whichever skwd names first |

**Presets never change `dropSize` or `lightning`**: those are taste, not
weather. The other presets (drizzle, downpour, storm) are fixed numbers in
`shell.qml`. The drift settings are not weather either, and unlike drop size
they don't even make the look "custom" — `rainglass set driftTravel` leaves the
preset name alone.

## The look, and what was tried

Settled over nine drafts with rock. What each fixed, so it is not undone:

- **Drops are lenses, not stickers.** No outline, no white highlight dot. Each
  drop shows a small, upside-down, wide-angle copy of the scene (`fov` ≈ 0.1–0.2
  screen heights), squeezed at the rim; the rim only loses light at the top,
  with a faint bright crescent inside the bottom. The stamped "egg with an
  outline" look read as fake.
- **Nothing repeats.** Bead grids are rotated per layer and every landing is a
  new drop (new spot/size/shape per cycle). Runners come from three lane sets
  at non-commensurate widths, lanes wake and sleep (noise over time), and each
  run picks its own start, length and line.
- **Clinging drops are small** (≤ ~5 px radius); anything bigger looked stuck.
  Big drops are only ever runners. Clinging drops fade in and out (4–12 s
  lives) and drift slowly down (~1–5 px/s by size).
- **Runners ease.** Speed changes on smootherstep curves (never 0 → fast in a
  frame), average pace 25–65 px/s, and a run that would not finish at its pace
  is cut short rather than sped up. Paths jog sideways 1–3 times a cell.
- **Trails are short.** They fade by *age* (~3 s), not by distance, and are only
  ~80 % cleared; distance-based fading left long clean strands once runners
  slowed down.

## Retuning

1. Open `Resources/Rainglass/preview.html` in a browser (press F for real drop
   size on a 1080-line monitor; drop a wallpaper on it). The drift has its own
   three sliders (how far, the swing, depth); its snippet lines are
   `drift.*`.
2. Shader changes: everything from `// Hashes` down in `rain.frag` is the same
   code as the page's `<script id="fs">`. Change both.
3. Slider values go in `my.rainglass` (the page's "Settings to send me" box is
   already in that shape).

## Checking it works

**Confirmed on Sisyphus under niri** (December 2026): rock ran the first build
on the real machine and it "worked perfectly". Everything before that had been
checked headless only.

```bash
rainglass on; sleep 8; rainglass status     # monitors: one picture per output
niri msg layers                             # rainglass under Bottom on each output
journalctl --user -u rainglass -f           # sources warnings, IPC errors
```

`rainglass status` also answers the one part of the drift that depends on
something else: **`"covered"`** lists the monitors whose workspace has windows,
from niri's event stream. Open a window and it should name that monitor. To see
the drift at all, turn it up to something unmissable (`rainglass set
driftTravel 0.04`, `rainglass set driftPeriod 6`); at the default it is
deliberately subtle.

### Running, raining, and invisible (2026-12-21)

Every signal a sane triage reads can be green while the screen shows nothing:
the unit **active**, `rainglass status` **`raining: true`** with a real picture
per monitor and both outputs in `covered`, both surfaces on Bottom in `niri msg
layers`, and not one error in `log.qslog`. What you are looking at is skwd's
plain wallpaper underneath.

⭐ The two tells are both in `rainglass status`: **`waveOn: 0`** while `drift`
and `raining` are true — it is gated on `shown >= 1`, so a 0 there says the
surface opacity is under 1 — and **a negative `sim`**, since the rain's clock
starts at 37 and only ever climbs.

The cause is the wall clock stepping **backwards**. `Date.now()` falls back a
whole timezone offset when timesyncd corrects an RTC that Windows left holding
local time (the kernel's own `rtc_cmos … setting system clock to <t> UTC` line,
then `journald: Time jumped backwards`). The 60 fps timer's dt was clamped at
the top only, so the entire 11h arrived as ONE frame:

- `shown` — literally `opacity: root.shown` — went to about **-66,000**, and it
  climbs back at 1/0.6 per second, so the glass stays invisibly dry for
  **exactly as long as the jump was**;
- `chase()` took `1 - exp(39600/2)` = -Infinity, so `rain`, `fog`, `outside`
  and `gloom` settle on **NaN, which never recovers** — it would not have healed
  itself at the 11h mark either.

`systemctl --user restart rainglass.service` clears it at once (`sim` back to
~37, `waveOn` back to 1). Fixed for good by clamping dt at the bottom as well,
`Math.max(0, Math.min(0.1, …))`, in **all three** copies of that timer —
`shell.qml`, `lock.qml` and `greeter/Main.qml`. The dashboards' WebGL port is
immune twice over: `performance.now()` is monotonic, and it skips `dt < 0.03`.

## Rainlock: the lock screen

The lock screen is the rain too: the wallpaper with the glass over it, the day
in Anurati, the time and date in Orbitron Light, a line of dots for the
password, and what's playing at the bottom with a visualizer. rock's spec:
"the rain effect thing with the current wallpaper … nice clean login thing,
minimal time in the middle using my nice clock text". Built 2026-12-04.

**Ways in:**
- **Idle**: 270 s (`my.rainglass.lock.idleSeconds`), just before the screens
  go off at 300 s. A noctalia idle behaviour, `[idle.behavior.rainlock]` with
  `action = "command"`, put there through `my.noctalia.lockedSettingsExtra`, so
  it honours every idle inhibitor the screen-off one does (video, Steam,
  Caffeine) and gets the same 2 s dim warning first.
- **`Mod+L`**: a bare `rainlock` in niri's binds (dead on Apollo, which shares
  the bind but has no password to unlock with).
- **Power menu → Lock** (`Mod+Shift+Delete`, then 1): `my.noctalia.lockCommand`
  gives that action a `command`, which noctalia runs (detached) instead of its
  own lock screen.
- **`rainlock`** in a terminal. It only starts `rainlock.service`; starting an
  active unit does nothing, so two triggers never stack two locks.

**Not** before suspend: noctalia's own lock still does `lock_before_suspend`,
the one place its lock screen still shows (`lock_and_suspend` is off in the
session menu anyway).

### Why it is its own program

A session lock (`ext-session-lock-v1`) is the only kind a compositor trusts,
and while one is up niri shows **nothing but the lock's surfaces**. So the
desktop rainglass can't show through. Rainlock draws the wallpaper and the
rain itself, exactly as `shell.qml` does: same `rain.frag.qsb`, same
`defaults.js`, same `rainglass-sources`. noctalia's lock screen is native
C++: it can be blurred, tinted and given noctalia's widgets, but it can't run a
shader over the wallpaper.

| In `rainlock-shell` (store dir) | From |
|---|---|
| `shell.qml` | `Resources/Rainglass/lock.qml` |
| `rain.frag.qsb`, `defaults.js` | the rainglass build: the lock always looks like the desktop rain |
| `lock.js` | generated: PAM service name, cava command, bar count, text font |
| `fonts/Anurati.otf`, `fonts/Orbitron-Light.otf` | `Resources/Fonts/`, `pkgs.orbitron`. Loaded by path (`FontLoader`), so the lock needs nothing from fontconfig |

**Anurati has no digits** (A–Z and a handful of symbols only), so it can carry
the day name but not the time. Orbitron Light was picked for the numbers
against Montserrat, Jost, Lexend and Quicksand as the nearest in spirit: the
same squared, geometric shapes.

### What it does

- **Drift**: **exactly the desktop's**, so locking and unlocking never jump the
  picture (2026-12-15, rock: "the img is jumping"). Before locking it reads
  `rainglass status`, which now carries each monitor's spring (`springs`), the
  rain clock (`sim`, with `at`) and `waveOn`; it starts every monitor from there
  and runs the desktop's own spring toward the same target: the wander where the
  desktop shows it, the middle where the desktop holds still (windows open on
  that monitor, rain off, drift off). Both programs run the wander on the **wall
  clock** (`driftT = Date.now() / 1000`), so they agree on the swing at every
  moment, and the desktop, still running underneath, is in the same place when
  the lock lets go. With rainglass not running the lock holds still, as the
  desktop does. It used to start its own wander from the middle at sin 0 while
  the desktop kept swinging: a jump in, and another out. Checked headless: the
  two springs agree to within the sampling gap, and the drops start on the
  desktop's clock.
- **Rain**: `my.rainglass`'s values, always raining, already on the glass when
  it fades in (the desktop behind was most likely raining too), on the desktop's
  rain clock, so the drops on the glass carry straight on. Presets and
  `rainglass set` don't reach it: it is a different program. Lightning follows
  `my.rainglass.lightning`.
- **Wallpaper**: read once, **before it locks** (2026-12-15). The pictures are
  found and decoded off screen first (`preload`, into Qt's pixmap cache), and
  the desktop's drift is read (`rainglass status`); once both are in
  (`picturesReady`) it arms — *Arriving*, below — so the lock's first frame is
  already the wallpaper, where the desktop had it. It used to lock at once and
  sit near-black until skwd answered and the picture decoded, the black flash on
  Mod+L. ⚠ **`armDeadline` arms regardless** after `Lock.armMaxMs` (900 ms), and
  a picture not ready by then comes in late, over a dark gradient, still
  raining. The surface and the preload must ask for the same url, size and fill
  mode (`urlOf`/`sizeFor`/`fillFor`), or the cache misses. (Main and this branch
  both built a preload on 2026-12-15; the merge kept one — `armDeadline`'s —
  and folded main's wait for the drift into it.)
- **Keys**: type; Enter checks; Esc clears; Backspace (Ctrl+Backspace clears).
  Nothing typed is ever drawn, only a dot per character.
- **Wrong password**: the dots turn red, shake, and fade; the line flashes red.
  pam_unix holds a wrong answer ~2 s first, and the dots breathe meanwhile. A
  PAM message (faillock's "account locked", say) shows under the line.
- **Now playing**: the MPRIS player that is playing, else one paused on a
  track. `skwd-music` is skipped (inert, claims every capability; noctalia
  blacklists it too). Prev / play-pause / next are clickable.
- **Visualizer**: cava (`pipewire`, the default sink's monitor), 48 mirrored
  bars, **only while something plays**. Not running otherwise. If cava exits,
  it is retried every 3 s, and the row stays hidden until it sends something.
- **Unlock**: PAM says yes, the clock and dots fade (260 ms), and the bare
  rain dissolves into the desktop (below).

### Arriving and leaving: the dissolve (2026-12-15)

rock: the lock "feels like it's jumping around". Two things did it. Locking
cut straight from the desktop to the lock, whose **first frame was dark**
(`surf.color`) because the wallpaper was still decoding, and the picture then
popped in. Unlocking cut straight from the bare rain to the whole desktop, bar
and windows at once.

Neither can be fixed inside the lock: while a session lock is up, niri draws
nothing of the session, and a lock surface cannot be see-through to it. So
both ends are **niri's own `do-screen-transition`**: it freezes what is on
screen into a picture, draws it **on top of everything, the lock included**
(it is pushed before the lock surface in niri's `render_inner`), and fades it
out linearly over 500 ms after a delay. Checked in niri 26.04's source
(`src/niri.rs`, `src/ui/screen_transition.rs`).

| Step | What happens |
|---|---|
| start | the lock is **not** taken yet. `rainglass-sources` names each monitor's picture and a hidden `Image` per monitor (`preload`) decodes it into Qt's pixmap cache |
| pictures ready (or `Lock.armMaxMs`, 900 ms) | `niri msg action do-screen-transition --delay-ms 250` freezes the desktop, **then** the lock is taken |
| lock taken | the lock surfaces' `Image`s hit the cache, so their first frame is already the rain over the picture, under the frozen desktop |
| +250 ms | the frozen desktop fades away over the lock (500 ms) |
| +400 ms | the clock and dots fade in (900 ms) and rise 10 px |
| right password | the clock and dots fade out (260 ms) |
| then | `do-screen-transition --delay-ms 0` freezes the bare rain, the lock is given back, the program exits; the frozen rain fades away over the desktop (500 ms) |

- ⚠ The preload `Image` and the surface's `Image` must ask for **exactly**
  the same thing — `urlOf`, `fillFor`, `sizeFor`, and `cache: true` on both —
  because those are Qt's pixmap-cache key. Any difference is a miss, a fresh
  decode, and the dark first frame is back.
- ⛔ Bounded, both ways. `armDeadline` (900 ms) arms whatever the pictures are
  doing and `lockGuard` (150 ms) takes the lock whatever `niri msg` is doing,
  so Mod+L always locks, at worst about a second late. On the way out,
  `releaseGuard` (250 ms) gives the lock back whatever `niri msg` is doing.
- The command lives in `lock.js` (`transition`, `inDelayMs`, `armMaxMs`),
  built from `programs.niri.package`. On another compositor it just fails
  and the lock carries on without the dissolve.
- The idle lock arrives through noctalia's 2 s dim, so its dissolve starts
  from the dimmed desktop.

Checked headless (sway 1.12, two outputs, software GL, quickshell 0.3.0, a
script standing in for `niri msg` that logs when it is called): the freeze was
asked for 0.32 s after start with both pictures decoded, the first screenshot
of the lock already had the picture, the clock rose in after; the right
password logged `--delay-ms 0` and then exited 0; a second lock while one was
up exited 3. niri's side, the dissolve itself, can only be seen on Sisyphus.

### PAM

`security.pam.services.rainlock`, NixOS's plain password stack (pam_unix, with
`pam_deny` after it), plus **`pam_gnome_keyring` in auth** whenever
gnome-keyring is on (programs.niri turns it on). `lock.qml` asks for it by name
(`PamContext.config`). Its own service rather than `login`, so whatever the
login stack grows (lastlog, systemd sessions) never reaches the lock, which
only ever authenticates.

The keyring module, given the password, opens the login keyring if the daemon
is running and the keyring is shut. After an ordinary login it is open already
and this does nothing; after an autologin (`lock.atBoot`, below) nothing else
has the password, so this is what opens it.

### Failing safe

| What happens | Exit | Then |
|---|---|---|
| Right password | 0 | the dissolve is asked for, then `lock.locked = false`, **then** quit. Done |
| skwd or the decode is slow | | The lock is taken within `Lock.armMaxMs` (900 ms) anyway (`armDeadline`); the picture follows when it can |
| The compositor refuses the lock (another locker holds it) | 3 | `SuccessExitStatus=3`: the screen is locked anyway. Done |
| It crashes while locked | anything else | niri keeps the session **locked and blank**, and takes a new lock client over a dead one ("replacing existing dead lock"). `Restart=on-failure`, 250 ms: the rain lock is back |
| It keeps crashing (4 starts in 30 s) | | The unit fails; `OnFailure=rainlock-fallback.service` runs `noctalia msg session lock`, noctalia's own lock screen |

⛔ **Never `Qt.quit()` without `lock.locked = false` first.** A lock client
that exits while locked is a crash as far as the compositor is concerned:
blank, locked screens until something takes over.

**Stuck on a blank locked screen anyway?** Ctrl+Alt+F2, log in, then
`systemctl --user start rainlock` (or `rainlock-fallback`). The user manager
has the session's `WAYLAND_DISPLAY`, so either takes the dead lock over and
can be unlocked as normal.

### Checking it

**Not yet run on Sisyphus.** Everything below was checked headless only (sway
1.12, 2560x1080 + 1920x1080, software GL), with the pinned quickshell 0.3.0:
it locks; dots, the wrong-password state and a PAM error message draw; the
right password unlocks with exit 0 and the session really is unlocked after;
a second lock exits 3; `kill -9` while locked leaves the session locked, and
a fresh start takes over; now playing and the bars draw for a stand-in MPRIS
player. Not checked: real pam_unix, real cava, the media buttons' clicks (no
pointer in the test), niri's own behaviour. **Have a TTY in mind the first
time** (above).

```bash
rainlock                                             # lock now
systemctl --user status rainlock rainlock-fallback
journalctl --user -u rainlock -u rainlock-fallback -b
```

Headless recipe, for a change to `lock.qml`: sway with
`WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_HEADLESS_OUTPUTS=2` and mesa's
`LIBGL_ALWAYS_SOFTWARE=1`; a copy of the store dir with `lock.js` pointing
`pamDir` at a test stack (`pam_exec.so expose_authtok` + a script, then
`pam_deny`) and `cavaCmd` at a script printing `;`-separated lines. Type with
`wtype -s 1500 …`: without the delay the virtual keyboard is gone before the
client has bound it, and nothing arrives. Software rendering does a frame or
two a second at these sizes, so check animations by state, not by timing.

### Booting into the lock (2026-12-15, `lock.atBoot`)

rock: SDDM to the desktop was "just a full black swap", and it should fade
into the desktop. No fade can do that: the greeter and the session are two
programs, SDDM starts the session on **a new VT** (`setUpNewVt`), and the
greeter is stopped behind it. Holding a black curtain over the gap only makes
the black longer, which was the complaint. So the login screen moved **into**
the session: SDDM logs in on its own, the first thing shown is Rainlock, and
the password dissolves it into a desktop that has been coming up behind it
(rock picked this over keeping the greeter, knowing what it costs — below).

| Step | What happens |
|---|---|
| boot | Plymouth, then SDDM starts with `Autologin` (`User=rock`, `Session=niri.desktop`, `Relogin=false`) and runs niri on a new VT. The greeter is not shown |
| niri starts | its **first** spawn-at-startup is `rainlock-veil`: if this is an autologin session, `niri msg action do-screen-transition --delay-ms 8000`. That freezes niri's first frame — **black**, `layout.background-color` — over everything for up to 8 s |
| behind it | noctalia, skwd, the desktop rain start as usual, unseen. `rainlock-boot.service` (`wantedBy` graphical-session.target, `RAINLOCK_ARRIVE=boot`) takes the lock **at once**, not after the pictures |
| pictures ready and niri says locked (`lock.secure`) | 150 ms to draw, then `do-screen-transition --delay-ms 0` freezes the black (the first transition is part of what it captures) and fades it away over the lock (500 ms) |
| +300 ms | the clock and dots rise in |
| password | as any unlock: the clock fades, the rain dissolves into the running desktop |

- **Only after an autologin.** `rainlock-autologin-check` reads the logind
  session's `Service`: SDDM opens an autologin under the PAM service
  `sddm-autologin`, a typed-in login under `sddm`. The veil exits early and
  `rainlock-boot`'s `ExecCondition` skips it otherwise, so a login at the
  greeter after a logout doesn't ask for the password twice.
- **skwd may not be up yet.** At boot `rainglass-sources` is asked again up to
  8 times, 300 ms apart, then every monitor gets the greeter's copy
  (`/var/lib/rainglass-greeter/wallpaper.jpg`, DP-2's picture) rather than the
  bare rain. `bootMaxMs` (4 s) lifts the veil whatever is ready.
- ⛔ Bounded at every step: the veil fades on its own at 8 s; the lock lifts it
  by 4 s; `rainlock-boot` is the same unit as `rainlock` (`lockUnit` in
  `rainglass.nix`): restarted on a crash, noctalia's lock screen if it keeps
  crashing. A Mod+L or the idle lock while it is up is refused and exits 3.
- `rainlock-veil` is a **bare name**, like `spotify-startup`: the niri config
  is one package shared with Apollo, where nothing defines it and niri logs it.
- `spotify-startup` now waits for the login keyring to open (it asks
  `org.freedesktop.secrets` with `busctl`; only a definite "locked" waits), so
  Spotify can't leave a keyring prompt sitting on the desktop.

**What it costs** (what rock was told before choosing it):

- The session and its apps start before the password is typed. Spotify waits
  for the keyring; noctalia, skwd and the rain just start.
- About a second between niri starting and the lock being taken, with the
  screen held black and nothing running yet that could be typed into.
- If Rainlock can't run at all, the veil lifts at 8 s onto the fallback lock
  if it got that far, else onto an open desktop. The disk is not encrypted, so
  someone at the machine already had more than that.
- The login keyring opens through the lock's PAM, not SDDM's. If something asks
  for it before the password, a keyring prompt will be waiting on the desktop.
  ⚠️ **This is what bit, with noctalia** (found 2027-01-01): noctalia keeps the
  master key for its clipboard and notification history in the login keyring and
  asks the Secret Service to unlock it **0.5 s after it starts**, ~14 s before
  the lock's PAM opens it — and gcr's *"The login keyring did not get unlocked"*
  dialog **does not withdraw itself** once PAM opens the keyring behind it, so
  the password was typed twice on every boot. Fixed by taking noctalia's key off
  the keyring entirely (`[storage] key_source = "file"`, `Claude/noctalia.md` →
  *Private storage*), **not** by delaying noctalia, which is the bar and has to
  be up before the lock lifts.
  ⭐ The tell in the journal is the order: `gkr-pam: gnome-keyring-daemon started
  properly` (SDDM, no password) → `gcr-prompter … starting password prompt` →
  `gkr-pam: unlocked login keyring` from **quickshell**, seconds apart. Anything
  else autostarted that wants a secret will do the same. To find it: list the
  login keyring's items (`busctl --user get-property org.freedesktop.secrets
  /org/freedesktop/secrets/collection/login org.freedesktop.Secret.Collection
  Items`, then each item's `Attributes`) and see which startup process has
  libsecret mapped (`grep -l libsecret /proc/*/maps`).

Turn it off with `my.rainglass.lock.atBoot = false` in
`Hosts/Sisyphus/system.nix`: the greeter is back at boot, nothing else changes.

**Not yet run on Sisyphus.** Checked headless (sway, two outputs, software
GL) with `RAINLOCK_ARRIVE=boot`: locked within the first frames, skwd empty for
three asks then answering → the veil lifted 0.4 s after the 4th; skwd never
answering → the greeter's copy on both monitors, lifted at 3.05 s; the right
password dissolved out and exited 0; the ordinary Mod+L path unchanged. The
wrapped niri builds, so `niri validate` accepts the config. The veil itself,
the keyring and SDDM's autologin can only be seen on the machine; it needs a
**reboot**, not a switch, to show (`system-rebuild` → *Next boot*).

```bash
systemctl --user status rainlock-boot
journalctl --user -u rainlock-boot -b
loginctl show-session "$XDG_SESSION_ID" -p Service   # sddm-autologin after a boot
```

### Not done (lock)

- A key that wakes the screens from DPMS lands in the password. Wake with the
  mouse, or press Esc first.
- Before-suspend locking is still noctalia's lock screen.
- No fingerprint, no "Caps Lock is on" hint.

## The greeter: the same screen to log in at (2026-12-11)

`my.sddm.theme = "rainglass"` + `my.rainglass.greeter.enable = true` makes the
SDDM login screen the rain over the wallpaper, with Rainlock's day name in
Anurati, its Orbitron Light clock between two thin rules, and its dots-on-a-line
password. Sisyphus is on it; Elektra keeps `women-umbrella`.

The theme is built by `Modules/Desktop/rainglass.nix`, not by
`Modules/Boot/sddm.nix`, because every piece of it is Rainglass's: the same
compiled `rain.frag.qsb`, the same generated `defaults.js`, the same two font
files. `sddm.nix` only reads `my.rainglass.greeter.theme` and puts it on SDDM's
theme path, and asserts that `greeter.enable` is on — without it SDDM falls
back to its built-in embedded greeter, which looks like "the theme didn't
apply" rather than an error.

**Why it is a port of `lock.qml` and not the same file.** Rainlock is a
Quickshell program: it holds an `ext-session-lock`, talks to PAM itself and
reads MPRIS. The greeter is SDDM's own Qt Quick app, which hands the theme a
`sddm` object, a `userModel` and a `sessionModel` and nothing else. Everything
*visible* is plain Qt Quick in both, so the wallpaper, the `ShaderEffectSource`
→ `ShaderEffect` plumbing, the drift maths, the clock and the password line are
the same code with the Quickshell parts cut away.

- ⛔ **Never import Quickshell anything into the greeter.** It is not a
  layer-shell client, and an unresolved import drops SDDM to its embedded theme
  silently.
- It needs no extra Qt packages: `QtQuick.Effects` (MultiEffect) and
  `QtQuick.Shapes` both live inside `qtdeclarative`, which SDDM already has.
  `qt5compat` in `sddm.nix`'s `extraPackages` is there for the two qylock
  themes, not for this one.
- The drift runs here too, but `drift.desktopOnly` does not apply — there are
  no windows to hold it still for.
- Tab cycles accounts when there is more than one (the label says so only then);
  F2 or a click cycles the session when there is more than one; SLEEP · RESTART
  · OFF sit bottom-right, each drawn only if SDDM says it can do it.

**No black at either end** (2026-12-15). The wallpaper `Image` is
**synchronous**, so the window's first frame has the picture (it used to show
the window's `#06080b` until an asynchronous load finished, then snap in);
`greeter-wall.sh` shrinks the copy to fit 3840x2160 to keep that quick. Before
it there is a short black (the Plymouth hand-off was tried and broke the login, see
`Claude/architecture.md` → Plymouth); after it, niri's `wallpaper-bridge` shows the same copy until skwd is up
(`Claude/niri.md` → Startup Sequence). The one black left is the hand-over itself:
X stops and niri takes the screen on its own VT, which an X11 greeter can't avoid.

### The wallpaper, and why it needs a copy

⚠ **The greeter runs as the `sddm` user and `/home/rock` is `0700`**, so it
cannot read skwd's picture where skwd keeps it. So:

- `rainglass-greeter-wall.service` (a user service) runs `greeter-wall.sh`,
  which asks `rainglass-sources` for the primary monitor's picture — the same
  answer the desktop's rain is drawn over, so a video or a Wallpaper Engine
  wallpaper arrives as the same still frame — re-encodes it to JPEG and drops
  it at **`/var/lib/rainglass-greeter/wallpaper.jpg`**, 0644, by rename.
- `rainglass-greeter-wall.path` fires it whenever skwd writes
  `~/.cache/skwd-wall-v2/last-wallpaper.json`, which is the one file that
  changes for every kind of wallpaper. The service is also wanted by
  `graphical-session.target` so the first copy happens at login.
- A path unit rather than another `skwd-helm watch`: rainglass itself has to
  watch because it redraws; this only has to copy a file.
- The directory is `0755` and owned by the user (`systemd.tmpfiles.rules`) —
  the user writes it, the `sddm` user reads it. Nothing secret is in it; it is
  the picture anyone looking at the screen can see.
- `my.rainglass.greeter.wallpaper` bakes a fallback into the theme for a
  machine that has never had a session behind the greeter (a fresh install).
  Left null, the greeter rains over the dark gradient instead, which is what
  the shader draws with no picture at all.
- `my.rainglass.greeter.output` picks whose monitor's wallpaper it is — every
  screen of the greeter draws the same one picture. Sisyphus names `DP-2`.

### Checking it

The greeter is plain Qt Quick with every SDDM object guarded by
`typeof x !== "undefined"`, so it renders standalone. Under the headless sway
recipe (see *Checking it works*), point `defaults.js`'s `greeterWall` at any
JPEG, run `qml -I <qtdeclarative>/lib/qt-6/qml Main.qml`, and `grim` the output.
The accounts, the session and the power row are the only things that do not
appear, because there is no SDDM to ask.

## The GRUB menu (2026-12-11)

> **Not what Sisyphus boots since 2026-12-15.** rock picked the black
> *contents page* (`my.grub.theme = "contents"`) to follow the new
> constellation splash, and since 2026-12-25 it is the *constellation* menu
> (`"constellation"`); all of them are in `Claude/architecture.md` → GRUB themes /
> Plymouth. This theme stays one word away, and everything below still holds
> for it.

`my.grub.theme = "rainglass"` dresses the boot menu to match: the rain, the
machine's name in Anurati, letter-spaced Orbitron Light for everything else.

**Rebased on grub2-themes (2026-12-15).** The first build was laid out from
scratch (entries hugging the left of a wide grey bar, no icons, a flat
countdown block) and read as home-made. The layout is now
**vinceliuice/grub2-themes**' — the "Tela" family; Vimix, Stylish and WhiteSur
are the same `theme.txt` with another picture — so only the picture, the title
and the type are ours. `grub.nix` pins that repo to a commit and copies **just**
its white icons (`icons/<class>.png`, picked by each entry's `--class`), the
three highlight slices (`select_*.png`) and the key-hint footer (`info.png`).
Not its flake (it imports its own nixpkgs master), not its `install.sh` (it
edits `/etc/default/grub`), and **not its `.pf2` fonts** — install-grub loads
every `.pf2` in the theme folder at boot. The 1080p assets are the ones its own
ultrawide variant uses. The entries carry `--class nixos` /
`--class submenu`, so *Older versions* gets an icon too; an entry with no class
gets none.

`gfxmodeEfi` is `"2560x1080,auto"` while this theme is on: `auto` lets the
firmware pick a mode, possibly a smaller one, which crops the picture and
enlarges everything. ⚠ Previews were booted in QEMU at **1920x1080** — its
VBE would not offer 2560x1080 — so the real panel is still to be seen.

⛔ **GRUB has no shaders and cannot animate anything.** A gfxmenu theme is a
static picture with text laid over it. So:

- The background is **one frame** of the real shader over a real wallpaper,
  rendered by `grub-still.sh` and **committed** as
  `Resources/Rainglass/grub/background.png`. It is a committed asset on purpose:
  rendering needs a compositor and a GL stack, and a fresh install must not.
- It therefore **does not follow the desktop's wallpaper**. Re-run
  `Resources/Rainglass/grub-still.sh` (no arguments takes whatever skwd has on
  the primary monitor) and commit the PNG.
- ⛔ GRUB cannot letter-space either, so the tracking is typed into `theme.txt`
  as real spaces. That is why the menu **entries** are not spaced — their text
  comes from `grub.cfg`, not from the theme.

The shade behind the menu is **not** in the committed frame; `grub.nix`
composites it at build time with ImageMagick. That keeps the committed frame a
pure render (re-rendering can never lose the shade) and lets it be retuned
without a GPU. It is the same radial shade Rainlock puts behind its clock, and
it is needed for the same reason: GRUB draws text with no shadow of any kind,
and the middle of the picture is bright surf.

⚠ **`grub-mkfont -n` sets the FAMILY, not the name `theme.txt` asks for.**
grub-mkfont stores the font's NAME as `"<family> Regular <size>"`, and the theme
parser looks a font up by that exact NAME (`grub_font_get`), falling back to
GRUB's built-in font — silently — when it does not match. So the families are
bare (`-n "Rainglass"`) and `theme.txt` spells out `"Rainglass Regular 16"`.

### Rendering the still

`grub-still.sh [wallpaper] [width] [height] [seed]`, by hand, from a
workstation — like `Resources/ESPHome/flash.sh`, never part of a rebuild.
`KEEP=1` leaves its work directory behind.

It renders under its **own headless sway**, not on the live session: a window
flashing up on rock's desktop is a side effect it does not need, and Qt's
`offscreen` platform gives Qt Quick **no GL context at all**, so `ShaderEffect`
draws nothing there (tried first, 2026-12-11). Everything is software rendered;
one frame at 2560x1080 takes a few seconds.

Two traps it already works around, both of which cost a run:

- ⛔⛔ **`Qt.application.arguments` is the WHOLE command line** — the `qml`
  binary, its own `-I <path>`, the `.qml` file, the `--`, and only then ours.
  Reading it by a fixed index quietly picks up Qt's arguments instead. On
  2026-12-11 that made the output name `still.qml`, and `saveToFile` **truncated
  the script itself to zero bytes** before returning false; an earlier run of
  the same bug, with different arguments, **overwrote the wallpaper it was
  pointed at**. `still.qml` now takes everything after the `--` and nothing
  before it. If a Qt Quick app here ever needs arguments again, do the same.
- Sway's default border makes the tiled window a few pixels smaller than the
  output (2556x1053 instead of 2560x1080), so the sway config turns borders and
  gaps off.

`console.warn` from `qml` prints nothing in this setup whatever
`QT_LOGGING_RULES` says, so `still.qml` reports through its **exit code**:
0 wrote the frame, 1 `grabToImage` gave nothing back, 2 `saveToFile` refused
the name.

## Not done yet

- **The weather link.** Planned: a timer that maps the forecast to a preset or
  `off`, maybe humidity/temperature → fog.
- **The drift has not run on Sisyphus yet** (built and measured headless,
  2026-12-08). The thing to check is `rainglass status`'s `"covered"` naming a
  monitor while a window is open on it; if it never does, niri's event stream
  isn't reaching the program (`NIRI_SOCKET` missing from the user manager's
  environment would do it) and the journal says so once.
- Pausing while a fullscreen game covers the monitor. It costs little, but zero
  would be better while gaming or streaming through Wolf, and since it starts
  with the session it is running whenever rock hasn't turned it off. **Now
  close at hand:** the niri watcher the drift added already knows which
  workspace each window is on; what is missing is whether one is fullscreen
  and opaque.
- **Rain in the overview's backdrop** was workshopped and left out (rock's
  pick, 2026-12-08). If it comes back: niri only puts **Background**-layer
  surfaces in the backdrop (`place-within-backdrop`), so it would be a second
  surface per monitor beside rainglass's Bottom one, like
  `skwd-paper-backdrop`, animated only while niri says the overview is open.
  Check first whether skwd makes a new backdrop surface per wallpaper change,
  which would cover it (newest on top). A "misted glass" look (fog ~0.95,
  darker) read best on the workshop page.
