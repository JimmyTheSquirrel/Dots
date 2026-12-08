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

- **Drift**: the same slow wander as the desktop, on every monitor, from
  `my.rainglass.drift` (off if `drift.enable` is). No spring and no window
  check: a lock has no windows, and the wander starts at the middle of its
  swing (sin 0) as the lock fades in from dark, so it eases out from centre by
  itself. Until 2026-12-08 this followed the mouse (exactly, since a session
  lock holds the pointer); it changed with the desktop's.
- **Rain**: `my.rainglass`'s values, always raining, already on the glass when
  it fades in (the desktop behind was most likely raining too). Presets and
  `rainglass set` don't reach it: it is a different program. Lightning follows
  `my.rainglass.lightning`.
- **Wallpaper**: read once when it locks. If skwd says nothing within 1.5 s it
  comes in over a dark gradient, still raining.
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
- **Unlock** is instant: PAM says yes, the lock is handed back, the program
  exits.

### PAM

`security.pam.services.rainlock = { }`, NixOS's plain password stack
(pam_unix, with `pam_deny` after it). `lock.qml` asks for it by name
(`PamContext.config`). Its own service rather than `login`, so whatever the
login stack grows (lastlog, systemd sessions) never reaches the lock, which
only ever authenticates.

### Failing safe

| What happens | Exit | Then |
|---|---|---|
| Right password | 0 | `lock.locked = false`, **then** quit. Done |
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

### Not done (lock)

- A key that wakes the screens from DPMS lands in the password. Wake with the
  mouse, or press Esc first.
- Before-suspend locking is still noctalia's lock screen.
- No fingerprint, no "Caps Lock is on" hint.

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
