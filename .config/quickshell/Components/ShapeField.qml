import QtQuick
import qs

// A field of big, soft M3 Expressive shapes around the edges of a screen (the lock screen and the
// login screen), so the card in the middle has company. They spin slowly, drift a few pixels and
// morph through their own shape cycles. The field listens: key presses nudge a couple of shapes,
// `failed` shakes them (their colours stay), and `unlocking` sends them outward.
Item {
    id: field

    property real enter: 1            // 0 -> 1, springs the shapes in one after another
    property int keyTick: 0
    property bool failed: false
    property real unlockT: 0          // 0 -> 1 while unlocking

    // x, y: centre as a share of the field; size: share of its height. Composed around the card column
    // (the middle ~40% of the width stays clear): one large anchor per diagonal corner, bleeding about a
    // quarter off the edges like M3 Expressive hero shapes, one medium shape top-right and one small solid
    // accent lower-left to balance it. Kept to four on purpose (the user asked for fewer shapes).
    // Big shapes turn slowly, small ones faster; `drift` is how far each one wanders, in px.
    readonly property var _spec: [
        { x: 0.065, y: 0.13, size: 0.42, role: 0, cycle: ["cookie9", "flower", "softBurst"], speed: 5, every: 8200, drift: 14 },
        { x: 0.93, y: 0.86, size: 0.46, role: 1, cycle: ["clover4", "cookie4", "squircle"], speed: -4, every: 9000, drift: 14 },
        { x: 0.86, y: 0.21, size: 0.19, role: 2, cycle: ["sunny", "pentagon", "oval"], speed: -8, every: 7000, drift: 10 },
        { x: 0.08, y: 0.78, size: 0.09, role: 3, cycle: ["star4", "sunny"], speed: 18, every: 5600, drift: 6 }
    ]
    readonly property var _fill: [Colors.primary_container, Colors.tertiary_container, Colors.secondary_container, Colors.primary, Colors.tertiary]

    property real _t: 0
    // on screen: an item's own `visible` stays true after its window unmaps, which kept these ticking in closed popups
    readonly property bool _onScreen: visible && !!Window.window && Window.window.visible
    FrameAnimation {
        running: field._onScreen
        onTriggered: field._t += frameTime
    }

    Repeater {
        model: field._spec.length
        delegate: Item {
            id: slot
            required property int index
            readonly property var spec: field._spec[index]
            readonly property real size: field.height * spec.size
            readonly property real cx: field.width * spec.x
            readonly property real cy: field.height * spec.y
            // the shape's own spring in, staggered
            property bool arrived: false
            SpringValue {
                id: arriveS
                target: slot.arrived ? 1 : 0
                stiffness: 200
                ratio: 0.8
                epsilon: 0.002
            }
            readonly property real arrive: arriveS.value
            property real kick: 0
            property real shakeX: 0

            // a wrong password: every shape shakes sideways, one after another across the screen
            readonly property real _amp: Math.max(12, size * 0.06)
            SequentialAnimation {
                id: shake
                PauseAnimation { duration: slot.index * 30 }
                NumberAnimation { target: slot; property: "shakeX"; to: -slot._amp; duration: 45; easing.type: Easing.OutQuad }
                NumberAnimation { target: slot; property: "shakeX"; to: slot._amp; duration: 55; easing.type: Easing.InOutQuad }
                NumberAnimation { target: slot; property: "shakeX"; to: -slot._amp * 0.7; duration: 55; easing.type: Easing.InOutQuad }
                NumberAnimation { target: slot; property: "shakeX"; to: slot._amp * 0.7; duration: 55; easing.type: Easing.InOutQuad }
                NumberAnimation { target: slot; property: "shakeX"; to: 0; duration: 60; easing.type: Easing.OutQuad }
            }
            Connections {
                target: field
                function onFailedChanged() {
                    if (field.failed)
                        shake.restart();
                }
            }

            Timer {
                interval: 90 + slot.index * 80
                running: true
                onTriggered: slot.arrived = true
            }

            Connections {
                target: field
                function onKeyTickChanged() {
                    const n = field._spec.length;
                    if (slot.index === field.keyTick % n || slot.index === (field.keyTick * 3 + 2) % n) {
                        slot.kick = 1;
                        kickBack.restart();
                    }
                }
            }
            Timer {
                id: kickBack
                interval: 110
                onTriggered: slot.kick = 0
            }

            // outward from the middle while unlocking
            readonly property real _dx: (cx - field.width / 2) / Math.max(1, field.width / 2)
            readonly property real _dy: (cy - field.height / 2) / Math.max(1, field.height / 2)

            width: size
            height: size
            x: cx - size / 2 + shakeX + Math.sin(field._t * 0.35 + index * 1.7) * spec.drift + _dx * field.width * 0.22 * field.unlockT
            y: cy - size / 2 + Math.cos(field._t * 0.28 + index * 2.3) * spec.drift * 0.8 + _dy * field.height * 0.22 * field.unlockT
            scale: (0.5 + 0.5 * Math.max(0, arrive)) * (1 + 0.35 * field.unlockT)
            opacity: Math.min(1, arrive * 1.5) * (1 - field.unlockT)

            ShapeBadge {
                anchors.fill: parent
                shapeRest: slot.spec.cycle[0]
                cycle: slot.spec.cycle
                cycleInterval: slot.spec.every
                spinning: true
                spinSpeed: slot.spec.speed
                color: field._fill[slot.spec.role]
                badgeScale: 1 + 0.06 * slot.kick
            }
        }
    }
}
