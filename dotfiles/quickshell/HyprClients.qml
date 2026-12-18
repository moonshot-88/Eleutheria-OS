pragma Singleton
// Hyprland is the source of truth for windows and workspaces. Polling is a
// single three-request transaction; failures preserve the last valid model.
import QtQuick
import Quickshell.Io

QtObject {
    id: root

    property var clients: []
    property var workspaces: []
    property int activeWorkspace: 0
    property bool busy: false
    property string status: ""

    function parseArray(raw) {
        if (!raw)
            return null;
        try {
            var parsed = JSON.parse(raw);
            return Array.isArray(parsed) ? parsed : null;
        } catch (error) {
            return null;
        }
    }

    function parseObject(raw) {
        if (!raw)
            return null;
        try {
            var parsed = JSON.parse(raw);
            return parsed && !Array.isArray(parsed) && typeof parsed === "object" ? parsed : null;
        } catch (error) {
            return null;
        }
    }

    function normalizeWorkspaces(raw) {
        var parsed = parseArray(raw);
        if (parsed === null)
            return null;
        var normalized = [];
        for (var i = 0; i < parsed.length; i++) {
            var entry = parsed[i];
            if (!entry || Number(entry.id) <= 0)
                continue;
            normalized.push({
                "id": Number(entry.id),
                "name": String(entry.name || entry.id),
                "monitor": String(entry.monitor || "")
            });
        }
        normalized.sort(function(a, b) { return a.id - b.id; });
        return normalized;
    }

    function normalizeClients(raw) {
        var parsed = parseArray(raw);
        if (parsed === null)
            return null;
        var normalized = [];
        for (var i = 0; i < parsed.length; i++) {
            var entry = parsed[i];
            if (!entry || typeof entry.address !== "string" || entry.address.length === 0)
                continue;
            var workspace = entry.workspace || {};
            normalized.push({
                "address": entry.address,
                "title": String(entry.title || entry.initialTitle || "Untitled window"),
                "appClass": String(entry.class || entry.initialClass || ""),
                "workspaceId": Number(workspace.id || 0),
                "workspaceName": String(workspace.name || "")
            });
        }
        return normalized;
    }

    function fail(message) {
        status = message;
        busy = false;
    }

    function refresh() {
        if (busy)
            return;
        busy = true;
        status = "Refreshing…";
        request(["hyprctl", "-j", "workspaces"], function(workspacesRaw) {
            var nextWorkspaces = normalizeWorkspaces(workspacesRaw);
            if (nextWorkspaces === null) {
                fail("Workspaces unavailable");
                return;
            }
            request(["hyprctl", "-j", "activeworkspace"], function(activeRaw) {
                var active = parseObject(activeRaw);
                if (active === null || Number(active.id) <= 0) {
                    fail("Active workspace unavailable");
                    return;
                }
                request(["hyprctl", "-j", "clients"], function(clientsRaw) {
                    var nextClients = normalizeClients(clientsRaw);
                    if (nextClients === null) {
                        fail("Windows unavailable");
                        return;
                    }
                    workspaces = nextWorkspaces;
                    activeWorkspace = Number(active.id);
                    clients = nextClients;
                    status = "";
                    busy = false;
                });
            });
        });
    }

    function focusClient(address) {
        if (!/^0x[0-9a-fA-F]+$/.test(address)) {
            status = "Invalid Hyprland window address";
            return;
        }
        dispatch(["hyprctl", "dispatch", "focuswindow", "address:" + address]);
    }

    function switchWorkspace(id) {
        if (!Number.isInteger(id) || id <= 0) {
            status = "Invalid Hyprland workspace";
            return;
        }
        dispatch(["hyprctl", "dispatch", "workspace", String(id)]);
    }

    function request(argv, callback) {
        var proc = requestComponent.createObject(root, { "command": argv });
        if (proc === null) {
            callback(null);
            return;
        }
        proc.callback = callback;
        proc.running = true;
    }

    function dispatch(argv) {
        var proc = dispatchComponent.createObject(root, { "command": argv });
        if (proc === null) {
            status = "Could not create Hyprland dispatch";
            return;
        }
        proc.running = true;
    }

    property Component requestComponent: Component {
        Process {
            id: proc
            property var callback: null
            property bool answered: false
            running: false

            function finish(raw) {
                if (answered)
                    return;
                answered = true;
                var done = callback;
                callback = null;
                if (done)
                    done(raw);
                destroy();
            }

            stdout: StdioCollector {
                onStreamFinished: proc.finish(text)
            }
            onExited: function(code) {
                if (code !== 0)
                    proc.finish(null);
            }
        }
    }

    property Component dispatchComponent: Component {
        Process {
            id: proc
            running: false
            onExited: function(code) {
                if (code !== 0)
                    root.status = "Hyprland dispatch failed with status " + code;
                else
                    root.refresh();
                proc.destroy();
            }
        }
    }

    property Timer pollTimer: Timer {
        interval: 1200
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
}
