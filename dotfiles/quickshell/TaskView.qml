// Real workspace/window switcher. No synthetic previews or fake clients.
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root
    property bool active: false
    signal closeRequested()

    color: "#f00d0f14"
    border.width: 1
    border.color: "#45a5b4fc"

    function clientsForWorkspace(workspaceId) {
        var matches = [];
        for (var i = 0; i < HyprClients.clients.length; i++) {
            if (HyprClients.clients[i].workspaceId === workspaceId)
                matches.push(HyprClients.clients[i]);
        }
        return matches;
    }

    onActiveChanged: if (active) HyprClients.refresh()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 20
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            Text { text: "Task View"; color: "#f3f4f6"; font.pixelSize: 26; font.weight: Font.DemiBold }
            Item { Layout.fillWidth: true }
            Rectangle {
                implicitWidth: 72; implicitHeight: 34
                color: closeHover.hovered ? "#35ffffff" : "transparent"
                Text { anchors.centerIn: parent; text: "Close"; color: "#e5e7eb"; font.pixelSize: 12 }
                HoverHandler { id: closeHover }
                MouseArea { anchors.fill: parent; onClicked: root.closeRequested() }
            }
        }

        ListView {
            id: workspaceTabs
            Layout.fillWidth: true
            Layout.preferredHeight: 44
            orientation: ListView.Horizontal
            spacing: 8
            model: HyprClients.workspaces
            delegate: Rectangle {
                required property var modelData
                width: 116
                height: workspaceTabs.height
                color: HyprClients.activeWorkspace === modelData.id ? "#40818cf8" : "#181d27"
                border.width: 1
                border.color: HyprClients.activeWorkspace === modelData.id ? "#a5b4fc" : "#25ffffff"
                Text {
                    anchors.centerIn: parent
                    text: modelData.name
                    color: "#f3f4f6"
                    font.pixelSize: 12
                }
                MouseArea { anchors.fill: parent; onClicked: HyprClients.switchWorkspace(modelData.id) }
            }
        }

        Text {
            visible: HyprClients.status.length > 0
            Layout.fillWidth: true
            text: HyprClients.status
            color: "#fbbf24"
            font.pixelSize: 12
            wrapMode: Text.Wrap
        }

        ListView {
            id: workspaceList
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 12
            model: HyprClients.workspaces
            delegate: Rectangle {
                id: workspaceCard
                required property var modelData
                property var workspaceClients: root.clientsForWorkspace(modelData.id)
                width: workspaceList.width
                implicitHeight: workspaceContent.implicitHeight + 24
                color: "#11161f"
                border.width: 1
                border.color: "#25ffffff"

                Column {
                    id: workspaceContent
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 12
                    spacing: 8
                    Text {
                        text: "Workspace " + workspaceCard.modelData.name
                        color: "#a5b4fc"
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                    }
                    Text {
                        visible: workspaceCard.workspaceClients.length === 0
                        text: "No open windows"
                        color: "#737f95"
                        font.pixelSize: 12
                    }
                    Repeater {
                        model: workspaceCard.workspaceClients
                        delegate: Rectangle {
                            required property var modelData
                            width: workspaceContent.width
                            implicitHeight: 54
                            color: clientHover.hovered ? "#28a5b4fc" : "#1b2230"
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.margins: 10
                                spacing: 3
                                Text { width: parent.width; text: modelData.title; color: "#f3f4f6"; font.pixelSize: 13; elide: Text.ElideRight }
                                Text { width: parent.width; text: modelData.appClass + "  ·  " + modelData.address; color: "#9ca3af"; font.pixelSize: 10; elide: Text.ElideRight }
                            }
                            HoverHandler { id: clientHover }
                            MouseArea {
                                anchors.fill: parent
                                onClicked: {
                                    HyprClients.focusClient(modelData.address);
                                    root.closeRequested();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
