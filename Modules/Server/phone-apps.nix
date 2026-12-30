{ ... }: {
  # ════════════════════════════════════════════════════════════════════════════
  # phone-apps — the dashboards as real Android apps, downloaded from themselves
  # ════════════════════════════════════════════════════════════════════════════
  # rock's Asgard app and Kit-Kat's MarsBar each come as an APK: its own icon
  # and name in the launcher, full screen, no address bar. Each is a WebView on
  # its dashboard's own address (Resources/Phone-App/Main.java), so the pages
  # still come live from Asgard and a deploy reaches the phone with no new APK.
  #
  #   source   Resources/Phone-App/        (Main.java, Notify.java — the
  #                                         message notifications — manifest,
  #                                         theme, icons, the offline screen)
  #   build    Modules/Server/_phone-app.nix  (javac/d8/aapt2, no Gradle)
  #   apps     my.phoneApps.<name>, set by asgard-app.nix and marsbar.nix
  #   here     signs each into /var/lib/phone-apps/<name>.apk, which each
  #            dashboard serves as /<name>.apk (a symlink in its file tree) and
  #            offers in Settings
  #
  # Signed HERE, at runtime, because the key is a secret and a Nix build can't
  # read one. It must never change: Android installs an update only when it is
  # signed by the same key as what is installed. A lost key means uninstalling
  # both apps (and their settings) to put a new one on.
  #   private key  Secrets/phone-apps.yaml → signing-key (base64 PKCS#8 DER)
  #   certificate  Resources/Phone-App/signing-cert.pem (public)
  # Full write-up: Claude/phone-apps.md.
  flake.nixosModules.server = { config, pkgs, lib, ... }:
  let
    cfg = config.my.phoneApps;
    phone = import ./_phone-app.nix { inherit pkgs lib; };
    dir = "/var/lib/phone-apps";
    cert = ../../Resources/Phone-App/signing-cert.pem;
    apks = lib.mapAttrs (name: a: phone.build (a // { inherit name; })) cfg;

    sign = pkgs.writeShellApplication {
      name = "phone-apps-sign";
      runtimeInputs = [ pkgs.apksigner pkgs.coreutils ];
      text = ''
        key=$(mktemp)                       # PrivateTmp: gone with the unit
        trap 'rm -f "$key"' EXIT
        base64 -d "$CREDENTIALS_DIRECTORY/signing-key" > "$key"

        # sign NAME UNSIGNED — only when the build differs from what was signed
        # last, so the file (and its ETag) is untouched by an unrelated switch.
        sign() {
          out=${dir}/$1.apk
          if [ -f "$out" ] && [ "$(cat "$out.from" 2>/dev/null)" = "$2" ]; then
            echo "$1: already signed"
            return
          fi
          apksigner sign --key "$key" --cert ${cert} \
            --v1-signing-enabled false --v2-signing-enabled true \
            --v3-signing-enabled true --v4-signing-enabled false \
            --out "$out.new" "$2"
          apksigner verify "$out.new"
          chmod 0644 "$out.new"
          mv -f "$out.new" "$out"
          echo "$2" > "$out.from"
          echo "$1: signed $2"
        }
        ${lib.concatMapStrings (n: "sign ${n} ${apks.${n}}\n") (lib.attrNames apks)}
        # an app taken off the list goes from the downloads too
        keep=" ${lib.concatStringsSep " " (lib.attrNames apks)} "
        for f in ${dir}/*.apk; do
          [ -e "$f" ] || continue
          case "$keep" in
            *" $(basename "$f" .apk) "*) ;;
            *) rm -f "$f" "$f.from"; echo "removed $f" ;;
          esac
        done
      '';
    };
  in {
    options.my.phoneApps = lib.mkOption {
      description = ''
        The dashboards built as Android apps and signed on this machine, each
        served by its dashboard as /<name>.apk. Fields as `build` in
        Modules/Server/_phone-app.nix.
      '';
      default = { };
      type = lib.types.attrsOf (lib.types.submodule {
        options = lib.genAttrs [ "id" "label" "url" "place" "hint" "bg" "accent" "onAccent" ]
          (_: lib.mkOption { type = lib.types.str; })
          // {
            icon = lib.mkOption { type = lib.types.path; };
            # Other ways to it for a phone that can't look up the name in
            # `url` (Resources/Phone-App/Reach.java). `address` only where the
            # server doesn't mind being asked by number.
            tailnetName = lib.mkOption { type = lib.types.str; default = ""; };
            address = lib.mkOption { type = lib.types.str; default = ""; };
            # Another machine whose pages open inside the app (Main.java, service()).
            beside = lib.mkOption { type = lib.types.str; default = ""; };
            besideName = lib.mkOption { type = lib.types.str; default = ""; };
            # Message notifications (Resources/Phone-App/Notify.java): who this
            # phone is and whose messages it shows, spelt as the page's
            # messages.js has them. Empty: no notifications in this app.
            who = lib.mkOption { type = lib.types.str; default = ""; };
            them = lib.mkOption { type = lib.types.str; default = ""; };
            # What the notifications call the other person; empty: `them`.
            call = lib.mkOption { type = lib.types.str; default = ""; };
          };
      });
    };

    config = lib.mkIf (cfg != { }) {
      sops.secrets.phone-apps-signing-key = {
        sopsFile = ../../Secrets/phone-apps.yaml;
        key = "signing-key";
      };

      systemd.services.phone-apps = {
        description = "Sign the phone apps for download";
        wantedBy = [ "multi-user.target" ];
        # The script names every APK, so a new build changes the unit and a
        # switch runs it again; otherwise it stays done (RemainAfterExit).
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${sign}/bin/phone-apps-sign";
          LoadCredential = "signing-key:${config.sops.secrets.phone-apps-signing-key.path}";
          # Not DynamicUser: its StateDirectory would sit under the 0700
          # /var/lib/private, where the dashboards (DynamicUser themselves)
          # could not read the APKs.
          StateDirectory = "phone-apps";
          StateDirectoryMode = "0755";
          UMask = "0022";
          PrivateTmp = true;
          PrivateNetwork = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          NoNewPrivileges = true;
          ProtectKernelTunables = true;
          ProtectKernelModules = true;
          ProtectControlGroups = true;
          CapabilityBoundingSet = "";
        };
      };
    };
  };
}
