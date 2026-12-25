# Ryubing — the Nintendo Switch emulator (the community Ryujinx fork).
#
# ⚠️ Nothing it installs is called `ryubing`: the binaries are `Ryujinx`, `ryujinx`
# and `Ryujinx.sh`. The package brings its own menu entry (Ryujinx.desktop, with the
# NX file types), so it needs none of ours.
{ ... }: {
  flake.nixosModules.ryubing = { pkgs, ... }: {
    environment.systemPackages = [ pkgs.ryubing ];
  };
}
