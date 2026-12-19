# ---------------------------------------------------------------------------
# AegisOS — bare-metal dual-boot workstation.
#
# Designed to live on a DEDICATED NVMe drive next to a Windows installation
# on a different physical drive. systemd-boot is installed to the ESP of the
# AegisOS drive only; the Windows EFI partition is never written to.
# systemd-boot auto-discovers "Windows Boot Manager" on other ESPs, so the
# boot menu offers both operating systems without touching Windows files.
# ---------------------------------------------------------------------------
{ config, lib, pkgs, ... }:

{
  imports = [
    ./hardware-configuration.nix
  ];

  # ---- AegisOS tuning knobs (defined in modules/system/options.nix) --------
  aegis = {
    user.name = "aegis";
    gpu.driver = "amd"; # "nvidia" | "intel" — pick your card
    security = {
      profile = "strict";
      hardenedKernel = false; # true = custom kconfig-hardened kernel (long compile)
      vpn = {
        enable = false; # flip to true after dropping your wg0.conf in /persist/secrets
        interface = "wg0";
        configFile = null; # e.g. /persist/secrets/wg0.conf
        allowLAN = true;
      };
      torWorkspace = false;
      usbGuard = {
        enable = true;
        blockWhenLocked = true;
      };
    };
    storage = {
      impermanence = false; # flip to true for ephemeral root (see README §6)
      luksDevice = "/dev/disk/by-partlabel/AEGIS_LUKS";
      snapshots = true;
    };
    desktop = {
      enable = true;
      autologin = false;
    };
  };

  # Event-driven Plymouth splash + preflight gate; the installed host also
  # gates handoff on its declared LUKS device mapping.
  eleutheria.boot.splash.enable = true;
  eleutheria.boot.preflight = {
    enable = true;
    checks.encryption = true;
  };

  # ---- Boot chain: Lanzaboote (Secure Boot) wrapping systemd-boot ---------
  boot.loader = {
    efi = {
      canTouchEfiVariables = true;
      # ESP lives on the AegisOS drive, NOT the Windows drive.
      efiSysMountPoint = "/boot";
    };
    # Lanzaboote takes over systemd-boot: it signs unified kernel images.
    systemd-boot = {
      enable = lib.mkForce false;
      configurationLimit = 8;
    };
    timeout = 5;
  };

  boot.lanzaboote = {
    enable = true;
    pkiBundle = "/var/lib/sbctl"; # created by `sudo sbctl create-keys`
    # Enrolling your own keys keeps the dual-boot chain tamper-evident:
    # an offline attacker cannot swap the UKI without breaking the signature.
  };

  # systemd stage-1 initrd is the 26.05 default; declare it explicitly.
  boot.initrd.systemd.enable = true;

  # ---- Host identity -------------------------------------------------------
  networking.hostName = "aegis-desktop";

  # ---- Locale / time -------------------------------------------------------
  time.timeZone = "America/New_York";
  i18n.defaultLocale = "en_US.UTF-8";
  console.keyMap = "us";

  # ---- Nix / nixpkgs behaviour --------------------------------------------
  nix = {
    settings = {
      experimental-features = [ "nix-command" "flakes" ];
      auto-optimise-store = true;
      # Restrict which users may ask the daemon to build — small OpSec win.
      allowed-users = [ "@wheel" ];
      trusted-users = [ "root" "@wheel" ];
      substituters = [
        "https://cache.nixos.org"
        "https://nix-community.cachix.org"
      ];
      trusted-public-keys = [
        "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
        "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
      ];
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 14d";
    };
  };
  nixpkgs.config.allowUnfree = true; # needed for the NVIDIA stack if selected

  # ---- Primary user --------------------------------------------------------
  users.mutableUsers = true;
  users.users.${config.aegis.user.name} = {
    isNormalUser = true;
    description = config.aegis.user.fullName;
    extraGroups = [
      "wheel" # sudo
      "networkmanager"
      "video"
      "audio"
      "input" # waybar/satty input capture
      "render"
      "usbguard" # allowed to query USBGuard IPC
    ];
    # Initial login password — change immediately with `passwd`.
    # (mutableUsers = true means the changed password persists.)
    initialPassword = "aegis-change-me";
    shell = pkgs.zsh;
  };
  programs.zsh.enable = true;

  # ---- Baseline services ---------------------------------------------------
  services = {
    openssh = {
      enable = false; # opt-in; if enabled it is key-only
      settings = {
        PasswordAuthentication = false;
        KbdInteractiveAuthentication = false;
        PermitRootLogin = "no";
      };
    };
    fstrim.enable = true; # NVMe health
    fwupd.enable = true; # signed UEFI capsule firmware updates
    thermald.enable = true;
    power-profiles-daemon.enable = true;
    printing.enable = false; # attack surface: off until needed
    avahi.enable = false; # mDNS off on a hardened workstation
  };

  security.sudo.extraConfig = ''
    Defaults timestamp_timeout=5
    Defaults passwd_timeout=1
  '';

  system.stateVersion = "26.05";
}
