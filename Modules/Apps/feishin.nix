{ ... }: {
  # Feishin: the music player on the desktop, for the music in Jellyfin
  # (Claude/music.md). The first start asks for a server: Jellyfin,
  # http://asgard:8096, and your own Jellyfin login. It keeps that itself.
  flake.nixosModules.feishin = { pkgs, activeUser, ... }: {
    home-manager.users.${activeUser}.home.packages = [ pkgs.feishin ];
  };
}
