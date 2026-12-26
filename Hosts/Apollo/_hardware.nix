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

  # ── Any graphics card: AMD, Intel or NVIDIA ─────────────────────────────────
  #
  # AMD and Intel drivers are in the kernel. NVIDIA needs its own, which is on the
  # stick too and is loaded only when there is an NVIDIA card in the machine: the
  # same driver as Elektra's (Modules/Core/nvidia.nix), but not that module, whose
  # environment variables send every program to NVIDIA and would break the desktop
  # on AMD. Nothing here needs them: Mesa and NVIDIA's libraries sit side by side
  # and each program takes the one that fits the card.
  #
  # ⚠ `open` covers the RTX 20 / GTX 16 series and newer, the only ones this driver
  # still supports. An older card gets the text console.
  #
  # ⛔ Not nouveau. On an Ampere card (tested: her RTX 3070 / GA104) it takes the
  # console over and then finds no output, so the screens go black ten seconds in
  # while the machine runs on. hardware.nvidia blacklists it; that has to stay.
  services.xserver.videoDrivers = [ "nvidia" ]; # what turns hardware.nvidia on; there is no X here
  hardware.nvidia = {
    open = true;
    modesetting.enable = true;
    nvidiaSettings = false;
  };
  # NixOS loads nvidia-drm, the part that drives the screen, only when X is on.
  # Here the card asks for it.
  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="pci", ATTR{vendor}=="0x10de", ATTR{class}=="0x03*", RUN{builtin}+="kmod load nvidia_drm"
  '';

  # A second line in the boot menu that loads no graphics driver at all, for a
  # card that shows nothing with its own: the firmware's picture stays, and with
  # it the text console, which is what any UEFI machine can do.
  specialisation.text-only.configuration.boot.kernelParams = [
    "nomodeset"
    "module_blacklist=nvidia,nvidia_modeset,nvidia_drm,nvidia_uvm"
  ];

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
