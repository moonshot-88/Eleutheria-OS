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
        if "ToolTip." in text and "import QtQuick.Controls" not in text:
            errors.append(f"{QML_DIR}/{path.name}: ToolTip requires import QtQuick.Controls")
        if "wrap: Text.Wrap" in text:
            errors.append(f"{QML_DIR}/{path.name}: Text uses wrapMode, not the non-existent wrap property")
        if "containsMouse" in text:
            errors.append(f"{QML_DIR}/{path.name}: HoverHandler exposes hovered, not MouseArea.containsMouse")

    rpc_widget = (directory / "RpcWidget.qml").read_text(encoding="utf-8")
    if "property var data:" in rpc_widget or "root.data" in rpc_widget:
        errors.append(
            f"{QML_DIR}/RpcWidget.qml: RPC payloads must use response; Item.data is QML's built-in content property"
        )
    if "property var response: null" not in rpc_widget:
        errors.append(f"{QML_DIR}/RpcWidget.qml: declare a null RPC response property")
    for component in ("telemetryComp", "audioComp", "vpnComp", "killswitchComp", "procsComp"):
        if f"id: {component}" not in rpc_widget:
            errors.append(f"{QML_DIR}/RpcWidget.qml: missing schema-specific {component}")
    if "function detailComponent()" not in rpc_widget or "sourceComponent: root.detailComponent()" not in rpc_widget:
        errors.append(
            f"{QML_DIR}/RpcWidget.qml: instantiate only the renderer matching the current RPC schema"
        )
    if "detailColumn.implicit" in rpc_widget:
        errors.append(f"{QML_DIR}/RpcWidget.qml: Component-local detailColumn ids are out of scope")
    if "property int detailImplicitHeight:" not in rpc_widget:
        errors.append(f"{QML_DIR}/RpcWidget.qml: expose detail dimensions through root properties")

    shell = (directory / "shell.qml").read_text(encoding="utf-8")
    if "Repeater {" in shell:
        errors.append(f"{QML_DIR}/shell.qml: PanelWindow zones require Variants, not an Item-only Repeater")
    if "delegate: Scope {" not in shell or "required property var modelData" not in shell:
        errors.append(f"{QML_DIR}/shell.qml: each screen needs a Scope with a declared modelData property")
    zone = (directory / "Zone.qml").read_text(encoding="utf-8")
    if "required property string modelData" not in zone or "zoneName: modelData" not in zone:
        errors.append(f"{QML_DIR}/Zone.qml: Variants requires a declared modelData property on the zone delegate")
    if "delegate: WidgetLoader {\n                    required property var modelData" not in zone:
        errors.append(f"{QML_DIR}/Zone.qml: widget delegates must shadow the zone's modelData with their own modelData")
    ipc_roots = (root / "dotfiles", root / "docs", root / "scripts/shell-zone-toggle.sh")
    for ipc_root in ipc_roots:
        paths = [ipc_root] if ipc_root.is_file() else sorted(ipc_root.rglob("*"))
        for path in paths:
            if not path.is_file() or path.suffix not in {".conf", ".json", ".md", ".qml", ".sh"}:
                continue
            text = path.read_text(encoding="utf-8")
            for number, line in enumerate(text.splitlines(), 1):
                if "ipc call" in line and "ipc call --" not in line:
                    errors.append(
                        f"{path.relative_to(root).as_posix()}:{number}: Quickshell IPC requires -- before target arguments"
                    )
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
