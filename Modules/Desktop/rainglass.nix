# ============================================================================
# Rainglass: rain on the glass, over the wallpaper (Sisyphus only)
# ============================================================================
#
# Mod+Shift+R toggles it (`rainglass toggle`). Later the weather will drive it
# through the same CLI (`rainglass preset storm`, `rainglass off`).
#
# Pieces, all in Resources/Rainglass/:
#   rain.frag             the shader, compiled here to rain.frag.qsb (Qt's format)
#   shell.qml             a Quickshell program: one bottom-layer surface per
#                         monitor drawing the wallpaper with the glass over it
#   rainglass-sources.sh  asks skwd which picture is on each monitor (a still
#                         frame for video / Wallpaper Engine wallpapers)
#   rainglass.sh          the `rainglass` CLI
#   preview.html          the WebGL look-dev page the look was settled on
#   lock.qml              Rainlock, the lock screen: the same rain over the
#                         wallpaper, the clock, the password, now playing
#
# Why a separate program and not niri: niri's custom shaders only exist for
# the window-open/close/resize animations, on the window being animated, for
# as long as the animation runs. Nothing in niri can run a shader continuously
# behind the windows.
#
# Why it draws the wallpaper itself: drops refract what is behind them, and a
# Wayland client cannot read another client's surface. So rainglass loads the
# same picture skwd is showing and fits it the same way; with no rain and no
# fog the shader's output is that picture unchanged, which is what lets it fade
# in over skwd-paper and away again with no visible seam.
#
# Drift (my.rainglass.drift, 2026-12-08): the view through the glass wanders
# very slowly on its own, and because the glass itself does not move â the
# wallpaper slides, the rain outside slides less, the drops and the
# condensation stay nailed to the monitor â the window gets depth rather than a
# sliding picture. It holds still on a monitor whose workspace has windows on
# it, which niri's event stream says. It replaced a mouse-following parallax the
# same day, which read as sloppy; Claude/rainglass.md has why and what it took.
#
# Why Quickshell: the whole program is one QML file plus the shader, both from
# nixpkgs and cached; nothing here is built from source except the shader
# (seconds). noctalia v5 is native C++, so Quickshell is new on this machine;
# Qt 6 was already in the closure via SDDM.
#
# It starts with the session (my.rainglass.atLogin, on since 2026-12-04: rock
# wants the desktop to come up raining). Mod+Shift+R lets the glass dry off and
# the program exits, so nothing runs while it is off; pressing it again starts
# the service again.
#
# Rainlock (my.rainglass.lock, 2026-12-04) is the lock screen built from the
# same pieces: its own Quickshell program holding an ext-session-lock, drawing
# the wallpaper with the rain over it, because nothing else is shown while the
# session is locked. noctalia's idle manager and the session menu's Lock start
# it; noctalia's own lock screen stays as the fallback (and still covers
# lock-before-suspend).
#
# Claude/rainglass.md has the rest: why it sits on the Bottom layer (skwd's
# surfaces, noctalia's widgets), following wallpaper changes, how to retune
# the look, and how the lock fails safe.
# ============================================================================
{ inputs, ... }:
{
  flake.nixosModules.rainglass = { pkgs, lib, config, activeUser, ... }:
  let
    cfg = config.my.rainglass;
    # ⚠ Read a file of it with `src + "/x"`, never "${src}/x": the second needs the
    # folder in the store first, so system-rebuild's read-only check (deploy.py's
    # check()) failed on every change in here until the next build.
    src = ../../Resources/Rainglass;
    skwd = inputs.skwd-wall-v2.packages.${pkgs.stdenv.hostPlatform.system};

    # Where the greeter's copy of the wallpaper lives. The SDDM greeter runs as
    # the `sddm` user and /home/<user> is 0700, so it cannot read the picture
    # where skwd keeps it; a user path unit drops a world-readable JPEG here on
    # every wallpaper change (greeterWall below). Named once, because the
    # script, the tmpfiles rule and defaults.js all have to agree on it.
    greeterDir = "/var/lib/rainglass-greeter";

    sources = pkgs.writeShellApplication {
      name = "rainglass-sources";
      runtimeInputs = [ skwd.deck pkgs.jq pkgs.ffmpeg-headless pkgs.coreutils ];
      text = builtins.readFile (src + "/rainglass-sources.sh");
    };

    # my.rainglass, handed to shell.qml as a JS library. A rebuild changes the
    # defaults; `rainglass set` changes the running program until it next stops.
    num = lib.strings.floatToString;
    defaults = pkgs.writeText "rainglass-defaults.js" ''
      .pragma library
      // Generated from my.rainglass by Modules/Desktop/rainglass.nix. Do not edit.
      var rain = ${num cfg.rain};
      var fog = ${num cfg.fog};
      var dropSize = ${num cfg.dropSize};
      var speed = ${num cfg.speed};
      var wind = ${num cfg.wind};
      var outside = ${num cfg.outside};
      var gloom = ${num cfg.gloom};
      var lightning = ${lib.boolToString cfg.lightning};
      var drift = ${lib.boolToString cfg.drift.enable};
      var driftTravel = ${num cfg.drift.travel};
      var driftPeriod = ${num cfg.drift.period};
      var driftSettle = ${num cfg.drift.settle};
      var driftDepth = ${num cfg.drift.depth};
      var driftDesktopOnly = ${lib.boolToString cfg.drift.desktopOnly};
      // Which workspaces have windows, for drift.desktopOnly. The compositor's
      // own niri, so the IPC always matches the running version.
      var niriEvents = [ "${lib.getExe' config.programs.niri.package "niri"}", "msg", "--json", "event-stream" ];
      var helm = "${skwd.deck}/bin/skwd-helm";
      var sourcesCmd = "${lib.getExe sources}";
      // Where the greeter looks for the desktop's current wallpaper. Only the
      // greeter reads this: shell.qml and lock.qml ask skwd directly, because
      // they run as the user and can.
      var greeterWall = "file://${greeterDir}/wallpaper.jpg";
    '';

    # The directory Quickshell runs: `qs --path <this>`. The CLI and the service
    # must name the SAME path, because that is how `qs ipc` finds the instance.
    shell = pkgs.runCommand "rainglass-shell" {
      nativeBuildInputs = [ pkgs.qt6.qtshadertools ];
    } ''
      mkdir -p $out
      cp ${src}/shell.qml $out/shell.qml
      cp ${defaults} $out/defaults.js
      # SPIR-V (Vulkan) is always included; GLSL 330 / 300 es for the OpenGL RHI.
      qsb --glsl "330,300 es" -o $out/rain.frag.qsb ${src}/rain.frag
    '';

    rainglass = pkgs.writeShellApplication {
      name = "rainglass";
      runtimeInputs = [ pkgs.quickshell pkgs.coreutils pkgs.systemd ];
      text = builtins.replaceStrings [ "@shell@" ] [ "${shell}" ]
        (builtins.readFile (src + "/rainglass.sh"));
    };

    # ââ Rainlock ââââââââââââââââââââââââââââââââââââââââââââââââââââââââââââ
    # The visualizer's bar count, here once: cava's config and lock.qml's row.
    bars = 48;

    # cava for the lock's visualizer: raw ascii on stdout, `;` between bars and
    # a frame per line, each bar 0-100. lock.qml runs it only while something
    # plays. PipeWire's `auto` source is the default sink's monitor.
    cavaConf = pkgs.writeText "rainlock-cava.conf" ''
      [general]
      framerate = 60
      bars = ${toString bars}
      autosens = 1
      sleep_timer = 0

      [input]
      method = pipewire
      source = auto

      [output]
      method = raw
      raw_target = /dev/stdout
      data_format = ascii
      ascii_max_range = 100
      bar_delimiter = 59
      frame_delimiter = 10
      channels = mono
      mono_option = average

      [smoothing]
      noise_reduction = 77
    '';

    lockJs = pkgs.writeText "rainlock.js" ''
      .pragma library
      // Generated by Modules/Desktop/rainglass.nix. Do not edit.
      var pamService = "rainlock";
      var pamDir = "/etc/pam.d";
      var bars = ${toString bars};
      var cavaCmd = [ "${pkgs.cava}/bin/cava", "-p", "${cavaConf}" ];
      // Where the desktop's rain and drift are, read once before locking so
      // the lock starts exactly there (lock.qml, "drift").
      var desktopCmd = [ "${lib.getExe rainglass}", "status" ];
      // noctalia's UI font, installed by Modules/Desktop/noctalia.nix.
      var textFont = "42dot Sans";
      // Arriving and leaving: niri's own crossfade, which draws over the lock
      // (lock.qml, "arriving"). `--delay-ms` is appended per use.
      var transition = [ "${lib.getExe' config.programs.niri.package "niri"}", "msg", "action", "do-screen-transition" ];
      // How long niri holds the frozen desktop before fading it, so the lock's
      // first frame is up underneath it: niri's own default.
      var inDelayMs = 250;
      // The longest the lock waits for the wallpapers before taking the lock
      // without them. Mod+L must always lock promptly.
      var armMaxMs = 900;
      // Booting into the lock (my.rainglass.lock.atBoot): skwd may not be
      // answering yet, so ask it again this many times, 300 ms apart...
      var bootSourceTries = 8;
      // ...then draw this instead on every monitor: the greeter's copy of the
      // wallpaper, or "" for the plain rain when the greeter is off.
      var bootFallback = "${lib.optionalString cfg.greeter.enable "${greeterDir}/wallpaper.jpg"}";
      // The longest the black veil waits for the pictures before lifting.
      var bootMaxMs = ${toString bootMaxMs};
    '';

    # The lock's own Quickshell directory. Same shader and defaults as the
    # rain on the desktop, so the two always look alike. The fonts are copied
    # in and loaded by path, so the lock depends on nothing fontconfig knows.
    lockShell = pkgs.runCommand "rainlock-shell" { } ''
      mkdir -p $out/fonts
      cp ${src}/lock.qml $out/shell.qml
      cp ${shell}/rain.frag.qsb $out/rain.frag.qsb
      cp ${defaults} $out/defaults.js
      cp ${lockJs} $out/lock.js
      # Anurati has no digits, so the time and date are Orbitron Light.
      cp ${../../Resources/Fonts/Anurati-Regular.otf} $out/fonts/Anurati.otf
      cp "${pkgs.orbitron}/share/fonts/opentype/Orbitron Light.otf" $out/fonts/Orbitron-Light.otf
    '';

    # ── booting into the lock (my.rainglass.lock.atBoot) ────────────────────
    # The black veil: how long niri holds the screen black at session start if
    # Rainlock never lifts it (a crash loop, a missing unit). Rainlock lifts it
    # itself within bootMaxMs; this is only the backstop.
    veilMs = 8000;
    bootMaxMs = 4000;

    # Was this session started by SDDM's autologin? Exit 0 if so. Both the veil
    # and rainlock-boot ask, so a session logged into at the greeter (after a
    # logout), where the password has just been typed, gets neither.
    autologinCheck = pkgs.writeShellApplication {
      name = "rainlock-autologin-check";
      runtimeInputs = [ pkgs.systemd pkgs.coreutils ];
      text = ''
        sid=''${XDG_SESSION_ID:-}
        if [[ -z $sid ]]; then
          sid=$(loginctl show-user "$(id -u)" -p Display --value 2>/dev/null || true)
        fi
        [[ -n $sid ]] || exit 1
        [[ $(loginctl show-session "$sid" -p Service --value 2>/dev/null) == sddm-autologin ]]
      '';
    };

    # niri's spawn-at-startup runs this by bare name, first, before anything
    # else can draw (Modules/Desktop/niri.nix). It freezes niri's first frame,
    # which is black (layout.background-color), on every monitor; Rainlock's
    # boot mode lifts it with a crossfade once the lock is drawn.
    rainlockVeil = pkgs.writeShellApplication {
      name = "rainlock-veil";
      text = ''
        ${lib.getExe autologinCheck} || exit 0
        exec ${lib.getExe' config.programs.niri.package "niri"} msg action do-screen-transition --delay-ms ${toString veilMs}
      '';
    };

    # rainlock.service and rainlock-boot.service: one program, one way of
    # failing safe (see the comment on rainlock.service below).
    lockUnit = {
      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      onFailure = [ "rainlock-fallback.service" ];
      startLimitIntervalSec = 30;
      startLimitBurst = 4;
      serviceConfig = {
        ExecStart = "${lib.getExe' pkgs.quickshell "qs"} --path ${lockShell}";
        Restart = "on-failure";
        RestartSec = "250ms";
        SuccessExitStatus = "3";
      };
    };

    # What noctalia runs (idle, session menu) and what a keybind would run.
    # Starting an active unit is a no-op, so locking twice is harmless.
    rainlock = pkgs.writeShellApplication {
      name = "rainlock";
      runtimeInputs = [ pkgs.systemd ];
      text = ''exec systemctl --user start rainlock.service'';
    };

    # ── the greeter ─────────────────────────────────────────────────────────────
    # The SDDM theme: the same shader, the same defaults.js and the same fonts
    # as Rainlock, with Resources/Rainglass/greeter/Main.qml in place of
    # lock.qml. Modules/Boot/sddm.nix picks it up through
    # my.rainglass.greeter.theme when my.sddm.theme = "rainglass" — it is built
    # here because everything in it belongs to Rainglass, and because that is
    # what keeps the login screen and the lock screen from drifting apart.
    greeterTheme = pkgs.runCommand "rainglass-sddm-greeter" { } (''
      t=$out/share/sddm/themes/rainglass
      mkdir -p $t/fonts
      cp ${src}/greeter/Main.qml $t/Main.qml
      cp ${src}/greeter/metadata.desktop $t/metadata.desktop
      cp ${src}/greeter/theme.conf $t/theme.conf
      cp ${shell}/rain.frag.qsb $t/rain.frag.qsb
      cp ${defaults} $t/defaults.js
      # Loaded by path, as Rainlock loads them, so the greeter depends on
      # nothing fontconfig knows — and SDDM's own user has no fontconfig cache.
      cp ${../../Resources/Fonts/Anurati-Regular.otf} $t/fonts/Anurati.otf
      cp "${pkgs.orbitron}/share/fonts/opentype/Orbitron Light.otf" $t/fonts/Orbitron-Light.otf
    '' + lib.optionalString (cfg.greeter.wallpaper != null) ''
      # The fallback picture, for a greeter that has never had a session behind
      # it to copy one from (a fresh install). Re-encoded so the greeter's Qt
      # needs no plugin beyond JPEG.
      ${lib.getExe pkgs.ffmpeg-headless} -nostdin -loglevel error \
        -i ${cfg.greeter.wallpaper} -frames:v 1 -update 1 -q:v 3 $t/wallpaper.jpg
    '');

    # Copies the desktop's current wallpaper into greeterDir. Run once when the
    # session comes up and again whenever skwd changes the wallpaper.
    greeterWall = pkgs.writeShellApplication {
      name = "rainglass-greeter-wall";
      runtimeInputs = [ sources pkgs.jq pkgs.ffmpeg-headless pkgs.coreutils ];
      text = builtins.replaceStrings
        [ "@dir@" "@output@" ]
        [ greeterDir (toString cfg.greeter.output) ]
        (builtins.readFile (src + "/greeter-wall.sh"));
    };

    fraction = desc: default: lib.mkOption {
      type = lib.types.numbers.between 0.0 1.0;
      inherit default;
      description = desc;
    };
  in
  {
    # Defaults: rock's tuning, settled on preview.html on 2026-12-02 (draft 9).
    # These are also the "rain" preset; the other presets are fixed in shell.qml.
    options.my.rainglass = {
      atLogin = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Start raining with the session. Mod+Shift+R still dries the glass off
          (and the program exits) and brings the rain back.
        '';
      };

      rain = fraction "How much water is on the glass." 0.40;
      fog = fraction "Condensation between the drops." 0.55;
      outside = fraction "Streaks of rain falling behind the glass." 0.45;
      gloom = fraction "Overcast dimming of the whole scene." 0.30;

      dropSize = lib.mkOption {
        type = lib.types.numbers.between 0.5 2.0;
        default = 0.75;
        description = "Scale of every drop. Presets never change it.";
      };
      speed = lib.mkOption {
        type = lib.types.numbers.between 0.2 2.5;
        default = 1.0;
        description = "How fast drops form, run and fade.";
      };
      wind = lib.mkOption {
        type = lib.types.numbers.between (-1.0) 1.0;
        default = 0.10;
        description = "Slant of the runners and the rain outside, -1 to 1.";
      };
      lightning = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          A double flash every 6 to 18 seconds while it rains (rarer in light
          rain), in any preset. Presets never change it. Off by default since
          2026-12-08 (rock's call); `rainglass set lightning on` or the Control
          page's switch turns it on until the rain next stops.
        '';
      };

      # ââ drift âââââââââââââââââââââââââââââââââââââââââââââââââââââââââââââ
      # The view through the glass wanders slowly on its own. The glass does
      # not move: the wallpaper slides, the rain outside slides less, the drops
      # and the condensation stay put, and that difference is the whole effect.
      # Picked by feel on a workshop page with rock on 2026-12-08 ("really like
      # that just as a slow passive effect"), over four mouse-driven styles.
      drift = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            The slow wander. `rainglass set drift off`, or the Drift switch on
            the Control page, stops it until the rain next stops; this is the
            lasting setting.
          '';
        };
        travel = lib.mkOption {
          type = lib.types.numbers.between 0.0 0.05;
          default = 0.009;
          description = ''
            How far the view goes at the end of a swing, as a fraction of a
            monitor's height, so both axes move the same number of pixels and
            a 21:9 feels like a 16:9. 0.009 is about 10 px on 1080 lines.
            Every monitor follows the same path, as one pane of glass would.
          '';
        };
        period = lib.mkOption {
          type = lib.types.numbers.between 5.0 300.0;
          default = 20.0;
          description = ''
            Seconds for one sideways swing. Up-and-down runs at two thirds of
            it, so the path is a slow figure that repeats every two swings.
          '';
        };
        settle = lib.mkOption {
          type = lib.types.numbers.between 0.05 10.0;
          default = 2.0;
          description = ''
            Seconds for the view to ease home when windows cover a monitor
            (or drift is turned off), and back out again when they go.
          '';
        };
        depth = fraction ''
          How much of the drift the rain falling outside takes. It hangs between
          the glass and the wallpaper, so it should move less than the
          wallpaper: that is what makes the view read as having depth rather
          than as a sliding picture. 1 would put it on the wallpaper, 0 on the
          glass.
        '' 0.35;
        desktopOnly = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Hold still on a monitor whose current workspace has windows on it,
            see-through ones included (kitty is 70% opaque): a wallpaper
            wandering behind text is a distraction, not depth. Read from niri's
            event stream; if niri can't be reached it drifts everywhere.
          '';
        };
      };

      lock = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Rainlock: the lock screen with the rain over the wallpaper, used
            for the idle lock and the session menu's Lock. noctalia's own lock
            screen stays as the fallback and still locks before suspend.
          '';
        };
        atBoot = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Boot straight into the session and land on Rainlock: the lock
            screen is the login screen. SDDM logs in on its own (autologin),
            niri starts with the screen held black, Rainlock takes the lock
            before anything of the desktop shows, and the password dissolves
            the lock into a desktop that is already up. SDDM's greeter is still
            what a logout lands on. The lock's PAM service opens the login
            keyring, since autologin had no password to open it with.
          '';
        };
        idleSeconds = lib.mkOption {
          type = lib.types.ints.positive;
          default = 270;
          description = ''
            Lock after this long idle. Just before the screens go off (noctalia,
            300 s), so the lock is already up when they come back on.
          '';
        };
      };

      greeter = {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = false;
          description = ''
            Build the SDDM greeter theme with the rain on it, and keep a
            world-readable copy of the wallpaper for it to draw. Setting
            `my.sddm.theme = "rainglass"` is what actually puts it on the login
            screen; this only has to be on for that theme to exist.
          '';
        };

        wallpaper = lib.mkOption {
          type = lib.types.nullOr lib.types.path;
          default = null;
          example = lib.literalExpression "./Resources/Rainglass/greeter-fallback.jpg";
          description = ''
            A picture baked into the theme, shown only before the greeter has
            ever had a session behind it to copy a wallpaper from  14 in practice
            the first boot of a fresh install, and nothing after that. Left
            null the greeter rains over its dark gradient instead, which is
            what the shader draws with no picture at all.
          '';
        };

        output = lib.mkOption {
          type = lib.types.nullOr lib.types.str;
          default = null;
          example = "DP-2";
          description = ''
            Which monitor's wallpaper the greeter shows. Every screen of the
            greeter draws the same one picture, so on a two-monitor desk this
            picks whose. Null takes whichever output skwd names first.
          '';
        };

        theme = lib.mkOption {
          type = lib.types.package;
          readOnly = true;
          internal = true;
          default = greeterTheme;
          description = ''
            The built theme, for Modules/Boot/sddm.nix to put on SDDM's theme
            path. Read-only: the theme is made of Rainglass's own shader,
            defaults and fonts, so it is built here and nowhere else.
          '';
        };
      };
    };

    config = lib.mkMerge [ {
      environment.systemPackages = [ rainglass ];

      assertions = [ {
        assertion = cfg.lock.atBoot -> cfg.lock.enable;
        message = "my.rainglass.lock.atBoot logs in with no password and relies on Rainlock to ask for it, so it needs my.rainglass.lock.enable.";
      } ];

      # Started with the session (atLogin), and by `rainglass` after an `off`.
      # Exits on its own once the glass has dried after `rainglass off`, so
      # Restart stays off: an exit is the normal end, not a crash to recover
      # from. At login it can be up before skwd answers; it draws nothing and
      # keeps the glass dry until skwd names a picture (shell.qml, `seen`).
      #
      # A switch doesn't restart user units, so after one that changes `shell`
      # this keeps running the old store path until it next stops. The CLI
      # reaches it by its pid (rainglass.sh), not its path, for that reason.
      systemd.user.services.rainglass = {
        description = "Rainglass: rain on the glass, over the wallpaper";
        wantedBy = lib.optional cfg.atLogin "graphical-session.target";
        partOf = [ "graphical-session.target" ];
        after = [ "graphical-session.target" "skwd-walld.service" ];
        serviceConfig = {
          ExecStart = "${lib.getExe' pkgs.quickshell "qs"} --no-duplicate --path ${shell}";
          Restart = "no";
        };
      };
    }

    (lib.mkIf cfg.lock.enable {
      environment.systemPackages = [ rainlock ];

      # lock.qml's PamContext asks for this service by name: NixOS's ordinary
      # password check (pam_unix). A service of its own rather than `login`, so
      # what the login stack grows (lastlog, systemd sessions, â¦) never
      # reaches the lock. The lock only authenticates; it opens no session.
      #
      # gnome-keyring (on with programs.niri): its auth module, given the
      # password, opens the login keyring if the daemon is running and it is
      # shut. Nothing for an ordinary lock, where it is open already; after
      # an autologin (lock.atBoot) this is what opens it.
      security.pam.services.rainlock.enableGnomeKeyring = config.services.gnome.gnome-keyring.enable;

      # One lock at a time: `systemctl start` on an active unit does nothing.
      #
      # Exit 0 is an unlock (lock.qml gives the lock back, then quits). Exit 3
      # is the compositor refusing the lock because another locker holds it,
      # so the screen is locked anyway: done, not a failure.
      #
      # Anything else is a crash. niri keeps the session locked and blanked
      # when a lock client dies, and takes a new one over ("replacing existing
      # dead lock"), so Restart brings the rain lock straight back. If it keeps
      # dying, the start limit gives up, the unit fails, and OnFailure locks
      # with noctalia's own lock screen instead: never a session left blank
      # with nothing to type into for long.
      systemd.user.services.rainlock = lockUnit // {
        description = "Rainlock: the lock screen, with rain on the glass";
      };
      systemd.user.services.rainlock-fallback = {
        description = "Rainlock kept failing: lock with noctalia's own lock screen";
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${lib.getExe config.programs.noctalia.package} msg session lock";
        };
      };

      # noctalia drives both ways in: its idle manager (ext-idle-notify, which
      # already honours every idle inhibitor) and the session menu's Lock.
      my.noctalia.lockCommand = lib.getExe rainlock;
      my.noctalia.lockedSettingsExtra.idle.behavior.rainlock = {
        enabled = true;
        timeout = cfg.lock.idleSeconds;
        action = "command";
        command = lib.getExe rainlock;
      };
    })

    # ── booting into the lock ───────────────────────────────────────────────
    # rock, 2026-12-15: SDDM handing over to niri was "just a full black swap".
    # The greeter and the session are two programs on two VTs, so no fade can
    # join them. Instead SDDM logs in on its own and the first thing on screen
    # is Rainlock, which then dissolves into a desktop that is already up.
    # Claude/rainglass.md -> Booting into the lock.
    (lib.mkIf (cfg.lock.enable && cfg.lock.atBoot) {
      # The first start of SDDM only; a logout lands on the greeter
      # (services.displayManager.sddm.autoLogin.relogin stays false).
      services.displayManager.autoLogin = {
        enable = true;
        user = activeUser;
      };

      # On PATH for niri's spawn-at-startup, which runs it by bare name.
      environment.systemPackages = [ rainlockVeil ];

      # The lock, at the start of an autologin session only. Its own unit so
      # that it can carry RAINLOCK_ARRIVE (lock.qml: take the lock at once,
      # lift the veil once drawn) and the autologin check; a later Mod+L
      # while it is up is refused by niri and exits 3, as any second lock does.
      systemd.user.services.rainlock-boot = lockUnit // {
        description = "Rainlock at boot: the lock screen as the login screen";
        wantedBy = [ "graphical-session.target" ];
        serviceConfig = lockUnit.serviceConfig // {
          ExecCondition = lib.getExe autologinCheck;
          Environment = "RAINLOCK_ARRIVE=boot";
        };
      };
    })

    (lib.mkIf cfg.greeter.enable {
      # The theme itself goes on SDDM's theme path through
      # Modules/Boot/sddm.nix (my.sddm.theme = "rainglass"), which reads
      # my.rainglass.greeter.theme. All this half does is keep the picture there.
      environment.systemPackages = [ greeterWall ];

      # Owned by the user, because a user service writes it; 0755 because the
      # `sddm` user reads it. Nothing secret is in it  14 it is the same picture
      # anyone looking at the screen can see.
      systemd.tmpfiles.rules = [
        "d ${greeterDir} 0755 ${activeUser} users -"
      ];

      # Once when the session comes up, so a wallpaper set before this existed
      # still reaches the greeter, and again on every change (the .path below).
      systemd.user.services.rainglass-greeter-wall = {
        description = "Copy the wallpaper where the SDDM greeter can read it";
        wantedBy = [ "graphical-session.target" ];
        partOf = [ "graphical-session.target" ];
        after = [ "graphical-session.target" "skwd-walld.service" ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = lib.getExe greeterWall;
        };
      };

      # skwd writes last-wallpaper.json after it applies one, which is the one
      # file that changes for every kind of wallpaper (static, video, Wallpaper
      # Engine). PathChanged, not PathExists: this fires on each write, and the
      # service above covers the first copy.
      #
      # A path unit is cheap where `skwd-helm watch` would be another
      # process for the session to carry; rainglass itself already watches, and
      # it has to, because it redraws. This only has to copy a file.
      systemd.user.paths.rainglass-greeter-wall = {
        description = "Watch for the wallpaper changing, for the SDDM greeter";
        wantedBy = [ "graphical-session.target" ];
        partOf = [ "graphical-session.target" ];
        pathConfig.PathChanged = "%h/.cache/skwd-wall-v2/last-wallpaper.json";
      };
    })
    ];
  };
}
