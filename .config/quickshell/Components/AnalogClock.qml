import QtQuick
import qs

// The Material 3 Expressive analog clock: a cookie dial with twelve dots, a thick primary hour hand, a
// slimmer tertiary minute hand with spring motion, and a seconds dot that orbits the dot ring. Used by the
// lock and login screens. `pulse` (0..1) swells the dial for key presses, `failed` turns it to the error
// tones, and `accent` colours the seconds dot.
Item {
    id: clk

    property var date: new Date()
    property real pulse: 0
    property bool failed: false
    property color accent: Colors.on_secondary_container

    implicitWidth: 380
    implicitHeight: 380

    // angles count from when the clock appeared: raw epoch degrees (~1e10) are past float precision
    readonly property real _epoch: Math.floor(date.getTime() / 1000) - date.getTimezoneOffset() * 60
    readonly property real _start: Math.floor(Date.now() / 1000) - new Date().getTimezoneOffset() * 60
    readonly property real _run: _epoch - _start
    readonly property real secAngle: (_start % 60) * 6 + _run * 6
    readonly property real minAngle: (_start % 3600) / 10 + _run / 10
    readonly property real hourAngle: (_start % 43200) / 120 + _run / 120

    readonly property real _r: width / 2
    readonly property real _ringR: _r * 0.8

    MorphShape {
        id: dial
        anchors.centerIn: parent
        width: clk.width
        height: clk.height
        scale: 1 + 0.05 * clk.pulse
        shape: "cookie9"
        fromShape: "cookie9"
        color: clk.failed ? Colors.error_container : Colors.secondary_container
    }

    Repeater {
        model: 12
        delegate: Rectangle {
            required property int index
            readonly property bool quarter: index % 3 === 0
            width: quarter ? 12 : 8
            height: width
            radius: width / 2
            color: clk.failed ? Colors.on_error_container : Colors.on_secondary_container
            opacity: quarter ? 0.75 : 0.4
            x: clk._r + Math.sin(index * Math.PI / 6) * clk._ringR - width / 2
            y: clk._r - Math.cos(index * Math.PI / 6) * clk._ringR - height / 2
        }
    }

    // hands and the seconds dot pivot on the dial centre
    Item {
        x: clk._r
        y: clk._r
        width: 0
        height: 0

        Item {
            rotation: hourSpring.value
            SpringValue { id: hourSpring; target: clk.hourAngle; stiffness: 300; ratio: 0.8 }
            Rectangle {
                x: -11
                y: -clk._r * 0.46
                width: 22
                height: clk._r * 0.46 + 11
                radius: 11
                color: clk.failed ? Colors.error : Colors.primary
                Behavior on color { ColorFade {} }
            }
        }
        Item {
            rotation: minSpring.value
            SpringValue { id: minSpring; target: clk.minAngle; stiffness: 300; ratio: 0.8 }
            Rectangle {
                x: -8
                y: -clk._r * 0.68
                width: 16
                height: clk._r * 0.68 + 8
                radius: 8
                color: clk.failed ? Colors.on_error_container : Colors.tertiary
                Behavior on color { ColorFade {} }
            }
        }
        Item {
            rotation: secSpring.value
            SpringValue { id: secSpring; target: clk.secAngle; stiffness: 300; ratio: 0.55 }
            Rectangle {
                x: -11
                y: -clk._ringR - 11
                width: 22
                height: 22
                radius: 11
                color: clk.accent
                Behavior on color { ColorFade {} }
            }
        }
        Rectangle {
            x: -14
            y: -14
            width: 28
            height: 28
            radius: 14
            color: Colors.on_surface
        }
    }
}
