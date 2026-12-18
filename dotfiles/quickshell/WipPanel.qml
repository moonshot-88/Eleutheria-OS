// Reusable unfinished-feature surface. It never simulates a working backend.
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root
    property string title: "Search"
    property string explanation: "Local-LLM and system-wide search integration are not connected yet."
    signal closeRequested()

    color: "#000000"
    border.width: 1
    border.color: "#35ffffff"

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(parent.width - 48, 560)
        spacing: 18

        Text {
            Layout.fillWidth: true
            text: root.title
            color: "#f3f4f6"
            font.pixelSize: 28
            font.weight: Font.DemiBold
        }
        Rectangle {
            Layout.preferredWidth: statusText.implicitWidth + 20
            implicitHeight: 30
            color: "#25fbbf24"
            border.width: 1
            border.color: "#fbbf24"
            Text {
                id: statusText
                anchors.centerIn: parent
                text: "IN PROGRESS"
                color: "#fbbf24"
                font.pixelSize: 11
                font.bold: true
                font.letterSpacing: 2
            }
        }
        Text {
            Layout.fillWidth: true
            text: root.explanation
            color: "#d1d5db"
            font.pixelSize: 14
            wrapMode: Text.Wrap
        }
        Rectangle {
            Layout.preferredWidth: 112
            implicitHeight: 38
            color: closeHover.hovered ? "#35ffffff" : "#18ffffff"
            border.width: 1
            border.color: "#45ffffff"
            Text { anchors.centerIn: parent; text: "Close"; color: "#ffffff"; font.pixelSize: 13 }
            HoverHandler { id: closeHover }
            MouseArea { anchors.fill: parent; onClicked: root.closeRequested() }
        }
    }
}
