// Owner of Windows-style overlay visibility, focus and view switching.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: root
    property string view: "start"

    visible: false
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }

    function show(name) {
        if (["start", "search", "taskview", "settings"].indexOf(name) < 0)
            return;
        view = name;
        visible = true;
    }

    function toggle(name) {
        if (visible && view === name)
            hide();
        else
            show(name);
    }

    function hide() {
        visible = false;
    }

    Item {
        anchors.fill: parent
        focus: root.visible
        Keys.onEscapePressed: root.hide()

        Rectangle {
            anchors.fill: parent
            color: root.view === "start" ? "transparent" : "#65000000"
            MouseArea { anchors.fill: parent; onClicked: root.hide() }
        }

        Item {
            id: startHost
            visible: root.view === "start"
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.leftMargin: 10
            anchors.bottomMargin: 54
            width: Math.min(500, parent.width - 20)
            height: Math.min(700, parent.height - 108)
            MouseArea { anchors.fill: parent }
            StartMenu {
                anchors.fill: parent
                active: root.visible && root.view === "start"
                onCloseRequested: root.hide()
                onViewRequested: function(name) { root.show(name); }
            }
        }

        Item {
            visible: root.view === "search"
            anchors.centerIn: parent
            width: Math.min(580, parent.width - 40)
            height: Math.min(310, parent.height - 80)
            MouseArea { anchors.fill: parent }
            WipPanel {
                anchors.fill: parent
                title: "Search"
                explanation: "Local-LLM and system-wide search integration are not connected yet."
                onCloseRequested: root.hide()
            }
        }

        Item {
            visible: root.view === "taskview"
            anchors.centerIn: parent
            width: Math.min(960, parent.width - 48)
            height: Math.min(600, parent.height - 80)
            MouseArea { anchors.fill: parent }
            TaskView {
                anchors.fill: parent
                active: root.visible && root.view === "taskview"
                onCloseRequested: root.hide()
            }
        }

        Item {
            visible: root.view === "settings"
            anchors.centerIn: parent
            width: Math.min(800, parent.width - 48)
            height: Math.min(500, parent.height - 80)
            MouseArea { anchors.fill: parent }
            SettingsPanel {
                anchors.fill: parent
                onCloseRequested: root.hide()
            }
        }
    }
}
