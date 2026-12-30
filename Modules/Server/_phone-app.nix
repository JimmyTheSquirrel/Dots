# ══════════════════════════════════════════════════════════════════════════════
# The phone apps — builds an UNSIGNED Android app from Resources/Phone-App.
#
# Imported by path (the `_` keeps import-tree off it) from phone-apps.nix, which
# signs what this builds on Asgard, and from asgard-app.nix / marsbar.nix, which
# put the version in their config.json so Settings can offer a newer build.
# Full write-up: Claude/phone-apps.md.
#
# No Gradle, no AndroidX: the app is a few plain Java files, so the whole build is
#   javac → d8 (classes.dex, shared by every app)
#   aapt2 compile + link (manifest, theme, icon, assets — per app)
#   zip the dex in → zipalign
# which keeps it inside the Nix sandbox with nothing fetched but the SDK.
#
# ⚠ Google's Android SDK is unfree and needs its licence accepted
# (`licenseAccepted` below — rock's to accept). It is a BUILD input only: it is
# fetched from dl.google.com on the machine that builds (Sisyphus), and none of
# it ends up on Asgard; the APK is a ~100 KB zip.
#
# ⚠ Bump `code` (and `version`) whenever Resources/Phone-App changes. The phones
# only take a new build with a higher versionCode, and Settings in each app
# offers the download when the installed one is older (the app tells the page
# its code in the user agent: "AsgardPhoneApp/<code>"). A change to the PAGES
# needs no new APK at all — the app loads them live.
# ══════════════════════════════════════════════════════════════════════════════
{ pkgs, lib }:
let
  version = "1.7";   # 1.1: message notifications (Notify.java). 1.2: I love you on them, and vibration. 1.3: no status bar. 1.4: "Ready for messages" hides (a tap, "Hide it", a swipe that sticks). 1.5: finds its dashboard when the phone can't look its name up (Reach.java), and says exactly why when it can't. 1.6: opens the photo picker (MarsBar's own background). 1.7: Asgard's other services open inside it (Side.java)
  code = 8;
  minSdk = 26;    # Android 8
  targetSdk = 35; # Android 15

  android = (pkgs.androidenv.override { licenseAccepted = true; }).composeAndroidPackages {
    platformVersions = [ (toString targetSdk) ];
    buildToolsVersions = [ "35.0.0" ];
    toolsVersion = null;
    includeEmulator = false;
    includeSystemImages = false;
    includeNDK = false;
  };
  buildTools = "${builtins.head android.build-tools}/libexec/android-sdk/build-tools/35.0.0";
  androidJar = "${builtins.head android.platforms}/libexec/android-sdk/platforms/android-${toString targetSdk}/android.jar";
  jdk = pkgs.jdk17_headless;
  src = ../../Resources/Phone-App;

  # Java 8 source against android.jar (+ the lambda stubs javac needs; d8
  # rewrites the lambdas away). Shared by every app: only the manifest and the
  # assets differ between them.
  dex = pkgs.runCommand "phone-app-dex" { nativeBuildInputs = [ jdk ]; } ''
    mkdir classes $out
    javac -source 8 -target 8 -encoding UTF-8 -Xlint:all,-options -Werror \
      -bootclasspath ${androidJar}:${buildTools}/core-lambda-stubs.jar \
      -d classes ${src}/*.java
    ${buildTools}/d8 --release --min-api ${toString minSdk} --lib ${androidJar} \
      --output $out $(find classes -name '*.class')
  '';

  # One app. Every field is required:
  #   name   file name: <name>.apk
  #   id     the Android package id (never change it: a new id is a new app,
  #          installed beside the old one, with none of its settings)
  #   label  the name under the icon
  #   url    the dashboard it opens; the same machine's other ports open over it
  #          (Side.java), and so does `beside`; anything else in the phone's browser
  #   place  "Can't reach <place>"
  #   hint   the line under that (plain text: no <, &)
  #   bg     the window and bars before the page says otherwise (its theme-color)
  #   accent, onAccent  the offline screen's button
  #   icon   a square SVG with a viewBox, art inside its middle 80%
  # and these, which may be left out:
  #   tailnetName  the dashboard's full tailnet name, for a phone that can't
  #            look up the short one in `url` (Reach.java)
  #   address  its tailnet IPv4, the last way in. Only for a server that
  #            doesn't care what name it is asked by: `tailscale serve` does.
  #   beside, besideName  another machine whose pages open over it too, by its
  #          short and its full tailnet name: Asgard, for MarsBar
  #   who, them  message notifications (Notify.java): this phone's name and
  #          the other person's, spelt as messages.js has them. Empty: none.
  #   call   what the notifications call the other person ("My Honey ❤️");
  #          empty: `them`. Display only, like messages.js's `call`.
  build = { name, id, label, url, place, hint, bg, accent, onAccent, icon, tailnetName ? "", address ? "", beside ? "", besideName ? "", who ? "", them ? "", call ? "" }:
    pkgs.runCommand "${name}-unsigned.apk" {
      nativeBuildInputs = [ jdk pkgs.librsvg pkgs.python3 pkgs.zip ];
      props = ''
        url=${url}
        place=${place}
        name=${tailnetName}
        address=${address}
        beside=${beside}
        besideName=${besideName}
        bg=${bg}
        accent=${accent}
        who=${who}
        them=${them}
        call=${call}
        code=${toString code}
      '';
      passAsFile = [ "props" ];
    } ''
      cp -r ${src}/res res
      chmod -R u+w res
      substitute ${src}/AndroidManifest.xml AndroidManifest.xml \
        --replace-fail @ID@ ${lib.escapeShellArg id} --replace-fail @LABEL@ ${lib.escapeShellArg label}
      substituteInPlace res/values/themes.xml --replace-fail @BG@ ${lib.escapeShellArg bg}

      mkdir assets
      cp "$propsPath" assets/app.properties
      cp ${icon} assets/icon.svg
      substitute ${src}/offline.html assets/offline.html \
        --replace-fail @PLACE@ ${lib.escapeShellArg place} --replace-fail @HINT@ ${lib.escapeShellArg hint} \
        --replace-fail @BG@ ${lib.escapeShellArg bg} --replace-fail @ACC@ ${lib.escapeShellArg accent} \
        --replace-fail @ONACC@ ${lib.escapeShellArg onAccent}

      python3 ${src}/icon-fg.py ${icon} > fg.svg
      for d in "mdpi 108" "hdpi 162" "xhdpi 216" "xxhdpi 324" "xxxhdpi 432"; do
        set -- $d
        mkdir -p res/mipmap-$1
        rsvg-convert -w $2 -h $2 fg.svg -o res/mipmap-$1/ic_fg.png
      done

      ${buildTools}/aapt2 compile --dir res -o res.zip
      ${buildTools}/aapt2 link -o app.apk -I ${androidJar} --manifest AndroidManifest.xml -A assets \
        --min-sdk-version ${toString minSdk} --target-sdk-version ${toString targetSdk} \
        --version-code ${toString code} --version-name ${version} res.zip
      cp ${dex}/classes.dex .
      touch -d @315532800 classes.dex   # a fixed date in the zip, not the build's
      zip -q -X app.apk classes.dex
      ${buildTools}/zipalign -p -f 4 app.apk $out
      ${buildTools}/zipalign -c 4 $out
    '';
in
{
  inherit version code minSdk build;
}
