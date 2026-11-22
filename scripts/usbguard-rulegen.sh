#!/usr/bin/env bash
# AegisOS — USBGuard trust helper.
#
# Generates allow-rules for devices you have physically inspected and trust,
# writes them to /etc/usbguard/rules.conf, and reloads the daemon.
#
#   sudo aegis-usbguard-rulegen            # interactive: list devices, pick
#   sudo aegis-usbguard-rulegen --all      # allow everything currently plugged in
#   sudo aegis-usbguard-rulegen --list     # show current rules
set -euo pipefail

RULES_FILE="/etc/usbguard/rules.conf"

if [ "$(id -u)" -ne 0 ]; then
    echo "error: run as root (sudo aegis-usbguard-rulegen …)" >&2
    exit 1
fi

case "${1:-}" in
    --list)
        echo "== $RULES_FILE =="
        cat "$RULES_FILE" 2>/dev/null || echo "(no rules yet)"
        exit 0
        ;;
    --all)
        echo "Generating allow-rules for ALL currently connected devices…"
        usbguard generate-policy > "$RULES_FILE"
        chmod 600 "$RULES_FILE"
        systemctl restart usbguard.service
        echo "Done. $(grep -c '^allow' "$RULES_FILE") device(s) allowed."
        exit 0
        ;;
    "") ;;
    *)
        echo "usage: aegis-usbguard-rulegen [--all|--list]" >&2
        exit 2
        ;;
esac

# ---- Interactive -------------------------------------------------------------
echo "Currently connected USB devices:"
echo
usbguard list-devices | nl -w2 -s'. '
echo
read -r -p "Allow device number (or 'q' to quit): " NUM
if [ "${NUM:-q}" = "q" ]; then
    exit 0
fi

LINE="$(usbguard list-devices | sed -n "${NUM}p")"
if [ -z "${LINE:-}" ]; then
    echo "error: no device with that number" >&2
    exit 1
fi

# Turn the `block id …` line into an `allow id …` rule.
RULE="$(printf '%s\n' "$LINE" \
    | sed -E 's/^[0-9]+: //; s/^block /allow /')"
{
    printf '# added %s by aegis-usbguard-rulegen\n' "$(date -Is)"
    printf '%s\n' "$RULE"
} >> "$RULES_FILE"
chmod 600 "$RULES_FILE"
systemctl reload-or-restart usbguard.service

echo
echo "Rule added:"
echo "  $RULE"
