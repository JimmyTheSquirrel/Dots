{ ... }: {
  # Asgard — a copy of an app's data before its first start on a new version.
  #
  # A new Jellyfin, Sonarr or Home Assistant rewrites its database the first time
  # it runs, one way. Going back to the previous NixOS generation brings the old
  # program back but not the old database, and it won't read the new one. So the
  # data is packed up first, and the app doesn't start if that failed. The same
  # version starting again does nothing. (Immich has its own, in photos.nix.)
  #
  #   /data/.state/backups/before-upgrade/<app>/<when>-before-<version>.tar.zst
  #
  # The last two of each are kept. Putting one back: Claude/server-info.md ->
  # Going back after an upgrade.
  #
  # Part of `flake.nixosModules.server`: every Modules/Server/*.nix file except
  # home-assistant.nix, marsbar.nix and _lib.nix defines that same module, and the
  # definitions merge. Layout and shared pieces: see default.nix.

  flake.nixosModules.server = { config, pkgs, lib, ... }:
  let
    nf = config.nixflix;
    backups = "/data/.state/backups/before-upgrade";
    arr = name: {
      dir = "${nf.stateDir}/${name}";
      version = nf.${name}.package.version;
      skip = [ "MediaCover" "logs" "Backups" ];
    };

    # Left out: pictures and logs, which are big and which an upgrade doesn't change.
    apps = lib.genAttrs [ "sonarr" "radarr" "prowlarr" ] arr // {
      jellyfin = {
        dir = nf.jellyfin.dataDir;
        version = nf.jellyfin.package.version;
        skip = [ "metadata" "data/trickplay" "data/attachments" "log" "cache" "transcodes" ];
      };
      seerr = {
        dir = "${nf.stateDir}/seerr";
        version = nf.seerr.package.version;
        skip = [ "logs" "cache" ];
      };
      home-assistant = {
        dir = config.services.home-assistant.configDir;
        version = config.services.home-assistant.package.version;
        skip = [ "backups" "tts" ];
      };
    };
  in
  {
    systemd.services = lib.mapAttrs' (name: app: lib.nameValuePair "before-upgrade-${name}" {
      description = "Copy ${name}'s data before its first start on ${app.version}";
      before = [ "${name}.service" ];
      requiredBy = [ "${name}.service" ];
      unitConfig.RequiresMountsFor = [ "/data/.state" ];
      path = [ pkgs.gnutar pkgs.zstd pkgs.coreutils pkgs.findutils ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        Nice = 5;
      };
      script = ''
        set -euo pipefail
        umask 077
        out=${backups}/${name}
        mkdir -p "$out"
        [ "$(cat "$out/version" 2>/dev/null || true)" = "${app.version}" ] && exit 0
        rm -f "$out"/*.part
        if [ -n "$(find ${app.dir} -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]; then
          to="$out/$(date +%Y%m%d-%H%M%S)-before-${app.version}.tar.zst"
          tar -C ${app.dir} ${lib.concatMapStringsSep " " (s: "--exclude=./${s}") app.skip} \
            --zstd -cf "$to.part" .
          mv "$to.part" "$to"
          echo "${name}: copied to $to"
          find "$out" -name '*.tar.zst' | sort | head -n -2 | xargs -r rm -f
        fi
        echo "${app.version}" > "$out/version"
      '';
    }) apps;
  };
}
