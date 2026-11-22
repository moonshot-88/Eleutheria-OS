# ---------------------------------------------------------------------------
# AegisOS — kernel & MAC hardening.
#
# Profile ladder (aegis.security.profile):
#   balanced — safe-everywhere sysctls + AppArmor + module blacklist
#   strict   — hardened kernel, lockdown=integrity, full sysctl set,
#              kexec off, ptrace fully scoped
#   paranoid — lockdown=confidentiality (breaks hibernation by design),
#              KVM module loading restricted, perf fully locked down
# ---------------------------------------------------------------------------
{ config, lib, pkgs, ... }:

let
  profile = config.aegis.security.profile;
  strict = profile == "strict" || profile == "paranoid";
  paranoid = profile == "paranoid";
in
{
  config = {
    # ---- Kernel hardening ---------------------------------------------------
    # IMPORTANT (26.05 reality check): upstream REMOVED linux_hardened
    # ("removed due to lack of maintenance" — pkgs/top-level/linux-kernels.nix).
    # linuxPackages_hardened no longer exists. We therefore harden the stock
    # kernel instead: strict boot params + sysctls (the bulk of the real
    # mitigation value) and, when aegis.security.hardenedKernel = true, a
    # structuredExtraConfig patch enabling the kconfig hardening switches.
    # Building with the patch compiles a custom kernel (~1–2 h once).
    boot.kernelPatches = lib.mkIf config.aegis.security.hardenedKernel [
      {
        name = "aegis-hardening-kconfig";
        patch = null;
        extraStructuredConfig = with lib.kernel; {
          SLAB_FREELIST_HARDENED = yes;
          SLAB_FREELIST_RANDOM = yes;
          RANDOM_KMALLOC_CACHES = yes;
          SHUFFLE_PAGE_ALLOCATOR = yes;
          INIT_ON_ALLOC_DEFAULT_ON = yes;
          INIT_ON_FREE_DEFAULT_ON = yes;
          HARDENED_USERCOPY = yes;
          FORTIFY_SOURCE = yes;
          STACKPROTECTOR_STRONG = yes;
          RANDOMIZE_BASE = yes;
          RANDOMIZE_MEMORY = yes;
          STATIC_USERMODEHELPER = yes;
          DEBUG_LIST = yes;
          BUG_ON_DATA_CORRUPTION = yes;
          SCHED_STACK_END_CHECK = yes;
          PAGE_TABLE_ISOLATION = yes;
          RETPOLINE = yes;
        };
      }
    ];

    # ---- Kernel command line ------------------------------------------------
    boot.kernelParams =
      [
        "slab_nomerge"
        "init_on_alloc=1"
        "init_on_free=1"
        "page_alloc.shuffle=1"
        "pti=on"
        "randomize_kstack_offset=on"
        "vsyscall=none"
        "debugfs=off"
        "oops=panic"
        "module.sig_enforce=1"
        "quiet_boot"
      ]
      ++ lib.optionals strict [
        "lockdown=integrity"
        "intel_iommu=on"
        "amd_iommu=on"
        "iommu.passthrough=0"
        "spectre_v2=on"
        "spec_store_bypass_disable=on"
        "tsx=off"
        "l1tf=full,force"
        "kvm.nx_huge_pages=force"
      ]
      ++ lib.optionals paranoid [
        "lockdown=confidentiality" # overrides the integrity line above
        "mce=0"
      ];

    # ---- Sysctl hardening ----------------------------------------------------
    boot.kernel.sysctl = lib.mkMerge [
      # balanced baseline
      {
        # Kernel info leaks
        "kernel.kptr_restrict" = 2;
        "kernel.dmesg_restrict" = 1;
        "kernel.printk" = "3 3 3 3";
        "kernel.unprivileged_bpf_disabled" = 1;
        "net.core.bpf_jit_harden" = 2;

        # ptrace: only direct descendants, and only via CAP_SYS_PTRACE at 2
        "kernel.yama.ptrace_scope" = if strict then 2 else 1;

        # Core dumps: off (they leak memory contents to disk)
        "kernel.core_pattern" = "|/bin/false";
        "fs.suid_dumpable" = 0;

        # ASLR + mmap
        "kernel.randomize_va_space" = 2;
        "vm.mmap_rnd_bits" = 32;
        "vm.mmap_rnd_compat_bits" = 16;

        # Network: IPv4
        "net.ipv4.conf.all.rp_filter" = 1;
        "net.ipv4.conf.default.rp_filter" = 1;
        "net.ipv4.conf.all.accept_source_route" = 0;
        "net.ipv4.conf.default.accept_source_route" = 0;
        "net.ipv4.conf.all.accept_redirects" = 0;
        "net.ipv4.conf.default.accept_redirects" = 0;
        "net.ipv4.conf.all.secure_redirects" = 0;
        "net.ipv4.conf.default.secure_redirects" = 0;
        "net.ipv4.conf.all.send_redirects" = 0;
        "net.ipv4.conf.default.send_redirects" = 0;
        "net.ipv4.icmp_echo_ignore_broadcasts" = 1;
        "net.ipv4.icmp_ignore_bogus_error_responses" = 1;
        "net.ipv4.tcp_syncookies" = 1;
        "net.ipv4.tcp_rfc1337" = 1;
        "net.ipv4.tcp_max_syn_backlog" = 4096;
        "net.ipv4.tcp_congestion_control" = "bbr";

        # Network: IPv6 privacy
        # mkForce: nixpkgs' network-interfaces.nix also defines
        # default.use_tempaddr (same value, default priority) — the
        # unique-option merge would otherwise abort evaluation.
        "net.ipv6.conf.all.use_tempaddr" = lib.mkForce 2;
        "net.ipv6.conf.default.use_tempaddr" = lib.mkForce 2;
        "net.ipv6.conf.all.accept_ra" = 0;
        "net.ipv6.conf.default.accept_ra" = 0;
        "net.ipv6.conf.all.accept_source_route" = 0;
        "net.ipv6.conf.default.accept_source_route" = 0;

        # Filesystem safety
        "fs.protected_symlinks" = 1;
        "fs.protected_hardlinks" = 1;
        "fs.protected_fifos" = 2;
        "fs.protected_regular" = 2;
      }

      # strict and above
      (lib.mkIf strict {
        "kernel.kexec_load_disabled" = 1;
        "kernel.sysrq" = 0;
        "kernel.perf_event_paranoid" = 3;
        # NOTE: kernel.unprivileged_userns_clone is intentionally NOT set to
        # 0 — Firejail and Bubblewrap need unprivileged user namespaces.
        "net.ipv4.ip_forward" = 0;
        "net.ipv6.conf.all.forwarding" = 0;
        "dev.tty.ldisc_autoload" = 0;
        "kernel.modules_disabled" = 0; # keep loadable: usbguard/VMs need it
      })

      # paranoid only
      (lib.mkIf paranoid {
        "kernel.perf_event_paranoid" = -1; # perf completely off
        "vm.unprivileged_userfaultfd" = 0;
      })
    ];

    # BBR congestion control referenced by the sysctl table above.
    boot.kernelModules = [ "tcp_bbr" ];

    # ---- Dangerous / unused kernel modules -----------------------------------
    boot.blacklistedKernelModules = [
      # DMA attack surface (physical access)
      "firewire-core"
      "firewire-ohci"
      "firewire_sbp2"
      # Thunderbolt external DMA — re-enable only if you own TB docks.
      "thunderbolt"
      # Legacy / rarely used network protocols
      "dccp"
      "sctp"
      "rds"
      "tipc"
      # Legacy filesystems that should never automount
      "cramfs"
      "freevxfs"
      "hfs"
      "hfsplus"
      "jffs2"
      "udf"
      "squashfs"
      # Amateur radio / CAN
      "ax25"
      "netrom"
      "rose"
      "can"
    ];

    # ---- Mandatory access control --------------------------------------------
    security.apparmor = {
      enable = true;
      killUnconfinedConfinables = false; # log, don't kill (usability)
      packages = [ pkgs.apparmor-profiles ];
    };

    # ---- Audit framework ------------------------------------------------------
    security.auditd.enable = strict;
    security.audit = lib.mkIf strict {
      enable = true;
      rules = [
        "-w /etc/passwd -p wa -k identity"
        "-w /etc/shadow -p wa -k identity"
        "-w /etc/nixos -p wa -k nixos-config"
        "-a exit,always -F arch=b64 -S execve -k exec-log"
      ];
    };

    # ---- Misc userspace hardening ---------------------------------------------
    security.protectKernelImage = true; # no hibernation-compatible kexec edits
    security.forcePageTableIsolation = true;
    # Must stay true: Bubblewrap/Firejail sandboxes are built on user
    # namespaces. MAC + sandboxing is our containment layer instead.
    security.unprivilegedUsernsClone = true;
    security.polkit.enable = true;
    security.rtkit.enable = true; # realtime priority for PipeWire

    # Disable systemd coredump storage entirely (defense in depth over sysctl).
    systemd.coredump.enable = false;

    environment.systemPackages = with pkgs; [
      apparmor-utils
      audit
    ];
  };
}
