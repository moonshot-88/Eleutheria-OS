#!/usr/bin/env bash
# AegisOS — Windows 10 Aero Snap for Hyprland.
#   aegis-aerosnap left | right | maximize | restore
#
# Snapping floats the window and sizes it to the monitor half (or full work
# area). "restore" returns it to the tiling layout.
set -euo pipefail

ACTION="${1:-}"
if [ -z "$ACTION" ]; then
    echo "usage: aegis-aerosnap {left|right|maximize|restore}" >&2
    exit 2
fi

# ---- Active window ---------------------------------------------------------
WIN="$(hyprctl -j activewindow)"
if [ "$(jq -r '.mapped // empty' <<<"$WIN")" != "true" ]; then
    exit 0 # nothing focused
fi
ADDR="$(jq -r '.address' <<<"$WIN")"

# ---- Active monitor work area (excludes bar/dock struts) -------------------
MON_ID="$(jq -r '.monitor' <<<"$WIN")"
MON="$(hyprctl -j monitors | jq ".[] | select(.id == $MON_ID)")"
MX="$(jq -r '.x' <<<"$MON")"
MY="$(jq -r '.y' <<<"$MON")"
RW="$(jq -r '.reserved[0]' <<<"$MON")"
RT="$(jq -r '.reserved[1]' <<<"$MON")"
RR="$(jq -r '.reserved[2]' <<<"$MON")"
RB="$(jq -r '.reserved[3]' <<<"$MON")"
MW="$(jq -r '.width' <<<"$MON")"
MH="$(jq -r '.height' <<<"$MON")"

# Physical work area in layout pixels
W=$(( (MW - RW - RR) ))
H=$(( (MH - RT - RB) ))
X=$(( MX + RW ))
Y=$(( MY + RT ))
GAPS=10

if [ "$ACTION" = "restore" ]; then
    hyprctl dispatch settiled "address:$ADDR" >/dev/null
    exit 0
fi

# Float first — geometry only sticks on floating windows.
hyprctl dispatch setfloating "address:$ADDR" >/dev/null

case "$ACTION" in
    left)
        W2=$(( W / 2 - GAPS - GAPS / 2 ))
        H2=$(( H - 2 * GAPS ))
        X2=$(( X + GAPS ))
        Y2=$(( Y + GAPS ))
        ;;
    right)
        W2=$(( W / 2 - GAPS - GAPS / 2 ))
        H2=$(( H - 2 * GAPS ))
        X2=$(( X + W / 2 + GAPS / 2 ))
        Y2=$(( Y + GAPS ))
        ;;
    maximize)
        W2=$(( W - 2 * GAPS ))
        H2=$(( H - 2 * GAPS ))
        X2=$(( X + GAPS ))
        Y2=$(( Y + GAPS ))
        ;;
    *)
        echo "usage: aegis-aerosnap {left|right|maximize|restore}" >&2
        exit 2
        ;;
esac

hyprctl --batch \
    "dispatch resizewindowpixel exact $W2 $H2,address:$ADDR ; \
     dispatch movewindowpixel exact $X2 $Y2,address:$ADDR" >/dev/null
