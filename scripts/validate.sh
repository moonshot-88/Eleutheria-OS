#!/usr/bin/env bash
# AegisOS — run the full structural validation suite.
# On a machine with Nix available, also evaluates the flake.
set -euo pipefail
cd "$(dirname "$0")/.."

python3 scripts/validate.py

# Option-path verification against the official nixos-26.05 index.
if [ ! -f scripts/options.json.br ]; then
    echo "==> downloading nixos-26.05 options.json.br for option checks…"
    curl -sL "https://channels.nixos.org/nixos-26.05/options.json.br" \
        -o scripts/options.json.br
fi
python3 scripts/check_options.py

# Package-attribute verification against the official nixos-26.05 index.
if [ ! -f scripts/packages.json.br ]; then
    echo "==> downloading nixos-26.05 packages.json.br for package checks…"
    curl -sL "https://channels.nixos.org/nixos-26.05/packages.json.br" \
        -o scripts/packages.json.br
fi
python3 scripts/check_packages.py

# Home Manager option verification against the release-26.05 option
# manual (downloads and caches hm_*.html pages on first run).
python3 scripts/check_hm_options.py

# Unit tests for the Python daemons/tools (pure stdlib, no deps).
echo "==> aegisd unit tests…"
python3 -m unittest discover -s services/aegisd/tests -v
echo "==> aegis-audit unit tests…"
python3 -m unittest discover -s tools/aegis-audit/tests -v

if command -v nix >/dev/null 2>&1; then
    echo
    echo "==> nix found — running flake-level checks (this evaluates all targets)…"
    nix flake check --no-build
    echo "==> flake check passed."
else
    echo
    echo "note: nix not found — skipped 'nix flake check'."
    echo "      Structural checks above still cover syntax of all sources."
fi
