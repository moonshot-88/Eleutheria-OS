# ---------------------------------------------------------------------------
# AegisOS — hardware & storage map for the dual-boot workstation.
#
# This file plays the role of the generated `hardware-configuration.nix`,
# but every device is referenced by GPT PARTLABEL (not /dev/sdX or UUID) so
# the layout survives re-enumeration and cannot accidentally point at the
# Windows drive. The installer script (scripts/install-dualboot.sh) creates
# partitions with exactly these labels:
#
#   /dev/nvmeXn1p1  label "AEGIS_ESP"   -> /boot      (FAT32, 1 GiB)
#   /dev/nvmeXn1p2  label "AEGIS_LUKS"  -> LUKS2 container
#        └─ /dev/mapper/cryptroot       -> Btrfs with subvolumes:
#             @        -> /
#             @home    -> /home
#             @nix     -> /nix          (noatime)
#             @persist -> /persist      (impermanence target + secrets)
#             @log     -> /var/log
#
# If you regenerate with `nixos-generate-config`, merge its detected
# kernel modules below but KEEP these partlabel-based mounts.
# ---------------------------------------------------------------------------
{ config, lib, pkgs, modulesPath, ... }:

{
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  # ---- CPU microcode (enable the one matching your CPU; both is harmless) --
  hardware.cpu.amd.updateMicrocode =
    lib.mkDefault (config.hardware.enableRedistributableFirmware);
  hardware.cpu.intel.updateMicrocode =
    lib.mkDefault (config.hardware.enableRedistributableFirmware);

  hardware.enableRedistributableFirmware = true;
  hardware.bluetooth = {
    enable = true;
    powerOnBoot = false; # radio stays off until explicitly enabled
  };

  # ---- GPU stack selection (driven by aegis.gpu.driver) --------------------
  hardware.graphics = {
    enable = true;
    enable32Bit = true;
  };

  services.xserver.videoDrivers = lib.mkDefault (
    if config.aegis.gpu.driver == "nvidia" then
      [ "nvidia" ]
    else if config.aegis.gpu.driver == "amd" then
      [ "amdgpu" ]
    else
      [ "modesetting" ]
  );

  hardware.nvidia = lib.mkIf (config.aegis.gpu.driver == "nvidia") {
    modesetting.enable = true; # required for Wayland
    powerManagement.enable = true;
    open = true; # open kernel modules (Turing+)
    nvidiaSettings = false; # skip the X11 control panel
    package = config.boot.kernelPackages.nvidiaPackages.stable;
  };

  # ---- LUKS2 full-disk encryption (systemd initrd unlock) ------------------
  boot.initrd.luks.devices.cryptroot = {
    device = config.aegis.storage.luksDevice;
    preLVM = true;
    allowDiscards = true; # TRIM through LUKS on NVMe
    # TPM2 / FIDO2 auto-unlock can be enrolled later with systemd-cryptenroll;
    # password unlock always remains as fallback.
    crypttabExtraOpts = [ "tpm2-device=auto" "fido2-device=auto" ];
  };

  # ---- Btrfs subvolume layout ----------------------------------------------
  fileSystems."/" = {
    device = "/dev/mapper/cryptroot";
    fsType = "btrfs";
    options = [ "subvol=@" "compress=zstd:3" "noatime" ];
  };

  fileSystems."/home" = {
    device = "/dev/mapper/cryptroot";
    fsType = "btrfs";
    options = [ "subvol=@home" "compress=zstd:3" "noatime" ];
  };

  fileSystems."/nix" = {
    device = "/dev/mapper/cryptroot";
    fsType = "btrfs";
    options = [ "subvol=@nix" "compress=zstd:3" "noatime" ];
  };

  fileSystems."/persist" = {
    device = "/dev/mapper/cryptroot";
    fsType = "btrfs";
    options = [ "subvol=@persist" "compress=zstd:3" "noatime" ];
    neededForBoot = true; # impermanence + host keys live here
  };

  fileSystems."/var/log" = {
    device = "/dev/mapper/cryptroot";
    fsType = "btrfs";
    options = [ "subvol=@log" "compress=zstd:3" "noatime" ];
    neededForBoot = true;
  };

  # ESP of the AEGISOS drive ONLY. The Windows ESP on the other drive is
  # never referenced anywhere in this configuration.
  fileSystems."/boot" = {
    device = "/dev/disk/by-partlabel/AEGIS_ESP";
    fsType = "vfat";
    options = [ "fmask=0077" "dmask=0077" "noatime" ];
  };

  # No disk swap — ZRAM is configured in modules/system/storage.nix.
  swapDevices = [ ];

  # ---- Kernel modules typical for a modern NVMe workstation ----------------
  boot.initrd.availableKernelModules = [
    "nvme"
    "xhci_pci"
    "ahci"
    "usb_storage"
    "usbhid"
    "sd_mod"
    "amdgpu"
  ];
  boot.initrd.kernelModules = [ "dm-snapshot" ];
  boot.kernelModules = [ "kvm-amd" "kvm-intel" ]; # only the matching one loads

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
}
