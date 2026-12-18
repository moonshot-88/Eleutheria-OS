pragma Singleton
// ---------------------------------------------------------------------------
// ZoneRegistry — runtime map zoneName -> Zone instance, plus the toggle
// surface used by the `qs -c aegis ipc call -- zones toggle <name>` command
// (wired to Hyprland keybinds via scripts/shell-zone-toggle.sh).
// ---------------------------------------------------------------------------
import QtQuick

QtObject {
    id: root

    property var zones: ({})

    function register(name, zone) {
        zones[name] = zone;
    }

    function unregister(name) {
        delete zones[name];
    }

    function toggle(name) {
        var zone = zones[name];
        if (zone)
            zone.active = !zone.active;
        else
            console.warn("ZoneRegistry: unknown zone", name);
    }

    function show(name) {
        var zone = zones[name];
        if (zone)
            zone.active = true;
    }

    function hide(name) {
        var zone = zones[name];
        if (zone)
            zone.active = false;
    }
}
