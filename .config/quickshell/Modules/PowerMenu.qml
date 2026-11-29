pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Power cinema stage. A full-screen flat tonal backdrop hosts live session context pills, a huge
// sculpted hero slab tinted to the selected action's M3E role (with a giant overshooting MorphShape
// and displayLarge title), an action dock below, and a keycap footer.
// Keys: ←/→ or h/l to move, Enter/Space to run, 1–6 direct, Esc to close.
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
    readonly property real heroMorph: heroSpring.value
    property real heroSpin: 0

    readonly property int openWindowCount: ToplevelManager.toplevels.values.length
    readonly property string windowCountText: openWindowCount === 0
        ? "No open windows"
        : openWindowCount === 1
            ? "1 open window"
            : openWindowCount + " open windows"
    readonly property string pendingUpdateText: {
        const n = Power.pendingPackages.length;
        if (n > 0)
            return n === 1 ? "1 update waiting" : n + " updates waiting";
        return "Reboot needed for updates";
    }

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
        heroFrom2 = null;
        heroFromMix = 0;
        heroFrom = heroTo = actions[0].shape;
        heroSpring.jump(1);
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
        heroSpring.jump(0);
        heroSpring.target = 1;
    }
    SpringValue {
        id: heroSpring
        target: 1
        stiffness: Motion.landingStiffness
        ratio: Motion.landingRatio
        epsilon: 0.001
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
        { icon: "lock", label: "Lock", desc: "Lock the screen right away", eyebrow: "PRIVACY", role: "primary", shape: "cookie9", run: () => root.lock() },
        { icon: "monitor", label: "Screen off", desc: "Lock, then turn the display off", eyebrow: "DISPLAY", role: "primary", shape: "oval", run: () => root.lockThen(["/usr/bin/hyprctl", "dispatch", "hl.dsp.dpms({ action = \"off\" })"]) },
        { icon: "bedtime", label: "Suspend", desc: "Lock, then sleep until you wake it", eyebrow: "SLEEP", role: "primary", shape: "cookie4", run: () => root.lockThen(["systemctl", "suspend"]) },
        { icon: "logout", label: "Log out", desc: "Close open apps and end this session", eyebrow: "SESSION", role: "tertiary", shape: "clover4", run: () => Power.run("logout") },
        { icon: "restart_alt", label: "Restart", desc: root.restartDesc, eyebrow: Power.rebootPending ? "UPDATES READY" : "SYSTEM", role: Power.rebootPending ? "attention" : "tertiary", shape: "sunny", run: () => Power.run("reboot") },
        { icon: "power_settings_new", label: "Shut down", desc: "Close open apps and power off completely", eyebrow: "POWER OFF", role: "error", shape: "boom", run: () => Power.run("poweroff") }
    ]

    // colour roles: container/onContainer for the hero slab & resting controls; full/onFull for vivid accents
    function container(role) { return role === "attention" ? Colors.primary_container : role === "error" ? Colors.error_container : role === "tertiary" ? Colors.tertiary_container : Colors.secondary_container; }
    function onContainer(role) { return role === "attention" ? Colors.on_primary_container : role === "error" ? Colors.on_error_container : role === "tertiary" ? Colors.on_tertiary_container : Colors.on_secondary_container; }
    function full(role) { return role === "attention" ? Colors.primary : role === "error" ? Colors.error : role === "tertiary" ? Colors.tertiary : Colors.primary; }
    function onFull(role) { return role === "attention" ? Colors.on_primary : role === "error" ? Colors.on_error : role === "tertiary" ? Colors.on_tertiary : Colors.on_primary; }

    readonly property var current: actions[selectedIndex]

    SpringValue {
        id: stageScale
        target: root.dialogUp ? 1 : 0.94
        stiffness: 380
        ratio: 0.78
        epsilon: 0.001
    }

    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: panelWindow
            required property var modelData
            screen: modelData
            visible: root.menuVisible || scrim.opacity > 0 || stage.opacity > 0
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

            // Full-screen flat tonal cinema scrim (no gradients)
            Rectangle {
                id: scrim
                anchors.fill: parent
                color: Qt.alpha(Colors.surface_container_lowest, 0.90)
                opacity: root.menuVisible ? 1 : 0
                Behavior on opacity { Fade { speed: "default" } }
                MouseArea {
                    anchors.fill: parent
                    enabled: root.menuVisible
                    onClicked: root.close()
                }
            }

            // Full-screen centered cinema stage
            ColumnLayout {
                id: stage
                anchors.centerIn: parent
                width: Math.min(parent.width - 96, 980)
                spacing: 24
                opacity: root.dialogUp ? 1 : 0
                scale: stageScale.value
                Behavior on opacity { Fade { speed: "default" } }

                // ---- Top live context bar ----
                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 12
                    opacity: root.launchFade

                    // Open windows live pill
                    Rectangle {
                        implicitWidth: winRow.implicitWidth + 28
                        implicitHeight: 38
                        radius: Motion.shapeFull
                        color: Colors.surface_container_high

                        MouseArea { anchors.fill: parent }

                        Row {
                            id: winRow
                            anchors.centerIn: parent
                            spacing: 8
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "apps"
                                size: 18
                                color: Colors.on_surface_variant
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                emphasized: true
                                preset: "badge"
                                color: Colors.on_surface
                                text: root.windowCountText
                            }
                        }
                    }

                    // Pending reboot updates badge (clickable to jump to Restart)
                    Rectangle {
                        visible: Power.rebootPending
                        implicitWidth: updRow.implicitWidth + 28
                        implicitHeight: 38
                        radius: Motion.shapeFull
                        color: Colors.primary_container

                        StateLayer {
                            tint: Colors.on_primary_container
                            hovered: updMouse.containsMouse
                            pressed: updMouse.pressed
                        }
                        MouseArea {
                            id: updMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: if (!root.launching) root.selectedIndex = 4
                        }
                        Row {
                            id: updRow
                            anchors.centerIn: parent
                            spacing: 8
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "update"
                                size: 18
                                color: Colors.on_primary_container
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                emphasized: true
                                preset: "badge"
                                color: Colors.on_primary_container
                                text: root.pendingUpdateText
                            }
                        }
                    }

                    // Active action counter pill tinted to the active role
                    Rectangle {
                        implicitWidth: idxText.implicitWidth + 28
                        implicitHeight: 38
                        radius: Motion.shapeFull
                        color: root.container(root.current.role)
                        Behavior on color { ColorFade {} }

                        MouseArea { anchors.fill: parent }

                        SwapText {
                            id: idxText
                            anchors.centerIn: parent
                            role: "labelLarge"
                            emphasized: true
                            color: root.onContainer(root.current.role)
                            value: "0" + (root.selectedIndex + 1) + " / 0" + root.actions.length
                        }
                    }
                }

                // ---- Hero Cinema Slab (stage-wide role color shift) ----
                Item {
                    Layout.fillWidth: true
                    implicitHeight: 344

                    Elevation {
                        anchors.fill: heroSlab
                        radius: heroSlab.radius
                        level: 3
                        opacity: root.launchFade
                    }

                    Rectangle {
                        id: heroSlab
                        anchors.fill: parent
                        radius: Motion.shapeExtraExtraLarge
                        color: root.container(root.current.role)
                        Behavior on color { ColorFade {} }

                        // swallow clicks on the slab itself
                        MouseArea { anchors.fill: parent }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 52
                            anchors.rightMargin: 52
                            anchors.topMargin: 36
                            anchors.bottomMargin: 36
                            spacing: 48

                            // Giant inverted M3E MorphShape sculpture (guaranteed paired contrast on any palette)
                            Item {
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: 256
                                implicitHeight: 256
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
                                    color: root.onContainer(root.current.role)
                                }
                                Icon {
                                    anchors.centerIn: parent
                                    name: root.current.icon
                                    size: Math.min(92, Math.round(Shapes.glyphMax(root.current.shape, 256)))
                                    color: root.container(root.current.role)
                                    Behavior on color { ColorFade {} }
                                    scale: 0.5 + 0.5 * root.heroMorph
                                    rotation: (1 - Math.min(1, root.heroMorph)) * -25
                                }
                            }

                            // Right editorial typography & CTA column
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 10
                                opacity: root.launchFade

                                // Category eyebrow
                                Rectangle {
                                    implicitWidth: eyeText.implicitWidth + 24
                                    implicitHeight: 28
                                    radius: Motion.shapeFull
                                    color: Qt.alpha(root.onContainer(root.current.role), 0.14)
                                    Behavior on color { ColorFade {} }
                                    SwapText {
                                        id: eyeText
                                        anchors.centerIn: parent
                                        role: "labelMedium"
                                        emphasized: true
                                        color: root.onContainer(root.current.role)
                                        value: root.current.eyebrow
                                    }
                                }

                                // Massive displayLarge title
                                StyledText {
                                    Layout.fillWidth: true
                                    role: "displayLarge"
                                    emphasized: true
                                    preset: "hero"
                                    color: root.onContainer(root.current.role)
                                    Behavior on color { ColorFade {} }
                                    text: root.current.label
                                    opacity: Math.min(1, 0.15 + root.heroMorph * 1.2)
                                    scale: 0.90 + 0.10 * Math.min(1.06, root.heroMorph)
                                    transformOrigin: Item.Left
                                    transform: Translate { y: (1 - Math.min(1, root.heroMorph)) * 20 }
                                }

                                // Description
                                StyledText {
                                    Layout.fillWidth: true
                                    wrapMode: Text.WordWrap
                                    role: "titleLarge"
                                    color: Qt.alpha(root.onContainer(root.current.role), 0.84)
                                    Behavior on color { ColorFade {} }
                                    text: root.current.desc
                                    opacity: Math.min(1, 0.15 + root.heroMorph * 1.2)
                                }

                                // Primary confirm pill CTA
                                Rectangle {
                                    id: ctaPill
                                    Layout.topMargin: 12
                                    implicitWidth: ctaRow.implicitWidth + 40
                                    implicitHeight: 48
                                    radius: ctaMouse.pressed ? Motion.shapeLarge : height / 2
                                    Behavior on radius { Spring { speed: "fast" } }
                                    color: root.onContainer(root.current.role)
                                    Behavior on color { ColorFade {} }
                                    clip: true

                                    StateLayer {
                                        tint: root.container(root.current.role)
                                        hovered: ctaMouse.containsMouse
                                        pressed: ctaMouse.pressed
                                    }
                                    MouseArea {
                                        id: ctaMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.run(root.selectedIndex)
                                    }
                                    Row {
                                        id: ctaRow
                                        anchors.centerIn: parent
                                        spacing: 10
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "titleMedium"
                                            emphasized: true
                                            color: root.container(root.current.role)
                                            Behavior on color { ColorFade {} }
                                            text: "Press Enter to " + root.current.label
                                        }
                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            name: "arrow_forward"
                                            size: 20
                                            color: root.container(root.current.role)
                                            Behavior on color { ColorFade {} }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- Chunky sculpted action cards dock ----
                RowLayout {
                    id: actionRow
                    Layout.fillWidth: true
                    spacing: 14
                    opacity: root.launchFade

                    Repeater {
                        model: root.actions
                        delegate: Item {
                            id: btn
                            required property var modelData
                            required property int index
                            readonly property bool selected: index === root.selectedIndex && !root.launching
                            readonly property color bg: selected ? root.full(modelData.role) : root.container(modelData.role)
                            readonly property color fg: selected ? root.onFull(modelData.role) : root.onContainer(modelData.role)
                            property bool shown: false

                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: 124
                            z: selected ? 2 : 0
                            scale: cardScale.value

                            opacity: shown ? (selected ? 1.0 : 0.76) : 0
                            Behavior on opacity { Fade { speed: "default" } }

                            transform: Translate { y: enterY.value }

                            SpringValue {
                                id: cardScale
                                target: btn.selected ? 1.06 : 1.0
                                stiffness: 500
                                ratio: 0.72
                                epsilon: 0.001
                            }
                            SpringValue {
                                id: cardRadius
                                target: mouse.pressed
                                    ? Motion.shapeMedium
                                    : btn.selected
                                        ? Motion.shapeExtraLargeIncreased
                                        : Motion.shapeLarge
                                stiffness: 700
                                ratio: 0.75
                                epsilon: 0.2
                            }
                            SpringValue {
                                id: iconWellRadius
                                target: btn.selected ? 22 : Motion.shapeMedium
                                stiffness: 700
                                ratio: 0.75
                                epsilon: 0.2
                            }
                            SpringValue {
                                id: enterY
                                target: btn.shown ? 0 : 44
                                stiffness: 380
                                ratio: 0.78
                                epsilon: 0.2
                            }

                            Timer {
                                interval: 120 + btn.index * 45
                                running: root.menuVisible
                                onTriggered: btn.shown = true
                            }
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

                            Elevation {
                                anchors.fill: cardSurface
                                radius: cardRadius.value
                                level: btn.selected ? 3 : 0
                            }

                            Rectangle {
                                id: cardSurface
                                anchors.fill: parent
                                radius: cardRadius.value
                                color: btn.bg
                                Behavior on color { ColorFade {} }
                                clip: true

                                StateLayer {
                                    tint: btn.fg
                                    hovered: mouse.containsMouse
                                    pressed: mouse.pressed
                                }

                                // Sculpted icon well
                                Rectangle {
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.topMargin: 14
                                    anchors.leftMargin: 14
                                    width: 44
                                    height: 44
                                    radius: iconWellRadius.value
                                    color: Qt.alpha(btn.fg, btn.selected ? 0.18 : 0.12)
                                    Behavior on color { ColorFade {} }

                                    Icon {
                                        anchors.centerIn: parent
                                        name: btn.modelData.icon
                                        size: 24
                                        color: btn.fg
                                        Behavior on color { ColorFade {} }
                                    }
                                }

                                // Bottom action label
                                StyledText {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.leftMargin: 16
                                    anchors.rightMargin: 16
                                    anchors.bottomMargin: 14
                                    role: "titleMedium"
                                    emphasized: true
                                    color: btn.fg
                                    Behavior on color { ColorFade {} }
                                    text: btn.modelData.label
                                }

                                // Click selects (or runs if already selected); hover shows StateLayer only (no layout shift)
                                MouseArea {
                                    id: mouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (root.launching)
                                            return;
                                        if (root.selectedIndex === btn.index)
                                            root.run(btn.index);
                                        else
                                            root.selectedIndex = btn.index;
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- Keys: keycaps beside what they do ----
                Row {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 24
                    opacity: root.launchFade

                    Repeater {
                        model: [
                            { keys: ["←", "→"], label: "Choose" },
                            { keys: ["Enter"], label: "Confirm" },
                            { keys: ["1–6"], label: "Run now" },
                            { keys: ["Esc"], label: "Close" }
                        ]
                        delegate: Row {
                            id: hint
                            required property var modelData
                            spacing: 6

                            Repeater {
                                model: hint.modelData.keys
                                delegate: KeyCap {
                                    required property string modelData
                                    anchors.verticalCenter: parent.verticalCenter
                                    large: true
                                    text: modelData
                                    tint: Colors.on_surface_variant
                                }
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                leftPadding: 2
                                role: "labelLarge"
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
