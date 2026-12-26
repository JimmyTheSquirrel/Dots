{
  description = "NixOS system + Home Manager (flake-parts)";

  inputs = {
    # --- Nixpkgs ---
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";

    # --- Flake Parts ---
    flake-parts.url = "github:hercules-ci/flake-parts";
    import-tree.url = "github:vic/import-tree";

    # --- Home Manager ---
    home-manager = {
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # --- Desktop Shell ---
    noctalia = {
      url = "github:noctalia-dev/noctalia";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # --- Luciole (native Wayland file manager — Sisyphus) ---
    # noctalia-dev's file manager: C++23 straight onto Wayland + GLES, no Qt and
    # no GTK. Not in nixpkgs, so this is a from-source build. Consumed by
    # Modules/Desktop/luciole.nix.
    #
    # Deliberately no `inputs.nixpkgs.follows`: nix/package.nix overrides
    # gdk-pixbuf down to 2.44.6 with the comment "2.44.8 requires Glycin 2.2;
    # the pinned collection provides its 2.1 API", and then rebuilds librsvg on
    # top of that pixbuf. That override is only correct against the glycin in
    # the nixpkgs upstream pins — point it at ours and the image loaders become
    # a coin toss. Same reasoning as skwd-wall-v2 below and millennium further down.
    luciole.url = "github:noctalia-dev/luciole";

    # --- Stashd (clipboard history popup, Mod+H — Sisyphus) ---
    # Not in nixpkgs: a from-source Go + Qt build. Its own nixpkgs is just
    # nixos-unstable, so it follows ours. Consumed by Modules/Desktop/stashd.nix,
    # which also patches it for niri.
    stashd = {
      url = "github:d7omdev/stashd";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

    # --- SKWD Wallpaper Selector (v2 — Rust; Sisyphus, Elektra) ---
    # Upstream's official NixOS support. Ships prebuilt release binaries plus
    # nixosModules.default; consumed by Modules/Desktop/skwd.nix.
    #
    # Deliberately no `inputs.nixpkgs.follows`: the binaries are autoPatchelf'd
    # against upstream's pinned nixpkgs, and matching it is what makes our
    # derivations hash-identical to the store paths upstream publishes in
    # channel.json. Overriding it turns every build into a local rebuild.
    skwd-wall-v2.url = "github:liixini/skwd-wall/nix";

    # --- Wrapper Modules ---
    wrapper-modules.url = "github:BirdeeHub/nix-wrapper-modules";

    # --- Qylock (SDDM greeter themes — Sisyphus nier-automata, Elektra women-umbrella) ---
    qylock = {
      url = "github:Darkkal44/qylock";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # --- Spicetify ---
    spicetify-nix = {
      url = "github:Gerg-L/spicetify-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # --- Helium Browser ---
    helium.url = "github:amaanq/helium-flake";

    # --- Millennium (Steam client CSS/JS injector — Steam theming) ---
    # Deliberately no `inputs.nixpkgs.follows`: upstream pins an exact nixpkgs
    # commit because the Bun dependency FOD hash is sensitive to version drift.
    # Overriding it changes the bun version and breaks the fixed-output hash.
    millennium.url = "github:SteamClientHomebrew/Millennium?dir=packages/nix";


    # --- Secrets Management ---
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # --- Disko (declarative disk partitioning for nixos-anywhere) ---
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # --- Nixflix (declarative media server — arr stack + Jellyfin auto-wiring) ---
    nixflix = {
      url = "github:kiriwalawren/nixflix/v3.2.0";
      inputs.nixpkgs.follows = "nixpkgs-unstable";
    };

  };

  outputs = inputs: inputs.flake-parts.lib.mkFlake
    { inherit inputs; }
    {
      systems = [ "x86_64-linux" ];

      imports = [
        (inputs.import-tree ./Hosts)
        (inputs.import-tree ./Modules)
      ];
    };
}
