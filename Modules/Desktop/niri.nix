{
  self,
  inputs,
  ...
}: let
  # ── Keybinds: single source of truth ────────────────────────────────────────
  # Consumed twice, both derived from this one list:
  #   1. perSystem → the `binds` attrset baked into the wrapped niri package.
  #      That baked file is the ONLY keybind config the compositor ever reads.
  #   2. flake.nixosModules.niri → ~/.config/niri/niri-keybinds.kdl, which exists
  #      solely so noctalia's kenn/keybind-cheatsheet plugin has a file to parse.
  #
  # `title` becomes hotkey-overlay-title and `category` becomes the plugin's
  # `// #"…"` grouping comment (it prefers those over its own action-name
  # heuristic); the baked `binds` schema consumes `action` alone.
  # Add a bind here and both outputs stay in step — never hand-edit the KDL.
  # Panel column order. Within each category the convention is:
  # plain Mod binds first, then Mod+Shift binds, then Mod+WheelScroll last.
  #
  # ⚠️ Possibly obsolete on skwd v2 — do not remove on a static-wallpaper test.
  # 2026-09-15: with skwd-walld running and a static wallpaper, `playerctl
  # --list-all` showed only `spotify`, no skwd-music on the bus at all. Either v2
  # dropped the inert player, or it only appears for video / Wallpaper Engine
  # wallpapers. These flags cost nothing, so they stay until someone checks with
  # a video wallpaper playing. Same for the blacklist in Modules/Desktop/noctalia.nix.
  #
  # Bare `playerctl` targets the first MPRIS bus name it finds, and skwd-daemon
  # registers an inert `org.mpris.MediaPlayer2.skwd-music` that sorts before
  # `spotify`. It advertises CanControl/CanPlay/CanGoNext = true but does
  # nothing, so every media key silently went nowhere. Prefer spotify, fall back
  # to a real player (browser video), never skwd-music.
  playerctlCmd = "playerctl --player=spotify,%any --ignore-player=skwd-music";

  keybindCategories = [
    "Applications"
    "Window Management"
    "Workspace - Navigation"
    "Workspace - Movement"
    "Workspace - Management"
    "Screenshots"
    "Media"
  ];

  mkKeybinds = {
    pkgs,
    lib,
  }: [
    # ── Applications ──
    {
      key = "Mod+Return";
      title = "Terminal";
      category = "Applications";
      action.spawn-sh = lib.getExe pkgs.kitty;
    }
    {
      key = "Mod+E";
      title = "Files";
      category = "Applications";
      # A bare command, NOT `lib.getExe pkgs.<something>`, and that matters.
      #
      # These binds are baked into the wrapped niri package at `perSystem` (see
      # the header of this file), and that single package is shared by Sisyphus
      # and Apollo. A store path here lands in BOTH closures, so pointing this
      # at Luciole directly would make Apollo compile a C++ file manager plus its
      # Rust librsvg rebuild into a rescue stick that has no use for one.
      #
      # So each host that imports this module says what `file-manager` is:
      #   Sisyphus -> Luciole      (Modules/Desktop/luciole.nix)
      #   Apollo   -> Thunar       (Hosts/Apollo/system.nix)
      # Elektra does not import niri; her Mod+E is hyprland's $fileManager.
      action.spawn-sh = "file-manager";
    }
    {
      key = "Mod+F";
      title = "Browser";
      category = "Applications";
      action.spawn-sh = "helium";
    }
    {
      key = "Mod+D";
      title = "Launcher";
      category = "Applications";
      action.spawn-sh = "noctalia msg panel-toggle launcher";
    }
    {
      key = "Mod+W";
      title = "Wallpaper";
      category = "Applications";
      # v2 has no `skwd` CLI and no resident picker process: the binary starts
      # the picker on demand (~150ms) and exits when closed, so there is
      # nothing to toggle. Re-running it focuses the existing instance.
      action.spawn-sh = "skwd-wall-v2";
    }
    {
      key = "Mod+B";
      title = "Keybind Cheatsheet";
      category = "Applications";
      action.spawn-sh = "noctalia msg panel-toggle kenn/keybind-cheatsheet:cheatsheet";
    }
    {
      key = "Mod+M";
      title = "Edit Widgets";
      category = "Applications";
      action.spawn-sh = "noctalia msg desktop-widgets-edit";
    }
    {
      key = "Mod+R";
      title = "System Rebuild";
      category = "Applications";
      # The system-rebuild panel (Modules/Desktop/rebuild-panel.nix, Sisyphus
      # only). Plain IPC like Mod+B's cheatsheet, so nothing lands in Apollo's
      # closure; where the plugin isn't loaded, noctalia just says so. Mod+R was
      # Reset Height, which moved to Mod+Ctrl+R (niri's own default for it).
      action.spawn-sh = "noctalia msg panel-toggle rock/rebuild:panel";
    }
    {
      key = "Mod+H";
      title = "Clipboard History";
      category = "Applications";
      # Stashd (Modules/Desktop/stashd.nix, Sisyphus only). A bare command like
      # Mod+L's, so nothing lands in Apollo's closure, where it does nothing.
      action.spawn-sh = "stashd popup";
    }
    {
      key = "Mod+L";
      title = "Lock Screen";
      category = "Applications";
      # Rainlock, the rain lock screen (Modules/Desktop/rainglass.nix, Sisyphus
      # only). A bare command like Mod+Shift+R's, so nothing lands in Apollo's
      # closure, where this bind does nothing. The power menu's Lock
      # (Mod+Shift+Delete, then 1) runs the same command, through
      # my.noctalia.lockCommand.
      action.spawn-sh = "rainlock";
    }
    {
      key = "Mod+Shift+R";
      title = "Rain on the Glass";
      category = "Applications";
      # A bare command for the same reason as Mod+E's `file-manager`: these binds
      # are baked into the niri package Apollo shares, so a store path here would
      # drag Quickshell into the rescue stick. `rainglass` exists on Sisyphus only
      # (Modules/Desktop/rainglass.nix); on Apollo this bind does nothing.
      action.spawn-sh = "rainglass toggle";
    }
    {
      key = "Mod+Shift+Delete";
      title = "Power Menu";
      category = "Applications";
      action.spawn-sh = "noctalia msg panel-toggle session";
    }
    {
      key = "Mod+Shift+Slash";
      title = "Hotkey Overlay";
      category = "Applications";
      action.show-hotkey-overlay = _: {};
    }

    # ── Window Management ──
    # Fullscreen is Mod+Shift+F only; the duplicate Mod+F11 bind was dropped.
    {
      key = "Mod+Q";
      title = "Close Window";
      category = "Window Management";
      action.close-window = _: {};
    }
    {
      key = "Mod+A";
      title = "Overview";
      category = "Window Management";
      action.toggle-overview = _: {};
    }
    {
      key = "Mod+V";
      title = "Toggle Float";
      category = "Window Management";
      action.toggle-window-floating = _: {};
    }
    {
      key = "Mod+Shift+F";
      title = "Fullscreen";
      category = "Window Management";
      action.fullscreen-window = _: {};
    }

    # ── Workspace - Navigation ── (move focus)
    {
      key = "Mod+Left";
      title = "Focus Left";
      category = "Workspace - Navigation";
      action.focus-column-left = _: {};
    }
    {
      key = "Mod+Right";
      title = "Focus Right";
      category = "Workspace - Navigation";
      action.focus-column-right = _: {};
    }
    {
      key = "Mod+Up";
      title = "Workspace Up";
      category = "Workspace - Navigation";
      action.focus-workspace-up = _: {};
    }
    {
      key = "Mod+Down";
      title = "Workspace Down";
      category = "Workspace - Navigation";
      action.focus-workspace-down = _: {};
    }
    {
      key = "Mod+1";
      title = "Workspace 1";
      category = "Workspace - Navigation";
      action.focus-workspace = 1;
    }
    {
      key = "Mod+2";
      title = "Workspace 2";
      category = "Workspace - Navigation";
      action.focus-workspace = 2;
    }
    {
      key = "Mod+3";
      title = "Workspace 3";
      category = "Workspace - Navigation";
      action.focus-workspace = 3;
    }
    {
      key = "Mod+4";
      title = "Workspace 4";
      category = "Workspace - Navigation";
      action.focus-workspace = 4;
    }
    {
      key = "Mod+5";
      title = "Workspace 5";
      category = "Workspace - Navigation";
      action.focus-workspace = 5;
    }
    {
      key = "Mod+WheelScrollUp";
      title = "Scroll Left";
      category = "Workspace - Navigation";
      action.focus-column-left = _: {};
    }
    {
      key = "Mod+WheelScrollDown";
      title = "Scroll Right";
      category = "Workspace - Navigation";
      action.focus-column-right = _: {};
    }

    # ── Workspace - Movement ── (move the focused column)
    # Native actions, like focus-workspace above. These used to be spawn-sh
    # round-trips through `niri msg action …`, which forked a shell and a second
    # niri process per keypress to reach the same action.
    {
      key = "Mod+Shift+Left";
      title = "Move Column Left";
      category = "Workspace - Movement";
      action.move-column-left = _: {};
    }
    {
      key = "Mod+Shift+Right";
      title = "Move Column Right";
      category = "Workspace - Movement";
      action.move-column-right = _: {};
    }
    {
      key = "Mod+Shift+Up";
      title = "Move to Workspace Up";
      category = "Workspace - Movement";
      action.move-column-to-workspace-up = _: {};
    }
    {
      key = "Mod+Shift+Down";
      title = "Move to Workspace Down";
      category = "Workspace - Movement";
      action.move-column-to-workspace-down = _: {};
    }
    {
      key = "Mod+Shift+1";
      title = "Move to Workspace 1";
      category = "Workspace - Movement";
      action.move-column-to-workspace = 1;
    }
    {
      key = "Mod+Shift+2";
      title = "Move to Workspace 2";
      category = "Workspace - Movement";
      action.move-column-to-workspace = 2;
    }
    {
      key = "Mod+Shift+3";
      title = "Move to Workspace 3";
      category = "Workspace - Movement";
      action.move-column-to-workspace = 3;
    }
    {
      key = "Mod+Shift+4";
      title = "Move to Workspace 4";
      category = "Workspace - Movement";
      action.move-column-to-workspace = 4;
    }
    {
      key = "Mod+Shift+5";
      title = "Move to Workspace 5";
      category = "Workspace - Movement";
      action.move-column-to-workspace = 5;
    }

    # ── Workspace - Management ── (column sizing within a workspace)
    {
      key = "Mod+J";
      title = "Cycle Width";
      category = "Workspace - Management";
      action.switch-preset-column-width = _: {};
    }
    {
      # Was Mod+R until that became System Rebuild (2026-12-03).
      key = "Mod+Ctrl+R";
      title = "Reset Height";
      category = "Workspace - Management";
      action.reset-window-height = _: {};
    }

    # ── Screenshots ──
    # `grim` needs the `-` operand to write to stdout, and `$(slurp)` must stay
    # quoted: slurp prints "x,y WxH", so an unquoted expansion word-splits and
    # grim reads the "WxH" half as an output filename instead.
    # Full-screen capture (was Mod+S) removed — region capture only.
    {
      key = "Mod+Shift+S";
      title = "Screenshot Region";
      category = "Screenshots";
      action.spawn-sh = "grim -g \"$(slurp)\" - | wl-copy";
    }

    # ── Media ──
    {
      key = "XF86AudioRaiseVolume";
      title = "Volume Up";
      category = "Media";
      action.spawn-sh = "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+";
    }
    {
      key = "XF86AudioLowerVolume";
      title = "Volume Down";
      category = "Media";
      action.spawn-sh = "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-";
    }
    {
      key = "XF86AudioMute";
      title = "Mute";
      category = "Media";
      action.spawn-sh = "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
    }
    {
      key = "XF86AudioMicMute";
      title = "Mute Mic";
      category = "Media";
      action.spawn-sh = "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle";
    }
    # Numpad minus (the key directly above numpad +) as a mic mute toggle, on
    # rock's ask. `KP_Subtract` is the keysym that key sends with Num Lock both
    # on and off — unlike KP_1/KP_End, the numpad operators do not change
    # keysym with the Num Lock state, so one bind covers both.
    #
    # Deliberately BARE, with no modifier: that means niri swallows numpad minus
    # globally and no application ever sees it again. Nothing here uses it, but
    # if something ever does (an emulator, Blender, a game), the fix is to make
    # this `Mod+KP_Subtract` rather than to add an exception.
    #
    # Goes through noctalia rather than straight to `wpctl` so the mute shows on
    # screen. A mute key you cannot see the state of is worse than none, and
    # noctalia's own dispatcher is what raises the mic OSD — the same path the
    # bar's mic button takes. It toggles the default source either way.
    {
      key = "KP_Subtract";
      title = "Mute Mic";
      category = "Media";
      action.spawn-sh = "noctalia msg mic-mute";
    }
    {
      key = "XF86AudioNext";
      title = "Next Track";
      category = "Media";
      action.spawn-sh = "${playerctlCmd} next";
    }
    {
      key = "XF86AudioPrev";
      title = "Prev Track";
      category = "Media";
      action.spawn-sh = "${playerctlCmd} previous";
    }
    {
      key = "XF86AudioPlay";
      title = "Play / Pause";
      category = "Media";
      action.spawn-sh = "${playerctlCmd} play-pause";
    }
    {
      key = "XF86AudioPause";
      title = "Play / Pause";
      category = "Media";
      action.spawn-sh = "${playerctlCmd} play-pause";
    }
  ];

  # The wrapper-modules `binds` schema is {"<key>".<action> = <arg>;} — drop the
  # cheatsheet-only metadata and hand it the action attrset.
  mkNiriBinds = args:
    builtins.listToAttrs (map (b: {
      name = b.key;
      value = b.action;
    }) (mkKeybinds args));

  # Render the same list into the KDL dialect the cheatsheet plugin tokenises.
  mkKeybindsKdl = {
    pkgs,
    lib,
  }: let
    binds = mkKeybinds {inherit pkgs lib;};
    renderBind = b: let
      action = builtins.head (builtins.attrNames b.action);
      value = b.action.${action};
      arg =
        # `_: {}` is how the wrapper-modules schema spells a no-argument action.
        if lib.isFunction value
        then ""
        else if builtins.isInt value
        then " ${toString value}"
        else " \"${lib.escape ["\\" "\""] value}\"";
      # Plain string, not '' '' — an indented string would strip the leading spaces.
    in "  ${b.key} hotkey-overlay-title=\"${b.title}\" { ${action}${arg}; }";
    renderCategory = category:
      "  // #\"${category}\"\n"
      + lib.concatMapStringsSep "\n" renderBind
      (builtins.filter (b: b.category == category) binds);
  in
    pkgs.writeText "niri-keybinds.kdl" ''
      // Generated from mkKeybinds in Modules/Desktop/niri.nix — do not edit.
      // Parsed by noctalia's kenn/keybind-cheatsheet plugin; niri never reads it.
      binds {
      ${lib.concatMapStringsSep "\n\n" renderCategory keybindCategories}
      }
    '';

  # config.kdl is the plugin's default `niri_config`; it follows the includes.
  # noctalia.kdl is written by noctalia's own niri theme template.
  niriIncludesKdl = pkgs:
    pkgs.writeText "niri-config-includes.kdl" ''
      // Generated from Modules/Desktop/niri.nix — do not edit.
      // Entry point for noctalia's kenn/keybind-cheatsheet plugin only.
      include "noctalia.kdl"
      include "niri-keybinds.kdl"
    '';
in {
  flake.nixosModules.niri = {
    config,
    pkgs,
    lib,
    activeUser,
    ...
  }: let
    # Apollo imports this module but neither Steam nor Spicetify, so everything
    # below that launches one of them is gated on the module that provides it.
    # Ungated, the steam wrapper's `config.programs.steam.package` (which
    # defaults to pkgs.steam whether or not Steam is enabled) and the Spotify
    # .desktop icon's `pkgs.spotify` store path dragged BOTH clients into the
    # rescue stick, behind launchers for programs it does not have.
    steamEnabled = config.programs.steam.enable;
    # programs.spicetify is a Home Manager option, declared only when
    # Modules/Apps/spicetify.nix is imported — hence `or false`.
    spotifyEnabled = config.home-manager.users.${activeUser}.programs.spicetify.enable or false;
  in {
    programs.niri = {
      enable = true;
      package = self.packages.${pkgs.stdenv.hostPlatform.system}.wrappedNiri;

      # Thunar is the file manager, so the portal's file chooser is the plain
      # GTK one rather than Nautilus's. Left at its default (true), the niri
      # module adds Nautilus to services.dbus.packages purely to back
      # xdg-desktop-portal-gnome's FileChooser — a second file manager in the
      # closure for one dialog.
      useNautilus = false;
    };

    # The X server, keymap, XCURSOR_*/NIXOS_OZONE_WL, Bluetooth and
    # hardware.graphics are shared with Hyprland and live in
    # Modules/Desktop/desktop.nix; the greeter is Modules/Boot/sddm.nix. Only
    # what is niri's own stays here.
    services.displayManager.defaultSession = "niri";

    # Portals: nothing to configure. programs.niri writes its own
    # /etc/xdg/xdg-desktop-portal/niri-portals.conf (gnome first, then gtk; gtk
    # for Access/Notification/FileChooser, gnome-keyring for Secret) and pulls
    # in both xdg-desktop-portal-gnome and -gtk itself. A `config.common`
    # mapping used to sit here as well, and it was dead: under
    # XDG_CURRENT_DESKTOP=niri the portal reads niri-portals.conf and never
    # falls back to the common portals.conf.

    environment.sessionVariables = {
      GTK_USE_PORTAL = "1";
    };

    environment.systemPackages = with pkgs; [
      # No xwayland-satellite here: niri spawns it itself from the absolute
      # store path baked into its config (`xwayland-satellite.path` below), so a
      # copy on PATH was never used.
      playerctl
      kdePackages.qttools # Provides qdbus6 for Noctalia D-Bus calls
    ] ++ lib.optionals steamEnabled [
      # Wrapped steam with GPU workaround for niri.
      #
      # MUST wrap config.programs.steam.package, NOT pkgs.steam. This script is
      # hiPrio, so it wins the `steam` name in the system path and every launch
      # goes through it — including the .desktop override further down, via
      # steam-open. Wrapping bare pkgs.steam therefore silently discards
      # everything Modules/Gaming/steam.nix configures: it shadowed the Millennium
      # injection *and* the libpulseaudio/pipewire audio fix, both of which
      # looked correctly applied in `nix eval` while never reaching a real
      # launch. Fixed 2026-08-10 — see Claude/steam.md.
      (lib.hiPrio (writeShellScriptBin "steam" ''
        exec ${config.programs.steam.package}/bin/steam -no-cef-sandbox "$@"
      ''))
      # Steam launcher for Noctalia: niri msg action spawn fails to start Steam
      # without a brief delay (known niri issue #2463). sleep 1 fixes it.
      (writeShellScriptBin "steam-open" ''
        if pgrep -x steam >/dev/null; then
          steam steam://open/games &
        else
          sleep 1 && steam "$@" &
        fi
      '')
    ] ++ lib.optionals spotifyEnabled [
      # Spotify startup launcher: delayed start for session init, opens to liked songs.
      # Used in niri spawn-at-startup — needs the sleep for session initialization.
      (writeShellScriptBin "spotify-startup" ''
        LIKED_SONGS="spotify:collection:tracks"
        # Booting straight into the lock screen (my.rainglass.lock.atBoot)
        # leaves the login keyring shut until the password is typed there.
        # Spotify asking for it before then would leave a keyring prompt
        # waiting on the desktop, so wait for it to open. Only a positive
        # "locked" waits: after an ordinary login it is open already, and with
        # no keyring or no login collection the call fails and this goes on.
        while [ "$(${pkgs.systemd}/bin/busctl --user get-property org.freedesktop.secrets \
                  /org/freedesktop/secrets/collection/login \
                  org.freedesktop.Secret.Collection Locked 2>/dev/null)" = "b true" ]; do
          sleep 1
        done
        sleep 3  # Wait for desktop/session to fully initialize
        # Once Spotify's CDP port is ready, apply saved matugen colors
        (
          sleep 8
          for _i in 1 2 3 4 5; do
            if ${pkgs.curl}/bin/curl -sf http://127.0.0.1:9222/json/list >/dev/null 2>&1; then
              spotify-apply-colors
              break
            fi
            sleep 3
          done
        ) &
        exec spotify \
          --disable-gpu-sandbox --use-gl=angle --use-angle=swiftshader \
          --remote-debugging-port=9222 \
          --uri="$LIKED_SONGS"
      '')
      # Spotify manual launcher: no sleep, handles fresh launch + already-running.
      # Used by the .desktop file so the app launcher opens Spotify to liked songs.
      # Avoids infinite recursion by never replacing the 'spotify' binary in PATH.
      (writeShellScriptBin "spotify-open" ''
        LIKED_SONGS="spotify:collection:tracks"
        if ! pgrep -x spotify >/dev/null; then
          # Fresh launch — pass URI directly, Spotify opens straight to playlist
          spotify \
            --disable-gpu-sandbox --use-gl=angle --use-angle=swiftshader \
            --remote-debugging-port=9222 \
            --uri="$LIKED_SONGS" "$@" &
        else
          # Already running — navigate via D-Bus MPRIS
          dbus-send --dest=org.mpris.MediaPlayer2.spotify \
            /org/mpris/MediaPlayer2 \
            org.mpris.MediaPlayer2.Player.OpenUri \
            string:"$LIKED_SONGS" 2>/dev/null || true
        fi
      '')
    ];

    # NOTE: pointer confinement for games is handled by gamescope, NOT by anything
    # in this file. There used to be a `game-lock` script on Mod+G that confined the
    # pointer by turning every other output OFF — removed 2026-08-05, that side effect
    # was never wanted (it also relocated the disabled monitor's windows and workspaces
    # and never moved them back).
    #
    # Niri still has no confinement primitive as of 26.04: `niri msg action` lists no
    # pointer/confine/grab action, and a `confine-pointer` window rule fails
    # `niri validate` as an unexpected node. A Wayland client cannot grab the pointer
    # on another client's behalf either, so no external helper can do it.
    #
    # Use gamescope instead — it is a nested compositor that owns the pointer outright.
    # Already available via programs.steam.gamescopeSession (Modules/Gaming/steam.nix).
    # Per-game Steam launch options:
    #   gamescope -W 2560 -H 1080 -f --force-grab-cursor -- %command%
    # `--force-grab-cursor` forces relative mouse mode so the cursor cannot leave the
    # game. Games that request zwp_pointer_constraints_v1 themselves already work
    # unaided — this is for the ones that don't, usually borderless-windowed mode.
    #
    # NOTE: `wallpaper-restore` used to live here — a login-time swaybg instance
    # that painted the niri overview backdrop, matched by a `^wallpaper$`
    # layer-rule. Removed 2026-09-15 along with the rest of the swaybg
    # workaround: skwd v2 serves the backdrop natively from its own
    # `skwd-paper-backdrop` surface, enabled by `niri.overviewBackdrop` in
    # ~/.config/skwd-wall-v2/config.json and matched by the layer-rule further
    # down this file. That retires three moving parts — this script, its
    # spawn-at-startup entry, and the swaybg swap block that used to sit in
    # noctalia-sync-wallpaper (which is now gone entirely).

    home-manager.users.${activeUser} = {
      # Override Steam .desktop so the app launcher uses steam-open (with sleep 1 delay).
      # Niri's spawn mechanism requires a delay or Steam silently fails (niri issue #2463).
      xdg.desktopEntries.steam = lib.mkIf steamEnabled {
        name = "Steam";
        exec = "steam-open %U";
        icon = "steam";
        terminal = false;
        categories = ["Network" "FileTransfer" "Game"];
        mimeType = ["x-scheme-handler/steam" "x-scheme-handler/steamlink"];
      };

      # Override Spotify .desktop so the app launcher uses spotify-open instead of spotify.
      # This means the launcher always opens Liked Songs without touching the spotify binary.
      xdg.desktopEntries.spotify = lib.mkIf spotifyEnabled {
        name = "Spotify";
        genericName = "Music Player";
        exec = "spotify-open %U";
        # The icon NAME the spotify package installs into share/icons/hicolor,
        # not a `${pkgs.spotify}/…` path: a store path pulled the vanilla client
        # into the closure next to the spiced one just to borrow its PNG.
        icon = "spotify-client";
        terminal = false;
        categories = ["Audio" "Music" "Player" "AudioVideo"];
        mimeType = ["x-scheme-handler/spotify"];
      };

      # Stable symlink to the full baked niri config (keybinds + window rules) — this is
      # the file the compositor actually runs. The wrapper-modules config lives at a store
      # path that changes every rebuild, so this is a fixed path for inspecting it.
      # Debug aid only; nothing reads it at runtime.
      home.file.".config/niri/niri-full-config.kdl".source =
        "${self.packages.${pkgs.stdenv.hostPlatform.system}.wrappedNiri}/niri-config.kdl";

      # ~/.config/niri/config.kdl and the niri-keybinds.kdl it includes exist ONLY for
      # noctalia's kenn/keybind-cheatsheet plugin, which parses config.kdl (its built-in
      # default for the `niri_config` setting) and follows the `include` directives there.
      #
      # Niri itself NEVER reads these files. The wrapped package pins its own config path,
      # so ~/.config/niri/config.kdl is not consulted even with NIRI_CONFIG unset — check
      # with `env -u NIRI_CONFIG niri validate`, which reports the store path. Editing
      # niri-keybinds.kdl therefore cannot change a live keybind; edit mkKeybinds and
      # rebuild, which regenerates this file from the same list as the baked config.
      #
      # Both files are installed as real files rather than home.file symlinks (the plugin
      # snapshots paths and a store symlink swap can race its reader) and are rewritten
      # unconditionally, so they never drift from the baked config.
      # `after = ["writeBoundary"]` is the raw form of lib.hm.dag.entryAfter — home-manager's
      # lib.hm extension is only in scope inside home-manager.users.<name> submodules, and
      # this is a NixOS module. Ordering after writeBoundary keeps `--dry-run` read-only;
      # the previous "after linkGeneration" wrote to $HOME even on a dry run.
      home.activation.niriCheatsheet = {
        after = ["writeBoundary"];
        before = [];
        data = ''
          mkdir -p "$HOME/.config/niri"
          install -m 644 ${mkKeybindsKdl {inherit pkgs lib;}} "$HOME/.config/niri/niri-keybinds.kdl"
          install -m 644 ${niriIncludesKdl pkgs} "$HOME/.config/niri/config.kdl"

          # noctalia writes noctalia.kdl from its niri theme template on first run; seed an
          # empty one so a fresh install has no dangling include for the plugin to chase.
          [ -e "$HOME/.config/niri/noctalia.kdl" ] || : > "$HOME/.config/niri/noctalia.kdl"

          # Drop the plugin's parsed-bindings cache so it re-reads the regenerated file.
          rm -f "$HOME/.local/state/noctalia/plugins/data/kenn/keybind-cheatsheet/bindings-cache.json"
        '';
      };
    };

    # Disable GNOME SSH agent to avoid conflict with programs.ssh.startAgent
    services.gnome.gcr-ssh-agent.enable = false;
  };

  perSystem = {
    pkgs,
    lib,
    ...
  }: let
    # ── wallpaper-bridge: a picture for the session's first second ──────────
    # The login used to go greeter (the wallpaper, raining) → black → niri's
    # bare background with only noctalia's bar on it → skwd's wallpaper pops
    # in → the rain builds. skwd-walld is a user unit on
    # graphical-session.target, so its first frame lands well after niri's.
    #
    # This puts the SAME picture the greeter was just showing up first thing:
    # /var/lib/rainglass-greeter/wallpaper.jpg (Modules/Desktop/rainglass.nix's
    # greeterDir; written by rainglass-greeter-wall, readable by anyone) on the
    # Background layer with swaybg. skwd's surface comes up later on the same
    # layer and the NEWEST surface in a layer draws on top, so it covers this
    # without any rule; once niri lists it, this waits a moment for skwd to
    # have painted and exits, taking swaybg with it. 30 s at most either way.
    #
    # ⚠ Not the old `wallpaper-restore` (deleted 2026-09-15, see the NOTE
    # further down this file): that one lived for the whole session and
    # painted the overview backdrop through a `^wallpaper$` layer-rule. There
    # is no such rule now, and this one is gone a few seconds after login.
    #
    # The package is shared with Apollo and with any niri host without
    # rainglass: there the picture is not there and this exits at once.
    # spawn-at-startup gets no full PATH, hence every store path spelled out.
    wallpaperBridge = pkgs.writeShellScript "wallpaper-bridge" ''
      pic=/var/lib/rainglass-greeter/wallpaper.jpg
      [ -r "$pic" ] || exit 0
      ${lib.getExe pkgs.swaybg} -m fill -i "$pic" &
      bg=$!
      trap 'kill "$bg" 2>/dev/null' EXIT
      for _ in $(${pkgs.coreutils}/bin/seq 60); do
        if ${lib.getExe pkgs.niri} msg --json layers 2>/dev/null \
          | ${lib.getExe pkgs.jq} -e 'any(.[]; .namespace == "skwd-paper" or .namespace == "skwd-wall-vk")' >/dev/null; then
          # Listed is not yet drawn: give skwd time to load and show its picture.
          ${pkgs.coreutils}/bin/sleep 3
          exit 0
        fi
        ${pkgs.coreutils}/bin/sleep 0.5
      done
    '';

    # GLSL shared by the window-open and window-close shaders below: value
    # noise, fBm over it, and a domain-warped fBm. Both animations used to carry
    # an identical copy of all four functions; interpolating one copy keeps them
    # from drifting apart. (Interpolation does not re-indent, so in the
    # generated config these lines sit flush left inside the shader string —
    # whitespace only, GLSL does not care.)
    glslNoise = ''
      float hash(vec2 p) {
          return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
      }

      float noise(vec2 p) {
          vec2 i = floor(p);
          vec2 f = fract(p);
          f = f * f * (3.0 - 2.0 * f);
          float a = hash(i);
          float b = hash(i + vec2(1.0, 0.0));
          float c = hash(i + vec2(0.0, 1.0));
          float d = hash(i + vec2(1.0, 1.0));
          return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
      }

      float fbm(vec2 p) {
          float v = 0.0;
          float amp = 0.5;
          for (int i = 0; i < 6; i++) {
              v += amp * noise(p);
              p *= 2.0;
              amp *= 0.5;
          }
          return v;
      }

      float warpedFbm(vec2 p, float t) {
          vec2 q = vec2(fbm(p + vec2(0.0, 0.0)),
                        fbm(p + vec2(5.2, 1.3)));

          vec2 r = vec2(fbm(p + 6.0 * q + vec2(1.7, 9.2) + 0.25 * t),
                        fbm(p + 6.0 * q + vec2(8.3, 2.8) + 0.22 * t));

          vec2 s = vec2(fbm(p + 5.0 * r + vec2(3.1, 7.4) + 0.18 * t),
                        fbm(p + 5.0 * r + vec2(6.7, 0.9) + 0.2 * t));

          return fbm(p + 6.0 * s);
      }
    '';
  in {
    # The wrapper-modules package is used as-is. It already carries
    # `passthru.providedSessions = [ "niri" ]` (copied from pkgs.niri), which is
    # what programs.niri's displayManager.sessionPackages needs for SDDM to list
    # the session. There used to be a `niri-with-delay` symlinkJoin around it
    # whose bin/niri was a one-line `exec <wrapped niri> "$@"` — no delay, no
    # change, just an extra exec and a second copy of the package tree.
    packages.wrappedNiri = inputs.wrapper-modules.wrappers.niri.wrap {
      inherit pkgs;
      settings = {
        # Disable client-side decorations
        prefer-no-csd = _: {};

        # Niri pops its built-in "Important Hotkeys" overlay at every session start
        # by default — i.e. on every login out of SDDM. Mod+Shift+Slash still opens
        # it on demand (and Mod+B opens the noctalia cheatsheet panel).
        hotkey-overlay.skip-at-startup = _: {};

        # Screenshot save location
        screenshot-path = "~/Pictures/Screenshots/Screenshot from %Y-%m-%d %H-%M-%S.png";

        # Shared by every host that runs niri, and this package is per-system, not
        # per-host — so Apollo's config spawns spotify-startup too, finds no such
        # command (Modules/Apps/spicetify.nix is not on Apollo), and niri just
        # logs it. Harmless.
        spawn-at-startup = [
          # Before anything can draw: on a machine that boots straight into its
          # lock screen (Sisyphus, my.rainglass.lock.atBoot), this holds the
          # screen black until Rainlock is up, so nothing of the desktop shows
          # before the password. A bare name like spotify-startup below: where
          # nothing defines it (Apollo, Sisyphus with atBoot off) niri logs it
          # and moves on. Claude/rainglass.md -> Booting into the lock.
          "rainlock-veil"
          # The greeter's picture, until skwd's own is up (wallpaperBridge).
          # Right after the veil (which sits over it while there is one), so
          # the session's first frames are the wallpaper, not black.
          "${wallpaperBridge}"
          # Launch shell/bar first for instant visual feedback
          "noctalia"
          # D-Bus environment setup runs in background (& at end)
          "sh -c 'dbus-update-activation-environment --systemd --all &'"
          "sh -c 'systemctl --user import-environment --all &'"
          # Clear stale Spotify singleton locks left over from previous sessions/reboots
          "sh -c 'rm -f ~/.cache/spotify/SingletonLock ~/.cache/spotify/SingletonSocket'"
          "spotify-startup"
        ];

        xwayland-satellite.path = lib.getExe pkgs.xwayland-satellite;

        # Cursor
        cursor.xcursor-theme = "Bibata-Modern-Classic";
        cursor.xcursor-size = 24;

        # Input settings
        input.keyboard.xkb.layout = "us";
        input.mouse.accel-profile = "flat";
        # max-scroll-amount "0%" is what stops the left edge of the screen
        # yanking the view sideways. Without it, moving the pointer to the edge
        # lands it on the sliver of the neighbouring column, focus follows it,
        # and niri scrolls that column into view — so a stray mouse movement
        # silently changes what you're looking at. "0%" keeps focus-follows-mouse
        # for windows already fully on screen and refuses any focus change that
        # would require scrolling. NOT hot-corners, which are separately off.
        # The `_: { ... }` form emits KDL *properties* on the node
        # (`focus-follows-mouse max-scroll-amount="0%"`). A plain attrset would
        # emit child nodes instead, which niri rejects here.
        input.focus-follows-mouse = _: { max-scroll-amount = "0%"; };
        input.touchpad.tap = _: {};

        # Layout
        layout.gaps = 4;
        layout.center-focused-column = "never";
        layout.focus-ring.width = 0; # Disable focus ring (using border instead)
        layout.border.width = 2;
        layout.border.active-color = "#333333";
        layout.border.inactive-color = "#333333";
        # What niri draws where no layer-shell surface covers an output: the
        # session's very first frames, before wallpaperBridge or skwd is up.
        # niri's default is a dark grey, which read as a flash; black makes
        # that moment join the black the constellation splash ends on. It is
        # also the colour Rainlock's boot veil freezes (Claude/rainglass.md ->
        # Booting into the lock). The wallpaper covers it the rest of the time.
        # (Main set the greeter's near-black, #06080b, on the same day for the
        # picture splash; the merge kept black, which is what Sisyphus boots.)
        layout.background-color = "#000000";

        # Default column width (100% = full monitor width)
        layout.default-column-width.proportion = 1.0;

        # Window rules as raw KDL (wrapper-modules can't generate the correct match syntax)
        extraConfig = ''
          animations {
            window-open {
              duration-ms 1500
              curve "ease-out-cubic"
              custom-shader r"
                ${glslNoise}
                vec4 open_color(vec3 coords_geo, vec3 size_geo) {
                    float p = niri_clamped_progress;
                    vec2 uv = coords_geo.xy;
                    float seed = niri_random_seed * 100.0;

                    float t = p * 12.0 + seed;

                    float fluid = warpedFbm(uv * 2.0 + seed, t);

                    vec2 center = uv - 0.5;
                    float dist = length(center * vec2(1.0, 0.7));

                    float appear = (1.0 - dist * 1.2) + (1.0 - fluid) * 0.7;
                    float reveal = smoothstep(appear + 0.5, appear - 0.5, (1.0 - p) * 1.8);

                    float distort_strength = (1.0 - p) * (1.0 - p) * 0.35;
                    vec2 wq = vec2(fbm(uv * 2.0 + vec2(0.0, t * 0.2)),
                                   fbm(uv * 2.0 + vec2(5.2, t * 0.2)));
                    vec2 wr = vec2(fbm(uv * 2.0 + 4.0 * wq + vec2(1.7, 9.2)),
                                   fbm(uv * 2.0 + 4.0 * wq + vec2(8.3, 2.8)));
                    vec2 warped_uv = uv + (wr - 0.5) * distort_strength;

                    vec3 tex_coords = niri_geo_to_tex * vec3(warped_uv, 1.0);
                    vec4 color = texture2D(niri_tex, tex_coords.st);

                    return color * reveal;
                }
              "
            }

            window-close {
              duration-ms 750
              curve "ease-out-cubic"
              custom-shader r"
                ${glslNoise}
                vec4 close_color(vec3 coords_geo, vec3 size_geo) {
                    float p = niri_clamped_progress;
                    vec2 uv = coords_geo.xy;
                    float seed = niri_random_seed * 100.0;

                    float t = p * 12.0 + seed;

                    float fluid = warpedFbm(uv * 2.0 + seed, t);

                    vec2 center = uv - 0.5;
                    float dist = length(center * vec2(1.0, 0.7));

                    float dissolve = (1.0 - dist) * 1.2 + fluid * 0.7;
                    float remain = smoothstep(dissolve + 0.5, dissolve - 0.5, p * 1.8);

                    float distort_strength = p * p * 0.4;
                    vec2 wq = vec2(fbm(uv * 2.0 + vec2(0.0, t * 0.2)),
                                   fbm(uv * 2.0 + vec2(5.2, t * 0.2)));
                    vec2 wr = vec2(fbm(uv * 2.0 + 4.0 * wq + vec2(1.7, 9.2)),
                                   fbm(uv * 2.0 + 4.0 * wq + vec2(8.3, 2.8)));
                    vec2 warped_uv = uv + (wr - 0.5) * distort_strength;

                    vec3 tex_coords = niri_geo_to_tex * vec3(warped_uv, 1.0);
                    vec4 color = texture2D(niri_tex, tex_coords.st);

                    float tail = smoothstep(1.0, 0.8, p);
                    return color * remain * tail;
                }
              "
            }
          }

          gestures {
            hot-corners {
              off
            }
          }

          output "DP-2" {
            // This panel's EDID declares 2560x1080@59.938 as its PREFERRED mode (DTD 1);
            // 144 Hz is DTD 5, off in the CTA-861 extension block. Without this line niri
            // correctly honours the preferred flag and the monitor runs at 60 Hz.
            mode "2560x1080@144.001"
            // VRR, but ON DEMAND (2026-12-19). The panel supports it and it was off, so a
            // game whose frame time wobbles — Meitou most of all, which is bound to ONE
            // simulation thread — judders against the fixed 144 Hz clock however fast it
            // runs: frames land between refreshes. `on-demand` means the panel only
            // follows the client while a window that ASKS for it is on screen (the
            // `variable-refresh-rate true` window rules below). Always-on VRR would also
            // drive the desktop, where a near-static picture swinging the refresh rate is
            // what makes some panels flicker — hence on-demand rather than plain.
            variable-refresh-rate on-demand=true
            position x=0 y=1080
          }

          output "HDMI-A-1" {
            position x=320 y=0
          }

          window-rule {
            clip-to-geometry true
            geometry-corner-radius 12
            draw-border-with-background false
          }
          // ── Thunar: APOLLO ONLY as of 2026-11-20 ──────────────────────────
          // Sisyphus runs Luciole now (Modules/Desktop/luciole.nix) and no
          // longer imports Modules/Desktop/thunar.nix at all, so on this
          // machine the rule below is dead config. It stays because the rescue
          // stick still resolves `file-manager` to Thunar — and because the two
          // ⚠️s under it are the kind of thing that costs an afternoon twice.
          //
          // There is deliberately NO rule for ^dev\.noctalia\.luciole$.
          // Luciole has a real client-side `background_opacity`, set to 0.9 in
          // its own config, which fades the background ALONE and leaves the
          // text crisp — strictly better than what this rule can do, and the
          // reason the gtk.css route for Thunar was built and rejected. Adding
          // a niri opacity rule on top would multiply the two.
          //
          // ⚠️ Both spellings, and that is not paranoia. GTK takes the app-id
          // from prgname, so it depends on which binary started the process:
          // windows served by the autostarted `Thunar --daemon` come up as
          // "Thunar", while one launched straight off `.../bin/thunar` comes up
          // as "thunar". niri matches app-id case-sensitively,
          // so the plain `^thunar$` this rule used to carry never matched a
          // daemon-served window at all. Confirmed 2026-09-25 against
          // `niri msg windows`.
          //
          // ⚠️ Verifying this rule needs care, and getting it wrong once
          // already cost an afternoon. Thunar's background is very dark
          // (#1d1d20 ≈ 29,29,32), so at 0.90 the wallpaper contributes only
          // 10%: over a DARK wallpaper the composite is numerically identical
          // to an opaque window, which on 2026-09-25 produced a confident and
          // wrong "the rule does nothing" reading. Sample where the wallpaper
          // is bright and compare against the client's own buffer colour —
          // verified that day at 34–42 per channel against a 29 buffer, i.e.
          // exactly 0.9*29 + 0.1*wallpaper.
          //
          // The uniform fade is also why this reads as "dim" rather than
          // "glassy": niri fades text along with the background. Only a
          // client-side alpha (gtk.css) can fade the background alone, and
          // that route was built on 2026-09-25 and rejected on taste — see
          // Claude/misc.md before rebuilding it.
          window-rule {
            match app-id="^[Tt]hunar$"
            opacity 0.90
          }
          window-rule {
            match app-id="^codium$"
            opacity 0.80
          }
          window-rule {
            match app-id="^discord$"
            opacity 0.80
          }
          window-rule {
            match app-id="^vesktop$"
            opacity 0.85
          }
          window-rule {
            match app-id="^helium$"
            opacity 0.85
          }
          // This line is the ONLY thing making Spotify see-through — same story as
          // the steam rule below. Spotify is CEF and its surface has no alpha
          // channel, so no amount of CSS in Modules/Apps/spicetify.nix can do it:
          // verified 2026-09-16 over CDP by forcing `html, body { background:
          // transparent }` (window stayed solid black) and again with CEF's
          // --enable-transparent-visuals flag (no change). Deleting this line in
          // favour of a translucent CSS backdrop is exactly what turned Spotify's
          // background fully black.
          // niri's opacity is uniform — it fades text along with the background — so
          // this can never match noctalia's bar, which fades background only. 0.75 is
          // a deliberate choice for more visible wallpaper, accepting softer text;
          // raise toward 0.85 (what steam/helium/vesktop use) if it reads too washed.
          window-rule {
            match app-id="^spotify$"
            open-on-output "HDMI-A-1"
            opacity 0.75
          }
          // This rule is what actually makes Steam glass — Steam's CEF surface
          // has no alpha channel, so the Millennium theme in Modules/Gaming/steam.nix
          // cannot make it see-through on its own. Deleting this line does not
          // just un-dim Steam, it removes the effect the theme was built around.
          // See Claude/steam.md. Matches the client window only: in-game windows
          // get app-id "steam_app_<id>", which this regex excludes.
          window-rule {
            match app-id="^steam$"
            opacity 0.85
          }
          // ---- Games land on DP-2, the ultrawide — NOT the HDMI panel ----
          //
          // The streaming model is: Moonlight opens Sunshine's "Steam Big Picture"
          // app, and games are chosen from inside Big Picture. So the game window
          // is whatever Steam happens to launch — it is NOT a per-game Sunshine
          // entry, and there is no in-game monitor selector to rely on.
          //
          // Hence a GENERIC rule: any `steam_app_<id>` was sent to HDMI-A-1.
          // ⚠️ HISTORY ONLY — it goes to **DP-2** now; see the repoint note below,
          // and don't read the next few paragraphs as describing current behaviour.
          // Previously this was pinned per game (only `steam_app_1313140`), which meant every
          // other title opened on the DP-2 ultrawide while Sunshine dutifully
          // streamed the desktop — hit with Stray on 2026-09-27.
          // `open-fullscreen` makes it fill the 1080p output so the capture is
          // full-frame with no gaps.
          //
          // Unconditional on purpose: it does not care whether Moonlight is
          // connected, because Sunshine captures a fixed output either way.
          //
          // ⚠️ Obsolete if the Wolf trial replaces Sunshine (Modules/Gaming/wolf.nix) —
          // Wolf gives each session its own virtual display, so there is nothing
          // to pin.
          //
          // ⚠️ THAT HAS NOW HAPPENED, and this rule was NOT harmless: Wolf is the
          // host games are streamed from (Hosts/Sisyphus/system.nix), on its own
          // virtual display, with nothing to pin — and this rule went on dragging
          // every LOCAL game onto the 1080p panel for no benefit at all. Repointed
          // to DP-2 on 2026-11-07.
          //
          // ⚠️ KEEP THE RULE — do not delete it. Two reasons:
          //   1. `focus-follows-mouse` is on (input.focus-follows-mouse, above), so
          //      with no rule a game opens on whatever output the POINTER happens to
          //      be over. Nondeterministic is worse than wrong-but-predictable.
          //   2. Niri re-applies window rules when a window is RE-CREATED, which
          //      games do on a swapchain rebuild (PoE2, 2026-10-11: DP-2 went black
          //      because a recreate re-fired this rule and teleported the game to
          //      HDMI-A-1). Pointed at DP-2, that same mechanism now HOLDS the game
          //      on the ultrawide instead of stealing it away.
          //
          // Sunshine is back since 2026-12-25, but for the DESKTOP on rock's phone,
          // not games: it shows HDMI-A-1, so a game started here isn't in it.
          window-rule {
            match app-id="^steam_app_"
            open-on-output "DP-2"
            open-fullscreen true
          }
          // Cult of the Lamb needs its own rule ON TOP of the generic one above:
          // it is launched via gamescope (a Steam launch option, to stop Unity
          // pausing when it loses focus), and under gamescope the toplevel is
          // gamescope's own window with **app-id UNSET** — so `^steam_app_` cannot
          // match it. The title is the only usable handle. Verified 2026-09-27:
          // `niri msg windows` showed `Title: "Cult Of The Lamb"` / `App ID: (unset)`.
          // Any other game given a gamescope launch option will need the same.
          window-rule {
            match title="^Cult Of The Lamb$"
            open-on-output "DP-2"
            open-fullscreen true
          }
          // Black Desert Online (appid 582660). ⭐ FIXED 2026-11-11, and the fix
          // was NOT a compositor problem — the three things that mattered were
          // all outside Nix:
          //   1. Proton **10.0** forced in Properties → Compatibility. It had
          //      been on Experimental, which auto-updates weekly; the game
          //      worked in September and broke by November with no local change.
          //      Log header of the working run: `Proton: proton-10.0-4b`.
          //   2. `windowed = 0` in the prefix's
          //      `Documents/Black Desert/GameOption.txt` — that is what killed
          //      the black bars. ⚠️ the file is CRLF, so a plain `^windowed = 1$`
          //      sed matches nothing while exiting 0.
          //   3. `steamapps/shadercache/582660` moved aside; it regenerated from
          //      308M down to 27M.
          // The symptom was a black screen AFTER picking a server, with the CPU
          // at ~195% and the GPU at 1-2% — a client-side stall, which is why
          // every display-side theory was a dead end.
          //
          // ⚠️ This rule is a BACKSTOP and is UNVERIFIED — it was written for a
          // gamescope launch option (`gamescope -W 2560 -H 1080 -f -- %command%`)
          // that turned out not to be needed, and the working run has no
          // gamescope in it at all. It is kept because BDO runs on plain
          // XWayland, where the toplevel carries the exe's WM_CLASS rather than
          // `steam_app_582660`, so the `^steam_app_` rule above cannot pin it to
          // DP-2. Harmless alongside the game's own fullscreen.
          //
          // ⚠️ PREFIX match on purpose. The live title is
          // "BLACK DESERT - 534521 (DX11)" and that number is the client build,
          // which changes with every patch — an exact `$`-anchored match like
          // Cult of the Lamb's would silently stop matching on patch day.
          window-rule {
            match title="^BLACK DESERT"
            open-on-output "DP-2"
            open-fullscreen true
          }
          // ---- Meitou, the Kenshi engine (Modules/Gaming/meitou.nix) ----
          //
          // It is NOT a Steam app: it is a native binary that READS the Steam
          // copy of Kenshi, so the generic `^steam_app_` rule above cannot
          // match it, and with no rule of its own `focus-follows-mouse` would
          // decide which output it opens on — the nondeterminism the games
          // rule above exists to avoid.
          //
          // ⚠️ VERIFIED 2026-12-18 under a HEADLESS sway (rock's live session
          // was never touched, and the game rendered on the RX 9060 XT there):
          // app-id `wiki.kenshi.meitou`, title "MeitouClient", xdg_shell.
          // Only the game was checked — meitou-viewer may differ.
          //
          // ⚠️ The dots are deliberately UNESCAPED. `\.` is not a valid KDL
          // string escape, and a config niri cannot parse is far worse than a
          // regex that would also match "wikiXkenshiYmeitou".
          window-rule {
            match app-id="^wiki.kenshi.meitou$"
            open-on-output "DP-2"
            open-fullscreen true
            // Asks DP-2's on-demand VRR to engage while this window is up (above).
            variable-refresh-rate true
          }
          window-rule {
            match app-id="^pavucontrol$"
            open-floating true
          }
          window-rule {
            match title="^Picture-in-Picture$"
            open-floating true
          }
          // Stashd's main window (Mod+H is its popup, a layer surface no window
          // rule touches). Phone-sized, so it floats instead of filling a column.
          window-rule {
            match app-id="^stashd$"
            open-floating true
          }

          // The niri overview backdrop. skwd v2 serves this natively from a
          // second layer-shell surface, gated by `niri.overviewBackdrop` in
          // ~/.config/skwd-wall-v2/config.json (with backdropFollowWallpaper,
          // backdropDim and the blur keys alongside it).
          //
          // Without this rule that surface is just another background-layer
          // client: it is created after skwd-paper, so it paints ON TOP of the
          // real wallpaper and the whole desktop goes blurry. Seen 2026-09-15 at
          // --blur 20, against a wallpaper that was not even the current one
          // because backdropFollowWallpaper defaults to false.
          //
          // The rule matches nothing while overviewBackdrop is false, so it is
          // safe to keep regardless of the setting — and keeping it means the
          // settings UI cannot break the desktop by flipping that toggle.
          //
          // This REPLACED a `^wallpaper$` rule plus a swaybg instance (started
          // by a `wallpaper-restore` script at login and re-spawned by
          // noctalia-sync-wallpaper on every swap). All three are gone.
          //
          // This is NOT the declined one-tool refactor: that one put
          // place-within-backdrop on ^skwd-paper$ itself, which collapsed the
          // desktop and the backdrop into one surface and cost the
          // workspace-switch slide. The backdrop is a SECOND surface, so
          // skwd-paper still owns the desktop and the slide survives.
          // See "swaybg retired" in Claude/skwd-wall.md.
          layer-rule {
            match namespace="^skwd-paper-backdrop$"
            place-within-backdrop true
          }
        '';

        # Derived from mkKeybinds at the top of this file — the same list also
        # generates ~/.config/niri/niri-keybinds.kdl for the cheatsheet plugin.
        binds = mkNiriBinds {inherit pkgs lib;};
      };
    };
  };
}
