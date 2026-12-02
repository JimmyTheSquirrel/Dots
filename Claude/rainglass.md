# Rainglass: rain on the glass, over the wallpaper

**Module:** `Modules/Desktop/rainglass.nix` (`nixosModules.rainglass`)
**Files:** `Resources/Rainglass/`
**Used on:** Sisyphus only
**Toggle:** `Mod+Shift+R` → `rainglass toggle`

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

The Nix module builds a store directory holding `shell.qml`, `rain.frag.qsb`
and a generated `defaults.js` (from `my.rainglass`), and runs it as
`qs --no-duplicate --path <that dir>` in `rainglass.service`.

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
running, re-reads the pictures 400 ms after each event and crossfades the new
one in under the rain (1.4 s). If the daemon is down, `watch` exits and is
retried every 5 s; each reconnect re-reads the pictures.

This needs **no skwd integration and no change to `Modules/Desktop/skwd.nix`.**

## Layering, and the re-raise

| Layer | Who |
|---|---|
| Top / Overlay | noctalia bar, panels, OSD |
| *windows* | |
| Bottom | **noctalia desktop widgets** (`desktop_widgets_host.cpp`) |
| Background | `skwd-paper` (the wallpaper), **`rainglass`**, `skwd-paper-backdrop` (placed in the overview by a layer-rule) |

Rainglass sits on **Background**, not Bottom: on Bottom it would stack with
noctalia's desktop widgets, and being created after them it would paint over
them.

⚠️ On one layer the **newest surface draws on top**, and skwd starts a new
renderer surface for each wallpaper change, so the new wallpaper lands over
rainglass and the rain vanishes. **Re-raise:** on `skwd.wall.applied`,
rainglass unmaps and remaps its own surfaces (400 ms after the event, and again
at +2.9 s for a renderer that maps late). Verified on a headless sway with a
competing background surface; **not yet watched on niri.** If it ever loses
the race on niri, `rainglass reload` re-raises by hand. The fallback would be
the Bottom layer, at the cost of the desktop widgets.

## Lifecycle

- `rainglass.service` is **never started at login**. `rainglass toggle`/`on`
  starts it; the glass starts dry and rain builds over a few seconds.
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
rainglass flash           a lightning flash now
rainglass reload          re-read the wallpaper and re-raise
rainglass status          JSON: preset, settings, which picture per monitor
```

It talks to the running program with `qs --path <store dir> ipc call rainglass …`.
**The CLI and the service must name the same store path**: that is how `qs ipc`
finds the instance, and both come from the same `shell` derivation.

`set` changes the running program only; a rebuild changes the defaults.

## Settings: `my.rainglass`

Defaults are rock's tuning, settled on the preview page (draft 9). They are
also the **rain** preset.

| Option | Default | |
|---|---|---|
| `rain` | 0.40 | water on the glass |
| `fog` | 0.55 | condensation |
| `dropSize` | 0.75 | scale of every drop |
| `speed` | 1.00 | how fast drops form, run and fade |
| `wind` | 0.10 | slant, -1 to 1 |
| `outside` | 0.45 | rain streaks behind the glass |
| `gloom` | 0.30 | overcast dimming |
| `lightning` | true | double flash every 6–18 s, rarer in light rain |

**Presets never change `dropSize` or `lightning`**: those are taste, not
weather. The other presets (drizzle, downpour, storm) are fixed numbers in
`shell.qml`.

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
   size on a 1080-line monitor; drop a wallpaper on it).
2. Shader changes: everything from `// Hashes` down in `rain.frag` is the same
   code as the page's `<script id="fs">`. Change both.
3. Slider values go in `my.rainglass` (the page's "Settings to send me" box is
   already in that shape).

## Checking it works

```bash
rainglass on; sleep 8; rainglass status     # monitors: one picture per output
niri msg layers                             # rainglass under Background on each output
journalctl --user -u rainglass -f           # sources warnings, IPC errors
```

## Not done yet

- **The weather link.** Planned: a timer that maps the forecast to a preset or
  `off`, maybe humidity/temperature → fog.
- Pausing while a fullscreen game covers the monitor. It costs little, but zero
  would be better while gaming or streaming through Wolf.
