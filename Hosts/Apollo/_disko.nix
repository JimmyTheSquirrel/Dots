# Apollo's stick: a boot partition, the Nix store, a storage area, and nothing else.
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
#   /mnt/storage             plain USB space, nothing to do with the system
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
          # Sized, not "100%", so that the rest of the stick is ordinary USB
          # space. The system itself is about 11G. None of the rest is for temporary
          # files, which are in RAM: an update copies the new version in before the
          # old one goes, and after a big `nix flake update` they share almost nothing.
          # Two are kept, so 32G is two, and most of a third on its way in.
          nix = {
            priority = 2;
            size = "32G";
            content = {
              type = "filesystem";
              format = "ext4";
              mountpoint = "/nix";
              extraArgs = [ "-L" "Apollo - System" ]; # 16 characters at most
              mountOptions = [ "noatime" ];
            };
          };
          # Just a USB drive. Nothing on here belongs to Apollo — it is for
          # carrying files about, and every other machine sees it as a normal
          # removable volume named Apollo Data (exFAT stops at 11 characters; our own
          # machines show both by their full names, Modules/Core/polkit.nix).
          #
          # exFAT because Windows and macOS both read it and it has no 4G file
          # size limit (FAT32 would refuse an 8G Windows ISO). ⚠️ disko has no
          # exfat case of its own, so it pulls in no mkfs: `apollo-install`
          # carries exfatprogs, and disko's script does PATH=<pkgs>:$PATH, which
          # keeps it. Type 0700 is "Microsoft basic data", what Windows expects.
          #
          # ⚠️ nofail: a rescue stick has to boot even when this is unreadable.
          storage = {
            priority = 3;
            size = "100%";
            type = "0700";
            content = {
              type = "filesystem";
              format = "exfat";
              mountpoint = "/mnt/storage";
              extraArgs = [ "-L" "Apollo Data" ];
              # exFAT carries no ownership, so it is handed to the user (uid is
              # pinned to 1000 in Hosts/Apollo/system.nix) at mount time.
              mountOptions = [ "uid=1000" "gid=100" "umask=0022" "nofail" ];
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
