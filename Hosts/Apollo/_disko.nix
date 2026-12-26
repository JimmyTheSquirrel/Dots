# Apollo's stick: a boot partition, the Nix store, and nothing else.
# (A plain NixOS module: import-tree skips paths containing "/_".)
#
# `/` is a tmpfs, so it is empty at every boot and gone at every shutdown. That
# one line is the whole "wipes itself" trick (people call it impermanence, or
# "erase your darlings"): NixOS needs only /nix and /boot to start, and builds
# /etc, the users and the home folder again from the system in the store.
#
# What does stay on the stick:
#   /boot                    the boot menu and its kernels
#   /nix/store, /nix/var     the system and its versions (rebuilds are kept)
#   /nix/keys/age-keys.txt   the age key that opens Secrets/secrets.yaml
{ inputs, ... }: {
  imports = [ inputs.disko.nixosModules.disko ];

  disko.devices = {
    # ⛔ Not `main`. disko names partitions disk-<name>-<partition>, and Elektra's
    # disk is `main`: with the stick in her machine there would be two
    # disk-main-ESP, and each system could mount the other's as its /boot.
    disk.apollo = {
      type = "disk";
      # Deliberately not a real disk. `apollo-install` works out which one the
      # stick is and passes it in, so nothing here can point at the wrong drive.
      device = "/dev/disk/by-id/chosen-by-apollo-install";
      content = {
        type = "gpt";
        partitions = {
          ESP = {
            priority = 1;
            size = "1G";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "fmask=0077" "dmask=0077" ];
            };
          };
          nix = {
            priority = 2;
            size = "100%";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/nix";
              mountOptions = [ "noatime" ];
            };
          };
        };
      };
    };

    # Half the RAM at most, and only as much as is really in it.
    nodev."/" = {
      fsType = "tmpfs";
      mountOptions = [ "size=50%" "mode=755" ];
    };
  };
}
