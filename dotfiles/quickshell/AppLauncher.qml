pragma Singleton
// Fixed-argv application launcher. Desktop IDs are resolved by GTK's desktop
// application system; no desktop filename is ever executed as a program.
import QtQuick
import Quickshell.Io

QtObject {
    id: root

    property string lastError: ""

    function launchDesktop(desktopId) {
        if (!/^[A-Za-z0-9_.-]+\.desktop$/.test(desktopId)) {
            lastError = "Invalid desktop application ID";
            return;
        }
        launch(["gtk-launch", desktopId]);
    }

    function launch(argv) {
        if (!argv || argv.length === 0) {
            lastError = "No application command supplied";
            return;
        }
        for (var i = 0; i < argv.length; i++) {
            if (typeof argv[i] !== "string" || argv[i].length === 0) {
                lastError = "Application arguments must be nonempty strings";
                return;
            }
        }
        lastError = "";
        var proc = processComponent.createObject(root, { "command": argv.slice() });
        if (proc === null)
            lastError = "Could not create application process";
        else
            proc.running = true;
    }

    property Component processComponent: Component {
        Process {
            id: proc
            running: false
            onExited: function(code) {
                if (code !== 0)
                    root.lastError = "Application exited with status " + code;
                proc.destroy();
            }
        }
    }
}
