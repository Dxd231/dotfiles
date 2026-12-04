import QtQuick
import QtQuick.Shapes
import qs

// A ShapeBadge inside a thin progress ring (optional, `ring: false` drops it): the ring fills as the day's goal is
// approached and takes a second lap in `overColor` past it. While `nudging` the badge morphs calmly
// through a few shapes (and settles back to its own shape when the nudge stops). Put the icon inside.
Item {
    id: gb

    property bool ring: true            // false: just the badge, no ring
    property bool wavy: false           // true: M3E squiggle WavyRing instead of plain circle arc
    property bool waving: false         // animates wave drift when wavy is true
    property real amplitude: 1.6
    property int waves: 10
    property real gap: 16
    property real progress: 0           // 0..1
    property real over: 0               // 0..1, how far the second lap is
    property color arcColor: Colors.primary
    property color overColor: Colors.tertiary
    property color trackColor: Qt.alpha(arcColor, 0.22)
    property real thickness: 2.5
    property bool nudging: false
    property var nudgeShapes: ["cookie4", "star4", "cookie9"]

    property var shapeRest: "cookie9"
    property var shapeActive: "star4"
    property bool active: false
    property bool spinning: false
    property bool calmRest: true
    property bool hovered: false
    property real spinSpeed: 22
    property color color: Colors.primary_container
    property real badgeSize: Math.max(24, Math.round(Math.min(width, height) - (ring ? thickness * 2 + (wavy ? amplitude * 2 + 8 : 8) : 0)))
    property alias badgeScale: badge.badgeScale
    default property alias content: badge.content

    Behavior on arcColor { ColorFade {} }
    Behavior on overColor { ColorFade {} }

    implicitWidth: ring ? 30 : 24
    implicitHeight: ring ? 30 : 24

    SpringValue { id: pSpring; target: gb.progress; stiffness: 380; ratio: 0.8; epsilon: 0.001 }
    SpringValue { id: oSpring; target: gb.over; stiffness: 380; ratio: 0.8; epsilon: 0.001 }
    readonly property real _p: pSpring.value
    readonly property real _o: oSpring.value

    readonly property real _r: (width - thickness) / 2

    onNudgingChanged: {
        if (!nudging)
            badge._go(badge._target());
    }

    WavyRing {
        visible: gb.ring && gb.wavy
        anchors.fill: parent
        thickness: gb.thickness
        amplitude: gb.amplitude
        waves: gb.waves
        gap: gb.gap
        value: Math.min(1, Math.max(0, gb.progress))
        overdrive: gb.over > 0.004
        overValue: Math.min(1, Math.max(0, gb.over))
        waving: gb.waving
        activeColor: gb.arcColor
        overColor: gb.overColor
        trackColor: gb.trackColor
    }

    Shape {
        visible: gb.ring && !gb.wavy
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeColor: gb.trackColor
            strokeWidth: gb.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: gb.width / 2
                centerY: gb.height / 2
                radiusX: gb._r
                radiusY: gb._r
                startAngle: -90
                sweepAngle: 359.9
            }
        }
        ShapePath {
            strokeColor: gb._p > 0.004 ? gb.arcColor : "transparent"
            strokeWidth: gb.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: gb.width / 2
                centerY: gb.height / 2
                radiusX: gb._r
                radiusY: gb._r
                startAngle: -90
                sweepAngle: Math.min(359.9, Math.max(0, gb._p) * 360)
            }
        }
        ShapePath {
            strokeColor: gb._o > 0.004 ? gb.overColor : "transparent"
            strokeWidth: gb.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: gb.width / 2
                centerY: gb.height / 2
                radiusX: gb._r
                radiusY: gb._r
                startAngle: -90
                sweepAngle: Math.min(359.9, Math.max(0, gb._o) * 360)
            }
        }
    }

    ShapeBadge {
        id: badge
        anchors.centerIn: parent
        width: gb.badgeSize
        height: gb.badgeSize
        calmRest: gb.calmRest
        hovered: gb.hovered
        shapeRest: gb.shapeRest
        shapeActive: gb.shapeActive
        active: gb.active
        spinning: gb.spinning
        spinSpeed: gb.spinSpeed
        color: gb.color
        cycle: gb.nudging ? gb.nudgeShapes : []
        cycleInterval: 3000
    }
}
