// HyprSource — Hyprland-native widgets fed by `hyprctl -j` (no aegisd
// involvement): workspace dots (click to switch) and the active-window
// title. spec: { source: "workspaces"|"activewindow", poll_ms, maxLength }
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

Item {
    id: root
    property var spec: ({})

    implicitWidth: isWorkspaces ? dotsRow.implicitWidth
                                : titleText.implicitWidth
    implicitHeight: isWorkspaces ? 22 : titleText.implicitHeight

    property bool isWorkspaces: (spec.source || "workspaces") === "workspaces"
    property var workspaces: []
    property int activeWs: 1
    property string activeTitle: ""

    function refresh() {
        if (isWorkspaces) {
            wsProc.running = true;
            activeProc.running = true;
        } else {
            winProc.running = true;
        }
    }

    Timer {
        interval: Math.max(300, root.spec.poll_ms || 800)
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Process {
        id: wsProc
        command: ["hyprctl", "-j", "workspaces"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var list = JSON.parse(this.text);
                    var ids = [];
                    for (var i = 0; i < list.length; i++)
                        if (list[i].id > 0)
                            ids.push(list[i].id);
                    root.workspaces = ids.sort(function (a, b) { return a - b; });
                } catch (err) {}
            }
        }
    }

    Process {
        id: activeProc
        command: ["hyprctl", "-j", "activeworkspace"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.activeWs = JSON.parse(this.text).id;
                } catch (err) {}
            }
        }
    }

    Process {
        id: winProc
        command: ["hyprctl", "-j", "activewindow"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var win = JSON.parse(this.text);
                    root.activeTitle = win.title || "";
                } catch (err) {
                    root.activeTitle = "";
                }
            }
        }
    }

    Process {
        id: dispatch
        running: false
    }

    // ---- workspaces: numbered dots ---------------------------------------
    RowLayout {
        id: dotsRow
        visible: root.isWorkspaces
        spacing: 3

        Repeater {
            model: 10

            delegate: Rectangle {
                property int wsId: index + 1
                property bool occupied: root.workspaces.indexOf(wsId) !== -1
                implicitWidth: 20
                implicitHeight: 20
                radius: 5
                color: wsId === root.activeWs
                       ? LayoutDoc.t("accent", "#818cf8")
                       : (occupied ? LayoutDoc.t("bg2", "#1f2430")
                                   : "transparent")
                border.color: LayoutDoc.t("bg2", "#1f2430")
                border.width: 1

                Text {
                    anchors.centerIn: parent
                    text: wsId
                    color: wsId === root.activeWs
                           ? LayoutDoc.t("bg0", "#0d0f14")
                           : (occupied ? LayoutDoc.t("fg", "#e5e7eb")
                                       : LayoutDoc.t("dim", "#9ca3af"))
                    font.pixelSize: 11
                }

                TapHandler {
                    onTapped: {
                        dispatch.command = ["hyprctl", "dispatch",
                                            "workspace", String(wsId)];
                        dispatch.running = true;
                    }
                }
            }
        }
    }

    // ---- active window title ---------------------------------------------
    Text {
        id: titleText
        visible: !root.isWorkspaces
        text: {
            var t = root.activeTitle;
            var cap = root.spec.maxLength || 48;
            return t.length > cap ? t.slice(0, cap - 1) + "…" : t;
        }
        color: LayoutDoc.t("dim", "#9ca3af")
        font.pixelSize: LayoutDoc.t("fontSize", 12)
        elide: Text.ElideRight
    }
}
