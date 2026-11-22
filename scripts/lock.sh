#!/usr/bin/env bash
# AegisOS — canonical lock path.
# 1. Emit the login1 Lock signal (USBGuard flips to block-mode, see
#    sandboxing.nix usbguard-lockwatch).
# 2. Start hyprlock if it is not already running.
set -u

loginctl lock-session 2>/dev/null || true

if ! pidof hyprlock >/dev/null 2>&1; then
    hyprlock &
fi
