# Asgard — the headless media server. Intel, systemd-boot, disko-managed disks.
# Hardware: ./_hardware.nix   Disks: ./_disko.nix   Services: Modules/Server/
{ self, ... }: {
  flake.nixosConfigurations.rock-Asgard = self.lib.mkHost {
    activeUser = "rock";
    hostName = "Asgard";
    stateVersion = "25.05";

    modules = [
      ./_hardware.nix
      ./_disko.nix

      # Shared base modules (shell, git, fonts, nix settings, user setup)
      self.nixosModules.base
      self.nixosModules.locale
      self.nixosModules.sops
      self.nixosModules.zsh
      self.nixosModules.git
      self.nixosModules.starship
      self.nixosModules.fastfetch
      self.nixosModules.btop

      # The full media server stack
      self.nixosModules.server

      # Home automation (smart plugs) — web UI on :8123
      self.nixosModules.home-assistant

      # MarsBar — partner-facing dashboard on its own tailnet node (marsbar:1111)
      self.nixosModules.marsbar

      ({ activeUser, ... }: {
        # ── IPv6 ──────────────────────────────────────────────────────────────
        # ✅ 2026-12-05: IPv6 WORKS here, and everything that used to be in this
        # block was treating a symptom of something else entirely.
        #
        # For two months the LAN got router advertisements but no v6 ever left
        # the house, so .NET apps (Jellyfin, the arrs) tried AAAA first and hung
        # the full 100 s HttpClient timeout — which is what broke TMDb metadata.
        # The cure was `networking.enableIPv6 = false` here, plus a per-interface
        # disable_ipv6 sysctl and a getaddrinfo precedence table ranking IPv4
        # above IPv6. All three are now DELETED, because the actual cause was:
        #
        #   ⭐ the router's IPv6 WAN was still set to PPPoE with the PREVIOUS
        #     ISP's credentials (…@leaptel.com.au), left behind by the Leaptel →
        #     Superloop change. It was a failed login, never a dead path — which
        #     is exactly why it "survived" the ISP change.
        #
        # Set to Dynamic IP (SLAAC/DHCPv6) on the router and v6 came straight up
        # (10 ms to Cloudflare). Asgard therefore wants a normal dual stack now.
        #
        # ⭐ This also matters beyond metadata: the house is behind CGNAT on IPv4
        # (Claude/minecraft.md → the router port forward), so **IPv6 is the only
        # way in from the internet that does not need the ISP's cooperation**.
        # If v6 ever genuinely breaks again, the honest fix is at the router —
        # do NOT reinstate the lines above without re-reading that history.

        # Boot — systemd-boot (no GRUB on server, single system)
        boot.loader.systemd-boot.enable = true;
        # As on the desktops. Without it every version still in the store is kept
        # on the 512 MB ESP, at about 57 MB for each new kernel + initrd: nine or
        # so different ones fill it, and then a rebuild fails.
        boot.loader.systemd-boot.configurationLimit = 10;
        boot.loader.efi.canTouchEfiVariables = true;

        # Allow remote deploys from Sisyphus (nix-copy-closure needs trusted-users)
        nix.settings.trusted-users = [ activeUser ];

        # SSH for remote management
        services.openssh = {
          enable = true;
          settings.PasswordAuthentication = false;
        };

        # sudo asks for a password here, like every other host (the NixOS
        # default; `security.sudo.wheelNeedsPassword = false` used to be set
        # here and was removed 2026-11-12). It is the SAME password as
        # Sisyphus: there is no initialPassword on this host, rock's hash comes
        # from the sops `user-password-hash` secret (Modules/Core/sops.nix) on
        # every host that imports sops.
        #
        # Deploys are unaffected. Both halves of system-rebuild ask the target
        # whether sudo is passwordless (`sudo -n true` over ssh) and pass
        # `--sudo` or `--ask-sudo-password` to nixos-rebuild accordingly — see
        # Resources/Scripts/system-rebuild.sh and Resources/Rebuild/rebuild/jobs.py.
        # The app catches the prompt and shows a box; the password typed there
        # is the one on THIS machine, Asgard.
        #
        # /downloads' tmpfiles rules live with the rest of the data directories
        # in Modules/Server/storage.nix — they were declared twice.
      })
    ];
  };
}
