import QtQuick
import QtQuick.Shapes
import qs

// M3 Expressive wavy linear progress: a rounded wavy active indicator, a 4px gap, a flat track and a
// stop dot. With `handle` a vertical knob stands at the value, with a gap on both sides (the M3E media player
// seek bar); `handlePressed` narrows it while dragging. With `waving` the wave drifts along the bar; its height stays steady. `indeterminate` (a job of
// unknown length) sends a wave segment of steady height travelling along the track.
Item {
    id: bar

    property real value: 0 // 0..1
    property real thickness: 6
    property real amplitude: 2.5
    property real wavelength: 22
    property bool waving: false
    property bool indeterminate: false
    property color activeColor: Colors.primary
    property color trackColor: Colors.secondary_container
    property bool showStop: true
    property bool handle: false
    property bool handlePressed: false
    property real handleHeight: thickness + amplitude * 2 + 10

    property real _visual: Math.max(0, Math.min(1, value))
    Behavior on _visual { Spring { expressive: false } }

    // the wave settles flat a little before it reaches the end, and eases in from the start
    property real _amp: _visual > 0.02 || indeterminate ? amplitude : 0
    Behavior on _amp { Spring { speed: "slow" } }
    property real _phase: 0
    // on screen: an item's own `visible` stays true after its window unmaps, which kept these ticking in closed popups
    readonly property bool _onScreen: visible && !!Window.window && Window.window.visible
    FrameAnimation {
        running: (bar.waving || bar.indeterminate) && bar._onScreen
        onTriggered: bar._phase = (bar._phase + frameTime * 3) % (Math.PI * 2)
    }

    implicitWidth: 200
    implicitHeight: Math.max(thickness + amplitude * 2 + 2, handle ? handleHeight : 0)

    property real _hw: handlePressed ? 2 : 4
    Behavior on _hw { Spring {} }
    // room the knob takes out of the bar on each side of the value
    readonly property real _gap: handle && !indeterminate ? _hw / 2 + 4 : 0

    readonly property real _cap: thickness / 2
    // the travelling segment of an indeterminate bar, as a share of the width
    readonly property real _seg: 0.32
    property real _ind: 0
    NumberAnimation on _ind {
        from: 0
        to: 1
        duration: 1500
        loops: Animation.Infinite
        running: bar.indeterminate && bar._onScreen
    }
    readonly property real _start: indeterminate ? Math.max(0, (_ind * (1 + _seg) - _seg) * width) : 0
    readonly property real _end: indeterminate ? Math.min(width, _ind * (1 + _seg) * width) : _visual * width
    readonly property bool _hasActive: _end - _gap - _start > _cap * 2
    readonly property real _trackStart: indeterminate ? _cap : handle ? _end + _gap + _cap : _hasActive ? _end + 4 + _cap : _cap

    function wave() {
        const pts = [];
        const x0 = _start + _cap, x1 = Math.max(_cap, _end - _gap - _cap);
        const n = Math.max(2, Math.ceil((x1 - x0) / 3));
        const k = Math.PI * 2 / wavelength;
        for (let i = 0; i <= n; i++) {
            const x = x0 + (x1 - x0) * i / n;
            pts.push(Qt.point(x, height / 2 + _amp * Math.sin(k * x - _phase)));
        }
        return pts;
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeColor: bar._trackStart < bar.width - bar._cap ? bar.trackColor : "transparent"
            strokeWidth: bar.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            startX: bar._trackStart
            startY: bar.height / 2
            PathLine { x: Math.max(bar._trackStart, bar.width - bar._cap); y: bar.height / 2 }
        }
        ShapePath {
            strokeColor: bar._hasActive ? bar.activeColor : "transparent"
            strokeWidth: bar.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathPolyline { path: bar._hasActive ? bar.wave() : [] }
        }
    }
    Rectangle {
        visible: bar.showStop && !bar.indeterminate && bar._trackStart < bar.width - bar._cap * 2
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: bar._cap - 2
        width: 4
        height: 4
        radius: 2
        color: bar.activeColor
    }
    Rectangle {
        id: knob
        visible: bar.handle && !bar.indeterminate
        // only bars with a knob place it (a delegate being torn down has no bar left)
        x: bar && bar.handle ? Math.max(0, Math.min(bar.width - bar._hw, bar._end - bar._hw / 2)) : 0
        anchors.verticalCenter: parent.verticalCenter
        width: bar._hw
        height: bar.handleHeight
        radius: width / 2
        color: bar.activeColor
    }
}
