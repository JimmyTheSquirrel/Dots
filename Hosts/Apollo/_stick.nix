# Apollo's stick: NixOS installed straight onto a USB drive, wiped at every boot.
#
# A plain NixOS module (import-tree skips paths containing "/_"), called with
# the layout `system.nix` also exports as `flake.lib.apolloStick` — the
# `apollo-stick` command on Sisyphus partitions the drive from the same values,
# so the labels below and the ones it writes cannot drift apart.
#
#   1  apollo-efi     1G    FAT32    the boot loader (systemd-boot) + kernels
#   2  apollo-system  50G   ext4     /nix — the system itself, nothing else
#   3  apollo-data    rest  exFAT    "Apollo": an ordinary drive for any PC,
#                                    and where the stick keeps what it collects
#
# Why not the live ISO any more: booted through Ventoy, NixOS's stage 1 could
# not find its own squashfs ("full erroring" at start-up, the stock minimal ISO
# too — nixpkgs#245101). An installed system has no ISO and no Ventoy in the
# chain; it boots like any internal disk.
#
# Why not disko: `disko-install` forces boot.loader.grub.devices to the raw
# device (a BIOS install on a stick that has no BIOS boot partition), and a
# refresh must reformat partitions 1 and 2 while KEEPING 3 — disko's format
# step is all or nothing. `apollo-stick` does the partitioning itself.
stick:
{ lib, pkgs, ... }:
let
  part = label: "/dev/disk/by-partlabel/${label}";
in {
  # ── Wiped at every boot ─────────────────────────────────────────────────────
  #
  # Everything but /nix lives in RAM: home, /etc, /var, the logs, the tailnet
  # node, every login. A reboot is a clean stick. Nothing is written to the
  # drive while it runs except the Nix store (software fetched with `nix shell`
  # stays cached until the next `apollo-stick` refresh reformats it) and
  # whatever you save on purpose under /stick.
  fileSystems."/" = {
    device = "none";
    fsType = "tmpfs";
    # A ceiling, not a reservation: tmpfs only uses what is written. Captures
    # and reports go to /stick, so RAM only holds the session itself.
    options = [ "defaults" "size=50%" "mode=755" ];
  };

  fileSystems."/nix" = {
    device = part stick.system.label;
    fsType = "ext4";
    options = [ "noatime" ];
    neededForBoot = true;
  };

  fileSystems."/boot" = {
    device = part stick.efi.label;
    fsType = "vfat";
    options = [ "fmask=0077" "dmask=0077" "nofail" ];
  };

  # The drive part. exFAT so Windows and macOS see it as a normal USB drive;
  # exFAT has no owners, so the whole of it is given to rock (uid pinned to
  # 1000 in system.nix). nofail: a stick written without it still boots.
  fileSystems.${stick.mount} = {
    device = part stick.data.label;
    fsType = "exfat";
    options = [
      "nofail"
      "x-systemd.device-timeout=10s"
      "uid=1000"
      "gid=100"
      "fmask=0077"
      "dmask=0077"
    ];
  };

  # Low-RAM PCs: the root is RAM, so give it compressed swap rather than
  # an OOM kill halfway through a capture.
  zramSwap.enable = true;

  # Declarative users only: /etc/passwd is rebuilt each boot anyway, and with
  # mutable users a tmpfs root would re-run the uid allocator every time.
  users.mutableUsers = false;

  # ── Boot on any UEFI PC ─────────────────────────────────────────────────────
  #
  # systemd-boot, installed to the fallback path EFI/BOOT/BOOTX64.EFI as well
  # as its own: firmware boots that from its one-time boot menu (F8/F11/F12)
  # with no entry in the PC's NVRAM. canTouchEfiVariables off, so writing the
  # stick from Sisyphus never adds a boot entry to Sisyphus either.
  boot.loader.systemd-boot = {
    enable = true;
    configurationLimit = 2;
    # A RAM test as a boot entry: half of "the PC won't boot" is bad memory.
    memtest86.enable = true;
  };
  boot.loader.grub.enable = false;
  boot.loader.efi.canTouchEfiVariables = false;
  boot.loader.timeout = 5;

  # A second entry for a PC whose GPU won't draw the desktop: the console only
  # (apollo.console — system.nix's login skips niri), on the firmware's own
  # framebuffer (nomodeset). systemd-boot lists it as "console".
  specialisation.console.configuration = {
    boot.kernelParams = [ "nomodeset" "apollo.console" ];
  };

  # USB in the initrd, whatever the controller, and enough storage drivers to
  # see the disks of the PC it's plugged into. The systemd initrd waits for a
  # slow stick to enumerate instead of giving up after a fixed few seconds.
  boot.initrd.systemd.enable = true;
  boot.initrd.availableKernelModules = [
    "xhci_pci" "ehci_pci" "ohci_pci" "uhci_hcd"
    "usb_storage" "uas" "sd_mod"
    "nvme" "ahci" "sdhci_pci" "mmc_block"
  ];
  hardware.enableAllHardware = true;
  hardware.enableRedistributableFirmware = true;

  # The disks of whatever it's rescuing. No ZFS: none of ours use it, and it
  # pins the kernel to what its module supports.
  boot.supportedFilesystems = [ "btrfs" "xfs" "ntfs" "exfat" "vfat" "f2fs" ];

  # What the drive part is, for anyone reading /etc on the stick.
  environment.etc."apollo/stick.json".text = builtins.toJSON stick;

  # The rescue + network toolkit's filesystem tools (the rest is in system.nix).
  environment.systemPackages = with pkgs; [
    gptfdisk dosfstools e2fsprogs exfatprogs ntfs3g btrfs-progs xfsprogs
    f2fs-tools cryptsetup lvm2 mdadm
  ];
}
