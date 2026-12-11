pragma Singleton
// Live layout + optional Matugen palette. Both files are watched independently.
import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: root

    property var doc: ({ "theme": {}, "zones": {}, "widgets": {} })
    property var paletteTheme: ({})

    property var zoneOrder: {
        var zones = doc.zones || {};
        return Object.keys(zones);
    }

    function t(key, fallback) {
        if (paletteTheme[key] !== undefined)
            return paletteTheme[key];
        var theme = doc.theme || {};
        return theme[key] !== undefined ? theme[key] : fallback;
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

    function color(value) {
        if (typeof value === "string")
            return value;
        if (value && typeof value.hex === "string")
            return value.hex;
        return undefined;
    }

    function applyPalette() {
        try {
            var parsed = JSON.parse(paletteView.text());
            var colors = parsed.colors || parsed;
            colors = colors.dark || colors;
            var primary = color(colors.primary);
            if (!primary)
                return;
            var theme = {};
            theme.accent = primary;
            theme.accentSoft = color(colors.primary_fixed) || color(colors.primary_container) || primary;
            theme.bg0 = color(colors.background);
            theme.bg1 = color(colors.surface_container) || color(colors.surface);
            theme.bg2 = color(colors.surface_container_high) || color(colors.surface_variant);
            theme.fg = color(colors.on_background);
            theme.dim = color(colors.on_surface_variant);
            paletteTheme = theme;
        } catch (err) {
            console.warn("LayoutDoc: Matugen palette parse failed:", err);
        }
    }

    property var paletteView: FileView {
        id: paletteView
        path: Quickshell.env("HOME") + "/.local/share/aegis/theme.json"
        watchChanges: true
        onLoaded: root.applyPalette()
        onFileChanged: Qt.callLater(root.applyPalette)
    }

    property var view: FileView {
        id: view
        path: Quickshell.env("HOME") + "/.config/aegis/shell-layout.json"
        watchChanges: true
        onLoaded: root.parse()
        onFileChanged: Qt.callLater(root.parse)
        onLoadFailed: function(error) {
            console.warn("LayoutDoc: layout file missing:", path, error);
        }
    }
}
