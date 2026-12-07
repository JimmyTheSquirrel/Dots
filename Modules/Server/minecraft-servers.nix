{...}: {
  flake.nixosModules.server = {...}: {
    my.minecraft.instances = {
      dragons = {
        port = 25565;
        public = true;
        java = "21";
        loader = "neoforge";
        version = "1.21.1";
        memory = 8;

        difficulty = "hard";
        hardcore = false;

        extraEnv.LEVEL = "terralith";
        extraEnv.LEVEL_TYPE = "AMPLIFIED";

        motd = "Asgard · Dragons";
        allowFlight = true;

        mods = {
          curseforge = [
            "create"
            "book-of-dragons"
            "fauna-engine"
            "create-mob-farming:8914259"
            "farmers-delight:8765184"
            "slice-and-dice:8929365"
            "kotlin-for-forge:9641139"
          ];

          modrinth = [
            #"immersive-portals-neoforge:beta"
            "terralith"
            "lithostitched"
            "lithium"
            "bobby-sync"
            "chunky"
          ];
        };
      };
    };
  };
}
