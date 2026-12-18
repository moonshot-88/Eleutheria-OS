// Tray — StatusNotifierItem system tray via Quickshell's SystemTray
// service. Items render at 16px; left click activates, right click opens
// the item's own menu where the host app provides one.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray

RowLayout {
    id: trayRoot
    spacing: 4

    Repeater {
        model: SystemTray.items

        delegate: Item {
            id: trayItem
            implicitWidth: 20
            implicitHeight: 20

            required property var modelData

            Image {
                anchors.centerIn: parent
                width: 16
                height: 16
                source: trayItem.modelData.icon || ""
                fillMode: Image.PreserveAspectFit
                smooth: true
            }

            TapHandler {
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onTapped: function (eventPoint, button) {
                    if (button === Qt.RightButton) {
                        if (trayItem.modelData.hasMenu
                                && trayItem.modelData.menu)
                            trayItem.modelData.display(trayRoot,
                                                       eventPoint.x,
                                                       eventPoint.y);
                    } else {
                        trayItem.modelData.activate();
                    }
                }
            }

            ToolTip.text: trayItem.modelData.tooltipTitle
                          || trayItem.modelData.title || ""
            ToolTip.visible: hover.hovered
            ToolTip.delay: 400
            HoverHandler { id: hover }
        }
    }
}
