#!/usr/bin/env bash
# AegisOS — build the bootable live/installer ISO.
#
#   ./scripts/build-iso.sh          # build
#   ./scripts/build-iso.sh --flash  # build, then guided write to a USB stick
set -euo pipefail

cd "$(dirname "$0")/.."
REPO="$(pwd)"

if ! command -v nix >/dev/null 2>&1; then
    echo "error: nix is not on PATH. Run this on NixOS (or any Linux with the" >&2
    echo "       Nix package manager + flakes enabled)." >&2
    exit 1
fi

echo "==> Building aegis-iso (this can take a while on first run)…"
nix build "$REPO#iso" --print-build-logs

ISO="$(readlink -f result)/iso"
ISO_FILE="$(find "$ISO" -maxdepth 1 -name '*.iso' | head -1)"
if [ -z "${ISO_FILE:-}" ]; then
    echo "error: build finished but no .iso was produced" >&2
    exit 1
fi

echo
echo "==> ISO ready:"
echo "    $ISO_FILE"
echo "    size: $(du -h "$ISO_FILE" | cut -f1)"
echo "    sha256: $(sha256sum "$ISO_FILE" | cut -d' ' -f1)"
echo
echo "Test it:   ./scripts/run-vm.sh --iso \"$ISO_FILE\""
echo "Flash it:  $0 --flash"

if [ "${1:-}" = "--flash" ]; then
    echo
    echo "==> Removable drives:"
    lsblk -d -o NAME,SIZE,MODEL,TRAN,RM | awk 'NR==1 || $4=="usb" || $5=="1"'
    echo
    read -r -p "Target device (e.g. /dev/sdX, WITHOUT partition number): " DEV
    if [ ! -b "${DEV:-/dev/null}" ]; then
        echo "error: '$DEV' is not a block device" >&2
        exit 1
    fi
    if [[ "$DEV" =~ ^/dev/nvme ]]; then
        echo "error: refusing to write an NVMe drive from the flasher." >&2
        echo "       (USB sticks enumerate as /dev/sdX.)" >&2
        exit 1
    fi
    echo
    echo "!!! This will ERASE EVERYTHING on $DEV !!!"
    read -r -p "Type the device path again to confirm: " CONFIRM
    if [ "$CONFIRM" != "$DEV" ]; then
        echo "aborted."
        exit 1
    fi
    sudo dd if="$ISO_FILE" of="$DEV" bs=4M status=progress oflag=sync conv=fsync
    sync
    echo "==> Flashed. Safe to remove $DEV."
fi
