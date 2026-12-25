// JoeOS Monitors tab: every setting for every screen. Shown by shell.qml in the right panel.
// Nothing changes until Apply, and Apply undoes itself unless you press Keep.
import QtQuick
import QtQuick.Layouts
import "MonitorLogic.js" as Logic

Item {
    id: ms

    property var theme                    // shell.qml's root (colours, fonts, animMs)
    property var svc                      // MonitorService.qml
    readonly property var list: svc.draft
    readonly property var cur: Logic.find(svc.draft, svc.sel)
    readonly property var was: Logic.find(svc.live, svc.sel)
    readonly property bool many: list.length > 1
    readonly property bool on: cur !== null && cur.enabled && cur.mirror === ""
    property bool allRes: false
    onCurChanged: if (!cur) allRes = false

    // the fastest rate this screen offers at the resolution it's running
    readonly property string topHz: was ? (Logic.rates(was, was.res)[0] || was.hz) : "0"
    readonly property bool slow: was !== null && was.enabled && !was.chosen && Number(topHz) - Number(was.hz) > 1

    component Chip: Rectangle {
        id: chip
        property string label: ""
        property string tag: ""
        property bool active: false
        signal clicked()
        implicitWidth: chipRow.implicitWidth + 24
        implicitHeight: 34
        radius: 11
        color: chip.active ? ms.theme.accent : (cm.containsMouse ? ms.theme.overlay : "transparent")
        border.width: chip.active ? 0 : 1
        border.color: ms.theme.glassEdge
        scale: cm.pressed ? 0.94 : 1
        Behavior on color { ColorAnimation { duration: 150 } }
        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }
        Row {
            id: chipRow
            anchors.centerIn: parent
            spacing: 6
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: chip.label
                color: chip.active ? ms.theme.bg : ms.theme.fg
                font.pixelSize: 13
                font.bold: chip.active
            }
            Text {
                visible: chip.tag !== ""
                anchors.verticalCenter: parent.verticalCenter
                text: chip.tag
                color: chip.active ? ms.theme.bg : ms.theme.muted
                font.pixelSize: 11
            }
        }
        MouseArea { id: cm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: chip.clicked() }
    }

    // a title, a row of choices and a line that explains the one you picked
    component Choice: ColumnLayout {
        id: ch
        property string title: ""
        property string help: ""
        property var options: []          // [{ v: value, t: label, tag: "" }]
        property var value
        signal picked(var v)
        Layout.fillWidth: true
        spacing: 8
        Text { text: ch.title; color: ms.theme.fg; font.pixelSize: 13; font.bold: true }
        Flow {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: ch.options
                delegate: Chip {
                    required property var modelData
                    label: modelData.t
                    tag: modelData.tag || ""
                    active: typeof modelData.v === "number" && typeof ch.value === "number" ? Math.abs(modelData.v - ch.value) < 0.001 : modelData.v === ch.value
                    onClicked: ch.picked(modelData.v)
                }
            }
        }
        Text {
            visible: ch.help !== ""
            Layout.fillWidth: true
            text: ch.help
            color: ms.theme.muted
            font.pixelSize: 12
            wrapMode: Text.Wrap
        }
    }

    component Button: Rectangle {
        id: btn
        property string label: ""
        property bool primary: false
        signal clicked()
        implicitWidth: bt.implicitWidth + 32
        implicitHeight: 42
        radius: 15
        color: btn.primary ? (bm.containsMouse ? Qt.lighter(ms.theme.accent, 1.08) : ms.theme.accent)
                           : (bm.containsMouse ? ms.theme.overlay : ms.theme.surface)
        border.width: btn.primary ? 0 : 1
        border.color: ms.theme.glassEdge
        scale: bm.pressed ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutBack } }
        Text { id: bt; anchors.centerIn: parent; text: btn.label; color: btn.primary ? ms.theme.bg : ms.theme.fg; font.pixelSize: 14; font.bold: true }
        MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: btn.clicked() }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: 12

        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: col.implicitHeight + 6
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: col
                width: flick.width
                spacing: 18

                RowLayout {
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: "Monitors"; color: ms.theme.fg; font.pixelSize: 17; font.bold: true }
                    Text {
                        text: ms.list.length + (ms.list.length === 1 ? " screen" : " screens")
                        color: ms.theme.muted
                        font.pixelSize: 12
                    }
                }

                // ---- map: click a screen to change it, drag it to where it stands on your desk ----
                Rectangle {
                    id: map
                    Layout.fillWidth: true
                    Layout.preferredHeight: 168
                    radius: 20
                    color: ms.theme.surface
                    border.width: 1
                    border.color: ms.theme.glassEdge
                    clip: true

                    readonly property var lit: ms.list.filter(Logic.shown)
                    readonly property var off: ms.list.filter(s => !Logic.shown(s))
                    readonly property real room: height - (off.length ? 44 : 0)
                    readonly property var area: {
                        let w = 1, h = 1;
                        for (const s of lit) { const z = Logic.size(s); w = Math.max(w, s.x + z.w); h = Math.max(h, s.y + z.h); }
                        return { w: w, h: h };
                    }
                    readonly property real k: Math.min((width - 40) / area.w, (room - 36) / area.h)
                    readonly property real ox: (width - area.w * k) / 2
                    readonly property real oy: (room - area.h * k) / 2

                    Repeater {
                        model: map.lit
                        delegate: Rectangle {
                            id: tile
                            required property var modelData
                            required property int index
                            readonly property bool picked: modelData.id === ms.svc.sel
                            readonly property real homeX: map.ox + modelData.x * map.k + 2
                            readonly property real homeY: map.oy + modelData.y * map.k + 2
                            x: homeX
                            y: homeY
                            z: drag.active ? 5 : 0
                            width: Math.max(24, Logic.size(modelData).w * map.k - 4)
                            height: Math.max(24, Logic.size(modelData).h * map.k - 4)
                            radius: 9
                            color: tile.picked ? ms.theme.accent : ms.theme.overlay
                            border.width: 1
                            border.color: ms.theme.glassEdge
                            opacity: drag.active ? 0.85 : 1

                            Column {
                                anchors.centerIn: parent
                                spacing: 1
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: Math.min(implicitWidth, tile.width - 8)
                                    elide: Text.ElideRight
                                    text: tile.modelData.label
                                    color: tile.picked ? ms.theme.bg : ms.theme.fg
                                    font.pixelSize: 13
                                    font.bold: true
                                }
                                Text {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    text: Logic.hzText(tile.modelData.hz) + " Hz" + (ms.many && tile.modelData.main ? "  ·  main" : "")
                                    color: tile.picked ? ms.theme.bg : ms.theme.muted
                                    font.pixelSize: 11
                                }
                            }
                            TapHandler { onTapped: ms.svc.sel = tile.modelData.id }
                            HoverHandler { cursorShape: ms.many ? Qt.OpenHandCursor : Qt.PointingHandCursor }
                            DragHandler {
                                id: drag
                                enabled: map.lit.length > 1
                                onActiveChanged: {
                                    if (active) { ms.svc.sel = tile.modelData.id; return; }
                                    const nx = (tile.x - map.ox - 2) / map.k, ny = (tile.y - map.oy - 2) / map.k, id = tile.modelData.id;
                                    tile.x = Qt.binding(() => tile.homeX);
                                    tile.y = Qt.binding(() => tile.homeY);
                                    ms.svc.move(id, nx, ny);
                                }
                            }
                        }
                    }
                    // screens that are off or showing a copy
                    Row {
                        anchors { bottom: parent.bottom; left: parent.left; margins: 10 }
                        spacing: 6
                        Repeater {
                            model: map.off
                            delegate: Chip {
                                required property var modelData
                                label: modelData.label
                                tag: modelData.enabled ? "copy" : "off"
                                active: modelData.id === ms.svc.sel
                                onClicked: ms.svc.sel = modelData.id
                            }
                        }
                    }
                }
                Text {
                    visible: map.lit.length > 1
                    Layout.fillWidth: true
                    Layout.topMargin: -10
                    text: "Drag the screens to match your desk."
                    color: ms.theme.muted
                    font.pixelSize: 12
                }

                // ---- the picked screen ----
                RowLayout {
                    visible: ms.cur !== null
                    Layout.fillWidth: true
                    spacing: 10
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Text {
                            Layout.fillWidth: true
                            text: ms.cur ? ms.cur.label : ""
                            color: ms.theme.fg
                            font.pixelSize: 16
                            font.bold: true
                            elide: Text.ElideRight
                        }
                        Text {
                            Layout.fillWidth: true
                            text: !ms.was ? "" : ms.was.name + "  ·  " + (!ms.was.enabled ? "off" : ms.was.mirror !== "" ? "copying " + ms.was.mirror
                                : "now " + Logic.resText(ms.was.res) + " at " + Logic.hzText(ms.was.hz) + " Hz")
                            color: ms.theme.muted
                            font.pixelSize: 12
                            elide: Text.ElideRight
                        }
                    }
                    Rectangle {       // on / off
                        visible: ms.many
                        implicitWidth: 50
                        implicitHeight: 28
                        radius: 14
                        readonly property bool on: ms.cur !== null && ms.cur.enabled
                        // the last screen can't be turned off
                        readonly property bool locked: on && ms.on && map.lit.length < 2
                        opacity: locked ? 0.4 : 1
                        color: on ? ms.theme.accent : ms.theme.overlay
                        Rectangle {
                            width: 22; height: 22; radius: 11; y: 3
                            x: parent.on ? 25 : 3
                            color: parent.on ? ms.theme.bg : ms.theme.fg
                            Behavior on x { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                        }
                        MouseArea {
                            anchors.fill: parent
                            enabled: !parent.locked
                            cursorShape: Qt.PointingHandCursor
                            onClicked: ms.svc.edit(ms.svc.sel, "enabled", !parent.on)
                        }
                    }
                }

                // ---- running slower than it can ----
                Rectangle {
                    visible: ms.slow && ms.on && Number(ms.cur.hz) < Number(ms.topHz) - 1
                    Layout.fillWidth: true
                    implicitHeight: slowRow.implicitHeight + 24
                    radius: 16
                    color: ms.theme.surface
                    border.width: 1
                    border.color: ms.theme.accent
                    RowLayout {
                        id: slowRow
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 14 }
                        spacing: 12
                        Text {
                            Layout.fillWidth: true
                            text: ms.was ? "Running at " + Logic.hzText(ms.was.hz) + " Hz, but it can do " + Logic.hzText(ms.topHz) + " Hz." : ""
                            color: ms.theme.fg
                            font.pixelSize: 13
                            wrapMode: Text.Wrap
                        }
                        Button { label: "Use " + Logic.hzText(ms.topHz) + " Hz"; primary: true; onClicked: { ms.svc.edit(ms.svc.sel, "hz", ms.topHz); ms.svc.apply(); } }
                    }
                }

                Choice {
                    visible: ms.on
                    title: "Refresh rate"
                    value: ms.cur ? ms.cur.hz : ""
                    options: {
                        if (!ms.cur) return [];
                        const r = Logic.rates(ms.cur, ms.cur.res);
                        return r.map((h, i) => ({ v: h, t: Logic.hzText(h) + " Hz", tag: i === 0 && r.length > 1 ? "fastest" : "" }));
                    }
                    help: "Missing your screen's top speed? Try DisplayPort, a better cable, or the overclock option in the monitor's own menu."
                    onPicked: v => ms.svc.edit(ms.svc.sel, "hz", v)
                }

                Choice {
                    visible: ms.on
                    title: "Resolution"
                    value: ms.cur ? ms.cur.res : ""
                    options: {
                        if (!ms.cur) return [];
                        const all = ms.cur.modes, few = all.filter((m, i) => i < 5 || m.res === ms.cur.res);
                        const out = (ms.allRes ? all : few).map(m => ({ v: m.res, t: Logic.resText(m.res), tag: m === all[0] ? "best" : "" }));
                        if (all.length > few.length) out.push({ v: "*", t: ms.allRes ? "Show less" : "Show all " + all.length });
                        return out;
                    }
                    onPicked: v => { if (v === "*") ms.allRes = !ms.allRes; else ms.svc.edit(ms.svc.sel, "res", v); }
                }

                Choice {
                    visible: ms.on
                    title: "Size of everything"
                    value: ms.cur ? ms.cur.scale : 1
                    options: ms.cur ? Logic.scales(ms.cur).map(s => ({ v: s, t: Math.round(s * 100) + "%" })) : []
                    onPicked: v => ms.svc.edit(ms.svc.sel, "scale", v)
                }

                Choice {
                    visible: ms.on
                    title: "Variable refresh (G-Sync / FreeSync)"
                    value: ms.cur ? ms.cur.vrr : 0
                    options: [{ v: 0, t: "Off" }, { v: 3, t: "Games" }, { v: 2, t: "Fullscreen" }, { v: 1, t: "Always" }]
                    help: !ms.cur ? "" : !ms.cur.canVrr ? "This screen says it doesn't support it. It may be switched off in the monitor's own menu."
                        : ms.cur.vrr === 1 ? "Always on. If the brightness flickers on the desktop, pick Games."
                        : ms.cur.vrr === 0 ? "The screen always runs at its full speed." : "Matches the screen to the game's FPS, so there's no tearing."
                    onPicked: v => ms.svc.edit(ms.svc.sel, "vrr", v)
                }

                Choice {
                    visible: ms.on
                    title: "Colour"
                    value: ms.cur ? (ms.cur.hdr ? "hdr" : ms.cur.bit10 ? "10" : "8") : "8"
                    options: {
                        const o = [{ v: "8", t: "Normal" }, { v: "10", t: "10-bit" }];
                        if (ms.cur && (ms.cur.canHdr || ms.cur.hdr)) o.push({ v: "hdr", t: "HDR" });
                        return o;
                    }
                    help: value === "hdr" ? "For HDR games and videos. Everything else can look a little different."
                        : value === "10" ? "Smoother gradients. Some screens can't do this at their top speed, and some recorders show it wrong." : ""
                    onPicked: v => { ms.svc.edit(ms.svc.sel, "hdr", v === "hdr"); ms.svc.edit(ms.svc.sel, "bit10", v !== "8"); }
                }
                Choice {
                    visible: ms.on && ms.cur.hdr
                    title: "Desktop brightness in HDR"
                    value: ms.cur ? ms.cur.sdr : 1
                    options: [1, 1.2, 1.4, 1.6, 2].map(v => ({ v: v, t: Math.round(v * 100) + "%" }))
                    onPicked: v => ms.svc.edit(ms.svc.sel, "sdr", v)
                }

                Choice {
                    visible: ms.on
                    title: "Rotation"
                    value: ms.cur ? ms.cur.transform : 0
                    options: [{ v: 0, t: "Normal" }, { v: 1, t: "90°" }, { v: 2, t: "180°" }, { v: 3, t: "270°" }]
                    onPicked: v => ms.svc.edit(ms.svc.sel, "transform", v)
                }

                Choice {
                    visible: ms.many && ms.cur !== null && ms.cur.enabled
                    title: "What it shows"
                    value: ms.cur ? ms.cur.mirror : ""
                    options: {
                        const o = [{ v: "", t: "Its own desktop" }];
                        // only offer screens that stay on, so there's always something to copy
                        for (const s of map.lit) if (s.id !== ms.svc.sel) o.push({ v: s.name, t: "Copy of " + s.label });
                        if (ms.cur && ms.cur.mirror !== "" && !o.some(x => x.v === ms.cur.mirror)) o.push({ v: ms.cur.mirror, t: "Copy of " + ms.cur.mirror });
                        return o;
                    }
                    onPicked: v => ms.svc.edit(ms.svc.sel, "mirror", v)
                }

                Choice {
                    visible: ms.many && ms.on
                    title: "Main screen"
                    value: ms.cur ? ms.cur.main : false
                    options: ms.cur && ms.cur.main ? [{ v: true, t: "This is the main screen" }] : [{ v: true, t: "Make this the main screen" }]
                    help: "Most games open on the main screen."
                    onPicked: v => ms.svc.edit(ms.svc.sel, "main", true)
                }
            }
        }

        Text {
            visible: ms.svc.note !== ""
            Layout.fillWidth: true
            text: ms.svc.note
            color: ms.svc.noteBad ? ms.theme.danger : ms.theme.muted
            font.pixelSize: 12
            wrapMode: Text.Wrap
        }
        RowLayout {
            visible: ms.svc.dirty || ms.svc.busy
            Layout.fillWidth: true
            spacing: 10
            enabled: !ms.svc.busy && !ms.svc.testing
            opacity: enabled ? 1 : 0.5
            Button { label: "Undo"; onClicked: ms.svc.undo() }
            Button { Layout.fillWidth: true; primary: true; label: ms.svc.busy ? "Changing…" : ms.svc.testing ? "Waiting for Keep…" : "Apply"; onClicked: ms.svc.apply() }
        }
    }
}
