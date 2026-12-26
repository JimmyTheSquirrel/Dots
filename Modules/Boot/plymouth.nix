{ ... }: {
  flake.nixosModules.plymouth = { config, lib, pkgs, hostName, ... }: let
    cfg = config.my.plymouth;

    # ── the constellation ─────────────────────────────────────────────────────
    # A stag, as a constellation, in a night of its own: the host's name in
    # Anurati underneath, and a loading bar under that. A light goes through the
    # stag from star to star, left to right, and a small star runs along the bar
    # the same way. There are three nights, my.plymouth.scene. (rock, 2026-12-26.
    # The one before was the rebuild panel's drawing on plain black, "super
    # basic", with a bar that went right to left; before that, seven stars, which
    # the GRUB menu still has: ./_constellation.nix.)
    #
    # None of it is a picture in the repo: Resources/Plymouth/constellation.py
    # paints it all as the theme is built, about a quarter of a minute, and writes
    # down where everything goes (layout.script). constellation.script moves it.
    constellation = pkgs.runCommand "plymouth-constellation" {
      nativeBuildInputs = [ (pkgs.python3.withPackages (p: [ p.numpy p.pillow ])) ];
    } ''
      d=$out/share/plymouth/themes/constellation
      mkdir -p $d

      python3 -B ${../../Resources/Plymouth}/constellation.py ${cfg.scene} \
        ${lib.escapeShellArg (lib.toUpper hostName)} ${../../Resources/Fonts/Anurati-Regular.otf} $d

      cat $d/layout.script ${../../Resources/Plymouth}/constellation.script > $d/constellation.script
      rm $d/layout.script

      cat > $d/constellation.plymouth <<EOF
      [Plymouth Theme]
      Name=Constellation
      Description=A stag made of stars, in a night of its own
      ModuleName=script

      [script]
      ImageDir=$d
      ScriptFile=$d/constellation.script
      EOF
    '';

    # ── the picture splash ────────────────────────────────────────────────────
    # A still picture over every screen with three small dots breathing under
    # it, instead of the spinner's black. Built only for theme "picture".
    # Pointed at the GRUB menu's own background (the Rainglass still, which is
    # how Sisyphus booted before the constellation), the boot goes GRUB's
    # picture → the same picture while the kernel and the initrd run → the
    # greeter, with no black stretch in the middle.
    #
    # ⚠ Plymouth does NOT lay monitors out side by side. Its script plugin
    # stacks every display CENTRED on one canvas of the largest width × the
    # largest height (script-lib-sprite.c, update_displays), so one sprite at
    # (0,0) sized to that canvas covers them all: DP-2 shows the whole frame,
    # HDMI-A-1 the middle 1920 of it — the same crop GRUB uses. The canvas can
    # grow while the splash is up (a second GPU output appears), so the scale
    # is redone whenever Window.GetWidth()/GetHeight() change.
    #
    # Plymouth loads PNG and BMP, and the file lands in the initrd, so it is
    # re-encoded as a PNG without alpha to keep it small.
    pictureTheme = pkgs.runCommand "plymouth-theme-picture" {
      nativeBuildInputs = [ pkgs.imagemagick ];
    } ''
      t=$out/share/plymouth/themes/picture
      mkdir -p $t
      magick ${cfg.picture} -background "#06080b" -flatten -alpha off \
        -define png:compression-level=9 PNG24:$t/picture.png
      magick -size 24x24 xc:none -fill white -draw "circle 11.5,11.5 11.5,4" \
        -resize 8x8 PNG32:$t/dot.png

      cat > $t/picture.plymouth <<EOF
      [Plymouth Theme]
      Name=picture
      Description=A still picture, three dots breathing under it
      ModuleName=script

      [script]
      ImageDir=$t
      ScriptFile=$t/picture.script
      EOF

      cp ${pictureScript} $t/picture.script
    '';

    pictureScript = pkgs.writeText "picture.script" ''
      # The splash's own background, for the frames before the picture is up
      # and around it on a canvas it does not cover. The greeter's colour.
      Window.SetBackgroundTopColor(0.024, 0.031, 0.043);
      Window.SetBackgroundBottomColor(0.024, 0.031, 0.043);

      pic.image = Image("picture.png");
      pic.sprite = Sprite();
      pic.sprite.SetZ(0);
      pic.w = 0;
      pic.h = 0;

      dot.image = Image("dot.png");
      for (i = 0; i < 3; i++) {
        dots[i] = Sprite(dot.image);
        dots[i].SetZ(10);
        dots[i].SetOpacity(0);
      }

      t = 0;

      # Cover the canvas, cropping what does not fit, centred.
      fun fit() {
        W = Window.GetWidth();
        H = Window.GetHeight();
        if (W != pic.w || H != pic.h) {
          pic.w = W;
          pic.h = H;
          iw = pic.image.GetWidth();
          ih = pic.image.GetHeight();
          s = Math.Max(W / iw, H / ih);
          sw = Math.Int(iw * s + 0.5);
          sh = Math.Int(ih * s + 0.5);
          pic.sprite.SetImage(pic.image.Scale(sw, sh));
          pic.sprite.SetX(Window.GetX() + Math.Int((W - sw) / 2));
          pic.sprite.SetY(Window.GetY() + Math.Int((H - sh) / 2));
          for (i = 0; i < 3; i++) {
            dots[i].SetX(Window.GetX() + Math.Int(W / 2) + (i - 1) * 22 - 4);
            dots[i].SetY(Window.GetY() + Math.Int(H * 0.82));
          }
        }
      }

      # 50 refreshes a second. Each dot breathes on a 1.6 s cycle, a third of
      # a cycle behind the one before it — quiet enough to sit under the
      # rain, enough to show the machine is not hung.
      fun refresh() {
        fit();
        t++;
        for (i = 0; i < 3; i++) {
          a = (t / 50) * 2 * 3.14159 / 1.6 - i * 2.0944;
          dots[i].SetOpacity(0.15 + 0.45 * (Math.Cos(a) + 1) / 2);
        }
      }
      Plymouth.SetRefreshFunction(refresh);

      # Asked to go quiet (the display manager is taking over): stop the dots
      # so the frame Plymouth leaves on screen is the bare picture.
      fun quit() {
        for (i = 0; i < 3; i++) dots[i].SetOpacity(0);
      }
      Plymouth.SetQuitFunction(quit);
    '';
  in {
    options.my.plymouth = {
      initrdGpuModules = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ "amdgpu" ];
        example = [ "nvidia" "nvidia_modeset" "nvidia_uvm" "nvidia_drm" ];
        description = ''
          GPU kernel modules to load in the initrd, so Plymouth gets a real
          framebuffer from the start instead of a tiny text-mode splash.

          This is an option rather than a `lib.mkDefault` list on
          `boot.initrd.kernelModules` on purpose: a nixos-generate-config hardware
          file (Hosts/Sisyphus/_hardware.nix, Hosts/Asgard/_hardware.nix) sets
          `boot.initrd.kernelModules = [ ]` at normal priority, which would
          silently discard a lower-priority default and take the splash with it —
          with no error to explain why. (Elektra's facter-generated hardware does
          not set it, but the option keeps every host working the same way.)
        '';
      };

      theme = lib.mkOption {
        type = lib.types.enum [ "spinner" "constellation" "picture" ];
        default = if cfg.picture == null then "spinner" else "picture";
        defaultText = lib.literalExpression ''if config.my.plymouth.picture == null then "spinner" else "picture"'';
        description = ''
          The boot splash. "spinner" is Plymouth's own. "constellation" is a
          stag made of stars in a painted night, my.plymouth.scene, a light
          going through it, with the host's name and a loading bar underneath
          (Resources/Plymouth/constellation.script).
          "picture" is my.plymouth.picture filling every screen with three
          dots breathing under it, and is the default once a picture is set.
        '';
      };

      scene = lib.mkOption {
        type = lib.types.enum [ "lake" "moon" "forest" ];
        default = "lake";
        description = ''
          The night the stag stands in, for theme "constellation". "lake": on
          the water of a mountain lake, under northern lights. "moon": dark, in
          front of a big orange moon. "forest": in misty firs, under the Milky
          Way.
        '';
      };

      picture = lib.mkOption {
        type = lib.types.nullOr lib.types.path;
        default = null;
        example = lib.literalExpression ''"''${config.boot.loader.grub.theme}/background.png"'';
        description = ''
          A picture to fill every screen while Plymouth is up, with three dots
          breathing under it, for theme "picture". Any format
          ImageMagick reads; it is re-encoded to PNG (and goes into the initrd).
          Setting it makes "picture" the default theme. Pointed at the Rainglass
          GRUB background, the menu and the splash are the same picture (what
          Sisyphus booted 2026-12-15, before the constellation).
        '';
      };
    };

    config = {
      boot.initrd.kernelModules = cfg.initrdGpuModules;

      assertions = [ {
        assertion = cfg.theme != "picture" || cfg.picture != null;
        message = "my.plymouth.theme = \"picture\" needs my.plymouth.picture.";
      } ];

      boot.plymouth = {
        enable = true;
        theme = cfg.theme;
        themePackages =
          lib.optional (cfg.theme == "constellation") constellation
          ++ lib.optional (cfg.theme == "picture") pictureTheme;
      };

      # quiet   — suppress kernel log spam during boot
      # splash  — tell Plymouth to show the splash screen
      # loglevel=3 + rd.udev.log_level=3 — keep initrd quiet too
      # vt.global_cursor_default=0 — no blinking text cursor on the console in
      #   the moments nothing is drawing over it (the hand-over from the greeter
      #   to the session's VT is one). getty turns it back on for its own tty,
      #   below, so Ctrl+Alt+F2 still has a cursor.
      boot.kernelParams = [
        "quiet" "splash" "loglevel=3" "rd.udev.log_level=3"
        "vt.global_cursor_default=0"
      ];

      # vt.global_cursor_default=0 hides the cursor on EVERY virtual console,
      # including a login on Ctrl+Alt+F2 — the rescue path for a stuck lock
      # screen (Claude/rainglass.md → Failing safe). agetty prints /etc/issue
      # on its own tty after resetting it, so an "show the cursor" escape
      # (DECTCEM, ESC [?25h) there turns it back on for that console only.
      # helpLine is `lines`, so this is added after anything else there.
      services.getty.helpLine = "${builtins.fromJSON ''"\u001b"''}[?25h";
    };
  };
}
