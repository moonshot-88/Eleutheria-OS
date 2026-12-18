// ---------------------------------------------------------------------------
// Zone — one relocatable panel (top bar, dock, control center, drawer).
// Geometry comes entirely from its entry in shell-layout.json:
//   edge: top|bottom|left|right   height|width   visible   floating
//   exclusive   marginBottom   widgets: [ ... ]
// ---------------------------------------------------------------------------
import QtQuick
import QtQuick.Layouts
import Quickshell

PanelWindow {
    id: zone

    required property string modelData
    property string zoneName: modelData
    property var cfg: (LayoutDoc.doc.zones || {})[zoneName] || ({})

    // Runtime visibility: starts from the layout, toggled via IPC.
    property bool active: (cfg.visible !== undefined) ? cfg.visible : true

    property string edge: cfg.edge || "top"
    property bool floating: cfg.floating === true

    visible: active
    color: "transparent"

    anchors {
        top: edge === "top" || edge === "left" || edge === "right"
        bottom: edge === "bottom" || edge === "left" || edge === "right"
        left: edge !== "right"
        right: edge !== "left"
    }

    implicitHeight: (edge === "top" || edge === "bottom")
                    ? (cfg.height || 28) + (floating ? 2 * (cfg.marginBottom || 8) : 0)
                    : 0
    implicitWidth: (edge === "left" || edge === "right")
                   ? (cfg.width || 320)
                   : 0

    exclusiveZone: (cfg.exclusive === true && !floating
                    && (edge === "top" || edge === "bottom"))
                   ? (cfg.height || 28)
                   : 0

    margins {
        bottom: (edge === "bottom" && zone.floating) ? (cfg.marginBottom || 8) : 0
        top: (edge === "top" && zone.floating) ? (cfg.marginBottom || 8) : 0
    }

    Component.onCompleted: ZoneRegistry.register(zoneName, zone)
    Component.onDestruction: ZoneRegistry.unregister(zoneName)

    // Panel body — a solid bar, or a centered floating pill.
    Rectangle {
        anchors {
            fill: parent
            margins: zone.floating ? (cfg.marginBottom || 8) : 0
            horizontalCenter: parent.horizontalCenter
        }
        width: zone.floating
               ? Math.min(parent.width - 24, contentRow.implicitWidth + 24)
               : parent.width

        radius: zone.floating ? LayoutDoc.t("radius", 10) : 0
        color: LayoutDoc.t("bg1", "#161922")
        opacity: LayoutDoc.t("bgAlpha", 0.86)
        border.color: LayoutDoc.t("bg2", "#1f2430")
        border.width: 1

        RowLayout {
            id: contentRow
            anchors {
                fill: parent
                leftMargin: 10
                rightMargin: 10
            }
            spacing: 6

            Repeater {
                model: zone.cfg.widgets || []

                delegate: WidgetLoader {
                    required property var modelData
                    widgetId: modelData
                    zoneEdge: zone.edge
                    zoneHeight: zone.cfg.height || 28
                    Layout.fillWidth: modelData === "spacer"
                                      || modelData === "windowTitle"
                }
            }
        }
    }
}
