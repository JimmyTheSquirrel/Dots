# Steam Theming (Millennium)

**Module:** `Modules/Gaming/steam.nix`
**Theme source:** `Resources/Steam-Glass-Theme/`
**Millennium:** `pkgs.millennium`, from nixpkgs since 2026-12-29 (a flake input before)
**Used on:** Sisyphus (with Millennium) and Elektra (plain Steam, `my.steam.millennium = false`); the glass effect itself is Niri-only

## The one thing to understand first

**Steam's CEF surface has no alpha channel.** A `background: transparent` rule in
a Millennium theme does *not* show the wallpaper — it reveals Steam's own base
surface underneath. The see-through comes entirely from the Niri window rule:

```kdl
window-rule {
  match app-id="^steam$"
  opacity 0.85
}
```

Same arrangement as Spotify (0.75) and Helium (0.85). So the split of
responsibilities is:

| Layer | Job |
|-------|-----|
| Niri `opacity 0.85` | Makes the window see-through. This is the glass. |
| Millennium theme | Makes Steam *look right at 85%* — flattens the opaque blue-grey panel stack onto one near-black base. |

Chasing transparency in CSS instead of the window rule is a dead end. Don't.

The regex `^steam$` matches the client window only — in-game windows get
`steam_app_<id>`, so games are never faded.

## Millennium

### ⚠️ Where it hooks in moves with Steam (2026-12-29)

**Since November 2026 the Linux Steam client is 64-bit and lives in `steamrt64/`.** The hook used to sit in
`ubuntu12_32/`, which Steam no longer reads, so Millennium simply never started: no theme, no plugins,
Steam's own pop-ups back on the screen, and **no error anywhere**. rock saw it as *"steam notifications
are still on my screen"*. If all of that goes at once again, look at where Steam's own `steam` binary is
before anything else.

Millennium is a CSS/JS injector for the Steam client. It hooks Steam by
**replacing `libXtst.so.6`**: the bootstrap `.so` re-exports the real libXtst
symbols and spawns Millennium alongside Steam.

`Modules/Gaming/steam.nix` builds Steam in two layers:

- **`baseSteam`** is what every host gets: `pkgs.steam.override` with the
  `libpulseaudio`/`pipewire` audio fix in `extraLibraries`, plus
  `my.steam.extraEnv` (other modules' Steam-only environment. Today that is only
  `Modules/Gaming/wolf.nix`'s `SDL_GAMECONTROLLER_IGNORE_DEVICES`).
- **`millenniumSteam`** is `baseSteam.override (prev: …)`, used where
  `my.steam.millennium` is on. It *extends* `prev` through three knobs:
  - `extraLibraries`: Millennium + openssl, appended to the audio libs
  - `extraEnv`: `MILLENNIUM_RUNTIME_PATH_X64`
  - `extraProfile`: the two `libXtst.so.6` symlinks, in `steamrt64/` and `ubuntu12_64/`

The audio fix used to exist only inside the Millennium build. Elektra, which
turns Millennium off, therefore got plain `pkgs.steam` and none of the audio fix.
Keep it in the base layer.

The symlinks live in `extraProfile` (re-run on *every* Steam launch) rather than
a home-manager activation script, because Steam's self-updater rewrites
those folders and would clobber a one-shot symlink. This is the
"unavoidable imperative state" case from `CLAUDE.md` — it just self-heals.

**It comes from nixpkgs now.** Millennium stopped shipping a flake of its own on 2026-12-07 and points at
nixpkgs, which packages it (**3.8.0**) but not a Steam with it in, so the injection stays ours. It is in the
binary cache, so nothing is compiled. It patches the live Steam client, so if it breaks Steam, go back to the
version before.

### ⚠️ Millennium goes stale silently — and Steam updates break it

**Keep it current.** Steam self-updates on its own schedule and its
internal JS API is not stable. When Millennium falls behind, it does not fail
loudly — it wedges in a retry loop and everything *looks* fine.

Happened 2026-09-10: a Steam update removed `window.App.BFinishedInitStageOne`,
which Millennium polls to detect that Steam has finished starting. We were
pinned to an 2026-08-05 build, so it retried forever:

```
Uncaught (in promise) TypeError: window.App?.BFinishedInitStageOne is not a function
  source: https://millennium.ftp/<hash>/millennium.js
```

- **~250 errors/second**, roughly every 4 ms
- **230,397 occurrences** in a 50 MB sample, with *no other console output at all*
- grew `~/.local/share/Steam/logs/cef_log.txt` to **7.1 GB** (~4.4 GB/day; it
  does truncate when Steam restarts)
- **Millennium never reached its plugin loader** — the `quickcss-watcher` plugin
  logs on both success *and* failure and appeared in the log neither way

Diagnosis, in order:

```bash
# 1. is the injected JS erroring?
tail -c 2000000 ~/.local/share/Steam/logs/cef_log.txt \
  | grep -ao 'CONSOLE(1)\] "[^"]\{0,140\}' | sort | uniq -c | sort -rn | head
# 2. does the API it wants still exist in Steam?
grep -roh "BFinishedInitStageOne" ~/.local/share/Steam/steamui/ | wc -l   # 0 = Steam removed it
# 3. how far behind are we?
curl -s "https://api.github.com/repos/SteamClientHomebrew/Millennium/releases?per_page=10" \
  | grep -oE '"tag_name": *"[^"]*"|"published_at": *"[^"]*"'
```

The fix is a newer one: `nix flake update nixpkgs`, or `pkgs-unstable.millennium` in `steam.nix` when the
release is behind. **Check `cef_log.txt`'s size occasionally**
— a multi-GB file is the cheapest possible signal that the injector is wedged,
and nothing else surfaces it.

> **Millennium does not create windows.** It injects CSS/JS into contexts Steam
> already owns. When diagnosing focus-stealing, stray popups or window placement,
> Millennium is the wrong suspect — those are Steam's own toplevels plus niri
> window rules. Verified 2026-09-27: Steam's notification toasts are real 283×70
> windows, but **niri reports no window-open event for them** (override-redirect,
> so a niri `window-rule` cannot match them either).

## Paths (Linux — they are NOT under a common root)

| What | Where |
|------|-------|
| Themes | `~/.steam/steam/millennium/themes/<name>/` (`~/.steam/steam` → `~/.local/share/Steam`) |
| Config | `~/.config/millennium/config.json` |
| Plugins | `~/.local/share/millennium/plugins` |
| Logs | `~/.local/state/millennium/logs` |

Themes hang off the Steam dir (hardcoded `get_steam_path()`), everything else
off XDG. Easy to get wrong.

## Themes

Three are installed; `activeTheme` in `Modules/Gaming/steam.nix` picks which renders.

| Theme | Source | Role |
|-------|--------|------|
| **SpaceTheme** | `github:SpaceTheme/Steam`, pinned to commit `cbf0213` | **Active.** Dark, modular; the most-downloaded Millennium theme |
| Zehn | `github:yurisuika/Zehn`, pinned to tag `2026.8.9` | Alternative — Windows 10 Fluent Design |
| `dots-glass` | `Resources/Steam-Glass-Theme/` | Minimal fallback, see below |

Switch by editing `activeTheme`, or live in Steam via Millennium → Settings →
Themes (the activation script forces `activeTheme` back on the next rebuild).

**One Quick CSS drives all of them.** The generator emits SpaceTheme's variables
*and* Zehn's, plus a theme-neutral `--dots-accent-rgb` used by our own rules
(window glow, blue overrides). Setting variables an inactive theme doesn't read
is harmless, so switching themes keeps the matugen colours either way.

### Theme options are forced per theme

`conditionsForced` in `Modules/Gaming/steam.nix` is keyed by theme name, because each
theme names its options differently — a setting forced for Zehn does nothing
under SpaceTheme. Currently forced:

| Theme | Option | Value | Why |
|-------|--------|-------|-----|
| SpaceTheme | `What's New` | `Hide` | default `Compact` still shows it |
| SpaceTheme | `Always show sidebar` | `no` | keeps the game list out of Store/Community |
| SpaceTheme | `Sidebar on right` | `no` | game list on the left |
| SpaceTheme | `Scrollbars` | `yes` | **reads backwards** — see below |
| Zehn | `Color Mode` | `Dark` | default `Auto` can land on light |
| Zehn | `Show What's New` | `no` | |
| Zehn | `Foreground Color Mix` | `0` | had drifted to 81, greying the whole UI |

Only declared options are forced; everything else stays yours to change in the
Steam UI and survives rebuilds.

**`Scrollbars` reads backwards.** Upstream's description is *"Hides the
scrollbars in the SteamUI"*, so `yes` **hides** and the default `no` shows them.

### SpaceTheme

**Pinned to a COMMIT, not a tag.** Upstream stopped tagging — the newest tag is
`v202505024` from May 2025 while development ships straight to `main` — so a tag
would pin something 15 months stale.

```bash
nix-prefetch-git --url https://github.com/SpaceTheme/Steam --rev <sha>
```

Its colour system is **much better suited to matugen than Zehn's**: the whole
palette is bare `R, G, B` triplets in an 18-line `src/css/root.css`, which is
exactly matugen's output shape. No Windows-DWM indirection, no seven-variable
ramp to reconstruct — just `--st-accent-1` and `--st-accent-2`.

`--st-accent-2` (the hover/lighter variant) must come from matugen's
`primary_fixed`, **not** `primary_fixed_dim`: for many wallpapers the latter
resolves to the same value as `primary`, leaving hover states indistinguishable.

49 options, vs Zehn's 24. Ones worth knowing: `Sidebar only on hover`,
`Border radius`, `Window Controls` (Hide / Show / Show only on hover),
`Max Width` (default 1200 — low for an ultrawide), `Game cover shiny effect`.
Leave **`System accent colors` off** — it fights the matugen accent.

### The "SpaceTheme" label in the title bar

That is **Millennium**, not the theme — `SpaceTheme` appears nowhere in the
theme's CSS or JS, only in `skin.json`, the LICENSE and the README. Millennium
renders the active theme's name into Steam's title area, which is why no theme
option turns it off.

Two ways to deal with it, neither implemented yet:
- **Hide it** in `quick.css`. Live, no restart, but needs a live probe to get
  the selector (`steam -dev` makes this trivial).
- **Colour it** via Millennium's own `general.accentColor` in `config.json`
  (default `DEFAULT_ACCENT_COLOR`; it derives a light1..3 / dark1..3 ramp).
  Downside: that file is written at rebuild, so the colour would be static and
  would drift out of sync the first time the wallpaper palette changes.

### Zehn

**Pinned to a tag on purpose — do not track a branch.** Steam theming depends on
Steam's per-build hashed class names, so Zehn retags whenever a Steam update
breaks them (five tags in the first week of Aug 2026). An unpinned fetch would
silently restyle the client on an unrelated rebuild and make the build
non-reproducible. To bump:

```bash
nix-prefetch-git --url https://github.com/yurisuika/Zehn --rev refs/tags/<tag>
```

`UseDefaultPatches: false` — Zehn declares its own patch list, including
`https://.*.steampowered.com` and `https://steamcommunity.com`, so it themes
store and community pages too, not just the client chrome.

Zehn has ~24 options ("Conditions") under Millennium → Settings → Themes:
Color Mode, Transparency Effects, Content/Panel Roundness, Navbar/Titlebar Size,
Scrollbar Style, Background/Foreground Color Mix, and a Waifu overlay (off by
default). Millennium persists them to `themes.conditions.Zehn` in `config.json`.

**Nix only *seeds* those conditions, it does not force them** — Millennium writes
UI tweaks back to the same file, so forcing would revert your tweaks on every
rebuild. Only `Color Mode` is seeded (to `Dark`; Zehn's default is `Auto`, which
can land on the light variant). Tweak the rest freely in the Steam UI.

Zehn's "Transparency Effects" description mentions behind-window blur via the
**DWMX plugin — that is Windows-only** and does nothing here. The in-CEF
translucency still works and layers under the Niri opacity rule fine.

### dots-glass (fallback)

Kept because it targets *only* Steam's stable design-system classes, so it still
works on a Steam release Zehn hasn't caught up with yet. Deliberately minimal.

`Resources/Steam-Glass-Theme/` → installed to
`~/.steam/steam/millennium/themes/dots-glass/`.

Files are **copied, not symlinked** — Millennium serves theme files over its own
HTTP hook, and a dangling store symlink survives a GC worse than a plain copy.
The copy happens only when it is stale. Each theme folder, and the
`quickcss-watcher` plugin folder, holds a `.dots-source` file naming the store path
it was copied from. While that path is unchanged, a switch leaves the folder
alone. To force a re-copy, delete the folder (its marker goes with it) and
rebuild.

| File | Purpose |
|------|---------|
| `skin.json` | `UseDefaultPatches: true` + `RootColors: colors.css` |
| `colors.css` | `:root` hex variables |
| `libraryroot.custom.css` | Main client window |
| `friends.custom.css` | Friends list / chat (separate document) |

`UseDefaultPatches` pulls in Millennium's built-in map of Steam window titles →
target CSS file (`^Steam$`, `.ModalDialogPopup`, `.friendsui-container`, …), so
the theme doesn't have to declare patches itself.

There is intentionally **no `bigpicture.custom.css`** — Big Picture is fullscreen
gaming and glass there is wrong. Millennium's default patches reference the file;
a missing target just 404s harmlessly.

### Why dots-glass only styles dialogs and chrome

(This constraint is why Zehn is the active theme — Zehn accepts the maintenance
burden described here, and retags to keep up. dots-glass refuses it.)

**Steam exposes no global colour-token set.** Its `:root` blocks contain only
~156 layout variables and a handful of `--gp*` tokens — the actual UI colours are
hardcoded hex (`#1b2838`, `#23262e`, `#3d4450`) inside per-build **hashed class
names** like `._2H7sBdIRIS9AbCJmYyEMbz`, which change on every client update.

So the theme targets only Steam's **stable design-system classes**:
`.DesktopUI`, `.Dialog*`, `.Modal*`, `.title-*`, `.friendsui-container`,
`.FullModalOverlay`. The library grid keeps Steam's stock dark palette — it is
already dark, so it reads fine at 85%.

Verify the stable-class list against a new client with:

```bash
cd ~/.local/share/Steam/steamui/css
grep -ohE '\.[a-zA-Z][a-zA-Z0-9_-]{3,40}' library.css \
  | sort | uniq -c | sort -rn \
  | grep -vE '\.[a-zA-Z0-9_-]*[0-9A-Z]{4,}'   # drop hashed names
```

### colors.css must be hex-only

Millennium parses `RootColors` and exposes each variable in its in-Steam theme
editor (Settings → Themes → Edit). The parser only recognises **colour
literals** — an `rgba()` or `calc()` there is silently dropped. Translucent
overlays therefore live in `libraryroot.custom.css`, not `colors.css`.

The parsed values are cached into `config.json` under
`themes.themeColors.dots-glass`, and **the cached value wins over the file**
(Millennium only seeds from the file when the config key is null). So editing
`colors.css` after first run appears to do nothing — clear that config key first.

## Quick CSS — the local-tweak layer

`~/.config/millennium/quick.css`, **seeded by Nix** (`Modules/Gaming/steam.nix`)
as a plain writable file, then owned by matugen. See "quick.css must not be a
home-manager symlink" below. Millennium injects it into every Steam document on
top of whatever theme is active.

This is the right layer for local tweaks, confirmed by upstream: Zehn's own
`custom.css` says *"If you are using Millennium, use the Quick CSS feature
instead, as Millennium overwrites the Zehn folder during updates"*. Here Nix
also replaces a theme folder whenever that theme's pin changes, so anything put
in the theme directory is lost.

Millennium has a Quick CSS **editor** in its settings UI that writes to this same
path. Anything typed there is lost on the next wallpaper change, when matugen
re-renders the file.

## Zehn has no accent colour on Linux (fixed via Quick CSS)

Zehn's whole accent system resolves from a single variable:

```css
--zehn-rgb-accent: var(--SystemAccentColor-RGB, 210, 115, 138)
--zehn-color-accent: rgb(var(--zehn-rgb-accent))
/* + ~30 derived shades: accent-10..100, darken/lighten/negative-* */
```

`--SystemAccentColor-RGB` is a **Windows DWM value**. Nothing sets it on Linux,
and Steam does not define it either (verified: no hit for `SystemAccentColor`
anywhere in `~/.local/share/Steam/steamui/css`). Result: selections, borders and
status highlights render flat/black instead of coloured.

**Supplying `--SystemAccentColor-RGB` does NOT fix it.** That was the obvious
route and it was tried and verified not to work — Steam still rendered a
colourless accent. Don't re-attempt it. What is confirmed:

- Quick CSS *does* load — forcing `--zehn-rgb-accent: 255, 0, 0 !important`
  visibly turned the nav underline red.
- No other rule defines `--SystemAccentColor-RGB` (0 definitions across
  `variables.css`, `bootstrap.css` and the whole `option/` tree), and the only
  other `--zehn-rgb-accent` definition is inside
  `@media (prefers-contrast: more)`.
- So the indirection simply does not resolve in Steam's CEF. Reason unknown;
  the direct override works and that is what's used.

**The fix** is to set the seven derived triplets directly, with `!important`:

```css
:root {
  --zehn-rgb-accent-lighten-major:  255, 222, 174 !important;
  --zehn-rgb-accent-lighten-medium: 241, 190, 109 !important;
  --zehn-rgb-accent-lighten-minor:  241, 190, 109 !important;
  --zehn-rgb-accent:                241, 190, 109 !important;
  --zehn-rgb-accent-darken-minor:   125,  87,  14 !important;
  --zehn-rgb-accent-darken-medium:   96,  65,   0 !important;
  --zehn-rgb-accent-darken-major:    96,  65,   0 !important;
}
```

All seven, not just the base — Zehn uses the lighten/darken ramp for hover and
pressed states, and overriding only `--zehn-rgb-accent` leaves those on their
pink fallbacks. Values are bare `R, G, B` triplets, never hex: Zehn consumes
them as `rgb(var(--…))`.

**`Foreground Color Mix` also matters.** It blends
`--option-rgb-blend-foreground` (a cream) into every foreground colour. It had
drifted to `81`, which desaturates the whole UI toward grey-cream and was a large
part of why Steam looked colourless next to Zehn's own screenshots. Forced back
to Zehn's default of `0` in `zehnConditionsForced`.

### Debugging Steam's DOM

There isn't an easy way. Millennium launches steamwebhelper with
`--remote-debugging-pipe`, so the usual `.cef-enable-remote-debugging` marker
gives you **no TCP CDP port** to attach to. The practical loop is instead:

1. edit `~/.config/millennium/quick.css` by hand with an unmistakable value
2. `steam -shutdown`, relaunch, and screenshot with `noctalia msg screenshot-fullscreen DP-2`

That is how the accent behaviour above was established. Quick CSS is read at
Steam start, so every iteration needs a full restart.

## matugen (wired)

Steam follows the wallpaper like btop, noctalia and Spotify. The whole surface is
**one accent triplet** — Zehn derives ~30 shades from it.

`Modules/Gaming/steam.nix` uses the same two-instantiation trick as `Modules/Shell/btop.nix`,
so the seed and the template can't drift:

| | |
|---|---|
| `mkQuickCss` | the shared generator |
| static seed | literal hex (`fallbackAccent`), written by the activation script |
| `flake.lib.steam.matugenTemplate` | same file with matugen tokens; installed by `Modules/Desktop/skwd.nix` |

**Getting a bare `R, G, B` out of matugen:** use the integer channel accessors —

```
{{colors.primary.default.red}}, {{colors.primary.default.green}}, {{colors.primary.default.blue}}
```

`rgb` gives `rgb(128, 213, 211)` (parens included) which Zehn cannot use, and
matugen's engine is **not Tera** — `replace(from=…, to=…)` is a parse error; its
filters take colon args (`| lighten: 20.0`). Verified against matugen 4.0.0.

Filters also **do not chain into the channel accessors** — `{{colors.primary.default
| lighten: 20.0 | red}}` fails to parse. So the light→dark ramp Zehn wants comes
from distinct Material You roles instead, which are already tonal steps of the
same hue: `primary_fixed` → `primary_fixed_dim` → `primary` → `inverse_primary`
→ `primary_container`.

**Do not route this through `RootColors`.** Millennium caches parsed `RootColors`
into `themes.themeColors` and the cache wins over the file, so a matugen-rendered
`colors.css` is ignored after first run. Quick CSS has no such cache.

**No reload command needed.** Steam cannot be told to re-read Quick CSS from
outside, but the `quickcss-watcher` plugin (see "Live reload" below) turns on
Millennium's own file watcher at startup. A new accent applies live.

### TRAP: a rebuild updates the template, NOT the rendered file

This one bit three times in a single session — the border vanishing, the accent
not applying, and SpaceTheme rendering blue.

`quick.css` is **matugen-owned**. A rebuild copies the new template to
`~/.config/skwd-wall-v2/matugen/templates/steam-quick.css`, but the rendered
`~/.config/millennium/quick.css` is only rewritten when matugen next runs — i.e.
**on a wallpaper change**. So edits to the generator look like they did nothing,
and it is tempting to go debugging CSS that is not actually loaded.

Check which is which before assuming anything is broken:

```bash
grep -c st-accent ~/.config/skwd-wall-v2/matugen/templates/steam-quick.css    # template
grep -c st-accent ~/.config/millennium/quick.css                              # rendered
```

Mismatch = stale render, not a CSS bug. Change the wallpaper to force it.

Worth fixing properly: a rebuild should re-render from the current palette
(matugen can read a saved palette via its `json` subcommand) instead of waiting
for a wallpaper change.

### quick.css must not be a home-manager symlink

matugen rewrites that exact path on every wallpaper change and store symlinks are
read-only. It is seeded as a plain writable file using btop's refresh rule: write
the seed only when the file is missing, or when it is still byte-identical to the
seed installed last time (i.e. matugen hasn't taken ownership yet). Once matugen
owns it, editing the generator stops clobbering live colours — to force a reseed,
delete `~/.config/millennium/quick.css` and rebuild.

## Live reload (working)

`Modules/Gaming/steam.nix` installs a tiny Millennium plugin, `quickcss-watcher`, whose
only job is to call `Core_WatchQuickCss` at startup. That registers Millennium's
file watcher on `quick.css`; on change it runs `UpdateStylesLive`, which walks
every open Steam window and swaps the stylesheet contents in place. Wallpaper
change → Steam recolours instantly, no restart. Confirmed working.

**The ffi call must use the two-argument overload**,
`ffi("core", "Core_WatchQuickCss")`. Millennium's own settings panel uses the
one-arg form because it *is* the core plugin; from a third-party plugin that
fails with `Millennium Error: plugin not running`.

**Writes must preserve the inode.** `printf >>` and `cat >` are fine; **`sed -i`
is not** — it writes a temp file and renames, which swaps the inode and the
watcher never fires. Relevant when hand-testing.

Plugin loading is logged to `~/.local/share/Steam/logs/` (not
`~/.local/state/millennium/logs`, which never gets created):

```bash
grep -ih "quickcss-watcher" ~/.local/share/Steam/logs/*.txt | tail -3
```

## Steam's own hardcoded blues

Zehn does not recolour these; they are literal hex gradients in Steam's
`library.css`. Overridden in the Quick CSS generator against Steam's **stable**
design-system classes, so they survive client updates:
`DialogButton.Primary`, `DialogToggleField_Option.Active`, `DialogSlider_Value`,
`div.ModalPosition_TopBar`. More will exist on store/community pages — add them
the same way.

## Debugging: use `steam -dev`

**Start here next time.** `steam -dev` adds a Console entry to Steam's menu bar
and enables inspect-element on the client — element picker, DOM tree, live CSS
editing. Steam runs **CEF 85**, so treat it as Chrome 85 devtools (no modern
`:has()` behaviour).

This session was done without it, by grepping minified CSS and screenshotting
with `grim`, which was slow and produced two wrong conclusions. Don't repeat that.

**A pixel diff between screenshots is NOT a valid check.** The Steam window is
translucent over an animated wallpaper; a control diff with no change at all
measured 5.6e7 against a real change's 6.9e7. Compare crops visually instead.

## Sidebar / game list

Steam ships a **CSS-module map inside its JS**, which is how to get real
selectors instead of guessing:

```bash
grep -ohE '"?GameIcon"?: *"[A-Za-z0-9_-]+"' ~/.local/share/Steam/steamui/chunk~2dcc5aaf7.js
```

Known keys: `GameIcon`, `GameListEntryContainer`, `GameListEntryName`. As of
2026-08-11 `GameIcon` was `_3wJBzhlh-X4xC3GHyKmDQ1`.

**These hashes change on every Steam update.** Deliberately NOT hardcoded in
`steam.nix`. The idea worth building: extract them at activation time and
generate the rules, so the styling self-heals — something even SteamUI-OldGlory
doesn't do (it has a manual "Remake JS" button for exactly this churn).

Unresolved:
- **Sidebar width.** `.DesktopUI > div > div:first-child` highlights the sidebar
  exactly, but setting `width` on it does nothing, and without `:not(:last-child)`
  it also matches the account dropdown and collapses the game grid. The real
  sizing element is elsewhere — find it with `steam -dev`. Try dragging the
  divider first; Steam may resize natively and persist it.
- **Cover art per row.** Not possible in CSS: rows carry no `data-appid`, no
  app-id attribute and no `/library/app/` href (all three probed, zero matches).
  The art *is* on disk (`~/.local/share/Steam/appcache/librarycache/`, 210 ×
  `library_600x900.jpg`, 465 × `header.jpg`). Would need a Millennium plugin
  reading each row's app id from React state.

Reference: [SteamUI-OldGlory](https://github.com/Jonius7/SteamUI-OldGlory) —
modular SCSS + JS tweaks for exactly this area, good source of working selectors.

### flake.lib needed declaring

`Modules/Core/flake-lib.nix` declares `flake.lib` as `lazyAttrsOf raw`. flake-parts
leaves undeclared flake outputs as `types.raw`, which refuses to merge, so
`steam.nix` exporting `flake.lib.steam` alongside `btop.nix`'s `flake.lib.btop`
failed eval with *"Define the value only once"*. Any future module exporting
`flake.lib.<name>` now just works.

## Applying changes

```bash
sudo nixos-rebuild switch -p Sisyphus --flake .#rock-Sisyphus --option eval-cache false
```

- **Theme CSS changes** need only a Steam restart (or Millennium's "Reload UI").
- **Niri opacity changes need a re-login** — the compositor reads only the baked
  store config.

## TRAP: the hiPrio `steam` wrapper in niri.nix

`Modules/Desktop/niri.nix` puts a `lib.hiPrio (writeShellScriptBin "steam" …)`
in `environment.systemPackages` to add `-no-cef-sandbox`. Because it is hiPrio it
**wins the `steam` name in the system path**, and the Steam `.desktop` override
in the same file routes through `steam-open` → `steam`, so *every* launch goes
through it.

It must wrap **`config.programs.steam.package`**, never `pkgs.steam`. Wrapping
bare `pkgs.steam` silently discards everything `Modules/Gaming/steam.nix` configures.
It did exactly that until 2026-08-10, shadowing both the Millennium injection and
the libpulseaudio/pipewire audio fix.

**Why this is nasty:** `nix eval …config.programs.steam.package` shows the
override applied, and the FHS profile genuinely contains `MILLENNIUM_RUNTIME_PATH`
— the package is built correctly and is in the closure. It just isn't the one
that runs. Verify what actually launches, not what evaluates:

```bash
cat "$(readlink -f /run/current-system/sw/bin/steam)"   # which package does it exec?
ls -l ~/.local/share/Steam/steamrt64/libXtst.so.6       # must be a store symlink
```

A missing `libXtst.so.6` means Millennium's `extraProfile` never ran, which means
the wrong Steam launched. Anything else you add to `programs.steam.package` in
future is subject to the same trap.

## Notifications: Steam's pop-ups go to noctalia

Steam's desktop pop-ups (a friend online or playing, a message, a controller) arrive as
ordinary noctalia notifications with the Steam logo, and Steam's own windows stay hidden
(2026-12-26, rock: they were *"popping up randomly on my screen"*). Steam has no setting for
this and a niri rule can't match those windows, so it is a second small Millennium plugin,
**`steam-notifications`**: `Resources/Steam-Notifications/`, installed and enabled by
`Modules/Gaming/steam.nix` wherever Millennium is on (Sisyphus; Elektra has it off).

- `main.lua` patches the one line of Steam's UI that shows each pop-up, so ours is asked
  first; `index.js` reads the text out of the hidden window; `main.lua` runs
  `notify-send` by store path (Steam's container has none, but it does see `/nix`).
- ⚠️ The line it patches moved from a `chunk~….js` into `library.js` with the 64-bit client; the plugin takes
  either (2026-12-29). Not yet seen in a real Steam.
- **Steam's own pop-up still appears** when the plugin isn't loaded, `notify-send` fails, or
  there is nothing to read. Pop-ups inside a game's overlay are left alone.
- Clicking the notification does not open the chat or game. Steam's sound isn't played.
- They carry the app name `Steam`, so `[notification.filter.<name>]` with `match = "steam"`
  can quieten them in noctalia, or keep them out of its history.
- ⚠️ **If Steam's own pop-ups come back after a Steam update**, the patched line has changed:
  Millennium's log says `find pattern had no match` for `steam-notifications`. Compare the
  pattern with upstream's, `Nykorin/millennium-steam-toast-notify` (MIT), which this follows.
- **Always the Steam logo**, not the friend's picture (rock: so it is clear they are Steam's).
  It is one file copied out of Papirus at build time, given by path.

## Steam account / Friends state — NOT managed by Nix

None of this is declarative. It is Steam's own state, and nothing in this repo
writes any of it — worth knowing before blaming a module.

| What | Where |
|---|---|
| Account login, auto-login, offline mode | `~/.steam/steam/config/loginusers.vdf` |
| `AutoLoginUser` | `~/.steam/registry.vdf` |
| Friends/chat prefs, persona state | `userdata/<accountid>/config/localconfig.vdf` |

**`"SignIntoFriends"` in `localconfig.vdf` is the "click Friends → Sign in every
launch" bug.** It is the *"Sign in to Friends & Chat when Steam starts"* toggle.
At `0`, Steam logs into your **account** perfectly — `connection_log.txt` shows a
clean `RecvMsgClientLogOnResponse 'OK'` with a valid JWT — but never connects the
friends/chat service, so the panel sits signed out. Diagnosed 2026-09-27 after
the healthy connection log had ruled out any credential problem.

```bash
grep -n "SignIntoFriends" ~/.local/share/Steam/userdata/*/config/localconfig.vdf
```

⚠️ **Steam rewrites `localconfig.vdf` on exit**, so an edit made while Steam is
running is silently clobbered. Close Steam first, or just use the UI
(Friends & Chat → gear → the same toggle), which is the cleaner route.

Nearby in the same file: `FriendStoreLocalPrefs_<id>` holds `ePersonaState`
(`0` Offline, `1` Online, **`7` Invisible** — currently 7, deliberately). That is
a *separate* key from `SignIntoFriends`: Invisible means fully connected to
friends and chat while appearing offline to others, which is not the same as
being signed out.

**Rule out the account login first.** `logs/connection_log.txt` records every
logon attempt with the JWT and its expiry, so one look there separates "Steam
can't log in" from "a Steam setting is off" — they present identically as
"Steam keeps asking me to sign in".

## Troubleshooting

**"Steam asks me to sign in every launch":** check `SignIntoFriends` above — the
account login is probably fine. Confirm in `logs/connection_log.txt`.

**Millennium not loading:** first check the hiPrio wrapper trap above. Then check
the symlink actually points into the store —
`ls -l ~/.local/share/Steam/steamrt64/libXtst.so.6`. If it points at a real
libXtst, Steam updated and the profile hasn't re-run; relaunch Steam.

**Logs:** `~/.local/state/millennium/logs`

**Theme not listed in Steam:** `skin.json` failed to parse. Millennium marks the
theme `failed` and silently falls back to `default`.

**Steam broken after an update:** roll back the generation. Millennium is beta
and patches the live client.

**Colour edits in `colors.css` ignored:** the cached `themes.themeColors` entry
is shadowing the file — see above.
