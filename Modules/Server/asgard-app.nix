{ ... }: {
  # ════════════════════════════════════════════════════════════════════════════
  # asgard-app — Asgard's dashboard, http://asgard:8888 (a phone app first)
  # ════════════════════════════════════════════════════════════════════════════
  # Replaced the admin Glance on 2026-12-09: the same port, the same jobs, built
  # as one page with five tabs (Home, Server, House, Eclipse, Lists) and
  # Settings, glass cards over one of its pictures with Rainglass's rain
  # running behind them. Full write-up: Claude/asgard-app.md.
  #
  #   server    Resources/Asgard-App/asgard-app.py   (stdlib Python)
  #   page      Resources/Asgard-App/                (index.html, app.js, app.css,
  #             mux.js, rain.js + rain.fs, minecraft.js/.css, pictures, icon)
  #   shared    Resources/Glance/                    (dash.js, lights.js, eclipse.js,
  #             shopping.js, requests.js, messages.js, cards.css — SHARED with MarsBar,
  #             unchanged)
  #
  # One origin for everything: asgard-app.py serves the page and passes each
  # mount below through to its backend on loopback, so the page needs no CORS
  # entry anywhere (the :8888 entries left _origins.nix with Glance). Every
  # live stream the page holds goes down ONE connection (/app-api/mux), since
  # a browser keeps only six per origin.
  #
  # Tailnet only, like Glance was: 8888 is not in allowedTCPPorts and
  # tailscale0 is trusted. Kit-Kat's grant doesn't reach it — she has MarsBar.
  flake.nixosModules.server = { config, pkgs, lib, ... }:
  let
    port = 8888;
    inventory = import ./_plugs.nix;
    host = builtins.head (lib.splitString "." config.asgard.tailnetFqdn);
    app = ../../Resources/Asgard-App;
    shared = ../../Resources/Glance;

    jellyfinPort = 8096;
    sabPort = 8080; # SABnzbd, via the socat proxy into the Mullvad namespace
    haPort = 8123;

    # Only while minecraft-servers.nix has a server: the drop-down at the foot
    # of Server, its script and minecraft-panel's mount.
    minecraft = lib.any (i: i.enable) (lib.attrValues config.my.minecraft.instances);

    # ── The backends, by the path the page asks for them under ──────────────
    proxy = {
      "/stats-api" = 9552;   # asgard-stats (stats.nix): CPU, memory, drives, streams, SABnzbd
      "/ts-api" = 9553;      # tailscale-status-proxy (network.nix): the tailnet list
      "/eclipse-api" = 9554; # eclipse-control (eclipse.nix): the Eclipse tab
      "/net-api" = 9555;     # network-panel (network.nix): throughput, speed tests
      "/ha" = 9556;          # ha-bridge (home-assistant.nix): lights, plugs, room
      "/shop-api" = 9558;    # shopping-list (shopping.nix)
      "/req-api" = 9561;     # requests-list (requests.nix)
      "/msg-api" = 9562;     # messages (messages.nix): to and from Kit-Kat
    } // lib.optionalAttrs minecraft {
      "/mc-api" = 9559;      # minecraft-panel (minecraft.nix)
    };

    # ── SERVICES — the "13 of 13 up" check and the links under it ───────────
    # One HTTP GET each (anything under 500 is up: a login page's 401, a
    # redirect) every 30 s at most, however many phones are open; each chip
    # opens the service. Was Glance's monitor list. `icon` is a file in
    # Resources/Asgard-App/services/ (its README says where each came from).
    # Add a service HERE, and its icon there.
    services = [
      { title = "Jellyfin";       port = jellyfinPort; icon = "jellyfin.svg";       tab = "Media"; }
      { title = "Jellyseerr";     port = 5055;  icon = "jellyseerr.svg";     tab = "Media"; }
      { title = "Immich";         port = 2283;  icon = "immich.svg";         tab = "Media"; }
      { title = "Audiobookshelf"; port = 13378; icon = "audiobookshelf.svg"; tab = "Media"; }
      { title = "Suwayomi";       port = 4567;  icon = "suwayomi.svg";       tab = "Media"; }
      { title = "Aurral";         port = config.services.aurral.port; icon = "aurral.svg"; tab = "Media"; }
      { title = "RomM";           port = 8085;  icon = "romm.svg";           tab = "Media"; }
      { title = "SABnzbd";        port = sabPort; icon = "sabnzbd.svg";      tab = "Downloads"; }
      { title = "Prowlarr";       port = 9696;  icon = "prowlarr.svg";       tab = "Downloads"; }
      { title = "Sonarr";         port = 8989;  icon = "sonarr.svg";         tab = "Arr"; }
      { title = "Radarr";         port = 7878;  icon = "radarr.svg";         tab = "Arr"; }
      { title = "Bazarr";         port = 6767;  icon = "bazarr.svg";         tab = "Arr"; }
      { title = "Shelfarr";       port = 5056;  icon = "shelfarr.png";       tab = "Arr"; }
      { title = "Free games";     port = 7080;  icon = "free-games.svg";     tab = "Management"; }
      { title = "FileBrowser";    port = 8081;  icon = "filebrowser.svg";    tab = "Management"; }
      # Answers 302 on / until HA's onboarding is finished, which counts as up.
      { title = "Home Assistant"; port = haPort; icon = "home-assistant.svg"; tab = "Management"; }
      # ttyd (ttyd.nix): was Glance's Terminal page, an iframe; a link now.
      { title = "Terminal";       port = 7681;  icon = "terminal.svg";       tab = "Management"; }
    ];

    # ── Electricity ─────────────────────────────────────────────────────────
    # The tariff in $/kWh — REAL, from the GloBird GLOSAVE offer (NSW /
    # Ausgrid). The plan is stepped, not flat:
    #   first 15.00 kWh/day   $0.28600  →  $0.27742 after discounts
    #   balance (>15/day)     $0.31350  →  $0.30410 after discounts
    # "after discounts" = the 1% direct-debit + 2% pay-on-time conditional
    # discounts, which apply to usage AND the daily supply charge.
    #
    # The BALANCE rate is the right one here, because these figures answer
    # "what does this device cost me" — a marginal question. Billing for the
    # 28 days to 24-Aug-2026 averaged 16.81 kWh/day, comfortably over the 15
    # kWh step, so every additional kWh a plug draws is charged at the balance
    # rate. ⚠ If daily household use ever drops below 15 kWh, the marginal rate
    # becomes 0.27742 instead and this should follow it.
    rate = 0.3041;
    # Daily supply charge, $/day, after the same 3% discounts ($0.95700
    # before). Deliberately NOT folded into the rate: it is billed whether or
    # not a single device is plugged in, so it is shown on its own row.
    supplyDaily = 0.92829;

    # ── config.json — what the page needs to know about this house ─────────
    # Generated from _plugs.nix, the one inventory, so a plug or bulb added
    # there appears here with nothing else to edit. Entity ids only — what HA
    # may do with them is ha-bridge's allowlist, not this.
    # The phone app's build, for Settings to offer a newer one (phone-apps.nix).
    phone = import ./_phone-app.nix { inherit pkgs lib; };

    appConfig = pkgs.writeText "asgard-app-config.json" (builtins.toJSON {
      jellyfin = "http://${host}:${toString jellyfinPort}";
      phoneApp = { file = "asgard.apk"; inherit (phone) version code; };
      inherit sabPort rate supplyDaily minecraft;
      cpu = "i5-14400";
      nixos = config.system.nixos.release;
      plugs = map (p: {
        inherit (p) slug entity name sub light power room;
        voltage = "sensor.${p.slug}_voltage";
        current = "sensor.${p.slug}_current";
        energy = "sensor.${p.slug}_total_daily_energy";
        wifi = "sensor.${p.slug}_wifi_signal_percent";
        wifiDb = "sensor.${p.slug}_wifi_signal_db";
        online = "binary_sensor.${p.slug}_status";
      }) inventory.plugs;
      group = { inherit (inventory.group) entity members; };
      bedGroup = { inherit (inventory.bedGroup) entity members; };
      bulbs = map (b: { inherit (b) slug entity name short preset bright powerOn online; }) inventory.bulbs;
      presets = map (p: { inherit (p) name css; }) inventory.presets;
      customChannels = map (c: { inherit (c) key entity label defaultValue; }) inventory.customChannels;
      inherit (inventory) customName restoreState defaultBrightness room;
    });

    # The home-screen icons a phone wants as PNG, from the one SVG.
    icons = pkgs.runCommand "asgard-app-icons" { nativeBuildInputs = [ pkgs.librsvg ]; } ''
      mkdir -p $out
      for s in 192 512; do
        rsvg-convert -w $s -h $s ${app + "/icon.svg"} -o $out/icon-$s.png
      done
    '';

    # ── What the server hands out ───────────────────────────────────────────
    # A linkFarm in the store; asgard-app.py serves it with an ETag and
    # `no-cache`, so a deploy is never hidden behind a cached copy.
    own = [
      "index.html" "app.js" "app.css" "mux.js" "rain.js" "rain.fs"
      "manifest.webmanifest" "icon.svg" "yggdrasil.png"
      "minecraft.css"
    ] ++ lib.optionals minecraft [ "minecraft.js" ];
    fromShared = [ "dash.js" "lights.js" "eclipse.js" "shopping.js" "requests.js" "messages.js" "cards.css" ];
    www = pkgs.linkFarm "asgard-app" (
      lib.genAttrs own (n: app + "/${n}")
      // lib.genAttrs fromShared (n: shared + "/${n}")
      // {
        "config.json" = appConfig;
        # The Services card's logos (services/README.md), the folder whole.
        "services" = app + "/services";
        # The pictures to pick from (app.js THEMES), the folder whole.
        "walls" = app + "/walls";
        "icon-192.png" = "${icons}/icon-192.png";
        "icon-512.png" = "${icons}/icon-512.png";
        # The Android app, signed on this machine by phone-apps.nix (a 404
        # until that has run once).
        "asgard.apk" = "/var/lib/phone-apps/asgard.apk";
        # Orbitron for the titles; Dancing Script is cards.css's handwritten
        # list headings (its @font-face is relative to cards.css).
        "fonts/orbitron-medium.ttf" = "${pkgs.orbitron}/share/fonts/truetype/Orbitron Medium.ttf";
        "fonts/dancing-script-bold.ttf" = "${pkgs.dancing-script}/share/fonts/truetype/DancingScript-Bold.ttf";
      });
  in
  {
    # The Android app (phone-apps.nix): this page in its own window.
    my.phoneApps.asgard = {
      id = "home.asgard.app";
      label = "Asgard";
      url = "http://${host}:${toString port}/";
      # For a phone whose lookups miss the short name (rock's, 2026-12-24).
      # A re-key changes the address: bump _phone-app.nix's `code` with it.
      tailnetName = config.asgard.tailnetFqdn;
      address = config.asgard.tailnetIp;
      place = "Asgard";
      hint = "Your phone reaches Asgard through Tailscale. Check it's on, then try again.";
      bg = "#0e1719";      # Cove, the first picture (app.js THEMES)
      accent = "#a9c7c1";
      onAccent = "#14302c";
      icon = app + "/icon.svg";
      # Message notifications: the same spellings as app.js gives messages.js.
      who = "Rock";
      them = "Kit-Kat";
      call = "My Honey ❤️";   # what the notifications call them, like the chat
    };

    systemd.services.asgard-app = {
      description = "Asgard's dashboard (the phone app) on :${toString port}";
      after = [ "network.target" ];
      wantedBy = [ "multi-user.target" ];
      # systemctl, for the containers' state on the Services card.
      path = [ config.systemd.package ];
      environment = {
        APP_PORT = toString port;
        APP_DIR = "${www}";
        APP_PROXY = builtins.toJSON proxy;
        APP_SERVICES = builtins.toJSON services;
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
        # AF_UNIX for systemctl's D-Bus call (read-only: list-units).
        RestrictAddressFamilies = [ "AF_UNIX" "AF_INET" "AF_INET6" ];
        LockPersonality = true;
        SystemCallArchitectures = "native";
      };
    };
  };
}
