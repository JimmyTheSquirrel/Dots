{ ... }: {
  # ════════════════════════════════════════════════════════════════════════════
  # Minecraft servers — any number of them, each its own container
  # ════════════════════════════════════════════════════════════════════════════
  # The SERVERS are listed in minecraft-servers.nix — that is the file to edit.
  # This one is the machinery: the options, the containers, backups, the
  # `minecraft` command, and minecraft-panel (:9559, the live feed and buttons
  # behind the Minecraft drop-down on the dashboard's Server tab —
  # Resources/Minecraft-Panel/).
  # Full write-up: Claude/minecraft.md.
  #
  # Each server is the community image itzg/minecraft-server
  # (github.com/itzg/docker-minecraft-server), which does the hard parts
  # itself: it installs Vanilla / Paper / Fabric / Forge / NeoForge, pulls
  # mods from Modrinth and CurseForge by name (a CurseForge API key is baked
  # into its Java 17+ images), installs whole modpacks, and stops the server
  # cleanly. Everything is set through environment variables, so a server here
  # is a handful of Nix lines and the image does the rest at start-up.
  #
  # Part of `flake.nixosModules.server` (see default.nix).
  #
  # ⚠ The WORLDS are user data. They live on the NVMe (/var/lib/minecraft/<name>,
  # fast, and the data drives may sleep), which is exactly what a reinstall
  # wipes — so every server is backed up to /data/.state (the 8TB, never
  # formatted) nightly AND every time it stops, and an empty server folder is
  # refilled from its newest backup on start. Same pattern as shopping.nix.
  flake.nixosModules.server = { config, pkgs, lib, ... }:
  let
    inherit (lib) mkOption types;
    cfg = config.my.minecraft;

    # ── The image, one pin per Java version ─────────────────────────────────
    # Release 2026.11.1 of itzg/minecraft-server, pinned by multi-arch INDEX
    # digest (read off the registry 2026-12-04, `docker-content-digest` of
    # `itzg/minecraft-server:2026.11.1-javaNN`). Pick the Java the game needs:
    #   26.x                    → 25
    #   1.20.5 – 1.21.x         → 21   (NeoForge 1.21.1 lives here)
    #   1.17 – 1.20.4           → 17
    #   Forge older than 1.18   → 8
    # To bump: pick a release from the image's GitHub releases, then read each
    # digest with
    #   curl -sI -H "Authorization: Bearer $(curl -s 'https://auth.docker.io/token?service=registry.docker.io&scope=repository:itzg/minecraft-server:pull' | jq -r .token)" \
    #     -H 'Accept: application/vnd.oci.image.index.v1+json' \
    #     https://registry-1.docker.io/v2/itzg/minecraft-server/manifests/<release>-java21 | grep -i digest
    images = {
      "25" = "docker.io/itzg/minecraft-server@sha256:0634ff76eee896c7e9760a35117d24fad394857d10bc8c1d9bc7f7ff7deef3c2";
      "21" = "docker.io/itzg/minecraft-server@sha256:162c4ef04ce49aad1f3f2f882fe5f0926531db015d8db70e06ce2623466163b7";
      "17" = "docker.io/itzg/minecraft-server@sha256:94e447e5154d17c3bc3afb4dc8a339a67ade040c780c25572214f88df8048085";
      "8" = "docker.io/itzg/minecraft-server@sha256:0232f3834fc76ce6f3f5c034bac73e28d4f69b49e2eab6f9671ad845a095df3d";
    };

    dataRoot = "/var/lib/minecraft";
    # minecraft-panel, the Minecraft drop-down's feed (asgard-app.nix mounts the
    # same number at /mc-api).
    panelPort = 9559;
    backupMount = "/data/.state";
    backupRoot = "${backupMount}/backups/minecraft";
    keep = 14; # dated backups kept per server; an unchanged, stopped world makes no new one

    # The servers' own user, so world files on the host belong to neither rock
    # nor root. Fixed because the image is told the numbers (UID/GID below) and
    # tmpfiles needs them at evaluation time; nixpkgs' old `minecraft` id (114)
    # is retired there, so this is our own pick — the default game port.
    uid = 25565;
    gid = 25565;

    # itzg's TYPE for each loader, and the variable that pins that loader's own
    # version (null: the loader has nothing to pin).
    loaders = {
      vanilla = { type = "VANILLA"; versionVar = null; };
      paper = { type = "PAPER"; versionVar = "PAPER_BUILD"; };
      purpur = { type = "PURPUR"; versionVar = "PURPUR_BUILD"; };
      fabric = { type = "FABRIC"; versionVar = "FABRIC_LOADER_VERSION"; };
      quilt = { type = "QUILT"; versionVar = "QUILT_LOADER_VERSION"; };
      forge = { type = "FORGE"; versionVar = "FORGE_VERSION"; };
      neoforge = { type = "NEOFORGE"; versionVar = "NEOFORGE_VERSION"; };
    };

    instanceOpts = { name, ... }: {
      options = {
        enable = mkOption {
          type = types.bool;
          default = true;
          description = ''
            Whether this server exists at all. Off removes the container but
            NEVER the world: /var/lib/minecraft/<name> and its backups stay.
          '';
        };
        autoStart = mkOption {
          type = types.bool;
          default = true;
          description = ''
            Start with Asgard. Off = only when asked (`minecraft start <name>`),
            for servers that would otherwise sit on RAM nobody is using.
          '';
        };
        port = mkOption {
          type = types.port;
          default = 25565;
          description = ''
            The port players connect to. 25565 is Minecraft's default, so that
            server needs no `:port` in the address; any others need one.
          '';
        };
        public = mkOption {
          type = types.bool;
          default = false;
          description = ''
            Reachable from the LAN, so a router port forward can send the
            internet to it (friends without Tailscale). Off = tailnet only.
            ⚠ The forward itself is a router setting, not in this repo — see
            Claude/minecraft.md → Letting friends in.
          '';
        };
        java = mkOption {
          type = types.enum (lib.attrNames images);
          default = "25";
          description = "Java version of the image — see `images` above for which game version needs which.";
        };
        loader = mkOption {
          type = types.enum (lib.attrNames loaders);
          default = "vanilla";
          description = "Server software / mod loader. Leave at vanilla when `modpack` is set: a pack brings its own.";
        };
        loaderVersion = mkOption {
          type = types.nullOr types.str;
          default = null;
          example = "21.1.228";
          description = "Pin the loader's own version (NeoForge 21.1.x, Forge 47.x, a Fabric loader…). null = newest stable for `version`.";
        };
        version = mkOption {
          type = types.str;
          default = "LATEST";
          example = "1.21.1";
          description = ''
            Minecraft version. Pin it: "LATEST" moves the world to every new
            release on the next restart, and a world never moves back.
          '';
        };
        modpack = {
          modrinth = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = "cobblemon-fabric";
            description = "A Modrinth modpack — the slug from its URL (modrinth.com/modpack/<slug>).";
          };
          curseforge = mkOption {
            type = types.nullOr types.str;
            default = null;
            example = "all-the-mods-10";
            description = "A CurseForge modpack — the slug from its URL (curseforge.com/minecraft/modpacks/<slug>).";
          };
          version = mkOption {
            type = types.nullOr types.str;
            default = null;
            description = ''
              Pin the pack's version. Modrinth: a version number or id.
              CurseForge: a numeric file id, or part of the file name.
              null = newest, upgraded on each restart.
            '';
          };
        };
        mods = {
          modrinth = mkOption {
            type = types.listOf types.str;
            default = [ ];
            example = [ "lithium" "terralith:beta" "datapack:incendium" ];
            description = ''
              Modrinth projects by slug. `slug:1.2.3` pins a version,
              `slug:beta` allows betas (the default is releases only), and
              required dependencies are fetched automatically.
            '';
          };
          curseforge = mkOption {
            type = types.listOf types.str;
            default = [ ];
            example = [ "jei" "create:7408951" "geckolib@4.7" ];
            description = ''
              CurseForge projects by slug. `slug:<fileId>` or `slug@<part of
              the filename>` pins a file. ⚠ Unlike Modrinth, dependencies are
              NOT fetched: a missing one stops the start and names itself in
              the log (`minecraft logs <name>`) — add it here.
            '';
          };
        };
        memory = mkOption {
          type = types.ints.between 1 24;
          default = 4;
          description = ''
            Java heap in GB. Vanilla is happy at 3–4; a modded server wants 6–8,
            a big pack 8–12. The container is capped a little above this (heap
            plus Java's own overhead), so one runaway server cannot starve the
            media stack.
          '';
        };
        motd = mkOption {
          type = types.str;
          default = "Asgard · ${name}";
          description = "The line under the server's name in the multiplayer list.";
        };
        difficulty = mkOption {
          type = types.enum [ "peaceful" "easy" "normal" "hard" ];
          default = "normal";
        };
        mode = mkOption {
          type = types.enum [ "survival" "creative" "adventure" "spectator" ];
          default = "survival";
        };
        hardcore = mkOption { type = types.bool; default = false; };
        pvp = mkOption { type = types.bool; default = true; };
        maxPlayers = mkOption { type = types.ints.positive; default = 10; };
        allowFlight = mkOption {
          type = types.bool;
          default = false;
          description = ''
            Let players fly without being kicked for it. Needed for most modded
            servers — anything with mounts that fly (dragons), jetpacks, etc.
          '';
        };
        seed = mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "World seed. Only used when the world is first created.";
        };
        whitelist = mkOption {
          type = types.nullOr (types.listOf types.str);
          default = null;
          description = ''
            null = no whitelist from Nix (anyone can join, or manage it in the
            game with `minecraft cmd <name> whitelist …`).
            A list = ONLY these players, kept in sync on every start, so a name
            added in-game but not here is dropped at the next restart.
          '';
        };
        ops = mkOption {
          type = types.nullOr (types.listOf types.str);
          default = null;
          description = ''
            Server admins (operators). null = manage them in the game
            (`minecraft cmd <name> op <player>`). A list = exactly these, kept
            in sync on every start.
          '';
        };
        extraEnv = mkOption {
          type = types.attrsOf types.str;
          default = { };
          example = { VIEW_DISTANCE = "12"; SPAWN_PROTECTION = "0"; };
          description = ''
            Anything else the image understands — every server.properties
            setting and many more; see the image's docs (docs/variables.md).
            Wins over the values set from the options above.
          '';
        };
      };
    };

    enabled = lib.filterAttrs (_: i: i.enable) cfg.instances;

    # The IPv6 relay services, merged into systemd.services below (their sockets
    # are declared there too). See the long comment at the firewall rules for
    # why a public server needs these at all.
    v6Relays = lib.mapAttrs' (name: i: lib.nameValuePair "minecraft-v6-${name}" {
      description = "IPv6 → IPv4 relay for the ${name} Minecraft server";
      requires = [ "minecraft-v6-${name}.socket" ];
      after = [ "minecraft-v6-${name}.socket" "podman-minecraft-${name}.service" ];
      serviceConfig = {
        ExecStart = "${pkgs.systemd}/lib/systemd/systemd-socket-proxyd 127.0.0.1:${toString i.port}";
        # It only shuffles bytes between two sockets, so it needs nothing.
        DynamicUser = true;
        PrivateDevices = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        NoNewPrivileges = true;
        RestrictAddressFamilies = [ "AF_INET" "AF_INET6" ];
      };
    }) (lib.filterAttrs (_: i: i.public) enabled);

    boolStr = b: if b then "TRUE" else "FALSE";
    lines = lib.concatStringsSep "\n";

    envFor = name: i:
      let
        pack = i.modpack;
        packType =
          if pack.modrinth != null then "MODRINTH"
          else if pack.curseforge != null then "AUTO_CURSEFORGE"
          else null;
        ld = loaders.${i.loader};
        isFileId = v: builtins.match "[0-9]+" v != null;
      in
      {
        EULA = "TRUE"; # Mojang's EULA — the server will not start without it
        TYPE = if packType != null then packType else ld.type;
        VERSION = i.version;
        MEMORY = "${toString i.memory}G";
        UID = toString uid;
        GID = toString gid;
        TZ = config.time.timeZone;
        USE_AIKAR_FLAGS = "TRUE"; # the community's standard GC tuning for servers
        # The image sends `stop` and waits this long for the world to save;
        # podman's --stop-timeout and the unit's TimeoutStopSec sit above it.
        STOP_DURATION = "120";
        MOTD = i.motd;
        DIFFICULTY = i.difficulty;
        MODE = i.mode;
        HARDCORE = boolStr i.hardcore;
        PVP = boolStr i.pvp;
        MAX_PLAYERS = toString i.maxPlayers;
        ALLOW_FLIGHT = boolStr i.allowFlight;
      }
      // lib.optionalAttrs (i.loaderVersion != null && ld.versionVar != null) { ${ld.versionVar} = i.loaderVersion; }
      // lib.optionalAttrs (i.seed != null) { SEED = i.seed; }
      // lib.optionalAttrs (pack.modrinth != null) (
        { MODRINTH_MODPACK = pack.modrinth; }
        // lib.optionalAttrs (pack.version != null) { MODRINTH_VERSION = pack.version; }
      )
      // lib.optionalAttrs (pack.curseforge != null) (
        { CF_SLUG = pack.curseforge; }
        // lib.optionalAttrs (pack.version != null) (
          if isFileId pack.version then { CF_FILE_ID = pack.version; }
          else { CF_FILENAME_MATCHER = pack.version; }
        )
      )
      # Only when there are some: the image treats an EMPTY list as "remove
      # every mod I installed before", which must not happen by accident.
      // lib.optionalAttrs (i.mods.modrinth != [ ]) {
        MODRINTH_PROJECTS = lines i.mods.modrinth;
        MODRINTH_DOWNLOAD_DEPENDENCIES = "required";
      }
      // lib.optionalAttrs (i.mods.curseforge != [ ]) {
        CURSEFORGE_FILES = lines i.mods.curseforge;
      }
      // lib.optionalAttrs (i.whitelist != null) {
        ENABLE_WHITELIST = "TRUE";
        ENFORCE_WHITELIST = "TRUE";
        WHITELIST = lines i.whitelist;
        EXISTING_WHITELIST_FILE = "SYNCHRONIZE";
      }
      // lib.optionalAttrs (i.ops != null) {
        OPS = lines i.ops;
        EXISTING_OPS_FILE = "SYNCHRONIZE";
      }
      // i.extraEnv;

    # What the `minecraft` command and the dashboard (minecraft-panel) know
    # about each server.
    catalogue = pkgs.writeText "minecraft-servers.json" (builtins.toJSON (lib.mapAttrs (name: i: {
      inherit (i) port public autoStart version memory java loader motd difficulty mode hardcore maxPlayers;
      whitelist = i.whitelist != null;
      modpack =
        if i.modpack.modrinth != null then { site = "Modrinth"; slug = i.modpack.modrinth; }
        else if i.modpack.curseforge != null then { site = "CurseForge"; slug = i.modpack.curseforge; }
        else null;
      sources = { inherit (i.mods) modrinth curseforge; };
      what =
        if i.modpack.modrinth != null then "Modrinth pack ${i.modpack.modrinth}"
        else if i.modpack.curseforge != null then "CurseForge pack ${i.modpack.curseforge}"
        else "${i.loader} ${i.version}"
          + lib.optionalString (i.mods.modrinth ++ i.mods.curseforge != [ ])
            " + ${toString (lib.length (i.mods.modrinth ++ i.mods.curseforge))} mods";
    }) enabled));

    pathsSh = ''
      data_root=''${MC_DATA_ROOT:-${dataRoot}}
      backup_mount=''${MC_BACKUP_MOUNT:-${backupMount}}
      backup_root=''${MC_BACKUP_ROOT:-${backupRoot}}
    '';

    # One server's backup: <backup_root>/<name>/<name>-<when>.tar.zst, plus
    # latest.tar.zst (a hard link to the newest). A running server is told to
    # stop writing (save-off), flush (save-all flush), copied, and let go again.
    backup = pkgs.writeShellApplication {
      name = "minecraft-backup";
      runtimeInputs = with pkgs; [ coreutils findutils gnutar zstd util-linux config.virtualisation.podman.package ];
      text = ''
        ${pathsSh}
        name=$1
        dir="$data_root/$name"
        dest="$backup_root/$name"
        ctr="minecraft-$name"
        # nofail mount: with the drive missing, /data/.state is an empty folder
        # on the NVMe, and a "backup" there would vanish in a reinstall too.
        if ! mountpoint -q "$backup_mount"; then
          echo "$name: $backup_mount is not mounted, so no backup (it would land on the NVMe)"
          exit 0
        fi
        if [ ! -d "$dir" ] || [ -z "$(ls -A "$dir")" ]; then
          echo "$name: no world yet, nothing to back up"
          exit 0
        fi
        install -d -m 0750 "$dest"
        # One backup of a server at a time — the nightly run, its stop and the
        # dashboard's button can otherwise land together.
        exec 9>"$dest/.lock"
        flock 9
        latest="$dest/latest.tar.zst"

        running=false
        if [ "$(podman container inspect -f '{{.State.Running}}' "$ctr" 2>/dev/null)" = true ]; then
          running=true
        fi
        # A stopped server whose files are no newer than the last backup has
        # nothing new to keep (every deploy stops it; most change nothing).
        if [ "$running" = false ] && [ -e "$latest" ] && [ -z "$(find "$dir" -newer "$latest" \
            -not -path "$dir/logs/*" -not -path "$dir/crash-reports/*" -print -quit)" ]; then
          echo "$name: unchanged since the last backup"
          exit 0
        fi

        if [ "$running" = true ]; then
          # Copying region files mid-write can tear them, so if the server will
          # not answer (still starting, or hung) skip — the next night, or the
          # backup it makes when it stops, will catch it.
          if ! podman exec "$ctr" rcon-cli save-off >/dev/null 2>&1; then
            echo "$name: running but not answering its console yet; skipped" >&2
            exit 0
          fi
          trap 'podman exec "$ctr" rcon-cli save-on >/dev/null 2>&1 || true' EXIT
          podman exec "$ctr" rcon-cli "save-all flush" >/dev/null
        fi

        dated="$dest/$name-$(date +%Y-%m-%dT%H%M%S).tar.zst"
        tmp=$(mktemp "$dest/.tmp.XXXXXX")
        # What a backup leaves out is only what the image downloads again by
        # itself: the loader's libraries, the game jars, and the logs.
        # tar exits 1 when a file changed while it read it — a mod's own
        # bookkeeping can, even with saving off; only 2 is a real failure.
        set +e
        tar -C "$dir" --warning=no-file-changed \
          --exclude=./logs --exclude=./crash-reports --exclude=./libraries \
          --exclude=./versions --exclude=./.cache --exclude=./cache \
          -cf - . | zstd -q -T0 -3 -o "$tmp" -f
        st=("''${PIPESTATUS[@]}")
        set -e
        if [ "''${st[0]}" -gt 1 ] || [ "''${st[1]}" -ne 0 ]; then
          rm -f "$tmp"
          echo "$name: backup FAILED (tar ''${st[0]}, zstd ''${st[1]})" >&2
          exit 1
        fi
        chmod 0640 "$tmp"
        # Written once, then linked: a crash leaves a stray .tmp, never half a backup.
        ln "$tmp" "$dated"
        mv -f "$tmp" "$latest"
        find "$dest" -maxdepth 1 -name "$name-*.tar.zst" | sort | head -n -${toString keep} | xargs -r rm -f
        echo "$name: backed up to $dated ($(du -h "$dated" | cut -f1))"
      '';
    };

    # Before a server starts: its folder is empty (a fresh install, or deleted
    # on purpose) and a backup exists → put the newest back. Otherwise nothing.
    restoreOnStart = pkgs.writeShellApplication {
      name = "minecraft-restore-on-start";
      runtimeInputs = with pkgs; [ coreutils gnutar zstd util-linux ];
      text = ''
        ${pathsSh}
        name=$1
        dir="$data_root/$name"
        latest="$backup_root/$name/latest.tar.zst"
        install -d -m 0750 -o ${toString uid} -g ${toString gid} "$dir"
        [ -n "$(ls -A "$dir")" ] && exit 0
        if ! mountpoint -q "$backup_mount"; then
          echo "$name: no world and $backup_mount isn't mounted: starting a new one" >&2
          exit 0
        fi
        [ -s "$latest" ] || exit 0
        zstd -q -dc "$latest" | tar -C "$dir" -xf -
        chown -R ${toString uid}:${toString gid} "$dir"
        echo "$name: restored the world from $latest"
      '';
    };

    # A tailnet-only server is bound to the tailnet address, which only exists
    # once tailscaled is up — at boot podman would otherwise fail "cannot assign
    # requested address" and systemd give up after its quick retries.
    waitForTailnet = pkgs.writeShellApplication {
      name = "minecraft-wait-for-tailnet";
      runtimeInputs = with pkgs; [ coreutils iproute2 ];
      # Read into a variable, not `ip | grep -q`: under pipefail an early-exiting
      # grep can SIGPIPE `ip` and fail the very match it found.
      text = ''
        for _ in $(seq 1 120); do
          addrs=$(ip -4 -o addr show)
          case "$addrs" in *" inet ${config.asgard.tailnetIp}/"*) exit 0 ;; esac
          sleep 1
        done
        echo "the tailnet address ${config.asgard.tailnetIp} never appeared — is tailscaled up?" >&2
        exit 1
      '';
    };

    # `minecraft` — run it on Asgard (or `ssh -t asgard minecraft …`).
    cli = pkgs.writeShellApplication {
      name = "minecraft";
      # Not pkgs.sudo: only NixOS's setuid wrapper (/run/wrappers) works.
      runtimeInputs = with pkgs; [ coreutils findutils gawk gnutar zstd jq systemd util-linux config.virtualisation.podman.package ];
      text = ''
        ${pathsSh}
        servers=${catalogue}

        usage() {
          cat <<'EOF'
        minecraft                          the servers: running?, address, who's on
        minecraft start|stop|restart NAME
        minecraft console NAME             type server commands (op, whitelist, say…); Ctrl-D leaves
        minecraft cmd NAME COMMAND…        one command, e.g.  minecraft cmd dragons op Steve
        minecraft logs NAME                follow the server log (Ctrl-C leaves)
        minecraft mods NAME                the mod files installed — what a player needs too
        minecraft backup [NAME]            back up now (all servers if no name)
        minecraft restore NAME [latest|FILE]   list backups, or put one back
        EOF
        }

        # Containers are root's, so everything here is too.
        if [ "$(id -u)" != 0 ]; then
          exec /run/wrappers/bin/sudo "$0" "$@"
        fi

        known() {
          if ! jq -e --arg n "$1" 'has($n)' "$servers" >/dev/null; then
            echo "no server called '$1'. These exist: $(jq -r 'keys | join(", ")' "$servers")" >&2
            exit 1
          fi
        }
        running() { [ "$(podman container inspect -f '{{.State.Running}}' "minecraft-$1" 2>/dev/null)" = true ]; }

        # A server that cannot load its mods logs the failure and then exits ZERO, so
        # systemd records a clean stop and a crash is indistinguishable from `minecraft
        # stop`. The log is the only witness: take the LAST of these markers — a crash
        # one means it went down badly, a `Done (` means the last thing it did was come
        # up. ⚠ The same markers live in Resources/Minecraft-Panel/minecraft-panel.py
        # (READY/CRASHED) — keep the two in step.
        crashed() {
          journalctl -u "podman-minecraft-$1.service" -n 400 --no-pager -o cat 2>/dev/null \
            | grep -E 'Done \([0-9.,]+s\)!|Failed to start the minecraft server|ModLoadingException|Mod resolution failed|Incompatible mod set|Exception in server tick loop|This crash report has been saved to' \
            | tail -n 1 | grep -qv 'Done ('
        }

        cmd=''${1:-list}
        [ $# -gt 0 ] && shift
        case "$cmd" in
          list|ls|status)
            for n in $(jq -r 'keys[]' "$servers"); do
              port=$(jq -r --arg n "$n" '.[$n].port' "$servers")
              what=$(jq -r --arg n "$n" '.[$n].what' "$servers")
              who=$(jq -r --arg n "$n" 'if .[$n].public then "tailnet + internet" else "tailnet only" end' "$servers")
              if running "$n"; then
                state="running"
                players=$(podman exec "minecraft-$n" rcon-cli list 2>/dev/null || echo "starting up")
              elif crashed "$n"; then
                state="crashed"
                players="it crashed and stayed down — why: minecraft logs $n"
              else
                state="stopped"
                players=""
              fi
              printf '%-12s %-8s asgard:%-6s %-18s %s\n' "$n" "$state" "$port" "$who" "$what"
              if [ -n "$players" ]; then printf '             %s\n' "$players"; fi
            done
            ;;
          start|stop|restart)
            [ $# -eq 1 ] || { usage; exit 1; }
            known "$1"
            systemctl "$cmd" "podman-minecraft-$1.service"
            [ "$cmd" = stop ] || echo "$1: $cmd sent. A modded server takes a minute or two; watch it with: minecraft logs $1"
            ;;
          console)
            [ $# -eq 1 ] || { usage; exit 1; }
            known "$1"
            running "$1" || { echo "$1 isn't running (minecraft start $1)" >&2; exit 1; }
            podman exec -it "minecraft-$1" rcon-cli
            ;;
          cmd)
            [ $# -ge 2 ] || { usage; exit 1; }
            known "$1"
            n=$1; shift
            running "$n" || { echo "$n isn't running (minecraft start $n)" >&2; exit 1; }
            podman exec "minecraft-$n" rcon-cli "$*"
            ;;
          logs)
            [ $# -eq 1 ] || { usage; exit 1; }
            known "$1"
            # The unit's own lines, systemd's about it, and the game's (by
            # container name, whichever cgroup podman leaves conmon in).
            u="podman-minecraft-$1.service"
            journalctl -n 200 -f _SYSTEMD_UNIT="$u" + UNIT="$u" + CONTAINER_NAME="minecraft-$1"
            ;;
          mods)
            [ $# -eq 1 ] || { usage; exit 1; }
            known "$1"
            if [ -d "$data_root/$1/mods" ]; then
              find "$data_root/$1/mods" -maxdepth 1 -name '*.jar' -printf '%f\n' | sort
            else
              echo "$1 has no mods folder yet (first start still to come?)"
            fi
            ;;
          backup)
            if [ $# -eq 0 ]; then
              for n in $(jq -r 'keys[]' "$servers"); do ${backup}/bin/minecraft-backup "$n"; done
            else
              known "$1"
              ${backup}/bin/minecraft-backup "$1"
            fi
            ;;
          restore)
            [ $# -ge 1 ] || { usage; exit 1; }
            known "$1"
            n=$1
            dest="$backup_root/$n"
            if ! mountpoint -q "$backup_mount"; then
              echo "$backup_mount isn't mounted, so the backups (on the 8TB drive) can't be reached" >&2
              exit 1
            fi
            if [ $# -eq 1 ]; then
              echo "Backups of $n (newest last):"
              find "$dest" -maxdepth 1 -name "$n-*.tar.zst" -printf '  %f  %s\n' 2>/dev/null | sort \
                | awk '{ printf "%s  %.1f MB\n", $1, $2 / 1048576 }'
              echo
              echo "Put one back:  minecraft restore $n latest   (or a file name from above)"
              exit 0
            fi
            # Resolve the file NOW: stopping the server backs it up, and that
            # backup becomes the new "latest".
            src=$2
            if [ "$src" = latest ]; then
              src=$(find "$dest" -maxdepth 1 -name "$n-*.tar.zst" | sort | tail -n 1)
            elif [ ! -e "$src" ]; then
              src="$dest/$src"
            fi
            if [ -z "$src" ] || [ ! -s "$src" ]; then
              echo "no such backup: $2" >&2
              exit 1
            fi
            systemctl stop "podman-minecraft-$n.service"
            aside="$data_root/$n.replaced-$(date +%Y-%m-%dT%H%M%S)"
            if [ -d "$data_root/$n" ]; then mv "$data_root/$n" "$aside"; fi
            install -d -m 0750 -o ${toString uid} -g ${toString gid} "$data_root/$n"
            zstd -q -dc "$src" | tar -C "$data_root/$n" -xf -
            chown -R ${toString uid}:${toString gid} "$data_root/$n"
            systemctl start "podman-minecraft-$n.service"
            echo "$n: restored $(basename "$src")."
            if [ -d "$aside" ]; then
              echo "The world it replaced is in $aside (also backed up) — delete that folder once you're happy."
            fi
            ;;
          help|-h|--help) usage ;;
          *) usage; exit 1 ;;
        esac
      '';
    };
  in
  {
    options.my.minecraft.instances = mkOption {
      type = types.attrsOf (types.submodule instanceOpts);
      default = { };
      description = "Minecraft servers on Asgard, by name. Listed in Modules/Server/minecraft-servers.nix.";
    };

    config = lib.mkIf (enabled != { }) {
      assertions =
        let
          ports = lib.mapAttrsToList (_: i: i.port) enabled;
        in
        [
          {
            assertion = lib.length ports == lib.length (lib.unique ports);
            message = "my.minecraft: two servers share a port: ${toString ports}";
          }
        ]
        ++ lib.concatLists (lib.mapAttrsToList (name: i: [
          {
            assertion = builtins.match "[a-z0-9][a-z0-9-]*" name != null;
            message = "my.minecraft.instances.${name}: names are lowercase letters, digits and dashes.";
          }
          {
            assertion = i.modpack.modrinth == null || i.modpack.curseforge == null;
            message = "my.minecraft.instances.${name}: pick a Modrinth OR a CurseForge modpack, not both.";
          }
          {
            assertion = (i.modpack.modrinth == null && i.modpack.curseforge == null)
              || (i.loader == "vanilla" && i.loaderVersion == null);
            message = "my.minecraft.instances.${name}: a modpack brings its own loader — leave `loader`/`loaderVersion` unset.";
          }
          {
            assertion = i.loaderVersion == null || loaders.${i.loader}.versionVar != null;
            message = "my.minecraft.instances.${name}: vanilla has no loader version to pin.";
          }
        ]) enabled);

      users.groups.minecraft.gid = gid;
      users.users.minecraft = {
        isSystemUser = true;
        inherit uid;
        group = "minecraft";
      };

      systemd.tmpfiles.rules = [
        "d ${dataRoot} 0750 minecraft minecraft -"
      ];

      virtualisation.oci-containers.containers = lib.mapAttrs' (name: i: lib.nameValuePair "minecraft-${name}" {
        image = images.${i.java};
        inherit (i) autoStart;
        # A public server listens everywhere (the router forwards to Asgard's
        # LAN address). A private one is bound to the tailnet address ONLY.
        # ⚠ That binding is the real gate, not the firewall: podman publishes
        # a port with a DNAT rule, which the NixOS firewall's input rules never
        # see, so `-p 25565:25565` alone would be open to the whole LAN.
        ports = [
          (if i.public
           then "${toString i.port}:25565"
           else "${config.asgard.tailnetIp}:${toString i.port}:25565")
        ];
        volumes = [ "${dataRoot}/${name}:/data" ];
        environment = envFor name i;
        extraOptions = [
          # podman's default is 10 s before SIGKILL — far too short for a world
          # to save. The image itself waits STOP_DURATION (120 s) for the save.
          "--stop-timeout=150"
          # Heap + Java's own overhead (+25% +1 GB), so a leak or a runaway mod
          # is killed here instead of pushing Jellyfin & co. into swap.
          "--memory=${toString (i.memory + i.memory / 4 + 1)}g"
        ];
      }) enabled;

      systemd.services = lib.mapAttrs' (name: i: lib.nameValuePair "podman-minecraft-${name}" {
        # Soft, like shopping-list: the world is on the NVMe and must start
        # without the 8TB; this only orders start/stop around the backup drive.
        unitConfig.WantsMountsFor = [ backupMount ];
        after = lib.optional (!i.public) "tailscaled.service";
        serviceConfig = {
          ExecStartPre = lib.mkAfter (
            lib.optional (!i.public) "${waitForTailnet}/bin/minecraft-wait-for-tailnet"
            ++ [ "${restoreOnStart}/bin/minecraft-restore-on-start ${name}" ]
          );
          # Every stop backs up: each deploy that changes the server (the
          # snapshot to go back to if a new mod version breaks the world),
          # and the shutdown before a reinstall.
          ExecStopPost = [ "${backup}/bin/minecraft-backup ${name}" ];
          # oci-containers sets 120 s; the save (≤150 s) plus that backup need more.
          TimeoutStopSec = lib.mkForce 300;
        };
      }) enabled
      // {
        # One server, now — the dashboard's "Back up now" (minecraft-panel).
        "minecraft-backup@" = {
          description = "Back up the Minecraft world %i";
          unitConfig.WantsMountsFor = [ backupMount ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${backup}/bin/minecraft-backup %i";
          };
        };

        # The Minecraft drop-down's feed and buttons (the dashboard only — see
        # Resources/Minecraft-Panel/minecraft-panel.py and Claude/minecraft.md).
        # Root, like network-panel: it starts and stops units, execs into the
        # containers for their consoles, and reads the worlds. Tailnet-only:
        # the port is in no allowedTCPPorts, and it refuses any client outside
        # the tailnet itself (podman0 is a trusted interface here).
        minecraft-panel = {
          description = "Minecraft servers: live status and controls for the dashboard";
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          wantedBy = [ "multi-user.target" ];
          path = [ pkgs.systemd config.virtualisation.podman.package ];
          environment = {
            MCPANEL_PORT = toString panelPort;
            MCPANEL_SERVERS = "${catalogue}";
            MCPANEL_TAILNET_IP = config.asgard.tailnetIp;
            MC_DATA_ROOT = dataRoot;
            MC_BACKUP_MOUNT = backupMount;
            MC_BACKUP_ROOT = backupRoot;
            # No cross-origin caller at all: the Asgard app reaches the panel
            # same-origin (its /mc-api mount) and MarsBar has no Minecraft
            # card. Empty, not unset — unset would fall back to the script's
            # built-in default.
            DASH_ORIGINS = "";
          };
          serviceConfig = {
            ExecStart = "${pkgs.python3}/bin/python3 ${../../Resources/Minecraft-Panel/minecraft-panel.py}";
            Restart = "always";
            RestartSec = 5;
          };
        };

        # …and every night, for the days nobody deploys.
        minecraft-backup = {
          description = "Back up the Minecraft worlds to the data drive";
          unitConfig.WantsMountsFor = [ backupMount ];
          serviceConfig.Type = "oneshot";
          # Every world gets its turn, then the unit fails if any did: that is
          # what puts it under the dashboard's Needs attention.
          script = "failed=0\n" + lib.concatMapStringsSep "\n"
            (name: "${backup}/bin/minecraft-backup ${lib.escapeShellArg name} || { echo '${name}: backup failed' >&2; failed=1; }")
            (lib.attrNames enabled) + "\nexit $failed\n";
        };
      } // v6Relays;

      systemd.timers.minecraft-backup = {
        description = "Back up the Minecraft worlds nightly";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnCalendar = "*-*-* 04:41:00";
          Persistent = true; # missed while Asgard was off → runs at the next boot
        };
      };

      # Public servers: open on the LAN NIC too, so the router's forward lands.
      # (Strictly the bind address above decides — see the ⚠ there — but this
      # keeps the firewall telling the truth about what is reachable.)
      # ⚠ Unlike the podman DNAT, the IPv6 listener below is an ordinary socket
      # on the host, so THIS rule really does gate it.
      networking.firewall.interfaces.${config.asgard.lanInterface}.allowedTCPPorts =
        lib.mapAttrsToList (_: i: i.port) (lib.filterAttrs (_: i: i.public) enabled);

      # ── Reaching a public server over IPv6 ──────────────────────────────────
      # ⛔ **podman publishes on IPv4 ONLY.** `-p 25565:25565` binds 0.0.0.0, and
      # a container on a v4-only podman network cannot be reached from IPv6 at
      # all — there is no v6→v4 NAT in the kernel to DNAT through. Measured on
      # 2026-12-05 from the LAN, with the router's firewall out of the picture:
      #   IPv4 192.168.0.226      → OPEN
      #   IPv6 2401:d002:…:7ced   → ConnectionRefusedError
      # A v6 firewall rule on the router would have pointed at a port with
      # nothing behind it.
      #
      # ⭐ This matters here more than it would elsewhere: the house is behind
      # **CGNAT on IPv4** (Claude/minecraft.md → the router port forward), so no
      # v4 forward can ever work, and IPv6 is the only way in from the internet
      # that does not need the ISP's cooperation.
      #
      # So each public server gets a v6-only listener that hands the connection
      # to the container's published v4 port. socket-activated, so it costs
      # nothing until someone connects, and it cannot take the server down with
      # it — IPv4 players are unaffected if this fails.
      #
      # ⚠ The server sees every IPv6 player as **127.0.0.1**. Online mode is on,
      # so identity and name-bans come from Mojang and are unaffected, but
      # `/ban-ip` cannot tell two IPv6 players apart. The fix that keeps real
      # source addresses is giving the podman network its own IPv6 subnet, which
      # is a much larger change; this is the small one that works.
      systemd.sockets = lib.mapAttrs' (name: i: lib.nameValuePair "minecraft-v6-${name}" {
        description = "IPv6 entry point for the ${name} Minecraft server";
        wantedBy = [ "sockets.target" ];
        socketConfig = {
          ListenStream = "[::]:${toString i.port}";
          # v6 only: the container already owns the v4 side of this port.
          BindIPv6Only = "ipv6-only";
        };
      }) (lib.filterAttrs (_: i: i.public) enabled);

      # (the relay services themselves are merged into the systemd.services
      # attrset above — `v6Relays`, defined beside it.)

      # The command, beside the servers it drives (like shopping-list-restore).
      environment.systemPackages = [ cli ];
    };
  };
}
