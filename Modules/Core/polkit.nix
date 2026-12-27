{ ... }: {
  flake.nixosModules.polkit = { pkgs, ... }: {
    security.polkit.enable = true;
    services.udisks2.enable = true;
    services.gvfs.enable = true;

    # Apollo's stick, by name in the file manager. The labels on the stick are for
    # every other computer (Hosts/Apollo/_disko.nix), and exFAT's holds only 11
    # characters; this name can be any length, and needs nothing changed on the stick.
    services.udev.extraRules = ''
      SUBSYSTEM=="block", ENV{ID_PART_ENTRY_NAME}=="disk-apollo-nix", ENV{UDISKS_NAME}="Apollo - System"
      SUBSYSTEM=="block", ENV{ID_PART_ENTRY_NAME}=="disk-apollo-storage", ENV{UDISKS_NAME}="Apollo - Storage"
    '';

    # Not a polkit concern: NTFS support, most likely so udisks2 above can mount
    # Windows-formatted drives from the file manager. Left here because moving
    # it would change nothing; it is the odd one out if this module is split.
    boot.supportedFilesystems = [ "ntfs" ];

    # polkit_gnome is NOT in environment.systemPackages: the unit below runs it
    # by store path, and the package has nothing else to offer the system
    # profile — no bin/, and its XDG autostart entry is OnlyShowIn=GNOME;XFCE;Unity.
    systemd.user.services.polkit-gnome = {
      description = "polkit-gnome authentication agent";
      after = [ "graphical-session.target" ];
      partOf = [ "graphical-session.target" ];
      wantedBy = [ "graphical-session.target" ];
      serviceConfig = {
        ExecStart = "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
        Restart = "on-failure";
      };
    };
  };
}
