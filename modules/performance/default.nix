# ---------------------------------------------------------------------------
# AegisOS — zero-bloat performance layer (Phase 2).
#
#   • sched-ext scheduler (services.scx: scx_lavd | scx_bpfland | none)
#   • ananicy-cpp with the CachyOS ruleset
#   • systemd-oomd with user-slice pressure killing
#   • vm.* sysctl tuning for a zstd-ZRAM desktop
#   • daemon diet: avahi/cups/ModemManager/indexers off, journald capped
# ---------------------------------------------------------------------------
{ config, lib, pkgs, ... }:

let
  cfg = config.aegis.performance;
in
lib.mkIf cfg.enable (lib.mkMerge [

  # ---- CPU scheduler -------------------------------------------------------
  (lib.mkIf (cfg.scheduler != "none") {
    services.scx = {
      enable = true;
      scheduler = cfg.scheduler;
      package = pkgs.scx.full;
    };
  })

  # ---- ananicy auto-nicing ---------------------------------------------------
  (lib.mkIf cfg.ananicy {
    services.ananicy = {
      enable = true;
      package = pkgs.ananicy-cpp;
      rulesProvider = pkgs.ananicy-rules-cachyos;
    };
  })

  # ---- OOM handling -----------------------------------------------------------
  {
    systemd.oomd = {
      enable = true;
      enableUserSlices = true;
      enableSystemSlice = true;
    };
  }

  # ---- VM tuning for a zram-first desktop --------------------------------------
  {
    boot.kernel.sysctl = {
      # With fast zstd zram, aggressive swap-out keeps the working set lean.
      "vm.swappiness" = 180;
      # zram has no seek penalty; read one page per fault, not a cluster.
      "vm.page-cluster" = 0;
      # Keep dentries/inodes cached: snappier file browsing and app launch.
      "vm.vfs_cache_pressure" = 50;
      # Bound dirty writeback so NVMe bursts never stall the compositor.
      "vm.dirty_ratio" = 10;
      "vm.dirty_background_ratio" = 5;
    };
  }

  # ---- Daemon diet --------------------------------------------------------------
  (lib.mkIf cfg.zeroBloat {
    services.avahi.enable = false;
    services.printing.enable = false;
    networking.modemmanager.enable = false;
    # GNOME metadata indexers (tracker successors) — pure idle RAM/CPU burn.
    services.gnome.tinysparql.enable = false;
    services.gnome.localsearch.enable = false;
    services.locate.enable = false;

    services.journald = {
      extraConfig = ''
        SystemMaxUse=128M
        SystemKeepFree=1G
        RuntimeMaxUse=64M
        MaxRetentionSec=1week
        Compress=yes
      '';
    };
  })
])
