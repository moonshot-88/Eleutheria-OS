#!/usr/bin/env bash
# Toggle a shell zone's visibility through the Quickshell IPC surface.
# Usage: aegis-shell-zone-toggle <zoneName>   (e.g. controlCenter, processDrawer)
set -euo pipefail

zone="${1:?usage: aegis-shell-zone-toggle <zoneName>}"

if command -v qs >/dev/null 2>&1; then
    qs -c aegis ipc call -- zones toggle "$zone"
else
    notify-send "AegisOS" "quickshell (qs) not found — is the quickshell backend enabled?"
fi
