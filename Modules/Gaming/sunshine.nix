{ ... }: {
  flake.nixosModules.sunshine = { activeUser, pkgs, ... }: {
    # Sunshine — Sisyphus's REAL desktop, streamed to rock's phone.
    #
    # Runs next to Wolf (Modules/Gaming/wolf.nix) since 2026-12-25: Wolf is games
    # on the TV, each on a screen of its own; this is what is actually on
    # HDMI-A-1. Both implement Moonlight, so on stock settings they collide on
    # four ports (TCP 47984/47989/48010 + UDP 47999, measured 2026-10-05).
    # Sunshine's `port` is a BASE every other port is an offset from, so moving
    # it to 48989 clears them all. Wolf keeps the defaults: every paired client
    # already points at those. In Moonlight, add this one as <ip>:48989.
    #
    # ⚠️ THE PORT IS SET IN sunshine.conf BELOW, NEVER AS
    # services.sunshine.settings.port. The nixpkgs module appends a /nix/store
    # configFile to ExecStart when `settings.port != defaultPort` (also when apps
    # are set, or >1 setting is). Sunshine then reads THAT file and ignores
    # ~/.config/sunshine/sunshine.conf entirely — which orphans the whole
    # enforce() machinery, so output_name / capture / hevc_mode silently stop
    # being applied.
    #
    # THE MOUSE "STUCK ON THE TOP MONITOR" (September): two things could do it,
    # and both are closed off. Claude/streaming.md has the working-out.
    #   - A game holding the mouse. Every Steam game went fullscreen to HDMI-A-1
    #     until 2026-11-07, and niri lets a game keep the cursor. They open on
    #     DP-2 now (Modules/Desktop/niri.nix).
    #   - Sunshine's virtual absolute mouse, which was blamed at the time. niri
    #     no longer sees it: the udev rule below.
    # Should it ever happen again: Mod+A (the overview) makes a game let go.
    # NOTE it is a USER unit — never `sudo systemctl stop sunshine`.
    services.sunshine = {
      enable = true;
      autoStart = true;
      # Would open the 47989-based set, not ours. See below.
      openFirewall = false;
    };

    # The same ports counted from 48989. The web UI (48990) is left out: pairing
    # is done from Sisyphus itself, or over the tailnet, which is trusted.
    networking.firewall.allowedTCPPorts = [ 48984 48989 49010 ];
    networking.firewall.allowedUDPPorts = [ 48998 48999 49000 ];

    # Don't announce Sunshine on the house network. The TV's one-tap Gaming tile
    # picks its host by POSITION in Moonlight's list (host_id=1, Claude/wolf.md),
    # so a second host turning up there could make it open this desktop instead
    # of Wolf. The phone is added by address, which is needed over Tailscale
    # anyway. Wolf announces itself without avahi, so it isn't affected.
    services.avahi.settings.publish.disable-user-service-publishing = true;

    # Hide Sunshine's ABSOLUTE mouse from niri. It exists for as long as Sunshine
    # runs, and an event on it jumps the cursor straight to a spot on the captured
    # screen. The phone doesn't need it: Moonlight's trackpad mode (its default)
    # moves the separate relative mouse, which is left alone. What this gives up is
    # Moonlight's "remote desktop" mouse mode from another PC.
    # Two names: 2026.914's, and the one builds before it used.
    services.udev.extraRules = ''
      SUBSYSTEM=="input", KERNEL=="event*", ATTRS{name}=="libvirtualhid Mouse (Absolute)|Mouse passthrough (absolute)", ENV{LIBINPUT_IGNORE_DEVICE}="1"
    '';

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
    # EXCEPT port, hevc_mode, output_name and capture, which are always patched back to
    # prevent known regressions (a clash with Wolf, wrong monitor, boot-time portal dialog).
    home-manager.users.${activeUser} = { lib, ... }:
    let
      # The first-run seed. A store file rather than a heredoc in the
      # activation script so it can be installed with `run` (Home Manager's
      # dry-run-aware wrapper), which cannot wrap a redirect.
      seed = pkgs.writeText "sunshine.conf" ''
# Clear of Wolf, which has the default 47989. Every other port is an offset from this.
port = 48989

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

# Stream HDMI-A-1 (1920x1080), not DP-2 (2560x1080 ultrawide): rock found the
# ultrawide's shape made the stream choppy (reconfirmed 2026-12-25). Keep it.
# Use the CONNECTOR NAME, not the numeric index. With `output_name = 1` the
# startup/encoder-probe paths do honour the index and log HDMI-A-1, but the actual
# capture initialiser (the selection made right after CLIENT CONNECTED) ignores it
# and falls back to monitor 0 — so the stream silently showed the ultrawide desktop
# while the logs looked correct. The connector name is honoured by both paths.
# Verify after any change: the "Selected monitor" line AFTER "CLIENT CONNECTED".
output_name = HDMI-A-1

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
            if grep -q "^$1\s*=" "$CONF"; then
              run sed -i "s/^$1\s*=.*/$1 = $2/" "$CONF"
            else
              run sed -i "\$a $1 = $2" "$CONF"
            fi
          }
          enforce port 48989            # clear of Wolf's 47989 — see the top of this file
          enforce hevc_mode 2           # 2 = advertise HEVC Main — Pi 5 hw-decodes it; H.264 would be SOFTWARE
          enforce output_name HDMI-A-1  # connector name — numeric index is ignored by the capture path
          enforce capture wlr           # skip the XDG Portal probe (share-screen dialog on boot)
        fi
      '';
    };
  };
}
