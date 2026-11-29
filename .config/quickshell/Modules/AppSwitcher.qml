pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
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
    readonly property var previewWin: {
        if (!current || !current.wins || current.wins.length === 0)
            return null;
        const live = current.wins.find(t => t && t.address && !Desktop.isMinimized(t.address));
        return live || current.wins[0];
    }
    readonly property bool previewAway: !!previewWin && Desktop.isMinimized(previewWin.address)
    readonly property bool previewHidden: !!previewWin && Desktop.isHidden(previewWin.address)
    readonly property string previewTitle: {
        if (!current)
            return "";
        const t = previewWin ? dock.windowTitleOf(previewWin) : "";
        return (t && t.length > 0) ? t : current.name;
    }
    readonly property var wsKanji: ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]
    readonly property string previewWsLabel: {
        if (!previewWin)
            return "";
        if (previewHidden)
            return "Hidden";
        if (previewAway) {
            const from = Desktop.minimizedFrom(previewWin.address);
            return from > 0 ? ("Min · " + (wsKanji[from - 1] || String(from))) : "Minimized";
        }
        if (!previewWin.workspace)
            return "";
        const n = String(previewWin.workspace.name || previewWin.workspace.id || "");
        if (n.startsWith("special:"))
            return "S";
        return wsKanji[Number(n) - 1] || n;
    }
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
    readonly property int previewW: 440
    readonly property int previewH: 276

    SpringValue {
        id: cardScaleS
        target: win.shown ? 1 : 0.9
        stiffness: win.shown ? 380 : 800
        ratio: win.shown ? 0.8 : 0.6
        epsilon: 0.002
    }
    SpringValue {
        id: previewPopS
        target: 1
        stiffness: 700
        ratio: 0.72
        epsilon: 0.001
    }

    Column {
        id: card
        anchors.centerIn: parent
        spacing: 12
        opacity: win.shown ? 1 : 0
        Behavior on opacity { Fade {} }
        scale: cardScaleS.value

        // live window preview stage above the icon toolbar (fixed geometry so layout never shifts)
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: win.previewW
            height: win.previewH
            visible: win.count > 0

            Elevation {
                anchors.fill: previewCard
                radius: previewCard.radius
                level: 3
            }

            ClippingRectangle {
                id: previewCard
                anchors.fill: parent
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_highest

                ScreencopyView {
                    id: previewView
                    anchors.fill: parent
                    scale: previewPopS.value
                    captureSource: win.shown && win.previewWin && !win.previewAway ? win.previewWin.wayland : null
                    live: win.shown && !!win.previewWin && !win.previewAway
                    paintCursor: false
                    constraintSize: Qt.size(win.previewW * 2, win.previewH * 2)
                }

                // fallback stage for minimized, hidden, or offscreen windows without a live frame
                Column {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -20
                    spacing: 10
                    opacity: previewView.hasContent ? 0 : 1
                    visible: opacity > 0
                    Behavior on opacity { Fade {} }

                    ShapeBadge {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 84
                        height: 84
                        shapeRest: "cookie9"
                        calmRest: false
                        color: Colors.secondary_container
                        scale: previewPopS.value

                        Image {
                            anchors.centerIn: parent
                            width: 48
                            height: 48
                            sourceSize: Qt.size(96, 96)
                            fillMode: Image.PreserveAspectFit
                            source: win.current ? win.current.icon : ""
                            smooth: true
                        }
                    }

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: win.previewAway
                        width: awayLbl.implicitWidth + 20
                        height: 24
                        radius: Motion.shapeFull
                        color: Colors.surface_container_high

                        StyledText {
                            id: awayLbl
                            anchors.centerIn: parent
                            role: "labelSmall"
                            emphasized: true
                            color: Colors.on_surface_variant
                            text: win.previewHidden ? "Hidden" : "Minimized"
                        }
                    }
                }

                // flat bottom scrim title bar (zero gradient)
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 48
                    color: Qt.alpha(Colors.surface_container_lowest, 0.88)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        ShapeBadge {
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28
                            shapeRest: "cookie9"
                            calmRest: false
                            color: Colors.primary_container

                            Image {
                                anchors.centerIn: parent
                                width: 16
                                height: 16
                                sourceSize: Qt.size(32, 32)
                                fillMode: Image.PreserveAspectFit
                                source: win.current ? win.current.icon : ""
                                smooth: true
                            }
                        }

                        SwapText {
                            Layout.fillWidth: true
                            role: "titleSmall"
                            emphasized: true
                            jp: true
                            color: Colors.on_surface
                            elide: Text.ElideRight
                            value: win.previewTitle
                        }

                        Rectangle {
                            visible: !!win.current && win.current.wins.length > 1
                            Layout.preferredWidth: winCountRow.implicitWidth + 14
                            Layout.preferredHeight: 24
                            radius: Motion.shapeFull
                            color: Colors.secondary_container

                            Row {
                                id: winCountRow
                                anchors.centerIn: parent
                                spacing: 4

                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "filter_none"
                                    size: 13
                                    color: Colors.on_secondary_container
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelSmall"
                                    emphasized: true
                                    color: Colors.on_secondary_container
                                    text: win.current ? String(win.current.wins.length) : ""
                                }
                            }
                        }

                        Rectangle {
                            visible: win.previewWsLabel.length > 0
                            Layout.preferredWidth: wsLbl.implicitWidth + 16
                            Layout.preferredHeight: 24
                            radius: Motion.shapeFull
                            color: win.previewAway ? Colors.surface_container_high : Colors.tertiary_container

                            StyledText {
                                id: wsLbl
                                anchors.centerIn: parent
                                role: "labelSmall"
                                emphasized: true
                                jp: true
                                color: win.previewAway ? Colors.on_surface_variant : Colors.on_tertiary_container
                                text: win.previewWsLabel
                            }
                        }
                    }
                }
            }
        }

        // the icon toolbar: a full-round pill that follows its content
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: bar.width
            height: bar.height

            Elevation {
                anchors.fill: bar
                radius: bar.radius
                level: 3
            }
            Rectangle {
                id: bar
                width: row.width + 2 * win.pad
                height: win.tile + 2 * win.pad
                radius: height / 2
                color: Colors.surface_container_high

                SpringValue {
                    id: blobXS
                    target: win.pad + win.index * (win.tile + win.gap)
                    instant: !win.shown
                    stiffness: 800
                    ratio: 0.6
                }
                SpringValue {
                    id: blobMorphS
                    target: 1
                    stiffness: 380
                    ratio: 0.8
                    epsilon: 0.002
                }
                SpringValue {
                    id: blobScaleS
                    target: 1
                    stiffness: 700
                    ratio: 0.6
                    epsilon: 0.002
                }
                SpringValue {
                    id: blobRotS
                    target: blob.turn * 15
                    instant: !win.shown
                    stiffness: 380
                    ratio: 0.8
                    epsilon: 0.1
                }

                // the selection: a tonal shape that glides to the chosen app and morphs/rotates on every step
                MorphShape {
                    id: blob
                    readonly property var shapes: ["cookie9", "sunny", "cookie4", "softBurst"]
                    property int turn: 0
                    width: win.tile
                    height: win.tile
                    y: win.pad
                    x: blobXS.value
                    scale: blobScaleS.value
                    rotation: blobRotS.value
                    shape: shapes[turn % shapes.length]
                    fromShape: shape
                    color: Colors.primary_container
                    morph: blobMorphS.value
                    visible: win.count > 0
                }
                Connections {
                    target: win
                    function onIndexChanged() {
                        blob.fromShape = blob.shape;
                        blob.turn += 1;
                        blobMorphS.jump(0);
                        blobMorphS.target = 1;
                        blobScaleS.jump(0.88);
                        blobScaleS.target = 1;
                        previewPopS.jump(0.96);
                        previewPopS.target = 1;
                        if (win.shown)
                            UiCues.play("tap");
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

                            Appear { shown: win.shown; delay: Math.min(cell.index, 8) * 22; from: 0.7; frameSpring: true }

                            SpringValue {
                                id: iconScaleS
                                target: cell.selected ? 1.14 : 0.94
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.002
                            }
                            Image {
                                anchors.centerIn: parent
                                anchors.verticalCenterOffset: -4
                                width: 56
                                height: 56
                                sourceSize: Qt.size(112, 112)
                                source: cell.modelData.icon
                                smooth: true
                                opacity: cell.away ? (cell.selected ? 0.72 : 0.36) : (cell.selected ? 1 : 0.62)
                                Behavior on opacity { Fade {} }
                                scale: iconScaleS.value
                            }

                            // one dot per window (up to three), active pill flourish on focused app
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 10
                                spacing: 3
                                Repeater {
                                    model: cell.modelData.wins.slice(0, 3)
                                    delegate: Rectangle {
                                        id: dot
                                        required property var modelData
                                        required property int index
                                        SpringValue {
                                            id: dotWS
                                            target: (cell.selected && dot.index === 0) ? 14 : 4
                                            stiffness: 700
                                            ratio: 0.7
                                        }
                                        width: dotWS.value
                                        height: 4
                                        radius: Motion.shapeFull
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
        }

        // the chosen app's name, and the keys that act on it
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: infoPill.width
            height: infoPill.height

            Elevation {
                anchors.fill: infoPill
                radius: infoPill.radius
                level: 2
            }
            SpringValue {
                id: infoWS
                target: info.implicitWidth + 40
                stiffness: 800
                ratio: 0.6
            }
            Rectangle {
                id: infoPill
                width: infoWS.value
                height: 42
                radius: height / 2
                color: Colors.surface_container_high
                clip: true

                Row {
                    id: info
                    anchors.left: parent.left
                    anchors.leftMargin: 20
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 16

                    SwapText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "titleSmall"
                        emphasized: true
                        jp: true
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
}
