# Apollo's hardware: whatever it is plugged into.
# (A plain NixOS module: import-tree skips paths containing "/_".)
{ lib, modulesPath, ... }: {
  imports = [
    (modulesPath + "/installer/scan/detected.nix")
    (modulesPath + "/installer/scan/not-detected.nix")
    # The rescue toolkit NixOS's own installer carries: testdisk, ddrescue,
    # smartctl, nvme, cryptsetup, efibootmgr, and every common filesystem.
    (modulesPath + "/profiles/base.nix")
  ];

  nixpkgs.hostPlatform = "x86_64-linux";

  # Every disk controller in the initrd, and all the firmware.
  hardware.enableAllHardware = true;
  boot.initrd.availableKernelModules = [ "usb_storage" "uas" "sd_mod" "vmd" ];
  hardware.cpu.amd.updateMicrocode = true;
  hardware.cpu.intel.updateMicrocode = true;

  # base.nix turns ZFS on, which ties the kernel to whatever ZFS supports.
  # Nothing here uses it.
  boot.supportedFilesystems.zfs = lib.mkForce false;
  boot.supportedFilesystems.exfat = true;

  # ── Keep nouveau away from the console ──────────────────────────────────────
  #
  # On an Ampere card (tested: RTX 3070 / GA104) nouveau loads its GSP firmware,
  # deactivates the VGA console, then reports
  #   [drm] Cannot find any crtc or sizes
  # and owns fb0 with no working output. The machine boots fine and is reachable
  # over SSH the whole time, but the screens go black about ten seconds in.
  # Measured on her machine from the kernel log:
  #   [ 0.52] Initialized simpledrm ... fb0: simpledrmdrmfb   <- console OK
  #   [ 7.52] nouveau: vgaarb: deactivate vga console
  #   [ 9.15] nouveau: [drm] Cannot find any crtc or sizes
  #   [10.10] fbcon: nouveaudrmfb (fb0) is primary device     <- console dies
  #
  # So the EFI framebuffer (simpledrm) stays in charge, which works on any UEFI
  # machine. An NVIDIA machine therefore gets the text console, not the desktop
  # (`apollo-gpu` in ./system.nix). Her INSTALLED system is unaffected: it uses
  # the proprietary driver.
  boot.blacklistedKernelModules = [ "nouveau" ];
  boot.kernelParams = [ "nouveau.modeset=0" ];

  # The stick boots machines it has never met, so it never writes to their
  # firmware: systemd-boot also installs itself at the path every UEFI looks for
  # on a removable drive (EFI/BOOT/BOOTX64.EFI). Not GRUB: Sisyphus's module
  # runs os-prober, which would put each visited machine's systems in this menu.
  boot.loader = {
    timeout = 3;
    efi.canTouchEfiVariables = false;
    systemd-boot = {
      enable = true;
      configurationLimit = 3; # apollo-tidy keeps the same three
    };
  };
}
