pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Focus timer panel: recessed phase switcher dock, sculpted hero dial card (WavyRing +
// morphing M3E shape + RollingDigits + session progress dots), expressive transport dock
// (reset / play-pause / skip), and linked task pill. Timer state lives in Pomodoro.
BarPopup {
    id: win

    // same layer namespace as the calendar so Hyprland's existing layer rule styles it too
    WlrLayershell.namespace: "quickshell:calendar_popup"
    panelWidth: 360
    padding: 16
    spacing: 14

    // IMPORTANT: Never name a property `on<Name>` next to `<name>` in QML — use `textOn*`.
    readonly property color accent: Pomodoro.onBreak ? Colors.tertiary : Colors.primary
    readonly property color textOnAccent: Pomodoro.onBreak ? Colors.on_tertiary : Colors.on_primary
    readonly property color accentContainer: Pomodoro.onBreak ? Colors.tertiary_container : Colors.primary_container
    readonly property color textOnAccentContainer: Pomodoro.onBreak ? Colors.on_tertiary_container : Colors.on_primary_container

    // ---- entrance: sections rise in one after another each time the panel opens ----
    property int stage: 0
    onIsOpenChanged: {
        if (isOpen) {
            stage = 1;
            stageTimer.restart();
        } else {
            stageTimer.stop();
            stage = 0;
        }
    }
    Timer {
        id: stageTimer
        interval: 60
        repeat: true
        onTriggered: {
            if (win.stage < 5)
                win.stage++;
            else
                stop();
        }
    }

    // ---- dial shape: every mode has its own real M3E shape, morphing with overshoot on switch ----
    readonly property var modeShapes: ({ focus: "cookie12", short: "clover4", long: "sunny" })
    property string dialFrom: "cookie12"
    property string dialTo: "cookie12"
    readonly property real dialMorph: dialSpring ? dialSpring.value : 1
    property int dialTurns: 0
    property real dialSpin: 0
    property real breath: 0

    SpringValue {
        id: dialSpring
        target: 1
        stiffness: Motion.landingStiffness
        ratio: Motion.landingRatio
        epsilon: 0.001
    }
    SpringValue {
        id: kickSv
        target: 0
        stiffness: 700
        ratio: 0.7
        epsilon: 0.002
    }
    SpringValue {
        id: runSv
        target: Pomodoro.running ? 1 : 0
        stiffness: 380
        ratio: 0.8
        epsilon: 0.002
    }
    SpringValue {
        id: playRotSv
        target: 0
        stiffness: 380
        ratio: 0.8
        epsilon: 0.05
    }
    SpringValue {
        id: playScaleSv
        target: 1
        stiffness: 380
        ratio: 0.8
        epsilon: 0.002
    }

    Component.onCompleted: {
        dialTo = modeShapes[Pomodoro.mode] || "cookie12";
        dialFrom = dialTo;
    }
    Connections {
        target: Pomodoro
        function onModeChanged() {
            win.dialFrom = win.dialTo;
            win.dialTo = win.modeShapes[Pomodoro.mode] || "cookie12";
            win.dialTurns += 1;
            dialSpring.jump(0);
            dialSpring.target = 1;
            win.pulse();
        }
        function onRunningChanged() {
            win.pulse();
            playRotSv.jump(-90);
            playRotSv.target = 0;
            playScaleSv.jump(0.45);
            playScaleSv.target = 1;
        }
    }
    function pulse() {
        kickSv.target = 1;
        kickBack.restart();
    }
    Timer {
        id: kickBack
        interval: 100
        onTriggered: kickSv.target = 0
    }
    FrameAnimation {
        running: Pomodoro.running && win.isOpen
        onTriggered: win.dialSpin = (win.dialSpin + frameTime * 14) % 360
    }
    SequentialAnimation {
        running: Pomodoro.running && win.isOpen
        loops: Animation.Infinite
        NumberAnimation { target: win; property: "breath"; to: 1; duration: 1800; easing.type: Easing.InOutSine }
        NumberAnimation { target: win; property: "breath"; to: 0; duration: 1800; easing.type: Easing.InOutSine }
    }

    IpcHandler {
        target: "focus"
        function toggle(): void { win.toggle(); }
        function open(): void { win.show(); }
        function close(): void { win.hide(); }
        function start(): void { Pomodoro.start(); }
        function pause(): void { Pomodoro.pause(); }
        function toggleTimer(): void { Pomodoro.toggle(); }
        function skip(): void { Pomodoro.skip(); }
        function reset(): void { Pomodoro.reset(); }
    }

    Shortcut {
        sequence: "Space"
        enabled: win.isOpen
        onActivated: {
            UiCues.play(Pomodoro.running ? "toggle_off" : "toggle_on");
            Pomodoro.toggle();
        }
    }

    // ---- 1. Recessed phase switcher dock with gliding active pill (breaks are earned, not clicked) ----
    Rectangle {
        id: modeDock
        Layout.fillWidth: true
        implicitHeight: 40
        radius: Motion.shapeFull
        color: Colors.surface

        readonly property int modeIndex: Pomodoro.mode === "focus" ? 0 : Pomodoro.mode === "short" ? 1 : 2
        SpringValue { id: modeIndexSv; target: modeDock.modeIndex; stiffness: 520; ratio: 0.78; epsilon: 0.002 }
        SpringValue { id: modeAppear; target: win.stage >= 1 ? 1 : 0; stiffness: 380; ratio: 0.8; epsilon: 0.002 }
        opacity: Math.max(0, Math.min(1, modeAppear.value * 1.5))
        scale: 0.92 + 0.08 * modeAppear.value
        transform: Translate { y: (1 - modeAppear.value) * 10 }

        // Gliding active selection pill
        Rectangle {
            readonly property real slotW: (modeDock.width - 8 - 8) / 3
            x: 4 + modeIndexSv.value * (slotW + 4)
            y: 4
            width: Math.max(0, slotW)
            height: modeDock.height - 8
            radius: Motion.shapeFull
            color: win.accent
            Behavior on color { ColorFade {} }
        }

        RowLayout {
            anchors { fill: parent; margins: 4 }
            spacing: 4

            Repeater {
                model: [
                    { mode: "focus", text: "Focus" },
                    { mode: "short", text: "Short break" },
                    { mode: "long", text: "Long break" }
                ]
                delegate: Item {
                    id: seg
                    required property var modelData
                    readonly property bool active: Pomodoro.mode === modelData.mode

                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    SpringValue { id: segPop; target: 0; stiffness: 700; ratio: 0.7; epsilon: 0.002 }
                    scale: 1 + 0.06 * segPop.value
                    onActiveChanged: if (active) { segPop.target = 1; segPopBack.restart(); }
                    Timer { id: segPopBack; interval: 100; onTriggered: segPop.target = 0 }

                    StyledText {
                        anchors.centerIn: parent
                        role: "labelLarge"
                        emphasized: seg.active
                        active: seg.active
                        color: seg.active ? win.textOnAccent : Colors.on_surface_variant
                        text: seg.modelData.text
                    }
                }
            }
        }
    }

    // ---- 2. Sculpted Hero Dial Card ----
    Rectangle {
        id: heroCard
        Layout.fillWidth: true
        implicitHeight: heroCol.implicitHeight + 28
        radius: Motion.shapeLargeIncreased
        color: Colors.surface_container_highest

        SpringValue { id: dialAppear; target: win.stage >= 2 ? 1 : 0; stiffness: 380; ratio: 0.8; epsilon: 0.002 }
        opacity: Math.max(0, Math.min(1, dialAppear.value * 1.5))
        scale: 0.86 + 0.14 * dialAppear.value
        transform: Translate { y: (1 - dialAppear.value) * 14 }

        ColumnLayout {
            id: heroCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 14

            // Eyebrow row: live state pill + session count pill
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    id: statePill
                    implicitHeight: 28
                    implicitWidth: stateRow.implicitWidth + 20
                    radius: Motion.shapeFull
                    color: Pomodoro.running ? win.accent : win.accentContainer
                    Behavior on color { ColorFade {} }

                    Row {
                        id: stateRow
                        anchors.centerIn: parent
                        spacing: 6
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: Pomodoro.onBreak ? "coffee" : Pomodoro.running ? "timer" : "pause"
                            size: 15
                            filled: true
                            color: Pomodoro.running ? win.textOnAccent : win.textOnAccentContainer
                        }
                        SwapText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            emphasized: true
                            preset: Pomodoro.running ? "live" : "badge"
                            active: Pomodoro.running
                            color: Pomodoro.running ? win.textOnAccent : win.textOnAccentContainer
                            value: Pomodoro.running
                                ? (Pomodoro.onBreak ? "On break" : "Focusing")
                                : (Pomodoro.active ? "Paused" : "Ready")
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    implicitHeight: 28
                    implicitWidth: countLbl.implicitWidth + 20
                    radius: Motion.shapeFull
                    color: Colors.secondary_container

                    StyledText {
                        id: countLbl
                        anchors.centerIn: parent
                        role: "labelMedium"
                        emphasized: true
                        preset: "badge"
                        color: Colors.on_secondary_container
                        text: Pomodoro.mode === "long"
                            ? "Set complete"
                            : "Session " + (Pomodoro.doneInSet + 1) + " / " + Pomodoro.longBreakEvery
                    }
                }
            }

            // Centerpiece: WavyRing + morphing M3E shape + displayMedium RollingDigits
            Item {
                id: dial
                Layout.alignment: Qt.AlignHCenter
                implicitWidth: 232
                implicitHeight: 232

                WavyRing {
                    anchors.fill: parent
                    value: Pomodoro.fraction
                    waving: Pomodoro.running && win.isOpen
                    activeColor: win.accent
                }

                Item {
                    anchors.centerIn: parent
                    width: 178
                    height: 178
                    scale: 1 + 0.03 * win.breath * runSv.value + 0.09 * kickSv.value
                    MorphShape {
                        anchors.fill: parent
                        shape: win.dialTo
                        fromShape: win.dialFrom
                        morph: win.dialMorph
                        spin: win.dialSpin + win.dialTurns * 90
                        color: win.accentContainer
                    }

                    // Orbiting seconds jewel gliding in the moat between the cookie12 rim and WavyRing
                    Item {
                        anchors.centerIn: parent
                        width: 0
                        height: 0
                        rotation: orbitSv.value

                        SpringValue {
                            id: orbitSv
                            target: win.isOpen ? Math.max(0, Pomodoro.duration - Pomodoro.remaining) * 6 : 0
                            stiffness: 260
                            ratio: 0.68
                            epsilon: 0.1
                        }

                        Rectangle {
                            x: -5
                            y: -96 - 5
                            width: 10
                            height: 10
                            radius: Motion.shapeFull
                            color: win.accent
                            opacity: Pomodoro.active ? 1 : 0.45
                            scale: 1 + 0.14 * win.breath * runSv.value
                            Behavior on color { ColorFade {} }
                            Behavior on opacity { Fade {} }
                        }
                    }
                }

                Column {
                    anchors.centerIn: parent
                    spacing: 2
                    RollingDigits {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "displayMedium"
                        preset: "clock"
                        active: Pomodoro.running
                        text: Pomodoro.label
                        color: win.textOnAccentContainer
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "titleSmall"
                        emphasized: true
                        preset: "eyebrow"
                        active: Pomodoro.running
                        color: win.textOnAccentContainer
                        text: Pomodoro.modeLabel
                    }
                }
            }

            // Session progress dots
            Row {
                Layout.alignment: Qt.AlignHCenter
                spacing: 6

                Repeater {
                    model: Pomodoro.longBreakEvery
                    delegate: Rectangle {
                        id: dot
                        required property int index
                        readonly property bool done: index < Pomodoro.doneInSet
                        readonly property bool current: Pomodoro.mode === "focus" && index === Pomodoro.doneInSet

                        SpringValue { id: dotW; target: dot.current ? 26 : 10; stiffness: 380; ratio: 0.78; epsilon: 0.2 }
                        SpringValue { id: dotPop; target: 0; stiffness: 700; ratio: 0.65; epsilon: 0.002 }

                        onDoneChanged: if (done) { dotPop.target = 1; dotPopBack.restart(); }
                        Timer { id: dotPopBack; interval: 110; onTriggered: dotPop.target = 0 }

                        anchors.verticalCenter: parent.verticalCenter
                        width: dotW.value
                        height: 10
                        radius: Motion.shapeFull
                        scale: 1 + 0.6 * dotPop.value + (current ? 0.10 * win.breath * runSv.value : 0)
                        color: done || current ? win.accent : Colors.surface
                        Behavior on color { ColorFade {} }
                    }
                }
            }
        }
    }

    // ---- 3. Expressive Transport Group (14% spring press-expansion) ----
    ButtonGroup {
        id: transportRow
        Layout.alignment: Qt.AlignHCenter
        spacing: 12
        expandedRatio: 0.14

        SpringValue { id: ctrlAppear; target: win.stage >= 3 ? 1 : 0; stiffness: 380; ratio: 0.8; epsilon: 0.002 }
        opacity: Math.max(0, Math.min(1, ctrlAppear.value * 1.5))
        scale: 0.82 + 0.18 * ctrlAppear.value
        transform: Translate { y: (1 - ctrlAppear.value) * 12 }

        IconButton {
            id: resetBtn
            icon: "replay"
            style: "tonal"
            size: "m"
            onClicked: {
                UiCues.play("tap");
                Pomodoro.reset();
            }
            Tooltip { text: "Reset cycle" }
        }

        // pill while paused, squarer while running (checkable shape morph)
        IconButton {
            id: playBtn
            size: "l"
            widthMode: "wide"
            style: "filled"
            checkable: true
            checked: Pomodoro.running
            icon: Pomodoro.running ? "pause" : "play_arrow"
            iconSize: 40
            iconRotation: playRotSv.value
            iconScale: playScaleSv.value
            iconKick: false
            color: win.accent
            contentColor: win.textOnAccent
            onClicked: {
                UiCues.play(Pomodoro.running ? "toggle_off" : "toggle_on");
                Pomodoro.toggle();
            }
            Tooltip { text: Pomodoro.running ? "Pause" : "Start"; keys: "Space" }
        }

        IconButton {
            id: skipBtn
            icon: "skip_next"
            style: "tonal"
            size: "m"
            enabled: Pomodoro.onBreak
            onClicked: {
                UiCues.play("tap");
                Pomodoro.skip();
            }
            Tooltip { text: "Skip break" }
        }
    }

    // ---- 4. Linked Task Pill ----
    Collapse {
        frameSpring: true
        open: Tasks.focusable.length > 0
        Layout.alignment: Qt.AlignHCenter

        Chip {
            id: linkChip
            readonly property var linked: Tasks.byId(Pomodoro.taskId)
            kind: "filter"
            icon: "checklist"
            text: linked ? "Counts for " + linked.name : "Link a task"
            selected: !!linked
            acceptedButtons: Qt.LeftButton | Qt.RightButton

            SpringValue { id: linkAppear; target: win.stage >= 4 ? 1 : 0; stiffness: 380; ratio: 0.8; epsilon: 0.002 }
            SpringValue { id: linkScale; target: linkChip.pressed ? 0.95 : 1; stiffness: 700; ratio: 0.8; epsilon: 0.002 }
            opacity: Math.max(0, Math.min(1, linkAppear.value * 1.5))
            scale: (0.85 + 0.15 * linkAppear.value) * linkScale.value

            // click steps through the active tasks and back to none; right-click unlinks
            onClicked: mouse => {
                UiCues.play("tap");
                const ids = [""].concat(Tasks.focusable.map(t => t.id));
                if (mouse.button === Qt.RightButton)
                    Pomodoro.setTask("");
                else
                    Pomodoro.setTask(ids[(ids.indexOf(Pomodoro.taskId) + 1) % ids.length]);
            }
        }
    }
}
