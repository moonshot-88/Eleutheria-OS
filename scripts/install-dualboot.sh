#!/usr/bin/env bash
# ============================================================================
# AegisOS — safe dual-boot installer.
#
# Run from the AegisOS live ISO as root:
#     sudo /run/current-system/sw/bin/bash /aegis-scripts/install-dualboot.sh
# (or from a cloned repo:  sudo ./scripts/install-dualboot.sh)
#
# Safety contract — this script:
#   1. NEVER touches a disk that contains NTFS or Windows EFI partitions.
#   2. Installs ONLY to a whole disk you explicitly select and confirm twice.
#   3. Puts systemd-boot on the NEW disk's own ESP (label AEGIS_ESP); the
#      Windows ESP on the other disk is never mounted or written.
#   4. Refuses to run if any partition of the target disk is mounted.
# ============================================================================
set -euo pipefail

ESP_LABEL="AEGIS_ESP"
LUKS_LABEL="AEGIS_LUKS"
LUKS_NAME="cryptroot"
MNT="/mnt"

die()  { echo "error: $*" >&2; exit 1; }
info() { echo "==> $*"; }
warn() { echo "!!  $*" >&2; }

# ---- Preconditions -------------------------------------------------------------
[ "$(id -u)" -eq 0 ] || die "run as root (sudo …)"
for cmd in sgdisk cryptsetup mkfs.vfat mkfs.btrfs btrfs nixos-install lsblk blkid; do
    command -v "$cmd" >/dev/null 2>&1 || die "missing tool: $cmd (boot the AegisOS ISO)"
done
[ -d "$MNT" ] || die "$MNT does not exist"

# ---- Show the disk landscape -----------------------------------------------------
info "Block devices (whole disks):"
lsblk -d -o NAME,SIZE,MODEL,TRAN,SERIAL | sed 's/^/    /'
echo
info "Windows traces found on this machine (these disks are OFF-LIMITS):"
WINDOWS_DISKS=""
while read -r dev fstype pttype partlabel; do
    case "$fstype" in
        ntfs) WINDOWS_DISKS+="$(lsblk -no PKNAME "/dev/$dev") " ;;
    esac
    case "$partlabel" in
        *Microsoft*|*EFI\ system*Esp*|*win*|*WIN*)
            WINDOWS_DISKS+="$(lsblk -no PKNAME "/dev/$dev") " ;;
    esac
done < <(lsblk -rno NAME,FSTYPE,PTTYPE,PARTLABEL 2>/dev/null | grep -v '^loop')
# Also flag disks whose ESP holds a Microsoft folder.
for d in /dev/nvme?n? /dev/sd?; do
    [ -b "$d" ] || continue
    if blkid -o value -s PTTYPE "$d" 2>/dev/null | grep -qi gpt; then
        if sgdisk -p "$d" 2>/dev/null | grep -qiE 'EFI system|Microsoft'; then
            WINDOWS_DISKS+="$(basename "$d") "
        fi
    fi
done
WINDOWS_DISKS="$(printf '%s' "$WINDOWS_DISKS" | tr ' ' '\n' | sort -u | tr '\n' ' ')"
if [ -n "${WINDOWS_DISKS// }" ]; then
    echo "    $WINDOWS_DISKS"
else
    echo "    (none detected — still verify with lsblk before continuing)"
fi
echo

# ---- Pick the target disk --------------------------------------------------------
read -r -p "Target disk for AegisOS (e.g. /dev/nvme1n1 — the EMPTY one): " DISK
[ -b "${DISK:-/dev/null}" ] || die "'$DISK' is not a block device"

# Whole-disk only (no partitions).
case "$DISK" in
    *nvme*p[0-9]*|*sd[a-z][0-9]|*mmcblk*p[0-9]*) die "give the WHOLE disk, not a partition" ;;
esac

# Hard refusal: disk flagged as containing Windows.
DISK_NAME="$(basename "$DISK")"
for w in $WINDOWS_DISKS; do
    if [ "$w" = "$DISK_NAME" ]; then
        die "$DISK contains Windows/NTFS/Microsoft partitions — REFUSING to touch it."
    fi
done

# Hard refusal: any NTFS on target, even if detection missed it above.
if lsblk -rno FSTYPE "$DISK" | grep -qi ntfs; then
    die "$DISK has an NTFS filesystem — REFUSING to touch it."
fi

# Hard refusal: mounted partitions.
if lsblk -rno MOUNTPOINTS "$DISK" | grep -q '\S'; then
    die "$DISK has mounted partitions. Unmount them first."
fi

echo
warn "ALL DATA ON $DISK WILL BE DESTROYED."
lsblk -o NAME,SIZE,FSTYPE,PARTLABEL "$DISK" | sed 's/^/    /'
echo
read -r -p "Type the full device path ($DISK) to confirm: " C1
[ "$C1" = "$DISK" ] || die "confirmation mismatch — aborting, nothing was changed"
read -r -p "Type ERASE-MY-DISK to confirm a second time: " C2
[ "$C2" = "ERASE-MY-DISK" ] || die "confirmation mismatch — aborting"

# ---- Partition (sgdisk uses partlabels the NixOS config references) --------------
info "Partitioning $DISK (GPT: 1 GiB ESP + LUKS2 container)…"
sgdisk --zap-all "$DISK"
sgdisk \
    --new=1:0:+1G --typecode=1:EF00 --change-name=1:"$ESP_LABEL" \
    --new=2:0:0    --typecode=2:8309 --change-name=2:"$LUKS_LABEL" \
    "$DISK"
partprobe "$DISK"
sleep 2

# Partition paths differ between nvme (/dev/nvme0n1p1) and sd (/dev/sda1).
if [[ "$DISK" =~ nvme|mmcblk ]]; then
    ESP="${DISK}p1"; LUKS="${DISK}p2"
else
    ESP="${DISK}1"; LUKS="${DISK}2"
fi

# ---- LUKS2 -----------------------------------------------------------------------
info "Setting up LUKS2 encryption on $LUKS"
cryptsetup luksFormat --type luks2 \
    --cipher aes-xts-plain64 --key-size 512 --hash sha512 \
    --pbkdf argon2id --pbkdf-memory 1048576 --iter-time 4000 \
    --label "$LUKS_LABEL" "$LUKS"
cryptsetup open "$LUKS" "$LUKS_NAME"

# ---- Filesystems -------------------------------------------------------------------
info "Formatting ESP + Btrfs with AegisOS subvolume layout…"
mkfs.vfat -F32 -n "$ESP_LABEL" "$ESP"
mkfs.btrfs -f -L AEGISROOT "/dev/mapper/$LUKS_NAME"

TMPBTR="$(mktemp -d)"
mount -o subvol=/ "/dev/mapper/$LUKS_NAME" "$TMPBTR"
for sv in @ @home @nix @persist @log; do
    btrfs subvolume create "$TMPBTR/$sv" >/dev/null
done
# The pristine root snapshot impermanence rolls back to.
btrfs subvolume snapshot -r "$TMPBTR/@" "$TMPBTR/@blank" >/dev/null
umount "$TMPBTR"

# ---- Mount the target ---------------------------------------------------------------
mkdir -p "$MNT"
mount -o subvol=@,compress=zstd:3,noatime "/dev/mapper/$LUKS_NAME" "$MNT"
mkdir -p "$MNT"/{home,nix,persist,var/log,boot}
mount -o subvol=@home,compress=zstd:3,noatime "/dev/mapper/$LUKS_NAME" "$MNT/home"
mount -o subvol=@nix,compress=zstd:3,noatime "/dev/mapper/$LUKS_NAME" "$MNT/nix"
mount -o subvol=@persist,compress=zstd:3,noatime "/dev/mapper/$LUKS_NAME" "$MNT/persist"
mount -o subvol=@log,compress=zstd:3,noatime "/dev/mapper/$LUKS_NAME" "$MNT/var/log"
mount -o fmask=0077,dmask=0077 "$ESP" "$MNT/boot"

# ---- Install the flake --------------------------------------------------------------
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
info "Copying the AegisOS flake to $MNT/etc/nixos …"
mkdir -p "$MNT/etc/nixos"
cp -r "$REPO"/. "$MNT/etc/nixos/"

info "Installing AegisOS (nixos-install --flake …#aegis-desktop)"
nixos-install --root "$MNT" --flake "$MNT/etc/nixos#aegis-desktop" --no-root-passwd

# ---- Post-install hand-off ------------------------------------------------------------
echo
info "Installation complete. Remaining manual steps:"
cat <<EOF

    1. Set the root + user passwords:
         nixos-enter --root $MNT
         passwd
         passwd aegis
         exit

    2. Secure Boot (Lanzaboote) — first boot with Secure Boot DISABLED, then:
         sudo sbctl create-keys
         sudo sbctl enroll-keys --microsoft   # keeps Windows' keys valid
         sudo sbctl verify                    # the AegisOS UKIs must be signed

    3. Reboot. In your firmware boot menu pick "Linux Boot Manager"
       (on the AegisOS drive). systemd-boot auto-lists Windows Boot Manager
       from the other drive — press the firmware boot key (F12/F11/Esc) to
       jump straight into Windows any time.

    4. Unmount when done:
         umount -R $MNT
         cryptsetup close $LUKS_NAME
EOF
