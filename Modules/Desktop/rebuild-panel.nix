# system-rebuild in noctalia: a window and a bar button. Sisyphus only.
#
# The plugin is Resources/Noctalia-Plugins/rebuild (Luau): a service that follows
# the job that runs, a panel (the window, mid-screen), and a bar widget (Sisyphus's
# constellation, joining up as a machine builds). It does nothing itself: every
# job is `system-rebuild-tui --json --detach VERB…` (Resources/Rebuild/rebuild/
# jsonmode.py), the same jobs as the terminal app, sharing its history and its
# kept builds. A password goes from the panel's field straight into the job's
# answer file and on to sudo; it never passes through noctalia's state.
#
# ── How it gets into noctalia ──────────────────────────────────────────────────
# A `path` plugin source: noctalia scans a read-only directory for plugin
# subdirectories named after the id (`rock/rebuild` → rebuild/). That directory
# is this package, so the plugin is in the store like everything else and a
# rebuild swaps it (noctalia reloads a plugin when its source location changes).
# The source, the enabled id and the bar slot go through my.noctalia.plugins.* and
# my.noctalia.barEndFirst, which ADD to the shared lock in noctalia.nix instead of
# restating its lists.
#
# Not copied but made here: config.luau, which holds the store paths of
# system-rebuild-tui (which is not on PATH: only system-rebuild's wrapper puts it on
# its own) and of `tail`, which the service follows a job's log with; and every
# picture, with lib/figures.luau that goes with them, by the plugin's stars/draw.py.
# Sisyphus's stars are the boot splash's own (Modules/Boot/_constellation.nix).
#
# ⚠ The noctalia GUI can disable the plugin or move the button, and the next
# rebuild puts both back: the plugins list and the bar are part of the lock.
{ ... }: {
  flake.nixosModules.rebuild-panel = { config, lib, pkgs, ... }:
  let
    tui = config.my.deploy-tools.tui;

    constellation = pkgs.writeText "constellation.json" (builtins.toJSON (import ../Boot/_constellation.nix));

    plugins = pkgs.runCommandLocal "noctalia-plugins-dots" { nativeBuildInputs = [ pkgs.python3 ]; } ''
      mkdir -p $out
      cp -r ${../../Resources/Noctalia-Plugins/rebuild} $out/rebuild
      chmod -R u+w $out/rebuild
      python3 $out/rebuild/stars/draw.py $out/rebuild ${constellation}
      rm $out/rebuild/stars/draw.py
      cat > $out/rebuild/config.luau <<'EOF'
      --!nonstrict
      -- Written by Modules/Desktop/rebuild-panel.nix: the programs, by store path.
      return {
        tui = "${lib.getExe' tui "system-rebuild-tui"}",
        tail = "${lib.getExe' pkgs.coreutils "tail"}",
      }
      EOF
    '';
  in {
    my.noctalia.plugins = {
      enabled = [ "rock/rebuild" ];
      sources = [{ kind = "path"; name = "dots"; location = "${plugins}"; }];
    };

    # First in the bar's end section, ahead of volume.
    my.noctalia.barEndFirst = [ "rebuild" ];
    my.noctalia.lockedSettingsExtra.widget.rebuild.type = "rock/rebuild:bar";
  };
}
