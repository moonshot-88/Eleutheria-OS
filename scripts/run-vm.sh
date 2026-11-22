#!/usr/bin/env bash
# AegisOS — test-boot in QEMU/KVM.
#
#   ./scripts/run-vm.sh                # build aegis-vm and boot it (throwaway)
#   ./scripts/run-vm.sh --iso FILE.iso # boot a built ISO in a UEFI VM
#   ./scripts/run-vm.sh --mem 12G --cpus 6
set -euo pipefail

cd "$(dirname "$0")/.."

MEM="8G"
CPUS="4"
ISO=""

while [ $# -gt 0 ]; do
    case "$1" in
        --iso) ISO="${2:-}"; shift 2 ;;
        --mem) MEM="${2:-}"; shift 2 ;;
        --cpus) CPUS="${2:-}"; shift 2 ;;
        *) echo "unknown flag: $1" >&2; exit 2 ;;
    esac
done

if [ ! -e /dev/kvm ]; then
    echo "warning: /dev/kvm missing — falling back to TCG (slow)." >&2
    ACCEL="tcg"
    CPU="max"
else
    ACCEL="kvm"
    CPU="host"
fi

if [ -n "$ISO" ]; then
    # ---- Boot a built ISO under UEFI ----------------------------------------
    if [ ! -f "$ISO" ]; then
        echo "error: ISO not found: $ISO" >&2
        exit 1
    fi
    OVMF_CODE="$(find /nix/store -maxdepth 4 -name 'OVMF_CODE.fd' -path '*edk2*' 2>/dev/null | head -1)"
    OVMF_VARS_SRC="$(find /nix/store -maxdepth 4 -name 'OVMF_VARS.fd' -path '*edk2*' 2>/dev/null | head -1)"
    if [ -z "${OVMF_CODE:-}" ]; then
        echo "error: OVMF firmware not found in /nix/store (install OVMF package)" >&2
        exit 1
    fi
    VARS="$(mktemp --suffix=.fd)"
    cp "$OVMF_VARS_SRC" "$VARS"
    echo "==> Booting $ISO (UEFI, $MEM RAM, $CPUS cores, accel=$ACCEL)"
    exec qemu-system-x86_64 \
        -machine q35,accel="$ACCEL" \
        -m "$MEM" -smp "$CPUS" \
        -cpu "$CPU" \
        -drive if=pflash,format=raw,readonly=on,file="$OVMF_CODE" \
        -drive if=pflash,format=raw,file="$VARS" \
        -drive media=cdrom,format=raw,readonly=on,file="$ISO" \
        -device virtio-vga-gl \
        -display gtk,gl=on \
        -device virtio-net-pci,netdev=n0 \
        -netdev user,id=n0 \
        -usb -device usb-tablet \
        -audiodev pa,id=a0 -device intel-hda -device hda-output,audiodev=a0
else
    # ---- Build + run the aegis-vm target -------------------------------------
    echo "==> Building aegis-vm…"
    nix build .#vm --print-build-logs
    echo "==> Starting VM ($MEM RAM, $CPUS cores). Quit with Ctrl+Alt+G then Ctrl+W."
    QEMU_OPTS="-m $MEM -smp $CPUS" exec ./result/bin/run-aegis-vm-vm
fi
