// JoeOS monitor settings: talks to scripts/monitors.py and asks "keep these settings?" on every
// screen after a change. The look of the tab itself is in MonitorSettings.qml.
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "MonitorLogic.js" as Logic

Scope {
    id: svc

    property var theme                    // shell.qml's root (colours, fonts, animMs)
    property var live: []                 // how the screens are now
    property var draft: []                // how you're setting them up
    property string sel: ""               // the screen picked on the map
    property bool busy: false
    property int countdown: 0             // seconds left to press Keep
    property var problems: []             // what a screen refused
    property string note: ""
    property bool noteBad: false
    readonly property bool testing: countdown > 0
    readonly property bool dirty: draft.length > 0 && !Logic.same(draft, live)
    signal hyprReloaded()                     // Hyprland re-read its config: shell.qml puts live settings back

    readonly property string script: Quickshell.env("HOME") + "/.config/quickshell/scripts/monitors.py"

    function refresh() { if (!busy && !testing && !job.running) run(["list"]); }
    function edit(id, key, value) { note = ""; draft = Logic.change(draft, id, key, value); }
    function move(id, x, y) { note = ""; draft = Logic.place(Logic.copy(draft), id, x, y); }
    function best(id) { note = ""; draft = Logic.best(draft, id); }
    function undo() { note = ""; draft = Logic.copy(live); }
    function apply() { if (dirty && !busy && !testing) run(["apply", JSON.stringify(draft)]); }
    function keep() { if (testing) { countdown = 0; run(["keep"]); } }
    function revert() { if (testing) { countdown = 0; run(["revert"]); } }

    function run(args) {
        if (job.running) { queue.args = args; queue.restart(); return; }
        busy = args[0] !== "list";
        job.what = args[0];
        job.command = ["python3", script].concat(args);
        job.running = true;
    }
    Timer { id: queue; property var args: []; interval: 300; onTriggered: svc.run(args) }

    function load(screens) {
        const wasDirty = dirty, before = live.map(s => s.id).sort().join();
        live = screens;
        if (!wasDirty || before !== screens.map(s => s.id).sort().join() || job.what !== "list")
            draft = Logic.copy(screens);
        if (!Logic.find(screens, sel)) sel = screens.length ? (screens.find(s => s.main) || screens[0]).id : "";
    }
    function say(text, bad) { note = text; noteBad = bad; }

    Process {
        id: job
        property string what: ""
        stdout: StdioCollector {
            onStreamFinished: {
                let r = null;
                try { r = JSON.parse(text); } catch (e) {}
                svc.busy = false;
                if (!r || r.error) {
                    svc.say(r ? r.error + "." : "Couldn't read your screens. Is Hyprland running?", true);
                    if (job.what === "keep") svc.run(["list"]);
                    return;
                }
                if (job.what === "apply") {
                    svc.problems = r.problems || [];
                    svc.countdown = 15;
                    return;
                }
                svc.load(r.screens || []);
                if (job.what === "keep") {
                    if (svc.problems.length) svc.say(svc.problems.join(" "), true);
                    else svc.say("Saved. These stay after a restart.", false);
                    settled.restart();
                } else if (job.what === "revert") {
                    svc.say("Back to your old settings.", false);
                    settled.restart();
                }
            }
        }
    }
    Timer { id: settled; interval: 1200; onTriggered: svc.hyprReloaded() }
    Timer {
        interval: 1000
        repeat: true
        running: svc.testing
        onTriggered: if (svc.countdown <= 1) svc.revert(); else svc.countdown -= 1
    }
    Timer { interval: 4000; running: true; onTriggered: svc.refresh() }     // ready before you open the tab
    // a screen was plugged in or out
    Connections {
        target: Quickshell
        function onScreensChanged() { plugged.restart(); }
    }
    Timer { id: plugged; interval: 1500; onTriggered: if (svc.live.length) svc.refresh() }

    // ---- "keep these settings?", on every screen so you can always reach it ----
    Variants {
        model: svc.testing ? Quickshell.screens : []
        PanelWindow {
            id: ask
            required property var modelData
            screen: modelData
            implicitWidth: 420
            implicitHeight: askCol.implicitHeight + 48
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell-monitors"

            Rectangle {
                anchors.fill: parent
                radius: 28
                color: Qt.rgba(svc.theme.bg.r, svc.theme.bg.g, svc.theme.bg.b, 0.97)
                border.width: 1
                border.color: svc.theme.glassEdge

                ColumnLayout {
                    id: askCol
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 24 }
                    spacing: 14
                    Text {
                        Layout.fillWidth: true
                        text: "Keep these screen settings?"
                        color: svc.theme.fg
                        font.pixelSize: 19
                        font.bold: true
                    }
                    Text {
                        Layout.fillWidth: true
                        text: (svc.problems.length ? svc.problems.join(" ") + "\n" : "")
                            + "Going back to the old ones in " + svc.countdown + (svc.countdown === 1 ? " second." : " seconds.")
                        color: svc.problems.length ? svc.theme.danger : svc.theme.muted
                        font.pixelSize: 13
                        wrapMode: Text.Wrap
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 4
                        radius: 2
                        color: svc.theme.overlay
                        Rectangle {
                            width: parent.width * svc.countdown / 15
                            height: parent.height
                            radius: 2
                            color: svc.theme.accent
                            Behavior on width { NumberAnimation { duration: 900 } }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Repeater {
                            model: [{ t: "Go back", keep: false }, { t: "Keep", keep: true }]
                            delegate: Rectangle {
                                id: ab
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 44
                                radius: 16
                                color: ab.modelData.keep ? svc.theme.accent : (abm.containsMouse ? svc.theme.overlay : svc.theme.surface)
                                scale: abm.pressed ? 0.96 : 1
                                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutBack } }
                                Text {
                                    anchors.centerIn: parent
                                    text: ab.modelData.t
                                    color: ab.modelData.keep ? svc.theme.bg : svc.theme.fg
                                    font.pixelSize: 14
                                    font.bold: true
                                }
                                MouseArea {
                                    id: abm
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: ab.modelData.keep ? svc.keep() : svc.revert()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
