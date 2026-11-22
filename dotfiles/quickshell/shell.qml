// ---------------------------------------------------------------------------
// AegisOS Quickshell — root.
// Every screen gets every zone declared in shell-layout.json. Zones are
// dumb containers; widgets fetch their own data from aegisd. Relocating
// anything is an edit of the JSON, never of this code.
// ---------------------------------------------------------------------------
import QtQuick
import Quickshell

ShellRoot {
    id: root

    // One clone per connected monitor.
    Variants {
        model: Quickshell.screens

        delegate: Item {
            id: perScreen
            property var scr: modelData

            Repeater {
                model: LayoutDoc.zoneOrder

                delegate: Zone {
                    zoneName: modelData
                    screen: perScreen.scr
                }
            }
        }
    }

    // External control surface:
    //   qs -c aegis ipc call zones toggle controlCenter
    //   qs -c aegis ipc call zones toggle processDrawer
    IpcHandler {
        target: "zones"
        function toggle(name: string) { ZoneRegistry.toggle(name); }
        function show(name: string) { ZoneRegistry.show(name); }
        function hide(name: string) { ZoneRegistry.hide(name); }
    }
}
