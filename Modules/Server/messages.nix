{ ... }: {
  # ════════════════════════════════════════════════════════════════════════════
  # messages — little messages between rock and Kit-Kat (port 9562)
  # ════════════════════════════════════════════════════════════════════════════
  # Her request (2026-12-08): a little floating button, bottom-left on both
  # apps, to send each other messages, hearts and emoji. They show while an
  # app is open (a pop-up by the button, a count on it); there are no phone
  # notifications — Claude/messages.md says what those would take.
  #
  #   backend   Resources/Messages/messages.py   (stdlib Python, SSE)
  #   client    Resources/Glance/messages.js     (shared, both apps)
  #   styles    Resources/Glance/cards.css       (.ms-*, tokens → themed by each)
  #
  # Reached the same two ways as the other live backends: rock's app on :8888
  # through its /msg-api mount (asgard-app.py, on loopback); MarsBar through her
  # own serve mount (/msg-api, marsbar.nix), so she needs no grant on this
  # port. 9562 is not in allowedTCPPorts — tailscale0 is trusted, the LAN is not.
  #
  # ⚠ The messages are USER DATA, in the unit's StateDirectory
  # (/var/lib/private/messages/state.json under DynamicUser), the last 300 of
  # them. Backed up to the data drive like the shopping list and requests, and
  # back by themselves on a fresh install.
  # Full write-up: Claude/messages.md.
  flake.nixosModules.server = { config, pkgs, lib, ... }:
  let
    port = 9562;

    # ── Backups ─────────────────────────────────────────────────────────────
    # The same scheme as shopping.nix and requests.nix: the NVMe is what a reinstall rewrites,
    # the data drives are never formatted, so a copy goes to /data/.state and
    # is put back on the first start of a fresh install (restoreOnStart).
    #
    # Paths are env-overridable only so the scripts can be exercised away from
    # Asgard; the units never set them.
    stateDir = "/var/lib/private/messages"; # DynamicUser's real StateDirectory
    backupMount = "/data/.state";
    backupDir = "${backupMount}/backups/messages";
    keep = 60; # distinct versions — no new messages, no new copy
    pathsSh = ''
      state_dir=''${MSG_STATE_DIR:-${stateDir}}
      backup_mount=''${MSG_BACKUP_MOUNT:-${backupMount}}
      backup_dir=''${MSG_BACKUP_DIR:-${backupDir}}
      state="$state_dir/state.json"
    '';
    # A state file worth keeping: parses, and is shaped like one.
    validSh = ''valid() { jq -e '(.msgs | type == "array") and (.sid | type == "string")' "$1" >/dev/null 2>&1; }'';
    # A fresh sid tells every open dashboard "this replaces what you had", so a
    # restored (older) state isn't ignored as stale (messages.js → take()).
    newSidSh = ''new_sid() { od -An -tx1 -N5 /dev/urandom | tr -d ' \n'; }'';

    backup = pkgs.writeShellApplication {
      name = "messages-backup";
      runtimeInputs = with pkgs; [ coreutils diffutils findutils jq util-linux ];
      text = ''
        ${pathsSh}
        ${validSh}
        # nofail mounts: with the drive missing, /data/.state is an empty
        # directory on the NVMe, and a "backup" there would vanish with it.
        if ! mountpoint -q "$backup_mount"; then
          echo "$backup_mount is not mounted, so no backup (it would land on the NVMe)"
          exit 0
        fi
        if [ ! -s "$state" ]; then
          echo "no messages yet, nothing to back up"
          exit 0
        fi
        if ! valid "$state"; then
          echo "state.json doesn't parse; keeping the last good backup" >&2
          exit 0
        fi
        install -d -m 0700 "$backup_dir"
        if [ -e "$backup_dir/latest.json" ] && cmp -s "$state" "$backup_dir/latest.json"; then
          echo "unchanged since the last backup"
          exit 0
        fi
        dated="$backup_dir/state-$(date +%Y-%m-%dT%H%M%S).json"
        tmp=$(mktemp "$backup_dir/.tmp.XXXXXX")
        cp "$state" "$tmp"
        chmod 0600 "$tmp"
        # Copied once, then linked: a crash can leave a stray .tmp, never a half file.
        ln "$tmp" "$dated"
        mv -f "$tmp" "$backup_dir/latest.json"
        find "$backup_dir" -maxdepth 1 -name 'state-*.json' | sort | head -n -${toString keep} | xargs -r rm -f
        echo "backed up to $dated"
      '';
    };

    # Before the service starts: no state yet (a fresh install, or the file was
    # deleted) but a backup on the data drive → put it back. Anything else, do
    # nothing and let the service start empty or load as usual.
    restoreOnStart = pkgs.writeShellApplication {
      name = "messages-restore-on-start";
      runtimeInputs = with pkgs; [ coreutils jq util-linux ];
      text = ''
        ${pathsSh}
        ${validSh}
        ${newSidSh}
        [ -e "$state" ] && exit 0
        if ! mountpoint -q "$backup_mount"; then
          echo "no messages and $backup_mount isn't mounted: starting fresh" >&2
          exit 0
        fi
        latest="$backup_dir/latest.json"
        if [ ! -s "$latest" ] || ! valid "$latest"; then
          exit 0
        fi
        jq --arg sid "$(new_sid)" '.sid = $sid' "$latest" > "$state.tmp"
        chmod 0600 "$state.tmp"
        # Root put it there; the DynamicUser must own it to read and replace it.
        chown --reference="$state_dir" "$state.tmp"
        mv -f "$state.tmp" "$state"
        echo "restored the messages from $latest"
      '';
    };

    # By hand, on Asgard:
    #   sudo messages-restore           list the backups (newest last)
    #   sudo messages-restore latest    put the newest back
    #   sudo messages-restore <file>    put that one back
    # Stopping the service backs up what's there NOW first (ExecStopPost), so a
    # restore can itself be undone with another restore.
    restore = pkgs.writeShellApplication {
      name = "messages-restore";
      runtimeInputs = with pkgs; [ coreutils findutils jq systemd util-linux ];
      text = ''
        ${pathsSh}
        ${validSh}
        ${newSidSh}
        if [ "$(id -u)" != 0 ]; then
          echo "run it with sudo" >&2
          exit 1
        fi
        # Without the drive, the backup folder is an empty directory on the
        # NVMe: say that, not "there are no backups".
        if ! mountpoint -q "$backup_mount"; then
          echo "$backup_mount isn't mounted, so the backups (on the 8TB drive) can't be reached" >&2
          exit 1
        fi
        if [ $# -eq 0 ]; then
          echo "Backups in $backup_dir (newest last):"
          find "$backup_dir" -maxdepth 1 -name 'state-*.json' 2>/dev/null | sort | while read -r f; do
            printf '  %s  %s\n' "$(basename "$f")" "$(jq -r '"\(.msgs | length) messages"' "$f" 2>/dev/null)"
          done
          echo
          echo "Put one back:  sudo messages-restore latest   (or a file name from above)"
          exit 0
        fi
        src=$1
        [ "$src" = latest ] && src="$backup_dir/latest.json"
        [ -e "$src" ] || src="$backup_dir/$src"
        if [ ! -e "$src" ] || ! valid "$src"; then
          echo "$1: not a messages backup" >&2
          exit 1
        fi
        # Take a copy before stopping: the stop backs up the current state, and
        # that can replace latest.json under our feet.
        pick=$(mktemp)
        trap 'rm -f "$pick"' EXIT
        jq --arg sid "$(new_sid)" '.sid = $sid' "$src" > "$pick"
        systemctl stop messages.service
        install -m 0600 "$pick" "$state"
        chown --reference="$state_dir" "$state"
        systemctl start messages.service
        echo "restored $(basename "$src"); what you had is in $backup_dir too"
      '';
    };
  in
  {
    systemd.services.messages = {
      description = "Little messages between the two apps";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      # Soft: the messages live on the NVMe and must keep working with a data
      # drive missing. This only orders the start after the mount, so a fresh
      # install's first start can see the backup it should restore.
      unitConfig.WantsMountsFor = [ backupMount ];
      environment = {
        MSG_PORT = toString port;
        # Same list as ha-bridge, eclipse-control, network-panel, shopping-list and requests-list.
        DASH_ORIGINS = lib.concatStringsSep "," (import ./_origins.nix config.asgard);
      };
      serviceConfig = {
        ExecStart = "${pkgs.python3}/bin/python3 ${../../Resources/Messages/messages.py}";
        # "+": these two run as root, outside the sandbox — they read and write
        # the data drive and the DynamicUser's private directory. Both exit 0 on
        # anything short of a real fault, so neither can keep the messages from
        # starting or wedge a stop.
        ExecStartPre = "+${restoreOnStart}/bin/messages-restore-on-start";
        # Every stop backs up: each deploy, and the shutdown before a reinstall.
        ExecStopPost = "+${backup}/bin/messages-backup";
        DynamicUser = true;
        # → $STATE_DIRECTORY, where state.json lives. Kept across rebuilds and
        # reboots; DynamicUser puts it under /var/lib/private.
        StateDirectory = "messages";
        Restart = "always";
        RestartSec = 5;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        PrivateDevices = true;
        NoNewPrivileges = true;
        CapabilityBoundingSet = "";
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        RestrictNamespaces = true;
        RestrictAddressFamilies = [ "AF_INET" "AF_INET6" ];
        LockPersonality = true;
        SystemCallArchitectures = "native";
      };
    };

    # …and every night, for the days nobody deploys.
    systemd.services.messages-backup = {
      description = "Back up the messages to the data drive";
      unitConfig.WantsMountsFor = [ backupMount ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${backup}/bin/messages-backup";
      };
    };
    systemd.timers.messages-backup = {
      description = "Back up the messages nightly";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "*-*-* 03:29:00";
        Persistent = true; # missed while Asgard was off → runs at the next boot
      };
    };

    # Here and not in default.nix: built from the same paths as the backup.
    environment.systemPackages = [ restore ];
  };
}
