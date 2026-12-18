// AuditScore — privacy score pill fed by `aegis-audit --json`
// (kind: exec-json). Click re-runs the audit.
// spec: { exec, poll_ms, icon }
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io

Rectangle {
    id: root
    property var spec: ({})

    implicitWidth: row.implicitWidth + 16
    implicitHeight: 22
    radius: 6
    color: "transparent"

    property int score: -1
    property string grade: "?"

    function refresh() {
        proc.running = true;
    }

    Timer {
        interval: Math.max(5000, root.spec.poll_ms || 30000)
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    Process {
        id: proc
        command: ["sh", "-c", root.spec.exec || "aegis-audit --json"]
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var doc = JSON.parse(this.text);
                    root.score = doc.score;
                    root.grade = doc.grade;
                } catch (err) {}
            }
        }
    }

    function scoreColor() {
        if (root.score < 0)
            return LayoutDoc.t("dim", "#9ca3af");
        if (root.score >= 90)
            return LayoutDoc.t("good", "#34d399");
        if (root.score >= 60)
            return LayoutDoc.t("warn", "#fbbf24");
        return LayoutDoc.t("bad", "#f87171");
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6

        Text {
            text: (root.spec.icon || "") + " " +
                  (root.score < 0 ? "auditing…"
                                  : root.score + " " + root.grade)
            color: root.scoreColor()
            font.pixelSize: LayoutDoc.t("fontSize", 12)
            font.bold: true
        }
    }

    TapHandler { onTapped: root.refresh() }

    ToolTip.text: "AegisOS privacy score — click to re-audit"
    ToolTip.visible: hover.hovered
    ToolTip.delay: 400
    HoverHandler { id: hover }
}
