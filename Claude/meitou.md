# Meitou — the Kenshi engine, reimplemented

**Sisyphus only.** `Modules/Gaming/meitou.nix`, listed in
`Hosts/Sisyphus/system.nix`. Added 2026-12-18.

[MeitouClient](https://github.com/VlcekM/MeitouClient) is a C#/.NET
reimplementation of Kenshi's engine with its own Vulkan renderer, aiming to run
the original content, mods and saves unchanged. It ships **no game assets**: it
reads the installed Windows copy of Kenshi directly — here Steam's app 233860 at
`~/.local/share/Steam/steamapps/common/Kenshi` — with **no Proton and no Steam
client in the loop**. It is a native Linux binary reading Windows game data.

⚠️ It is **not** affiliated with Lo-Fi Games, and upstream says much of its code
and docs were written by AI coding agents under human direction. It is young
(first commit 2026-10-06) and moves fast.

## The three programs

| Command | What it is |
|---------|------------|
| `MeitouClient` | The game — the world with the Kenshi camera. The desktop entry ("Meitou") runs this. |
| `meitou-viewer` | A free camera over the world, with the Faithful/Meitou switches (F1–F8) and every renderer option (`meitou-viewer --world --help`). |
| `meitou-tools` | Modder/diagnostic commands over the game data — `meitou-tools` alone lists them. `meitou-tools formats` is the quickest "is my Kenshi path right" check. |

In game: **Tab** settings, **F10** lists the keys, **F11/F12** statistics/profiler,
**F5/F9** quicksave/quickload, **F2–F4** speed 1x/2x/5x, **Space** pause, **F7**
hides the interface. The engine also has multiplayer/dedicated-server modes
(`--server`, `--listen`) — `MeitouClient --help` is long and worth reading.

## What Nix owns

- **A pinned release zip**, not the launcher (below). Version + hash at the top
  of the module.
- `KENSHI_PATH` → `my.meitou.kenshiPath` (default: Steam's own library path).
- `MEITOU_DATA_DIR` → `my.meitou.dataDir` (default `~/.local/share/Meitou`).
- The desktop entry and its icon (fetched from the same release tag; the zip
  ships no icon, as upstream expects a terminal launch).

Both env vars are `--set-default`, so a one-off `KENSHI_PATH=… MeitouClient`
still wins — useful for a GOG copy or a second install.

## ⭐ Why the release zip and NOT the Meitou Launcher

Upstream's recommended route is the **Meitou Launcher**, which installs, updates
and mod-manages the game. That is the wrong shape for this repo: it is a
Velopack self-updater owning its own install folder, so what is on disk would be
whatever it last downloaded rather than what the flake says. The project also
publishes a plain `Meitou-<version>-linux-x64.zip` per release, which pins
exactly — so that is what the module fetches.

**The cost, honestly:** upstream releases roughly daily (0.31 → 0.34 inside two
days), so the pin goes stale fast, and mod management is manual — the game reads
`data/mods.cfg` in the **Kenshi** folder, which is the file the launcher would
have written.

To bump:

```bash
curl -s https://api.github.com/repos/VlcekM/MeitouClient/releases/latest | grep tag_name
nix store prefetch-file https://github.com/VlcekM/MeitouClient/releases/download/v<ver>/Meitou-<ver>-linux-x64.zip
```

Then edit `version` + `hash` in `Modules/Gaming/meitou.nix`. ⚠️ The game and the
launcher have **separate tags in the same repo** (`v0.38.1` vs
`launcher-v1.29.0`) — `/releases/latest` can return either, so check the tag's
shape before pasting it in.

**Not a source build**, though it could be: nixpkgs 26.05 has
`dotnetCorePackages.sdk_11_0`, which is the SDK the project wants. But
`buildDotnetModule` needs a committed NuGet lock regenerated on every bump —
daily, here — and the zip carries two binaries a source build would have to
fetch anyway (NVIDIA's NGX/DLSS runtime, and an unofficial Linux build of AMD's
FidelityFX SDK). Revisit if the cadence settles.

## ⭐ Where its state lives — and why a read-only store install is fine

The engine keeps `meitou.user.json` (**all** in-game settings), saves (`save/`),
look presets, tutorial state and every derived cache (shaders, terrain, navmesh,
LODs, impostors) in its **data folder** — `MEITOU_DATA_DIR`, default
`~/.local/share/Meitou` — **not** beside the executable. So settings persist
across version bumps, and nothing important wants to write into the store
(upstream's `docs/launcher.md` → *Data folder*).

⚠️ **The one exception is the log.** Verified 2026-12-18 by strace: the only
writes attempted in the program's own folder are `log.txt` and
`log_actions.txt`, which fail on the store with one warning line
(`log_actions.txt could not be opened (another game has it, or the folder is
read-only)`) and no other effect. **There is therefore no log file.** The same
lines go to **stdout** — run `MeitouClient` from a terminal when diagnosing; from
the desktop entry they land in the session journal.

⚠️ A symlink farm does **not** fix this: with the apphost copied into a writable
directory and every other file symlinked to the store, the engine still resolved
`log.txt` to the **store** path (strace, 2026-12-18). Don't retry that approach
— copying the whole 230MB tree per version is the only thing that would work,
and the log is not worth it.

## Packaging notes

- The zip is a **self-contained .NET publish**: CoreCLR, hostfxr and the native
  libraries (GLFW, OpenAL Soft, shaderc, freetype) all ship inside it. Nothing
  needs a dotnet runtime on the host.
- `autoPatchelfHook` handles the ELF side; everything found at **runtime** is
  dlopened, so it lives in the wrapper's `LD_LIBRARY_PATH` instead: the Vulkan
  loader, GLFW's Wayland and X11 backends, OpenAL's ALSA/Pulse backends, ICU and
  OpenSSL for .NET.
- ⚠️ **ICU is load-bearing, not optional.** Without it the engine `FailFast`s in
  `Meitou.Localisation.Loc.CultureOf` before a window ever opens — a bare stack
  trace with no message, which reads like a GPU fault and is not one.
- `liblttng-ust.so.0` is deliberately ignored (`autoPatchelfIgnoreMissingDeps`):
  CoreCLR's tracing provider wants LTTng 2.12 and nixpkgs has 2.13
  (`liblttng-ust.so.1`). nixpkgs' own dotnet packages ignore it too.
- `meta.license` carries `unfree` alongside `gpl3Plus` because of the bundled
  NVIDIA NGX/DLSS runtime (GPL-exempted upstream in `LICENSE-EXCEPTION.md`).

## Hardware

Sisyphus is **AMD**, so the FidelityFX/FSR path is the relevant one and **DLSS
is dead weight** (it needs an RTX card on NVIDIA's own driver). Upstream's
escape hatch if an NVIDIA machine ever closes at startup is `MEITOU_DLSS=0`.
Needs Vulkan 1.3, which the AMD driver gives.

## The niri rule

```kdl
window-rule {
  match app-id="^wiki.kenshi.meitou$"
  open-on-output "DP-2"
  open-fullscreen true
}
```

⭐ **The app-id is `wiki.kenshi.meitou`**, the title `MeitouClient`, shell
`xdg_shell` — **verified 2026-12-18 under a headless sway**, so rock's live
session was never touched (technique: `headless-quickshell-shader-testing`.
⚠️ `xwayland disable` in the test config or it collides with the live session's
`@/tmp/.X11-unix/X0`; `WLR_HEADLESS_OUTPUTS=1` or there is no output at all;
sway 1.12 does not log its display name, so take the new `wayland-N` socket).

Meitou is **not** a Steam app, so the generic `^steam_app_` games rule cannot
match it and `focus-follows-mouse` would otherwise decide which monitor it
opened on. ⚠️ The dots in the match are **deliberately unescaped**: `\.` is not
a valid KDL string escape, and a config niri cannot parse costs far more than a
regex that would also match `wikiXkenshiYmeitou`.

Only `MeitouClient` was checked; `meitou-viewer` may carry a different app-id.

## Verified on this machine, 2026-12-18

Against the real Steam Kenshi install, before and after packaging:

- `meitou-tools formats` read the install: 3995 `.hkt`, 3669 `.png`, 3277
  `.mesh`, … — the Kenshi path resolves with no environment set at all, from
  the wrapper's own defaults.
- `MeitouClient --no-gpu` loaded the **whole world** headlessly: 55154 game-data
  records, 768×768 terrain cells, 11708 placed buildings and 1819 map features
  across 913 zones, 88 towns, 9766 town buildings, then JIT'd 106860 methods.
- **The renderer works.** The GUI run under headless sway picked the discrete
  card by itself — `AMD Radeon RX 9060 XT (RADV GFX1200), driver radv Mesa
  26.1.8, Vulkan 1.4.354` — over the integrated Raphael and llvmpipe, and
  created swapchains (`B8G8R8A8Unorm`, 5 images, immediate present).
- The whole Sisyphus closure builds, and `niri validate` passes on the baked
  config with the rule in it.

**Untested:** a real session on rock's own monitors (it has never been launched
there), sound, and mods.

## Not done

- **No backups of `~/.local/share/Meitou`** — saves are user data and nothing in
  this repo touches them. Worth a thought if a playthrough gets serious:
  everything else on this estate holding user state (the shopping list, her
  requests, the messages) is backed up, and this is not.
- **Mods are manual** (`data/mods.cfg` in the Kenshi folder).
- **The pin goes stale fast** — see the bump recipe above.

## The launcher (the mod manager)

Upstream's **Meitou Launcher** is not how the game is installed here — the
pinned release above is — but it *is* the only thing that manages mods: it
lists what is on disk, pairs an RE_Kenshi plugin with its Meitou port, warns
when only one of a pair is enabled, and writes the load order to the Kenshi
folder's `data/mods.cfg`, which the pinned game reads. Nothing else in this
repo writes that file.

It ships only as an AppImage, so `my.meitou.launcher` (default true) turns on
`programs.appimage` with binfmt — after which it runs by double-click or by
path. ⚠️ Don't press its **Play**/install button: it would download a second
copy of the game into the data folder and drift from the flake's pin. Tick
mods there, launch with `MeitouClient`.

### ⭐⭐ ICU, twice

**The launcher dies before it draws anything without libicu.** Stock
`appimage-run`'s FHS environment has none, and the launcher is a .NET app whose
first act — Velopack parsing its own version — needs a culture, so it FailFasts
in `GlobalizationMode.Settings`:

```
Couldn't find a valid ICU package installed on the system. Please install libicu
```

⚠️ **This is invisible from a double-click**: no window, no dialog, nothing in
the data folder, and `launcher.json` never written. It reads exactly like "the
launcher does nothing" or "my mods don't show up" — which is how it presented
on 2026-12-18. Hence
`package = pkgs.appimage-run.override { extraPkgs = p: [ p.icu ]; }`.

That is the **same root cause** as the game's own ICU entry in `runtimeLibs` —
two separate .NET programs, each needing ICU handed to it on NixOS. If anything
Meitou-shaped fails instantly with a bare stack trace and no message, suspect
ICU first.

### ⚠️ Subscribed ≠ enabled

Steam downloads subscribed items to `steamapps/workshop/content/233860/<id>/`
whether or not anything uses them. Meitou loads **only** what `data/mods.cfg`
lists, and a fresh install's copy is **0 bytes** — so every mod is present and
none load, with no error to explain it. On 2026-12-18 that was 159 items and
24 GB on disk against an empty load order.

⚠️ Also seen the same day: Steam **reconciled the workshop folder to zero** and
deleted 26029 files (~23 GB) of previously-subscribed Kenshi content, logged in
`~/.local/share/Steam/logs/content_log.txt` as `645 active … 0 target`. The
trigger looked like Meitou querying subscriptions as app 233860 (it loads the
Steam API, `MEITOU_STEAM_CLIENT_PATH`), which is what makes Steam check. Expect
a launch to prompt a workshop sync.

### ⭐⭐ A plugin is version-gated, and Steam updates it under you

Every Meitou plugin ships a `meitou.json` beside its `.dll` carrying an
`apiVersion`, an `entry` and a **`gameVersion` range**:

```json
{ "id": "dxseba.directcontrol", "apiVersion": 2,
  "entry": "Meitou.DirectControl.DirectControlMod",
  "gameVersion": ">=0.37.0", "incompatible": ["dxseba.actionrpg"] }
```

⚠️⚠️ **The range is advisory — it is NOT enforced.** The client validates the
*format* of the string (`Meitou.Core` carries `gameVersion: a range string such
as ">=0.16.0 <0.17.0" is needed`) and nothing else: there is no version-refusal
message anywhere in the client, and `Feats` — which declares `<0.29.0` — loads
cleanly on 0.38.1 (checked 2026-12-21). ⛔ So do **not** read a range as "this
will not load".

⭐ What actually bites is the **API**. A plugin rebuilt against a newer client's
API breaks on an older one, and the author bumps the range to announce it:
Direct Control's changelog reads *"Rebuilt for MeitouClient 0.37.0 and updated
the minimum client version."* The range is therefore a good **planning signal**
for choosing a pin, and poor evidence about any single mod.

⚠️ Steam keeps workshop items current but **Nix pins the client**, so the gap
only ever opens in one direction. On 2026-12-20 the whole `dxseba.*` family —
68 mods, most of this setup — was rebuilt for client 0.37.0 while the pin was
still 0.34.0, and Direct Control stopped working.
⭐ So when several unrelated mods stop at once, suspect the pin, not the mods.

Audit the whole set against a candidate version before bumping (bash, no jq):

```bash
cd ~/.local/share/Steam/steamapps/workshop/content/233860
ge() { [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -1)" = "$2" ]; }
lt() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -1)" = "$1" ]; }
CLIENT=0.38.1
for f in */meitou.json; do
  id=$(grep -o '"id"[[:space:]]*:[[:space:]]*"[^"]*"' "$f" | head -1 | sed 's/.*: *"//;s/"//')
  gv=$(grep -o '"gameVersion"[[:space:]]*:[[:space:]]*"[^"]*"' "$f" | head -1 | sed 's/.*: *"//;s/"//')
  min=$(echo "$gv" | grep -o '>=[0-9.]*' | head -1 | tr -d '>=')
  max=$(echo "$gv" | grep -o  '<[0-9.]*' | head -1 | tr -d '<')
  [ -n "$min" ] && ! ge "$CLIENT" "$min" && echo "$id needs >=$min"
  [ -n "$max" ] && ! lt "$CLIENT" "$max" && echo "$id needs <$max"
done
```

⚠️ **Newest is not best.** Scored on 2026-12-21, against the 143 plugins
installed then:

| client | mods declaring support | |
|--------|-----------------|---|
| 0.34.0 | 61 / 143 | the pin that had drifted |
| 0.37.0 | 135 / 143 | |
| **0.38.1** | **135 / 143** | ⭐ newest version at the maximum — **the pin** |
| 0.39.1 | 133 / 143 | `kls-eyelashes`, `kls-living-eyes` cap at `<0.39.0` |
| 0.41.0 | 133 / 143 | newest upstream |

The 8 that declare support for no version at all are capped below 0.31 (the TimeLight set, Job
Lens, Feats, `kls-terrain-4k`) and need their authors to rebuild.

⚠️ A port's **keys are not the original's**. Direct Control's ini says `V`, but
the Meitou port moved it to **Shift+V** (first person **Shift+O**, third person
**U**) because the client already holds those keys — its README's *Port choices*
is the authority, not the shipped `WASDCombatPlugin.ini`.

### ⭐⭐ `mod-check` is how you actually know what loaded

The client's log cannot be written to a file (above), the journal does not catch
its stdout under niri, and `meitou.user.json` records only settings a mod has
*changed* — so a loaded-but-untouched mod leaves no trace on disk. None of that
tells you whether a mod loaded.

`meitou-tools mod-check <save folder>` does, headless and without touching the
running game:

```bash
S=/tmp/probe; cp -r ~/.local/share/Meitou/save/autosave0 "$S/save-probe"
mkdir -p "$S/probe-data"
MEITOU_DATA_DIR="$S/probe-data" meitou-tools mod-check "$S/save-probe" > "$S/modcheck.log"
grep -iE 'not loaded|initialized' "$S/modcheck.log"
```

⭐ Point `MEITOU_DATA_DIR` at a scratch folder and copy the save first: the probe
builds its own caches, and the live game is writing both. Copy the **oldest**
autosave, not the newest, which may be mid-write.

It prints `mods running the code of …` (every mod it attempts), then one line per
mod — `<id>: … initialized` / `loaded from <folder>` — and the real refusal
reasons, which are nothing to do with versions:

| reason | meaning |
|--------|---------|
| `failed to start: '<x>' is not a BUILDING of the loaded data` | the mod's data half is missing from the load order |
| `needs code mod '<id>', which is not installed` | a hard dependency, unlike Thunderstore's unresolved ones |
| `is incompatible with <mod> ('<id>'), which loads first; disable one of them` | the `incompatible` key in `meitou.json`, and this one **is** enforced |
| `failed to start: … requires a tested stock MeitouClient build` | the mod itself refuses our client |

Verified 2026-12-21 on this setup: 5 of 137 attempted mods were not loaded
(Bathhouse, Husbandry, KUO Kenshi Races, MeitouClientReflection, QueenBirthing),
and `dxseba.cheatmenu` and `dxseba.directcontrol` both printed `initialized`.
