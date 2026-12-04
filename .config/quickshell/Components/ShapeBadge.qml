import QtQuick
import QtQuick.Shapes
import qs

// A small turning M3 Expressive shape that holds an icon (or any content). It morphs from
// `shapeRest` to `shapeActive` with overshoot when `active`, turns while `spinning`, and
// `badgeScale` is a spring a caller can kick for feedback.
//
// `busy` makes the badge the loader: it keeps its content, turns at loader speed and moves up through the
// calm and festive shapes. Call `finish(true|false)` when the work ends: it lands on a flower (done) or an
// error-coloured boom (failed), holds for a moment and springs back to rest.
Item {
    id: badge

    property var shapeRest: "cookie4"
    property var shapeActive: "clover4"
    property bool active: false
    property bool spinning: false
    property real spinSpeed: 22         // degrees a second while spinning
    // shapes to move through, one after another, each with the same overshooting morph
    property var cycle: []
    property int cycleInterval: 2600
    property color color: Colors.primary_container
    property real badgeScale: 1
    // extra turn in degrees, for a caller that drives the shape like a knob
    property real turn: 0
    property bool busy: false
    // keep thin shapes even at badge size (see the rule in Shapes)
    property bool allowThin: false
    // rest as a plain circle; shapeRest shows only while hovered or spinning (false keeps shapeRest: it carries meaning)
    property bool calmRest: true
    // set by a chip around the badge; the badge's own pointer hover counts too
    property bool hovered: false
    readonly property bool _lit: hovered || pointer.hovered
    property int resultHold: 1800
    // "", "ok" or "error" while a result is showing
    property string landed: ""
    default property alias content: contentHolder.data

    implicitWidth: 24
    implicitHeight: 24
    SpringValue { id: scaleS; target: badge.badgeScale; stiffness: 800; ratio: 0.6; epsilon: 0.002 }
    scale: scaleS.value

    // morph 0 -> 1 runs between the previous and the current shape; the outline snaps to the old
    // shape and springs to the new one, so every change overshoots
    property var _from: shapeRest
    // on screen: an item's own `visible` stays true after its window unmaps, which kept these ticking in closed popups
    readonly property bool _onScreen: visible && !!Window.window && Window.window.visible
    property var _to: shapeRest
    readonly property real _morph: morphSpring.value
    property int _turns: 0
    property real _spin: 0

    function _target() {
        return active ? shapeActive : (calmRest && !_lit && !spinning ? "circle" : shapeRest);
    }
    // The change handlers below also fire while the badge is being built (`calmRest: false` set on it), before
    // a bound shapeRest has its value: an empty name ("Shapes: unknown shape"). The shapes are set once, here;
    // the turn that early call starts still plays (the badge's quarter-turn in).
    property bool _built: false
    Component.onCompleted: {
        _to = _target();
        _from = _to;
        _built = true;
    }
    function _go(shape) {
        if (_built) {
            _from = _to;
            _to = shape;
        }
        _turns += 1;
        morphSpring.jump(0);
        morphSpring.target = 1;
    }
    onActiveChanged: _go(_target())
    on_LitChanged: if (!busy && landed === "") _go(_target())
    onSpinningChanged: if (!busy && landed === "") _go(_target())
    // calm rest toggling (the media badge: paused ⇄ playing) moves between the circle and the rest shape
    onCalmRestChanged: if (!active && !busy && landed === "") _go(_target())
    // the active shape changing while active (an alarm starting to ring) morphs there too
    onShapeActiveChanged: if (active) _go(shapeActive)
    // and the rest shape changing while at rest (a mode switch) morphs as well
    onShapeRestChanged: if (!active && !busy && landed === "") _go(_target())
    property int _cycleAt: 0
    Timer {
        interval: badge.cycleInterval
        repeat: true
        running: badge.cycle.length > 1 && badge.visible
        onTriggered: {
            badge._cycleAt = (badge._cycleAt + 1) % badge.cycle.length;
            badge._go(badge.cycle[badge._cycleAt]);
        }
    }
    SpringValue {
        id: morphSpring
        target: 1
        stiffness: Motion.landingStiffness
        ratio: Motion.landingRatio
        epsilon: 0.001
    }
    FrameAnimation {
        running: (badge.spinning || badge.busy) && badge._onScreen
        onTriggered: badge._spin = (badge._spin + frameTime * (badge.busy ? 160 : badge.spinSpeed)) % 360
    }

    readonly property var _busyShapes: ["cookie4", "sunny", "flower"]
    property int _busyAt: 0
    onBusyChanged: {
        if (busy) {
            landed = "";
            landTimer.stop();
            _busyAt = 0;
            _go(_busyShapes[0]);
        } else if (landed === "") {
            _go(_target());
        }
    }
    Timer {
        interval: 650
        repeat: true
        running: badge.busy && badge.visible
        onTriggered: {
            badge._busyAt = (badge._busyAt + 1) % badge._busyShapes.length;
            badge._go(badge._busyShapes[badge._busyAt]);
        }
    }
    function finish(ok) {
        busy = false;
        landed = ok ? "ok" : "error";
        _go(ok ? "flower" : "boom");
        landTimer.restart();
    }
    Timer {
        id: landTimer
        interval: badge.resultHold
        onTriggered: {
            badge.landed = "";
            badge._go(badge._target());
        }
    }

    // a HoverHandler blinds the items below it, so a badge inside a chip's MouseArea sets ownHover false and
    // takes `hovered` from the chip (otherwise the chip only sees hover on the rim around the badge)
    property bool ownHover: true
    HoverHandler { id: pointer; enabled: badge.calmRest && badge.ownHover }

    MorphShape {
        anchors.fill: parent
        rendererType: Shape.GeometryRenderer
        // the Icon.qml recipe: 4x-size layer + 4x MSAA + mipmap (plain 4x MSAA stair-stepped 80 px circles)
        layer.enabled: true
        layer.samples: 4
        layer.textureSize: Qt.size(Math.ceil(width * 4), Math.ceil(height * 4))
        layer.mipmap: true
        layer.smooth: true
        shape: badge._to
        fromShape: badge._from
        morph: badge._morph
        allowThin: badge.allowThin
        spin: badge._spin + badge._turns * 90 + badge.turn
        color: badge.landed === "error" ? Colors.error_container : badge.color
    }

    Item {
        id: contentHolder
        anchors.fill: parent
    }
}
