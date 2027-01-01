{
  description = "NixOS system + Home Manager (flake-parts)";

  inputs = {
    # --- Nixpkgs ---
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";

    # --- Flake Parts ---
    flake-parts.url = "github:hercules-ci/flake-parts";
    import-tree.url = "github:vic/import-tree";

    # --- Home Manager ---
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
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
    # a coin toss. This is NOT the reasoning skwd-wall-v2 below used to give:
    # that one had to start following ours, and why is written out there.
    luciole.url = "github:noctalia-dev/luciole";

    # --- SKWD Wallpaper Selector (v2 — Rust; Sisyphus, Elektra) ---
    # Upstream's official NixOS support. Ships prebuilt release binaries plus
    # nixosModules.default; consumed by Modules/Desktop/skwd.nix.
    #
    # ⭐ `inputs.nixpkgs.follows` is REQUIRED here, added 2027-01-02 after the
    # picker stopped opening at all. It was deliberately absent before: the
    # binaries are autoPatchelf'd against upstream's pinned nixpkgs, and
    # matching that pin is what made our derivations hash-identical to the
    # store paths upstream publishes in channel.json, so every build was a
    # cache hit. The price of following ours is that each build runs
    # autoPatchelf locally — patchelf only, nothing is compiled, so it is
    # seconds, not a rebuild in any real sense.
    #
    # Why it has to be ours: these are GUI programs that dlopen the SYSTEM's
    # Vulkan ICD out of /run/opengl-driver, and that ICD belongs to `nixpkgs`,
    # never to upstream's pin. Upstream's nixpkgs (Oct 2026) carries glibc
    # 2.42; ours carries glibc 2.44, and our mesa 26.3.3 pulls in libLLVM
    # 21.1.8, which needs GLIBC_2.44. So the picker started up on glibc 2.42,
    # dlopened libvulkan_radeon.so, and the loader refused it —
    #   libm.so.6: version `GLIBC_2.44' not found (required by libLLVM.so.21.1)
    # — for every ICD in turn, ending in "Failed to detect any valid GPUs in
    # the current config". wgpu then had no adapter to give the layer-shell
    # surface, so `skwd-wall-v2` (Mod+W) exited 1 having drawn nothing, and
    # `skwd-helm hw-probe` answered `{"adapters":[],"hardware_gpu":false}`.
    #
    # ⚠ skwd-walld keeps working right through this — a static wallpaper needs
    # no Vulkan — so the wallpaper on screen, `skwd-helm current` and the whole
    # colour pipeline all look perfectly healthy while the picker is dead.
    # ⚠ Bumping the input does NOT fix it: the 1.0.1 we moved to the same day
    # pins an even OLDER nixpkgs than beta.29 did, so chasing the version only
    # widens the skew. With the follows in place upstream's pin stops mattering
    # and any version builds against our glibc.
    skwd-wall-v2 = {
      url = "github:liixini/skwd-wall/nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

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
      url = "github:kiriwalawren/nixflix/v7.2.0";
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
