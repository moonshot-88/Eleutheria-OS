# ---------------------------------------------------------------------------
# AegisOS — QEMU/KVM test target.
#
# Build + boot with:  ./scripts/run-vm.sh        (from the repo, on NixOS)
# or:                 nix run .#vm
# Graphics: VirtIO-GPU with 3D acceleration; SPICE gives clipboard sharing.
# No LUKS, no Secure Boot, autologin enabled — this is a throwaway testbed.
# ---------------------------------------------------------------------------
{ config, lib, pkgs, modulesPath, ... }:

{
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
  ];

  aegis = {
    user.name = "aegis";
    gpu.driver = "virtio";
    security = {
      # Exercise the full hardening stack in the VM too, minus hardware-only
      # pieces (hardened kernel works fine in KVM; USBGuard gets no devices).
      profile = "strict";
      hardenedKernel = false; # no custom kernel compile in the throwaway VM
      vpn.enable = false;
      torWorkspace = false;
      usbGuard.enable = true;
    };
    storage = {
      impermanence = false;
      snapshots = false; # no Btrfs layout in the throwaway VM disk
    };
    desktop = {
      enable = true;
      autologin = true; # straight into Hyprland on boot
    };
  };

  # Event-driven Plymouth splash + preflight gate (host-level opt-in).
  eleutheria.boot.splash.enable = true;
  eleutheria.boot.preflight.enable = true;

  # ---- Boot (plain systemd-boot inside the VM, no Secure Boot) -------------
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.initrd.systemd.enable = true;

  # The nixos `vm` build target provides these fileSystems automatically
  # via virtualisation.vmVariant — but declare a sane default so a raw
  # nixos-rebuild also works.
  fileSystems."/" = lib.mkDefault {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
  };
  fileSystems."/boot" = lib.mkDefault {
    device = "/dev/disk/by-label/ESP";
    fsType = "vfat";
  };

  # ---- VirtIO / SPICE integration ------------------------------------------
  services.qemuGuest.enable = true;
  services.spice-vdagentd.enable = true; # clipboard + display resize
  hardware.graphics.enable = true;

  # ---- VM conveniences -----------------------------------------------------
  networking.hostName = "aegis-vm";
  time.timeZone = "America/New_York";
  i18n.defaultLocale = "en_US.UTF-8";

  virtualisation.vmVariant = {
    virtualisation = {
      memorySize = 8192;
      cores = 4;
      qemu.options = [
        "-device virtio-vga-gl"
        "-display gtk,gl=on"
        "-audio pa,model=hda"
      ];
    };
  };

  users.mutableUsers = true;
  users.users.${config.aegis.user.name} = {
    isNormalUser = true;
    description = config.aegis.user.fullName;
    extraGroups = [ "wheel" "networkmanager" "video" "audio" "input" "render" ];
    initialPassword = "aegis";
    shell = pkgs.zsh;
  };
  programs.zsh.enable = true;
  security.sudo.wheelNeedsPassword = false; # throwaway testbed only

  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  nixpkgs.config.allowUnfree = true;

  system.stateVersion = "26.05";
}
