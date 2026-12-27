# Apollo — the rescue + deploy stick.
#
# NixOS installed straight onto a USB drive (./_stick.nix: the layout, the
# boot loader, the RAM root). Nothing is kept from one boot to the next except
# what is saved on purpose to the stick's drive part. Three jobs:
#
#   1. Rescue. Boot any PC from it — even one whose own drives are dead — and
#      get a terminal with the dots, git + gh, Claude Code and the disk tools.
#      `rescue` mounts a machine from this repo and fixes its boot menu, rolls
#      it back, or rebuilds it from the dots.
#   2. A network toolkit. Plugged into a PC on someone's network: `netcheck`
#      surveys it (devices, Sonos, the router, speed, the cable) and saves a
#      report to the stick; `capture` records traffic to it.
#   3. A deployment target, as the ISO was. It joins the tailnet by itself at
#      boot, then waits. Everything after that is initiated from Sisyphus:
#        apollo-connect                     -> a shell on the stick
#        apollo-deploy <attr> <target>      -> nixos-anywhere installs that host
#
# It never reaches out to Sisyphus and never deploys anything on its own.
#
# Why nixos-anywhere works against it over the tailnet: nixos-anywhere looks
# for VARIANT_ID=installer in /etc/os-release (src/get-facts.sh) and, when it
# finds it, SKIPS the kexec phase. `system.nixos.variant_id` below sets it, so
# nothing re-boots mid-install and the SSH session (and the tailnet link
# carrying it) survives from start to finish.
#
# Write or refresh the stick, from Sisyphus:  apollo-stick
# Put the tailnet key on it:                  apollo-key
{ self, inputs, lib, ... }:
let
  # The tailnet node name. On the tailnet it shows up as the stick it lives on,
  # which is what you type: `ssh rock@apollo`.
  tailnetName = "apollo";

  # The stick's layout. `apollo-stick` (Modules/Shell/deploy-tools.nix) reads
  # these through flake.lib.apolloStick and partitions the drive from them;
  # ./_stick.nix mounts the same labels. One definition, two readers.
  stick = {
    efi = { label = "apollo-efi"; fsLabel = "APOLLO-EFI"; size = "1G"; };
    system = { label = "apollo-system"; fsLabel = "apollo-nix"; size = "50G"; };
    # fsLabel "Apollo" is what Sisyphus mounts it as (/run/media/rock/Apollo)
    # and what apollo-key looks for — the same name the Ventoy stick had.
    data = { label = "apollo-data"; fsLabel = "Apollo"; };
    # Where the drive part is mounted on the stick itself (and ~/Stick).
    mount = "/stick";
  };

  # Which profile each machine boots, for `rescue`. Sisyphus builds into the
  # named profile `sisyphus` (system-rebuild's -p, Resources/Rebuild/rebuild/
  # hosts.py); everything else uses the default.
  profiles = { rock-Sisyphus = "system-profiles/sisyphus"; };

  # Every other machine in this repo, as `rescue` needs it: the flake attr, its
  # user, the profile it boots, and how its disks mount — taken from each
  # host's own fileSystems, so disko hosts (by partlabel) and Sisyphus (by
  # UUID) are both covered and a layout change needs nothing here.
  rescueHosts = lib.mapAttrsToList (attr: sys:
    let fs = sys.config.fileSystems;
    in {
      inherit attr;
      host = lib.last (lib.splitString "-" attr);
      user = lib.head (lib.splitString "-" attr);
      profile = profiles.${attr} or "system";
      mounts = map (mp: { mountPoint = mp; inherit (fs.${mp}) device fsType options; })
        (lib.filter (mp: fs ? ${mp}) [ "/" "/nix" "/boot" "/home" ]);
    })
    (lib.filterAttrs (attr: _: attr != "rock-Apollo") self.nixosConfigurations);

  # The stick's own commands: plain bash in Resources/Apollo/, shellchecked at
  # build time like deploy-tools. Plain ANSI colours and numbered prompts only
  # — they run on a bare Linux console, which has no Nerd Font and no gum.
  stickScript = pkgs: name: runtimeInputs: pkgs.writeShellApplication {
    inherit name runtimeInputs;
    text = builtins.readFile ../../Resources/Apollo/${name}.sh;
    # SC2088: "~/Stick", "~/Dots" — the scripts print those names on purpose.
    # SC2024: `sudo tool > file` — the file is meant to be rock's, in his
    # folders on the stick; only the tool needs root.
    excludeShellChecks = [ "SC2088" "SC2024" ];
  };
in {
  flake.lib.apolloStick = stick;

  flake.nixosConfigurations.rock-Apollo = self.lib.mkHost {
    activeUser = "rock";
    hostName = "Apollo";
    stateVersion = "25.05";

    modules = [
      (import ./_stick.nix stick)

      # Your actual modules — keybinds, shell, browser, all work
      self.nixosModules.niri
      self.nixosModules.noctalia
      self.nixosModules.helium
      self.nixosModules.audio
      self.nixosModules.locale
      self.nixosModules.zsh
      self.nixosModules.starship
      self.nixosModules.kitty
      self.nixosModules.git
      self.nixosModules.fastfetch
      self.nixosModules.btop
      self.nixosModules.polkit
      self.nixosModules.tailscale

      ({ config, pkgs, lib, activeUser, ... }:
      let
        status = stickScript pkgs "apollo-status" (with pkgs; [
          coreutils gawk gnugrep gnused jq util-linux pciutils git tailscale
        ]);
        rescue = stickScript pkgs "rescue" (with pkgs; [
          coreutils findutils gawk gnugrep gnused gnutar jq util-linux git
          smartmontools
        ]);
        netcheck = stickScript pkgs "netcheck" (with pkgs; [
          coreutils gawk gnugrep gnused jq iproute2 iputils curl
          arp-scan nmap avahi miniupnpc soco-cli ookla-speedtest mtr dig
          ethtool iw lldpd networkmanager
        ]);
        capture = stickScript pkgs "capture" (with pkgs; [
          coreutils iproute2 wireshark-cli
        ]);
        dots = stickScript pkgs "dots" (with pkgs; [ coreutils git gnugrep ]);
      in {
        networking.hostName = tailnetName;
        nixpkgs.config.allowUnfree = true;
        nix.settings.experimental-features = [ "nix-command" "flakes" ];
        networking.networkmanager.enable = true;

        # nixos-anywhere's "already in an installer, skip kexec" marker (header).
        system.nixos.variant_id = "installer";

        # ── Keep nouveau away from the console ────────────────────────────────
        #
        # On an Ampere card (tested: RTX 3070 / GA104) nouveau loads its GSP
        # firmware, deactivates the VGA console, then reports
        #   [drm] Cannot find any crtc or sizes
        # and owns fb0 with no working output. The machine boots fine and is
        # reachable over SSH the whole time — the screens just go black about ten
        # seconds in, after the firmware and the boot menu displayed perfectly.
        # Measured on her machine from the kernel log:
        #   [ 0.52] Initialized simpledrm ... fb0: simpledrmdrmfb   <- console OK
        #   [ 7.52] nouveau: vgaarb: deactivate vga console
        #   [ 9.15] nouveau: [drm] Cannot find any crtc or sizes
        #   [10.10] fbcon: nouveaudrmfb (fb0) is primary device     <- console dies
        #
        # A rescue stick needs no GPU acceleration on NVIDIA, so the simplest
        # correct answer is to leave the EFI framebuffer (simpledrm) in charge.
        # AMD and Intel keep their own drivers (Sisyphus's RX 9060 XT included).
        # Anything else that fails to light up: the "nomodeset" boot entry.
        #
        # Her INSTALLED system is unaffected: it uses the proprietary driver, and
        # the nixpkgs nvidia module blacklists nouveau itself.
        boot.blacklistedKernelModules = [ "nouveau" ];
        boot.kernelParams = [ "nouveau.modeset=0" ];

        # ── Console: text, not a desktop ──────────────────────────────────────
        #
        # Don't autologin into niri: on unknown hardware a graphical session is
        # the single most likely thing to fail, and when it does you get a BLACK
        # SCREEN with no way to tell whether the machine is alive, still booting,
        # or wedged — which is exactly what happened the first time the ISO was
        # booted on a real target. A text console always paints, works on every
        # GPU, and can say something useful. `desktop` starts niri by hand.
        #
        # Nothing here turns the X server or a display manager on (Apollo
        # imports neither desktop.nix nor sddm.nix). The mkForces stay as a
        # guard: services.displayManager CLAIMS tty1 when it is on, so the
        # failure mode is no console login at all and a black screen with no
        # clue as to why. Diagnosed on her RTX 3070, on the ISO.
        services.xserver.enable = lib.mkForce false;
        services.displayManager.enable = lib.mkForce false;
        services.displayManager.sddm.enable = lib.mkForce false;
        services.greetd.enable = lib.mkForce false;
        services.getty.autologinUser = lib.mkForce activeUser;

        # Belt and braces from the ISO, where the autovt@tty1 want did not
        # materialise and the console stayed dead even with the display manager
        # off: wire the tty1 getty explicitly.
        systemd.services."getty@tty1" = {
          enable = true;
          wantedBy = [ "getty.target" ];
        };

        # Print the status page on login (console and ssh alike).
        programs.zsh.loginShellInit = "apollo-status";

        # ── SSH: keys only ────────────────────────────────────────────────────
        #
        # This user deliberately has NO password. `users.users.*.password` and
        # `.initialPassword` are written verbatim into /nix/store/*-users-groups.json,
        # which is mode 0444 — on a stick that means the password is readable off
        # the drive without even booting it. Combined with sshd, passwordless sudo
        # below, and this node being on the tailnet, a baked password would hand
        # root to every tailnet node. Console access doesn't need one: getty
        # autologins this user on tty1 (services.getty.autologinUser above).
        services.openssh = {
          enable = true;
          settings = {
            PasswordAuthentication = false;
            KbdInteractiveAuthentication = false;
            PermitRootLogin = "prohibit-password";
          };
        };

        users.users.${activeUser} = {
          isNormalUser = true;
          # Pinned: the drive part is exFAT, mounted with uid=1000
          # (./_stick.nix), and a machine being rescued has its own rock at
          # 1000 too.
          uid = 1000;
          extraGroups = [ "networkmanager" "wheel" "video" "render" "input" "wireshark" ];
          openssh.authorizedKeys.keys = [ self.lib.sshKeys.jimmy ];
          shell = pkgs.zsh;
        };
        programs.zsh.enable = true;
        # Same as Modules/Core/base.nix: Home Manager's zsh already runs compinit.
        programs.zsh.enableGlobalCompInit = false;
        programs.dconf.enable = true;
        security.sudo.wheelNeedsPassword = false;

        # ~/Stick → the drive part. tmpfiles runs after activation has made the
        # (fresh, RAM) home directory, every boot.
        systemd.tmpfiles.rules = [
          "L+ /home/${activeUser}/Stick - - - - ${stick.mount}"
        ];

        # Helium (Chromium) on native Wayland under the rescue niri session.
        # Desktop hosts get this from Modules/Desktop/desktop.nix, which the
        # stick does not import.
        environment.sessionVariables.NIXOS_OZONE_WL = "1";

        # nixos-anywhere --build-on local builds the target's closure on Sisyphus
        # and `nix copy`s it here, which the receiving user must be trusted to
        # accept. Without this the push fails on the copy with "cannot add path
        # ... untrusted user".
        nix.settings.trusted-users = [ activeUser ];

        # ── The network toolkit's services ────────────────────────────────────
        #
        # No firewall. This stick is for looking at networks, and the NixOS
        # firewall drops exactly the packets that needs: the UNICAST replies to
        # a multicast search (SSDP — how Sonos, TVs and routers answer "who's
        # there?" — comes back from the device's address, which conntrack never
        # saw a request go to), soco's event listener, an `iperf3 -s`. What it
        # would be guarding: sshd, keys only. Same trust as every node on the
        # tailnet that can already reach it.
        networking.firewall.enable = false;

        # mDNS: `avahi-browse -a`, and `ping living-room.local` resolving.
        services.avahi = {
          enable = true;
          nssmdns4 = true;
        };

        # Which switch port the cable is in, on a network with a managed switch
        # (`lldpcli show neighbors`).
        services.lldpd.enable = true;

        # dumpcap with its capabilities, for the wireshark group: `capture` and
        # termshark run without sudo.
        programs.wireshark = {
          enable = true;
          package = pkgs.wireshark-cli;
        };

        # `git push` after one `gh auth login` (each boot — nothing is kept).
        programs.git = {
          enable = true;
          config.credential."https://github.com".helper = "!${lib.getExe pkgs.gh} auth git-credential";
        };

        # ── Join the tailnet with a key carried on the stick ───────────────────
        #
        # The key is NOT in the system. The Nix store is world-readable and this
        # repo is public, so the key lives as a plain file (`keys/ts-authkey`) on
        # the stick's drive part and is read at boot. The stick is the secret,
        # not the image — which also means rotating the 90-day key is editing one
        # file (`apollo-key`) rather than rewriting the stick.
        #
        # Modelled on marsbar-tailscale-up (Modules/Server/marsbar.nix) — the only
        # other non-interactive tailnet join in this repo. The root is RAM, so the
        # node is new every boot: what the ephemeral key expects.
        systemd.services.apollo-tailscale-up = {
          description = "Join the tailnet using the auth key on the Apollo stick";
          wantedBy = [ "multi-user.target" ];
          wants = [ "network-online.target" ];
          after = [ "tailscaled.service" "network-online.target" "stick.mount" ];
          requires = [ "tailscaled.service" ];
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
          };
          path = with pkgs; [ tailscale jq coreutils gnugrep ];
          script = ''
            set -u

            # tailscaled creates its socket a beat after the unit starts.
            for _ in $(seq 1 60); do
              [ -S /run/tailscale/tailscaled.sock ] && break
              sleep 1
            done

            state=$(tailscale status --json 2>/dev/null | jq -r '.BackendState' 2>/dev/null || echo Unknown)
            if [ "$state" = "Running" ]; then
              echo "already on the tailnet — nothing to do"
              exit 0
            fi

            keyfile=/run/apollo-authkey
            found=""
            for cand in ${stick.mount}/keys/ts-authkey ${stick.mount}/ts-authkey; do
              [ -f "$cand" ] || continue
              # Skip comment lines before matching, and require a real body after
              # "tskey-". Both matter: the placeholder template shipped on the
              # stick EXPLAINS the format, so it contains the literal string
              # "tskey-" in its own comments — a bare `grep -m1 tskey-` matches
              # that comment and yields a 6-character "key" that fails at
              # `tailscale up` with a useless error. Found exactly that way; do
              # not simplify this.
              grep -v '^[[:space:]]*#' "$cand" \
                | grep -m1 -oE 'tskey-[A-Za-z0-9._-]{8,}' > "$keyfile" || true
              if [ -s "$keyfile" ]; then
                chmod 600 "$keyfile"
                found="$cand"
                break
              fi
            done

            if [ -z "$found" ]; then
              echo "no ts-authkey on the stick."
              echo "expected at ${stick.mount}/keys/ts-authkey, containing a line starting"
              echo "tskey-. Write one with 'apollo-key' from Sisyphus, or just run"
              echo "'sudo tailscale up' here."
              exit 0
            fi
            echo "found ts-authkey at $found"

            # NO --ssh. Tailscale SSH takes over port 22 ON THE TAILSCALE IP, so
            # enabling it means tailscaled — not OpenSSH — answers `ssh rock@apollo`.
            # A plain ssh client then gets a TCP accept and no banner at all, and
            # hangs; `nixos-anywhere` and `apollo-connect` both break. Cost an evening
            # to find: the node looked perfectly healthy (tailscale ping fine, port 22
            # "open") while being completely unreachable. OpenSSH + the authorized key
            # is the way in here.
            tailscale up --authkey="file:$keyfile" --hostname=${tailnetName}

            rm -f "$keyfile"
          '';
        };

        # ── ~/Dots ─────────────────────────────────────────────────────────────
        #
        # The repo as it was when the stick was written, baked in, so there is a
        # copy with no network at all. At boot it is laid down as ~/Dots (a git
        # repo on a `snapshot` branch); once the network is up, and if nothing in
        # it has been touched, it becomes a real clone of GitHub's main. `dots`
        # says which, and does the swap by hand. Resources/Apollo/dots.sh.
        environment.etc."apollo/dots".source = self.outPath;
        environment.etc."apollo/dots.json".text = builtins.toJSON {
          rev = self.rev or self.dirtyRev or "unknown";
          date = self.lastModifiedDate or "";
        };

        systemd.services.apollo-dots = {
          description = "Lay the stick's copy of the dots down as ~/Dots";
          wantedBy = [ "multi-user.target" ];
          after = [ "home-manager-${activeUser}.service" ];
          serviceConfig = {
            Type = "oneshot";
            User = activeUser;
            ExecStart = "${lib.getExe dots} snapshot";
          };
        };
        systemd.services.apollo-dots-sync = {
          description = "Swap the untouched ~/Dots snapshot for a clone of GitHub's main";
          wantedBy = [ "multi-user.target" ];
          wants = [ "network-online.target" ];
          after = [ "apollo-dots.service" "network-online.target" ];
          serviceConfig = {
            Type = "oneshot";
            User = activeUser;
            ExecStart = "${lib.getExe dots} boot-sync";
            TimeoutStartSec = "3min";
          };
        };

        # The machines `rescue` knows (see rescueHosts above).
        environment.etc."apollo/hosts.json".text = builtins.toJSON rescueHosts;

        environment.systemPackages = [ status rescue netcheck capture dots ] ++ (with pkgs; [
          # Mod+E. The niri binds are baked into one wrapped package shared with
          # Sisyphus, so they spawn a bare `file-manager` and each host says what
          # that is (see Modules/Desktop/niri.nix). Sisyphus points it at Luciole;
          # the stick keeps Thunar, which is what it has always had. Luciole is a
          # from-source C++/Rust build that would add a long compile and real
          # weight to a rescue image.
          (writeShellScriptBin "file-manager" ''
            exec ${lib.getExe thunar} "$@"
          '')

          # Niri is installed; it just isn't started automatically. Launch it
          # deliberately when the graphical tools are wanted.
          (writeShellScriptBin "desktop" ''
            echo "starting niri — if the screen goes black, switch back with Ctrl-Alt-F1"
            exec niri-session
          '')

          # ── rescue ──
          vim
          tmux
          home-manager
          gparted
          parted
          nix-output-monitor
          claude-code
          gh
          git
          jq
          rsync
          wl-clipboard
          grim
          slurp
          smartmontools
          nvme-cli
          hdparm
          ddrescue
          testdisk          # testdisk + photorec: lost partitions, deleted files
          efibootmgr
          pciutils
          usbutils
          lshw
          dmidecode
          lsof
          pv
          file
          unzip
          p7zip
          # ── deploy (nixos-anywhere onto the PC it's plugged into) ──
          nixos-anywhere
          nixos-facter
          ssh-to-age
          sops
          age
          mkpasswd
          inputs.disko.packages.${pkgs.stdenv.hostPlatform.system}.disko
          # ── network ──
          nmap              # also ncat, and the broadcast-* discovery scripts
          arp-scan
          netdiscover
          avahi
          gupnp-tools
          miniupnpc         # upnpc -l: the router's UPnP port forwards
          soco-cli          # Sonos: sonos-discover, sonos <room> info
          tcpdump
          wireshark-cli     # tshark (dumpcap comes with programs.wireshark)
          termshark         # Wireshark in the terminal
          iperf3
          mtr
          trippy
          ookla-speedtest
          dig
          whois
          traceroute
          curl
          wget
          bandwhich
          nethogs
          ethtool
          iw
        ]);

        fonts = {
          fontconfig.enable = true;
          packages = with pkgs; [
            nerd-fonts.fantasque-sans-mono
          ];
        };
      })
    ];
  };
}
