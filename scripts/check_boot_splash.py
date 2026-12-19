#!/usr/bin/env python3
"""Static contracts for the EleutheriaOS boot splash and preflight gate."""
from __future__ import annotations

import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent


def _read(root: pathlib.Path, relative: pathlib.Path, errors: list[str]) -> str:
    path = root / relative
    try:
        return path.read_text(encoding="utf-8")
    except FileNotFoundError:
        errors.append(f"{relative.as_posix()}: required file is missing")
        return ""


def check_repository(root: pathlib.Path = ROOT) -> list[str]:
    errors: list[str] = []

    package = _read(root, pathlib.Path("pkgs/eleutheria-plymouth-theme/default.nix"), errors)
    for required in (
        "stdenvNoCC.mkDerivation",
        "python313Packages.pillow",
        "generate_assets.py",
        "background.png",
        "background-flash.png",
        "black.png",
        "glyph-",
        "eleutheria.plymouth",
        "eleutheria.script",
    ):
        if required not in package:
            errors.append(f"eleutheria-plymouth-theme/default.nix: missing {required}")

    script = _read(root, pathlib.Path("pkgs/eleutheria-plymouth-theme/eleutheria.script"), errors)
    for required in (
        "Plymouth.SetRefreshFunction",
        "Plymouth.SetUpdateStatusFunction",
        "INIT_DELAY",
        "REVEAL_DURATION",
        "MIN_BLACKOUT_DURATION",
        "FLASH_DURATION",
        "FAIL_DISPLAY_DURATION",
        "PREFLIGHT_START",
        "ALL_CLEAR",
        "PREFLIGHT_FAIL",
        "HANDOFF",
        "Image.Text",
        "EleutheriaOS",
    ):
        if required not in script:
            errors.append(f"eleutheria.script: missing {required}")

    module = _read(root, pathlib.Path("modules/boot/splash.nix"), errors)
    for required in (
        "eleutheria.boot.splash.enable",
        "eleutheria.boot.preflight.enable",
        "eleutheria.boot.preflight.checks.gpu",
        "eleutheria.boot.preflight.checks.firewall",
        "eleutheria.boot.preflight.checks.encryption",
        "eleutheria.boot.preflight.checks.units",
        "eleutheria.boot.preflight.strictMode",
        'boot.plymouth.theme = "eleutheria"',
        "boot.initrd.systemd.enable = true",
        "boot.consoleLogLevel = 0",
        "boot.initrd.verbose = false",
        '"quiet"',
        '"splash"',
        '"loglevel=3"',
        '"rd.systemd.show_status=false"',
        '"rd.udev.log_level=3"',
        '"udev.log_priority=3"',
        '"boot.shell_on_fail"',
        "systemd.services.eleutheria-preflight",
        'Type = "oneshot"',
        "display-manager.service",
        "plymouth-quit-wait.service",
        "getty@tty1.service",
        "local-fs.target",
        "systemd-udev-settle.service",
    ):
        if required not in module:
            errors.append(f"modules/boot/splash.nix: missing {required}")

    return errors


def main() -> int:
    errors = check_repository()
    if errors:
        print(f"FAIL — {len(errors)} boot splash contract regression(s):")
        for error in errors:
            print(f"  ✗ {error}")
        return 1
    print("PASS — boot splash static contracts.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
