#!/usr/bin/env bash
# AegisOS — Super+D "Show Desktop".
#
# Hyprland has no minimize, so we emulate the Windows behaviour: every window
# on the current workspace is moved into a special workspace called
# "desktop-stash"; pressing Super+D again brings them all back.
set -euo pipefail

STASH="special:desktop-stash"
CURRENT="$(hyprctl -j activeworkspace | jq -r '.id')"

# If the stash currently holds windows and we are NOT on it, restore them.
STASH_COUNT="$(hyprctl -j workspaces \
    | jq "[.[] | select(.name == \"$STASH\")][0].windows // 0")"

if [ "$STASH_COUNT" -gt 0 ] && [ "$CURRENT" -gt 0 ]; then
    # Bring everything back to the workspace we are looking at.
    for addr in $(hyprctl -j clients \
        | jq -r ".[] | select(.workspace.name == \"$STASH\") | .address"); do
        hyprctl dispatch movetoworkspacesilent "$CURRENT,address:$addr" >/dev/null
    done
    exit 0
fi

# Otherwise sweep all windows from the current workspace into the stash.
for addr in $(hyprctl -j clients \
    | jq -r ".[] | select(.workspace.id == $CURRENT) | .address"); do
    hyprctl dispatch movetoworkspacesilent "$STASH,address:$addr" >/dev/null
done
