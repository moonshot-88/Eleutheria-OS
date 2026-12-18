import QtQuick
import QtQuick.Layouts

Item {
    id: root
    property bool active: false
    property var generations: []
    property int selectedGeneration: 0
    property string status: "Rollback changes the next boot, not the running system. Reboot to enter it."
    property bool busy: false

    function refresh() {
        busy = true;
        ExperienceBackend.call(["generations", "list"], function(envelope) {
            busy = false;
            if (envelope && envelope.ok) {
                generations = envelope.data.generations || [];
                status = generations.length + " boot generation" + (generations.length === 1 ? "" : "s") + " found";
            } else {
                generations = [];
                status = envelope ? envelope.error : "Generation backend unavailable";
            }
        });
    }

    function rollback() {
        if (busy || selectedGeneration <= 0 || confirmation.text !== String(selectedGeneration))
            return;
        busy = true;
        status = "Requesting administrator authorization…";
        ExperienceBackend.call(["generations", "rollback", String(selectedGeneration), "--confirm"], function(envelope) {
            busy = false;
            if (envelope && envelope.ok) {
                status = envelope.data.message + ". Reboot when you are ready.";
                confirmation.text = "";
                refresh();
            } else {
                status = envelope ? envelope.error : "Rollback failed";
            }
        });
    }

    onActiveChanged: if (active) refresh()
    Component.onCompleted: if (active) refresh()

    RowLayout {
        anchors.fill: parent
        spacing: 18
        ListView {
            id: generationList
            Layout.preferredWidth: 260
            Layout.fillHeight: true
            model: root.generations
            clip: true
            spacing: 7
            delegate: Rectangle {
                required property var modelData
                width: generationList.width
                implicitHeight: 66
                radius: 12
                color: root.selectedGeneration === modelData.number ? "#43818cf8" : "#25131b28"
                border.width: modelData.current ? 1 : 0
                border.color: "#34d399"
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left; anchors.margins: 14
                    spacing: 4
                    Text { text: "Generation " + modelData.number + (modelData.current ? " · current" : ""); color: "#f3f4f6"; font.pixelSize: 14 }
                    Text { text: modelData.created || "Date unavailable"; color: "#8f9bb0"; font.pixelSize: 10 }
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        root.selectedGeneration = modelData.number;
                        confirmation.text = "";
                        root.status = "Selected generation " + modelData.number + ". Type its number to arm rollback.";
                    }
                }
            }
            Text {
                anchors.centerIn: parent
                visible: root.generations.length === 0 && !root.busy
                width: parent.width - 30
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
                text: "No installed NixOS generations found. This is normal in a temporary live session."
                color: "#8f9bb0"
            }
        }

        ColumnLayout {
            Layout.fillWidth: true; Layout.fillHeight: true
            spacing: 14
            Text { text: "A safe way back"; color: "#f3f4f6"; font.pixelSize: 24; font.weight: Font.DemiBold }
            Text {
                Layout.fillWidth: true
                text: "EleutheriaOS keeps previous system states. Choose an exact generation; the command runs through pkexec and only sets the boot default."
                color: "#aeb7c8"; font.pixelSize: 13; wrapMode: Text.Wrap
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 112
                radius: 14; color: "#30fbbf24"; border.width: 1; border.color: "#55fbbf24"
                Text {
                    anchors.fill: parent; anchors.margins: 14
                    text: selectedGeneration > 0
                          ? "Selected: " + selectedGeneration + "\n\nType " + selectedGeneration + " below to confirm. Nothing changes without administrator authorization."
                          : "Select a generation on the left first. Your running session is not replaced immediately."
                    color: "#fde68a"; font.pixelSize: 13; wrapMode: Text.Wrap
                }
            }
            Text { text: "Type the generation number"; color: "#9ca3af"; font.pixelSize: 11 }
            Rectangle {
                Layout.fillWidth: true; implicitHeight: 46; radius: 12
                color: "#85090f18"; border.width: 1
                border.color: confirmation.text === String(selectedGeneration) && selectedGeneration > 0 ? "#34d399" : "#35ffffff"
                TextInput {
                    id: confirmation
                    anchors.fill: parent; anchors.margins: 13
                    color: "#fff"; font.pixelSize: 16
                    inputMethodHints: Qt.ImhDigitsOnly
                    validator: IntValidator { bottom: 1; top: 999999 }
                    verticalAlignment: TextInput.AlignVCenter
                    onAccepted: root.rollback()
                }
            }
            Rectangle {
                Layout.fillWidth: true; implicitHeight: 44; radius: 12
                property bool armed: selectedGeneration > 0 && confirmation.text === String(selectedGeneration) && !busy
                color: armed ? (rollbackHover.hovered ? "#a5b4fc" : "#818cf8") : "#303541"
                Text { anchors.centerIn: parent; text: busy ? "Working…" : "Set selected generation for next boot"; color: armed ? "#0d0f14" : "#737f95"; font.pixelSize: 13; font.weight: Font.DemiBold }
                HoverHandler { id: rollbackHover }
                MouseArea { anchors.fill: parent; onClicked: root.rollback() }
            }
            Text { Layout.fillWidth: true; text: root.status; color: "#a5b4fc"; font.pixelSize: 12; wrapMode: Text.Wrap }
            Item { Layout.fillHeight: true }
        }
    }
}
