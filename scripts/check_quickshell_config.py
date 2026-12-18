#!/usr/bin/env python3
"""Static regressions for the local Quickshell QML directory module."""
from __future__ import annotations

import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
QML_DIR = pathlib.Path("dotfiles/quickshell")


def check_repository(root: pathlib.Path = ROOT) -> list[str]:
    directory = root / QML_DIR
    errors: list[str] = []
    declarations: dict[str, tuple[str, str]] = {}
    for number, raw in enumerate((directory / "qmldir").read_text(encoding="utf-8").splitlines(), 1):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        fields = line.split()
        if fields[0] == "singleton" and len(fields) == 4:
            declarations[fields[1]] = ("singleton", fields[3])
        elif len(fields) == 2:
            declarations[fields[0]] = ("object", fields[1])
        else:
            errors.append(f"{QML_DIR}/qmldir:{number}: invalid declaration")

    for path in sorted(directory.glob("*.qml")):
        if path.name == "shell.qml":
            continue
        text = path.read_text(encoding="utf-8")
        expected_kind = "singleton" if "pragma Singleton" in text else "object"
        actual = declarations.get(path.stem)
        if actual != (expected_kind, path.name):
            errors.append(
                f"{QML_DIR}/qmldir: {path.stem} needs a {expected_kind} declaration for {path.name}"
            )

    for path in directory.glob("*.qml"):
        text = path.read_text(encoding="utf-8")
        if "IpcHandler" in text and "import Quickshell.Io" not in text:
            errors.append(f"{QML_DIR}/{path.name}: IpcHandler requires import Quickshell.Io")
    return errors


def main() -> int:
    errors = check_repository()
    if errors:
        print(f"FAIL — {len(errors)} Quickshell module regression(s):")
        for error in errors:
            print(f"  ✗ {error}")
        return 1
    print("PASS — Quickshell directory declarations and imports are complete.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
