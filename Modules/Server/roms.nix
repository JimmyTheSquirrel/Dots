{ ... }: {
  # Asgard — RomM (port 8085): the game library for old consoles. It reads the
  # folders in /data/media/roms, fetches the covers, keeps the saves, and plays
  # most of them in the browser.
  #
  #   /data/media/roms/<console>/<game>   the games: gba, snes, n64, psx, nds …
  #                                       (RomM's own folder names, Claude/roms.md)
  #   /data/.state/services/romm          covers, saves, BIOS files, backups
  #
  # Part of `flake.nixosModules.server`: every Modules/Server/*.nix file except
  # home-assistant.nix, marsbar.nix and _lib.nix defines that same module, and the
  # definitions merge. Layout and shared pieces: see default.nix.

  flake.nixosModules.server = { config, pkgs, lib, ... }:
  let
    inherit (import ./_lib.nix { inherit pkgs; }) waitForHttp;
    cfg = config.services.romm;

    port = 8085;        # what you open: nginx, serving the page and the games
    apiPort = 8086;     # RomM itself, loopback only, behind it
    roms = "/data/media/roms";
    backups = "${cfg.dataDir}/backups";
    keep = 14;

    # RomM only ever looks in <dataDir>/library/roms, so each of its units (and
    # nginx, which sends the files) sees the games folder there. Done per unit
    # rather than as a mount: tmpfiles makes the folder on a fresh install, and
    # that runs after the mounts.
    seesTheGames = {
      unitConfig.RequiresMountsFor = [ "/data/media" "/data/.state" ];
      serviceConfig.BindPaths = [ "${roms}:${cfg.dataDir}/library/roms" ];
    };

    # A new console's folder makes RomM 5.4's watcher ask for an "update" scan,
    # which goes over the games it knows and adds none: the first game of a console
    # only showed after the 3 am scan. "quick" is the one that adds. Laid over the
    # script for the watcher alone, so RomM itself still comes from the cache; the
    # build stops here if an update has changed that line.
    watcher = pkgs.runCommand "romm-watcher.py" { } ''
      cp ${cfg.package}/share/romm/backend/watcher.py $out
      substituteInPlace $out --replace-fail \
        "schedule_rescan([], ScanType.UPDATE)" "schedule_rescan([], ScanType.QUICK)"
    '';
  in
  {
    services.romm = {
      enable = true;
      port = apiPort;
      dataDir = "${config.nixflix.stateDir}/romm";
      # Optional keys, from Secrets/logins.yaml. Without them covers and details
      # still come from the sources switched on below, which need no account.
      environmentFile = config.sops.templates."romm.env".path;
      extraEnvironment = {
        ROMM_BASE_URL = "http://asgard:${toString port}";
        HASHEOUS_API_ENABLED = "true";    # knows a game by the file itself
        PLAYMATCH_API_ENABLED = "true";
        HLTB_API_ENABLED = "true";        # how long to beat
        LAUNCHBOX_API_ENABLED = "true";   # its list is downloaded nightly
        ENABLE_SCHEDULED_UPDATE_LAUNCHBOX_METADATA = "true";
        ENABLE_SCHEDULED_RESCAN = "true"; # 3 am, behind the folder watcher
      };
      nginx.virtualHost = "asgard";
    };

    # Port 80 stays closed: this is the only site nginx serves here.
    services.nginx.virtualHosts.${cfg.nginx.virtualHost}.listen = [
      { addr = "0.0.0.0"; inherit port; }
    ];

    # The games folder is group media, like the rest of the pool.
    users.users.${cfg.user}.extraGroups = [ "media" ];

    systemd.tmpfiles.rules = [
      "d ${roms}    2775 ${cfg.user} media -"
      "d ${cfg.dataDir}/library/roms 0750 ${cfg.user} ${cfg.group} -"
      "d ${backups} 0700 ${cfg.user} ${cfg.group} -"
    ];

    systemd.services = {
      romm = seesTheGames;
      romm-worker = seesTheGames;
      romm-scan-worker = seesTheGames;
      romm-streaming-worker = seesTheGames;
      romm-scheduler = seesTheGames;
      romm-watcher = lib.recursiveUpdate seesTheGames {
        serviceConfig.BindReadOnlyPaths =
          [ "${watcher}:${cfg.package}/share/romm/backend/watcher.py" ];
      };
      nginx = seesTheGames;

      # Who has played what, collections and favourites are in PostgreSQL, on the
      # NVMe. Dumped nightly beside the saves on the 8TB; put back by itself when
      # the database is empty, which is only ever a fresh install.
      romm-backup = {
        description = "Back up RomM's database";
        startAt = "04:40";
        unitConfig.RequiresMountsFor = [ "/data/.state" ];
        path = [ config.services.postgresql.package pkgs.gzip pkgs.coreutils pkgs.findutils ];
        serviceConfig = { Type = "oneshot"; User = cfg.user; Group = cfg.group; };
        script = ''
          set -euo pipefail
          umask 077
          out=${backups}/romm-$(date +%Y-%m-%d).sql.gz
          pg_dump --no-owner ${cfg.database.name} | gzip > "$out.part"
          mv "$out.part" "$out"
          find ${backups} -name 'romm-*.sql.gz' | sort | head -n -${toString keep} | xargs -r rm -f
        '';
      };

      romm-restore = {
        description = "Put RomM's database back on a fresh install";
        after = [ "postgresql.target" ];
        requires = [ "postgresql.target" ];
        before = [ "romm.service" ];
        requiredBy = [ "romm.service" ];
        unitConfig.RequiresMountsFor = [ "/data/.state" ];
        path = [ config.services.postgresql.package pkgs.gzip pkgs.coreutils pkgs.findutils ];
        serviceConfig = { Type = "oneshot"; RemainAfterExit = true; User = cfg.user; Group = cfg.group; };
        script = ''
          set -euo pipefail
          tables=$(psql -d ${cfg.database.name} -tAc \
            "select count(*) from information_schema.tables where table_schema = 'public'")
          [ "$tables" = 0 ] || exit 0
          last=$(find ${backups} -name 'romm-*.sql.gz' | sort | tail -n 1)
          [ -n "$last" ] || { echo "nothing to restore: a new library"; exit 0; }
          gzip -dc "$last" | psql -q -v ON_ERROR_STOP=1 --single-transaction -d ${cfg.database.name} > /dev/null
          echo "restored $last"
        '';
      };

      # The first account is the admin, made from sops like everywhere else here;
      # RomM only allows that while there is none.
      romm-setup = {
        description = "Create RomM's admin account from sops";
        after = [ "romm.service" ];
        requires = [ "romm.service" ];
        wantedBy = [ "multi-user.target" ];
        path = [ pkgs.curl pkgs.jq pkgs.gawk ];
        unitConfig = { StartLimitIntervalSec = 600; StartLimitBurst = 5; };
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          Restart = "on-failure";
          RestartSec = 20;
          LoadCredential = [
            "user:${config.sops.secrets."admin-username".path}"
            "pass:${config.sops.secrets."admin-password".path}"
          ];
        };
        script = ''
          set -euo pipefail
          api=http://127.0.0.1:${toString apiPort}/api
          ${waitForHttp { name = "RomM"; url = "$api/heartbeat"; }}
          # The heartbeat also hands out the CSRF cookie every later write must echo.
          cookies=$(mktemp)
          trap 'rm -f "$cookies"' EXIT
          if ! curl -sSf -c "$cookies" "$api/heartbeat" | jq -e '.SYSTEM.SHOW_SETUP_WIZARD' > /dev/null; then
            echo "RomM already has its admin"
            exit 0
          fi
          U=$(cat "$CREDENTIALS_DIRECTORY/user") P=$(cat "$CREDENTIALS_DIRECTORY/pass")
          export U P
          jq -n '{username: $ENV.U, password: $ENV.P, email: "", role: "admin"}' \
            | curl -sSf -o /dev/null -X POST "$api/users" -b "$cookies" \
                -H "x-csrftoken: $(awk '$6 == "romm_csrftoken" {print $7}' "$cookies")" \
                -H "Content-Type: application/json" --data-binary @-
          echo "made RomM's admin account"
        '';
      };
    };

    sops.secrets = lib.genAttrs
      [ "romm-igdb-client-id" "romm-igdb-client-secret" "romm-steamgriddb-api-key" ]
      (n: {
        sopsFile = ../../Secrets/logins.yaml;
        key = "romm/${lib.removePrefix "romm-" n}";
      });
    sops.templates."romm.env" = {
      content = ''
        IGDB_CLIENT_ID=${config.sops.placeholder."romm-igdb-client-id"}
        IGDB_CLIENT_SECRET=${config.sops.placeholder."romm-igdb-client-secret"}
        STEAMGRIDDB_API_KEY=${config.sops.placeholder."romm-steamgriddb-api-key"}
      '';
      restartUnits = [ "romm.service" ];
    };
  };
}
