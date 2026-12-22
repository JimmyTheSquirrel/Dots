# ============================================================================
# R.E.P.O. mods — BepInEx and the ultrawide fix, pinned
# ============================================================================
#
# R.E.P.O. (Steam app 3241660) renders and lays its UI out for 16:9. On DP-2's
# 2560x1080 that means a stretched interface, and the game ships no option for
# it. The fix is a mod, and mods for it mean BepInEx.
#
# ── Which ultrawide mod, and why this one ────────────────────────────────────
# Thunderstore's /c/repo has three (checked 2026-12-19):
#
#   DiabolicalStudios-WidescreenSupport 1.0.0   90,895 downloads, 2025-03-03
#   b4rightnow-REPOUltrawide 1.0.1              33,743 downloads, 2025-03-03
#   NEDOSTUPN0-REPONativeUltrawide 1.1.1         1,258 downloads, 2026-11-15
#
# ⭐ The least popular one is the right one. The other two have not been touched
# in 21 months, and the most popular one's own description still says "Looking
# into the stretching issue" — stretching being the entire problem. This one
# ADAPTS the UI instead: HUD out to the true screen edges at the same margins
# as 16:9, menus across the full width, popups still centred, the cursor
# reaching the whole screen, and the "old TV" lens distortion toned down so the
# edges stay readable. Standalone, client-side only, any ratio wider than 16:9.
#
# ⚠️ It states compatibility with game v0.5.0; the installed game was 0.5.4 on
# 2026-12-19 (`REPO_Data/globalgamemanagers` carries the number). Same minor
# line, but untested against it. If a game update breaks it, that pin is the
# first suspect — not this module.
#
# ── BepInEx 5, not 6 ─────────────────────────────────────────────────────────
# ⭐ The game is Unity MONO, not Il2Cpp — `REPO_Data/Managed/Assembly-CSharp.dll`
# exists and there is no `GameAssembly.dll`. That settles it: BepInEx 5.x, and
# specifically the 5.4.2304 pack the mod declares as its dependency (the two
# older mods pin 5.4.2100).
#
# ── ⚠️⚠️ The Proton trap ─────────────────────────────────────────────────────
# BepInEx hooks the game through `winhttp.dll` dropped beside REPO.exe. Wine
# loads its OWN builtin winhttp unless told otherwise, so on Linux the launcher
# must carry:
#
#     WINEDLLOVERRIDES="winhttp=n,b" %command%
#
# Without it BepInEx is correctly installed and silently loads nothing — which
# reads exactly like a broken mod rather than a missing launch option. This is
# the single most common way this setup appears to fail.
#
# ⚠️ And that line CANNOT be set from here. Steam keeps per-app launch options
# in userdata/<id>/config/localconfig.vdf, which it holds in memory and rewrites
# wholesale when it exits, so an edit made while Steam runs is simply lost. It
# is also cloud-synced per account. Set it in the Steam UI, once.
#
# ── What is NOT declarative here, and why it cannot be ───────────────────────
# The game folder. Steam owns `steamapps/common/REPO` and will happily restore
# it from its own manifest on an update or a "verify integrity of game files",
# taking BepInEx with it. Nothing reproduces that folder from a config file —
# the same exception class as Battle.net's Wine prefix (Modules/Gaming/
# battlenet.nix) and Steam's compatdata.
#
# So what Nix owns is the pinned bytes and a re-runnable command: `repo-mods`
# fetches nothing at runtime, unpacks the hashed zips above into the folder,
# and refuses to touch a running game. What it deliberately does NOT own is
# `doorstop_config.ini` and `BepInEx/config/*` — those are generated and then
# belong to whoever edits them, so a re-run keeps them (the Luciole seam: the
# app wins, not Nix). ⭐ When mods stop loading after a game update, the answer
# is almost always to run `repo-mods` again.
#
# Adding another mod is one line in `my.repoMods.plugins`: pin the Thunderstore
# zip with
#   nix store prefetch-file https://gcdn.thunderstore.io/live/repository/packages/<full-name>.zip
# ============================================================================
{ ... }:
{
  flake.nixosModules.repo-mods = { config, lib, pkgs, ... }:
  let
    cfg = config.my.repoMods;

    thunderstore = { name, hash }: pkgs.fetchurl {
      url = "https://gcdn.thunderstore.io/live/repository/packages/${name}";
      inherit hash;
      inherit name;
    };

    bepinexPack = thunderstore {
      name = "BepInEx-BepInExPack-5.4.2304.zip";
      hash = "sha256-wF5q+VS9HGOF74XJ8ObOHh61D4rPYoCS+E3YqImxdgo=";
    };

    repoNativeUltrawide = thunderstore {
      name = "NEDOSTUPN0-REPONativeUltrawide-1.1.1.zip";
      hash = "sha256-1K5O1/ZMAh6xVkqr7Hlw1Z6IYGKAFt4xtaFbGSQUMeA=";
    };

    # Body in Resources/Scripts so `shellcheck` reaches it directly and there
    # is no ''${ } escaping to get wrong — the store paths arrive as defaulted
    # env vars, which also leaves them overridable for a one-off test.
    repo-mods = pkgs.writeShellApplication {
      name = "repo-mods";
      runtimeInputs = [
        pkgs.coreutils
        pkgs.findutils   # find -printf, listing what went in
        pkgs.gnugrep
        pkgs.procps      # pgrep, to refuse a running game
        pkgs.unzip
      ];
      text = ''
        # ── Generated by Modules/Gaming/repo-mods.nix ──
        : "''${REPO_GAME_DIR:=${cfg.gamePath}}"
        : "''${REPO_MODS_BEPINEX:=${bepinexPack}}"
        : "''${REPO_MODS_PLUGINS:=${lib.concatMapStringsSep " " toString cfg.plugins}}"
      '' + builtins.readFile ../../Resources/Scripts/repo-mods.sh;
    };

    repoModsOptions = { lib, ... }: {
      options.my.repoMods.gamePath = lib.mkOption {
        type = lib.types.str;
        default = "$HOME/.local/share/Steam/steamapps/common/REPO";
        description = ''
          The game folder, the one holding REPO.exe. Left as a `$HOME`-relative
          string rather than an absolute path so the command is correct for
          whoever runs it.

          ⚠️ Change this if Steam put the game in a second library folder —
          `steamapps/libraryfolders.vdf` lists them. The command checks for
          REPO.exe and says so rather than installing into an empty directory.
        '';
      };

      options.my.repoMods.plugins = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [ repoNativeUltrawide ];
        defaultText = lib.literalExpression "[ repoNativeUltrawide ]";
        description = ''
          Thunderstore mod zips to unpack into `BepInEx/plugins`. Each is
          expected to carry its dll(s) under `plugins/` in the zip, which is
          the Thunderstore convention; one that does not is named and skipped
          rather than silently half-installed.

          ⚠️ Dependencies are NOT resolved — Thunderstore's manifest lists them
          but nothing here reads it. A mod that needs another mod needs that
          one pinned here too, or it will load and then do nothing.
        '';
      };
    };
  in {
    imports = [ repoModsOptions ];

    environment.systemPackages = [ repo-mods ];
  };
}
