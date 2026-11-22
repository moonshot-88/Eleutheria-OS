// SliderCompat — tiny dependency-free horizontal slider (0..150),
// styled with theme tokens. Avoids QtQuick.Controls version drift.
import QtQuick

Item {
    id: slider
    property real value: 0
    property real max: 150

    signal moved(real v)

    implicitHeight: 18
    implicitWidth: 120

    Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        height: 4
        radius: 2
        color: LayoutDoc.t("bg2", "#1f2430")

        Rectangle {
            width: track.width * Math.min(1, slider.value / slider.max)
            height: parent.height
            radius: 2
            color: LayoutDoc.t("accent", "#818cf8")
        }

        Rectangle {
            x: Math.min(track.width - width,
                        track.width * Math.min(1, slider.value / slider.max)
                        - width / 2)
            anchors.verticalCenter: parent.verticalCenter
            width: 12
            height: 12
            radius: 6
            color: LayoutDoc.t("accentSoft", "#a5b4fc")
        }
    }

    MouseArea {
        anchors.fill: parent
        function setFromX(mx) {
            var ratio = Math.max(0, Math.min(1, mx / slider.width));
            slider.moved(Math.round(ratio * slider.max));
        }
        onPressed: function (mouse) { setFromX(mouse.x); }
        onPositionChanged: function (mouse) {
            if (pressed)
                setFromX(mouse.x);
        }
    }
}
