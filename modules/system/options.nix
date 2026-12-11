# AegisOS — central option tree.
# Every tunable the user is expected to touch lives here so that hosts stay
# small and every module reads from one declarative source of truth.
{ lib, ... }:

let
  inherit (lib) mkOption mkEnableOption types;
in
{
  options.aegis = {
    # ------------------------------------------------------------------
    # Identity of the primary (human) user.
    # ------------------------------------------------------------------
    user = {
      name = mkOption {
        type = types.str;
        default = "aegis";
        description = "Primary login user created on every AegisOS target.";
      };
      fullName = mkOption {
        type = types.str;
        default = "Aegis Operator";
        description = "GECOS / display name of the primary user.";
      };
    };

    # ------------------------------------------------------------------
    # GPU selection. One driver stack is enabled per host.
    # ------------------------------------------------------------------
    gpu.driver = mkOption {
      type = types.enum [ "amd" "nvidia" "intel" "virtio" ];
      default = "amd";
      description = ''
        GPU driver stack for this host:
          amd    — open-source amdgpu stack (recommended for Wayland)
          nvidia — proprietary NVIDIA driver with Wayland env vars
          intel  — open-source i915 stack
          virtio — QEMU/KVM virtual GPU (aegis-vm target)
      '';
    };

    # ------------------------------------------------------------------
    # OpSec posture. Levels cascade: each level includes the previous one.
    #   balanced — hardening that never breaks normal desktop use
    #   strict   — hardened kernel, lockdown=integrity, USBGuard lockout
    #   paranoid — lockdown=confidentiality, Tor workspace, killswitch on
    # ------------------------------------------------------------------
    security.profile = mkOption {
      type = types.enum [ "balanced" "strict" "paranoid" ];
      default = "strict";
      description = "Global OpSec strictness level consumed by modules/security/*.";
    };

    security.hardenedKernel = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Compile the stock kernel with a structuredExtraConfig hardening
        overlay (SLAB_FREELIST_HARDENED, RANDOM_KMALLOC_CACHES,
        STATIC_USERMODEHELPER, …). Upstream removed linuxPackages_hardened
        before 26.05, so kconfig hardening is the surviving route. Cost:
        a full kernel compile (~1–2 h) whenever the kernel changes.
        The sysctl/boot-param/AppArmor layers apply regardless.
      '';
    };

    security.vpn = {
      enable = mkEnableOption "declarative WireGuard VPN with nftables kill-switch";
      interface = mkOption {
        type = types.str;
        default = "wg0";
        description = "WireGuard interface name used by the kill-switch rules.";
      };
      configFile = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = ''
          Path to the wg-quick style .conf for the tunnel. Store it in
          /persist/secrets so it survives impermanence. When null the
          kill-switch skeleton is installed but no tunnel is brought up.
        '';
      };
      allowLAN = mkOption {
        type = types.bool;
        default = true;
        description = "Allow RFC1918 LAN traffic outside the tunnel (printers, SMB).";
      };
    };

    security.torWorkspace = mkEnableOption
      "optional Tails-style Tor transparent-proxy launcher";

    security.usbGuard = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Run USBGuard to block BadUSB / rogue HID devices.";
      };
      blockWhenLocked = mkOption {
        type = types.bool;
        default = true;
        description = "Automatically block newly inserted USB devices while the screen is locked.";
      };
    };

    # ------------------------------------------------------------------
    # Storage posture.
    # ------------------------------------------------------------------
    storage = {
      impermanence = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Ephemeral root: mount / as tmpfs and bind-mount whitelisted
          paths from the @persist Btrfs subvolume. Requires the
          impermanence flake input. Nothing survives reboot unless it is
          declared in the persistence list in modules/system/storage.nix.
        '';
      };
      luksDevice = mkOption {
        type = types.str;
        default = "/dev/disk/by-partlabel/AEGIS_LUKS";
        description = "Block device that holds the LUKS2 container for root.";
      };
      snapshots = mkOption {
        type = types.bool;
        default = true;
        description = "Enable snapper automatic snapshots on the root subvolume.";
      };
    };

    # ------------------------------------------------------------------
    # Desktop posture.
    # ------------------------------------------------------------------
    desktop = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Build the Hyprland macOS/Win10 hybrid shell. Disable for headless.";
      };
      autologin = mkOption {
        type = types.bool;
        default = false;
        description = "Skip greetd and autologin straight into Hyprland (used by live ISO).";
      };
    };

    # ------------------------------------------------------------------
    # Anti-tracking / privacy leak eradication (Phase 2).
    # ------------------------------------------------------------------
    privacy = {
      ephemeralMachineId = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Regenerate /etc/machine-id (and the D-Bus copy) from randomness
          on every boot so the OS cannot be fingerprinted across sessions.
        '';
      };
      randomizeHostname = mkOption {
        type = types.bool;
        default = false;
        description = ''
          Boot with a fresh random hostname (aegis-XXXXXXXX). Off by
          default: some LANs key DHCP reservations to hostnames. DHCP
          hostname disclosure is a separate, documented leak channel.
        '';
      };
      macRandomization = mkOption {
        type = types.bool;
        default = true;
        description = "Randomized MAC addresses for Wi-Fi and Ethernet via NetworkManager.";
      };
      dnsSinkhole = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Feed dnscrypt-proxy a curated telemetry/tracker/analytics
          blocklist (blocked_names). DNS for these domains dies at the
          resolver — every app on the system is covered.
        '';
      };
      dnsEgressLock = mkOption {
        type = types.bool;
        default = true;
        description = ''
          nftables egress rule: drop UDP/TCP 53 and 853 leaving the
          machine except via the loopback dnscrypt-proxy. Apps that
          hard-code 8.8.8.8 or DoH endpoints simply get nothing.
        '';
      };
      metadataWatcher = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Watch ~/Downloads and ~/Pictures/Screenshots and strip EXIF/GPS/
          device metadata from new files automatically (mat2 --inplace).
        '';
      };
      auditTimer = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Nightly aegis-audit background scan; writes
          ~/.local/share/aegis/last-audit.json and warns on regressions.
        '';
      };
    };

    # ------------------------------------------------------------------
    # Per-app network isolation & compartments (Phase 2).
    # ------------------------------------------------------------------
    compartments = {
      opensnitch = mkOption {
        type = types.bool;
        default = true;
        description = ''
          OpenSnitch application egress firewall (eBPF process tracking,
          nftables backend). First unknown outbound connection per process
          raises a GUI prompt; seed rules cover the OS core.
        '';
      };
      netns = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Network-namespace egress profiles:
            clearnet-direct — raw clearnet (bypasses the VPN kill-switch)
            vpn-strict      — traffic can ONLY leave via wg0
            tor-anon        — all TCP/DNS transparently proxied into Tor
          Enabled implies net.ipv4.ip_forward=1 with a default-drop
          forward chain limited to the compartment veths.
        '';
      };
      enable = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Declarative bubblewrap compartments (work, browsing, untrusted,
          tor) with launcher wrappers aegis-run-<name>.
        '';
      };
    };

    # ------------------------------------------------------------------
    # Zero-bloat performance layer (Phase 2).
    # ------------------------------------------------------------------
    performance = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Latency/RAM tuning: sched-ext, ananicy, oomd, sysctl, daemon diet.";
      };
      scheduler = mkOption {
        type = types.enum [ "scx_lavd" "scx_bpfland" "none" ];
        default = "scx_lavd";
        description = ''
          sched-ext CPU scheduler:
            scx_lavd    — latency-aware, best for desktop/gaming (default)
            scx_bpfland — throughput-leaning, good on mixed workloads
            none        — stock EEVDF
        '';
      };
      ananicy = mkOption {
        type = types.bool;
        default = true;
        description = "ananicy-cpp with the CachyOS ruleset (nice/ionice/sched autoclassify).";
      };
      zeroBloat = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Assert off: avahi, cups, ModemManager, tinysparql/localsearch
          indexers, locate. Cap journald RAM/disk. Target idle RAM < ~850 MB.
        '';
      };
    };

    # ------------------------------------------------------------------
    # Sandboxed Windows app layer (Phase 2).
    # ------------------------------------------------------------------
    compat = {
      windowsApps = mkOption {
        type = types.bool;
        default = true;
        description = ''
          Wine-Staging + Proton-GE + DXVK + VKD3D-Proton + Bottles,
          launched through Gamescope inside bubblewrap: Windows software
          gets GPU acceleration without seeing the Linux session.
        '';
      };
    };

    # ------------------------------------------------------------------
    # Liberation experience: media, lyrics, canvas, Spotlight and recovery.
    # ------------------------------------------------------------------
    experience = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Install the glass experience backend, browser and terminal suite.";
      };
      videoWallpapers = mkOption {
        type = types.bool;
        default = true;
        description = "Install mpvpaper for local silent looping video wallpapers.";
      };
    };

    # ------------------------------------------------------------------
    # Layout-agnostic shell: relocatable zones/widgets fed by aegisd.
    # ------------------------------------------------------------------
    shell = {
      enable = mkOption {
        type = types.bool;
        default = true;
        description = "Install and autostart the shell that renders shell-layout.json.";
      };
      backend = mkOption {
        type = types.enum [ "quickshell" "waybar" ];
        default = "quickshell";
        description = ''
          Which renderer draws the layout:
            quickshell — modular QML zones wired to aegisd (Phase 2)
            waybar     — the Phase 1 Waybar + nwg-dock-hyprland stack
        '';
      };
      layout = mkOption {
        type = types.attrs;
        default = builtins.fromJSON
          (builtins.readFile ../../dotfiles/aegis/shell-layout.json);
        description = ''
          Full shell layout document (zones, widgets, theme tokens).
          Defaults to dotfiles/aegis/shell-layout.json. Setting this
          option REPLACES the whole document; prefer layoutOverride for
          surgical changes.
        '';
      };
      layoutOverride = mkOption {
        type = types.attrs;
        default = { };
        description = ''
          Deep-merged (lib.recursiveUpdate) on top of `layout`. To move
          the clock into the dock:
            aegis.shell.layoutOverride.zones.topBar.widgets = [ ... ];
        '';
      };
      autostart = mkOption {
        type = types.bool;
        default = true;
        description = "systemd user service that starts the shell with the graphical session.";
      };
    };
  };
}
