# ============================================================================
# Meitou — the open-source Kenshi engine, native, from the pinned release
# ============================================================================
#
# MeitouClient (github.com/VlcekM/MeitouClient, meitou.kenshi.wiki) is a C#/.NET
# reimplementation of Kenshi's engine with its own Vulkan renderer. It ships NO
# game content: it reads an installed, legal copy of Kenshi — here the Steam one
# (app 233860), the Windows game's files, read directly with no Proton in the
# loop. The engine is GPL-3.0-or-later; the bundled NVIDIA NGX/DLSS runtime and
# the unofficial AMD FidelityFX build carry their own licences, in
# licenses/ inside the package.
#
# ── Why the pinned release zip, and NOT the Meitou Launcher ──────────────────
# Upstream's recommended route is the Meitou Launcher, which installs the game,
# updates it and manages mods. That is precisely the wrong shape for this repo:
# it is a Velopack self-updater that owns its own install folder and replaces
# the game under us, so the version on disk would be whatever it last
# downloaded — not what the flake says. The project publishes a plain
# `Meitou-<version>-linux-x64.zip` per release, and that pins exactly.
#
# The cost is honest: upstream currently releases roughly daily (0.31 → 0.34 in
# two days), so this pin goes stale fast, and mod management is manual — the
# game reads `data/mods.cfg` in the Kenshi folder, which is what the launcher
# would have written.
#
#   To bump:
#     curl -s https://api.github.com/repos/VlcekM/MeitouClient/releases/latest | grep tag_name
#     nix store prefetch-file https://github.com/VlcekM/MeitouClient/releases/download/v<ver>/Meitou-<ver>-linux-x64.zip
#
# ── Why not a source build ───────────────────────────────────────────────────
# It would work: nixpkgs 26.05 has `dotnetCorePackages.sdk_11_0`, which is what
# the project needs. But `buildDotnetModule` wants a committed NuGet lock
# regenerated on every bump — daily, here — and the release zip also carries
# two binaries a source build would have to fetch anyway (NVIDIA's NGX/DLSS
# runtime and the unofficial FidelityFX build). Not worth it for a prebuilt
# that drops straight in. Revisit if the release cadence settles.
#
# ── What is NOT in Nix, and why that is fine here ────────────────────────────
# The game keeps its settings (`meitou.user.json`), saves (`save/`), look
# presets, tutorial state and every derived cache (shaders, terrain, navmesh,
# LODs) in its DATA FOLDER — `MEITOU_DATA_DIR`, below — not beside the
# executable. So a read-only store install loses nothing that matters, and
# settings survive a version bump. Verified 2026-12-18 by strace: the only
# writes attempted in the program's own folder are `log.txt` and
# `log_actions.txt`, which fail with one warning line and no other effect
# (docs/launcher.md → Data folder).
#
# ⚠️ That means there is no log FILE. The same lines go to stdout, so run
# `MeitouClient` from a terminal when diagnosing; started from the desktop
# entry they land in the session journal (`journalctl --user -b`).
#
# ── Sisyphus only ────────────────────────────────────────────────────────────
# Listed in Hosts/Sisyphus/system.nix. Kenshi is installed there and nowhere
# else; nothing stops Elektra importing it, but it would drag ~230MB of game
# engine onto her machine for a game she does not own — see
# `shared-module-cross-host-trap`.
{ ... }:
let
  # The game release, not the launcher: the two have separate tags in the same
  # repo (`v0.38.1` vs `launcher-v1.29.0`).
  version = "0.38.1";
  hash = "sha256-2uPqTU4sRZJzZ5yh7nhTPHs7Sy48aHjv+jIkZDJlxUA=";

  # The app icon, from the same tag so it cannot drift from the build. The zip
  # itself ships no icon — it is a terminal-launched program upstream.
  iconHashes = {
    "128x128" = "sha256-PzNMGC5Kuex+w7/wCD/9fT1TSAeqD3tUg2Qs/opdzgM=";
    "64x64" = "sha256-xX1oAO9EJSAdmeR3dlg02pLNYDbmHwt7VzhiAiNK5Ck=";
  };
in {
  flake.nixosModules.meitou = { config, lib, pkgs, activeUser, ... }:
  let
    cfg = config.my.meitou;

    icons = pkgs.runCommand "meitou-icons" { } (
      lib.concatStrings (lib.mapAttrsToList (dim: h:
        let
          px = lib.head (lib.splitString "x" dim);
          src = pkgs.fetchurl {
            name = "meitou-${px}.png";
            url = "https://raw.githubusercontent.com/VlcekM/MeitouClient/v${version}/assets/branding/meitou-${px}.png";
            hash = h;
          };
        in ''
          install -Dm644 ${src} "$out/share/icons/hicolor/${dim}/apps/meitou.png"
        '') iconHashes)
    );

    meitou = pkgs.stdenv.mkDerivation (finalAttrs: {
      pname = "meitou";
      inherit version;

      src = pkgs.fetchurl {
        url = "https://github.com/VlcekM/MeitouClient/releases/download/v${version}/Meitou-${version}-linux-x64.zip";
        inherit hash;
      };

      sourceRoot = "Meitou-${version}-linux-x64";

      nativeBuildInputs = with pkgs; [ unzip autoPatchelfHook makeWrapper ];

      # Link-time only. Everything the engine reaches for at RUNTIME is in
      # runtimeLibs below, because it dlopens it: GLFW picks its Wayland or X11
      # backend that way, OpenAL its audio backend, .NET its ICU and OpenSSL.
      buildInputs = with pkgs; [
        stdenv.cc.cc.lib
        zlib
        icu
        openssl
        vulkan-loader
        wayland
        libxkbcommon
      ];

      # CoreCLR's LTTng tracing provider only, and only when tracing is turned
      # on. nixpkgs' lttng-ust is 2.13 (liblttng-ust.so.1); .NET was built
      # against 2.12's .so.0, and nixpkgs' own dotnet packages ignore it too.
      autoPatchelfIgnoreMissingDeps = [ "liblttng-ust.so.0" ];

      dontBuild = true;
      dontConfigure = true;

      runtimeLibs = lib.makeLibraryPath (with pkgs; [
        vulkan-loader      # libvulkan.so.1 — the renderer and FidelityFX
        wayland            # + libwayland-cursor/egl, GLFW's Wayland backend
        libxkbcommon
        libdecor           # GLFW's Wayland decorations
        libx11             # the X11/XWayland backend
        libxcursor
        libxrandr
        libxi
        libxinerama
        libxxf86vm
        alsa-lib           # OpenAL Soft's backends
        libpulseaudio
        icu                # .NET globalisation — without it the engine
                           # FailFasts in Loc.CultureOf before a window opens
        openssl
        libffi             # NVIDIA's NGX runtime, per upstream's README
      ]);

      installPhase = ''
        runHook preInstall

        mkdir -p $out/share/meitou
        cp -r . $out/share/meitou

        # The bundled .so files sit beside the executables and are found
        # through the package's own share/meitou on the library path.
        for exe in meitou-viewer meitou-tools; do
          makeWrapper $out/share/meitou/$exe $out/bin/$exe \
            --prefix LD_LIBRARY_PATH : "$out/share/meitou:${finalAttrs.runtimeLibs}" \
            --set-default KENSHI_PATH "${cfg.kenshiPath}" \
            --set-default MEITOU_DATA_DIR "${cfg.dataDir}"
        done

        # The GAME, and only the game, goes through gamemoderun (2026-12-19).
        # ⭐ This engine is bound to ONE simulation thread, so nothing here is
        # fixed by more parallelism; what GameMode can offer is that thread
        # being scheduled promptly. What it actually applies is set in
        # Modules/Gaming/steam.nix (renice, the GPU perf level) — and read the
        # ⭐ there before expecting a frame from it: measured again later the
        # same day, in a loaded save rather than an early one, the GPU ran
        # 82–91% busy at 2.8–3.3 GHz and the main thread 82% of a core, so the
        # limit had moved to the renderer and the SETTINGS (several of Meitou's
        # distance sliders go past the ranges their own labels quote for the
        # game) rather than to how this one thread is niced.
        #
        # ⚠️ gamemoderun PREPENDS its own lib dir to LD_LIBRARY_PATH and keeps
        # what it inherits, so the --prefix below still resolves the bundled
        # .so files: the order ends up gamemode's libs, then ours.
        #
        # ⚠️ meitou-tools and meitou-viewer are left OUT on purpose — they are
        # headless batch commands, and a renice plus a pinned GPU clock is the
        # wrong trade for a long navmesh or mesh sweep.
        #
        # With no gamemoded running, gamemoderun warns on stderr and execs the
        # game anyway, so this stays safe on a host without programs.gamemode.
        #
        # ⚠️ The game writes its OWN desktop entry on first run, at
        # ~/.local/share/applications/wiki.kenshi.meitou.desktop, pointing
        # straight at share/meitou/MeitouClient — that route BYPASSES this
        # wrapper and gets no GameMode (and hardcodes the store path, so it
        # dangles on a version bump). Launch `MeitouClient` from PATH.
        makeWrapper ${lib.getExe' pkgs.gamemode "gamemoderun"} $out/bin/MeitouClient \
          --add-flags $out/share/meitou/MeitouClient \
          --prefix LD_LIBRARY_PATH : "$out/share/meitou:${finalAttrs.runtimeLibs}" \
          --set-default KENSHI_PATH "${cfg.kenshiPath}" \
          --set-default MEITOU_DATA_DIR "${cfg.dataDir}"

        runHook postInstall
      '';

      meta = {
        description = "Open-source reimplementation of the Kenshi engine";
        longDescription = ''
          A C#/.NET reimplementation of Kenshi's engine with its own Vulkan
          renderer, running the original game's content, mods and saves. No
          game assets are included: an installed legal copy of Kenshi is
          required.
        '';
        homepage = "https://meitou.kenshi.wiki/";
        downloadPage = "https://github.com/VlcekM/MeitouClient/releases";
        license = with lib.licenses; [ gpl3Plus unfree ]; # unfree: NVIDIA's NGX/DLSS runtime
        platforms = [ "x86_64-linux" ];
        mainProgram = "MeitouClient";
        sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
      };
    });

    meitouOptions = { lib, ... }: {
      options.my.meitou.launcher = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Whether to make the **Meitou Launcher** runnable, by turning on
          `programs.appimage` with binfmt registration.

          The launcher is NOT how the game is installed here — that is the
          pinned release above, and its Play/install button would download a
          second copy of the game into the data folder and drift from the pin.
          It is here as the **mod manager**: it is the thing that lists the
          mods on disk, pairs an RE_Kenshi plugin with its Meitou port and
          warns when only one of the pair is enabled, and writes the load
          order to the Kenshi folder's `data/mods.cfg` — which the pinned game
          then reads. Nothing else in this repo writes that file.

          ⚠️ Upstream ships it only as an AppImage, which NixOS cannot execute
          on its own: with no `appimage-run` and no binfmt handler a
          double-click does nothing at all and leaves no error, which is
          exactly how it looks when "the mods don't show up" (verified
          2026-12-18 — the AppImage was not even +x, and `launcher.json` had
          never been written).

          Set false if the launcher is gone and AppImage support is not wanted
          system-wide.
        '';
      };

      options.my.meitou.kenshiPath = lib.mkOption {
        type = lib.types.str;
        default = "/home/${activeUser}/.local/share/Steam/steamapps/common/Kenshi";
        description = ''
          The Kenshi install Meitou reads — the folder holding `kenshi_x64.exe`
          and `data/`. Passed as `KENSHI_PATH`.

          Meitou can find Steam and GOG installs by itself, and asks on the
          console when it cannot, saving the answer to
          `~/.config/meitou/config.json`. Setting it here instead keeps that
          first run from being an interactive step, which is the point of this
          repo; the default is Steam's own default library.

          ⚠️ It is set with `--set-default`, so `KENSHI_PATH=... MeitouClient`
          still overrides it for one run — useful for a second copy or a
          GOG install.
        '';
      };

      options.my.meitou.dataDir = lib.mkOption {
        type = lib.types.str;
        default = "/home/${activeUser}/.local/share/Meitou";
        description = ''
          Meitou's data folder (`MEITOU_DATA_DIR`): its settings
          (`meitou.user.json`), saves, look presets and every derived cache
          (shaders, terrain, navmesh, LODs). Shared by every version, so a
          version bump keeps settings and saves.

          This is already the default the engine picks with the variable unset;
          it is passed explicitly so the one piece of state this package has is
          named in the config rather than implied. ⚠️ Must be an absolute path
          or the engine ignores it and falls back to the home folder.

          Not a Nix-managed directory: saves are user data. Nothing in this
          repo backs it up.
        '';
      };
    };
  in {
    imports = [ meitouOptions ];

    environment.systemPackages = [ meitou icons ];

    # The Meitou Launcher is an AppImage, and NixOS cannot run one unaided.
    # binfmt so it runs by double-click or by path, like a normal program.
    # See my.meitou.launcher for why the launcher is here at all (the mod
    # manager, not the installer).
    programs.appimage = lib.mkIf cfg.launcher {
      enable = true;
      binfmt = true;
      # ⚠️ ICU, or the launcher DIES BEFORE IT DRAWS ANYTHING. Verified
      # 2026-12-18: stock appimage-run's FHS env has no libicu, and the
      # launcher is a .NET app whose very first act (Velopack parsing its own
      # version) needs a culture — so it FailFasts in
      # GlobalizationMode.Settings with "Couldn't find a valid ICU package
      # installed on the system". Nothing appears, nothing is logged where a
      # double-click would show it, and `launcher.json` is never written, so
      # it reads exactly like "the launcher does nothing".
      #
      # Same root cause as the game's own ICU requirement (see runtimeLibs
      # above) — a .NET app on NixOS needs ICU handed to it, twice over here.
      package = pkgs.appimage-run.override { extraPkgs = p: [ p.icu ]; };
    };

    home-manager.users.${activeUser} = {
      xdg.desktopEntries.meitou = {
        name = "Meitou";
        genericName = "Kenshi";
        exec = "MeitouClient";
        # Resolved from `icons` above, which is in systemPackages — so it lands
        # on /run/current-system/sw/share/icons, which IS on XDG_DATA_DIRS.
        # ⚠️ ~/.local/share/icons is NOT — see battlenet.nix's icon note for
        # the generic cog that mistake costs.
        icon = "meitou";
        comment = "The Kenshi engine, reimplemented — reads your Kenshi install";
        categories = [ "Game" "RolePlaying" ];
        terminal = false;
        settings = {
          # ⚠️ VERIFIED 2026-12-18 under a headless sway, not guessed:
          # the toplevel app-id is `wiki.kenshi.meitou` (title
          # "MeitouClient"). This is also what the niri rule in
          # Modules/Desktop/niri.nix matches to pin the game to DP-2.
          StartupWMClass = "wiki.kenshi.meitou";
        };
      };
    };
  };
}
