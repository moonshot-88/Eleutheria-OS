// ---------------------------------------------------------------------------
// AegisOS Quickshell — root.
// Every screen gets every zone declared in shell-layout.json. Zones are
// dumb containers; widgets fetch their own data from aegisd. Relocating
// anything is an edit of the JSON, never of this code.
// ---------------------------------------------------------------------------
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    id: root

    // One non-visual scope per connected monitor. PanelWindow is not an
    // Item, so both levels use Variants rather than QtQuick's Repeater.
    Variants {
        model: Quickshell.screens

        delegate: Scope {
            id: perScreen
            required property var modelData
            property var scr: modelData

            Variants {
                model: LayoutDoc.zoneOrder

                delegate: Zone {
                    screen: perScreen.scr
                }
            }
        }
    }

    Experience {
        id: experienceOverlay
    }

    WindowsShell {
        id: windowsOverlay
    }

    IpcHandler {
        target: "windows"
        function show(name: string) { windowsOverlay.show(name); }
        function toggle(name: string) { windowsOverlay.toggle(name); }
        function hide() { windowsOverlay.hide(); }
    }

    // Experience surface:
    //   qs -c aegis ipc call -- experience toggle spotlight
    //   qs -c aegis ipc call -- experience show media|wallpaper|rollback
    IpcHandler {
        target: "experience"
        function toggle(name: string) { experienceOverlay.toggle(name); }
        function show(name: string) { experienceOverlay.show(name); }
        function hide() { experienceOverlay.hide(); }
    }

    // External control surface:
    //   qs -c aegis ipc call -- zones toggle controlCenter
    //   qs -c aegis ipc call -- zones toggle processDrawer
    IpcHandler {
        target: "zones"
        function toggle(name: string) { ZoneRegistry.toggle(name); }
        function show(name: string) { ZoneRegistry.show(name); }
        function hide(name: string) { ZoneRegistry.hide(name); }
    }
}
