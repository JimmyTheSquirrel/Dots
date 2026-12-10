{ ... }: {
  # Asgard — the Eclipse control endpoint: the JSON API + live event stream
  # behind the dashboard's Eclipse tab and MarsBar's TV card, driving the LibreELEC TV
  # box over SSH. See Claude/eclipse.md.
  #
  # Part of `flake.nixosModules.server`: every Modules/Server/*.nix file except
  # home-assistant.nix, marsbar.nix and _lib.nix defines that same module, and the
  # definitions merge. Layout and shared pieces: see default.nix.

  flake.nixosModules.server = { config, pkgs, lib, ... }:
  let
    inherit (config.asgard) lanInterface;
  in
  {

    # Eclipse control endpoint — status JSON, /events (SSE) and the /act/ verbs.
    # The dashboard draws its Eclipse tab natively from /events
    # (Resources/Glance/eclipse.js, shared with MarsBar); it used to iframe a
    # page this served.
    # Drives the LibreELEC TV box (100.80.62.3) over SSH.
    #
    # SSH not Kodi JSON-RPC on purpose: the headline action is "restart Kodi when
    # it has wedged", and a wedged Kodi cannot answer its own API. Kodi's HTTP
    # server is disabled on Eclipse anyway. See Claude/eclipse.md.
    # LAN data sink for the Eclipse speed test, scoped to the LAN interface.
    #
    # The panel itself (9554) stays OFF the LAN deliberately — it carries every
    # /act/ verb including `reboot`, and tailscale0 being a trustedInterface is
    # what keeps it reachable to us and nobody else. 9557 serves a zero-filled
    # payload and nothing else (SpeedtestHandler in eclipse-control.py), so the
    # worst anything on the wifi can do with it is waste bandwidth.
    #
    # Needed because a LAN speed test has to talk to a LAN-reachable port: the
    # test used to always run over Tailscale and reported ~19 Mbps of WireGuard
    # overhead even with Jellyfin in LAN mode.
    networking.firewall.interfaces.${lanInterface}.allowedTCPPorts = [ 9557 ];

    systemd.services.eclipse-control = {
      description = "Eclipse (LibreELEC) control endpoint for the dashboards";
      # `after` network-online.target alone orders against a target nothing
      # has pulled in — NixOS warns about exactly that — so want it as well.
      after = [ "network-online.target" "tailscaled.service" ];
      wants = [ "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      path = [ pkgs.openssh ];
      environment = {
        ECLIPSE_HOST = "100.80.62.3";
        ECLIPSE_KEY = config.sops.secrets."eclipse-ssh-key".path;
        ECLIPSE_PORT = "9554";
        # The dashboards allowed to call /act/* cross-origin (comma-separated).
        # Generated from the same list ha-bridge uses, so the backends cannot
        # drift apart — see Modules/Server/_origins.nix.
        DASH_ORIGINS = lib.concatStringsSep "," (import ./_origins.nix config.asgard);
        # wolf-bridge on Sisyphus (Modules/Gaming/wolf.nix): the Eclipse page's
        # "Streams" card lists Wolf's sessions and can end a stuck one. The
        # bridge answers only Asgard's tailnet IP, so this proxies it.
        WOLF_BRIDGE_URL = "http://sisyphus:9560";
        # "On the TV": Jellyfin's session list, filtered to the Kodi addon.
        JELLYFIN_URL = "http://127.0.0.1:8096";
        # The Jellyfin user Eclipse's Kodi addon logs in as (Caitlin). The
        # subtitle default is a per-USER server setting, and it has to be the
        # server's: jellyfin-kodi runs set_audio_subs() ~2s into every playback
        # and calls showSubtitles(False) when no track resolves, so anything set
        # on the Kodi side is overwritten on every single play. Not a secret —
        # an internal Jellyfin GUID, same class as the library ids already in
        # eclipse-control.py. See Claude/eclipse.md.
        #
        # ⚠️ This setting only reaches the screen because of
        # Resources/Eclipse-Box/patches/patch_subs.py (2026-11-21). Unpatched,
        # the addon discards the server's DefaultSubtitleStreamIndex before
        # applying it and turns subtitles OFF on every play, so this toggle
        # looks ignored. The patch is clobbered by every addon update — both
        # dashboards can put it back with "Repair subtitles" on the Eclipse card.
        #
        # ⛔ Leave SubtitleLanguagePreference on "No preference". An empty list
        # is Jellyfin's match-anything wildcard; setting "eng" is STRICTER and
        # hides subtitles on releases whose track has no language tag.
        JELLYFIN_TV_USER = "b725e6a692f44fcd83e104b333f97319";
        # The patch itself, for the dashboards' "Repair subtitles" button
        # (act_subs_patch in eclipse-control.py). It is piped to the Pi over ssh
        # and run there, like ECLIPSE_NET_SCRIPT below, so the copy that runs is
        # always this repo's and nothing stale is left on the Pi. Being a store
        # path, a `git add`-ed edit to the patch reaches the Pi on next rebuild.
        ECLIPSE_SUBS_PATCH = "${../../Resources/Eclipse-Box/patches/patch_subs.py}";
        # The Network card's cable ⇄ Wi-Fi switch: sent to the Pi over ssh and
        # run there, detached, because the link it changes is the one ssh rides.
        # It puts things back by itself if the Pi can't get online. Nothing is
        # installed on the Pi for it. See Claude/eclipse.md → Network.
        ECLIPSE_NET_SCRIPT = "${../../Resources/Eclipse-Control/eclipse-net.sh}";
      };
      serviceConfig = {
        ExecStart = "${pkgs.python3}/bin/python3 ${../../Resources/Eclipse-Control/eclipse-control.py}";
        Restart = "always";
        RestartSec = 5;
        # Home for the SSH ControlMaster socket (the script reads
        # $RUNTIME_DIRECTORY): systemd creates /run/eclipse-control at start and
        # removes it at stop, so a socket can never outlive the unit or be
        # pre-created by anyone else. Without it the script falls back to a
        # mkdtemp() under /tmp. 0700 because whoever can reach that socket can
        # run commands on the Pi without the key.
        RuntimeDirectory = "eclipse-control";
        RuntimeDirectoryMode = "0700";
        # /var/lib/eclipse-control ($STATE_DIRECTORY): the names we give
        # Bluetooth devices ("Rock's pad"), ctl-names.json. Kept on Asgard, not
        # the Pi — so both dashboards share them and no typed name ever reaches
        # the Pi's root shell. Runtime state like a pairing, not config.
        StateDirectory = "eclipse-control";
        StateDirectoryMode = "0700";
        # For "On the TV" — read from $CREDENTIALS_DIRECTORY, never a shared path.
        LoadCredential = [ "jellyfin-api-key:${config.sops.secrets."jellyfin-api-key".path}" ];
      };
    };

    # Private half of the dedicated Asgard→Eclipse key. Public half lives in
    # Eclipse's /storage/.ssh/authorized_keys (imperative — see Claude/eclipse.md).
    sops.secrets."eclipse-ssh-key"          = { mode = "0400"; };

  };
}
