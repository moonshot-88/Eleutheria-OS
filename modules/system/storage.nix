# ---------------------------------------------------------------------------
# AegisOS — storage posture: ZRAM swap, Btrfs maintenance, snapper rollback,
# and the optional ephemeral-root (impermanence) layer.
# ---------------------------------------------------------------------------
{ config, lib, pkgs, inputs, ... }:

let
  cfg = config.aegis.storage;
  impermanenceEnabled = cfg.impermanence;
in
{
  config = lib.mkMerge [
    # ------------------------------------------------------------------
    # Always on: compressed RAM swap + Btrfs hygiene.
    # ------------------------------------------------------------------
    {
      zramSwap = {
        enable = true;
        algorithm = "zstd";
        memoryPercent = 50;
        priority = 100; # always prefer ZRAM over any disk swap
      };

      # Weekly scrub catches bit-rot before snapshots inherit it.
      services.btrfs.autoScrub = {
        enable = true;
        interval = "weekly";
        fileSystems = [ "/" ];
      };

      # Snapper gives one-command rollback:
      #   snapper -c root list
      #   snapper -c root undochange <n>..0
      services.snapper = lib.mkIf cfg.snapshots {
        snapshotInterval = "hourly";
        cleanupInterval = "1d";
        configs.root = {
          SUBVOLUME = "/";
          ALLOW_USERS = [ config.aegis.user.name ];
          TIMELINE_CREATE = true;
          TIMELINE_CLEANUP = true;
          TIMELINE_LIMIT_HOURLY = "10";
          TIMELINE_LIMIT_DAILY = "7";
          TIMELINE_LIMIT_WEEKLY = "4";
          TIMELINE_LIMIT_MONTHLY = "0";
          TIMELINE_LIMIT_YEARLY = "0";
        };
      };

      environment.systemPackages = with pkgs; [
        btrfs-progs
        compsize # real compressed-size reports for Btrfs
      ] ++ lib.optionals cfg.snapshots [ snapper snapper-gui ];
    }

    # ------------------------------------------------------------------
    # Ephemeral root (opt-in). / becomes tmpfs; only the declared paths
    # survive, bind-mounted from the @persist subvolume. Malware that
    # lands outside the whitelist is gone after reboot.
    # ------------------------------------------------------------------
    (lib.mkIf impermanenceEnabled {
      fileSystems."/" = lib.mkForce {
        device = "none";
        fsType = "tmpfs";
        options = [ "size=4G" "mode=755" ];
      };

      # Wipe the root subvolume on each boot and recreate it blank from
      # the "blank" snapshot taken at install time (see README §6).
      boot.initrd.systemd.services.aegis-root-reset = {
        description = "Roll Btrfs root subvolume back to the blank snapshot";
        wantedBy = [ "initrd.target" ];
        after = [ "systemd-cryptsetup@cryptroot.service" ];
        before = [ "sysroot.mount" ];
        unitConfig.DefaultDependencies = "no";
        serviceConfig.Type = "oneshot";
        script = ''
          ${pkgs.btrfs-progs}/bin/btrfs subvolume list -o /dev/mapper/cryptroot >/dev/null 2>&1 || true
          mkdir -p /btrfs-tmp
          mount -o subvol=/ /dev/mapper/cryptroot /btrfs-tmp
          if [ -e /btrfs-tmp/@ ]; then
            ${pkgs.btrfs-progs}/bin/btrfs subvolume delete /btrfs-tmp/@
          fi
          ${pkgs.btrfs-progs}/bin/btrfs subvolume snapshot /btrfs-tmp/@blank /btrfs-tmp/@
          umount /btrfs-tmp
        '';
      };

      environment.persistence."/persist" = {
        hideMounts = true;
        directories = [
          "/etc/NetworkManager/system-connections" # Wi-Fi profiles
          "/etc/nixos"
          "/var/lib/bluetooth"
          "/var/lib/nixos"
          "/var/lib/systemd/coredump"
          "/var/lib/usbguard"
          "/var/lib/sbctl"
          "/root/.ssh"
        ];
        files = [
          "/etc/machine-id"
          "/etc/ssh/ssh_host_ed25519_key"
          "/etc/ssh/ssh_host_ed25519_key.pub"
          "/etc/ssh/ssh_host_rsa_key"
          "/etc/ssh/ssh_host_rsa_key.pub"
        ];
        users.${config.aegis.user.name} = {
          directories = [
            "Documents"
            "Downloads"
            "Pictures"
            ".config/nix"
            ".local/share/keyrings"
            ".ssh"
          ];
        };
      };

    })
  ];
}
