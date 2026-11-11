pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Pomodoro chip, next to the date: a shape badge that follows the phase (focus / short / long break) and
// turns while the timer runs. The countdown slides open beside it while a session is running or paused
// part-way, and shuts again when the timer is idle. Click opens the focus panel.
Clickable {
    id: chip

    property var focusPopup: null

    readonly property bool showTime: Pomodoro.active
    // the label that was showing last, kept while the width springs shut
    property string lastLabel: Pomodoro.label
    onShowTimeChanged: if (showTime)
        lastLabel = Pomodoro.label
    Connections {
        target: Pomodoro
        function onLabelChanged() { if (chip.showTime) chip.lastLabel = Pomodoro.label; }
    }
    readonly property real labelW: showTime ? digits.implicitWidth + 6 : 0

    readonly property var modeShapes: ({ focus: 1, short: 5, long: 2 })
    readonly property color tile: Pomodoro.onBreak ? Colors.tertiary : Colors.primary
    readonly property color onTile: Pomodoro.onBreak ? Colors.on_tertiary : Colors.on_primary

    height: 24
    width: Math.max(0, widthSpring.value)
    SpringValue {
        id: widthSpring
        target: 4 + badge.width + chip.labelW + (chip.showTime ? 6 : 4)
        stiffness: 380
        ratio: 0.8
    }
    clip: true
    restRadius: height / 2
    pressedRadius: Motion.shapeExtraSmall
    checkedRadius: Motion.shapeSmall
    checked: !!focusPopup && focusPopup.isOpen
    color: checked ? Colors.secondary_container : "transparent"
    contentColor: checked ? Colors.on_secondary_container : Colors.on_surface
    scale: scaleSpring.value
    SpringValue {
        id: scaleSpring
        target: chip.pressed ? 0.93 : chip.hovered ? 1.05 : 1
        stiffness: 800
        ratio: 0.6
    }
    onClicked: if (focusPopup) focusPopup.toggle()

    ShapeBadge {
        id: badge
        x: 4
        anchors.verticalCenter: parent.verticalCenter
        width: 20
        height: 20
        calmRest: true
        hovered: chip.hovered
        shapeRest: chip.modeShapes[Pomodoro.mode]
        shapeActive: "sunny"
        active: chip.checked
        property real turn: Pomodoro.running ? 40 : 0
        readonly property real turnNow: turnSpring.value
        SpringValue {
            id: turnSpring
            target: badge.turn
            stiffness: 200
            ratio: 0.8
        }
        spinSpeed: Math.max(0, turnNow)
        spinning: turn > 0 || turnNow > 0.5
        color: chip.tile
        Icon {
            anchors.centerIn: parent
            size: 12
            name: "timer"
            color: chip.onTile
        }
    }

    RollingDigits {
        id: digits
        x: 4 + badge.width + 6
        anchors.verticalCenter: parent.verticalCenter
        role: "labelLarge"
        emphasized: Pomodoro.running
        color: chip.contentColor
        text: chip.showTime ? Pomodoro.label : chip.lastLabel
        opacity: chip.showTime ? 1 : 0
        Behavior on opacity { Fade {} }
    }
}
