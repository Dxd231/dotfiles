import QtQuick
import qs

// The M3 Expressive indeterminate loading indicator as Compose draws it (LoadingIndicator.kt, androidx-main):
// a Morph through soft burst → cookie9 → pentagon → pill → sunny → cookie4 → oval and back, one spring
// (damping 0.6, stiffness 200) started every 650 ms, a quarter turn per morph plus progress × 90°, and
// one linear turn every 4666 ms. The shape is 38 px inside the 48 px box, scaled by spinFit so none of the
// seven leaves it; a box under 48 px shrinks it. `contained` adds the 48 px primary-container circle.
Item {
    id: indicator

    property bool running: visible
    // never tick for a hidden window (e.g. a closed popup whose loading state is still set)
    readonly property bool _active: running && visible && !!Window.window && Window.window.visible
    property bool contained: false
    property color containerColor: Colors.primary_container
    property color color: contained ? Colors.on_primary_container : Colors.primary

    implicitWidth: 48
    implicitHeight: 48
    // shrinks with a box smaller than 48 so the shape never spills out of (and gets clipped by) it
    readonly property real _k: Math.max(0, Math.min(1, Math.min(width, height) / 48))

    // the spec's sequence, by name
    readonly property var seq: ["softBurst", "cookie9", "pentagon", "pill", "sunny", "cookie4", "oval"]
    readonly property real _fit: Shapes.spinFit(seq) * 38 / 48

    property int _index: 0
    property real _angle: 90        // Compose's morphRotationTargetAngle
    property real _turn: 0

    Timer {
        interval: 650
        repeat: true
        running: indicator._active
        triggeredOnStart: true
        onTriggered: spring.target = 1
    }
    SpringValue {
        id: spring
        stiffness: 200
        ratio: 0.6
        epsilon: 0.1
        // the morph landed: the next one starts from its end shape (deferred: jump() inside the
        // moving change is a binding loop)
        onMovingChanged: if (!moving && value === 1) Qt.callLater(indicator._advance)
    }
    function _advance() {
        _index = (_index + 1) % seq.length;
        _angle = (_angle + 90) % 360;
        spring.jump(0);
    }
    FrameAnimation {
        running: indicator._active
        onTriggered: indicator._turn = (indicator._turn + frameTime * 360 / 4.666) % 360
    }

    Rectangle {
        visible: indicator.contained
        anchors.fill: parent
        radius: width / 2
        color: indicator.containerColor
        Behavior on color { ColorFade {} }
    }

    MaterialShape {
        anchors.centerIn: parent
        width: 48 * indicator._k
        height: width
        manual: true
        fromShape: indicator.seq[indicator._index]
        shape: indicator.seq[(indicator._index + 1) % indicator.seq.length]
        progress: spring.value
        fit: indicator._fit
        color: indicator.color
        spin: spring.value * 90 + indicator._angle + indicator._turn
    }
}
