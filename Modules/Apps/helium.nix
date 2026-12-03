{
  self,
  inputs,
  ...
}: {
  flake.nixosModules.helium = {
    pkgs,
    activeUser,
    pkgs-unstable,
    ...
  }: let
    # Widevine CDM comes from unstable, NOT from stable nixpkgs. Stable pins
    # 4.10.2934.0, which Crunchyroll's licence server rejects outright: the whole
    # playback chain succeeds (auth/play/manifest all 200) and only
    # POST /license/v1/license/widevine returns 403, surfacing as "Not Available
    # KAT-6005". Verified 2026-09-16 — swapping to 4.10.3050.0 fixes playback.
    # Deprecated CDM versions get cut off by licence servers, so this will need
    # bumping again; when stable catches up to >= 4.10.3050.0, drop this override.
    widevine-cdm = pkgs-unstable.widevine-cdm;
  in {
    home-manager.users.${activeUser} = {
      config,
      lib,
      ...
    }: {
      # Widevine CDM for DRM video (Crunchyroll etc). The Helium package bundles a
      # CDM (see the widevine-cdm override below), but that copy is registered by the
      # component updater ~400ms AFTER startup, while Chromium decides which CDM to
      # register once, at process start, from this hint file. Miss the hint and the
      # renderer logs "Widevine enabled but no library found" and com.widevine.alpha
      # stays unavailable for the life of the process. The hint file is load-bearing.
      #
      # Point it at the STORE path, never at a path inside the profile: the component
      # updater deletes a profile-local version directory (same version is already
      # preinstalled in the package), which leaves a profile-relative hint dangling.
      # Widevine then fails silently and Crunchyroll shows KAT-6005 — intermittently,
      # because Helium rewrites the hint to the store path mid-session, so the *next*
      # launch works until the next rebuild restores the broken hint.
      #
      # force = true: Helium rewrites this file at runtime, so HM must overwrite
      # rather than back up. Our content now matches what Helium itself writes.
      # Note: VMP/host verification is NOT a factor here — it is unimplemented on
      # Linux for every browser (no .sig files exist, Chrome included), so licence
      # servers must accept PLATFORM_UNVERIFIED. Don't chase it. Netflix refuses for
      # its own reasons.
      home.file.".config/net.imput.helium/WidevineCdm/latest-component-updated-widevine-cdm" = {
        text = builtins.toJSON {
          Path = "${widevine-cdm}/share/google/chrome/WidevineCdm";
        };
        force = true;
      };

      # lib.mkDefault: Helium is the browser of last resort here. A host that
      # also imports Modules/Apps/brave.nix (Elektra) gets Brave, whose
      # normal-priority definition replaces these outright instead of being
      # concatenated with them in whatever order the modules were imported.
      #
      # Per KEY, not around the whole attrset: base.nix defines other keys of
      # defaultApplications at normal priority, and a mkDefault on the whole
      # set would lose to that on every host — Helium would stop being the
      # default browser even where it is the only one.
      xdg.mimeApps = {
        enable = true;
        defaultApplications = {
          "text/html" = lib.mkDefault [ "helium.desktop" ];
          "x-scheme-handler/http" = lib.mkDefault [ "helium.desktop" ];
          "x-scheme-handler/https" = lib.mkDefault [ "helium.desktop" ];
        };
      };

      home.packages = [
        (
          let
            helium-pkg = (inputs.helium.packages.${pkgs.stdenv.hostPlatform.system}.default).override {
              inherit widevine-cdm;
            };
            helium-dark-theme = pkgs.runCommand "helium-dark-theme" {} ''
              mkdir -p $out
              cat > $out/manifest.json <<'EOF'
{
  "manifest_version": 3,
  "name": "Helium Dark",
  "version": "1.0",
  "theme": {
    "colors": {
      "frame": [42, 42, 42],
      "frame_inactive": [36, 36, 36],
      "toolbar": [48, 48, 48],
      "omnibox_background": [38, 38, 38],
      "omnibox_text": [215, 215, 215],
      "tab_text": [230, 230, 230],
      "tab_background_text": [150, 150, 150],
      "bookmark_text": [175, 175, 175],
      "ntp_background": [12, 12, 12]
    }
  }
}
EOF
            '';
            bitwarden-zip = pkgs.fetchzip {
              url = "https://github.com/bitwarden/clients/releases/download/browser-v2026.7.0/dist-chrome-2026.7.0.zip";
              hash = "sha256-6+q/iugfCIEFmX3cjZTJMqSfiBc4N4iWMAx7qjX9gDU=";
              stripRoot = false;
            };
            # Inject the RSA public key into manifest.json so --load-extension assigns the
            # correct extension ID (nngceckbapebfimnlniiiahkandclblb) instead of a random one.
            # Key extracted from the signed CRX and verified against the known extension ID.
            bitwarden-extension = pkgs.runCommand "bitwarden-extension" {nativeBuildInputs = [pkgs.jq];} ''
              cp -rT ${bitwarden-zip} $out
              chmod -R u+w $out
              # Strip source maps — debug files not needed at runtime (saves ~28MB)
              find $out -name "*.map" -delete
              jq '. + {"key": "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAmqKbvreshyXRuN2gikeR1idqR6KL0Di89JZcMyD4bjJRZVmQO7aznSGSALIHzSAUGYocUYBNDOP5QAhImxXyQ1qG8+goXs93v9GzrNJETdVuCEhqBggC4/DFabryJZDiKvZ2Jl0DM7MsWdoybZPwrj70V3aJ/nVNOMkf868scNTMliwitCqqjT5baTANsG0DkZWQExD4lSXzSZHH9MEO8q0iZ7RRlNuGRBAkZgNV8FwZRsPKm/rwQ9dy3VpgLcmLp5GiMt+kAEncqKAkuRYnhVXXBsKqIyYTMjHSLkLnpfFySyOPLBdS617i/PGNiP/MT6Xy6z//v5NozUgaAZ4gJQIDAQAB"}' \
                $out/manifest.json > "$TMPDIR/manifest.json"
              mv "$TMPDIR/manifest.json" $out/manifest.json
            '';
            # One browser process per profile. Chromium hands a second launch
            # to the browser already running so it opens another WINDOW, then
            # exits — but when the handoff metadata in the profile goes stale
            # it starts a second BROWSER on the same profile instead, and two
            # of them writing one cookie DB and one cache shreds it. The guard
            # repairs the handoff before each launch, and refuses to launch at
            # all when it cannot. Full story in the script.
            singleton-guard = pkgs.writeShellApplication {
              name = "helium-singleton-guard";
              runtimeInputs = with pkgs; [coreutils gnugrep gawk iproute2 libnotify];
              # No errexit/nounset: this gates the user's browser, so an
              # unexpected non-zero from some probe must not cost them it.
              bashOptions = ["pipefail"];
              text = builtins.readFile ../../Resources/Helium/singleton-guard.sh;
            };
          in
            pkgs.symlinkJoin {
              name = "helium";
              paths = [helium-pkg];
              nativeBuildInputs = [pkgs.makeWrapper];
              postBuild = ''
                wrapProgram $out/bin/helium \
                  --run 'if ! ${singleton-guard}/bin/helium-singleton-guard "$@"; then exit 0; fi' \
                  --add-flags "--load-extension=${bitwarden-extension},${helium-dark-theme}" \
                  --add-flags "--disk-cache-size=104857600" \
                  --add-flags "--enable-gpu-rasterization" \
                  --add-flags "--enable-zero-copy" \
                  --add-flags "--no-default-browser-check"
              '';
            }
        )
      ];
    };

    # Chromium enterprise policies - Helium reads from /etc/chromium/policies/managed/
    environment.etc."chromium/policies/managed/helium.json".text = builtins.toJSON {
      # Pin Bitwarden to the toolbar (extension loaded via --load-extension)
      ExtensionSettings = {
        "nngceckbapebfimnlniiiahkandclblb" = {
          toolbar_pin = "force_pinned";
        };
      };
      # Blank new tab page (removes "Add shortcut" widget)
      NewTabPageLocation = "about:blank";
      # Managed bookmark folders (read-only, always present)
      ManagedBookmarks = [
        {toplevel_name = "Bookmarks";}
        {
          name = "Work";
          children = [
            {
              name = "Outlook";
              url = "https://outlook.live.com";
            }
          ];
        }
        {
          name = "Personal";
          children = [
            {
              name = "GitHub";
              url = "https://github.com";
            }
            {
              name = "Reddit";
              url = "https://reddit.com";
            }
            {
              name = "ProtonDB";
              url = "https://www.protondb.com";
            }
            {
              name = "Glance";
              url = "http://asgard:8888";
            }
          ];
        }
      ];
    };
  };
}
