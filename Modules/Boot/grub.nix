{ ... }: {
  flake.nixosModules.grub = { pkgs, lib, config, ... }: let
    # Ã¢ÂÂÃ¢ÂÂ the Rainglass boot menu Ã¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂÃ¢ÂÂ
    # The boot menu in the same clothes as Rainlock and the SDDM greeter.
    #
    # Ã¢ÂÂ GRUB has no shaders and cannot animate: a gfxmenu theme is a static
    # picture with text over it. The rain here is ONE FRAME, rendered by
    # Resources/Rainglass/grub-still.sh and committed as background.png. It is
    # a committed asset and not built here on purpose Ã¢ÂÂ rendering needs a
    # compositor and a GL stack, and a fresh install must not.
    #
    # The fonts are the lock screen's, turned into GRUB's own .pf2 format.
    # Their names have to match what theme.txt asks for exactly, and the rule
    # for that is not obvious â see the note on grub-mkfont -n below.
    #
    # The layout under it is vinceliuice/grub2-themes ("Tela" — Vimix, Stylish
    # and WhiteSur are the same layout with another picture): its white icons,
    # the rounded highlight behind the selected entry and the key-hint footer.
    # Rebased onto it 2026-12-15 — rock's call — so the menu stands on a theme
    # thousands of machines boot, and only the picture and the type are ours.
    #
    # Only those few files are taken. NOT the upstream flake (it imports its
    # own nixpkgs master) and NOT its install.sh (it edits /etc/default/grub);
    # the 1080p assets are what its own "ultrawide" (2560x1080) variant uses.
    # Pinned to a commit for the same reason yorha is, below. The hash was taken
    # from a `git archive` of that commit, as yorha's was.
    grub2-themes = pkgs.fetchFromGitHub {
      owner = "vinceliuice";
      repo = "grub2-themes";
      rev = "4c5a77125b93f833edc9bf7b14a899faa8ac79c6"; # 2026-09-01
      hash = "sha256-H4IIqM+fmq9t3ZPHGs9kiuoQzau9AhCGQBSfClqQ/44=";
    };

    rainglass-grub-theme = pkgs.runCommand "rainglass-grub-theme" {
      nativeBuildInputs = [ pkgs.grub2 pkgs.imagemagick ];
    } ''
      mkdir -p $out
      cp ${../../Resources/Rainglass/grub/theme.txt} $out/theme.txt
      # The committed frame is a pure render — grub-still.sh writes exactly what
      # the shader drew. The shade behind the menu is added here instead, so
      # re-rendering the frame can never lose it, and so it can be retuned
      # without a GPU. It is the same radial shade Rainlock puts behind its
      # clock (lock.qml's Shape/RadialGradient): GRUB draws its text with no
      # shadow of any kind, and the middle of this picture is bright surf.
      magick ${../../Resources/Rainglass/grub/background.png} \
        \( -size 2560x1080 -define gradient:center=1280,560 \
           -define gradient:radii=1250,700 \
           radial-gradient:"#000000A0"-"#00000000" \) \
        -composite $out/background.png

      # From grub2-themes: icons/<class>.png (GRUB picks one by each entry's
      # --class: nixos, submenu, windows, efi …), the highlight's three slices
      # and the footer. None of its .pf2 fonts — NixOS's install-grub loads
      # EVERY .pf2 in the theme folder at boot, and the type here is ours.
      cp -r ${grub2-themes}/assets/assets-white/icons-1080p $out/icons
      cp ${grub2-themes}/assets/assets-select/select-1080p/select_*.png $out/
      cp ${grub2-themes}/assets/info-1080p.png $out/info.png

      head=${../../Resources/Fonts/Anurati-Regular.otf}
      body="${pkgs.orbitron}/share/fonts/opentype/Orbitron Light.otf"
      mono="${pkgs.dejavu_fonts}/share/fonts/truetype/DejaVuSansMono.ttf"

      # ⚠ -n sets the FAMILY, not the name theme.txt asks for: grub-mkfont
      # stores NAME as "<family> Regular <size>", and the theme parser looks a
      # font up by that exact NAME (grub_font_get), silently falling back to
      # GRUB's built-in one when it does not match. So the families are bare
      # here and theme.txt spells out "Rainglass Regular 16" and friends.
      grub-mkfont -s 64 -n "Rainglass Head" -o $out/head-64.pf2 "$head"
      grub-mkfont -s 16 -n "Rainglass"      -o $out/body-16.pf2 "$body"
      grub-mkfont -s 20 -n "Rainglass"      -o $out/body-20.pf2 "$body"
      grub-mkfont -s 16 -n "Rainglass Mono" -o $out/mono-16.pf2 "$mono"
    '';

    # ── the contents page ──────────────────────────────────────────────────
    # Black, left-aligned, the name in Anurati over a list in Orbitron Light
    # (Resources/Rainglass/grub/contents/theme.txt says why each piece is the
    # way it is). Picked 2026-12-15 on the "Boot looks" page, from real GRUB
    # renders at 2560x1080, to go with the constellation splash. No picture,
    # so there is nothing to re-render when the wallpaper changes.
    contents-grub-theme = pkgs.runCommand "contents-grub-theme" {
      nativeBuildInputs = [ pkgs.grub2 pkgs.imagemagick ];
    } ''
      mkdir -p $out
      cp ${../../Resources/Rainglass/grub/contents/theme.txt} $out/theme.txt

      head=${../../Resources/Fonts/Anurati-Regular.otf}
      body="${pkgs.orbitron}/share/fonts/opentype/Orbitron Light.otf"
      mono="${pkgs.dejavu_fonts}/share/fonts/truetype/DejaVuSansMono.ttf"
      # -n is the FAMILY; theme.txt asks for "<family> Regular <size>".
      grub-mkfont -s 44 -n "Rainglass Head" -o $out/head-44.pf2 "$head"
      grub-mkfont -s 18 -n "Rainglass"      -o $out/body-18.pf2 "$body"
      grub-mkfont -s 30 -n "Rainglass"      -o $out/body-30.pf2 "$body"
      grub-mkfont -s 16 -n "Rainglass Mono" -o $out/mono-16.pf2 "$mono"

      # ⛔ PNG32 on all three: an image GRUB reads as 16 bits a channel comes
      # out in the wrong colours (a grey hairline drew green).
      magick -size 760x2 "xc:rgba(255,255,255,0.22)" PNG32:$out/rule.png
      # The selection: a 3 px bar in the left padding, and nothing behind.
      magick -size 16x8 xc:none -fill '#e8edf1' -draw 'rectangle 0,0 2,7' PNG32:$out/sel_w.png
      magick -size 8x8 xc:none PNG32:$out/sel_c.png
    '';

    yorha-grub-theme = pkgs.stdenvNoCC.mkDerivation {
      name = "yorha-grub-theme";
      src = pkgs.fetchFromGitHub {
        owner = "OliveThePuffin";
        repo = "yorha-grub-theme";
        # Pinned to a commit. `refs/heads/master` with a fixed hash only works
        # until upstream pushes: the next fetch on a fresh install (or after a
        # GC) then gets different content, fails the hash check, and the system
        # will not build. This is the commit master pointed at when the hash
        # below was taken ÃÂ¢ÃÂÃÂ verified by hashing a `git archive` of it.
        rev = "4d9cd37baf56c4f5510cc4ff61be278f11077c81";
        sha256 = "sha256-XVzYDwJM7Q9DvdF4ZOqayjiYpasUeMhAWWcXtnhJ0WQ=";
      };
      installPhase = ''
        mkdir -p $out
        cp -r yorha-1920x1080/* $out/
      '';
    };

    # ── the menu itself ────────────────────────────────────────────────────
    # Two lines: NixOS (what was last built) and Older versions (going back).
    #
    # NixOS's installer also writes a submenu for the default profile and one
    # for every profile under system-profiles/, wanted or not, and has no option
    # for it. On this disk that was four lines for one system: "All
    # configurations" (the default profile, which nothing builds here), Profile
    # 'elektra' (a desktop retired long ago) and Profile 'sisyphus'. rock,
    # 2026-12-25: "remove the grub extra menus for each system".
    #
    # So once it has written the menu, this keeps the one submenu that is this
    # machine's own history and drops the others. ⛔ Don't drop that one too: it
    # is how a build that won't start is undone without the USB stick.
    #
    # `sisyphus` is the profile system-rebuild builds into (H_PROFILE in
    # system-rebuild.sh, hosts.py). Until its first build there, on a fresh
    # install, the history is the default profile's, and that one is kept.
    #
    # Nothing here can cost a boot: the new menu replaces NixOS's only if GRUB's
    # own checker accepts it and the NixOS entry is still in it.
    tidyMenu = pkgs.writeShellScript "tidy-grub-menu" ''
      export PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.gawk pkgs.gnugrep pkgs.grub2 ]}
      menu=''${1:-/boot/grub/grub.cfg}

      keep="NixOS - Profile 'sisyphus'"
      grep -q "^submenu \"$keep\"" "$menu" || keep="NixOS - All configurations"

      # A submenu ends at the brace that closes it; the entries inside have
      # braces of their own, so count them. Inside the kept one, "NixOS -
      # Configuration 512 (2026-12-24 - 26.05.…)" becomes "512   2026-12-24":
      # the theme's column is too narrow for the long form.
      if awk -v keep="$keep" '
        !depth && /^submenu "NixOS - (All configurations|Profile .*)"/ {
          depth = 1
          drop = index($0, "submenu \"" keep "\"") != 1
          if (!drop) print "submenu \"Older versions\" --class submenu {"
          next
        }
        depth && /\{$/  { depth++ }
        depth && /^\}$/ { depth-- }
        depth && !drop  { $0 = gensub(/^(menuentry|submenu) "NixOS - Configuration ([0-9]+)([^(]*) \(([0-9-]+) - [^)]*\)"/, "\\1 \"\\2   \\4\\3\"", 1) }
        !drop           { print }
        !depth          { drop = 0 }
        END             { exit depth != 0 }
      ' "$menu" > "$menu.tidy" \
        && grep -q '^menuentry "NixOS' "$menu.tidy" \
        && grub-script-check "$menu.tidy" \
        && mv "$menu.tidy" "$menu"
      then :
      else
        rm -f "$menu.tidy"
        echo "note: left the boot menu as NixOS wrote it (Modules/Boot/grub.nix, tidyMenu)" >&2
      fi

      # What was "System Select" (gone 2026-12-25). GRUB couldn't show it: it
      # looked for this file on the boot partition, under the path it has on the
      # running system.
      rm -f /boot/grub/custom-profiles.cfg
      exit 0
    '';

  in {
    options.my.grub.theme = lib.mkOption {
      type = lib.types.enum [ "yorha" "rainglass" "contents" ];
      default = "yorha";
      description = ''
        Which theme the GRUB menu wears. "rainglass" is the rain on the glass,
        matching the lock screen and the SDDM greeter; its background is a
        still frame committed to the repo, so changing the desktop wallpaper
        does not change it Ã¢ÂÂ re-run Resources/Rainglass/grub-still.sh for that.
        "yorha" is the NieR: Automata theme this machine booted with before.
        "contents" is black and left-aligned like a book's contents page, the
        name in Anurati over the entries in Orbitron; it has no picture.
      '';
    };

    config = {
      boot.loader.systemd-boot.enable = lib.mkForce false;

      boot.loader.efi = {
        canTouchEfiVariables = true;
        efiSysMountPoint = "/boot";
      };

      boot.loader.grub = {
        enable = true;
        efiSupport = true;
        device = "nodev";
        useOSProber = true;
        configurationLimit = 10;
        theme = {
          rainglass = rainglass-grub-theme;
          contents = contents-grub-theme;
          yorha = yorha-grub-theme;
        }.${config.my.grub.theme};

        # DP-2's own size first, which is what the themes are laid out at:
        # left to the firmware ("auto"), it may hand GRUB a smaller mode, and
        # then the 2560x1080 picture is cropped and everything sits larger.
        # ",auto" is the fallback if the firmware's GOP does not offer it.
        gfxmodeEfi = "2560x1080,auto";

        # Runs right after the installer has written grub.cfg.
        extraInstallCommands = "${tidyMenu}\n";
      };

      # No `environment.systemPackages = [ pkgs.os-prober ]`: with useOSProber on,
      # nixpkgs' grub module puts os-prober (and busybox) on install-grub's own
      # PATH, so a copy in the system profile changed nothing.

      boot.supportedFilesystems = [ "ntfs" ];
    };
  };
}
