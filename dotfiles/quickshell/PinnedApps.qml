// Pinned and running applications. Desktop pins use gtk-launch; running
// buttons focus real Hyprland clients. Stable IDs such as OpenXplorer's
// io.winspace.Development resolve to upstream icons and match their app class.
// Names and icons come from desktop entries, never letter placeholders.
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

RowLayout {
    id: pins
    property var spec: ({})
    property var apps: []
    property var mergedApps: []
    spacing: 4

    function expand(path) {
        var home = Quickshell.env("HOME");
        return path.replace(/^~/, home);
    }

    function appKey(value) {
        var clean = String(value || "").toLowerCase().replace(/\.desktop$/, "");
        var parts = clean.split(".");
        return parts[parts.length - 1].replace(/[^a-z0-9]/g, "");
    }

    function matchingClients(desktopId) {
        var key = appKey(desktopId);
        var matches = [];
        for (var i = 0; i < HyprClients.clients.length; i++) {
            if (appKey(HyprClients.clients[i].appClass) === key)
                matches.push(HyprClients.clients[i]);
        }
        return matches;
    }

    function desktopEntry(desktopId, appClass) {
        if (desktopId) {
            var exact = DesktopEntries.byId(desktopId);
            if (exact)
                return exact;
        }
        var query = appClass || String(desktopId || "").replace(/\.desktop$/, "");
        return query ? DesktopEntries.heuristicLookup(query) : null;
    }

    function presentation(desktopId, appClass, fallbackLabel) {
        var entry = desktopEntry(desktopId, appClass);
        var iconName = entry && entry.icon ? entry.icon : "application-x-executable";
        return {
            "label": entry && entry.name ? entry.name : fallbackLabel,
            "icon": Quickshell.iconPath(iconName, "application-x-executable")
        };
    }

    function rebuild() {
        var merged = [];
        var pinnedKeys = ({});
        for (var i = 0; i < apps.length; i++) {
            var desktopId = apps[i];
            var key = appKey(desktopId);
            var fallback = desktopId.replace(/\.desktop$/, "").split(".").pop();
            var pin = presentation(desktopId, "", fallback);
            pinnedKeys[key] = true;
            merged.push({
                "desktopId": desktopId,
                "label": pin.label,
                "icon": pin.icon,
                "clients": matchingClients(desktopId)
            });
        }

        var runningGroups = ({});
        for (var j = 0; j < HyprClients.clients.length; j++) {
            var client = HyprClients.clients[j];
            var clientKey = appKey(client.appClass);
            if (!clientKey || pinnedKeys[clientKey])
                continue;
            if (!runningGroups[clientKey])
                runningGroups[clientKey] = [];
            runningGroups[clientKey].push(client);
        }
        var groupKeys = Object.keys(runningGroups).sort();
        for (var k = 0; k < groupKeys.length; k++) {
            var group = runningGroups[groupKeys[k]];
            var fallbackLabel = group[0].appClass || group[0].title;
            var running = presentation("", group[0].appClass, fallbackLabel);
            merged.push({
                "desktopId": "",
                "label": running.label,
                "icon": running.icon,
                "clients": group
            });
        }
        mergedApps = merged;
    }

    function launchPin(desktopId) {
        AppLauncher.launchDesktop(desktopId);
    }

    function activate(entry) {
        if (entry.clients.length > 0)
            HyprClients.focusClient(entry.clients[0].address);
        else if (entry.desktopId)
            launchPin(entry.desktopId);
    }

    onAppsChanged: rebuild()

    Connections {
        target: HyprClients
        function onClientsChanged() { pins.rebuild(); }
    }

    Connections {
        target: DesktopEntries
        function onApplicationsChanged() { pins.rebuild(); }
    }

    FileView {
        id: pinsFile
        path: pins.expand(pins.spec.pinsFile || "~/.cache/nwg-dock-pinned")
        watchChanges: true
        onLoaded: parsePins()
        onFileChanged: Qt.callLater(parsePins)

        function parsePins() {
            var lines = pinsFile.text().split("\n");
            var out = [];
            for (var i = 0; i < lines.length; i++) {
                var line = lines[i].trim();
                if (line.length > 0)
                    out.push(line);
            }
            pins.apps = out;
        }
    }

    Repeater {
        model: pins.mergedApps

        delegate: Rectangle {
            required property var modelData
            implicitWidth: 44
            implicitHeight: 36
            radius: 3
            color: hover.hovered ? LayoutDoc.t("bg2", "#1f2430") : "transparent"

            Image {
                anchors.centerIn: parent
                width: Number(pins.spec.iconSize || 24)
                height: width
                source: modelData.icon
                sourceSize.width: width
                sourceSize.height: height
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                smooth: true
                mipmap: true
            }
            Text {
                visible: modelData.clients.length > 1
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 3
                text: "×" + modelData.clients.length
                color: "#f3f4f6"
                font.pixelSize: 9
                font.bold: true
            }
            Rectangle {
                visible: modelData.clients.length > 0
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 2
                color: LayoutDoc.t("accent", "#818cf8")
            }

            HoverHandler { id: hover }
            TapHandler { onTapped: pins.activate(modelData) }
            ToolTip.text: modelData.label + (modelData.clients.length > 0 ? " — running" : " — pinned")
            ToolTip.visible: hover.hovered
            ToolTip.delay: 400
        }
    }

    Component.onCompleted: rebuild()
}
