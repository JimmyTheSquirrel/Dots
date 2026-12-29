{ ... }: {
  # Asgard — the free-games claimer (port 7080): signs in to Epic, Amazon Prime
  # Gaming, GOG and Steam once a day and takes whatever is free. The page has what
  # it got, who is still signed in, and the browser itself for when a shop asks
  # for a code or a captcha.
  #
  # ⚠ It is a bot using rock's own shop accounts, which the shops' terms don't
  # allow. rock's call (2026-12-28).
  #
  # Part of `flake.nixosModules.server`: every Modules/Server/*.nix file except
  # home-assistant.nix, marsbar.nix and _lib.nix defines that same module, and the
  # definitions merge. Layout and shared pieces: see default.nix.

  flake.nixosModules.server = { config, pkgs, lib, ... }:
  let
    port = 7080;
    # On the 8TB: it holds the signed-in browser, and signing in again is what
    # brings the captchas, so a reinstall should not start over.
    data = "${config.nixflix.stateDir}/free-games";
    uid = 7080;

    # sops name -> the variable the claimer reads. "" in Secrets/logins.yaml is a
    # shop it won't sign in to by itself; you can still do that on the page.
    logins = {
      "free-games/epic/email" = "EG_EMAIL";
      "free-games/epic/password" = "EG_PASSWORD";
      "free-games/epic/otp-key" = "EG_OTPKEY";
      "free-games/amazon/email" = "PG_EMAIL";
      "free-games/amazon/password" = "PG_PASSWORD";
      "free-games/amazon/otp-key" = "PG_OTPKEY";
      "free-games/gog/email" = "GOG_EMAIL";
      "free-games/gog/password" = "GOG_PASSWORD";
      "free-games/steam/email" = "STEAM_EMAIL";
      "free-games/steam/password" = "STEAM_PASSWORD";
    };

    # The tailnet address only exists once tailscaled is up; at boot podman would
    # fail on it and systemd give up after its quick retries.
    waitForTailnet = pkgs.writeShellApplication {
      name = "free-games-wait-for-tailnet";
      runtimeInputs = with pkgs; [ coreutils iproute2 ];
      text = ''
        for _ in $(seq 1 120); do
          addrs=$(ip -4 -o addr show)
          case "$addrs" in *" inet ${config.asgard.tailnetIp}/"*) exit 0 ;; esac
          sleep 1
        done
        echo "the tailnet address ${config.asgard.tailnetIp} never appeared; is tailscaled up?" >&2
        exit 1
      '';
    };
  in
  {
    virtualisation.oci-containers.containers.free-games = {
      # feldorn/free-games-claimer, the maintained fork of vogler's. Pinned by
      # digest: this holds shop passwords, so it only ever changes when someone
      # changes this line. This is 2026-12-29's build. To move it on, read the
      # changelog, then take the digest of a dated tag:
      #   skopeo inspect --raw docker://ghcr.io/feldorn/free-games-claimer:YYYYMMDD | sha256sum
      image = "ghcr.io/feldorn/free-games-claimer@sha256:c7ae17fddb36caafaadabb327fbff45651e14e3d341c954a9805a08e1c9de042";
      # ⚠ Never plain "7080:7080": podman's ports go round the NixOS firewall, so
      # that would open it to the whole house. Loopback is for the app's check.
      ports = [
        "127.0.0.1:${toString port}:7080"
        "${config.asgard.tailnetIp}:${toString port}:7080"
      ];
      volumes = [ "${data}:/fgc/data" ];
      environmentFiles = [ config.sops.templates."free-games.env".path ];
      environment = {
        TZ = config.time.timeZone;
        LANG = "en_AU.UTF-8";
        PUID = toString uid;
        PGID = toString uid;
        # Early evening, when someone is around if a shop wants a captcha. Epic's
        # weekly game changes at 2 or 3 am on Fridays here.
        START_TIME = "18:30";
        START_JITTER = "25";
        # Only free games. These two would play Microsoft's points scheme.
        MS_ACTIVE = "0";
        MS_MOBILE_ACTIVE = "0";
      };
      # Its browser crashes on podman's 64 MB of shared memory.
      extraOptions = [ "--shm-size=512m" ];
    };

    systemd.services.podman-free-games = {
      after = [ "tailscaled.service" ];
      wants = [ "tailscaled.service" ];
      unitConfig.RequiresMountsFor = [ "/data/.state" ];
      serviceConfig.ExecStartPre = lib.mkBefore [ "${waitForTailnet}/bin/free-games-wait-for-tailnet" ];
    };

    systemd.tmpfiles.rules = [ "d ${data} 0700 ${toString uid} ${toString uid} -" ];

    sops.secrets = lib.mapAttrs (n: _: {
      sopsFile = ../../Secrets/logins.yaml;
      key = n;
    }) logins;
    sops.templates."free-games.env" = {
      content = lib.concatStrings (lib.mapAttrsToList
        (n: var: "${var}=${config.sops.placeholder.${n}}\n") logins)
        # The page can see the shops' signed-in browser, so it asks for a
        # password: the same one as everything else here.
        + "PANEL_PASSWORD=${config.sops.placeholder."admin-password"}\n";
      restartUnits = [ "podman-free-games.service" ];
    };
  };
}
