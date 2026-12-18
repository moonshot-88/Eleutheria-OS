// EleutheriaOS settings. The Antivirus page reports absence, not protection.
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root
    signal closeRequested()

    color: "#f00d0f14"
    border.width: 1
    border.color: "#45a5b4fc"

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 22
        spacing: 20

        RowLayout {
            Layout.fillWidth: true
            Text {
                text: "Settings"
                color: "#f3f4f6"
                font.pixelSize: 26
                font.weight: Font.DemiBold
            }
            Item { Layout.fillWidth: true }
            Rectangle {
                implicitWidth: 76
                implicitHeight: 34
                color: closeHover.hovered ? "#35ffffff" : "transparent"
                Text { anchors.centerIn: parent; text: "Close"; color: "#e5e7eb"; font.pixelSize: 12 }
                HoverHandler { id: closeHover }
                MouseArea { anchors.fill: parent; onClicked: root.closeRequested() }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 24

            Rectangle {
                Layout.preferredWidth: 170
                Layout.fillHeight: true
                color: "#151922"
                border.width: 1
                border.color: "#28ffffff"
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 42
                        color: "#30818cf8"
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.margins: 12
                            text: "Antivirus"
                            color: "#ffffff"
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                        }
                    }
                    Item { Layout.fillHeight: true }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 16
                Text {
                    text: "Antivirus"
                    color: "#f3f4f6"
                    font.pixelSize: 22
                    font.weight: Font.DemiBold
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 64
                    color: "#25f87171"
                    border.width: 1
                    border.color: "#f87171"
                    Text {
                        anchors.centerIn: parent
                        text: "Not installed — no protection active."
                        color: "#fecaca"
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: "EleutheriaOS currently ships no antivirus engine."
                    color: "#e5e7eb"
                    font.pixelSize: 14
                    wrapMode: Text.Wrap
                }
                Text {
                    Layout.fillWidth: true
                    text: "Scanning and real-time protection are planned for a later version."
                    color: "#9ca3af"
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                }
                Item { Layout.fillHeight: true }
            }
        }
    }
}
