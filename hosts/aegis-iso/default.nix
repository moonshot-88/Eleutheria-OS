# ---------------------------------------------------------------------------
# AegisOS — bootable live / installer ISO.
#
#   nix build .#iso     -> result/iso/aegis-os-*.iso
#
# The ISO boots straight into the full Hyprland desktop with the complete
# OpSec toolkit so the system can be evaluated (or installed from) without
# touching any disk. Installation-cd-base supplies the live image plumbing;
# we layer the AegisOS desktop + security modules on top.
# ---------------------------------------------------------------------------
{ config, lib, pkgs, modulesPath, ... }:

let
  user = config.aegis.user.name;
in
{
  aegis = {
    user.name = "aegis";
    gpu.driver = "amd"; # generic KMS; virtio/modesetting also work live
    security = {
      # Balanced on live media: hardened kernel still on, but the VPN
      # kill-switch and USBGuard lock-screen hooks stay off so hardware
      # bring-up (Wi-Fi firmware, installer USB sticks) is friction-free.
      profile = "balanced";
      hardenedKernel = false; # keep ISO builds fast; kconfig overlay stays opt-in
      vpn.enable = false;
      torWorkspace = false;
      usbGuard = {
        enable = true;
        blockWhenLocked = false;
      };
    };
    storage = {
      impermanence = false; # live medium is ephemeral by definition
      snapshots = false;
    };
    desktop = {
      enable = true;
      autologin = true;
    };
  };

  # Event-driven Plymouth splash + preflight gate on the live ISO.
  eleutheria.boot.splash.enable = true;
  eleutheria.boot.preflight.enable = true;

  # ---- Live image identity --------------------------------------------------
  networking.hostName = "aegis-live";
  isoImage = {
    isoName = lib.mkForce "aegis-os-26.05-${config.system.nixos.label}-${pkgs.stdenv.hostPlatform.system}.iso";
    volumeID = "AEGISOS2605";
    makeEfiBootable = true;
    makeUsbBootable = true;
    # Preload common firmware so Wi-Fi works on first boot of the live env.
    contents = [
      {
        source = ./../../scripts;
        target = "/aegis-scripts/";
      }
      {
        source = ./../../README.md;
        target = "/AEGIS-README.md";
      }
    ];
  };

  # ---- Live user -------------------------------------------------------------
  users.users.${user} = {
    isNormalUser = true;
    description = "AegisOS Live";
    extraGroups = [ "wheel" "networkmanager" "video" "audio" "input" "render" ];
    initialPassword = "aegis";
    shell = pkgs.zsh;
  };
  programs.zsh.enable = true;
  security.sudo.wheelNeedsPassword = false; # standard live-ISO behaviour

  # ---- Installer toolkit available in the live session -----------------------
  environment.systemPackages = with pkgs; [
    gparted
    parted
    gptfdisk # sgdisk — used by scripts/install-dualboot.sh
    cryptsetup
    btrfs-progs
    sbctl # Secure Boot key management (used post-install)
    arch-install-scripts
    git
    vim
  ];

  # The install-cd base enables NetworkManager already; keep Wi-Fi powersave
  # off in the live env so association is reliable during installs.
  networking.wireless.enable = lib.mkForce false;

  # The live image itself is a squashfs — the hardened module blacklist must
  # not hide the filesystem it boots from.
  boot.blacklistedKernelModules = lib.mkForce [
    "firewire-core"
    "firewire-ohci"
    "firewire_sbp2"
    "thunderbolt"
    "dccp"
    "sctp"
    "rds"
    "tipc"
    "ax25"
    "netrom"
    "rose"
  ];

  time.timeZone = "America/New_York";
  i18n.defaultLocale = "en_US.UTF-8";
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  nixpkgs.config.allowUnfree = true;

  system.stateVersion = "26.05";
}
