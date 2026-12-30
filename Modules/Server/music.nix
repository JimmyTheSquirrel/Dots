{ ... }: {
  # Asgard — music, all of it in Aurral (port 3001): it finds, downloads, keeps
  # and plays it. Not in Jellyfin, and Tailscale only (rock, 2026-12-30).
  #
  #   a song, an album, an artist   Aurral -> Usenet first, YouTube's sound for
  #   or a Spotify playlist         what Usenet hasn't got -> /data/media/music
  #
  # rock's login is the usual one (admin-username / admin-password in sops),
  # Kit-Kat's is `kitkat` (Secrets/music.yaml).
  # Claude/music.md.
  #
  # Part of `flake.nixosModules.server`: every Modules/Server/*.nix file except
  # home-assistant.nix, marsbar.nix and _lib.nix defines that same module, and the
  # definitions merge. Layout and shared pieces: see default.nix.

  flake.nixosModules.server = { config, pkgs, lib, ... }:
  let
    inherit (import ./_lib.nix { inherit pkgs; }) waitForHttp;
    cfg = config.services.aurral;
    url = "http://127.0.0.1:${toString cfg.port}/api";
    music = "/data/media/music";

    # Dark unless someone picks otherwise (rock, 2026-12-30). Aurral keeps the
    # choice per browser and starts from the browser's own light or dark, with no
    # setting for that. theme.js runs before anything else on the page, so there a
    # browser that has never chosen is given "dark" the way older versions stored
    # it, which this one takes over. The .br and .gz beside it hold the old text.
    dark = pkgs.runCommand pkgs.aurral.name { inherit (pkgs.aurral) version meta passthru; } ''
      cp -r ${pkgs.aurral} $out
      chmod -R u+w $out
      substituteInPlace $out/bin/aurral --replace-fail ${pkgs.aurral} $out
      cd $out/lib/aurral/frontend/dist
      grep -q '"aurralThemeAppearance:v1"' theme.js
      rm -f theme.js.br theme.js.gz
      cat - theme.js > new <<'EOF'
      try {
        if (!["aurralTheme:v2", "aurralTheme", "aurralThemeAppearance:v1"].some((k) => localStorage.getItem(k)))
          localStorage.setItem("aurralThemeAppearance:v1", "dark");
      } catch {}
      EOF
      mv new theme.js
    '';
  in
  {
    services.aurral = {
      enable = true;
      package = dark;
      dataDir = "${config.nixflix.stateDir}/aurral";
      group = "media";
      environment.LIBRARY_FOLDER = music;
      # It is shut in a room of its own and sees nothing else on the disks: this is
      # where SABnzbd leaves a finished download.
      directories = [ "/downloads" ];
    };

    systemd.tmpfiles.rules = [ "d ${cfg.dataDir} 0750 ${cfg.user} media -" ];

    systemd.services.aurral.unitConfig.RequiresMountsFor =
      [ "/data/media" "/data/.state" ];

    # ⚠ mkOptionDefault: nixflix's list for the arrs is this option's default, and
    # an ordinary definition would replace it. At the same priority they join.
    nixflix.usenetClients.sabnzbd.settings.categories = lib.mkOptionDefault [
      { name = "aurral"; dir = "aurral"; priority = 0; pp = 3; script = "None"; }
    ];

    # Aurral's first-run page and its download sources, filled in from sops.
    systemd.services.aurral-setup = {
      description = "Connect Aurral to Prowlarr and SABnzbd";
      after = [ "aurral.service" "prowlarr.service" "sabnzbd.service" ];
      requires = [ "aurral.service" ];
      wantedBy = [ "multi-user.target" ];
      path = [ pkgs.curl pkgs.jq pkgs.coreutils ];
      unitConfig = { StartLimitIntervalSec = 900; StartLimitBurst = 5; };
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        Restart = "on-failure";
        RestartSec = 30;
        LoadCredential = lib.mapAttrsToList (n: s: "${n}:${config.sops.secrets.${s}.path}") {
          user = "admin-username";
          pass = "admin-password";
          kitkat = "music-kit-kat";
          prowlarr = "prowlarr-api-key";
          sabnzbd = "sabnzbd-api-key";
        };
        PrivateTmp = true;
      };
      script = ''
        set -euo pipefail
        umask 077
        # Every body is built by jq from the environment and piped, and the header
        # sits in a file only this unit can see: nothing secret is ever on a
        # command line.
        for c in user pass kitkat prowlarr sabnzbd; do
          export "S_$c=$(cat "$CREDENTIALS_DIRECTORY/$c")"
        done
        head=$(mktemp)
        trap 'rm -f "$head"' EXIT
        post() { curl -sS --fail-with-body --max-time 120 -X POST -H "Content-Type: application/json" "$@" --data-binary @-; }

        ${waitForHttp { name = "Aurral"; url = "${url}/health/live"; }}

        # First run only: the admin account and the folder. After that Aurral
        # answers 403 here, and the sign-in below just works.
        if [ "$(curl -sS "${url}/health/bootstrap" | jq -r .onboardingRequired)" = true ]; then
          jq -n '{authUser: $ENV.S_user, authPassword: $ENV.S_pass, downloadFolderPath: "${music}"}' \
            | post "${url}/onboarding/complete" > /dev/null
          echo "made Aurral's admin account"
        fi

        token=$(jq -n '{username: $ENV.S_user, password: $ENV.S_pass}' | post "${url}/auth/login" | jq -r .token)
        printf 'header = "Authorization: Bearer %s"\n' "$token" > "$head"

        # Kit-Kat's: everything that has to do with the music, and none of Aurral's
        # settings. Made once, so a password changed there stays changed.
        if ! curl -sS --fail-with-body --max-time 60 -K "$head" "${url}/users" | jq -e 'any(.[]; .username == "kitkat")' > /dev/null; then
          jq -n '{username: "kitkat", password: $ENV.S_kitkat, role: "user", permissions: {
            accessPlaylists: true, addArtist: true, addAlbum: true, changeMonitoring: true,
            deleteArtist: true, deleteAlbum: true, deleteTrack: true
          }}' | post -K "$head" "${url}/users" > /dev/null
          echo "made Kit-Kat's account"
        fi

        jq -n '{integrations: {
          prowlarr: { enabled: true, url: "http://127.0.0.1:9696", apiKey: $ENV.S_prowlarr },
          sabnzbd: { enabled: true, url: "http://127.0.0.1:${toString config.nixflix.usenetClients.sabnzbd.settings.misc.port}",
                     apiKey: $ENV.S_sabnzbd, category: "aurral" }
        }}' | post -K "$head" "${url}/settings" > /dev/null
        echo "Aurral is set up"
      '';
    };

    sops.secrets."music-kit-kat" = {
      sopsFile = ../../Secrets/music.yaml;
      key = "kit-kat";
    };
  };
}
