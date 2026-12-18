// Fixed-action Windows-shell taskbar button. Actions come from the layout
// schema but are restricted to the four surfaces owned by WindowsShell.
import QtQuick
import Quickshell.Io

Rectangle {
    id: button
    property var spec: ({})

    implicitWidth: labelItem.implicitWidth + 18
    implicitHeight: 32
    radius: 3
    color: hover.hovered ? LayoutDoc.t("bg2", "#1f2430") : "transparent"

    Text {
        id: labelItem
        anchors.centerIn: parent
        text: button.spec.icon ? (button.spec.icon + " " + (button.spec.label || ""))
                               : (button.spec.label || "")
        color: LayoutDoc.t("fg", "#e5e7eb")
        font.pixelSize: LayoutDoc.t("fontSize", 12)
        font.weight: button.spec.action === "start" ? Font.DemiBold : Font.Normal
    }

    Process { id: launcher; running: false }
    HoverHandler { id: hover }
    TapHandler {
        onTapped: {
            if (["start", "search", "taskview", "settings"].indexOf(button.spec.action) < 0)
                return;
            launcher.command = ["qs", "-c", "aegis", "ipc", "call", "--", "windows", "toggle", spec.action];
            launcher.running = true;
        }
    }
}
