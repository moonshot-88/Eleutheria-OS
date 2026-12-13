#!/usr/bin/env bash
# Verify the exact Nix-generated Hyprland config with the ISO's own package.
# Requires Linux + Nix; no compositor session or physical display is started.
set -euo pipefail

cd "$(dirname "$0")/.."

PACKAGE_REF='.#nixosConfigurations.aegis-iso.config.programs.hyprland.package'
CONFIG_REF='.#nixosConfigurations.aegis-iso.config.home-manager.users.aegis.xdg.configFile."hypr/hyprland.conf".source'

nix build "$PACKAGE_REF" --print-build-logs --out-link result-hyprland
CONFIG_PATH="$(nix eval --raw "$CONFIG_REF")"

if [[ ! -f "$CONFIG_PATH" ]]; then
    echo "error: Nix did not produce the expected Hyprland config: $CONFIG_PATH" >&2
    exit 1
fi

VERIFY_HOME="$(mktemp -d)"
trap 'rm -rf "$VERIFY_HOME"' EXIT
mkdir -p "$VERIFY_HOME/config" "$VERIFY_HOME/cache" "$VERIFY_HOME/runtime"
chmod 700 "$VERIFY_HOME/runtime"

echo "==> Hyprland package: $(readlink -f result-hyprland)"
echo "==> Generated config: $CONFIG_PATH"
HOME="$VERIFY_HOME" \
XDG_CONFIG_HOME="$VERIFY_HOME/config" \
XDG_CACHE_HOME="$VERIFY_HOME/cache" \
XDG_RUNTIME_DIR="$VERIFY_HOME/runtime" \
    result-hyprland/bin/Hyprland --config "$CONFIG_PATH" --verify-config

echo "PASS — the ISO's Hyprland binary accepted its Nix-generated config."
