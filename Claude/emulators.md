# Emulators — Ryubing

**Module:** `Modules/Gaming/ryubing.nix` — **Sisyphus only.**

**Ryubing** is the Nintendo Switch emulator: the community Ryujinx fork (official Ryujinx was shut
down Oct 2024). nixpkgs stable and unstable are both on 1.3.3.

⚠️ **The binaries are `Ryujinx`, `ryujinx` and `Ryujinx.sh` — there is no `ryubing` executable.** The
package ships its own `Ryujinx.desktop`, so the module declares no menu entry. (One with
`exec = "ryubing %f"` used to be here, and could never have launched.)

Pairing a controller: `Claude/niri.md` → *Bluetooth*.

## RPCS3 — removed 2026-12-25

rock had the PS3 emulator taken out. Sisyphus compiled it from source, again each time a library it
uses changed: cache.nixos.org has no copy, stable or unstable, and won't, because nixpkgs marks it
unfree over wolfSSL's licence to keep its build farm off it.

- The module, its first-run settings and the PS3 notes (preparing a game, DualSense, SSX's
  resolution) are in git at `4566014`: `Modules/Gaming/rpcs3.nix` and this file.
- If it ever comes back, upstream's own AppImage, pinned here and bumped by hand, would avoid the
  compiling. That wasn't tried.
- ⚠️ Removing it deleted nothing of rock's: settings, installed games and saves are in
  `~/.config/rpcs3`, caches in `~/.cache/rpcs3`.
