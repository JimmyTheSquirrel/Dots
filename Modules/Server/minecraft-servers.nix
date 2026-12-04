{ ... }: {
  # ════════════════════════════════════════════════════════════════════════════
  # The Minecraft servers on Asgard — THIS is the file to edit.
  # ════════════════════════════════════════════════════════════════════════════
  # One entry per server; every option is explained in minecraft.nix (beside
  # this file) and the how-to is Claude/minecraft.md. After a change, deploy:
  #   system-rebuild rock Asgard
  # The server restarts with the new settings, and backs its world up first.
  #
  # On Asgard (or `ssh -t asgard minecraft …` from Sisyphus):
  #   minecraft                       what's running, the address, who's on
  #   minecraft logs dragons          watch it start (first start: a few minutes)
  #   minecraft console dragons       type server commands (op, say, whitelist…)
  #   minecraft mods dragons          the exact mod files — players need the same
  flake.nixosModules.server = { ... }: {
    my.minecraft.instances = {

      # NeoForge 1.21.1 with Create, Book of Dragons and Immersive Portals.
      # Open to the internet through the router (public), no whitelist.
      dragons = {
        port = 25565; # Minecraft's default: friends type just the address
        public = true;
        java = "21"; # NeoForge 1.21.1 needs Java 21
        loader = "neoforge";
        version = "1.21.1";
        memory = 6; # GB of heap; Create + portals + dragons
        motd = "Asgard · Dragons";
        allowFlight = true; # riding dragons otherwise gets you kicked for "flying"
        mods = {
          curseforge = [
            "create"          # curseforge.com/minecraft/mc-mods/create
            "book-of-dragons" # curseforge.com/minecraft/mc-mods/book-of-dragons
          ];
          modrinth = [
            # modrinth.com/mod/immersive-portals-neoforge — its NeoForge 1.21.1
            # builds are BETAS, and the default is releases only, so `:beta`.
            "immersive-portals-neoforge:beta"
          ];
        };
      };

      # ── More servers: copy one of these in, give it its own port. ─────────
      # Plain survival, only started when wanted:
      #   survival = {
      #     port = 25566;
      #     version = "26.2";
      #     autoStart = false;
      #   };
      # A whole modpack (it picks its own loader and mods):
      #   pack = {
      #     port = 25567;
      #     java = "21";
      #     modpack.curseforge = "all-the-mods-10";
      #     memory = 10;
      #     allowFlight = true;
      #   };
    };
  };
}
