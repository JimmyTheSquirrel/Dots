{ ... }: {
  # Feishin: the music player on the desktop, for the music in Aurral
  # (Claude/music.md). The first start asks for a server: OpenSubsonic,
  # http://asgard:3001, and the usual login. It keeps that itself.
  flake.nixosModules.feishin = { pkgs, activeUser, ... }: {
    home-manager.users.${activeUser}.home.packages = [ pkgs.feishin ];
  };
}
