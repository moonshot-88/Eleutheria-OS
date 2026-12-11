import QtQuick
import QtQuick.Layouts
import Quickshell.Io

Item {
    id: root
    property bool active: false
    property var results: []
    property string provider: "System"
    property string status: "Search apps and system actions. Use web: for a direct web search."
    signal viewRequested(string view)
    signal closeRequested()

    function search() {
        ExperienceBackend.call(["spotlight", "query", searchInput.text], function(envelope) {
            if (envelope && envelope.ok) {
                results = envelope.data.results || [];
                provider = envelope.data.provider || "System";
                status = results.length + " result" + (results.length === 1 ? "" : "s") + " · " + provider;
                resultList.currentIndex = 0;
            } else {
                results = [];
                status = envelope ? envelope.error : "Search backend unavailable";
            }
        });
    }

    function activate(item) {
        if (!item)
            return;
        if (["wallpaper", "media", "rollback"].indexOf(item.action) >= 0) {
            viewRequested(item.action);
        } else if (item.command && item.command.length > 0) {
            launcher.command = item.command;
            launcher.running = true;
            closeRequested();
        } else {
            status = "This result has no executable action";
        }
    }

    Process { id: launcher; running: false }

    ColumnLayout {
        anchors.fill: parent
        spacing: 14

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 58
            radius: 16
            color: "#b909101a"
            border.width: searchInput.activeFocus ? 2 : 1
            border.color: searchInput.activeFocus ? "#a5b4fc" : "#35ffffff"
            TextInput {
                id: searchInput
                anchors.fill: parent
                anchors.margins: 18
                verticalAlignment: TextInput.AlignVCenter
                color: "#f3f4f6"
                selectedTextColor: "#0d0f14"
                selectionColor: "#a5b4fc"
                font.pixelSize: 18
                clip: true
                onTextChanged: queryTimer.restart()
                onAccepted: root.activate(resultList.currentItem ? resultList.currentItem.entry : null)
                Keys.onDownPressed: resultList.incrementCurrentIndex()
                Keys.onUpPressed: resultList.decrementCurrentIndex()
                Keys.onEscapePressed: root.closeRequested()
                Timer { id: queryTimer; interval: 220; repeat: false; onTriggered: root.search() }
            }
            Text {
                anchors.centerIn: parent
                visible: searchInput.text.length === 0
                text: "Where do you want to go?"
                color: "#737f95"
                font.pixelSize: 18
            }
        }

        Text { text: root.status; color: "#9ca3af"; font.pixelSize: 12 }

        ListView {
            id: resultList
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: root.results
            clip: true
            spacing: 6
            currentIndex: 0
            delegate: Rectangle {
                id: row
                required property var modelData
                required property int index
                property var entry: modelData
                width: resultList.width
                implicitHeight: 64
                radius: 12
                color: resultList.currentIndex === index ? "#38818cf8" : (rowHover.containsMouse ? "#18ffffff" : "transparent")
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 14
                    spacing: 4
                    Text {
                        width: parent.width
                        text: row.modelData.name || "Untitled"
                        color: "#f3f4f6"
                        font.pixelSize: 14
                        elide: Text.ElideRight
                    }
                    Text {
                        width: parent.width
                        text: row.modelData.comment || row.modelData.action || "Application"
                        color: "#9ca3af"
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }
                }
                HoverHandler { id: rowHover }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        resultList.currentIndex = index;
                        root.activate(row.entry);
                    }
                }
            }
        }
    }

    onActiveChanged: {
        if (active) {
            searchInput.forceActiveFocus();
            search();
        }
    }
    Component.onCompleted: if (active) { searchInput.forceActiveFocus(); search(); }
}
