# Stashd: clipboard history in a popup, Mod+H. Sisyphus only.
#
# A Go service that records what is copied, and a Qt popup to search it and paste
# from it (github:d7omdev/stashd, through its own NixOS module). Mod+H is in
# mkKeybinds in Modules/Desktop/niri.nix, as a bare `stashd popup` for the same
# reason as Mod+E's `file-manager`: those binds are baked into the niri package
# Apollo shares.
#
# ── What niri needed ───────────────────────────────────────────────────────────
#   1. The monitor. Upstream has no niri support in the popup's placement (its
#      README says otherwise), so it always opened on the first screen Qt lists.
#      Resources/Stashd/niri-focused-output.patch puts it on the focused monitor,
#      in the middle. At the cursor is not possible: nothing tells a Wayland
#      client where the pointer is, and niri has no IPC for it.
#   2. The app in front. Stashd asks `wlrctl`, which its package leaves out;
#      without it the "ignored apps" list matches nothing.
#   3. Pasting into kitty, where Ctrl+V is not paste: `stashd-paste` below.
#
# ── What is Nix's and what is the app's ────────────────────────────────────────
# `settings` becomes a store file, so the Settings page's General and Appearance
# switches snap back; change them here. History size, expiry and the ignored apps
# are a separate file (~/.config/stashd/config.json) that stays the app's own.
# The history is ~/.local/share/stashd/stashd.db, NOT encrypted.
{ inputs, ... }: {
  flake.nixosModules.stashd = { config, lib, pkgs, pkgs-unstable, ... }:
  let
    # Rebuilds from source when it or nixpkgs-unstable moves (a few minutes, most
    # of it the Qt bindings). A patch that no longer applies fails the build here.
    package = inputs.stashd.packages.${pkgs.stdenv.hostPlatform.system}.stashd.overrideAttrs (old: {
      patches = (old.patches or [ ]) ++ [ ../../Resources/Stashd/niri-focused-output.patch ];
      qtWrapperArgs = old.qtWrapperArgs ++ [
        "--suffix" "PATH" ":" (lib.makeBinPath [ pkgs-unstable.wlrctl ])
      ];
    });

    # What Enter types once the popup has gone. Ctrl+V everywhere, except text into
    # kitty, which pastes on Ctrl+Shift+V. A picture stays Ctrl+V there too: that is
    # the key Claude Code takes an image on.
    stashd-paste = pkgs.writeShellApplication {
      name = "stashd-paste";
      runtimeInputs = [ pkgs.jq pkgs.wtype pkgs.wl-clipboard ];
      text = ''
        app=$(${lib.getExe config.programs.niri.package} msg --json focused-window | jq -r '.app_id // ""') || app=""
        types=$(wl-paste --list-types 2>/dev/null) || types=""
        if [ "$app" = kitty ] && [[ "$types" != *image/* ]]; then
          exec wtype -M ctrl -M shift -k v -m shift -m ctrl
        fi
        exec wtype -M ctrl -k v -m ctrl
      '';
    };
  in {
    imports = [ inputs.stashd.nixosModules.default ];

    services.stashd = {
      enable = true;
      inherit package;

      # The main window (from the launcher or the tray) without its own shadow and
      # margin, so niri's border and corners fit it. niri.nix floats it.
      compositorDecorations = true;

      settings = {
        theme = "dark";
        paste_simulation_cmd_wayland = lib.getExe stashd-paste;
        # Only labels on the Settings page; the key itself is niri's.
        popup_shortcut = "Super+H";
        window_shortcut = "Not set";
      };
    };
  };
}
