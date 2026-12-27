{...}: {
  flake.nixosModules.server = {...}: {
    my.minecraft.instances = {
      dragons = {
        # Off until rock starts it: `minecraft start dragons`, or Start in the
        # Asgard app. Neither a reboot nor a deploy brings it up (2026-12-27).
        autoStart = false;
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
