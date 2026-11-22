#!/usr/bin/env bash
# AegisOS — Waybar VPN/kill-switch status pill (JSON output for return-type json).
set -u

IFACE="${AEGIS_VPN_IFACE:-wg0}"

if ip link show "$IFACE" >/dev/null 2>&1; then
    # Tunnel interface exists — check for a fresh handshake (within 3 min).
    LAST="$(wg show "$IFACE" latest-handshakes 2>/dev/null | awk '{print $2}' | sort -n | tail -1)"
    NOW="$(date +%s)"
    if [ -n "${LAST:-}" ] && [ "$LAST" != "0" ] && [ $(( NOW - LAST )) -lt 180 ]; then
        printf '{"text": "󰒄 VPN", "class": "connected", "tooltip": "%s up — handshake %ss ago", "alt": "connected"}\n' \
            "$IFACE" "$(( NOW - LAST ))"
    else
        printf '{"text": "󰒄 VPN?", "class": "disconnected", "tooltip": "%s up but no recent handshake — tunnel may be dead", "alt": "stale"}\n' \
            "$IFACE"
    fi
else
    # No tunnel: is the kill-switch armed? Then we are fail-closed (safe).
    if nft list table inet aegis-killswitch >/dev/null 2>&1; then
        printf '{"text": "󰒃 KILLED", "class": "disconnected", "tooltip": "Tunnel down — kill-switch is blocking all clearnet traffic", "alt": "killed"}\n'
    else
        printf '{"text": "󰒃 off", "class": "disconnected", "tooltip": "No VPN tunnel configured/running", "alt": "off"}\n'
    fi
fi
