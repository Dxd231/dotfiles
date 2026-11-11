import QtQuick
import qs

// Text whose digits roll vertically when they change (old one slides out, new one in from above).
// Every digit sits in one fixed cell (the width of an "8", the colon with its own), so the string
// keeps one width as the numbers tick over. Any other character (m, h, ~, a space) keeps its own width.
Item {
    id: root

    property string text
    // an M3 type-scale role, like StyledText; it sets size, weight and tracking. Empty = the raw values below
    property string role: ""
    property bool emphasized: true
    property int pixelSize: role ? Typography.size(role) : 24
    property int weight: role ? Typography.weight(role, emphasized) : Font.Bold
    property real letterSpacing: role ? Typography.tracking(role, emphasized) : 0
    property color color: Colors.on_surface

    property real digitWidth: 0
    readonly property real overhang: 2
    property real colonWidth: 0

    Behavior on color { ColorFade {} }

    implicitWidth: row.implicitWidth
    implicitHeight: probe.implicitHeight

    Text {
        id: probe
        visible: false
        text: "8"
        font.family: Typography.family
        font.pixelSize: root.pixelSize
        font.variableAxes: Typography.axes(root.pixelSize)
        font.weight: root.weight
        font.letterSpacing: root.letterSpacing
    }
    TextMetrics {
        id: metrics
        font: probe.font
    }
    function measure() {
        metrics.text = "8";
        digitWidth = metrics.advanceWidth;
        metrics.text = ":";
        colonWidth = metrics.advanceWidth;
    }
    Component.onCompleted: Qt.callLater(measure)
    // size, weight or `font toggle` all change the cell widths
    Connections {
        target: probe
        function onFontChanged() { Qt.callLater(root.measure); }
    }

    Row {
        id: row
        Repeater {
            model: root.text.length
            delegate: Item {
                id: digit
                required property int index
                readonly property string target: root.text.charAt(index)
                property string shown: target
                // natural width until the cell size has been measured
                width: (target === ":" ? root.colonWidth : /\d/.test(target) ? root.digitWidth : letter.implicitWidth) || current.implicitWidth
                height: root.implicitHeight

                onTargetChanged: {
                    if (target === shown) {
                        // back to what's on show while a roll to something else is under way: cancel
                        // it, or it would finish on the stale value
                        if (roll.running) {
                            roll.stop();
                            current.y = 0;
                            incoming.y = -digit.height;
                        }
                        return;
                    }
                    incoming.text = target;
                    roll.restart();
                }

                Text {
                    id: letter
                    visible: false
                    text: digit.target === " " ? "\u00a0" : digit.target
                    font: probe.font
                }
                // the roll is clipped top and bottom only: bold glyphs draw a little past their
                // advance (Google Sans Flex), so the window reaches past the cell on both sides
                Item {
                    x: -root.overhang
                    width: digit.width + 2 * root.overhang
                    height: digit.height
                    clip: true

                    Text {
                        id: current
                        x: root.overhang + (digit.width - width) / 2
                        text: digit.shown
                        color: root.color
                        font: probe.font
                    }
                    Text {
                        id: incoming
                        x: root.overhang + (digit.width - width) / 2
                        y: -digit.height
                        color: root.color
                        font: probe.font
                    }
                }
                ParallelAnimation {
                    id: roll
                    NumberAnimation { target: current; property: "y"; from: 0; to: digit.height; duration: Motion.expressiveFastSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveFastSpatial }
                    NumberAnimation { target: incoming; property: "y"; from: -digit.height; to: 0; duration: Motion.expressiveFastSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveFastSpatial }
                    onFinished: {
                        digit.shown = incoming.text;
                        current.y = 0;
                        incoming.y = -digit.height;
                    }
                }
            }
        }
    }
}
