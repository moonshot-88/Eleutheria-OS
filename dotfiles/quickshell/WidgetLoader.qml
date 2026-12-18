// ---------------------------------------------------------------------------
// WidgetLoader — maps a widget slot id from the layout to its component.
// The widget spec (kind, rpc, poll interval, icon…) comes from
// shell-layout.json, so the mapping table below is the ONLY place that
// knows component names.
// ---------------------------------------------------------------------------
import QtQuick
import Quickshell

Loader {
    id: loader

    required property string widgetId
    property string zoneEdge: "top"
    property int zoneHeight: 28

    property var spec: (LayoutDoc.doc.widgets || {})[widgetId] || ({})

    sourceComponent: {
        var kind = spec.kind || "";
        if (widgetId === "spacer" || kind === "spacer")
            return spacerComp;
        if (kind === "local" && widgetId === "clock")
            return clockComp;
        if (kind === "exec")
            return execComp;
        if (kind === "hyprland")
            return hyprComp;
        if (kind === "tray")
            return trayComp;
        if (kind === "pinned")
            return pinnedComp;
        if (kind === "rpc")
            return rpcComp;
        if (kind === "exec-json")
            return execJsonComp;
        if (kind === "windows")
            return windowsComp;
        return unknownComp;
    }

    Component { id: spacerComp; Spacer {} }
    Component {
        id: clockComp
        Clock { spec: loader.spec }
    }
    Component {
        id: execComp
        ExecButton { spec: loader.spec }
    }
    Component {
        id: hyprComp
        HyprSource { spec: loader.spec }
    }
    Component {
        id: trayComp
        Tray {}
    }
    Component {
        id: pinnedComp
        PinnedApps { spec: loader.spec }
    }
    Component {
        id: rpcComp
        RpcWidget {
            spec: loader.spec
            zoneEdge: loader.zoneEdge
            expandedZone: loader.zoneHeight > 100 || loader.zoneEdge === "left"
                          || loader.zoneEdge === "right"
        }
    }
    Component {
        id: execJsonComp
        AuditScore { spec: loader.spec }
    }
    Component {
        id: windowsComp
        WindowsButton { spec: loader.spec }
    }
    Component {
        id: unknownComp
        Text {
            text: "?" + loader.widgetId
            color: LayoutDoc.t("bad", "#f87171")
            font.pixelSize: LayoutDoc.t("fontSize", 12)
        }
    }
}
