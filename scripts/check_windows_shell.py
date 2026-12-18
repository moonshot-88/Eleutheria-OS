#!/usr/bin/env python3
"""Static safety and honesty contracts for the Windows-style shell."""
from __future__ import annotations

import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
QML_DIR = pathlib.Path("dotfiles/quickshell")


def _read(root: pathlib.Path, relative: pathlib.Path, errors: list[str]) -> str:
    path = root / relative
    try:
        return path.read_text(encoding="utf-8")
    except FileNotFoundError:
        errors.append(f"{relative.as_posix()}: required file is missing")
        return ""


def check_repository(root: pathlib.Path = ROOT) -> list[str]:
    errors: list[str] = []
    launcher = _read(root, QML_DIR / "AppLauncher.qml", errors)
    if '"gtk-launch", desktopId' not in launcher:
        errors.append("AppLauncher.qml: desktop IDs must use gtk-launch argv")
    if '"sh", "-c"' in launcher:
        errors.append("AppLauncher.qml: shell interpolation is forbidden")

    settings = _read(root, QML_DIR / "SettingsPanel.qml", errors)
    if "Not installed — no protection active." not in settings:
        errors.append("SettingsPanel.qml: exact antivirus absence state is required")
    for forbidden in ("Scan now", "Real-time protection", "Threat history", "Exclusions"):
        if forbidden in settings:
            errors.append(f"SettingsPanel.qml: unsupported control/copy: {forbidden}")

    start = _read(root, QML_DIR / "StartMenu.qml", errors)
    for required in (
        '["apps", "list"]',
        '"systemctl", "suspend"',
        '"systemctl", "reboot"',
        '"systemctl", "poweroff"',
    ):
        if required not in start:
            errors.append(f"StartMenu.qml: missing {required}")
    return errors


def main() -> int:
    errors = check_repository()
    if errors:
        print(f"FAIL — {len(errors)} Windows shell contract regression(s):")
        for error in errors:
            print(f"  ✗ {error}")
        return 1
    print("PASS — Windows shell static contracts.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
