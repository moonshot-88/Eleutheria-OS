import QtQuick
import QtQuick.Layouts

Item {
    id: root
    property bool active: false
    property var track: ({})
    property var lyricLines: []
    property string lyricText: ""
    property string lyricStatus: "Lyrics appear when a supported track is playing."
    property string currentTrack: ""
    property bool refreshing: false
    property int activeLyricLine: -1

    onTrackChanged: {
        var position = track.position_ms || 0;
        var current = -1;
        for (var i = 0; i < lyricLines.length; ++i) {
            if (lyricLines[i].ms > position)
                break;
            current = i;
        }
        activeLyricLine = current;
    }
    onActiveLyricLineChanged: {
        if (activeLyricLine >= 0)
            lyricView.positionViewAtIndex(activeLyricLine, ListView.Center);
    }

    function refresh() {
        if (refreshing)
            return;
        refreshing = true;
        ExperienceBackend.call(["media", "status"], function(envelope) {
            refreshing = false;
            if (!envelope || !envelope.ok) {
                lyricStatus = envelope ? envelope.error : "Media backend unavailable";
                return;
            }
            track = envelope.data;
            var identity = (track.artist || "") + " — " + (track.title || "");
            if (track.available && track.title && track.artist && identity !== currentTrack) {
                currentTrack = identity;
                lyricLines = [];
                lyricText = "";
                lyricStatus = "Looking up lyrics from LRCLIB…";
                ExperienceBackend.call([
                    "lyrics", "lookup", track.title, track.artist,
                    track.album || "", String(track.duration_ms || 0)
                ], function(reply) {
                    if (identity !== currentTrack)
                        return;
                    if (reply && reply.ok && reply.data.found) {
                        lyricLines = reply.data.lines || [];
                        lyricText = reply.data.text || "";
                        lyricStatus = reply.data.synced ? "Synced lyrics · LRCLIB" : "Unsynced lyrics · LRCLIB";
                    } else {
                        lyricStatus = reply && reply.ok ? reply.data.error : (reply ? reply.error : "Lyrics unavailable");
                    }
                });
            } else if (!track.available) {
                currentTrack = "";
                lyricLines = [];
                lyricText = "";
                lyricStatus = "Open an MPRIS-compatible player to see music and lyrics.";
            }
        });
    }

    function control(action) {
        ExperienceBackend.call(["media", "control", action], function(envelope) {
            if (envelope && envelope.ok)
                track = envelope.data;
            else
                lyricStatus = envelope ? envelope.error : "Media control failed";
            refresh();
        });
    }

    Timer {
        interval: 2000
        repeat: true
        running: root.active
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 18

        RowLayout {
            Layout.fillWidth: true
            spacing: 20
            Rectangle {
                Layout.preferredWidth: 156
                Layout.preferredHeight: 156
                radius: 20
                color: "#40818cf8"
                clip: true
                Image {
                    anchors.fill: parent
                    source: track.art_url || ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: status === Image.Ready
                }
                Text { anchors.centerIn: parent; text: "♫"; color: "#c7d2fe"; font.pixelSize: 58 }
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    text: track.available ? (track.title || "Unknown track") : "Nothing playing"
                    color: "#f3f4f6"; font.pixelSize: 25; font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: track.available ? (track.artist || "Unknown artist") : "Your music stays under your control."
                    color: "#b6bfd1"; font.pixelSize: 15; elide: Text.ElideRight
                }
                Text {
                    Layout.fillWidth: true
                    text: track.available ? ((track.album || "Unknown album") + " · " + (track.player || "MPRIS")) : "MPRIS / playerctl"
                    color: "#7f8ba3"; font.pixelSize: 12; elide: Text.ElideRight
                }
                Item { Layout.fillHeight: true }
                RowLayout {
                    spacing: 10
                    Repeater {
                        model: [
                            { "label": "⏮", "action": "previous" },
                            { "label": "⏯", "action": "play-pause" },
                            { "label": "⏭", "action": "next" }
                        ]
                        delegate: Rectangle {
                            required property var modelData
                            implicitWidth: 52; implicitHeight: 42; radius: 13
                            color: mediaHover.hovered ? "#60818cf8" : "#28818cf8"
                            Text { anchors.centerIn: parent; text: modelData.label; color: "#fff"; font.pixelSize: 19 }
                            HoverHandler { id: mediaHover }
                            MouseArea { anchors.fill: parent; onClicked: root.control(modelData.action) }
                        }
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true; Layout.fillHeight: true
            radius: 16; color: "#70090f18"; border.width: 1; border.color: "#25ffffff"
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 16; spacing: 10
                Text { text: root.lyricStatus; color: "#a5b4fc"; font.pixelSize: 12 }
                ListView {
                    id: lyricView
                    Layout.fillWidth: true; Layout.fillHeight: true
                    visible: lyricLines.length > 0
                    model: lyricLines
                    currentIndex: root.activeLyricLine
                    clip: true
                    spacing: 9
                    delegate: Text {
                        required property var modelData
                        required property int index
                        width: lyricView.width
                        text: modelData.text
                        color: index === root.activeLyricLine ? "#ffffff" : "#7f8ba3"
                        font.pixelSize: index === root.activeLyricLine ? 19 : 15
                        font.weight: index === root.activeLyricLine ? Font.DemiBold : Font.Normal
                        wrapMode: Text.Wrap
                    }
                }
                Flickable {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    visible: lyricLines.length === 0
                    contentWidth: width
                    contentHeight: lyricContent.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Text {
                        id: lyricContent
                        width: parent.width
                        text: lyricText || "No lyrics loaded."
                        color: "#d4d9e5"
                        font.pixelSize: 16
                        lineHeight: 1.55
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
}
