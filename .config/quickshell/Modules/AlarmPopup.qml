pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Quick alarm panel, opened from the time pill: a big readout (the countdown, or "No alarm"), one-tap
// countdown presets, and a time of day to ring at. One alarm at a time (the Alarm singleton). While it
// rings the setters give way to Stop / Snooze.
BarPopup {
    id: win

    // same layer namespace as the calendar so Hyprland's existing layer rule styles it too
    WlrLayershell.namespace: "quickshell:calendar_popup"
    panelWidth: 356
    // the sections below are Collapses that carry their own gap, so it opens and closes with them
    spacing: 0
    followBody: true

    // time of day being picked
    property int pickHour: 7
    property int pickMinute: 0
    // remembers which countdown preset armed the current timer so its pill stays lit
    property int activePreset: -1
    // slow dial rotation (CPU-gated on win.isOpen && (Alarm.active || Alarm.ringing))
    property real dialSpin: 0

    FrameAnimation {
        running: (Alarm.active || Alarm.ringing) && win.isOpen
        onTriggered: win.dialSpin = (win.dialSpin + frameTime * (Alarm.ringing ? 42 : 8)) % 360
    }

    onIsOpenChanged: if (isOpen) {
        const n = new Date();
        pickHour = (n.getHours() + 1) % 24;
        pickMinute = 0;
    }

    Connections {
        target: Alarm
        function onActiveChanged() {
            if (!Alarm.active)
                win.activePreset = -1;
        }
    }

    readonly property color accent: Alarm.ringing ? Colors.error : Colors.primary
    readonly property color textOnAccent: Alarm.ringing ? Colors.on_error : Colors.on_primary
    readonly property color accentContainer: Alarm.ringing ? Colors.error_container : Colors.primary_container
    readonly property color textOnAccentContainer: Alarm.ringing ? Colors.on_error_container : Colors.on_primary_container

    IpcHandler {
        target: "alarm"
        function toggle(): void { win.toggle(); }
        function open(): void { win.show(); }
        function close(): void { win.hide(); }
        function inMinutes(minutes: int): void { Alarm.setIn(minutes); }
        function at(time: string): void { Alarm.setAt(time); }
        function stop(): void { Alarm.stop(); }
        function cancel(): void { Alarm.cancel(); }
    }

    // ---- hero readout card (compact when idle) ----
    Collapse {
        open: !Alarm.active && !Alarm.ringing
        frameSpring: true
        Layout.fillWidth: true

        Rectangle {
            id: head
            Layout.fillWidth: true
            implicitHeight: 96
            radius: Motion.shapeLargeIncreased
            color: Colors.surface_container_highest

            Appear { shown: win.isOpen; frameSpring: true }

            ShapeBadge {
                id: badge
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                width: 64
                height: 64
                shapeRest: "cookie9"
                shapeActive: "cookie9"
                calmRest: false
                active: false
                color: Colors.secondary_container
                Icon {
                    anchors.centerIn: parent
                    size: 30
                    name: "alarm"
                    color: Colors.on_secondary_container
                }
            }

            Column {
                anchors.left: badge.right
                anchors.leftMargin: 16
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6

                StyledText {
                    role: "headlineMedium"
                    emphasized: true
                    preset: "editorial"
                    color: Colors.on_surface
                    text: "No alarm"
                }

                Rectangle {
                    height: 24
                    width: Math.min(parent.width, idleStatusRow.implicitWidth + 18)
                    radius: Motion.shapeFull
                    color: Colors.surface
                    clip: true

                    Row {
                        id: idleStatusRow
                        anchors.left: parent.left
                        anchors.leftMargin: 9
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 14
                            name: "schedule"
                            color: Colors.on_surface_variant
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            emphasized: true
                            preset: "badge"
                            color: Colors.on_surface_variant
                            text: "Pick a time below"
                        }
                    }
                }
            }
        }
    }

    // ---- sculpted cookie12 hero dial (expands when armed or ringing) ----
    Collapse {
        open: Alarm.active || Alarm.ringing
        frameSpring: true
        Layout.fillWidth: true

        Rectangle {
            id: dialCard
            Layout.fillWidth: true
            implicitHeight: dialCol.implicitHeight + 28
            radius: Motion.shapeLargeIncreased
            color: Colors.surface_container_highest

            Appear { shown: win.isOpen; frameSpring: true }

            ColumnLayout {
                id: dialCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                spacing: 14

                // Eyebrow row: state pill + ring time pill
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8

                    Rectangle {
                        implicitHeight: 28
                        implicitWidth: statePillRow.implicitWidth + 20
                        radius: Motion.shapeFull
                        color: win.accent
                        Behavior on color { ColorFade {} }

                        Row {
                            id: statePillRow
                            anchors.centerIn: parent
                            spacing: 6
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 15
                                filled: true
                                name: Alarm.ringing ? "alarm" : Alarm.kind === "clock" ? "schedule" : "timer"
                                color: win.textOnAccent
                            }
                            SwapText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelMedium"
                                emphasized: true
                                preset: "live"
                                active: true
                                color: win.textOnAccent
                                value: Alarm.ringing ? "Ringing" : Alarm.kind === "clock" ? "Alarm" : "Timer"
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        implicitHeight: 28
                        implicitWidth: targetPillLbl.implicitWidth + 20
                        radius: Motion.shapeFull
                        color: win.accentContainer
                        Behavior on color { ColorFade {} }

                        SwapText {
                            id: targetPillLbl
                            anchors.centerIn: parent
                            role: "labelMedium"
                            emphasized: true
                            preset: "badge"
                            active: Alarm.ringing
                            color: win.textOnAccentContainer
                            value: Alarm.ringing
                                ? (Alarm.kind === "clock" ? "Set for " + Alarm.atLabel : "Timer finished")
                                : "Rings at " + Alarm.atLabel
                        }
                    }
                }

                // Centerpiece: WavyRing + cookie12/boom MorphShape + orbiting seconds jewel
                Item {
                    id: alarmDial
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 232
                    implicitHeight: 232

                    WavyRing {
                        anchors.fill: parent
                        value: Alarm.ringing ? 1 : Alarm.fraction
                        waving: (Alarm.active || Alarm.ringing) && win.isOpen
                        overdrive: Alarm.ringing
                        activeColor: win.accent
                    }

                    SpringValue {
                        id: ringMorphSv
                        target: Alarm.ringing ? 1 : 0
                        stiffness: 380
                        ratio: 0.72
                        epsilon: 0.002
                    }

                    Item {
                        anchors.centerIn: parent
                        width: 178
                        height: 178
                        rotation: ringShake.value

                        Wiggle {
                            id: ringShake
                            amplitude: 8
                            interval: 820
                            ringing: Alarm.ringing && win.isOpen
                        }

                        MorphShape {
                            anchors.fill: parent
                            fromShape: "cookie12"
                            shape: "boom"
                            morph: ringMorphSv.value
                            spin: win.dialSpin
                            color: win.accentContainer
                        }

                        // Orbiting seconds jewel gliding in the moat between cookie12 and WavyRing
                        Item {
                            anchors.centerIn: parent
                            width: 0
                            height: 0
                            rotation: alarmOrbitSv.value

                            SpringValue {
                                id: alarmOrbitSv
                                target: win.isOpen ? Math.max(0, Alarm.duration - Alarm.remaining) * 6 : 0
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
                                opacity: Alarm.active && !Alarm.ringing ? 1 : 0
                                Behavior on color { ColorFade {} }
                                Behavior on opacity { Fade {} }
                            }
                        }
                    }

                    // Active countdown readout
                    Column {
                        anchors.centerIn: parent
                        spacing: 2
                        opacity: 1 - Math.max(0, Math.min(1, ringMorphSv.value))
                        visible: opacity > 0.01

                        RollingDigits {
                            anchors.horizontalCenter: parent.horizontalCenter
                            role: Alarm.label.length > 5 ? "headlineLarge" : "displayMedium"
                            preset: "clock"
                            active: Alarm.active
                            text: Alarm.label
                            color: win.textOnAccentContainer
                        }
                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            role: "labelMedium"
                            color: win.textOnAccentContainer
                            opacity: 0.72
                            text: Alarm.atLabel
                        }
                    }

                    // Ringing readout
                    Column {
                        anchors.centerIn: parent
                        spacing: 4
                        opacity: Math.max(0, Math.min(1, ringMorphSv.value))
                        visible: opacity > 0.01

                        Icon {
                            anchors.horizontalCenter: parent.horizontalCenter
                            name: "alarm"
                            size: 28
                            filled: true
                            color: win.textOnAccentContainer
                        }
                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            role: "headlineSmall"
                            emphasized: true
                            preset: "editorial"
                            active: Alarm.ringing
                            color: win.textOnAccentContainer
                            text: "Time's up"
                        }
                    }
                }
            }
        }
    }

    // ---- ringing: stop / snooze actions ----
    Collapse {
        open: Alarm.ringing
        frameSpring: true
        gap: 14
        Layout.fillWidth: true
        ButtonGroup {
            id: ringGroup
            readonly property real _innerW: win.panelWidth - win.padding * 2
            spacing: 10
            expandedRatio: 0.14
            Button {
                implicitWidth: Math.round((ringGroup._innerW - 10) * 0.58)
                size: "m"
                text: "Stop"
                icon: "close"
                color: Colors.error
                contentColor: Colors.on_error
                onClicked: {
                    UiCues.play("tap");
                    Alarm.stop();
                }
            }
            Button {
                implicitWidth: (ringGroup._innerW - 10) - Math.round((ringGroup._innerW - 10) * 0.58)
                size: "m"
                text: "+5 min"
                icon: "timer"
                color: Colors.primary_container
                contentColor: Colors.on_primary_container
                onClicked: {
                    UiCues.play("tap");
                    Alarm.snooze(5);
                }
            }
        }
    }

    // ---- countdown presets ----
    Collapse {
        open: !Alarm.ringing
        frameSpring: true
        gap: 14
        Layout.fillWidth: true
        ColumnLayout {
            spacing: 0

            StyledText {
                role: "labelLarge"
                emphasized: true
                preset: "eyebrow"
                color: Colors.on_surface_variant
                text: "Quick timer"
            }

            // M3E connected button group with 14% spring press-expansion
            ButtonGroup {
                Layout.topMargin: 8
                Layout.alignment: Qt.AlignHCenter
                spacing: 2
                expandedRatio: 0.14
                Repeater {
                    model: [5, 10, 15, 30, 60]
                    delegate: ConnectedButton {
                        id: preset
                        required property int modelData
                        required property int index
                        readonly property bool lit: Alarm.active && Alarm.kind === "timer" && win.activePreset === modelData
                        implicitWidth: (win.panelWidth - win.padding * 2 - 8) / 5
                        implicitHeight: 40
                        position: index === 0 ? "first" : index === 4 ? "last" : "middle"
                        selected: lit
                        tone: lit ? "primary" : "tonal"
                        text: modelData >= 60 ? "1h" : modelData + "m"
                        onClicked: {
                            UiCues.play("tap");
                            win.activePreset = modelData;
                            Alarm.setIn(modelData);
                        }
                        Appear { shown: win.isOpen; delay: 30 + preset.index * 24; frameSpring: true }
                    }
                }
            }

            Collapse {
                open: Alarm.active
                frameSpring: true
                gap: 8
                Layout.fillWidth: true
                ButtonGroup {
                    id: adjustGroup
                    spacing: 2
                    expandedRatio: 0.14
                    readonly property real _segW: (win.panelWidth - win.padding * 2 - 4) / 3
                    ConnectedButton {
                        implicitWidth: adjustGroup._segW
                        implicitHeight: 34
                        position: "first"
                        text: "−1 min"
                        onClicked: {
                            UiCues.play("tap");
                            win.activePreset = -1;
                            Alarm.add(-1);
                        }
                    }
                    ConnectedButton {
                        implicitWidth: adjustGroup._segW
                        implicitHeight: 34
                        position: "middle"
                        text: "+1 min"
                        onClicked: {
                            UiCues.play("tap");
                            win.activePreset = -1;
                            Alarm.add(1);
                        }
                    }
                    ConnectedButton {
                        implicitWidth: adjustGroup._segW
                        implicitHeight: 34
                        position: "last"
                        text: "+5 min"
                        onClicked: {
                            UiCues.play("tap");
                            win.activePreset = -1;
                            Alarm.add(5);
                        }
                    }
                }
            }
        }
    }

    // ---- time of day ----
    Collapse {
        open: !Alarm.ringing
        frameSpring: true
        gap: 14
        Layout.fillWidth: true
        ColumnLayout {
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                StyledText {
                    role: "labelLarge"
                    emphasized: true
                    preset: "eyebrow"
                    color: Colors.on_surface_variant
                    text: "Set for time"
                }
                Item { Layout.fillWidth: true }
                StyledText {
                    role: "labelSmall"
                    color: Colors.on_surface_variant
                    opacity: 0.75
                    text: "Scroll to adjust"
                }
            }

            // full-width clock picker directly on the panel surface
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 8
                spacing: 8

                Stepper {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    value: win.pickHour
                    unit: "hour"
                    onStep: d => win.pickHour = (win.pickHour + d + 24) % 24
                }
                StyledText {
                    role: "headlineMedium"
                    emphasized: true
                    preset: "clock"
                    color: Colors.primary
                    text: ":"
                }
                Stepper {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    value: win.pickMinute
                    unit: "minute"
                    onStep: d => win.pickMinute = (win.pickMinute + d * 5 + 60) % 60
                }
            }

            // dedicated primary pill below
            Button {
                Layout.fillWidth: true
                Layout.topMargin: 10
                size: "s"
                implicitHeight: 44
                style: "filled"
                icon: "check"
                text: "Set for " + String(win.pickHour).padStart(2, "0") + ":" + String(win.pickMinute).padStart(2, "0")
                onClicked: {
                    UiCues.play("tap");
                    win.activePreset = -1;
                    Alarm.setAt(String(win.pickHour).padStart(2, "0") + ":" + String(win.pickMinute).padStart(2, "0"));
                }
            }
        }
    }

    Collapse {
        open: Alarm.active
        frameSpring: true
        gap: 12
        Layout.fillWidth: true
        Button {
            Layout.fillWidth: true
            size: "s"
            text: "Cancel alarm"
            icon: "close"
            color: Colors.error_container
            contentColor: Colors.on_error_container
            onClicked: {
                UiCues.play("tap");
                Alarm.cancel();
            }
        }
    }

    // a number with a step up / down: scroll or click the buttons
    component Stepper: Rectangle {
        id: st
        property int value: 0
        property string unit: "value"
        signal step(int dir)

        implicitHeight: 64
        radius: Motion.shapeLargeIncreased
        color: Colors.surface

        MouseArea {
            anchors.fill: parent
            onWheel: w => {
                UiCues.play("tap");
                st.step(w.angleDelta.y > 0 ? 1 : -1);
            }
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 6
            anchors.rightMargin: 6
            spacing: 0
            IconButton {
                icon: "remove"
                size: "xs"
                style: "standard"
                onClicked: {
                    UiCues.play("tap");
                    st.step(-1);
                }
                Tooltip { text: "Decrease " + st.unit }
            }
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                RollingDigits {
                    anchors.centerIn: parent
                    role: "headlineLarge"
                    preset: "clock"
                    text: String(st.value).padStart(2, "0")
                    color: Colors.on_surface
                }
            }
            IconButton {
                icon: "add"
                size: "xs"
                style: "standard"
                onClicked: {
                    UiCues.play("tap");
                    st.step(1);
                }
                Tooltip { text: "Increase " + st.unit }
            }
        }
    }
}
