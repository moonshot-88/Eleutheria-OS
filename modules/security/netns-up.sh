#!/usr/bin/env bash
# aegis-netns-up — create the three egress-profile network namespaces.
# Idempotent: safe to re-run; existing pieces are skipped.
set -euo pipefail

IP="/run/current-system/sw/bin/ip"

mkprofile() {
    local name="$1" host_if="$2" peer_if="$3" host_addr="$4" peer_addr="$5"
    if ! $IP netns list | grep -qx "$name"; then
        $IP netns add "$name"
    fi
    if ! $IP link show "$host_if" >/dev/null 2>&1; then
        $IP link add "$host_if" type veth peer name "$peer_if"
        $IP link set "$peer_if" netns "$name"
        $IP addr add "${host_addr}/30" dev "$host_if"
        $IP link set "$host_if" up
        $IP netns exec "$name" "$IP" addr add "${peer_addr}/30" dev "$peer_if"
        $IP netns exec "$name" "$IP" link set "$peer_if" up
        $IP netns exec "$name" "$IP" link set lo up
        $IP netns exec "$name" "$IP" route add default via "$host_addr"
    fi
}

# name             host veth   peer veth   host addr    peer addr
mkprofile clearnet-direct v-clr  v-clr-p    10.212.0.1   10.212.0.2
mkprofile vpn-strict      v-vpn  v-vpn-p    10.210.0.1   10.210.0.2
mkprofile tor-anon        v-tor  v-tor-p    10.211.0.1   10.211.0.2

# vpn-strict policy routing: marked traffic (see nftables mangle chain)
# only ever sees the WireGuard table. No wg0 -> no route -> fail closed.
$IP rule add fwmark 0x76 table 76 2>/dev/null || true
if $IP link show wg0 >/dev/null 2>&1; then
    $IP route replace default dev wg0 table 76
fi

# tor-anon carries no default route of its own: the nftables REDIRECT
# chains hand its DNS and TCP to the Tor listener on the host veth.
