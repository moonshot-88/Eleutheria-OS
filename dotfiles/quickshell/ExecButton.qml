// ExecButton — generic launcher button (osMenu, launcher, showDesktop).
// spec: { label, icon, exec }
import QtQuick
import Quickshell.Io

Rectangle {
    id: btn
    property var spec: ({})

    implicitWidth: labelItem.implicitWidth + 16
    implicitHeight: 22
    radius: 6
    color: hover.containsMouse ? LayoutDoc.t("bg2", "#1f2430")
                               : "transparent"

    Text {
        id: labelItem
        anchors.centerIn: parent
        text: btn.spec.icon ? (btn.spec.icon + " " + (btn.spec.label || ""))
                            : (btn.spec.label || "")
        color: LayoutDoc.t("fg", "#e5e7eb")
        font.pixelSize: LayoutDoc.t("fontSize", 12)
    }

    Process {
        id: launcher
        running: false
    }

    HoverHandler { id: hover }
    TapHandler {
        onTapped: {
            if (btn.spec.exec) {
                launcher.command = ["sh", "-c", btn.spec.exec];
                launcher.running = true;
            }
        }
    }
}
