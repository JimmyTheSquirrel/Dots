# Apollo — the USB stick you boot when a machine won't, or has nothing on it yet.
#
# A full NixOS installed on the stick, not an ISO (it was one until 2026-12-26).
# It boots into the usual niri + noctalia desktop, signed in from the repo's
# secrets, on the tailnet, with this repo in ~/Dots. Everything done in it is
# wiped at shutdown: only the system itself stays on the stick (./_disko.nix).
#
# Its two jobs:
#   1. Fix a machine by hand: `apollo-rescue` opens the NixOS on its disk and
#      gives you a shell in it, or rebuilds it from ~/Dots.
#   2. Install one from Sisyphus. It joins the tailnet by itself at boot, then
#        apollo-connect                     -> a shell on the stick
#        apollo-deploy <attr> <target>      -> nixos-anywhere installs that host
#
# Put it on the stick, or update the stick:  apollo-install   (Claude/deploy.md)
{ self, inputs, ... }:
let
  # The tailnet node name. On the tailnet it shows up as the stick it lives on,
  # which is what you type: `ssh rock@apollo`.
  tailnetName = "apollo";
in {
  flake.nixosConfigurations.rock-Apollo = self.lib.mkHost {
    activeUser = "rock";
    hostName = "Apollo";
    stateVersion = "25.05";

    modules = [
      ./_hardware.nix
      ./_disko.nix

      self.nixosModules.base
      self.nixosModules.sops
      self.nixosModules.tailscale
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
      self.nixosModules.deploy-tools

      ({ config, pkgs, pkgs-unstable, lib, activeUser, ... }:
      let
        # Two logins that work once they are in Secrets/secrets.yaml, and are
        # skipped until then. sops leaves the names readable, so Nix can look.
        # (Declaring a secret that isn't in the file fails the build.)
        #   claude-oauth-token   from `claude setup-token`: your subscription
        #   apollo-ssh-key       a private key the other machines and GitHub accept
        secretsFile = "\n" + builtins.readFile ../../Secrets/secrets.yaml;
        hasSecret = name: lib.hasInfix "\n${name}:" secretsFile;
        secretPath = name: config.sops.secrets.${name}.path;

        # Is there a screen niri can draw on? It needs a card with a render node
        # and a monitor on it; the firmware's own framebuffer (all an NVIDIA
        # machine has here, ./_hardware.nix) has none. Waits for the driver, as
        # tty1 can log in before it has loaded, but not when every card is NVIDIA.
        apollo-gpu = pkgs.writeShellApplication {
          name = "apollo-gpu";
          runtimeInputs = [ pkgs.coreutils pkgs.gnugrep ];
          text = ''
            other=0
            for dev in /sys/bus/pci/devices/*; do
              [[ "$(cat "$dev/class")" == 0x03* ]] || continue
              [[ "$(cat "$dev/vendor")" == 0x10de ]] || other=1
            done
            (( other )) || exit 1
            for _ in $(seq 20); do
              for out in /sys/class/drm/card[0-9]*-*; do
                [[ -e "$out/status" && "$(cat "$out/status")" == connected ]] || continue
                [[ -n "$(ls -d "$out"/device/device/drm/renderD* 2>/dev/null)" ]] && exit 0
              done
              sleep 0.5
            done
            exit 1
          '';
        };

        # Starts niri, and stops it again if it gets nothing onto a screen. On a
        # card it can't draw with it doesn't exit, it runs on with the last text
        # frozen on the monitor and the keyboard taken, which looks like a crash.
        # Once it is gone tty1 is a console again.
        desktop = pkgs.writeShellApplication {
          name = "desktop";
          runtimeInputs = [ pkgs.coreutils pkgs.jq ];
          text = ''
            drawing() {
              local sock n
              for sock in "$XDG_RUNTIME_DIR"/niri.*.sock; do
                n=$(NIRI_SOCKET=$sock timeout 3 niri msg --json outputs 2>/dev/null | jq length) || continue
                (( ''${n:-0} > 0 )) && return 0
              done
              return 1
            }
            (
              for _ in $(seq 30); do
                sleep 1
                drawing && exit 0
              done
              systemctl --user stop niri.service
              exit 1
            ) &
            watch=$!
            APOLLO_DESKTOP=1 niri-session || true
            kill "$watch" 2>/dev/null || true
            wait "$watch" 2>/dev/null || {
              echo
              echo "   niri couldn't draw on this screen, so here is the console instead."
              echo "   why:        journalctl -b _UID=$UID | grep niri"
              echo "   try again:  desktop"
            }
          '';
        };

        # Claude Code with nothing in the home folder: signed in from the
        # secrets, and past the first-run questions it would ask at every boot.
        # The subscription token if there is one, else the API key (which bills
        # the API account, and Claude asks before it uses it). `/login` inside a
        # session still wins, until the shutdown.
        claude = pkgs.writeShellApplication {
          name = "claude";
          runtimeInputs = [ pkgs.jq ];
          text = ''
            if [[ -z "''${CLAUDE_CODE_OAUTH_TOKEN:-}''${ANTHROPIC_API_KEY:-}" && ! -e "$HOME/.claude/.credentials.json" ]]; then
              if [[ -r /run/secrets/claude-oauth-token ]]; then
                CLAUDE_CODE_OAUTH_TOKEN=$(< /run/secrets/claude-oauth-token)
                export CLAUDE_CODE_OAUTH_TOKEN
              elif [[ -r /run/secrets/anthropic-api-key ]]; then
                ANTHROPIC_API_KEY=$(< /run/secrets/anthropic-api-key)
                export ANTHROPIC_API_KEY
              fi
              if [[ ! -e "$HOME/.claude.json" && -n "''${CLAUDE_CODE_OAUTH_TOKEN:-}''${ANTHROPIC_API_KEY:-}" ]]; then
                jq -n --arg dots "$HOME/Dots" \
                  '{ hasCompletedOnboarding: true, projects: { ($dots): { hasTrustDialogAccepted: true } } }' \
                  > "$HOME/.claude.json"
              fi
            fi
            exec ${lib.getExe pkgs-unstable.claude-code} "$@"
          '';
        };

        apollo-rescue = pkgs.writeShellApplication {
          name = "apollo-rescue";
          runtimeInputs = with pkgs; [ coreutils gawk gnugrep gnused util-linux jq ];
          text = builtins.readFile ../../Resources/Scripts/apollo-rescue.sh;
        };

        # Printed on every login (console and ssh). Answers, without typing
        # anything: is it on the tailnet, what do I type from Sisyphus, and what
        # hardware is this (the disk name is what Hosts/<Host>/_disko.nix needs,
        # the GPU what NVIDIA's `open` setting does).
        apollo-status = pkgs.writeShellApplication {
          name = "apollo-status";
          runtimeInputs = with pkgs; [ coreutils gawk gnugrep gnused jq pciutils util-linux config.services.tailscale.package ];
          text = ''
            c() { printf '\033[%sm%s\033[0m' "$1" "$2"; }

            echo
            c "1;36" "  ╭───────────────────────────────────────────────────────────╮"; echo
            c "1;36" "  │  APOLLO · everything here is wiped at shutdown            │"; echo
            c "1;36" "  ╰───────────────────────────────────────────────────────────╯"; echo
            echo

            state=$(tailscale status --json 2>/dev/null | jq -r '.BackendState' 2>/dev/null || echo Unknown)
            ip=$(tailscale ip -4 2>/dev/null | head -1 || true)
            if [[ "$state" == Running && -n "$ip" ]]; then
              printf "   tailnet   "; c "1;32" "connected"; printf "  %s  (as '%s')\n" "$ip" "$(uname -n)"
              printf "   from Sisyphus: "; c "1;33" "apollo-connect"; echo
            else
              printf "   tailnet   "; c "1;31" "NOT CONNECTED"; printf "  (state: %s)\n" "$state"
              echo "   Wi-Fi     click the network icon by the clock, or type nmtui"
              echo "             once it is online it joins the tailnet by itself"
              echo "   still no  journalctl -u tailscaled-autoconnect --no-pager | tail -20"
              echo "             sudo tailscale up signs in by hand"
            fi
            [[ -d /run/secrets ]] || { printf "   secrets   "; c "1;31" "NOT OPENED"; echo "  (no /nix/keys/age-keys.txt that fits)"; }
            echo

            echo "   disks     (the name below is what Hosts/<Host>/_disko.nix needs)"
            lsblk -dno NAME,SIZE,MODEL 2>/dev/null | sed 's/^/     /' || true
            echo

            gpu=$(lspci 2>/dev/null | grep -iE 'vga|3d controller' | sed 's/^[^ ]* //' | head -2 || true)
            [[ -n "$gpu" ]] && { echo "   gpu"; printf '%s\n' "$gpu" | sed 's/^/     /'; echo; }

            printf "   ram       %s\n" "$(awk '/MemTotal/ {printf "%.1f GB", $2/1048576}' /proc/meminfo)"
            echo
            echo "   here      apollo-rescue   open or rebuild the NixOS on this machine's disk"
            echo "             claude          Claude Code, in ~/Dots"
            echo "             system-rebuild  rebuild the stick, or push to another machine"
            echo "             desktop         start niri by hand"
            echo "             apollo-status   reprint this"
            printf "   "; c "1;33" "push what you change in ~/Dots before you shut down (git-sync)"; echo
            echo
          '';
        };
      in {
        networking.hostName = tailnetName;

        # nixos-anywhere looks for VARIANT_ID=installer in /etc/os-release and,
        # when it finds it, SKIPS the kexec phase. Nothing re-boots mid-install,
        # so the SSH session (and the tailnet link carrying it) survives from
        # start to finish. The ISO had this from NixOS's installer profile.
        system.nixos.variant_id = "installer";

        # ── Signed in from the secrets ────────────────────────────────────────
        #
        # The age key is the stick's own (&apollo in .sops.yaml), planted by
        # `apollo-install`. It has to be on /nix: the home folder the sops
        # module expects it in is empty when the secrets are opened. The stick is
        # the secret, as it always was: whoever holds it can open them.
        #
        # ⚠ The Wi-Fi pair is declared here and NOT in Modules/Core/sops.nix on
        # purpose: that would put it on every host (Claude/secrets.md).
        sops = {
          age.keyFile = lib.mkForce "/nix/keys/age-keys.txt";
          secrets = {
            tailscale-installer-key = { };
            wifi-ssid = { };
            wifi-password = { };
          }
          // lib.optionalAttrs (hasSecret "claude-oauth-token") { claude-oauth-token.owner = activeUser; }
          // lib.optionalAttrs (hasSecret "apollo-ssh-key") { apollo-ssh-key.owner = activeUser; };
          templates."wifi.env".content = ''
            WIFI_SSID=${config.sops.placeholder.wifi-ssid}
            WIFI_PASSWORD=${config.sops.placeholder.wifi-password}
          '';
        };
        environment.sessionVariables.SOPS_AGE_KEY_FILE = "/nix/keys/age-keys.txt";

        networking.networkmanager.ensureProfiles = {
          environmentFiles = [ config.sops.templates."wifi.env".path ];
          profiles.home = {
            connection = { id = "home"; type = "wifi"; };
            wifi = { mode = "infrastructure"; ssid = "$WIFI_SSID"; };
            wifi-security = { key-mgmt = "wpa-psk"; psk = "$WIFI_PASSWORD"; };
          };
        };

        # Joins the tailnet by itself, as an ephemeral node. Upstream's unit
        # tries once; here the network may turn up late (Wi-Fi picked by hand),
        # so it keeps trying.
        #
        # ⛔ No --ssh in extraUpFlags. Tailscale SSH takes over port 22 ON THE
        # TAILSCALE IP, so tailscaled, not OpenSSH, answers `ssh rock@apollo`: a
        # plain ssh client gets a TCP accept and no banner, and hangs;
        # nixos-anywhere and apollo-connect both break (Claude/deploy.md).
        services.tailscale.authKeyFile = secretPath "tailscale-installer-key";
        systemd.services.tailscaled-autoconnect = {
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          unitConfig.StartLimitIntervalSec = 0;
          serviceConfig = { Restart = "on-failure"; RestartSec = 20; };
        };

        programs.ssh.extraConfig = lib.mkIf (hasSecret "apollo-ssh-key") ''
          Host *
            IdentityFile ${secretPath "apollo-ssh-key"}
        '';
        # git push goes over ssh with it (below). GitHub's own host key is spelled
        # out because known_hosts starts empty at every boot.
        programs.ssh.knownHosts."github.com".publicKey =
          "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";

        # ── SSH in: keys only ─────────────────────────────────────────────────
        #
        # A new host key at every boot, which is why the apollo-* tools don't
        # check it. ed25519 only: an RSA key takes seconds to make each time.
        services.openssh = {
          enable = true;
          hostKeys = [{ type = "ed25519"; path = "/etc/ssh/ssh_host_ed25519_key"; }];
          settings = {
            PasswordAuthentication = false;
            KbdInteractiveAuthentication = false;
            PermitRootLogin = "prohibit-password";
          };
        };

        # ── The user ──────────────────────────────────────────────────────────
        # The uid is spelled out because the age key on the stick is owned by it.
        users.users.${activeUser}.uid = 1000;
        # Whoever is at the keyboard is logged in already, so a sudo password
        # would guard nothing, and nixos-anywhere needs sudo without one.
        security.sudo.wheelNeedsPassword = false;
        # nixos-anywhere --build-on local builds the target's closure on Sisyphus
        # and `nix copy`s it here, which the receiving user must be trusted to
        # accept ("cannot add path ... untrusted user").
        nix.settings.trusted-users = [ activeUser ];
        # rock's own deployer tools (writing the stick, requests) stay on Sisyphus.
        my.deploy-tools.admin = false;

        # ── Console first, then the desktop ───────────────────────────────────
        #
        # tty1 logs in and starts niri if there is a screen it can draw on, so
        # whatever goes wrong ends at a console that says what machine this is.
        # Ctrl+Alt+F2 is always another one, logged in.
        #
        # Not a display manager: on unknown hardware the graphical session is the
        # most likely thing to fail, and then a greeter leaves a BLACK SCREEN with
        # no way to tell a dead machine from a booting one (her RTX 3070, twice).
        # ⚠ services.xserver.enable alone turns the display-manager framework on,
        # and that CLAIMS tty1, so no console appears either. Nothing here sets
        # it; the mkForces are a guard. Claude/deploy.md -> The blank screen.
        services.xserver.enable = lib.mkForce false;
        services.displayManager.enable = lib.mkForce false;
        services.greetd.enable = lib.mkForce false;
        services.getty.autologinUser = activeUser;

        # niri-session starts itself again through a login shell, which reads
        # this too: APOLLO_DESKTOP (set by `desktop`) is what stops that going
        # round for ever.
        programs.zsh.loginShellInit = ''
          if [[ "$(tty)" == /dev/tty1 && -z "$APOLLO_DESKTOP" ]] && ${lib.getExe apollo-gpu}; then
            ${lib.getExe desktop}
          fi
          [[ -n "$APOLLO_DESKTOP" ]] || apollo-status
        '';

        # ── ~/Dots, fresh from GitHub ─────────────────────────────────────────
        systemd.services.apollo-dots = {
          description = "Clone the Dots repo into the empty home folder";
          wantedBy = [ "multi-user.target" ];
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          unitConfig.StartLimitIntervalSec = 0;
          serviceConfig = {
            Type = "oneshot";
            RemainAfterExit = true;
            User = activeUser;
            Restart = "on-failure";
            RestartSec = 15;
          };
          path = [ pkgs.git pkgs.openssh ];
          script = ''
            [ -e "$HOME/Dots" ] || git clone https://github.com/JimmyTheSquirrel/Dots "$HOME/Dots"
          '';
        };

        # ── The store is the one thing that could pile up ─────────────────────
        #
        # Whatever the last session built or `nix shell`ed is still in the store,
        # with nothing pointing at it now. Swept as the stick boots, before
        # anything new is built: base.nix's weekly timer could fire in the middle
        # of an install and take a system that is only half copied.
        nix.gc.automatic = lib.mkForce false;
        nix.optimise.automatic = lib.mkForce false;
        systemd.services.apollo-tidy = {
          description = "Sweep what the last session left in the Nix store";
          wantedBy = [ "multi-user.target" ];
          serviceConfig = { Type = "oneshot"; Nice = 19; IOSchedulingClass = "idle"; };
          path = [ config.nix.package ];
          script = ''
            nix-env -p /nix/var/nix/profiles/system --delete-generations +3
            nix-store --gc
          '';
        };
        services.journald.storage = "volatile";

        # ── The usual desktop, without the rest of Modules/Desktop/desktop.nix ─
        # (LibreOffice, Prism, four JDKs, printing, and the X server above.)
        programs.dconf.enable = true;
        services.upower.enable = true;
        hardware.bluetooth.enable = true;
        environment.sessionVariables = {
          NIXOS_OZONE_WL = "1"; # Helium on native Wayland
          XCURSOR_THEME = "Bibata-Modern-Classic";
          XCURSOR_SIZE = "24";
        };
        # The home folder is empty at every boot, so anything that greets a new
        # user would greet this one every time: noctalia's welcome window here,
        # and the keyring below. There is no skwd to draw a wallpaper, so noctalia
        # shows the one it comes with.
        my.noctalia.lockedSettingsExtra = {
          shell.setup_wizard_enabled = false;
          wallpaper.enabled = true;
        };
        home-manager.users.${activeUser} = {
          dconf.settings."org/gnome/desktop/interface".color-scheme = "prefer-dark";
          # A keyring with no password. Without one the first program to look (and
          # noctalia looks at once) gets a "choose a password for the new keyring"
          # window. It is in RAM like the rest of the home folder.
          home.activation.openKeyring = {
            after = [ "writeBoundary" ];
            before = [ ];
            data = ''
              rings="$HOME/.local/share/keyrings"
              if [ ! -e "$rings/login.keyring" ]; then
                run mkdir -p -m 700 "$rings"
                run install -m 600 ${pkgs.writeText "login.keyring" ''
                  [keyring]
                  display-name=Login
                  ctime=0
                  mtime=0
                  lock-on-idle=false
                  lock-after=false
                ''} "$rings/login.keyring"
                run install -m 600 ${pkgs.writeText "keyring-default" "login"} "$rings/default"
              fi
            '';
          };
          # ~/Dots is cloned over https, which needs no login to read. Pushing
          # does, so that half goes over ssh, with apollo-ssh-key.
          programs.git.settings = lib.mkIf (hasSecret "apollo-ssh-key") {
            url."git@github.com:".pushInsteadOf = "https://github.com/";
          };
        };
        fonts.packages = [ pkgs.nerd-fonts.fantasque-sans-mono ];

        environment.systemPackages = with pkgs; [
          (lib.hiPrio claude)
          apollo-status
          apollo-rescue
          desktop

          # Mod+E. The niri binds are baked into one wrapped package shared with
          # Sisyphus, so they spawn a bare `file-manager` and each host says what
          # that is (see Modules/Desktop/niri.nix). Sisyphus points it at Luciole,
          # a from-source C++/Rust build; Thunar is plenty on a rescue stick.
          (writeShellScriptBin "file-manager" ''
            exec ${lib.getExe thunar} "$@"
          '')

          # the desktop
          bibata-cursors
          adwaita-icon-theme
          hicolor-icon-theme
          xdg-utils
          wl-clipboard
          grim
          slurp
          # rescue
          gparted
          ntfs3g
          exfatprogs
          nix-output-monitor
          rsync
          tmux
          # deploy
          jq
          nixos-anywhere
          nixos-facter
          ssh-to-age
          mkpasswd
          inputs.disko.packages.${pkgs.stdenv.hostPlatform.system}.disko
        ];
      })
    ];
  };
}
