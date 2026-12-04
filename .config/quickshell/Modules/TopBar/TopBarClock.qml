pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs
import qs.Components
import qs.Services

// Center Hero Island content: 3-segment M3E connected ButtonGroup (Time + Alarm | Date | Focus/Pomodoro).
// Pressing any segment expands it ~14% on a 100 Hz fast spatial SpringValue while neighbors smoothly yield.
ButtonGroup {
    id: clock

    property var calendarPopup: null
    property var focusPopup: null
    property var alarmPopup: null

    readonly property Item timeAnchor: timeSeg
    readonly property Item dateAnchor: dateSeg
    readonly property Item focusAnchor: focusSeg

    spacing: 2
    expandedRatio: 0.14

    SystemClock {
        id: sysClock
        precision: SystemClock.Minutes
    }
    readonly property string timeText: Qt.formatDateTime(sysClock.date, "HH:mm")
    readonly property string dateText: Qt.formatDateTime(sysClock.date, "ddd, d MMM")

    // Fixed digit cell measurement so minute ticks never nudge the center island
    property real digitWidth: 0
    property real colonWidth: 0
    StyledText {
        id: probe
        visible: false
        role: "titleSmall"
        emphasized: true
        preset: "clock"
    }
    TextMetrics {
        id: metrics
        font: probe.font
    }
    function measure() {
        metrics.text = "8";
        const w8 = metrics.advanceWidth;
        metrics.text = "0";
        const w0 = metrics.advanceWidth;
        digitWidth = Math.ceil(Math.max(w8, w0));
        metrics.text = ":";
        colonWidth = Math.ceil(metrics.advanceWidth);
    }
    Component.onCompleted: Qt.callLater(measure)
    Connections {
        target: probe
        function onFontChanged() { clock.measure(); }
    }

    // ---- Segment 1: Hero Time + Alarm ----
    TopBarPill {
        id: timeSeg
        segmentPosition: "first"
        checked: !!clock.alarmPopup && clock.alarmPopup.isOpen
        color: Alarm.ringing ? Colors.error
            : checked ? Colors.primary
            : Colors.primary_container
        contentColor: Alarm.ringing ? Colors.on_error
            : checked ? Colors.on_primary
            : Colors.on_primary_container
        tip: Alarm.ringing ? "Stop alarm" : Alarm.active ? "Alarm set" : "Quick alarm"
        forceTip: true

        SpringValue {
            id: timeW
            target: timeRow.implicitWidth + 28
            stiffness: 380
            ratio: 0.8
        }
        implicitWidth: Math.max(64, timeW.value)

        rotation: alarmShake.value
        Wiggle {
            id: alarmShake
            amplitude: 6
            interval: 680
            ringing: Alarm.ringing
        }

        onClicked: {
            if (Alarm.ringing)
                Alarm.stop();
            else if (clock.alarmPopup)
                clock.alarmPopup.toggle();
        }

        Row {
            id: timeRow
            anchors.centerIn: parent
            spacing: 4

            Icon {
                readonly property real grow: alarmIconSv.value
                SpringValue {
                    id: alarmIconSv
                    target: Alarm.active || Alarm.ringing ? 1 : 0
                    stiffness: 800
                    ratio: 0.6
                }
                visible: grow > 0.01
                width: 18 * Math.max(0, Math.min(1, grow))
                opacity: Math.max(0, Math.min(1, grow))
                scale: Math.max(0, grow)
                anchors.verticalCenter: parent.verticalCenter
                name: "alarm"
                size: 18
                filled: true
                color: timeSeg.contentColor
            }

            Row {
                anchors.verticalCenter: parent.verticalCenter
                Repeater {
                    model: clock.timeText.length
                    delegate: Item {
                        id: digitCell
                        required property int index
                        readonly property string targetChar: clock.timeText.charAt(index)
                        property string shownChar: targetChar

                        width: (targetChar === ":" ? clock.colonWidth : clock.digitWidth) || curTxt.implicitWidth
                        height: curTxt.implicitHeight

                        onTargetCharChanged: {
                            if (targetChar === shownChar) {
                                if (rollAnim.running) {
                                    rollAnim.stop();
                                    curTxt.y = 0;
                                    inTxt.y = -digitCell.height;
                                }
                                return;
                            }
                            inTxt.text = targetChar;
                            rollAnim.restart();
                        }

                        Item {
                            readonly property real overhang: 3
                            x: -overhang
                            width: digitCell.width + 2 * overhang
                            height: digitCell.height
                            clip: true

                            StyledText {
                                id: curTxt
                                x: parent.overhang + (digitCell.width - width) / 2
                                role: "titleSmall"
                                emphasized: true
                                preset: "clock"
                                active: timeSeg.checked || timeSeg.pressed || Alarm.ringing
                                color: timeSeg.contentColor
                                text: digitCell.shownChar
                            }
                            StyledText {
                                id: inTxt
                                x: parent.overhang + (digitCell.width - width) / 2
                                role: "titleSmall"
                                emphasized: true
                                preset: "clock"
                                active: timeSeg.checked || timeSeg.pressed || Alarm.ringing
                                color: timeSeg.contentColor
                                y: -height
                            }
                        }

                        ParallelAnimation {
                            id: rollAnim
                            NumberAnimation {
                                target: curTxt; property: "y"; from: 0; to: digitCell.height
                                duration: Motion.expressiveFastSpatialDuration
                                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveFastSpatial
                            }
                            NumberAnimation {
                                target: inTxt; property: "y"; from: -digitCell.height; to: 0
                                duration: Motion.expressiveFastSpatialDuration
                                easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveFastSpatial
                            }
                            onFinished: {
                                digitCell.shownChar = inTxt.text;
                                curTxt.y = 0;
                                inTxt.y = -digitCell.height;
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- Segment 2: Date ----
    TopBarPill {
        id: dateSeg
        segmentPosition: "middle"
        checked: !!clock.calendarPopup && clock.calendarPopup.isOpen
        color: checked ? Colors.primary : Colors.surface_container_high
        contentColor: checked ? Colors.on_primary : Colors.on_surface

        SpringValue {
            id: dateW
            target: dateLbl.implicitWidth + 26
            stiffness: 380
            ratio: 0.8
        }
        implicitWidth: Math.max(64, dateW.value)

        onHoveredChanged: if (hovered && clock.calendarPopup) clock.calendarPopup.prewarm()
        onClicked: if (clock.calendarPopup) clock.calendarPopup.toggle()

        StyledText {
            id: dateLbl
            anchors.centerIn: parent
            role: "labelLarge"
            emphasized: dateSeg.checked
            roundness: 85
            active: dateSeg.checked || dateSeg.pressed
            color: dateSeg.contentColor
            text: clock.dateText
        }
    }

    // ---- Segment 3: Focus / Pomodoro ----
    TopBarPill {
        id: focusSeg
        segmentPosition: "last"
        readonly property bool showTime: Pomodoro.active
        property string lastLabel: Pomodoro.label
        onShowTimeChanged: if (showTime) lastLabel = Pomodoro.label
        Connections {
            target: Pomodoro
            function onLabelChanged() { if (focusSeg.showTime) focusSeg.lastLabel = Pomodoro.label; }
        }

        checked: !!clock.focusPopup && clock.focusPopup.isOpen
        color: checked ? Colors.primary
            : Pomodoro.active ? Colors.primary_container
            : Colors.surface_container_high
        contentColor: checked ? Colors.on_primary
            : Pomodoro.active ? Colors.on_primary_container
            : Colors.on_surface
        tip: Pomodoro.active
            ? (Pomodoro.onBreak ? "Break " + Pomodoro.label : "Focus " + Pomodoro.label)
            : "Focus timer"
        forceTip: true

        readonly property real _fPadL: groupDelta >= 0 ? 5 + groupDelta / 2 : Math.max(2, 5 + groupDelta * (3 / 13))
        readonly property real _fPadR: groupDelta >= 0 ? 14 + groupDelta / 2 : Math.max(4, 14 + groupDelta * (10 / 13))
        minGroupWidth: showTime ? Math.max(38, implicitWidth - 13) : 0

        SpringValue {
            id: focusW
            target: focusSeg.showTime ? 5 + 26 + 6 + focusDigits.implicitWidth + 14 : 38
            stiffness: 380
            ratio: 0.8
        }
        implicitWidth: Math.max(38, focusW.value)

        onClicked: if (clock.focusPopup) clock.focusPopup.toggle()

        ShapeBadge {
            id: focusBadge
            x: focusSeg.showTime ? focusSeg._fPadL : Math.round((focusSeg.width - width) / 2)
            anchors.verticalCenter: parent.verticalCenter
            width: 26
            height: 26
            opacity: focusSeg.checked ? 0 : 1
            visible: opacity > 0
            Behavior on opacity { Fade {} }
            shapeRest: "circle"
            shapeActive: "sunny"
            calmRest: false
            active: Pomodoro.active
            hovered: false
            ownHover: false
            color: focusSeg.checked ? Qt.alpha(Colors.on_primary, 0.20)
                : Pomodoro.active ? Colors.primary
                : Colors.secondary_container
            badgeScale: focusSeg.pressed ? 0.92 : focusSeg.checked ? 0.72 : 1.0
        }

        Icon {
            x: focusBadge.x + (focusBadge.width - width) / 2
            anchors.verticalCenter: parent.verticalCenter
            size: 16
            name: Pomodoro.onBreak ? "coffee" : "timer"
            filled: true
            color: focusSeg.checked ? Colors.on_primary
                : Pomodoro.active ? Colors.on_primary
                : Colors.on_secondary_container
        }

        Item {
            x: focusBadge.x + focusBadge.width + 6
            width: Math.max(0, focusSeg.width - x - focusSeg._fPadR)
            height: parent.height
            clip: true
            opacity: focusSeg.showTime ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { Fade {} }

            RollingDigits {
                id: focusDigits
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                emphasized: focusSeg.checked || Pomodoro.active
                preset: "live"
                active: focusSeg.checked || focusSeg.pressed
                color: focusSeg.contentColor
                text: focusSeg.showTime ? Pomodoro.label : focusSeg.lastLabel
            }
        }
    }
}
