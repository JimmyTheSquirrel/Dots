{ ... }: {
  # Asgard — the arr stack: Sonarr, Radarr and Prowlarr (configured
  # through nixflix), the daily missing-content searches, and arr-policy, which
  # applies the per-series / per-user state recyclarr cannot express.
  #
  # Part of `flake.nixosModules.server`: every Modules/Server/*.nix file except
  # home-assistant.nix, marsbar.nix and _lib.nix defines that same module, and the
  # definitions merge. Layout and shared pieces: see default.nix.

  flake.nixosModules.server = { config, pkgs, lib, ... }:
  let
    inherit (import ./_lib.nix { inherit pkgs; }) waitForHttp;
  in
  {

    nixflix = {
      # ⚠ mediaManagement.deleteEmptyFolders is pinned to false on Sonarr and
      # Radarr deliberately. nixflix gained *-mediamanagement.service in v2.0.0,
      # which PUTs /config/mediamanagement on every boot; its default for this
      # one key is `true`, and every other key in that payload already matched
      # what both apps were running. Left unset, the v1.2.0 → v3.2.0 bump would
      # have silently started pruning empty library folders — a behaviour change
      # nobody asked for, smuggled in on a bug fix. Drop these two lines to adopt
      # nixflix's default.
      sonarr = {
        enable = true;
        config = {
          apiKey._secret = config.sops.secrets."sonarr-api-key".path;
          hostConfig.password._secret = config.sops.secrets."admin-password".path;
          mediaManagement.deleteEmptyFolders = false;

          # Terms that throw a release out. ⚠ nixflix deletes any profile that is
          # not in this list, so one made in Sonarr itself is gone at its next
          # start. A term is a plain substring match, with no word boundaries.
          # A release profile rather than a custom format, because recyclarr's
          # reset_unmatched_scores zeroes a CF scored here on its next sync.
          releaseProfiles = [
            {
              # "Anime Dual Audio" matches the literal token DUAL, so sh4down's
              # Portuguese+Japanese releases score as English dubs, and TRaSH's
              # "Bad Dual Groups" does not list them (checked 2026-08-23).
              # AV1 is here as well as in the AV1 custom format because TRaSH's
              # \bAV1\b misses "[Breeze]…1080p.AV1Dual.Audio.weekly", which was
              # grabbed on 2026-08-23 with the CF at -10000.
              name = "Asgard - fake dual audio";
              ignored = [ "sh4down" "AV1" ];
            }
            {
              # The 2024 live-action "Avatar: The Last Airbender" is titled just
              # like the 2005 cartoon's releases, so Sonarr put 14 of its
              # episodes into the cartoon (2026-08-28). Atmos is what tells them
              # apart: every live-action file has it and the cartoon never will.
              # Not DDP5.1, which the cartoon does have in places.
              # SKST is another problem: that set folds the two-parters into one
              # file and renumbers everything after, so episodes land in the wrong
              # slots. The AMZN set (CtrlHD, SiGMA) numbers them right.
              name = "Asgard - ATLA live-action block";
              ignored = [ "Atmos" "SKST" ];
              tags = [ "atla-animated" ];
            }
            {
              # Bleach is an anime series, so Sonarr goes by absolute episode
              # number, and "Thousand-Year Blood War" is released as its own
              # season 1: S01E02 of it landed on classic episode 2 and was grabbed
              # again every day (30 grabs, no import, 2026-11-12). It isn't wanted:
              # seasons 3-17 are unmonitored. To want it one day, take this out and
              # add it as its own series. Both separators occur in the wild.
              name = "Asgard - Bleach TYBW block";
              ignored = [ "Thousand-Year.Blood.War" "Thousand-Year Blood War" ];
              tags = [ "bleach-classic" ];
            }
          ];
        };
      };

      radarr = {
        enable = true;
        config = {
          apiKey._secret = config.sops.secrets."radarr-api-key".path;
          hostConfig.password._secret = config.sops.secrets."admin-password".path;
          mediaManagement.deleteEmptyFolders = false;
        };
      };

      prowlarr = {
        enable = true;
        # Its global.json asks for .NET 10.0.405 exactly and NixOS 26.11 has
        # 10.0.404, so it doesn't build as it is (2026-12-29). Without the file it
        # builds with the one that's there, tests and all. Try without this after
        # an update: `nix build .#nixosConfigurations.rock-Asgard.pkgs.prowlarr`.
        package = pkgs.prowlarr.overrideAttrs (old: {
          postPatch = (old.postPatch or "") + "rm -f global.json src/global.json\n";
        });
        config = {
          apiKey._secret = config.sops.secrets."prowlarr-api-key".path;
          hostConfig.password._secret = config.sops.secrets."admin-password".path;
          indexers = [
            # Usenet (primary)
            {
              name = "Miatrix";
              apiKey._secret = config.sops.secrets."indexer-api-keys/Miatrix".path;
            }
            {
              name = "NZBgeek";
              apiKey._secret = config.sops.secrets."indexer-api-keys/NZBGeek".path;
            }
            {
              name = "NzbPlanet";
              apiKey._secret = config.sops.secrets."indexer-api-keys/NZBPlanet".path;
            }
          ];
        };
      };

      # Sonarr and Radarr tell Jellyfin the moment a file lands, is renamed or is
      # deleted, or it would only find out at its own 12-hourly scan (which is how
      # Dark Matter S02E08 sat on disk unseen on 2026-10-17). The connection and
      # its events are nixflix's; this is the part that makes it rescan. ⚠ Like the
      # release profiles, a notification added in the apps themselves is deleted.
      notif.jellyfin.updateLibrary = true;
    };

    # ── Missing content search ─────────────────────────────────────────────────
    # Radarr: daily search for all monitored movies without files.
    # Persistent = true → runs immediately on boot if the 4am window was missed.
    #
    # That catch-up fires as soon as timers.target is reached — early in boot,
    # while the arr may still be migrating its DB — so each script first waits
    # for the API to answer. The `after` on radarr.service usually covers it
    # (nixflix's ExecStartPost polls the API before the unit counts as started),
    # but that poll gives up after 90s; this wait is the one that fails loudly
    # instead of POSTing into a half-started arr.
    systemd.services.radarr-missing-search = {
      description = "Search all missing monitored movies in Radarr";
      after    = [ "radarr.service" ];
      requires = [ "radarr.service" ];
      # Fail closed if the media pool is not mounted — an empty /data/media would make Radarr
      # consider the entire library missing and trigger a mass re-download.
      unitConfig.RequiresMountsFor = [ "/data/media" "/data/.state" ];
      path     = [ pkgs.curl ];
      serviceConfig = {
        Type = "oneshot";
        User = "root";
      };
      script = ''
        RADARR_KEY=$(cat ${config.sops.secrets."radarr-api-key".path})
        ${waitForHttp { name = "Radarr"; url = "http://localhost:7878/api/v3/system/status"; curlArgs = ''-H "X-Api-Key: $RADARR_KEY"''; }}
        curl -sf -X POST \
          -H "X-Api-Key: $RADARR_KEY" \
          -H "Content-Type: application/json" \
          -d '{"name":"MissingMoviesSearch"}' \
          http://localhost:7878/api/v3/command
        echo "Radarr missing movies search triggered."
      '';
    };

    systemd.timers.radarr-missing-search = {
      description = "Radarr missing movies search — on boot + daily";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "10min";
        OnCalendar = "04:00:00";
        Persistent = true;
      };
    };

    # Sonarr: daily search for all monitored episodes without files.
    systemd.services.sonarr-missing-search = {
      description = "Search all missing monitored episodes in Sonarr";
      after    = [ "sonarr.service" ];
      requires = [ "sonarr.service" ];
      # Fail closed if the media pool is not mounted — an empty /data/media would make Sonarr
      # consider the entire library missing and trigger a mass re-download.
      unitConfig.RequiresMountsFor = [ "/data/media" "/data/.state" ];
      path     = [ pkgs.curl ];
      serviceConfig = {
        Type = "oneshot";
        User = "root";
      };
      script = ''
        SONARR_KEY=$(cat ${config.sops.secrets."sonarr-api-key".path})
        ${waitForHttp { name = "Sonarr"; url = "http://localhost:8989/api/v3/system/status"; curlArgs = ''-H "X-Api-Key: $SONARR_KEY"''; }}
        curl -sf -X POST \
          -H "X-Api-Key: $SONARR_KEY" \
          -H "Content-Type: application/json" \
          -d '{"name":"MissingEpisodeSearch"}' \
          http://localhost:8989/api/v3/command
        echo "Sonarr missing episodes search triggered."
      '';
    };

    systemd.timers.sonarr-missing-search = {
      description = "Sonarr missing episodes search — on boot + daily";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "10min";
        OnCalendar = "04:00:00";
        Persistent = true;
      };
    };

    # Per-item state that recyclarr cannot express. Recyclarr owns quality
    # profiles and custom-format SCORES; it has no concept of "which series
    # uses which profile", series type, release profiles, or Jellyfin user
    # settings. Those are per-record database state, so they are applied here
    # over the APIs instead — idempotently, so a fresh install converges to
    # the same place and re-running is a no-op.
    #
    # Ordered after recyclarr-sync: it reads profiles BY NAME and bails out
    # harmlessly if they do not exist yet (first boot, before the first sync).
    systemd.services.arr-policy = {
      description = "Apply per-series / per-user policy to Sonarr, Radarr and Jellyfin";
      # Ordered after nixflix's seerr-sonarr / seerr-radarr on purpose:
      # Jellyseerr was pointing at the stock "Any" profile (id 1), which this
      # service deletes. Repoint Jellyseerr first, then delete, or requests land
      # on a profile that no longer exists. (This used to name the hand-written
      # seerr-*-profile units, which only a 12-min timer started — at boot the
      # ordering against them was a no-op. nixflix's units are wantedBy
      # multi-user, so they are in the same transaction and it holds.)
      after    = [ "recyclarr-sync.service" "sonarr.service" "radarr.service" "jellyfin.service"
                   "seerr-sonarr.service" "seerr-radarr.service" "network-online.target" ];
      wants    = [ "recyclarr-sync.service" "network-online.target" ];
      wantedBy = [ "multi-user.target" ];
      path     = [ pkgs.curl pkgs.jq pkgs.coreutils ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        # Best-effort by design: one series or user that will not update must
        # not stop the rest, and each step reports its own FAILED line. NixOS
        # prepends `set -e` to every unit script, which silently turned that
        # into "abort at the first unguarded failed curl" (e.g. the ATLA series
        # fetch below) — so it is switched back off explicitly.
        set +e
        set -u
        SONARR=http://localhost:8989
        RADARR=http://localhost:7878
        JELLYFIN=http://localhost:8096
        SK=$(cat ${config.sops.secrets."sonarr-api-key".path})
        RK=$(cat ${config.sops.secrets."radarr-api-key".path})
        JK=$(cat ${config.sops.secrets."jellyfin-api-key".path})

        # Wait for Sonarr (and fail loudly if it never comes); everything after
        # this is best-effort within the run.
        ${waitForHttp { name = "Sonarr"; url = "$SONARR/api/v3/system/status"; tries = 30; interval = 5; curlArgs = ''-H "X-Api-Key: $SK"''; }}

        QP=$(curl -sf -m 15 -H "X-Api-Key: $SK" $SONARR/api/v3/qualityprofile) || QP="[]"
        TV=$(echo "$QP"     | jq -r '.[]|select(.name=="Asgard - TV")|.id')
        TV1080=$(echo "$QP" | jq -r '.[]|select(.name=="Asgard TV - 1080p")|.id')
        ANIME=$(echo "$QP"  | jq -r '.[]|select(.name=="Asgard - Anime")|.id')

        if [ -z "$TV" ] || [ -z "$TV1080" ] || [ -z "$ANIME" ]; then
          echo "arr-policy: Asgard profiles not present yet (recyclarr has not synced) - skipping"
          exit 0
        fi

        # --- Sonarr: series -> profile + series type -------------------------
        # Anime gets seriesType=anime so absolute episode numbering parses.
        # Game of Thrones is pinned to the 1080p ladder: its only 4K source is
        # a Blu-ray remaster at ~17 GB/ep vs 3.4 GB/ep on disk (measured
        # 2026-08-23), which would have added ~1 TB on its own.
        SERIES=$(curl -sf -m 30 -H "X-Api-Key: $SK" $SONARR/api/v3/series) || SERIES="[]"
        echo "$SERIES" | jq -c '.[]' | while read -r S; do
          ID=$(echo "$S" | jq -r .id)
          TITLE=$(echo "$S" | jq -r .title)
          case "$TITLE" in
            "SAKAMOTO DAYS"|"Good Night World"|"Sword Art Online"|"Solo Leveling"|"JUJUTSU KAISEN")
              WANT_P=$ANIME;  WANT_T=anime ;;
            # The 2005 cartoon was animated for 4:3 SD and remastered no
            # higher than 1080p — there is no 4K master to grab. Pinning it
            # to the 1080p ladder is therefore free, and it doubles as the
            # first line of defence against the 2024 Netflix live-action
            # remake, whose releases are all 2160p (see the block below).
            "Avatar: The Last Airbender"|"Game of Thrones")
              WANT_P=$TV1080; WANT_T=standard ;;
            *)
              WANT_P=$TV;     WANT_T=standard ;;
          esac
          CUR_P=$(echo "$S" | jq -r .qualityProfileId)
          CUR_T=$(echo "$S" | jq -r .seriesType)
          if [ "$CUR_P" != "$WANT_P" ] || [ "$CUR_T" != "$WANT_T" ]; then
            echo "$S" | jq --argjson p "$WANT_P" --arg t "$WANT_T" \
                  '.qualityProfileId=$p | .seriesType=$t' \
              | curl -sf -m 30 -X PUT -H "X-Api-Key: $SK" \
                     -H 'Content-Type: application/json' --data-binary @- \
                     "$SONARR/api/v3/series/$ID" >/dev/null \
              && echo "arr-policy: $TITLE -> profile $WANT_P / $WANT_T" \
              || echo "arr-policy: FAILED to update $TITLE"
          fi
        done

        # --- Sonarr: tag the two shows whose release profiles are tagged ------
        # The profiles themselves are declared above (releaseProfiles); a tagged
        # one only applies to a series that carries the tag, and that is put on
        # here. Matched by tvdbId.
        ALL_TAGS=$(curl -sf -m 15 -H "X-Api-Key: $SK" $SONARR/api/v3/tag) || ALL_TAGS="[]"
        for PAIR in 74852:atla-animated 74796:bleach-classic; do
          LABEL=''${PAIR#*:}
          S=$(echo "$SERIES" | jq -c --argjson t "''${PAIR%%:*}" 'first(.[]|select(.tvdbId==$t))|.id // empty')
          TAGID=$(echo "$ALL_TAGS" | jq -r --arg l "$LABEL" 'first(.[]|select(.label==$l))|.id // empty')
          [ -n "$S" ] || continue
          [ -n "$TAGID" ] || { echo "arr-policy: no tag $LABEL yet (sonarr-releaseprofiles makes it)"; continue; }
          # Fetched again, not taken from $SERIES: the loop above may have just
          # changed its profile.
          CUR=$(curl -sf -m 15 -H "X-Api-Key: $SK" "$SONARR/api/v3/series/$S") || continue
          [ "$(echo "$CUR" | jq --argjson t "$TAGID" '.tags|index($t)')" = "null" ] || continue
          echo "$CUR" | jq --argjson t "$TAGID" '.tags += [$t]' \
            | curl -sf -m 30 -X PUT -H "X-Api-Key: $SK" \
                   -H 'Content-Type: application/json' --data-binary @- \
                   "$SONARR/api/v3/series/$S" >/dev/null \
            && echo "arr-policy: tagged $LABEL" \
            || echo "arr-policy: FAILED to tag $LABEL"
        done

        # --- Delete the profiles Jellyseerr should not offer -----------------
        # Deliberately an explicit NAME list, not "everything unused": a
        # profile created later on purpose must not be silently destroyed.
        # Sonarr/Radarr refuse to delete a profile still in use, which is the
        # backstop if the reassignment above did not fully land.
        QP=$(curl -sf -m 15 -H "X-Api-Key: $SK" $SONARR/api/v3/qualityprofile) || QP="[]"
        for NAME in "Any" "SD" "HD-720p" "HD-1080p" "Ultra-HD" "HD - 720p/1080p" "Any 1080p" "WEB-1080p" "WEB-2160p"; do
          PID=$(echo "$QP" | jq -r --arg n "$NAME" '.[]|select(.name==$n)|.id')
          if [ -n "$PID" ]; then
            curl -sf -m 15 -X DELETE -H "X-Api-Key: $SK" "$SONARR/api/v3/qualityprofile/$PID" >/dev/null \
              && echo "arr-policy: deleted Sonarr profile $NAME" \
              || echo "arr-policy: kept Sonarr profile $NAME (still in use)"
          fi
        done

        RQP=$(curl -sf -m 15 -H "X-Api-Key: $RK" $RADARR/api/v3/qualityprofile) || RQP="[]"

        # Radarr COLLECTIONS carry their own qualityProfileId, and Radarr
        # counts that as "in use" — so a profile with zero movies still
        # refuses to delete. Found 2026-08-23: 29 collections pinned to
        # "Remux + WEB 1080p" and 19 to "Remux + WEB 2160p", which is why
        # those two survived the first run. Repoint them at Asgard - Movies
        # before the delete loop below.
        MOVIE_P=$(echo "$RQP" | jq -r '.[]|select(.name=="Asgard - Movies")|.id')
        if [ -n "$MOVIE_P" ]; then
          COLS=$(curl -sf -m 30 -H "X-Api-Key: $RK" $RADARR/api/v3/collection) || COLS="[]"
          echo "$COLS" | jq -c '.[]' | while read -r C; do
            CID=$(echo "$C" | jq -r .id)
            CP=$(echo "$C" | jq -r .qualityProfileId)
            if [ "$CP" != "$MOVIE_P" ]; then
              echo "$C" | jq --argjson p "$MOVIE_P" '.qualityProfileId=$p' \
                | curl -sf -m 30 -X PUT -H "X-Api-Key: $RK" \
                       -H 'Content-Type: application/json' --data-binary @- \
                       "$RADARR/api/v3/collection/$CID" >/dev/null \
                && echo "arr-policy: collection $CID -> profile $MOVIE_P" \
                || echo "arr-policy: FAILED to move collection $CID"
            fi
          done
        fi

        for NAME in "Any" "SD" "HD-720p" "HD-1080p" "Ultra-HD" "HD - 720p/1080p" "Remux + WEB 1080p" "Remux + WEB 2160p"; do
          PID=$(echo "$RQP" | jq -r --arg n "$NAME" '.[]|select(.name==$n)|.id')
          if [ -n "$PID" ]; then
            curl -sf -m 15 -X DELETE -H "X-Api-Key: $RK" "$RADARR/api/v3/qualityprofile/$PID" >/dev/null \
              && echo "arr-policy: deleted Radarr profile $NAME" \
              || echo "arr-policy: kept Radarr profile $NAME (still in use)"
          fi
        done

        # --- Jellyfin: make English actually play ----------------------------
        # PlayDefaultAudioTrack=true makes Jellyfin honour the file's default
        # track and IGNORE AudioLanguagePreference entirely. Most anime here
        # ships with Japanese (JUJUTSU KAISEN: French) flagged default, so
        # accounts with a preference set were still getting subs. Rhys is
        # skipped - already configured correctly and left as the control.
        USERS=$(curl -sf -m 15 -H "Authorization: MediaBrowser Token=$JK" $JELLYFIN/Users) || USERS="[]"
        echo "$USERS" | jq -c '.[]' | while read -r U; do
          UNAME=$(echo "$U" | jq -r .Name)
          [ "$UNAME" = "Rhys" ] && continue
          UID_J=$(echo "$U" | jq -r .Id)
          CUR_A=$(echo "$U" | jq -r '.Configuration.AudioLanguagePreference // ""')
          CUR_D=$(echo "$U" | jq -r '.Configuration.PlayDefaultAudioTrack')
          if [ "$CUR_A" != "eng" ] || [ "$CUR_D" != "false" ]; then
            echo "$U" | jq '.Configuration | .AudioLanguagePreference="eng" | .PlayDefaultAudioTrack=false' \
              | curl -sf -m 15 -X POST -H "Authorization: MediaBrowser Token=$JK" \
                     -H 'Content-Type: application/json' --data-binary @- \
                     "$JELLYFIN/Users/$UID_J/Configuration" >/dev/null \
              && echo "arr-policy: Jellyfin user $UNAME -> eng / no default-track override" \
              || echo "arr-policy: FAILED to update Jellyfin user $UNAME"
          fi
        done

        echo "arr-policy: done"
      '';
    };

    # nixflix's *-metadata units are ordered after <arr>-api-ready.target, which is
    # reached when systemd calls the arr "started" — i.e. when the socket is open,
    # not when the API will answer. Radarr opens 7878 about 13 seconds before it
    # serves. Measured on the 2026-12-30 boot:
    #   14:55:29  radarr: "Now listening on: http://0.0.0.0:7878"
    #   14:55:30  systemd: "Started Radarr"  -> radarr-api-ready.target
    #   14:55:30  radarr-metadata: "Fetching current metadata consumers..." -> exit 22
    #   14:55:43  radarr: "Application started"        <- the API works from here
    # curl exit 22 is `-f` on HTTP >= 400, so the script dies on its first call and
    # the consumers are never applied. Sonarr does the same, 24 s later.
    #
    # These are Type=oneshot, so `Restart=` is rejected outright and a retry loop is
    # not an option — the unit instead refuses to begin until the API really
    # answers, with the same helper radarr-missing-search above already uses. They
    # run as root (User= is empty), so reading the key directly is fine.
    systemd.services.radarr-metadata.serviceConfig.ExecStartPre =
      "${pkgs.writeShellScript "radarr-metadata-wait" ''
        set -eu
        RADARR_KEY=$(${pkgs.coreutils}/bin/cat /run/secrets/radarr-api-key)
        ${waitForHttp {
          name = "Radarr API";
          url = "http://127.0.0.1:7878/api/v3/system/status";
          curlArgs = ''-H "X-Api-Key: $RADARR_KEY"'';
        }}
      ''}";

    systemd.services.sonarr-metadata.serviceConfig.ExecStartPre =
      "${pkgs.writeShellScript "sonarr-metadata-wait" ''
        set -eu
        SONARR_KEY=$(${pkgs.coreutils}/bin/cat /run/secrets/sonarr-api-key)
        ${waitForHttp {
          name = "Sonarr API";
          url = "http://127.0.0.1:8989/api/v3/system/status";
          curlArgs = ''-H "X-Api-Key: $SONARR_KEY"'';
        }}
      ''}";

    sops.secrets."sonarr-api-key"           = {};
    sops.secrets."radarr-api-key"           = {};
    sops.secrets."prowlarr-api-key"         = {};
    sops.secrets."indexer-api-keys/Miatrix"        = {};
    sops.secrets."indexer-api-keys/NZBGeek"        = {};
    sops.secrets."indexer-api-keys/NZBPlanet"      = {};

  };
}
