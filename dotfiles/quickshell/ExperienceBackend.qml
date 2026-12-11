pragma Singleton
// One-shot argv/JSON adapter. User input is always a separate argv element.
import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: backend

    function call(args, callback) {
        var proc = processComponent.createObject(backend, {
            "command": ["aegis-experience"].concat(args || [])
        });
        if (proc === null) {
            if (callback)
                callback({ "ok": false, "data": {}, "error": "could not create backend process" }, "");
            return;
        }
        proc.callback = callback;
        proc.running = true;
    }

    property Component processComponent: Component {
        Process {
            id: proc
            property var callback: null
            property bool answered: false
            running: false

            function answer(envelope, raw) {
                if (answered)
                    return;
                answered = true;
                var done = callback;
                callback = null;
                if (done)
                    done(envelope, raw);
                destroy();
            }

            stdout: StdioCollector {
                onStreamFinished: {
                    var raw = text.trim();
                    var envelope = null;
                    try {
                        envelope = JSON.parse(raw);
                    } catch (error) {
                        envelope = {
                            "ok": false,
                            "data": {},
                            "error": "invalid response from aegis-experience"
                        };
                    }
                    proc.answer(envelope, raw);
                }
            }
            onExited: function(code) {
                if (code !== 0 && !proc.answered)
                    proc.answer({
                        "ok": false,
                        "data": {},
                        "error": "aegis-experience exited without a usable response"
                    }, "");
            }
        }
    }
}
