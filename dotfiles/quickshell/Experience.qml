import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: root
    property string view: "spotlight"
    property var panel: null

    visible: false
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }

    function show(name) {
        view = name || "spotlight";
        visible = true;
    }
    function toggle(name) {
        if (visible && view === name)
            visible = false;
        else
            show(name);
    }
    function hide() { visible = false; }

    Rectangle {
        anchors.fill: parent
        color: "#8005070b"
        MouseArea { anchors.fill: parent; onClicked: root.hide() }
    }

    Rectangle {
        id: glass
        anchors.centerIn: parent
        width: Math.min(820, parent.width - 64)
        height: Math.min(620, parent.height - 64)
        radius: 24
        focus: root.visible
        Keys.onEscapePressed: root.hide()
        color: "#e6111520"
        border.width: 1
        border.color: "#55a5b4fc"
        clip: true
        MouseArea { anchors.fill: parent }

        Rectangle {
            width: 240; height: 240
            x: parent.width - 100; y: -110
            radius: 120; color: "#22818cf8"
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 24
            spacing: 16

            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: "ELEUTHERIA"
                    color: "#a5b4fc"
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                    font.letterSpacing: 3
                }
                Item { Layout.fillWidth: true }
                Repeater {
                    model: [
                        { "id": "spotlight", "label": "Search" },
                        { "id": "media", "label": "Media" },
                        { "id": "wallpaper", "label": "Wallpaper" },
                        { "id": "rollback", "label": "Generations" }
                    ]
                    delegate: Rectangle {
                        required property var modelData
                        implicitWidth: tabText.implicitWidth + 22
                        implicitHeight: 32
                        radius: 10
                        color: root.view === modelData.id ? "#40818cf8" : (tabHover.hovered ? "#25ffffff" : "transparent")
                        Text {
                            id: tabText
                            anchors.centerIn: parent
                            text: modelData.label
                            color: root.view === modelData.id ? "#ffffff" : "#a8b0c2"
                            font.pixelSize: 12
                        }
                        HoverHandler { id: tabHover }
                        MouseArea { anchors.fill: parent; onClicked: root.show(modelData.id) }
                    }
                }
                Rectangle {
                    implicitWidth: 32; implicitHeight: 32; radius: 10
                    color: closeHover.hovered ? "#40f87171" : "transparent"
                    Text { anchors.centerIn: parent; text: "×"; color: "#e5e7eb"; font.pixelSize: 22 }
                    HoverHandler { id: closeHover }
                    MouseArea { anchors.fill: parent; onClicked: root.hide() }
                }
            }

            Loader {
                id: panelLoader
                Layout.fillWidth: true
                Layout.fillHeight: true
                sourceComponent: root.view === "media" ? mediaComponent
                               : root.view === "wallpaper" ? wallpaperComponent
                               : root.view === "rollback" ? rollbackComponent
                               : spotlightComponent
                onLoaded: {
                    root.panel = item;
                    item.active = Qt.binding(function() { return root.visible; });
                    if (item.viewRequested)
                        item.viewRequested.connect(root.show);
                    if (item.closeRequested)
                        item.closeRequested.connect(root.hide);
                }
            }
        }
    }

    Component { id: spotlightComponent; SpotlightPanel {} }
    Component { id: mediaComponent; MediaPanel {} }
    Component { id: wallpaperComponent; WallpaperPanel {} }
    Component { id: rollbackComponent; RollbackPanel {} }
}
