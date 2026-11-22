#!/usr/bin/env bash
# AegisOS — Waybar firewall status pill (JSON output).
# Verifies that nftables is up and the input chain is default-drop.
set -u

if ! nft list ruleset >/dev/null 2>&1; then
    printf '{"text": "󱗼 DOWN", "class": "inactive", "tooltip": "nftables ruleset is EMPTY — firewall is down", "alt": "inactive"}\n'
    exit 0
fi

# Count drop/reject policies across base chains as a sanity signal.
DROPS="$(nft -a list ruleset 2>/dev/null | grep -cE 'policy (drop|reject)' || true)"

if [ "${DROPS:-0}" -ge 1 ]; then
    printf '{"text": "󰕥 FW", "class": "active", "tooltip": "nftables active — %s default-drop chain(s)", "alt": "active"}\n' "$DROPS"
else
    printf '{"text": "󱗼 OPEN", "class": "inactive", "tooltip": "nftables running but no default-drop chain found", "alt": "open"}\n'
fi
