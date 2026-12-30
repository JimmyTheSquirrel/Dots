{ ... }: {
  # ══════════════════════════════════════════════════════════════════════════
  # MarsBar — Kit-Kat's dashboard, http://marsbar:1111 (a phone app first)
  #
  # Since 2026-12-10 it is an app like rock's (asgard-app.nix): five tabs —
  # Home, Lights, Shopping, Eclipse, Requests — and Settings, in the "Night
  # garden" look she picked: glass cards over a night sky, a vine along the
  # top, fireflies and a butterfly. It replaced the `glance-marsbar` Glance.
  # Full write-up: Claude/marsbar.md.
  #
  #   server   Resources/Asgard-App/asgard-app.py   (rock's app's server, the
  #            same file: static files + the one-connection stream mux)
  #   page     Resources/MarsBar-App/               (index.html, app.js, app.css,
  #            garden/, icon)
  #   shared   Resources/Glance/                    (dash.js, lights.js, eclipse.js,
  #            net.js, shopping.js, requests.js, messages.js, cards.css — SHARED with rock's
  #            app, unchanged) + Resources/Asgard-App/mux.js
  #
  # Lives on its OWN tailnet node (`marsbar`), not on Asgard's. That is the whole
  # point: MagicDNS names come from machines, not services, so `marsbar:1111`
  # requires a machine called marsbar — and running one buys real isolation as a
  # side effect. A Tailscale ACL granting only `marsbar:*` cannot reach a single
  # Asgard port, because they are different nodes with different IPs.
  #
  # Traffic path:
  #   her browser ──► marsbar:1111 ──► tailscaled (userspace netstack)
  #                                      ├── /              → 127.0.0.1:8890  the app
  #                                      ├── /ha/*          → 127.0.0.1:9556  ha-bridge
  #                                      ├── /eclipse-api/* → 127.0.0.1:9554  eclipse-control
  #                                      ├── /net-api/*     → 127.0.0.1:9555  network-panel
  #                                      ├── /shop-api/*    → 127.0.0.1:9558  shopping-list
  #                                      ├── /req-api/*     → 127.0.0.1:9561  requests-list
  #                                      └── /msg-api/*     → 127.0.0.1:9562  messages
  #
  # Her taps go straight down those mounts to the backends. Her STREAMS go to
  # the app (/app-api/mux, under `/`), which opens each one on loopback through
  # the same ports (APP_PROXY below) and sends them all down one connection —
  # a browser keeps six to an origin, and six streams would starve her taps.
  #
  # Only the app binds loopback-only. The other six are shared with rock's
  # app and with tools that call them over the tailnet (`requests` on
  # Sisyphus), so they listen on 0.0.0.0 — kept off the LAN by the firewall
  # (none of their ports is in allowedTCPPorts; only tailscale0 is trusted).
  # Nothing here opens a port either: the serve proxy terminates inside
  # tailscaled, so the LAN and even Asgard's own tailnet node cannot reach it.
  # ══════════════════════════════════════════════════════════════════════════
  flake.nixosModules.marsbar = { config, pkgs, lib, ... }:
  let
    appPort = 8890;    # loopback-only: the app (was the Glance's port)
    servePort = 1111;  # the port she actually types: marsbar:1111
    bridgePort = 9556; # ha-bridge from Modules/Server/home-assistant.nix
    eclipsePort = 9554; # eclipse-control from Modules/Server/eclipse.nix (drives the Pi over SSH)
    netPort = 9555;     # network-panel from Modules/Server/network.nix (Asgard's live throughput)
    shopPort = 9558;    # shopping-list from Modules/Server/shopping.nix (the list you share)
    reqPort = 9561;     # requests-list from Modules/Server/requests.nix (her requests for rock)
    msgPort = 9562;     # messages from Modules/Server/messages.nix (the little messages to rock)

    tsDir = "/run/tailscale-marsbar";
    tsSocket = "${tsDir}/tailscaled.sock";
    ts = "${pkgs.tailscale}/bin/tailscale --socket=${tsSocket}";

    inventory = import ./_plugs.nix;
    page = ../../Resources/MarsBar-App;
    shared = ../../Resources/Glance;

    # ── config.json — her lights and links ─────────────────────────────────
    # Generated from Modules/Server/_plugs.nix — the same inventory that builds
    # ha-bridge's ALLOWED set and the HA group, so a lamp drawn here can never
    # be one the bridge refuses, and Asgard's and Eclipse's relays (`light =
    # false`) can never be drawn here at all. The bridge is still the real
    # boundary: a switch only draws something, the bridge decides whether it
    # does anything (403 otherwise). Names are hers where `her` gives one.
    #
    # The Lights tab is the SAME set of controls as rock's House tab, against
    # the same data-ha-* contract in lights.js — ⚠ add a control to one and it
    # goes in the other (Resources/Asgard-App/app.js → buildHouse,
    # Resources/MarsBar-App/app.js → buildLights).
    herName = x: x.her.name or x.name;
    # Her phone app's build, for Settings to offer a newer one (phone-apps.nix).
    phone = import ./_phone-app.nix { inherit pkgs lib; };
    appConfig = pkgs.writeText "marsbar-app-config.json" (builtins.toJSON {
      phoneApp = { file = "marsbar.apk"; inherit (phone) version code; };
      # Her ACL grant has to reach these on Asgard (see the Shelfarr note).
      links = {
        jellyfin = "http://asgard:8096";
        jellyseerr = "http://asgard:5055";
        # Music (Claude/music.md), added 2026-12-30: port 3001, and her own login.
        aurral = "http://asgard:3001";
        # Books, added 2026-11-14. Shelfarr is the Jellyseerr-for-books: she
        # searches a title, requests it, Prowlarr finds it, SABnzbd fetches
        # it and Audiobookshelf serves it.
        #
        # ⚠⚠ THE LINK IS NOT THE GATE. Her reachability is a Tailscale ACL
        # grant, which does NOT live in this repo: port 5056 has to be in it
        # (the Tailscale admin console) or this link simply dead-ends, with
        # nothing in the config to explain why.
        #
        # ⚠ Shelfarr also needs HER OWN account: `books-setup.service` writes
        # Setting rows only and never creates a User, so accounts are made by
        # hand at http://asgard:5056/session/new. See Claude/server-info.md →
        # "The Shelfarr login is not declarative". ⚠ `auto_approve_requests`
        # is still false, so a NON-admin request parks awaiting approval.
        shelfarr = "http://asgard:5056";
      };
      group = { inherit (inventory.group) entity members; name = herName inventory.group; };
      bedGroup = { inherit (inventory.bedGroup) entity members; name = herName inventory.bedGroup; };
      lights = map (p: {
        inherit (p) entity power room;
        name = herName p;
        online = "binary_sensor.${p.slug}_status";
      }) inventory.lights;
      bulbs = map (b: {
        inherit (b) entity preset bright powerOn online room;
        name = herName b;
        short = b.her.short or b.short;
        wifi = "sensor.${b.slug}_wifi_signal_percent";
      }) inventory.bulbs;
      presets = map (p: { inherit (p) name css; }) inventory.presets;
      customChannels = map (c: { inherit (c) key entity label defaultValue; }) inventory.customChannels;
      inherit (inventory) customName restoreState defaultBrightness;
      # Home's lights until she picks her own (`her.home` in _plugs.nix).
      home = map (x: x.entity) (builtins.filter (x: x.her.home or false) ([ inventory.group ] ++ inventory.lights ++ [ inventory.bedGroup ] ++ inventory.bulbs));
    });

    # The home-screen icons a phone wants as PNG, from the one SVG.
    icons = pkgs.runCommand "marsbar-app-icons" { nativeBuildInputs = [ pkgs.librsvg ]; } ''
      mkdir -p $out
      for s in 192 512; do
        rsvg-convert -w $s -h $s ${page + "/icon.svg"} -o $out/icon-$s.png
      done
    '';

    # ── What the server hands out ───────────────────────────────────────────
    # A linkFarm in the store; asgard-app.py serves it with an ETag and
    # `no-cache`, so a deploy is never hidden behind a cached copy.
    own = [ "index.html" "app.js" "app.css" "manifest.webmanifest" "icon.svg" ];
    fromShared = [ "dash.js" "lights.js" "eclipse.js" "net.js" "shopping.js" "requests.js" "messages.js" "cards.css" ];

    # The heading fonts she can pick (Settings → Headings), and the handwriting
    # of Home's date and the shopping card's headings (cards.css's @font-face
    # is relative to it, the same path). Found by NAME: the packages do not
    # agree on a folder (Quicksand is in share/fonts/quicksand on 26.05,
    # share/fonts/truetype on unstable), and a linkFarm entry pointing at a
    # file that isn't there builds fine and serves a 404 — this fails instead.
    fonts = pkgs.runCommand "marsbar-app-fonts" { } ''
      mkdir -p $out
      take() {
        f=$(find "$1" -name "$2" -print -quit)
        [ -n "$f" ] || { echo "no $2 in $1" >&2; exit 1; }
        install -m444 "$f" "$out/$3"
      }
      take ${pkgs.dancing-script}/share/fonts DancingScript-Bold.ttf dancing-script-bold.ttf
      take ${pkgs.quicksand}/share/fonts Quicksand-Bold.ttf quicksand-bold.ttf
      take ${pkgs.fraunces}/share/fonts Fraunces72pt-SemiBold.ttf fraunces-semibold.ttf
    '';
    # The drawn skies and every theme's vine and blossom, plus the fancier vines
    # (Settings → The garden), which vines.py draws in each theme's colours.
    garden = pkgs.runCommand "marsbar-app-garden" { nativeBuildInputs = [ pkgs.python3 ]; } ''
      mkdir -p $out
      cp ${page + "/garden"}/*.svg $out/
      python3 ${page + "/vines.py"} ${page + "/garden"} $out
    '';
    www = pkgs.linkFarm "marsbar-app" (
      lib.genAttrs own (n: page + "/${n}")
      // lib.genAttrs fromShared (n: shared + "/${n}")
      // {
        "mux.js" = ../../Resources/Asgard-App/mux.js;
        # Her picture themes are the same files as rock's.
        "walls" = ../../Resources/Asgard-App/walls;
        "garden" = garden;
        "config.json" = appConfig;
        "icon-192.png" = "${icons}/icon-192.png";
        "icon-512.png" = "${icons}/icon-512.png";
        "fonts" = fonts;
        # Her Android app, signed on Asgard by phone-apps.nix (a 404 until
        # that has run once). Her grant reaches it: it is on marsbar:1111.
        "marsbar.apk" = "/var/lib/phone-apps/marsbar.apk";
      });

    # Her streams, opened by the app on loopback and carried down one
    # connection (/app-api/mux). The same paths as the serve mounts below.
    proxy = {
      "/ha" = bridgePort;
      "/eclipse-api" = eclipsePort;
      "/net-api" = netPort;
      "/shop-api" = shopPort;
      "/req-api" = reqPort;
      "/msg-api" = msgPort;
    };
  in {
    # Her Android app (phone-apps.nix, in nixosModules.server — which every
    # host with MarsBar has): this page in its own window. The url is the one
    # she types; serve routes on the Host header, so it must be the name.
    my.phoneApps.marsbar = {
      id = "home.asgard.marsbar";
      label = "MarsBar";
      url = "http://marsbar:${toString servePort}/";
      # Her full name too, for a phone whose lookups miss the short one; no
      # `address`, which serve would not answer to.
      tailnetName = "marsbar.${lib.concatStringsSep "." (lib.tail (lib.splitString "." config.asgard.tailnetFqdn))}";
      # What Watch links to is on Asgard: it opens inside the app, with a way back.
      beside = "asgard";
      besideName = config.asgard.tailnetFqdn;
      place = "MarsBar";
      hint = "MarsBar lives on Asgard at home, and your phone reaches it through Tailscale. Check it's on, then try again.";
      bg = "#121014";      # Lavender, her own (app.js THEMES)
      accent = "#ca99f5";
      onAccent = "#24152f";
      icon = page + "/icon.svg";
      # Message notifications: the same spellings as app.js gives messages.js.
      who = "Kit-Kat";
      them = "Rock";
      call = "My Honey ❤️";   # what the notifications call them, like the chat
    };

    # ── The app ─────────────────────────────────────────────────────────────
    # Its own unit and its own files, so her dashboard cannot be broken by an
    # edit to rock's page. Loopback only: tailscaled-marsbar's serve proxy is
    # the one way in, and it connects from 127.0.0.1. No APP_SERVICES, so the
    # server's service check (and the names of Asgard's containers) is not
    # there at all.
    systemd.services.marsbar-app = {
      description = "MarsBar, Kit-Kat's dashboard (the phone app) on 127.0.0.1:${toString appPort}";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      environment = {
        APP_PORT = toString appPort;
        APP_HOST = "127.0.0.1";
        APP_CLIENTS = "127.0.0.0/8,::1/128";
        APP_DIR = "${www}";
        APP_PROXY = builtins.toJSON proxy;
      };
      serviceConfig = {
        ExecStart = "${pkgs.python3}/bin/python3 ${../../Resources/Asgard-App/asgard-app.py}";
        DynamicUser = true;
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

    # ── Second tailscaled: the `marsbar` node ───────────────────────────────
    # userspace-networking means no second TUN device and no routing tangle with
    # the host's own tailscale0 — connections terminate inside this daemon and are
    # proxied to loopback by `tailscale serve`.
    #
    # --port=0 picks a random WireGuard port so it cannot collide with the main
    # tailscaled on 41641.
    #
    # --statedir (a DIRECTORY), not --state (a file): tailscaled needs a var root to
    # store provisioned TLS certs in, and with only --state it has none — `tailscale
    # cert` fails "500 Internal Server Error: no TailscaleVarRoot" and every HTTPS
    # handshake dies with a TLS internal error. The node identity is unaffected, since
    # tailscaled looks for tailscaled.state inside the statedir, which is where the
    # existing file already lives.
    #
    # That failure is nastier than it sounds: Brave upgrades http:// to https:// by
    # default (Chrome does not), so a broken HTTPS endpoint makes the dashboard
    # unreachable in Brave while still working fine in Chrome.
    systemd.services.tailscaled-marsbar = {
      description = "tailscaled for the marsbar node";
      wantedBy = [ "multi-user.target" ];
      after = [ "network-online.target" ];
      wants = [ "network-online.target" ];
      serviceConfig = {
        ExecStart = ''
          ${pkgs.tailscale}/bin/tailscaled \
            --statedir=/var/lib/tailscale-marsbar \
            --socket=${tsSocket} \
            --tun=userspace-networking \
            --port=0
        '';
        RuntimeDirectory = "tailscale-marsbar";
        RuntimeDirectoryMode = "0700";
        StateDirectory = "tailscale-marsbar";
        StateDirectoryMode = "0700";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };

    # ── Join the tailnet + publish the serve proxy ──────────────────────────
    systemd.services.marsbar-tailscale-up = {
      description = "Authenticate the marsbar node and publish its serve config";
      wantedBy = [ "multi-user.target" ];
      after = [ "tailscaled-marsbar.service" "marsbar-app.service" ];
      requires = [ "tailscaled-marsbar.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        set -eu

        # tailscaled creates its socket a beat after the unit starts.
        for _ in $(seq 1 60); do
          [ -S ${tsSocket} ] && break
          sleep 1
        done

        state=$(${ts} status --json 2>/dev/null | ${pkgs.jq}/bin/jq -r '.BackendState' 2>/dev/null || echo Unknown)
        if [ "$state" != "Running" ]; then
          # --accept-dns=false is LOAD-BEARING: without it this second daemon
          # fights the host's primary tailscaled over /etc/resolv.conf and can
          # break DNS for every service on Asgard.
          ${ts} up \
            --hostname=marsbar \
            --authkey="file:/run/secrets/tailscale-auth-key" \
            --accept-dns=false \
            --accept-routes=false
        fi

        # Idempotent — serve config is persisted in this node's state.
        ${ts} serve --bg --http=${toString servePort} http://127.0.0.1:${toString appPort}

        # ha-bridge, for the light tiles. Plain HTTP reverse proxy, and that is
        # enough for its /events stream too: serve is a Go ReverseProxy, which
        # flushes text/event-stream responses immediately instead of buffering
        # them, and the bridge pings every 15s so the stream is never idle.
        ${ts} serve --bg --http=${toString servePort} --set-path=/ha http://127.0.0.1:${toString bridgePort}

        # Eclipse TV-box API, same trick as /ha — proxied onto this origin so she
        # never needs a grant on asgard:9554.
        #
        # ⚠ The mount path MUST NOT collide with a path of the app's own. This
        # was `/eclipse`, and when the old Glance page took the slug `eclipse`
        # the serve proxy shadowed it: /eclipse returned the raw, unthemed
        # control panel instead of her page, and that panel — loaded without
        # its trailing slash — resolved its relative fetch('status') to
        # /status, so it showed "cannot reach eclipse-control". Two bugs from
        # one name clash. Keep API mounts on an `-api` suffix no page will take.
        ${ts} serve --bg --http=${toString servePort} --set-path=/eclipse-api http://127.0.0.1:${toString eclipsePort}

        # Live network throughput (Asgard's enp3s0), for the read-only card on
        # her Eclipse tab. Same `-api` suffix rule as above.
        ${ts} serve --bg --http=${toString servePort} --set-path=/net-api http://127.0.0.1:${toString netPort}

        # The shared shopping list + recipes (Modules/Server/shopping.nix): its
        # /events stream and its writes, on her origin like the others.
        ${ts} serve --bg --http=${toString servePort} --set-path=/shop-api http://127.0.0.1:${toString shopPort}

        # Her requests list (Modules/Server/requests.nix), the same way.
        ${ts} serve --bg --http=${toString servePort} --set-path=/req-api http://127.0.0.1:${toString reqPort}

        # The little messages to and from rock (Modules/Server/messages.nix).
        ${ts} serve --bg --http=${toString servePort} --set-path=/msg-api http://127.0.0.1:${toString msgPort}

        # HTTP ONLY — deliberately no HTTPS/443 here.
        #
        # An HTTPS endpoint was tried (for a secure context, so Chrome would drop the
        # address strip it pins on installed PWAs served over HTTP) and then removed,
        # because it broke Brave outright: Brave upgrades http:// to https:// by default
        # but KEEPS THE PORT, so http://marsbar:1111 became https://marsbar:1111 — a port
        # with no TLS listener — while Chrome, which does not upgrade, kept working.
        # Serving TLS on 1111 would not fix that either: the cert is issued for
        # marsbar.<tailnet>.ts.net, so an https://marsbar:1111 URL fails name validation.
        #
        # If HTTPS is ever revisited, the working URL is the FQDN on 443 with no port
        # (https://marsbar.<tailnet>.ts.net), the ACL grant needs tcp:443, and teardown
        # must be explicit — `tailscale serve --https=443 off` — because serve config is
        # persisted in node state and deleting these lines does NOT remove it.
      '';
    };
  };
}
