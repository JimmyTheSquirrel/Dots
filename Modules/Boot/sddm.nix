# SDDM greeter — a single qylock theme, chosen per host.
#
#   Sisyphus: nier-automata      (my.sddm.theme = "nier-automata")
#   Elektra:  women-umbrella     (my.sddm.theme = "women-umbrella")
#
# This replaced two near-identical modules, sddm-nier.nix and sddm-umbrella.nix.
# Both called qylock's `mkSddmThemes { }`, which copies ALL ~40 of its themes —
# 526 MB, into the system closure — to use one (nier-automata is 236 KB,
# women-umbrella 3.3 MB). It also forced an evaluation of qylock's own nixpkgs
# import just to reach that builder.
#
# The builder does nothing else these two themes need: its only extra step is
# `mkConfEdits`, a set of theme.conf seds for terraria / Genshin / clockwork /
# osu. Each theme directory is self-contained (Main.qml, metadata.desktop,
# theme.conf, bg.png, font/), so copying the one directory out of the flake
# source is the whole build.
#
# Owning the theme here is also what makes the two mutually exclusive by
# construction: an enum cannot hold two values, so there is no longer a way to
# import both greeters and collide two share/sddm/themes packages in the profile.
{ inputs, ... }: {
  flake.nixosModules.sddm = { config, pkgs, lib, ... }: let
    themeName = config.my.sddm.theme;

    # "rainglass" is not a qylock theme: it is Rainglass's own greeter, built by
    # Modules/Desktop/rainglass.nix out of the same shader, defaults and fonts
    # as the lock screen, so the screen you log in at and the screen you unlock
    # at are the same screen. It is built there, not here, because every piece
    # of it belongs to Rainglass — this module only puts it on SDDM's theme path.
    #
    # The `if` is what keeps this lazy: a host that does not import rainglass
    # has no my.rainglass to read, and never evaluates this branch.
    theme = if themeName == "rainglass"
            then config.my.rainglass.greeter.theme
            else qylockTheme;

    qylockTheme = pkgs.runCommand "qylock-sddm-${themeName}" { } (''
      mkdir -p $out/share/sddm/themes
      cp -r ${inputs.qylock}/themes/${themeName} $out/share/sddm/themes/${themeName}
      # `cp -r` from the store carries the source's read-only mode onto the copied
      # directories, so nothing under it is writable until we say so.
      chmod -R u+w $out/share/sddm/themes/${themeName}
    '' + lib.optionalString (themeName == "nier-automata") ''
      # The theme's FontLoader (Main.qml:57) takes the first *.ttf/*.otf a
      # FolderListModel finds in the theme's own `font/` directory — so the font
      # has to live inside the theme package, not in `fonts.packages`. Upstream
      # ships that directory holding only a .gitkeep (FOT-Rodin is copyrighted and
      # can't be redistributed), which is why untouched qylock falls back to Qt's
      # default sans.
      #
      # women-umbrella needs none of this: upstream ships font/Itim-Regular.ttf
      # inside its theme directory, which is where its FontLoader (Main.qml:34)
      # looks.
      install -Dm444 ${../../Resources/Fonts/FOT-Rodin-Pro-DB.otf} \
        $out/share/sddm/themes/nier-automata/font/rodin.otf
    '');
  in {
    options.my.sddm.theme = lib.mkOption {
      type = lib.types.enum [ "nier-automata" "women-umbrella" "rainglass" ];
      description = ''
        Which theme the SDDM greeter shows. Only this one theme is built into
        the system.

        "rainglass" is ours: the rain on the glass over the wallpaper, in the
        same type as the lock screen (Modules/Desktop/rainglass.nix builds it,
        and my.rainglass.greeter.enable has to be on). The others are qylock's.
        To offer another of those, add its directory name (under qylock's
        themes/) to the enum, after checking whether it needs a font dropped
        into its font/ directory the way nier-automata does.
      '';
    };

    config = {
      # my.rainglass is only declared on a host that imports rainglass, and
      # greeter.enable is what builds the theme at all. lib.optionals keeps the
      # read lazy, so this never looks at my.rainglass on a host without it.
      assertions = lib.optionals (themeName == "rainglass") [{
        assertion = config.my.rainglass.greeter.enable;
        message = ''
          my.sddm.theme = "rainglass" needs my.rainglass.greeter.enable = true:
          the theme is built by Modules/Desktop/rainglass.nix, and without it
          SDDM would fall back to its built-in embedded greeter.
        '';
      }];

      services.displayManager.sddm = {
        enable = true;
        theme = themeName;

        # extraPackages contributes lib/qt-6/qml to the greeter's QML import path.
        # qt5compat is load-bearing for the two qylock themes: their Main.qml
        # import Qt5Compat.GraphicalEffects (and Qt.labs.folderlistmodel), and
        # without it SDDM logs `module "Qt5Compat.GraphicalEffects" is not
        # installed` and silently falls back to its built-in embedded theme —
        # which looks like "the theme didn't apply" rather than an error.
        #
        # The rainglass greeter needs none of them: QtQuick.Effects and
        # QtQuick.Shapes both ship inside qtdeclarative, which SDDM already has.
        # They stay listed because the option is one value for every theme.
        extraPackages = [
          theme
          pkgs.qt6.qt5compat
          pkgs.qt6.qtmultimedia
          pkgs.qt6.qtsvg
        ];

        settings.General = {
          # SDDM's compiled-in default for InputMethod is `qtvirtualkeyboard`, and
          # the NixOS module only overrides it for the kwin-wayland greeter. Left
          # unset, an on-screen keyboard docks over the lower half of the screen
          # and squashes the theme's layout into a letterbox.
          InputMethod = "";

          # Same cursor as the session (XCURSOR_* in Modules/Desktop/desktop.nix),
          # so the pointer does not change shape between greeter and desktop.
          CursorTheme = "Bibata-Modern-Classic";
          CursorSize = 24;
        };
      };

      # Puts the theme under /run/current-system/sw/share/sddm/themes, which is
      # where SDDM's ThemeDir points.
      environment.systemPackages = [ theme ];

      # ── Plymouth → greeter with no black in between ───────────────────────
      # SDDM does not talk to Plymouth, so NixOS orders it AFTER
      # plymouth-quit.service (sddm.nix in nixpkgs, copied from upstream's
      # unit): Plymouth quits and clears the screen, the console shows for a
      # moment, and only then does X start. That is the black between the
      # splash and the greeter.
      #
      # GDM's NixOS module solves the same thing, and this copies it: the
      # display manager CONFLICTS with plymouth-quit (so it is never run), and
      # instead Plymouth is told to `deactivate` (stop drawing, let go of the
      # display) just before SDDM starts and to `quit --retain-splash` (exit
      # WITHOUT clearing the screen) once it has. SDDM starts Xorg with
      # `-background none` (XorgDisplayServer.cpp), which keeps whatever is on
      # the screen as the root window until the greeter maps — so the splash's
      # last frame stays up until the greeter covers it.
      #
      # ⚠ plymouth-quit is taken out of multi-user.target's wants as GDM does:
      # with the Conflicts in place, a `switch` that starts multi-user.target
      # would otherwise start plymouth-quit and STOP the display manager —
      # the whole graphical session — to do it.
      #
      # onFailure: if the display manager dies, Plymouth must not sit on the
      # screen forever. All three commands are `-` (failure ignored): with no
      # plymouthd running (a `switch`, a restart of SDDM) they have nothing to
      # talk to, and that must not stop SDDM starting.
      systemd.services = lib.mkIf config.boot.plymouth.enable {
        display-manager = {
          conflicts = [ "plymouth-quit.service" ];
          onFailure = [ "plymouth-quit.service" ];
          serviceConfig.ExecStartPre = [ "-${config.boot.plymouth.package}/bin/plymouth deactivate" ];
          serviceConfig.ExecStartPost = [ "-${config.boot.plymouth.package}/bin/plymouth quit --retain-splash" ];
        };
        plymouth-quit.wantedBy = lib.mkForce [ ];
      };
    };
  };
}
