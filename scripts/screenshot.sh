#!/usr/bin/env bash
# AegisOS — Windows-style screenshot pipeline (grim + slurp + satty).
#   aegis-screenshot region   # Win+Shift+S — select region, annotate, copy+save
#   aegis-screenshot full     # PrtSc — full screen, annotate, copy+save
#   aegis-screenshot window   # Win+PrtSc — active window, annotate, copy+save
set -euo pipefail

MODE="${1:-region}"
SHOT_DIR="${XDG_SCREENSHOTS_DIR:-$HOME/Pictures/Screenshots}"
mkdir -p "$SHOT_DIR"
STAMP="$(date +%Y-%m-%d_%H-%M-%S)"
FILE="$SHOT_DIR/$STAMP.png"

notify() { notify-send -a "AegisOS Screenshot" "$1" "$2" -i camera-photo 2>/dev/null || true; }

case "$MODE" in
    region)
        # slurp fails (exit 1) when the user presses Escape — exit quietly.
        GEOM="$(slurp -d -b '#0d0f14b3' -c '#818cf8ff' -w 2)" || exit 0
        ;;
    full)
        GEOM=""
        ;;
    window)
        # Geometry of the currently focused window via hyprctl.
        GEOM="$(hyprctl -j activewindow \
            | jq -r '"\(.at[0]),\(.at[1]) \(.size[0])x\(.size[1])"')"
        if [ -z "$GEOM" ] || [ "$GEOM" = "null,null nullxnull" ]; then
            notify "No active window" "Nothing to capture."
            exit 1
        fi
        ;;
    *)
        echo "usage: aegis-screenshot {region|full|window}" >&2
        exit 2
        ;;
esac

# Freeze the frame, capture, open satty for annotation. satty copies the
# result to the clipboard on exit and offers a Save button targeting FILE.
if [ -n "$GEOM" ]; then
    grim -g "$GEOM" - | satty --filename - \
        --output-filename "$FILE" \
        --copy-command wl-copy \
        --early-exit
else
    grim - | satty --filename - \
        --output-filename "$FILE" \
        --copy-command wl-copy \
        --early-exit
fi

if [ -f "$FILE" ]; then
    notify "Screenshot saved" "$FILE — also on clipboard."
else
    notify "Screenshot copied" "Annotated image is on the clipboard."
fi
