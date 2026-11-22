// Clock — local widget, no backend. Format from the layout spec.
import QtQuick

Text {
    id: clock
    property var spec: ({})

    color: LayoutDoc.t("fg", "#e5e7eb")
    font.family: LayoutDoc.t("monoFamily", "JetBrainsMono Nerd Font")
    font.pixelSize: LayoutDoc.t("fontSize", 12)

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            clock.text = Qt.formatDateTime(
                new Date(), clock.spec.format || "HH:mm");
        }
    }
}
