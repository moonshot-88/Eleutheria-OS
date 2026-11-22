#!/usr/bin/env bash
# AegisOS — Super+V clipboard history picker (cliphist + rofi).
# Selection is decoded onto the Wayland clipboard. History auto-wipes every
# 10 minutes via the cliphist-wipe user timer (see sandboxing.nix).
set -euo pipefail

if ! command -v cliphist >/dev/null 2>&1; then
    notify-send "AegisOS" "cliphist is not installed" 2>/dev/null || true
    exit 1
fi

SELECTION="$(cliphist list \
    | rofi -dmenu -i -p "  Clipboard" \
        -theme-str 'window {width: 720px;}' \
        -theme-str 'listview {lines: 12;}' \
    )" || exit 0 # dismissed

[ -z "$SELECTION" ] && exit 0

printf '%s' "$SELECTION" | cliphist decode | wl-copy
