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

    geometry = pkgs.writeText "constellation-geometry.script" (''
      # Written by Modules/Boot/plymouth.nix: the figure, in offsets from the
      # middle of the screen.
      star_count = ${str (builtins.length stars)};
      link_count = ${str (builtins.length links)};
      pad = ${str pad};
      name_dy = ${str nameDy};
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

      cat ${geometry} ${../../Resources/Plymouth/constellation.script} > $d/constellation.script

      cat > $d/constellation.plymouth <<EOF
      [Plymouth Theme]
      Name=Constellation
      Description=Seven stars joined by hairlines on black, the name beneath
      ModuleName=script

      [script]
      ImageDir=$d
      ScriptFile=$d/constellation.script
      EOF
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
        type = lib.types.enum [ "spinner" "constellation" ];
        default = "spinner";
        description = ''
          The boot splash. "spinner" is Plymouth's own. "constellation" is
          seven stars drawing into a figure on black with the host's name
          underneath (Resources/Plymouth/constellation.script), picked to sit
          in front of Rainlock: it ends on black, and the lock rises out of
          black.
        '';
      };
    };

    config = {
      boot.initrd.kernelModules = cfg.initrdGpuModules;

      boot.plymouth = {
        enable = true;
        theme = cfg.theme;
        themePackages = lib.optional (cfg.theme == "constellation") constellation;
      };

      # quiet   — suppress kernel log spam during boot
      # splash  — tell Plymouth to show the splash screen
      # loglevel=3 + rd.udev.log_level=3 — keep initrd quiet too
      boot.kernelParams = [ "quiet" "splash" "loglevel=3" "rd.udev.log_level=3" ];
    };
  };
}
