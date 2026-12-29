{ ... }: {
  # Asgard — Bazarr (port 6767): finds subtitles for what Sonarr and Radarr have,
  # and saves them beside the videos, where Jellyfin and the TV pick them up.
  #
  # Part of `flake.nixosModules.server`: every Modules/Server/*.nix file except
  # home-assistant.nix, marsbar.nix and _lib.nix defines that same module, and the
  # definitions merge. Layout and shared pieces: see default.nix.

  flake.nixosModules.server = { config, pkgs, lib, ... }:
  let
    inherit (import ./_lib.nix { inherit pkgs; }) waitForHttp;
    cfg = config.services.bazarr;
    url = "http://127.0.0.1:${toString cfg.settings.general.port}";

    # The one language profile: plain English, one subtitle per video. Bazarr
    # counts an English track already inside the file as having it, so it only
    # goes looking for what has none.
    profile = [{
      profileId = 1;
      name = "English";
      cutoff = null;
      items = [{
        id = 1;
        language = "en";
        forced = "False";
        hi = "False";
        audio_exclude = "False";
        audio_only_include = "False";
      }];
      mustContain = [ ];
      mustNotContain = [ ];
      originalFormat = false;
      tag = null;
    }];

    # Where it looks. The first reads the tracks inside the video itself; the
    # rest need no account. opensubtitles.com is by far the biggest, and is added
    # once there is a login for it in Secrets/logins.yaml.
    providers = [
      "embeddedsubtitles"
      "gestdown"
      "yifysubtitles"
      "tvsubtitles"
      "animetosho"
    ];
  in
  {
    services.bazarr = {
      enable = true;
      # On the 8TB with the other arrs' databases, so a reinstall keeps it.
      dataDir = "${config.nixflix.stateDir}/bazarr";
      # It writes into Sonarr's and Radarr's folders.
      group = "media";
      # Its default, "*", also wants IPv6 and gives up on a box without it.
      settings.general.ip = "0.0.0.0";
    };

    systemd.services.bazarr = {
      unitConfig.RequiresMountsFor = [ "/data/media" "/data/.state" ];
      # Group-writable like the arrs' files, so Sonarr can move or delete a
      # subtitle along with its episode.
      serviceConfig.UMask = "0002";
    };

    # Everything on Bazarr's Settings pages that matters, on every boot: the
    # connections, the language, the providers and the login. Its own API key is
    # one it makes up on first start.
    systemd.services.bazarr-setup = {
      description = "Connect Bazarr to Sonarr and Radarr";
      after = [ "bazarr.service" "sonarr.service" "radarr.service" ];
      requires = [ "bazarr.service" ];
      wantedBy = [ "multi-user.target" ];
      path = [ pkgs.curl pkgs.jq pkgs.yq-go pkgs.coreutils ];
      unitConfig = { StartLimitIntervalSec = 600; StartLimitBurst = 5; };
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        Restart = "on-failure";
        RestartSec = 20;
        LoadCredential = lib.mapAttrsToList (n: s: "${n}:${config.sops.secrets.${s}.path}") {
          sonarr = "sonarr-api-key";
          radarr = "radarr-api-key";
          user = "admin-username";
          pass = "admin-password";
          osuser = "opensubtitles-username";
          ospass = "opensubtitles-password";
        };
        PrivateTmp = true;
      };
      script = ''
        set -euo pipefail
        cred() { cat "$CREDENTIALS_DIRECTORY/$1"; }

        ${waitForHttp { name = "Bazarr"; url = "${url}/api/system/ping"; }}
        key=$(yq -r '.auth.apikey' ${cfg.dataDir}/config/config.yaml)

        # curl reads its form from a file in this unit's own /tmp: nothing secret
        # on a command line, where any user could read it.
        umask 077
        form=$(mktemp)
        trap 'rm -f "$form"' EXIT
        put() { printf 'data-urlencode = %s\n' "$(printf '%s=%s' "$1" "$2" | jq -Rs .)" >> "$form"; }

        printf 'header = "X-API-KEY: %s"\n' "$key" > "$form"
        put languages-enabled en
        put languages-profiles ${lib.escapeShellArg (builtins.toJSON profile)}
        put settings-general-serie_default_enabled true
        put settings-general-serie_default_profile 1
        put settings-general-movie_default_enabled true
        put settings-general-movie_default_profile 1

        put settings-general-use_sonarr true
        put settings-sonarr-ip 127.0.0.1
        put settings-sonarr-port 8989
        put settings-sonarr-base_url /
        put settings-sonarr-ssl false
        put settings-sonarr-apikey "$(cred sonarr)"
        put settings-general-use_radarr true
        put settings-radarr-ip 127.0.0.1
        put settings-radarr-port 7878
        put settings-radarr-base_url /
        put settings-radarr-ssl false
        put settings-radarr-apikey "$(cred radarr)"

        ${lib.concatMapStrings (p: "put settings-general-enabled_providers ${p}\n") providers}
        if [ -n "$(cred osuser)" ] && [ -n "$(cred ospass)" ]; then
          put settings-general-enabled_providers opensubtitlescom
          put settings-opensubtitlescom-username "$(cred osuser)"
          put settings-opensubtitlescom-password "$(cred ospass)"
        else
          echo "no opensubtitles.com login in Secrets/logins.yaml: using the others"
        fi

        put settings-auth-type form
        put settings-auth-username "$(cred user)"
        put settings-auth-password "$(cred pass)"

        curl -sS --fail-with-body --max-time 120 -X POST -K "$form" ${url}/api/system/settings
        echo "Bazarr is set up"

        # What was in the library before Bazarr has no language yet: give it one.
        # New things get it by themselves (the defaults above). A title set to
        # something else by hand is left as it is.
        auth=$(mktemp)
        trap 'rm -f "$form" "$auth"' EXIT
        printf 'header = "X-API-KEY: %s"\n' "$key" > "$auth"
        for what in series:seriesid:sonarrSeriesId movies:radarrid:radarrId; do
          IFS=: read -r page arg field <<< "$what"
          ids=$(curl -sS --fail --max-time 60 -K "$auth" "${url}/api/$page" \
            | jq -r --arg f "$field" '.data[] | select(.profileId == null) | .[$f]')
          for id in $ids; do
            curl -sS --fail-with-body --max-time 60 -o /dev/null -X POST -K "$auth" \
              -d "$arg=$id" -d profileid=1 "${url}/api/$page"
          done
          [ -z "$ids" ] || echo "$page: English set on $(wc -w <<< "$ids")"
        done
      '';
    };

    sops.secrets = lib.genAttrs [ "opensubtitles-username" "opensubtitles-password" ] (n: {
      sopsFile = ../../Secrets/logins.yaml;
      key = lib.replaceStrings [ "opensubtitles-" ] [ "opensubtitles/" ] n;
      restartUnits = [ "bazarr-setup.service" ];
    });
  };
}
