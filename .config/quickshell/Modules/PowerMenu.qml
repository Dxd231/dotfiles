pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Power dialog. A hero shape in the selected action's colour springs (and overshoots) into that
// action's own Expressive shape as the selection moves (it only turns while an action is launching);
// below it a button group: round buttons that share one shape, the selected one widening into a labelled pill.
// Keys: ←/→ or h/l to move, Enter/Space to run, 1–6 direct.
Scope {
    id: root

    property var lockScreen: null
    property bool menuVisible: false
    property int selectedIndex: 0

    // hero morph: the shape it came from, the one it is going to, and how far along (0..1)
    property var heroFrom: "boom"
    property var heroTo: "cookie9"
    property var heroFrom2: null
    property real heroFromMix: 0
    property real heroMorph: 1
    property bool heroSpring: true
    property real heroSpin: 0

    function open() { menuVisible = true; }
    function close() { menuVisible = false; }
    function toggle() { menuVisible = !menuVisible; }
    function lock() {
        if (lockScreen)
            lockScreen.lock();
        else
            Quickshell.execDetached(["qs", "ipc", "call", "lockscreen", "lock"]);
    }
    // choosing log out / restart / shut down: the other buttons fly out, the chosen one folds back into its
    // shape, which shrinks to the closing card's hero size and keeps turning; then the card takes over
    property bool launching: false
    // the dialog surface; it lags the menu a moment on close so its parts are seen leaving first
    property bool dialogUp: false
    property real launchFade: launching ? 0 : 1
    Behavior on launchFade { Fade {} }

    function run(i) {
        if (launching)
            return;
        if (i >= 3) {
            selectedIndex = i;
            launching = true;
            dialogUp = false;
            launchTimer.index = i;
            launchTimer.restart();
            return;
        }
        actions[i].run();
        close();
    }
    Timer {
        id: launchTimer
        property int index: 0
        interval: 300
        onTriggered: {
            Power.handoffSpin = root.heroSpin;
            root.actions[index].run();
            root.close();
        }
    }
    Timer {
        id: dialogDown
        interval: 140
        onTriggered: root.dialogUp = false
    }

    onMenuVisibleChanged: {
        if (!menuVisible) {
            if (!launching)
                dialogDown.restart();
            return;
        }
        launching = false;
        dialogDown.stop();
        dialogUp = true;
        selectedIndex = 0;
        // open on the first action's shape, no morph
        heroSpring = false;
        heroFrom2 = null;
        heroFromMix = 0;
        heroFrom = heroTo = actions[0].shape;
        heroMorph = 1;
        heroSpring = true;
    }
    // a new selection: snap the morph to 0, then let it spring to 1; the low damping overshoots to
    // about 1.3 and wobbles back, so the shape visibly stretches past its target
    onSelectedIndexChanged: {
        // re-target from what is on screen right now: keep the two heaviest of the old blend's shapes,
        // and fold the morph's quarter turn into the spin so neither outline nor rotation jumps
        const m = Math.max(0, Math.min(1, heroMorph));
        const parts = [
            { s: heroFrom, w: (1 - m) * (1 - heroFromMix) },
            { s: heroFrom2, w: heroFrom2 === null ? 0 : (1 - m) * heroFromMix },
            { s: heroTo, w: m }
        ].sort((a, b) => b.w - a.w);
        const wt = parts[0].w + parts[1].w;
        heroFromMix = wt > 0 ? parts[1].w / wt : 0;
        heroFrom = parts[0].s;
        heroFrom2 = parts[1].w > 0 ? parts[1].s : null;
        heroSpin = (heroSpin + heroMorph * 90) % 360;
        heroTo = actions[selectedIndex].shape;
        heroSpring = false;
        heroMorph = 0;
        heroSpring = true;
        heroMorph = 1;
    }
    Behavior on heroMorph {
        enabled: root.heroSpring
        SpringAnimation { spring: 3.2; damping: 0.16; epsilon: 0.001 }
    }
    FrameAnimation {
        running: root.menuVisible || root.dialogUp
        onTriggered: root.heroSpin = (root.heroSpin + frameTime * (root.launching ? 90 : 0)) % 360
    }

    IpcHandler {
        target: "powermenu"
        function open(): void { root.open(); }
        function close(): void { root.close(); }
        function toggle(): void { root.toggle(); }
        function select(index: int): void { root.selectedIndex = Math.max(0, Math.min(root.actions.length - 1, index)); }
    }

    // lock first, then act once the lock surface is up
    Timer {
        id: afterLock
        property var command: []
        interval: 1000
        onTriggered: Quickshell.execDetached(command)
    }
    function lockThen(command) {
        lock();
        afterLock.command = command;
        afterLock.restart();
    }

    readonly property string restartDesc: {
        if (!Power.rebootPending)
            return "Restart the computer";
        const p = Power.pendingPackages;
        if (p.length === 0)
            return "Updated drivers are waiting for a reboot";
        return "Updates are waiting: " + p.slice(0, 3).join(", ") + (p.length > 3 ? "…" : "");
    }

    // role: "primary" | "tertiary" | "attention" | "error"; shape indices are MorphShape's
    readonly property var actions: [
        { icon: "lock", label: "Lock", desc: "Lock the screen", role: "primary", shape: "cookie9", run: () => root.lock() },
        { icon: "monitor", label: "Screen off", desc: "Lock, then turn the display off", role: "primary", shape: "oval", run: () => root.lockThen(["/usr/bin/hyprctl", "dispatch", "hl.dsp.dpms({ action = \"off\" })"]) },
        { icon: "bedtime", label: "Suspend", desc: "Lock, then sleep until you wake it", role: "primary", shape: "cookie4", run: () => root.lockThen(["systemctl", "suspend"]) },
        { icon: "logout", label: "Log out", desc: "End this session", role: "tertiary", shape: "clover4", run: () => Power.run("logout") },
        { icon: "restart_alt", label: "Restart", desc: root.restartDesc, role: Power.rebootPending ? "attention" : "tertiary", shape: "sunny", run: () => Power.run("reboot") },
        { icon: "power_settings_new", label: "Shut down", desc: "Power off completely", role: "error", shape: "boom", run: () => Power.run("poweroff") }
    ]

    // colour roles: the hero and idle buttons use the container; the selected button the full colour
    function container(role) { return role === "attention" ? Colors.primary_container : role === "error" ? Colors.error_container : role === "tertiary" ? Colors.tertiary_container : Colors.secondary_container; }
    function onContainer(role) { return role === "attention" ? Colors.on_primary_container : role === "error" ? Colors.on_error_container : role === "tertiary" ? Colors.on_tertiary_container : Colors.on_secondary_container; }
    function full(role) { return role === "attention" ? Colors.primary : role === "error" ? Colors.error : role === "tertiary" ? Colors.tertiary : Colors.primary; }
    function onFull(role) { return role === "attention" ? Colors.on_primary : role === "error" ? Colors.on_error : role === "tertiary" ? Colors.on_tertiary : Colors.on_primary; }

    readonly property var current: actions[selectedIndex]

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: panelWindow
            required property var modelData
            screen: modelData
            visible: root.menuVisible || scrim.opacity > 0 || dialog.opacity > 0
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.menuVisible ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
            WlrLayershell.namespace: "quickshell:powermenu"
            exclusiveZone: -1
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"

            Item {
                anchors.fill: parent
                focus: root.menuVisible
                Keys.onPressed: event => {
                    const n = root.actions.length;
                    if (root.launching)
                        event.accepted = true;
                    else if (event.key === Qt.Key_Escape)
                        root.close();
                    else if (event.key === Qt.Key_Left || event.key === Qt.Key_H)
                        root.selectedIndex = (root.selectedIndex - 1 + n) % n;
                    else if (event.key === Qt.Key_Right || event.key === Qt.Key_L || event.key === Qt.Key_Tab)
                        root.selectedIndex = (root.selectedIndex + 1) % n;
                    else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)
                        root.run(root.selectedIndex);
                    else if (event.key >= Qt.Key_1 && event.key < Qt.Key_1 + n)
                        root.run(event.key - Qt.Key_1);
                    else
                        return;
                    event.accepted = true;
                }
            }

            Rectangle {
                id: scrim
                anchors.fill: parent
                color: Qt.alpha(Colors.scrim, 0.32)
                opacity: root.menuVisible ? 1 : 0
                Behavior on opacity { Fade { speed: "default" } }
                MouseArea {
                    anchors.fill: parent
                    enabled: root.menuVisible
                    onClicked: root.close()
                }
            }

            Elevation {
                anchors.fill: dialog
                radius: dialog.radius
                level: 3
                opacity: dialog.opacity
                scale: dialog.scale
            }

            Rectangle {
                id: dialog
                anchors.centerIn: parent
                width: 640
                height: content.implicitHeight + 64
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_high
                opacity: root.dialogUp ? 1 : 0
                scale: root.dialogUp ? 1 : 0.9
                Behavior on opacity { Fade { speed: "default" } }
                Behavior on scale { Spring { speed: "default" } }

                // swallow clicks so they don't reach the scrim
                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    id: content
                    anchors.centerIn: parent
                    width: parent.width - 64
                    spacing: 8

                    // ---- hero ----
                    Item {
                        Layout.alignment: Qt.AlignHCenter
                        implicitWidth: 240
                        implicitHeight: 240
                        scale: root.launching ? 0.55 : root.menuVisible ? 1 : 0.4
                        Behavior on scale { Spring { speed: "default" } }

                        MorphShape {
                            id: hero
                            anchors.fill: parent
                            shape: root.heroTo
                            fromShape: root.heroFrom
                            fromShape2: root.heroFrom2
                            fromMix: root.heroFromMix
                            morph: root.heroMorph
                            spin: root.heroSpin
                            color: root.container(root.current.role)
                        }
                        Icon {
                            anchors.centerIn: parent
                            name: root.current.icon
                            size: 88
                            color: root.onContainer(root.current.role)
                            // pops in with the morph's overshoot
                            scale: 0.5 + 0.5 * root.heroMorph
                            rotation: (1 - Math.min(1, root.heroMorph)) * -25
                        }
                    }

                    // ---- what it does ----
                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 8
                        role: "displaySmall"
                        emphasized: true
                        text: root.current.label
                        opacity: Math.min(1, 0.15 + root.heroMorph * 1.2) * root.launchFade
                        scale: 0.85 + 0.15 * Math.min(1.1, root.heroMorph)
                        transform: Translate { y: (1 - Math.min(1, root.heroMorph)) * 24 }
                    }
                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.bottomMargin: 16
                        role: "bodyLarge"
                        color: Colors.on_surface_variant
                        text: root.current.desc
                        opacity: Math.min(1, 0.15 + root.heroMorph * 1.2) * root.launchFade
                    }

                    // ---- button group: one round shape for every idle button; the selected one expands into a pill ----
                    Row {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 12

                        Repeater {
                            model: root.actions
                            delegate: Item {
                                id: btn
                                required property var modelData
                                required property int index
                                // while launching, the chosen button folds back into its shape
                                readonly property bool selected: index === root.selectedIndex && !root.launching
                                property bool shown: false

                                width: selected ? 18 + 28 + 8 + label.implicitWidth + 22 : 64
                                height: 64
                                Behavior on width { Spring { speed: "default" } }

                                // staggered entrance: rises into place
                                opacity: shown ? 1 : 0
                                Behavior on opacity { Fade { speed: "default" } }
                                transform: Translate {
                                    y: btn.shown ? 0 : 48
                                    Behavior on y { Spring { speed: "default" } }
                                }
                                Timer {
                                    interval: 120 + btn.index * 45
                                    running: root.menuVisible
                                    onTriggered: btn.shown = true
                                }
                                // leaving: the buttons go in reverse order, last first; launching: all but the chosen one
                                Timer {
                                    id: out
                                    interval: (root.actions.length - 1 - btn.index) * 30
                                    onTriggered: btn.shown = false
                                }
                                Connections {
                                    target: root
                                    function onMenuVisibleChanged() { if (!root.menuVisible) out.restart(); }
                                    function onLaunchingChanged() { if (root.launching && btn.index !== root.selectedIndex) out.restart(); }
                                }

                                // idle: a round tonal button in the action's container colour; hover is the state layer,
                                // a press squares the corners off (the Expressive button press)
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 64
                                    height: 64
                                    radius: mouse.pressed ? Motion.shapeLarge : height / 2
                                    Behavior on radius { Spring { speed: "fast" } }
                                    color: root.container(btn.modelData.role)
                                    Behavior on color { ColorFade {} }
                                    opacity: btn.selected ? 0 : 1
                                    scale: btn.selected ? 0.5 : 1
                                    Behavior on opacity { Fade { speed: "default" } }
                                    Behavior on scale { Spring { speed: "fast" } }

                                    StateLayer {
                                        tint: root.onContainer(btn.modelData.role)
                                        hovered: mouse.containsMouse
                                        pressed: mouse.pressed
                                    }
                                }
                                // selected: the full-colour pill; clipped so a fading label never draws past a shrinking pill.
                                // Icon and label sit at fixed offsets, so the pill's target width never depends on visibility.
                                Item {
                                    anchors.fill: parent
                                    clip: true

                                    Rectangle {
                                        anchors.fill: parent
                                        radius: btn.selected && mouse.pressed ? Motion.shapeLarge : height / 2
                                        Behavior on radius { Spring { speed: "fast" } }
                                        color: root.full(btn.modelData.role)
                                        opacity: btn.selected ? 1 : 0
                                        scale: btn.selected ? 1 : 0.5
                                        Behavior on opacity { Fade { speed: "default" } }
                                        Behavior on scale { Spring { speed: "default" } }
                                        Behavior on color { ColorFade {} }

                                        StateLayer {
                                            tint: root.onFull(btn.modelData.role)
                                            hovered: btn.selected && mouse.containsMouse
                                            pressed: btn.selected && mouse.pressed
                                        }
                                    }
                                    Icon {
                                        x: 18
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: btn.modelData.icon
                                        size: 28
                                        color: btn.selected ? root.onFull(btn.modelData.role) : root.onContainer(btn.modelData.role)
                                    }
                                    StyledText {
                                        id: label
                                        x: 18 + 28 + 8
                                        anchors.verticalCenter: parent.verticalCenter
                                        opacity: btn.selected ? 1 : 0
                                        Behavior on opacity { Fade {} }
                                        role: "titleMedium"
                                        emphasized: true
                                        color: root.onFull(btn.modelData.role)
                                        text: btn.modelData.label
                                    }
                                }

                                MouseArea {
                                    id: mouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    // only a real pointer move selects: buttons sliding under a resting cursor re-deliver hover
                                    // and would otherwise feed back into the layout
                                    property point lastScene: Qt.point(-1, -1)
                                    onClicked: root.run(btn.index)
                                    onPositionChanged: mouse => {
                                        const p = mapToItem(null, mouse.x, mouse.y);
                                        const moved = lastScene.x >= 0 && Math.hypot(p.x - lastScene.x, p.y - lastScene.y) > 0.5;
                                        lastScene = p;
                                        if (moved && !root.launching)
                                            root.selectedIndex = btn.index;
                                    }
                                    onExited: lastScene = Qt.point(-1, -1)
                                }
                            }
                        }
                    }

                    // ---- keys: keycaps beside what they do ----
                    Row {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 16
                        spacing: 20
                        opacity: root.launchFade

                        Repeater {
                            model: [
                                { keys: ["←", "→"], label: "Choose" },
                                { keys: ["Enter"], label: "Confirm" },
                                { keys: ["1–6"], label: "Jump" },
                                { keys: ["Esc"], label: "Close" }
                            ]
                            delegate: Row {
                                id: hint
                                required property var modelData
                                spacing: 4

                                Repeater {
                                    model: hint.modelData.keys
                                    delegate: KeyCap {
                                        required property string modelData
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modelData
                                    }
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    leftPadding: 4
                                    role: "labelMedium"
                                    color: Colors.on_surface_variant
                                    text: hint.modelData.label
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
