#!/usr/bin/env bash
# aegis-netns-down — tear down the egress-profile namespaces.
set -uo pipefail

IP="/run/current-system/sw/bin/ip"

$IP rule del fwmark 0x76 table 76 2>/dev/null || true
$IP route flush table 76 2>/dev/null || true

for name in clearnet-direct vpn-strict tor-anon; do
    $IP netns del "$name" 2>/dev/null || true
done

for host_if in v-clr v-vpn v-tor; do
    $IP link del "$host_if" 2>/dev/null || true
done

exit 0
