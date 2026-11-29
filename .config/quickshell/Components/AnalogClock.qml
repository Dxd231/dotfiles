import QtQuick
import qs

// The Material 3 Expressive analog clock: a morphing MaterialShape dial (cookie9 at rest, flower while
// typing, cookie4 on error, sunny on unlock) with twelve dots, a thick primary hour hand, a slimmer
// tertiary minute hand with spring motion, and an orbiting seconds dot. Used by the lock and login
// screens. `pulse` (0..1) swells the dial for key presses, `typing` / `failed` / `unlocking` drive
// shape & role morphs, and `accent` colours the seconds dot.
Item {
    id: clk

    property var date: new Date()
    property real pulse: 0
    property bool typing: false
    property bool failed: false
    property bool unlocking: false
    property color accent: Colors.on_primary_container

    implicitWidth: 420
    implicitHeight: 420

    // angles count from when the clock appeared: raw epoch degrees (~1e10) are past float precision
    readonly property real _epoch: Math.floor(date.getTime() / 1000) - date.getTimezoneOffset() * 60
    readonly property real _start: Math.floor(Date.now() / 1000) - new Date().getTimezoneOffset() * 60
    readonly property real _run: _epoch - _start
    readonly property real secAngle: (_start % 60) * 6 + _run * 6
    readonly property real minAngle: (_start % 3600) / 10 + _run / 10
    readonly property real hourAngle: (_start % 43200) / 120 + _run / 120

    readonly property real _r: Math.min(width, height) / 2
    readonly property real _dialFit: Shapes.spinFit(["cookie9", "flower", "cookie4", "sunny"])
    readonly property real _ringR: _r * 0.64
    readonly property real _hourW: Math.max(14, Math.round(_r * 0.115))
    readonly property real _minW: Math.max(10, Math.round(_r * 0.078))
    readonly property real _secD: Math.max(12, Math.round(_r * 0.105))
    readonly property real _hubD: Math.max(20, Math.round(_r * 0.15))

    readonly property color _dialBg: clk.failed ? Colors.error_container
        : clk.unlocking ? Colors.tertiary_container
        : Colors.primary_container
    readonly property color _dialFg: clk.failed ? Colors.on_error_container
        : clk.unlocking ? Colors.on_tertiary_container
        : Colors.on_primary_container
    readonly property color _minFg: clk.failed ? Colors.error
        : clk.unlocking ? Colors.on_primary_container
        : Colors.on_tertiary_container

    SpringValue {
        id: dialScale
        target: 1 + 0.055 * clk.pulse + (clk.typing ? 0.025 : 0)
        stiffness: 420
        ratio: 0.62
        epsilon: 0.001
    }

    MaterialShape {
        id: dial
        anchors.centerIn: parent
        width: clk._r * 2
        height: clk._r * 2
        scale: dialScale.value
        fit: clk._dialFit
        shape: clk.failed ? "cookie4"
            : clk.unlocking ? "sunny"
            : clk.typing ? "flower"
            : "cookie9"
        color: clk._dialBg
        stiffness: 260
        ratio: 0.65
    }

    Repeater {
        model: 12
        delegate: Rectangle {
            required property int index
            readonly property bool quarter: index % 3 === 0
            width: quarter ? Math.max(8, Math.round(clk._r * 0.068)) : Math.max(5, Math.round(clk._r * 0.042))
            height: width
            radius: width / 2
            color: clk._dialFg
            opacity: quarter ? 0.85 : 0.42
            x: clk.width / 2 + Math.sin(index * Math.PI / 6) * clk._ringR - width / 2
            y: clk.height / 2 - Math.cos(index * Math.PI / 6) * clk._ringR - height / 2
            Behavior on color { ColorFade {} }
        }
    }

    // hands and the seconds dot pivot on the dial centre
    Item {
        x: clk.width / 2
        y: clk.height / 2
        width: 0
        height: 0

        Item {
            rotation: hourSpring.value
            SpringValue { id: hourSpring; target: clk.hourAngle; stiffness: 300; ratio: 0.8 }
            Rectangle {
                x: -clk._hourW / 2
                y: -clk._r * 0.38
                width: clk._hourW
                height: clk._r * 0.38 + clk._hourW / 2
                radius: Motion.shapeFull
                color: clk._dialFg
                Behavior on color { ColorFade {} }
            }
        }
        Item {
            rotation: minSpring.value
            SpringValue { id: minSpring; target: clk.minAngle; stiffness: 300; ratio: 0.8 }
            Rectangle {
                x: -clk._minW / 2
                y: -clk._r * 0.56
                width: clk._minW
                height: clk._r * 0.56 + clk._minW / 2
                radius: Motion.shapeFull
                color: clk._minFg
                Behavior on color { ColorFade {} }
            }
        }
        Item {
            rotation: secSpring.value
            SpringValue { id: secSpring; target: clk.secAngle; stiffness: 300; ratio: 0.55 }
            Rectangle {
                x: -clk._secD / 2
                y: -clk._ringR - clk._secD / 2
                width: clk._secD
                height: clk._secD
                radius: Motion.shapeFull
                color: clk.failed ? Colors.error : clk.accent
                Behavior on color { ColorFade {} }
            }
        }
        Rectangle {
            x: -clk._hubD / 2
            y: -clk._hubD / 2
            width: clk._hubD
            height: clk._hubD
            radius: Motion.shapeFull
            color: clk._dialFg
            Behavior on color { ColorFade {} }
            Rectangle {
                anchors.centerIn: parent
                width: Math.max(6, Math.round(clk._hubD * 0.36))
                height: width
                radius: width / 2
                color: clk._dialBg
                Behavior on color { ColorFade {} }
            }
        }
    }
}
