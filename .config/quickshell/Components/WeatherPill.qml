import QtQuick
import QtQuick.Shapes
import qs
import qs.Components

// One pill of a weather connected group (UV, air, rain, sun): an icon and words, and for the sun pill a small arc
// with the sun's place in the day. `tone` is the band's (calm | warn | alert) and picks the colour role; `first` and
// `last` round the group's outer ends, the inner corners stay small. `extra` is the group's even share of its spare
// width (negative when the words don't fit, so the longest elides). Used by WidgetWeather and the calendar's weather.
Rectangle {
    id: seg

    property string icon
    property string text
    // calm | warn | alert (the band's tone; the colour role follows it)
    property string tone: "calm"
    property bool first: false
    property bool last: false
    // -2 = no arc; -1 = night (arc shown, no dot); 0..1 = the sun's place in the day
    property real sunProgress: -2
    // the group's even share of its spare width (negative when the words do not fit)
    property real extra: 0
    // space at each end
    readonly property real pad: 10
    // icon and arc, with their gaps; the words take the rest
    readonly property real fixedWidth: (icon !== "" ? 22 : 0) + (sunProgress > -2 ? 30 : 0)
    readonly property real natural: pad * 2 + fixedWidth + label.implicitWidth

    readonly property color fg: tone === "alert" ? Colors.on_error_container : tone === "warn" ? Colors.on_tertiary_container : Colors.on_surface
    readonly property color iconFg: tone === "alert" ? Colors.on_error_container : tone === "warn" ? Colors.on_tertiary_container : Colors.primary
    readonly property real outer: height / 2

    height: 32
    SpringValue { id: segW; target: Math.max(seg.height, seg.natural + seg.extra); stiffness: 800; ratio: 0.6; epsilon: 0.1 }
    width: segW.value
    color: tone === "alert" ? Colors.error_container : tone === "warn" ? Colors.tertiary_container : Colors.surface_container_highest
    Behavior on color { ColorFade {} }
    topLeftRadius: first ? outer : Motion.shapeSmall
    bottomLeftRadius: first ? outer : Motion.shapeSmall
    topRightRadius: last ? outer : Motion.shapeSmall
    bottomRightRadius: last ? outer : Motion.shapeSmall
    clip: true

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 6

        Icon {
            visible: seg.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            size: 16
            name: seg.icon
            color: seg.iconFg
        }
        // the sun's arc: dawn at the left end, dusk at the right, the dot where the sun is now
        Item {
            visible: seg.sunProgress > -2
            anchors.verticalCenter: parent.verticalCenter
            width: 24
            height: 14
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    strokeColor: Qt.alpha(seg.iconFg, 0.7)
                    strokeWidth: 2
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    PathAngleArc {
                        centerX: 12
                        centerY: 12
                        radiusX: 9
                        radiusY: 9
                        startAngle: 180
                        sweepAngle: 180
                    }
                }
            }
            Rectangle {
                readonly property real a: (180 + 180 * Math.max(0, Math.min(1, seg.sunProgress))) * Math.PI / 180
                visible: seg.sunProgress >= 0
                width: 6
                height: 6
                radius: Motion.shapeFull
                color: seg.iconFg
                x: 12 + 9 * Math.cos(a) - width / 2
                y: 12 + 9 * Math.sin(a) - height / 2
            }
        }
        SwapText {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, Math.min(implicitWidth, seg.width - seg.pad * 2 - seg.fixedWidth))
            elide: Text.ElideRight
            role: "labelMedium"
            emphasized: true
            preset: "badge"
            color: seg.fg
            value: seg.text
        }
    }
}
