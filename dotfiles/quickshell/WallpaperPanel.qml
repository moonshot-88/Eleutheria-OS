import QtQuick
import QtQuick.Layouts

Item {
    id: root
    property bool active: false
    property var items: []
    property string status: "Images use awww + Matugen; videos use mpvpaper."
    property bool busy: false

    function refresh() {
        busy = true;
        ExperienceBackend.call(["wallpaper", "list"], function(envelope) {
            busy = false;
            if (envelope && envelope.ok) {
                items = envelope.data.items || [];
                status = items.length + " local wallpaper" + (items.length === 1 ? "" : "s") + " · ~/Pictures/Wallpapers";
            } else {
                items = [];
                status = envelope ? envelope.error : "Wallpaper backend unavailable";
            }
        });
    }

    function choose(item) {
        if (busy)
            return;
        busy = true;
        status = "Applying " + item.name + "…";
        ExperienceBackend.call(["wallpaper", "set", item.path], function(envelope) {
            busy = false;
            if (envelope && envelope.ok) {
                status = "Applied " + item.name + (envelope.data.warning ? " · " + envelope.data.warning : " · wallpaper and palette updated");
            } else {
                status = envelope ? envelope.error : "Could not apply wallpaper";
            }
        });
    }

    onActiveChanged: if (active) refresh()
    Component.onCompleted: if (active) refresh()

    ColumnLayout {
        anchors.fill: parent
        spacing: 14
        RowLayout {
            Layout.fillWidth: true
            Column {
                Layout.fillWidth: true
                Text { text: "Your canvas"; color: "#f3f4f6"; font.pixelSize: 24; font.weight: Font.DemiBold }
                Text { text: "Add .jpg, .png, .webp, .gif, .mp4, .webm, .mkv or .mov files."; color: "#9ca3af"; font.pixelSize: 12 }
            }
            Rectangle {
                implicitWidth: 94; implicitHeight: 36; radius: 11
                color: refreshHover.containsMouse ? "#45818cf8" : "#25818cf8"
                Text { anchors.centerIn: parent; text: busy ? "Working…" : "Refresh"; color: "#fff"; font.pixelSize: 12 }
                HoverHandler { id: refreshHover }
                MouseArea { anchors.fill: parent; onClicked: if (!busy) root.refresh() }
            }
        }
        Text { Layout.fillWidth: true; text: root.status; color: "#a5b4fc"; font.pixelSize: 12; wrap: Text.Wrap }

        ListView {
            id: wallpaperList
            Layout.fillWidth: true; Layout.fillHeight: true
            model: root.items
            clip: true
            spacing: 8
            delegate: Rectangle {
                required property var modelData
                required property int index
                width: wallpaperList.width
                implicitHeight: 86
                radius: 14
                color: wallpaperHover.containsMouse ? "#38818cf8" : "#35131b28"
                border.width: 1; border.color: "#20a5b4fc"
                Image {
                    id: preview
                    anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                    anchors.margins: 8
                    width: 116
                    source: modelData.kind === "image" ? "file://" + modelData.path : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: modelData.kind === "image" && status === Image.Ready
                }
                Rectangle {
                    anchors.fill: preview
                    visible: !preview.visible
                    radius: 9; color: "#35818cf8"
                    Text { anchors.centerIn: parent; text: modelData.kind === "video" ? "▶" : "◈"; color: "#fff"; font.pixelSize: 28 }
                }
                Column {
                    anchors.left: preview.right; anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.margins: 16
                    spacing: 6
                    Text { width: parent.width; text: modelData.name; color: "#f3f4f6"; font.pixelSize: 15; elide: Text.ElideRight }
                    Text { width: parent.width; text: modelData.kind === "video" ? "Motion wallpaper · silent loop" : "Still / animated image · generates a matching palette"; color: "#9ca3af"; font.pixelSize: 11; elide: Text.ElideRight }
                }
                HoverHandler { id: wallpaperHover }
                MouseArea { anchors.fill: parent; onClicked: root.choose(modelData) }
            }
            Text {
                anchors.centerIn: parent
                visible: root.items.length === 0 && !root.busy
                width: parent.width - 80
                horizontalAlignment: Text.AlignHCenter
                wrap: Text.Wrap
                text: "Drop wallpaper files into ~/Pictures/Wallpapers, then press Refresh."
                color: "#8e99ae"; font.pixelSize: 15
            }
        }
    }
}
