{ ... }: {
  flake.nixosModules.plymouth = { config, lib, pkgs, hostName, ... }: let
    cfg = config.my.plymouth;

    # ── the constellation ─────────────────────────────────────────────────────
    # Splash H of the "Boot looks" page (2026-12-15): seven stars on black,
    # hairlines drawing between them, the machine's name small underneath.
    # Resources/Plymouth/constellation.script animates it; this builds the
    # pictures it moves and the header that tells it where they go, both from
    # the numbers below, so the figure is defined once.
    #
    # Offsets from the middle of the screen, in real pixels (the page drew the
    # figure at half size on a 1280 x 540 frame; these are its numbers doubled).
    stars = [
      { x = -184; y = -16;  r = 4.4; }
      { x = -112; y = -112; r = 6.0; }
      { x = -32;  y = -68;  r = 4.8; }
      { x = 24;   y = -156; r = 6.8; }
      { x = 108;  y = -124; r = 4.4; }
      { x = 144;  y = -36;  r = 5.6; }
      { x = 204;  y = -68;  r = 4.0; }
    ];
    # Which two stars each line joins, in the order they start drawing.
    links = [ [ 0 1 ] [ 1 2 ] [ 2 3 ] [ 3 4 ] [ 4 5 ] [ 5 6 ] [ 2 5 ] ];
    pad = 3;        # the margin round each line's picture
    nameDy = 231;   # the name's centre, below the middle of the screen
    barDy = 266;    # the loading bar under the name, its centre
    barW = 240;     # and its full width
    lightW = 110;   # the light that runs along it, soft at both ends
    starColour = "#f1f6fa";
    lineColour = "#cfe6f3";   # at 0.6 opacity
    nameColour = "#b9c3cb";

    abs = n: if n < 0 then -n else n;
    str = toString;

    # A line's picture: its bounding box plus `pad`, nothing else on it. The
    # script crops it from the first star's corner to draw it in.
    linkSvg = j: pair: let
      a = builtins.elemAt stars (builtins.elemAt pair 0);
      b = builtins.elemAt stars (builtins.elemAt pair 1);
      ox = lib.min a.x b.x - pad;
      oy = lib.min a.y b.y - pad;
    in pkgs.writeText "constellation-link-${str j}.svg" ''
      <svg xmlns="http://www.w3.org/2000/svg" width="${str (abs (a.x - b.x) + 2 * pad)}" height="${str (abs (a.y - b.y) + 2 * pad)}">
        <line x1="${str (a.x - ox)}" y1="${str (a.y - oy)}" x2="${str (b.x - ox)}" y2="${str (b.y - oy)}"
              stroke="${lineColour}" stroke-opacity="0.6" stroke-width="1.8" stroke-linecap="round"/>
      </svg>
    '';

    starSvg = i: s: let
      size = 2 * builtins.ceil s.r + 4;
    in pkgs.writeText "constellation-star-${str i}.svg" ''
      <svg xmlns="http://www.w3.org/2000/svg" width="${str size}" height="${str size}">
        <circle cx="${str (size / 2.0)}" cy="${str (size / 2.0)}" r="${str s.r}" fill="${starColour}"/>
      </svg>
    '';

    lightSvg = pkgs.writeText "constellation-light.svg" ''
      <svg xmlns="http://www.w3.org/2000/svg" width="${str lightW}" height="2">
        <linearGradient id="g">
          <stop offset="0" stop-color="${lineColour}" stop-opacity="0"/>
          <stop offset="0.25" stop-color="${lineColour}" stop-opacity="0.25"/>
          <stop offset="0.5" stop-color="${starColour}" stop-opacity="1"/>
          <stop offset="0.75" stop-color="${lineColour}" stop-opacity="0.25"/>
          <stop offset="1" stop-color="${lineColour}" stop-opacity="0"/>
        </linearGradient>
        <rect width="${str lightW}" height="2" fill="url(#g)"/>
      </svg>
    '';

    geometry = pkgs.writeText "constellation-geometry.script" (''
      # Written by Modules/Boot/plymouth.nix: the figure, in offsets from the
      # middle of the screen.
      star_count = ${str (builtins.length stars)};
      link_count = ${str (builtins.length links)};
      pad = ${str pad};
      name_dy = ${str nameDy};
      bar_dy = ${str barDy};
      bar_w = ${str barW};
      light_w = ${str lightW};
    '' + lib.concatStrings (lib.imap0 (i: s: ''
      star_x[${str i}] = ${str s.x}; star_y[${str i}] = ${str s.y};
    '') stars) + lib.concatStrings (lib.imap0 (j: l: ''
      link_a[${str j}] = ${str (builtins.elemAt l 0)}; link_b[${str j}] = ${str (builtins.elemAt l 1)};
    '') links) + "\n");

    constellation = pkgs.runCommand "plymouth-constellation" {
      nativeBuildInputs = [ pkgs.librsvg pkgs.imagemagick ];
    } ''
      export HOME=$TMPDIR
      d=$out/share/plymouth/themes/constellation
      mkdir -p $d

      ${lib.concatStrings (lib.imap0 (j: l: ''
        rsvg-convert ${linkSvg j l} -o $d/link-${str j}.png
      '') links)}
      ${lib.concatStrings (lib.imap0 (i: s: ''
        rsvg-convert ${starSvg i s} -o $d/star-${str i}.png
      '') stars)}

      # The name as the lock screen sets small type: Orbitron Light, tracked
      # wide. A picture, not Image.Text: the initrd carries one font, and it is
      # not this one. (-kerning is ImageMagick's letter-spacing.)
      magick -background none -fill '${nameColour}' \
        -font "${pkgs.orbitron}/share/fonts/opentype/Orbitron Light.otf" \
        -pointsize 18 -kerning 14 label:${lib.escapeShellArg (lib.toUpper hostName)} \
        PNG32:$d/name.png

      # The loading bar under the name: one 2 px hairline in the lines'
      # colour, which the script shows as a faint track, and the light that
      # runs along it: brightest in the middle, faded to nothing at both ends.
      magick -size ${str barW}x2 xc:'${lineColour}' PNG32:$d/bar.png
      rsvg-convert ${lightSvg} -o $d/light.png

      cat ${geometry} ${../../Resources/Plymouth/constellation.script} > $d/constellation.script

      cat > $d/constellation.plymouth <<EOF
      [Plymouth Theme]
      Name=Constellation
      Description=Seven stars joined by hairlines on black, the name beneath, a light running along a bar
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
    # Only PNG loads (ply-image), and the file lands in the initrd, so it is
    # re-encoded without alpha to keep it small.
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
          The boot splash. "spinner" is Plymouth's own. "constellation" is
          seven stars drawing into a figure on black with the host's name
          underneath (Resources/Plymouth/constellation.script), picked to sit
          in front of Rainlock: it ends on black, and the lock rises out of
          black.
          "picture" is my.plymouth.picture filling every screen with three
          dots breathing under it, and is the default once a picture is set.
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
