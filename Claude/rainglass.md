# Rainglass: rain on the glass, over the wallpaper

**Module:** `Modules/Desktop/rainglass.nix` (`nixosModules.rainglass`)
**Files:** `Resources/Rainglass/`
**Used on:** Sisyphus only
**Toggle:** `Mod+Shift+R` → `rainglass toggle`
**At login:** on (`my.rainglass.atLogin`, since 2026-12-04)
**Parallax:** the view through the glass follows the mouse (`my.rainglass.parallax`, 2026-12-08) — [below](#parallax-the-view-follows-the-mouse)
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
| `rainglass-pointer.py` | Where the mouse is, for the parallax. Reads `/dev/input/mice`; prints `x y` |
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

## Parallax: the view follows the mouse

Built 2026-12-08. The glass **never moves**. The wallpaper slides against the
pointer, the rain outside slides less, and the drops, their trails and the
condensation stay nailed to the monitor — four planes at different depths, which
is what makes it read as a window rather than a sliding picture:

| Plane | Moves |
|---|---|
| drops, trails, condensation | **not at all** (they are computed from the pixel, not from the picture) |
| the inside of each drop | 1.5 × the wallpaper — a lens held off-axis moves its image more |
| rain falling outside | `parallaxDepth` × the wallpaper (0.35), because it is nearer |
| the wallpaper | the full `parallax` |

In the shader this is **one `vec2 uShift` added at the top of `scene()`** — the
single place the picture behind the glass is read — plus the streaks' own term
and the drops' half-again. At rest `uShift` is exactly 0, so the output is still
the picture unchanged and rainglass still fades in over `skwd-paper` with no
seam. At the extremes it samples a few pixels off the edge of the texture, which
`ShaderEffectSource` clamps: a smear at one edge, under the fog and the rain.
⛔ **Don't "fix" that by zooming the picture to leave headroom** — the seamless
fade is worth more than a smear nobody can see.

### ⭐ Getting the cursor is the hard half

**Nothing will tell a Wayland client where the mouse is.** Checked, 2026-12-08:

- **niri 26.04** has no cursor command and **no pointer event** — its whole IPC
  event enum is workspaces, windows, keyboard layouts, overview, config.
  (`pick-window` / `pick-color` prove niri knows; it just won't say.)
- **Quickshell 0.3.0** has no cursor API anywhere.
- **rainglass itself can't watch the pointer.** It has `mask: Region {}` — an
  empty input region, deliberately, so it never takes a click. Giving it one
  wouldn't help: a **Bottom**-layer surface only gets motion where no window
  covers it, which on a tiling compositor is almost nowhere, and it would start
  swallowing desktop clicks.
- Wayland has **no "motion but not clicks"**: the input region is all or
  nothing, so a transparent click-through tracker is impossible.

So the kernel is the only global source. `rainglass-pointer.py` reads
**`/dev/input/mice`** — mousedev's aggregate of every pointer on the machine,
three bytes a packet, buttons and relative dx/dy.

⭐ **`mice`, not `/dev/input/event*`, and not for convenience: it cannot carry a
keystroke.** There is no field for one. An `event*` node can — a combo receiver
puts a keyboard and a mouse behind one device — so reading the aggregate is the
only version of this that is a mouse by construction. It also gets hotplug for
free (a mouse plugged in later just appears in the same stream). rock is already
in the `input` group, which owns it; it is opened read-only and never grabbed,
so the compositor is unaffected.

### ⭐⭐ Why dead reckoning is exact here

A mouse reports movement, not position, so the helper integrates — which is
normally hopeless against libinput's acceleration curve. It is exact here
because of two things that are **load-bearing and easy to break**:

1. **`Modules/Desktop/niri.nix:748` sets `input.mouse.accel-profile "flat"`**
   with no `accel-speed`. Flat at speed 0 passes device counts straight through
   as logical pixels, so one count really is one pixel.
2. **Clamping to the outputs is a resync.** Shove the pointer into an edge and
   the overshoot is thrown away — exactly as the compositor throws it away for
   the real cursor. Any error is wiped every time you hit an edge, which is
   constantly.

⚠ Switch to `adaptive` accel and the parallax goes soft (still smooth, no longer
pixel-locked to the arrow). `my.rainglass.pointerScale` — or
`rainglass set pointerScale N`, live — is the one knob. The clamp is against the
**union of the outputs, which is not a rectangle** here (DP-2 at 0,1080 and
HDMI-A-1 at 320,0), so it is "inside any output, else the nearest point of the
nearest output", and shell.qml restarts the helper whenever the monitors move.

### Position, or sway

One formula, one knob. Each surface measures the eased pointer against a
reference point:

- **`parallaxRecenter = 0`** (the default): the reference is the middle of that
  monitor, so the view rests wherever the pointer left it. **Parallax.**
- **`parallaxRecenter = N` seconds**: the reference creeps after the pointer, so
  movement pushes the view and it settles back to centre. A **sway** — pretty,
  drift-proof, but no longer tied to where the pointer is.

The offset is −1 to 1 at each monitor's **own** edges (so a 21:9 and a 16:9 feel
the same), and a third again beyond them: with the pointer on the other monitor,
this one reads as being looked at from the side rather than freezing at its
edge. Easing runs in `step()` on the existing 60 Hz clock, so the uniforms still
only change 60 times a second whatever the monitor runs at, and a flick of the
mouse can never snap the view.

If the helper can't read the device it says so and exits, parallax stays off and
the rain carries on — a missing mouse is not a fault. Nothing is started at all
when `parallax = 0`, so "nothing runs while rainglass is off" still holds.

### What it measured

Verified headless (sway 1.12, software GL) with the rain turned off, so the
output *is* the shifted wallpaper and a screenshot difference is the parallax and
nothing else. At `parallax = 0.05` on a 1920×1080 output — predicted
0.05 × 1080 = 54 px:

| Pointer | Measured shift |
|---|---|
| left edge | **−54 px** (scene moves right) |
| right edge | **+54 px** (scene moves left) |
| top edge | **−54 px** (scene moves down) |
| bottom edge | **+54 px** (scene moves up) |

Both axes the same travel on a 16:9 output, and the scene swings **against** the
pointer, which is what a real window does (a negative `parallax` makes it follow
instead). Rainlock was checked the same way: unpointed → no shift, pointer at
the left edge → exactly −54 px, and the residual error at that shift is the
glass layer, which correctly did **not** move.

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
                          parallax parallaxDepth parallaxEase parallaxRecenter pointerScale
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
presets, l lightning, f flash) and in the noctalia panel's Control page. Both read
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
| `lightning` | true | double flash every 6–18 s, rarer in light rain |
| `parallax` | 0.011 | travel at a monitor's edge as a fraction of its height (~12 px on 1080 lines). 0 off; negative follows the mouse instead of swinging against it |
| `parallaxDepth` | 0.35 | how much of it the rain outside takes (it is nearer than the wallpaper) |
| `parallaxEase` | 0.12 | seconds for the view to catch up with the pointer |
| `parallaxRecenter` | 0.0 | seconds to drift back to the middle. 0 never: parallax. Anything else is a sway |
| `pointerScale` | 1.0 | device counts to logical pixels, if the reckoning ever needs calibrating |
| `lock.enable` | true | Rainlock for the idle lock and the session menu's Lock |
| `lock.idleSeconds` | 270 | lock after this long idle (screens go off at 300) |

**Presets never change `dropSize` or `lightning`**: those are taste, not
weather. The other presets (drizzle, downpour, storm) are fixed numbers in
`shell.qml`. The parallax settings are not weather either, and unlike drop size
they don't even make the look "custom" — `rainglass set parallax` leaves the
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
   size on a 1080-line monitor; drop a wallpaper on it). **Move the mouse over
   the monitor pane** for the parallax — it has its own four sliders (travel,
   depth, catch-up, settle back), and being one monitor it needs none of the
   reckoning the desktop does.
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

`rainglass status` also answers the one part of the parallax that can quietly
not be working: **`"pointer"`** is `tracking` once rainglass-pointer has said
something, `waiting` if it hasn't, and `off` when `parallax` is 0. Turn it up to
something unmissable while testing (`rainglass set parallax 0.06`) — at the
default it is deliberately subtle.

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

- **Parallax**: the same look as the desktop, and the only place it is *exact*
  — a session lock holds the pointer exclusively while it is up, so a plain
  `MouseArea` is handed the true cursor position and rainglass-pointer is not
  involved at all. Each surface reports its own local position in global
  coordinates, so the monitor the mouse is not on is looked at from the side.
  ⚠ It starts centred: nothing has moved the mouse yet when the lock comes up,
  so the first movement eases the view out from the middle.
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
- The parallax holds while the pointer is on one of the three media buttons:
  they are the only other thing here that wants hover, and they sit above the
  tracker. A 40 px strip you are clicking, not looking at.
- Before-suspend locking is still noctalia's lock screen.
- No fingerprint, no "Caps Lock is on" hint.

## Not done yet

- **The weather link.** Planned: a timer that maps the forecast to a preset or
  `off`, maybe humidity/temperature → fog.
- **The parallax has not run on Sisyphus yet** (built and measured headless,
  2026-12-08). The thing to watch for is `rainglass status` saying
  `"pointer": "waiting"` — that would mean `/dev/input/mice` isn't readable, and
  the journal will say why.
- The parallax doesn't tilt with the *window* layout, only the pointer. Drops
  near a window edge don't know the window is there (nothing is ever rained on).
- Pausing while a fullscreen game covers the monitor. It costs little, but zero
  would be better while gaming or streaming through Wolf, and since it now
  starts with the session it is running whenever rock hasn't turned it off.
