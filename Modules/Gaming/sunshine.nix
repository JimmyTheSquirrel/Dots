{ ... }: {
  flake.nixosModules.sunshine = { activeUser, lib, pkgs, ... }:
  let
    # Sunshine's port BASE. Every other port is an offset from it: 48989 gives
    # TCP 48984 (HTTPS), 48989 (HTTP), 48990 (web UI), 49010 (RTSP) and UDP
    # 48998/48999/49000/49002 — none of Wolf's (TCP 47984/47989/48010, UDP
    # 47999…), so the two run side by side. Moonlight reaches it as a second
    # PC, <ip>:48989.
    port = 48989;
    # How long Sunshine stays up with nobody streaming before it stops itself.
    idleMinutes = 10;

    systemctl = "${pkgs.systemd}/bin/systemctl";

    # What the wake socket runs. systemd hands its listening sockets to this
    # service (fds 3 on, LISTEN_FDS of them); close them first, or the wait
    # below holds them open while Sunshine is trying to bind the same ports.
    wake = pkgs.writeShellScript "sunshine-wake" ''
      for ((fd = 3; fd < 3 + ''${LISTEN_FDS:-0}; fd++)); do eval "exec $fd>&-"; done
      exec ${systemctl} --user start sunshine.service
    '';

    # Put the wake socket back once Sunshine has stopped — only while the
    # desktop is up: at logout the socket goes down with the session.
    rearm = pkgs.writeShellScript "sunshine-rearm" ''
      if ${systemctl} --user is-active --quiet graphical-session.target; then
        ${systemctl} --user start --no-block sunshine-wake.socket
      fi
    '';

    # Stop Sunshine once no stream has run for idleMinutes. Sunshine logs
    # "CLIENT CONNECTED" when a stream starts and "CLIENT DISCONNECTED" when it
    # ends (src/stream.cpp); the last of them since it started says which.
    idleStop = pkgs.writeShellScript "sunshine-idle-stop" ''
      set -u
      PATH=${lib.makeBinPath [ pkgs.systemd pkgs.coreutils pkgs.gnugrep ]}
      systemctl --user is-active --quiet sunshine.service || exit 0
      started=$(systemctl --user show -P ActiveEnterTimestamp --timestamp=unix sunshine.service)
      started=''${started#@}
      [ -n "$started" ] || exit 0
      last=$(journalctl --user -u sunshine.service --since "@$started" -o short-unix -q --no-pager \
               -g 'CLIENT (CONNECTED|DISCONNECTED)' | tail -n 1)
      case "$last" in *"CLIENT CONNECTED"*) exit 0 ;; esac
      since=''${last%%.*}
      [ -n "$since" ] || since=$started
      if [ $(( $(date +%s) - since )) -ge ${toString (idleMinutes * 60)} ]; then
        echo "no stream for ${toString idleMinutes} minutes: stopping Sunshine (Moonlight wakes it again)"
        systemctl --user stop sunshine.service
      fi
    '';
  in {
    # Sunshine — Sisyphus's REAL desktop over Moonlight (Wolf, Modules/Gaming/
    # wolf.nix, streams its own sessions instead: Steam, the TV). Since
    # 2026-12-27 it is how the Apollo stick reaches Sisyphus from anywhere on
    # the tailnet, and it runs only while it is wanted:
    #
    #   - its own port base (48989, above), so it runs beside Wolf; until then
    #     the two shared Moonlight's ports and only one could run;
    #   - asleep, a user SOCKET (sunshine-wake) holds its HTTPS, HTTP and web
    #     UI ports, and the first Moonlight poll starts it. That connection is
    #     dropped; Moonlight polls every few seconds, so the PC shows up as
    #     online a moment later. Sunshine conflicts with the socket, so starting
    #     it closes the socket first, and stopping it puts the socket back;
    #   - it stops itself idleMinutes after the last stream ends (a minutely
    #     timer reading its own log).
    #
    # Why never running idle: Sunshine creates a virtual "Mouse passthrough
    # (absolute)" uinput device for its entire lifetime, not just while
    # streaming, and it pins the DESKTOP cursor to the captured output's
    # coordinate space ("my mouse is stuck on the top monitor"). Restarting it
    # doesn't clear that — only stopping it does. So: up only around a stream.
    #
    # ⚠️ DO NOT SET services.sunshine.settings.port. The nixpkgs module appends a
    # /nix/store configFile to ExecStart when `settings.port != defaultPort`
    # (also when apps are set, or >1 setting is). Sunshine then reads THAT file
    # and ignores ~/.config/sunshine/sunshine.conf entirely — which orphans the
    # enforce() machinery below, so output_name / capture / hevc_mode silently
    # stop being applied. The port is an `enforce` line instead. openFirewall
    # still opens the 47989-based set (Wolf's, open anyway); the shifted one is
    # reached over the tailnet, whose interface is trusted (Modules/Core/
    # tailscale.nix), so the LAN can't reach it.
    #
    # NOTE it is a USER unit — never `sudo systemctl stop sunshine`.
    services.sunshine = {
      enable = true;
      autoStart = false;
      openFirewall = true;
    };

    systemd.user.sockets.sunshine-wake = {
      description = "Wake Sunshine when Moonlight looks for it";
      wantedBy = [ "graphical-session.target" ];
      partOf = [ "graphical-session.target" ];
      socketConfig.ListenStream = map toString [ (port - 5) port (port + 1) ];
    };
    systemd.user.services.sunshine-wake = {
      description = "Start Sunshine for the Moonlight client knocking";
      # Waits for the start: the socket stays readable until Sunshine's start
      # has closed it, and a quick exit would only be triggered again.
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${wake}";
      };
    };
    systemd.user.services.sunshine = {
      conflicts = [ "sunshine-wake.socket" ];
      after = [ "sunshine-wake.socket" ];
      serviceConfig.ExecStopPost = [ "-${rearm}" ];
    };

    systemd.user.services.sunshine-idle = {
      description = "Stop Sunshine when nothing has streamed for ${toString idleMinutes} minutes";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${idleStop}";
      };
    };
    systemd.user.timers.sunshine-idle = {
      wantedBy = [ "timers.target" ];
      timerConfig.OnCalendar = "minutely";
    };

    # Larger UDP buffers for Moonlight streaming — 5G is bursty and the default
    # kernel buffers (212KB) are too small, causing drops under load.
    boot.kernel.sysctl = {
      "net.core.rmem_max"          = 26214400; # 25 MB receive buffer
      "net.core.wmem_max"          = 26214400; # 25 MB send buffer
      "net.core.netdev_max_backlog" = 5000;    # queued packets before drop
    };

    # uinput for virtual gamepad/keyboard/mouse input from client
    hardware.uinput.enable = true;

    # User needs video + input group access for display/input capture, and
    # uinput to *inject* the client's gamepad/keyboard/mouse events —
    # /dev/uinput is root:uinput 0660, so without the group Sunshine opens it
    # read-only and controller input silently stops working on the stream.
    users.users.${activeUser}.extraGroups = [ "video" "input" "uinput" ];

    # Seed sunshine.conf with optimised defaults on first run.
    # Uses HEVC (hevc_mode=2) since 2026-09-27 — see the long note below. The old
    # green-bar artifact that forced H.264 did NOT reproduce on the RX 9060 XT.
    # Web UI changes to sunshine.conf survive rebuilds (file only written when empty/missing),
    # EXCEPT hevc_mode, port, output_name and capture, which are always patched back to
    # prevent known regressions (Wolf's ports, wrong monitor, boot-time portal dialog).
    home-manager.users.${activeUser} = { lib, ... }:
    let
      # The first-run seed. A store file rather than a heredoc in the
      # activation script so it can be installed with `run` (Home Manager's
      # dry-run-aware wrapper), which cannot wrap a redirect.
      seed = pkgs.writeText "sunshine.conf" ''
# HEVC — the RIGHT codec for the Eclipse Pi 5 client. Changed 1 -> 2 on 2026-09-27.
# 0=auto (advertise whatever the encoder supports), 1=do NOT advertise HEVC,
# 2=advertise HEVC Main, 3=advertise HEVC Main+Main10.
#
# Why this matters so much: the Pi 5 has NO H.264 hardware decoder (its single
# decode block is HEVC-only, /dev/video19). Forcing H.264 meant Eclipse decoded
# every frame in SOFTWARE. Measured on a live 1080p60 stream:
#
#            H.264 (software)      HEVC (hardware)
#   CPU          54.5%                 20.0%
#   bitrate      15 Mbps               23 Mbps
#
# i.e. 2.7x less CPU while carrying 50% MORE bitrate, and HEVC is ~30-50% more
# efficient per bit on top of that. Client log confirms the hardware path:
#   "Hwaccel V4L2 HEVC stateless V4; devices: /dev/media0,/dev/video19"
#
# ⚠️ This was previously pinned to 1 because hevc_vaapi produced a green bar at
# the bottom of the stream. That was an OLDER Sunshine on a DIFFERENT GPU —
# retested 2026-09-27 on the RX 9060 XT with Sunshine 2026.516 and the artifact
# is GONE (user confirmed on the TV). If a green bar ever returns, set this back
# to 1; that is the only value which truly forces H.264 (0 is *auto*, not "off",
# and any client asking for HEVC — like Eclipse — will get it).
#
# NOT 3 (Main10): Eclipse cannot output HDR at all (see Claude/eclipse.md), so
# 10-bit buys nothing here and only adds decode cost.
# NOT AV1: this GPU advertises av1_vaapi, but the Pi 5 has no AV1 hardware
# decoder, so AV1 would land straight back in software. HEVC is the target.
hevc_mode = 2

# Force AMD VAAPI hardware encoder (lower latency + CPU than software)
encoder = vaapi

# Forward Error Correction — 20% overhead to recover from 5G packet loss
fec_percentage = 20

# Port BASE 48989, beside Wolf (Modules/Gaming/sunshine.nix — never via
# services.sunshine.settings.port).
port = ${toString port}

# Stream DP-2, the 2560x1080 main screen: Sunshine is Sisyphus's own desktop
# from afar now; the TV streams from Wolf. (It was HDMI-A-1 for the TV.)
# Use the CONNECTOR NAME, not the numeric index. With `output_name = 1` the
# startup/encoder-probe paths do honour the index and log HDMI-A-1, but the actual
# capture initialiser (the selection made right after CLIENT CONNECTED) ignores it
# and falls back to monitor 0 — so the stream silently showed the ultrawide desktop
# while the logs looked correct. The connector name is honoured by both paths.
# Verify after any change: the "Selected monitor" line AFTER "CLIENT CONNECTED".
output_name = DP-2

# Force the wlroots (zwlr_screencopy) capture backend. Left on auto, Sunshine also
# probes the XDG Portal backend at every startup, which pops a "Share Screen" dialog
# on the desktop each boot. Niri implements zwlr_screencopy_manager_v1, so wlgrab is
# what actually streams anyway — pinning it skips the portal probe entirely.
capture = wlr
      '';
    in {
      home.activation.sunshineConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        CONF="$HOME/.config/sunshine/sunshine.conf"
        run mkdir -p "$(dirname "$CONF")"
        if [ ! -s "$CONF" ]; then
          run install -m 0644 ${seed} "$CONF"
        else
          # Re-apply the values that must not drift, even on existing configs.
          # Both branches edit in place with sed so they can go through `run`
          # (`$a` appends a line after the last one).
          enforce() {
            if grep -q "^$1" "$CONF"; then
              run sed -i "s/^$1\s*=.*/$1 = $2/" "$CONF"
            else
              run sed -i "\$a $1 = $2" "$CONF"
            fi
          }
          enforce hevc_mode 2           # 2 = advertise HEVC Main — Pi 5 hw-decodes it; H.264 would be SOFTWARE
          enforce port ${toString port}  # beside Wolf — never services.sunshine.settings.port
          enforce output_name DP-2      # the main screen; connector name — the numeric index is ignored by the capture path
          enforce capture wlr           # skip the XDG Portal probe (share-screen dialog on boot)
        fi
      '';
    };
  };
}
