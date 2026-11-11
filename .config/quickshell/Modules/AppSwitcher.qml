pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// macOS-style app switcher: one icon per app, most recently used first. Hyprland owns the keys (keybinds.lua):
// SUPER+Tab enters the "switcher" submap and sends `step <session> <steps>`; letting go of SUPER sends `commit`.
// The steps are a running total and every call names its session, because each call is its own `qs ipc` process
// and they can land out of order; a late `step` for a session that has ended is dropped.
// It shows only after `holdMs`, so a quick SUPER+Tab just flips to the previous app, like Cmd+Tab.
PanelWindow {
    id: win

    required property var dock
    // SUPER+↓ hands the selected app to Mission Control's App Exposé
    property var missionControl: null

    // ---- session ----
    property string session: ""
    property var ended: []
    // frozen for the session: [{ key, raw, name, icon, wins: [toplevel] }]; quitting an app takes it out
    property var apps: []
    // the keyboard's running total from Hyprland, plus what the pointer moved the selection by
    property int steps: 0
    property int offset: 0
    readonly property int count: apps.length
    readonly property int index: count > 0 ? (((steps + offset) % count) + count) % count : 0
    readonly property var current: count > 0 ? apps[index] : null
    property bool shown: false
    readonly property int holdMs: 120

    // ---- most recently used, newest first (addresses) ----
    property var mru: []
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name !== "activewindowv2")
                return;
            const a = String(event.data);
            if (a === "" || a === ",")
                return;
            const key = win._norm(a);
            win.mru = [key].concat(win.mru.filter(x => x !== key)).slice(0, 256);
        }
    }
    function _norm(addr) {
        const a = String(addr || "");
        return a.startsWith("0x") ? a : "0x" + a;
    }

    function _build() {
        const rank = t => {
            const i = mru.indexOf(_norm(t.address));
            if (i !== -1)
                return i;
            const h = t.lastIpcObject ? t.lastIpcObject.focusHistoryID : undefined;
            return 1000 + (h === undefined ? 999 : h);
        };
        const wins = Hyprland.toplevels.values.filter(t => {
            if (!t || !t.address || !dock.isGenuineWindow(t) || (t.lastIpcObject && t.lastIpcObject.pinned))
                return false;
            // scratchpads stay out; minimized and hidden windows are parked on special:min and count
            return Desktop.isMinimized(t.address) || (t.workspace && t.workspace.id >= 1);
        }).sort((a, b) => rank(a) - rank(b));
        const byKey = new Map();
        const out = [];
        for (const t of wins) {
            const key = dock.appKey(t);
            let app = byKey.get(key);
            if (!app) {
                const raw = String(t.wayland?.appId || t.lastIpcObject?.class || "");
                const de = dock.matchDesktopEntry(raw, dock.windowTitleOf(t), t);
                app = { key: key, raw: raw, name: (de && de.name) || raw, icon: dock.iconForApp(raw, t), wins: [] };
                byKey.set(key, app);
                out.push(app);
            }
            app.wins.push(t);
        }
        return out;
    }

    function _begin(id) {
        session = id;
        apps = _build();
        offset = 0;
        targetScreen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0];
        hold.restart();
    }
    function _live(id, n) {
        if (ended.indexOf(id) !== -1)
            return false;
        if (session !== id)
            _begin(id);
        steps = n;
        watchdog.restart();
        return true;
    }
    // `resetSubmap` when the switcher ends without Hyprland's help (a click, the watchdog)
    function _end(resetSubmap) {
        ended = ended.concat([session]).slice(-16);
        session = "";
        shown = false;
        hold.stop();
        watchdog.stop();
        if (resetSubmap)
            Quickshell.execDetached(["/usr/bin/hyprctl", "eval", 'hl.dispatch(hl.dsp.submap("reset"))']);
    }

    function step(id, n) { _live(id, n); }
    function commit(id, n) {
        if (!_live(id, n))
            return;
        const app = current;
        _end(false);
        _activate(app);
    }
    function cancel(id) {
        if (session === id)
            _end(false);
        else if (ended.indexOf(id) === -1)
            ended = ended.concat([id]).slice(-16);
    }
    // what: quit | hide, on the selected app; the switcher stays open. windows: the switcher closes (Hyprland has
    // already left its submap) and the app's windows from every workspace spread out in Mission Control
    function act(id, n, what) {
        if (!_live(id, n) || !current)
            return;
        const app = current;
        if (what === "quit") {
            for (const t of app.wins)
                dock.closeToplevel(t);
            // the selection stays put, so it falls on the app after it, as on macOS
            const rest = apps.filter(a => a !== app);
            offset -= (index >= rest.length && rest.length > 0) ? 1 : 0;
            apps = rest;
            if (rest.length === 0)
                _end(true);
        } else if (what === "windows") {
            _end(false);
            if (missionControl)
                missionControl.openApp(app.wins.map(t => _norm(t.address)), "", app.name);
        } else if (what === "hide") {
            const live = app.wins.find(t => !Desktop.isMinimized(t.address));
            if (live)
                Desktop.hideApp(_norm(live.address));
        }
    }
    // pointer: select the app under it, or switch to it
    function pick(i) { offset = i - steps; }
    function choose(i) {
        pick(i);
        const app = current;
        _end(true);
        _activate(app);
    }

    // Visible windows win: the app's latest one is focused. A hidden app comes back whole; an app whose
    // windows are all minimized gets the one minimized last.
    function _activate(app) {
        if (!app)
            return;
        const wins = app.wins.filter(t => t && t.address);
        const live = wins.filter(t => !Desktop.isMinimized(t.address));
        const hidden = wins.find(t => Desktop.isHidden(t.address));
        if (hidden)
            Desktop.restore(_norm(hidden.address), live.length === 0);
        if (live.length > 0)
            dock.focusToplevel(live[0]);
        else if (!hidden && wins.length > 0)
            Desktop.restore(_norm(wins.reduce((a, b) => Desktop.minimizedAt(b.address) > Desktop.minimizedAt(a.address) ? b : a).address));
    }

    // macOS Cmd+`: the focused app's window used longest ago, so pressing it again walks through them all
    function cycleApp() {
        const a = Hyprland.activeToplevel;
        if (!a)
            return;
        const key = dock.appKey(a);
        const wins = Hyprland.toplevels.values.filter(t => t && t.address && t.workspace && t.workspace.id >= 1
            && !Desktop.isMinimized(t.address) && dock.isGenuineWindow(t) && dock.appKey(t) === key);
        if (wins.length < 2)
            return;
        const rank = t => { const i = mru.indexOf(_norm(t.address)); return i === -1 ? 1e6 : i; };
        dock.focusToplevel(wins.reduce((x, y) => rank(y) > rank(x) ? y : x));
    }

    Timer {
        id: hold
        interval: win.holdMs
        onTriggered: win.shown = win.session !== "" && win.count > 0
    }
    // a release Hyprland never reported would leave its submap on: give the keys back
    Timer {
        id: watchdog
        interval: 20000
        onTriggered: if (win.session !== "") win._end(true)
    }

    // ---- window: fixed to the screen, only the card takes input ----
    property var targetScreen: Quickshell.screens[0]
    screen: targetScreen
    WlrLayershell.namespace: "quickshell:app_switcher"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    visible: shown || card.opacity > 0
    mask: Region { item: win.shown ? card : null }

    readonly property int tile: 96
    readonly property int pad: 12
    readonly property int gap: 4

    Column {
        id: card
        anchors.centerIn: parent
        spacing: 8
        opacity: win.shown ? 1 : 0
        Behavior on opacity { Fade {} }
        scale: win.shown ? 1 : 0.9
        Behavior on scale { Spring { speed: win.shown ? "default" : "fast" } }

        // the icon toolbar: a full-round pill that follows its content
        Rectangle {
            id: bar
            anchors.horizontalCenter: parent.horizontalCenter
            width: row.width + 2 * win.pad
            height: win.tile + 2 * win.pad
            radius: height / 2
            color: Colors.surface_container_high

            // the selection: a tonal shape that glides to the chosen app and changes shape on every step
            MorphShape {
                id: blob
                readonly property var shapes: ["cookie9", "sunny", "cookie4", "softBurst"]
                property int turn: 0
                property bool springy: true
                width: win.tile
                height: win.tile
                y: win.pad
                x: win.pad + win.index * (win.tile + win.gap)
                Behavior on x { enabled: win.shown; Spring {} }
                shape: shapes[turn % shapes.length]
                fromShape: shape
                color: Colors.primary_container
                Behavior on morph { enabled: blob.springy; Spring { speed: "default" } }
                visible: win.count > 0
            }
            Connections {
                target: win
                function onIndexChanged() {
                    blob.fromShape = blob.shape;
                    blob.turn += 1;
                    blob.springy = false;
                    blob.morph = 0;
                    blob.springy = true;
                    blob.morph = 1;
                }
            }

            Row {
                id: row
                x: win.pad
                y: win.pad
                spacing: win.gap
                Repeater {
                    model: win.apps
                    delegate: Item {
                        id: cell
                        required property var modelData
                        required property int index
                        readonly property bool selected: index === win.index
                        // every window parked: hidden or minimized
                        readonly property bool away: modelData.wins.every(t => Desktop.isMinimized(t.address))
                        width: win.tile
                        height: win.tile

                        Appear { shown: win.shown; delay: Math.min(cell.index, 8) * 22; from: 0.7 }

                        Image {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -4
                            width: 56
                            height: 56
                            sourceSize: Qt.size(112, 112)
                            source: cell.modelData.icon
                            smooth: true
                            opacity: cell.away ? 0.45 : 1
                            Behavior on opacity { Fade {} }
                            scale: cell.selected ? 1.1 : 1
                            Behavior on scale { Spring {} }
                        }

                        // one dot per window (up to three), faint for a parked one
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 10
                            spacing: 3
                            Repeater {
                                model: cell.modelData.wins.slice(0, 3)
                                delegate: Rectangle {
                                    required property var modelData
                                    width: 4
                                    height: 4
                                    radius: 2
                                    color: cell.selected ? Colors.on_primary_container : Colors.on_surface_variant
                                    opacity: Desktop.isMinimized(modelData?.address) ? 0.38 : 1
                                    Behavior on opacity { Fade {} }
                                    Behavior on color { ColorFade {} }
                                }
                            }
                        }

                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            onEntered: win.pick(cell.index)
                            onClicked: win.choose(cell.index)
                        }
                    }
                }
            }
        }

        // the chosen app's name, and the keys that act on it
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: info.width + 2 * 20
            height: 44
            radius: height / 2
            color: Colors.surface_container_high
            Behavior on width { Spring { speed: "fast" } }

            Row {
                id: info
                anchors.centerIn: parent
                spacing: 16

                SwapText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleSmall"
                    emphasized: true
                    value: win.current ? win.current.name : ""
                }
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "↓" }
                    StyledText { anchors.verticalCenter: parent.verticalCenter; role: "labelMedium"; color: Colors.on_surface_variant; text: "Windows" }
                    Item { width: 6; height: 1 }
                    KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "Q" }
                    StyledText { anchors.verticalCenter: parent.verticalCenter; role: "labelMedium"; color: Colors.on_surface_variant; text: "Quit" }
                    Item { width: 6; height: 1 }
                    KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "H" }
                    StyledText { anchors.verticalCenter: parent.verticalCenter; role: "labelMedium"; color: Colors.on_surface_variant; text: "Hide" }
                }
            }
        }
    }
}
