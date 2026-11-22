pragma Singleton
// ---------------------------------------------------------------------------
// Aegisd — JSON-RPC client for the aegisd user daemon.
// Transport: `aegisd call <method> <params-json> --raw` one-shot processes.
// This keeps the shell decoupled from any socket API version: anything that
// can spawn a process can reach the daemon, and aegisd's CLI is itself a
// thin client of the same JSON-RPC surface.
// ---------------------------------------------------------------------------
import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: root

    // call("telemetry.snapshot", {}, function (result, rawText) { ... })
    // result is the parsed JSON-RPC `result` field, or null on error.
    function call(method, params, callback) {
        var proc = procComponent.createObject(root, {
            "command": ["aegisd", "call", method,
                        JSON.stringify(params || {}), "--raw"]
        });
        if (proc === null) {
            console.warn("Aegisd: failed to create process for", method);
            if (callback)
                callback(null, "");
            return;
        }
        proc.callback = callback;
        proc.running = true;
    }

    // Poll helper: call `method` every `intervalMs` until `owner` dies.
    // Returns the Timer so callers can adjust/stop it.
    function poll(owner, method, params, intervalMs, callback) {
        return pollComponent.createObject(owner, {
            "interval": Math.max(250, intervalMs || 2000),
            "rpcMethod": method,
            "rpcParams": params || {},
            "callback": callback
        });
    }

    property Component procComponent: Component {
        Process {
            id: proc
            property var callback: null
            running: false
            stdout: StdioCollector {
                onStreamFinished: {
                    var raw = this.text.trim();
                    var result = null;
                    if (raw.length > 0) {
                        try {
                            result = JSON.parse(raw);
                        } catch (err) {
                            console.warn("Aegisd: bad JSON from daemon:",
                                         err, raw.slice(0, 120));
                        }
                    }
                    if (proc.callback)
                        proc.callback(result, raw);
                    proc.destroy();
                }
            }
            onExited: function (code) {
                // Non-zero exit without stdout (daemon down): still answer.
                if (code !== 0 && proc.callback) {
                    proc.callback(null, "");
                    proc.callback = null;
                    proc.destroy();
                }
            }
        }
    }

    property Component pollComponent: Component {
        Timer {
            property string rpcMethod: ""
            property var rpcParams: ({})
            property var callback: null
            running: true
            repeat: true
            triggeredOnStart: true
            onTriggered: root.call(rpcMethod, rpcParams, callback)
        }
    }
}
