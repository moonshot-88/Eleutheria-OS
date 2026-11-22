// ---------------------------------------------------------------------------
// RpcWidget — every aegisd-fed widget in one data-driven component.
// Pill form for bars; when the hosting zone is tall (control center,
// process drawer) the detail view renders inline instead.
// Supported rpc methods: telemetry.snapshot, audio.state, opsec.vpn,
// killswitch.list, procs.top.
// ---------------------------------------------------------------------------
import QtQuick
import QtQuick.Layouts

Item {
    id: root
    property var spec: ({})
    property bool expandedZone: false

    property var data: null
    property bool expanded: false

    implicitWidth: expandedZone ? 340
                                : (pillRow.implicitWidth + 16)
    implicitHeight: expandedZone ? detailColumn.implicitHeight + 16
                                 : 22

    function rpc() { return spec.rpc || ""; }
    function params() { return spec.rpcParams || {}; }

    // Poll the daemon.
    Component.onCompleted: {
        Aegisd.poll(root, rpc(), params(),
                    spec.poll_ms || 2000,
                    function (result) { if (result) root.data = result; });
    }

    function act(method, params) {
        Aegisd.call(method, params, function () {
            Aegisd.call(rpc(), root.params(),
                        function (r) { if (r) root.data = r; });
        });
    }

    // ---- pill summary text per method -------------------------------------
    function pillText() {
        var d = root.data;
        var icon = (spec.icon ? spec.icon + " " : "");
        if (!d)
            return icon + "…";
        if (rpc() === "telemetry.snapshot")
            return icon + Math.round(d.cpu.total_pct) + "% · " +
                   Math.round(d.mem.used_mb / 1024) + "G";
        if (rpc() === "audio.state") {
            var sink = defaultSink(d);
            if (!sink)
                return icon + "no sink";
            return icon + (sink.mute ? "muted" : sink.volume_pct + "%");
        }
        if (rpc() === "opsec.vpn") {
            if (!d.available)
                return icon + "vpn n/a";
            return icon + (d.active ? "up" : "down");
        }
        if (rpc() === "killswitch.list") {
            var bits = [];
            bits.push(d.wifi && d.wifi.enabled ? "wifi" : "✗wifi");
            bits.push(d.bluetooth && d.bluetooth.enabled ? "bt" : "✗bt");
            bits.push(d.webcam && d.webcam.enabled ? "cam" : "✗cam");
            bits.push(d.microphone && d.microphone.enabled ? "mic" : "✗mic");
            return icon + bits.join(" ");
        }
        if (rpc() === "procs.top") {
            if (d.length === 0)
                return icon + "idle";
            return icon + d[0].name + " " + Math.round(d[0].cpu_pct) + "%";
        }
        return icon + "?";
    }

    function defaultSink(d) {
        if (!d.sinks)
            return null;
        for (var i = 0; i < d.sinks.length; i++)
            if (d.sinks[i].is_default)
                return d.sinks[i];
        return d.sinks.length ? d.sinks[0] : null;
    }

    function pillColor() {
        var d = root.data;
        if (!d)
            return LayoutDoc.t("dim", "#9ca3af");
        if (rpc() === "opsec.vpn") {
            if (!d.available)
                return LayoutDoc.t("dim", "#9ca3af");
            return d.active ? LayoutDoc.t("good", "#34d399")
                            : LayoutDoc.t("bad", "#f87171");
        }
        if (rpc() === "telemetry.snapshot")
            return d.cpu.total_pct > 85 ? LayoutDoc.t("warn", "#fbbf24")
                                        : LayoutDoc.t("fg", "#e5e7eb");
        return LayoutDoc.t("fg", "#e5e7eb");
    }

    // ---- pill (bar form) ---------------------------------------------------
    Rectangle {
        visible: !root.expandedZone
        anchors.fill: parent
        radius: 6
        color: root.expanded ? LayoutDoc.t("bg2", "#1f2430") : "transparent"

        Row {
            id: pillRow
            anchors.centerIn: parent
            Text {
                text: root.pillText()
                color: root.pillColor()
                font.family: LayoutDoc.t("monoFamily", "JetBrainsMono Nerd Font")
                font.pixelSize: LayoutDoc.t("fontSize", 12)
            }
        }
        TapHandler { onTapped: root.expanded = !root.expanded }
        ToolTip.text: root.spec.label || root.rpc()
        ToolTip.visible: hover.hovered
        ToolTip.delay: 500
        HoverHandler { id: hover }
    }

    // Drop-down detail under the pill (bar zones only).
    Rectangle {
        visible: !root.expandedZone && root.expanded && root.data
        anchors.top: parent.bottom
        anchors.topMargin: 6
        anchors.right: parent.right
        width: Math.max(300, detailColumn.implicitWidth + 20)
        height: detailColumn.implicitHeight + 20
        radius: LayoutDoc.t("radius", 10)
        color: LayoutDoc.t("bg1", "#161922")
        border.color: LayoutDoc.t("bg2", "#1f2430")
        border.width: 1
        z: 100

        Loader {
            anchors.fill: parent
            anchors.margins: 10
            sourceComponent: detailComp
        }
    }

    // Inline detail (drawer / control center zones).
    Loader {
        visible: root.expandedZone
        anchors.fill: parent
        anchors.margins: 8
        sourceComponent: root.expandedZone ? detailComp : null
    }

    // ---- the detail view, shared by both presentations ---------------------
    Component {
        id: detailComp

        ColumnLayout {
            id: detailColumn
            spacing: 6

            Text {
                text: root.spec.label || root.rpc()
                color: LayoutDoc.t("accentSoft", "#a5b4fc")
                font.bold: true
                font.pixelSize: LayoutDoc.t("fontSize", 12) + 1
            }

            // telemetry.snapshot ------------------------------------------------
            GridLayout {
                visible: root.rpc() === "telemetry.snapshot" && root.data
                columns: 2
                columnSpacing: 12
                rowSpacing: 2

                Repeater {
                    model: (root.data && root.data.cpu) ? root.data.cpu.cores : []
                    delegate: Text {
                        text: "cpu" + modelData.core + "  " +
                              Math.round(modelData.pct) + "%  " +
                              Math.round(modelData.mhz) + "MHz"
                        color: LayoutDoc.t("fg", "#e5e7eb")
                        font.family: LayoutDoc.t("monoFamily", "monospace")
                        font.pixelSize: 11
                    }
                }
                Text {
                    text: "RAM " + (root.data ? root.data.mem.used_mb : 0) +
                          " / " + (root.data ? root.data.mem.total_mb : 0) + " MB"
                    color: LayoutDoc.t("dim", "#9ca3af")
                    font.pixelSize: 11
                    Layout.columnSpan: 2
                }
                Text {
                    visible: root.data && root.data.gpu && root.data.gpu.length > 0
                    text: visible ? ("GPU " + root.data.gpu[0].temp_c + "°C  " +
                          (root.data.gpu[0].util_pct || 0) + "%") : ""
                    color: LayoutDoc.t("dim", "#9ca3af")
                    font.pixelSize: 11
                    Layout.columnSpan: 2
                }
            }

            // audio.state --------------------------------------------------------
            ColumnLayout {
                visible: (root.rpc() === "audio.state") && root.data
                spacing: 4

                Repeater {
                    model: root.data && root.data.sinks ? root.data.sinks : []
                    delegate: RowLayout {
                        spacing: 8
                        Text {
                            text: modelData.description
                            color: LayoutDoc.t("fg", "#e5e7eb")
                            font.pixelSize: 11
                            Layout.preferredWidth: 140
                            elide: Text.ElideRight
                        }
                        SliderCompat {
                            Layout.fillWidth: true
                            value: modelData.volume_pct
                            onMoved: function (v) {
                                root.act("audio.set_volume",
                                         {"device": modelData.id, "percent": v});
                            }
                        }
                        Text {
                            text: (modelData.mute ? "󰝟 " : "󰕾 ") + modelData.volume_pct + "%"
                            color: modelData.mute ? LayoutDoc.t("bad", "#f87171")
                                                  : LayoutDoc.t("fg", "#e5e7eb")
                            font.pixelSize: 11
                            TapHandler {
                                onTapped: root.act("audio.set_mute",
                                    {"device": modelData.id,
                                     "mute": !modelData.mute})
                            }
                        }
                    }
                }
            }

            // opsec.vpn -----------------------------------------------------------
            ColumnLayout {
                visible: root.rpc() === "opsec.vpn" && root.data
                spacing: 3
                Repeater {
                    model: (root.data && root.data.interfaces) ? root.data.interfaces : []
                    delegate: Text {
                        text: modelData.interface + "  ⇅ " +
                              modelData.rx_mb + " / " + modelData.tx_mb + " MB" +
                              "  peers:" + modelData.peers.length
                        color: LayoutDoc.t("fg", "#e5e7eb")
                        font.family: LayoutDoc.t("monoFamily", "monospace")
                        font.pixelSize: 11
                    }
                }
                Text {
                    visible: root.data && !root.data.available
                    text: root.data ? (root.data.reason || "probe unavailable") : ""
                    color: LayoutDoc.t("warn", "#fbbf24")
                    font.pixelSize: 11
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                }
            }

            // killswitch.list -------------------------------------------------------
            GridLayout {
                visible: root.rpc() === "killswitch.list" && root.data
                columns: 2
                rowSpacing: 6
                columnSpacing: 8

                Repeater {
                    model: ["wifi", "bluetooth", "webcam", "microphone"]
                    delegate: Rectangle {
                        property string target: modelData
                        property var st: root.data ? root.data[target] : null
                        implicitWidth: 150
                        implicitHeight: 30
                        radius: 6
                        color: (st && st.enabled)
                               ? LayoutDoc.t("bg2", "#1f2430")
                               : LayoutDoc.t("bad", "#f87171")

                        Text {
                            anchors.centerIn: parent
                            text: target + (st ? (st.enabled ? "  on" : "  off")
                                              : "  n/a")
                            color: (st && st.enabled)
                                   ? LayoutDoc.t("fg", "#e5e7eb")
                                   : LayoutDoc.t("bg0", "#0d0f14")
                            font.pixelSize: 11
                        }
                        TapHandler {
                            enabled: st !== null && st.enabled !== null
                            onTapped: root.act("killswitch.set",
                                {"target": target, "enable": !(st.enabled)})
                        }
                    }
                }
            }

            // procs.top ---------------------------------------------------------------
            ColumnLayout {
                visible: root.rpc() === "procs.top" && root.data
                spacing: 2

                Repeater {
                    model: root.data ? root.data : []
                    delegate: RowLayout {
                        spacing: 8
                        Text {
                            text: modelData.name
                            color: LayoutDoc.t("fg", "#e5e7eb")
                            font.pixelSize: 11
                            font.family: LayoutDoc.t("monoFamily", "monospace")
                            Layout.preferredWidth: 150
                            elide: Text.ElideRight
                        }
                        Text {
                            text: Math.round(modelData.cpu_pct) + "%"
                            color: modelData.cpu_pct > 50
                                   ? LayoutDoc.t("warn", "#fbbf24")
                                   : LayoutDoc.t("dim", "#9ca3af")
                            font.pixelSize: 11
                            font.family: LayoutDoc.t("monoFamily", "monospace")
                            Layout.preferredWidth: 44
                            horizontalAlignment: Text.AlignRight
                        }
                        Text {
                            text: Math.round(modelData.rss_mb) + "M"
                            color: LayoutDoc.t("dim", "#9ca3af")
                            font.pixelSize: 11
                            font.family: LayoutDoc.t("monoFamily", "monospace")
                            Layout.preferredWidth: 56
                            horizontalAlignment: Text.AlignRight
                        }
                        Text {
                            text: "kill"
                            color: LayoutDoc.t("bad", "#f87171")
                            font.pixelSize: 11
                            TapHandler {
                                onTapped: root.act("procs.kill",
                                    {"pid": modelData.pid})
                            }
                        }
                        Text {
                            text: "-10"
                            color: LayoutDoc.t("dim", "#9ca3af")
                            font.pixelSize: 11
                            TapHandler {
                                onTapped: root.act("procs.renice",
                                    {"pid": modelData.pid,
                                     "nice": Math.min(19, modelData.nice + 10)})
                            }
                        }
                    }
                }
            }
        }
    }
}
