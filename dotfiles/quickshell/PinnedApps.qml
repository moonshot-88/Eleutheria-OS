// PinnedApps — dock pins, one button per line of the pins file
// (same file nwg-dock uses, so both shells share pins). Click launches
// via hyprctl dispatch exec.
// spec: { pinsFile: "~/.cache/nwg-dock-pinned" }
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

RowLayout {
    id: pins
    property var spec: ({})
    spacing: 4

    property var apps: []

    function expand(path) {
        var home = Quickshell.env("HOME");
        return path.replace(/^~/, home);
    }

    FileView {
        id: pinsFile
        path: pins.expand(pins.spec.pinsFile || "~/.cache/nwg-dock-pinned")
        watchChanges: true
        onLoaded: parsePins()
        onFileChanged: Qt.callLater(parsePins)

        function parsePins() {
            var lines = pinsFile.text().split("\n");
            var out = [];
            for (var i = 0; i < lines.length; i++) {
                var line = lines[i].trim();
                if (line.length > 0)
                    out.push(line);
            }
            pins.apps = out;
        }
    }

    Process {
        id: dispatch
        running: false
    }

    Repeater {
        model: pins.apps

        delegate: Rectangle {
            property string appId: modelData
            implicitWidth: 40
            implicitHeight: 40
            radius: 8
            color: hover.hovered ? LayoutDoc.t("bg2", "#1f2430")
                                       : "transparent"

            Text {
                anchors.centerIn: parent
                // Icon-theme lookup when available, first letter as the
                // honest fallback — a wrong icon is worse than a letter.
                text: appId.charAt(0).toUpperCase()
                color: LayoutDoc.t("accentSoft", "#a5b4fc")
                font.pixelSize: 18
                font.bold: true
            }

            HoverHandler { id: hover }
            TapHandler {
                onTapped: {
                    dispatch.command = ["hyprctl", "dispatch", "exec", appId];
                    dispatch.running = true;
                }
            }

            ToolTip.text: appId
            ToolTip.visible: hover.hovered
            ToolTip.delay: 400
        }
    }
}
