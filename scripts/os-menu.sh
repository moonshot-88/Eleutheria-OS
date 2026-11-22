#!/usr/bin/env bash
# AegisOS — the OS logo menu (Waybar top-left), macOS-style.
# About This OS / System Settings / Lock / Sleep / Restart / Shutdown.
set -euo pipefail

CHOICE="$(printf '%s\n' \
    "  About AegisOS" \
    "  System Settings" \
    "  Lock" \
    "󰤄  Sleep" \
    "󰑓  Restart" \
    "  Shutdown" \
    "󰅖  Cancel" \
    | rofi -dmenu -i -p "AegisOS" \
        -theme-str 'window {width: 340px; y-offset: -28%;}' \
        -theme-str 'listview {lines: 7;}' \
    )"

case "${CHOICE:-}" in
    *About*)
        kitty --class aegis-about -e sh -c \
            'fastfetch 2>/dev/null || neofetch 2>/dev/null || uname -a; echo; read -r -p "Press Enter to close…"' &
        ;;
    *Settings*)
        kitty --class aegis-settings -e sudoedit /etc/nixos/hosts/aegis-desktop/default.nix &
        ;;
    *Lock*)
        aegis-lock &
        ;;
    *Sleep*)
        aegis-lock
        systemctl suspend
        ;;
    *Restart*)
        systemctl reboot
        ;;
    *Shutdown*)
        systemctl poweroff
        ;;
    *)
        exit 0 # Cancel / dismissed
        ;;
esac
