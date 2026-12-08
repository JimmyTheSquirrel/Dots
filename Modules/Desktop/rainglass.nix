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
# very slowly on its own, and because the glass itself does not move — the
# wallpaper slides, the rain outside slides less, the drops and the
# condensation stay nailed to the monitor — the window gets depth rather than a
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
  flake.nixosModules.rainglass = { pkgs, lib, config, ... }:
  let
    cfg = config.my.rainglass;
    src = ../../Resources/Rainglass;
    skwd = inputs.skwd-wall-v2.packages.${pkgs.stdenv.hostPlatform.system};

    sources = pkgs.writeShellApplication {
      name = "rainglass-sources";
      runtimeInputs = [ skwd.deck pkgs.jq pkgs.ffmpeg-headless pkgs.coreutils ];
      text = builtins.readFile "${src}/rainglass-sources.sh";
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
        (builtins.readFile "${src}/rainglass.sh");
    };

    # ── Rainlock ────────────────────────────────────────────────────────────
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
      // noctalia's UI font, installed by Modules/Desktop/noctalia.nix.
      var textFont = "42dot Sans";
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

    # What noctalia runs (idle, session menu) and what a keybind would run.
    # Starting an active unit is a no-op, so locking twice is harmless.
    rainlock = pkgs.writeShellApplication {
      name = "rainlock";
      runtimeInputs = [ pkgs.systemd ];
      text = ''exec systemctl --user start rainlock.service'';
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

      # ── drift ─────────────────────────────────────────────────────────────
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
        idleSeconds = lib.mkOption {
          type = lib.types.ints.positive;
          default = 270;
          description = ''
            Lock after this long idle. Just before the screens go off (noctalia,
            300 s), so the lock is already up when they come back on.
          '';
        };
      };
    };

    config = lib.mkMerge [ {
      environment.systemPackages = [ rainglass ];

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
      # what the login stack grows (lastlog, systemd sessions, …) never
      # reaches the lock. The lock only authenticates; it opens no session.
      security.pam.services.rainlock = { };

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
      systemd.user.services.rainlock = {
        description = "Rainlock: the lock screen, with rain on the glass";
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
    ];
  };
}
