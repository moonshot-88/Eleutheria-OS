pragma Singleton
// ---------------------------------------------------------------------------
// LayoutDoc — the live layout document.
// Reads ~/.config/aegis/shell-layout.json (written by
// modules/desktop/shell-layout.nix from aegis.shell.layout +
// layoutOverride). watchChanges makes relocation/retheming HOT: edit the
// JSON and every zone re-renders without restarting the shell or aegisd.
// ---------------------------------------------------------------------------
import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: root

    // The parsed document. Shape: see dotfiles/aegis/shell-layout.json.
    property var doc: ({ "theme": {}, "zones": {}, "widgets": {} })

    // Convenience: stable zone order (insertion order of the JSON object).
    property var zoneOrder: {
        var z = doc.zones || {};
        return Object.keys(z);
    }

    // Theme accessors with dark-slate fallbacks.
    function t(key, fallback) {
        var theme = doc.theme || {};
        return (theme[key] !== undefined) ? theme[key] : fallback;
    }

    function parse() {
        try {
            var parsed = JSON.parse(view.text());
            if (parsed && typeof parsed === "object")
                doc = parsed;
        } catch (err) {
            console.warn("LayoutDoc: shell-layout.json parse failed:", err);
        }
    }

    property var view: FileView {
        id: view
        path: Quickshell.env("HOME") + "/.config/aegis/shell-layout.json"
        watchChanges: true
        onLoaded: root.parse()
        onFileChanged: {
            // FileView reloads automatically; parse the fresh text.
            Qt.callLater(root.parse);
        }
        onLoadFailed: function (error) {
            console.warn("LayoutDoc: layout file missing:", path, error);
        }
    }
}
