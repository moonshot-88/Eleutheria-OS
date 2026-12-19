// EleutheriaOS Start menu. Every enabled action has a real local destination.
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root
    property bool active: false
    property bool appsVisible: false
    property bool appsLoading: false
    property bool appsLoaded: false
    property bool powerVisible: false
    property string pendingPower: ""
    property string appsStatus: ""
    property var applications: []
    signal closeRequested()
    signal viewRequested(string name)

    color: "#f00d0f14"
    border.width: 1
    border.color: "#45a5b4fc"

    function launchDesktop(desktopId) {
        AppLauncher.launchDesktop(desktopId);
        closeRequested();
    }

    function loadApps() {
        if (appsLoading || appsLoaded)
            return;
        appsLoading = true;
        appsStatus = "Loading installed applications…";
        ExperienceBackend.call(["apps", "list"], function(envelope) {
            appsLoading = false;
            if (envelope && envelope.ok) {
                applications = envelope.data.applications || [];
                appsLoaded = true;
                appsStatus = applications.length + " installed application" + (applications.length === 1 ? "" : "s");
            } else {
                applications = [];
                appsLoaded = false;
                appsStatus = envelope && envelope.error ? envelope.error : "Application discovery unavailable";
            }
        });
    }

    function navigate(action) {
        pendingPower = "";
        if (action === "files")
            launchDesktop("io.winspace.Development.desktop");
        else if (action === "terminal")
            launchDesktop("kitty.desktop");
        else if (action === "firefox")
            launchDesktop("firefox.desktop");
        else if (action === "apps") {
            appsVisible = !appsVisible;
            if (appsVisible)
                loadApps();
        } else if (action === "settings") {
            viewRequested("settings");
        } else if (action === "lock") {
            AppLauncher.launch(["aegis-lock"]);
            closeRequested();
        } else if (action === "power") {
            powerVisible = !powerVisible;
        }
    }

    function powerAction(action) {
        if (action === "suspend") {
            AppLauncher.launch(["systemctl", "suspend"]);
            closeRequested();
        } else if (action === "reboot" || action === "poweroff") {
            pendingPower = action;
        }
    }

    function confirmPower() {
        if (pendingPower === "reboot")
            AppLauncher.launch(["systemctl", "reboot"]);
        else if (pendingPower === "poweroff")
            AppLauncher.launch(["systemctl", "poweroff"]);
        else
            return;
        pendingPower = "";
        powerVisible = false;
    }

    function cancelPower() {
        pendingPower = "";
        powerVisible = false;
    }

    onActiveChanged: {
        if (active) {
            pendingPower = "";
            if (appsVisible && !appsLoaded)
                loadApps();
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            Column {
                Layout.fillWidth: true
                Text { text: "ELEUTHERIAOS"; color: "#a5b4fc"; font.pixelSize: 16; font.bold: true; font.letterSpacing: 2 }
                Text { text: "Your unchained canvas"; color: "#9ca3af"; font.pixelSize: 11 }
            }
            Rectangle {
                implicitWidth: 66
                implicitHeight: 32
                color: closeHover.hovered ? "#30ffffff" : "transparent"
                Text { anchors.centerIn: parent; text: "Close"; color: "#e5e7eb"; font.pixelSize: 12 }
                HoverHandler { id: closeHover }
                MouseArea { anchors.fill: parent; onClicked: root.closeRequested() }
            }
        }

        Repeater {
            model: [
                { "label": "Files", "detail": "Browse with OpenXplorer", "action": "files" },
                { "label": "Terminal", "detail": "Open Kitty", "action": "terminal" },
                { "label": "Firefox", "detail": "Browse with Firefox", "action": "firefox" },
                { "label": "All Apps", "detail": "Installed desktop applications", "action": "apps" },
                { "label": "Settings", "detail": "Includes Antivirus status", "action": "settings" },
                { "label": "Lock", "detail": "Lock this session", "action": "lock" },
                { "label": "Power", "detail": "Sleep, restart or shut down", "action": "power" }
            ]
            delegate: Rectangle {
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: 48
                color: navHover.hovered ? "#28a5b4fc" : "#141922"
                border.width: 1
                border.color: "#20ffffff"
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.margins: 12
                    spacing: 2
                    Text { text: modelData.label; color: "#f3f4f6"; font.pixelSize: 13; font.weight: Font.DemiBold }
                    Text { text: modelData.detail; color: "#9ca3af"; font.pixelSize: 10 }
                }
                HoverHandler { id: navHover }
                MouseArea { anchors.fill: parent; onClicked: root.navigate(modelData.action) }
            }
        }

        ColumnLayout {
            visible: root.powerVisible
            Layout.fillWidth: true
            spacing: 8
            Repeater {
                model: [
                    { "label": "Sleep", "action": "suspend" },
                    { "label": "Restart", "action": "reboot" },
                    { "label": "Shut Down", "action": "poweroff" }
                ]
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 36
                    color: powerHover.hovered ? "#30fbbf24" : "#181d27"
                    Text { anchors.centerIn: parent; text: modelData.label; color: "#e5e7eb"; font.pixelSize: 12 }
                    HoverHandler { id: powerHover }
                    MouseArea { anchors.fill: parent; onClicked: root.powerAction(modelData.action) }
                }
            }
            Rectangle {
                visible: root.pendingPower !== ""
                Layout.fillWidth: true
                implicitHeight: 82
                color: "#30f87171"
                border.width: 1
                border.color: "#f87171"
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 10
                    Text {
                        Layout.fillWidth: true
                        text: "Confirm " + (root.pendingPower === "reboot" ? "restart" : "shut down") + "?"
                        color: "#fecaca"
                        wrapMode: Text.Wrap
                    }
                    Rectangle {
                        implicitWidth: 70; implicitHeight: 32; color: "#a0f87171"
                        Text { anchors.centerIn: parent; text: "Confirm"; color: "#ffffff"; font.pixelSize: 11 }
                        MouseArea { anchors.fill: parent; onClicked: root.confirmPower() }
                    }
                    Rectangle {
                        implicitWidth: 60; implicitHeight: 32; color: "#35ffffff"
                        Text { anchors.centerIn: parent; text: "Cancel"; color: "#ffffff"; font.pixelSize: 11 }
                        MouseArea { anchors.fill: parent; onClicked: root.cancelPower() }
                    }
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 32
                color: cancelHover.hovered ? "#25ffffff" : "transparent"
                Text { anchors.centerIn: parent; text: "Cancel power menu"; color: "#9ca3af"; font.pixelSize: 11 }
                HoverHandler { id: cancelHover }
                MouseArea { anchors.fill: parent; onClicked: root.cancelPower() }
            }
        }

        Rectangle {
            visible: root.appsVisible
            Layout.fillWidth: true
            Layout.fillHeight: true
            color: "#090d13"
            border.width: 1
            border.color: "#25ffffff"
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    text: root.appsStatus
                    color: "#a5b4fc"
                    font.pixelSize: 11
                    wrapMode: Text.Wrap
                }
                ListView {
                    id: appList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: root.applications
                    spacing: 4
                    delegate: Rectangle {
                        required property var modelData
                        width: appList.width
                        implicitHeight: 50
                        color: appHover.hovered ? "#28a5b4fc" : "transparent"
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.margins: 10
                            spacing: 3
                            Text { width: parent.width; text: modelData.name; color: "#f3f4f6"; font.pixelSize: 13; elide: Text.ElideRight }
                            Text { width: parent.width; text: modelData.comment || modelData.desktop_id; color: "#9ca3af"; font.pixelSize: 10; elide: Text.ElideRight }
                        }
                        HoverHandler { id: appHover }
                        MouseArea { anchors.fill: parent; onClicked: root.launchDesktop(modelData.desktop_id) }
                    }
                }
            }
        }

        Item { Layout.fillHeight: true; visible: !root.appsVisible }
        Text {
            visible: AppLauncher.lastError.length > 0
            Layout.fillWidth: true
            text: AppLauncher.lastError
            color: "#f87171"
            font.pixelSize: 11
            wrapMode: Text.Wrap
        }
    }
}
