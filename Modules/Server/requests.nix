{ ... }: {
  # ════════════════════════════════════════════════════════════════════════════
  # requests-list — the shared requests list (port 9561)
  # ════════════════════════════════════════════════════════════════════════════
  # Kit-Kat's list of what she'd like changed or fixed, instead of word of
  # mouth: she writes it on her MarsBar, one thing per entry; rock sees the
  # same list on his Requests page, ticks what he's taking on, copies it (as
  # numbered text, ready to paste into a Claude Code session) and takes those
  # off. No statuses, no threads: an entry is on the list until it's removed.
  #
  #   backend   Resources/Requests-List/requests-list.py  (stdlib Python, SSE)
  #   client    Resources/Glance/requests.js               (shared, both dashboards)
  #   styles    Resources/Glance/cards.css                 (.rq-*, tokens → themed by each)
  #   cards     asgard-app (Resources/Asgard-App) → Lists → Requests; marsbar.nix (Resources/MarsBar-App) → her Requests tab
  #
  # Reached the same two ways as the other live backends: the dashboard on
  # :8888 through its /req-api mount (asgard-app.py, on loopback); MarsBar through her own serve mount
  # (/req-api, marsbar.nix), so she needs no grant on this port. 9561 is not in
  # allowedTCPPorts — tailscale0 is trusted, the LAN is not.
  #
  # ⚠ The list is USER DATA, in the unit's StateDirectory
  # (/var/lib/private/requests-list/state.json under DynamicUser). A rebuild
  # never touches it; it is backed up to the data drive like the shopping list
  # and comes back by itself on a fresh install.
  # Full write-up: Claude/requests.md.
  flake.nixosModules.server = { config, pkgs, lib, ... }:
  let
    port = 9561;

    # ── Backups ─────────────────────────────────────────────────────────────
    # The same scheme as shopping.nix: the NVMe is what a reinstall rewrites,
    # the data drives are never formatted, so a copy goes to /data/.state and
    # is put back on the first start of a fresh install (restoreOnStart).
    #
    # Paths are env-overridable only so the scripts can be exercised away from
    # Asgard; the units never set them.
    stateDir = "/var/lib/private/requests-list"; # DynamicUser's real StateDirectory
    backupMount = "/data/.state";
    backupDir = "${backupMount}/backups/requests-list";
    keep = 60; # distinct versions — an unchanged list makes no new copy
    pathsSh = ''
      state_dir=''${REQ_STATE_DIR:-${stateDir}}
      backup_mount=''${REQ_BACKUP_MOUNT:-${backupMount}}
      backup_dir=''${REQ_BACKUP_DIR:-${backupDir}}
      state="$state_dir/state.json"
    '';
    # A list file worth keeping: parses, and is shaped like one.
    validSh = ''valid() { jq -e '(.items | type == "array") and (.sid | type == "string")' "$1" >/dev/null 2>&1; }'';
    # A fresh sid tells every open dashboard "this replaces what you had", so a
    # restored (older) list isn't ignored as stale (requests.js → take()).
    newSidSh = ''new_sid() { od -An -tx1 -N5 /dev/urandom | tr -d ' \n'; }'';

    backup = pkgs.writeShellApplication {
      name = "requests-list-backup";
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
          echo "no list yet, nothing to back up"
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

    # Before the service starts: no list yet (a fresh install, or the file was
    # deleted) but a backup on the data drive → put it back. Anything else, do
    # nothing and let the service start empty or load as usual.
    restoreOnStart = pkgs.writeShellApplication {
      name = "requests-list-restore-on-start";
      runtimeInputs = with pkgs; [ coreutils jq util-linux ];
      text = ''
        ${pathsSh}
        ${validSh}
        ${newSidSh}
        [ -e "$state" ] && exit 0
        if ! mountpoint -q "$backup_mount"; then
          echo "no list and $backup_mount isn't mounted: starting fresh" >&2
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
        echo "restored the requests list from $latest"
      '';
    };

    # By hand, on Asgard:
    #   sudo requests-list-restore           list the backups (newest last)
    #   sudo requests-list-restore latest    put the newest back
    #   sudo requests-list-restore <file>    put that one back
    # Stopping the service backs up what's there NOW first (ExecStopPost), so a
    # restore can itself be undone with another restore.
    restore = pkgs.writeShellApplication {
      name = "requests-list-restore";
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
            printf '  %s  %s\n' "$(basename "$f")" "$(jq -r '"\(.items | length) on the list"' "$f" 2>/dev/null)"
          done
          echo
          echo "Put one back:  sudo requests-list-restore latest   (or a file name from above)"
          exit 0
        fi
        src=$1
        [ "$src" = latest ] && src="$backup_dir/latest.json"
        [ -e "$src" ] || src="$backup_dir/$src"
        if [ ! -e "$src" ] || ! valid "$src"; then
          echo "$1: not a requests-list backup" >&2
          exit 1
        fi
        # Take a copy before stopping: the stop backs up the current list, and
        # that can replace latest.json under our feet.
        pick=$(mktemp)
        trap 'rm -f "$pick"' EXIT
        jq --arg sid "$(new_sid)" '.sid = $sid' "$src" > "$pick"
        systemctl stop requests-list.service
        install -m 0600 "$pick" "$state"
        chown --reference="$state_dir" "$state"
        systemctl start requests-list.service
        echo "restored $(basename "$src"); the list you had is in $backup_dir too"
      '';
    };
  in
  {
    systemd.services.requests-list = {
      description = "Shared requests list for the dashboards";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      # Soft: the list lives on the NVMe and must keep working with a data
      # drive missing. This only orders the start after the mount, so a fresh
      # install's first start can see the backup it should restore.
      unitConfig.WantsMountsFor = [ backupMount ];
      environment = {
        REQ_PORT = toString port;
        # Same list as ha-bridge, eclipse-control, network-panel and shopping-list.
        DASH_ORIGINS = lib.concatStringsSep "," (import ./_origins.nix config.asgard);
      };
      serviceConfig = {
        ExecStart = "${pkgs.python3}/bin/python3 ${../../Resources/Requests-List/requests-list.py}";
        # "+": these two run as root, outside the sandbox — they read and write
        # the data drive and the DynamicUser's private directory. Both exit 0 on
        # anything short of a real fault, so neither can keep the list from
        # starting or wedge a stop.
        ExecStartPre = "+${restoreOnStart}/bin/requests-list-restore-on-start";
        # Every stop backs up: each deploy, and the shutdown before a reinstall.
        ExecStopPost = "+${backup}/bin/requests-list-backup";
        DynamicUser = true;
        # → $STATE_DIRECTORY, where state.json lives. Kept across rebuilds and
        # reboots; DynamicUser puts it under /var/lib/private.
        StateDirectory = "requests-list";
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
    systemd.services.requests-list-backup = {
      description = "Back up the shared requests list to the data drive";
      unitConfig.WantsMountsFor = [ backupMount ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${backup}/bin/requests-list-backup";
      };
    };
    systemd.timers.requests-list-backup = {
      description = "Back up the shared requests list nightly";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnCalendar = "*-*-* 03:23:00";
        Persistent = true; # missed while Asgard was off → runs at the next boot
      };
    };

    # Here and not in default.nix: built from the same paths as the backup.
    environment.systemPackages = [ restore ];
  };
}
