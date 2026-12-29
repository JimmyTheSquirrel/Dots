# Sisyphus — rock's main desktop. AMD, Niri, local GRUB profile "sisyphus".
# Hardware: ./_hardware.nix.
{ self, ... }: {
  flake.nixosConfigurations.rock-Sisyphus = self.lib.mkHost {
    activeUser = "rock";
    hostName = "Sisyphus";
    stateVersion = "25.05";

    modules = [
      ./_hardware.nix

      self.nixosModules.base
      self.nixosModules.desktop
      self.nixosModules.grub
      self.nixosModules.plymouth
      self.nixosModules.sddm
      self.nixosModules.polkit
      self.nixosModules.luciole
      self.nixosModules.niri
      self.nixosModules.audio
      self.nixosModules.locale
      self.nixosModules.steam
      self.nixosModules.sops
      self.nixosModules.zsh
      self.nixosModules.starship
      self.nixosModules.kitty
      self.nixosModules.helium
      self.nixosModules.git
      self.nixosModules.fastfetch
      self.nixosModules.btop
      self.nixosModules.vscodium
      self.nixosModules.noctalia
      self.nixosModules.skwd
      # Rain on the glass over the wallpaper, toggled with Mod+Shift+R. Tuned via
      # my.rainglass (defaults are the look settled on 2026-12-02).
      self.nixosModules.rainglass
      self.nixosModules.navi
      # rock's admin helpers: system-rebuild, git-sync, nix-gc, apollo-*.
      self.nixosModules.deploy-tools
      # system-rebuild as a noctalia window + bar button (needs deploy-tools and
      # noctalia above). Modules/Desktop/rebuild-panel.nix.
      self.nixosModules.rebuild-panel
      self.nixosModules.spicetify
      self.nixosModules.feishin
      self.nixosModules.discord
      self.nixosModules.tailscale
      self.nixosModules.sunshine
      # Two Moonlight hosts, both always on: Wolf is games on the TV, Sunshine is
      # this desktop on rock's phone, moved to port 48989 to stay clear of Wolf.
      self.nixosModules.wolf
      self.nixosModules.ryubing
      # Battle.net under Proton with no Steam client in the loop (umu-run).
      # Modules/Gaming/battlenet.nix has the two things about it that are not
      # declarative, and why they cannot be.
      self.nixosModules.battlenet
      # Meitou — the open-source Kenshi engine, reading the Steam copy of Kenshi
      # directly (no Proton). Pinned to an upstream release zip, not the
      # self-updating Meitou Launcher: Modules/Gaming/meitou.nix says why.
      self.nixosModules.meitou
      # R.E.P.O.'s ultrawide fix, and the BepInEx it loads through. Gives the
      # `repo-mods` command; it installs nothing by itself, because Steam owns
      # the game folder and restores it on a verify. ⚠️ The launch option it
      # needs cannot be set from Nix — Modules/Gaming/repo-mods.nix says why.
      self.nixosModules.repo-mods
      # Odysseus — the self-hosted AI workspace. Trialled 2026-11-11 and taken
      # back out; the module stays in the tree (inert while unlisted) so it is
      # one line to bring back. Modules/Apps/odysseus.nix has the full story.
      # self.nixosModules.odysseus

      # The other boot look, one change away: the Rainglass GRUB menu and a
      # splash that is the menu's own picture (the Rainglass still, with its
      # shade), so GRUB → Plymouth is one picture, not a cut to black. It
      # replaces the constellation menu + splash below: set
      # my.grub.theme = "rainglass", drop my.plymouth.theme, and uncomment
      # this (a function module because it reads the built GRUB theme from
      # config). Modules/Boot/plymouth.nix.
      # ({ config, ... }: {
      #   my.plymouth.picture = "${config.boot.loader.grub.theme}/background.png";
      # })

      {
        # The greeter is Rainglass: the rain on the glass, over the wallpaper,
        # in the same type as Rainlock, so logging in and unlocking look the
        # same (Modules/Desktop/rainglass.nix builds the theme; sddm.nix puts
        # it on SDDM's theme path). The NieR: Automata greeter it replaced is
        # still one line away: my.sddm.theme = "nier-automata".
        my.sddm.theme = "rainglass";
        # The boot: a menu with seven joined stars large in a sky of small ones
        # (rock, 2026-12-25), then the splash: the same seven over a nebula, the
        # lines between them drawn again and again (rock, 2026-12-27). The menus
        # before it are one word away: my.grub.theme = "contents" (the same column
        # with no stars) or "rainglass" (a frame of the rain).
        my.plymouth.theme = "constellation";
        my.grub.theme = "constellation";

        # Mod+H: noctalia's clipboard as a small popup (Claude/noctalia.md).
        my.noctalia.clipboardPopup = true;

        # Notifications with no empty space (rock): tighter cards, no grey
        # outline, narrower, and no line at the bottom naming the app, as the
        # icon already says whose it is.
        my.noctalia.compactNotifications = true;
        my.noctalia.lockedSettingsExtra = {
          notification = { show_app_name = false; border = false; width = 320; };
          # So the file's name fits on one line there.
          shell.screenshot.append_mode_suffix = false;
        };

        my.rainglass.greeter = {
          enable = true;
          # DP-2 is the primary, so the greeter shows what is on that one on
          # both monitors rather than whichever output skwd happens to name first.
          output = "DP-2";
        };

        # Boot straight to Rainlock: SDDM logs in on its own, the screen stays
        # black until the lock is up, and the password dissolves it into a
        # desktop that is already running (rock, 2026-12-15: the greeter's
        # hand-over to niri was "just a full black swap"). The greeter above is
        # still what a logout lands on. Claude/rainglass.md → Booting into the lock.
        my.rainglass.lock.atBoot = true;

        # ── The HP 330 combo is DEAD TO THIS MACHINE ──────────────────────────
        # `03f0:6341` is an HP 330 Wireless Mouse and Keyboard Combo receiver.
        # It is NOT used — rock types on a Corsair Slipstream and points with a
        # Corsair M65 — and it has produced phantom input twice, on two
        # different axes, each time disguised as something else:
        #
        #   2026-10-01  BTN_MIDDLE + BTN_SIDE + BTN_EXTRA LATCHED down, then the
        #               device went silent. Symptom: Mod+drag stopped working,
        #               because niri will not start an interactive move while a
        #               button is held. Looked like a stuck modifier.
        #   2026-11-14  BTN_LEFT latched AND a relentless REL_HWHEEL +1 /
        #               HI_RES +120 at ~11 events a second, untouched. Symptom:
        #               the view scrolled to the far right forever and fought
        #               Mod+scroll. Looked like a jammed arrow key.
        #
        # ⚠ The dongle was NEVER FOUND. It survived unplugging the entire rear
        # panel, the keyboard dongle and the headset dongle; it sits on the CPU
        # controller (0000:12:00.4, port 1 of 2, nothing else on either CPU
        # controller) and had been connected since the 2026-11-11 boot. It is in
        # a top-panel, front, or internal-header socket somewhere in the case.
        # Since it cannot be unplugged, it is killed in software instead.
        #
        # Rule 1 is the actual nuke: deauthorizing the USB device makes the
        # kernel refuse to configure it, so no interfaces are claimed, usbhid
        # never binds, and NO input nodes are created at all. Nothing downstream
        # can see it, including anything reading evdev directly rather than
        # going through libinput.
        #
        # Rule 2 is deliberate belt-and-braces: if the device is ever manually
        # re-authorized (echo 1 > .../authorized) to test something, libinput
        # still refuses to surface it to niri.
        #
        # ⚠ To undo BOTH, this block has to be removed and the host rebuilt —
        # which is the point.
        services.udev.extraRules = ''
          ACTION=="add", SUBSYSTEM=="usb", ATTR{idVendor}=="03f0", ATTR{idProduct}=="6341", ATTR{authorized}="0"
          ENV{ID_VENDOR_ID}=="03f0", ENV{ID_MODEL_ID}=="6341", ENV{LIBINPUT_IGNORE_DEVICE}="1"
        '';
      }
    ];
  };
}
