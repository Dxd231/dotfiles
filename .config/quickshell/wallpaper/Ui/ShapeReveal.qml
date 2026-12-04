import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import qs
import qs.Components

// Android 16/17-inspired M3E Shape Effect reveal (default for manual wallpaper changes):
//   Beat 1 (Cutout pop-in, ~280 ms): the incoming wallpaper bounces into view framed inside a prominent
//     M3E shape cutout (~54% screen height) at `origin` on an expressive spring (280 / 0.62) with a
//     -18° -> 0° turn-in, while the outgoing wallpaper dims to 0.42 over Colors.surface and recedes
//     (1.0 -> 0.97) for crisp figure-ground contrast.
//   Beat 2 (Expressive bloom, ~600 ms): the framed shape sweeps outward to fill the entire screen on a
//     lush spatial spring (95 / 0.85) with a +45° turn, keeping its bold scalloped silhouette across the
//     viewport before rounding smoothly into a circle past the corners as the picture settles (1.06 -> 1.0).
// Zero GPU cost at rest: all layers, timers and springs run only while `running` is true.
WallTransition {
    id: reveal

    readonly property int _baseSize: 256
    property string _startShape: "cookie9"
    property var _morph: null
    property real _cutoutScale: 2.2
    property real _maxScale: 12
    property point _center: Qt.point(0, 0)
    property bool _expanding: false

    // Beat 1: expressive bouncy pop-in to hero cutout size
    SpringValue {
        id: popSpring
        stiffness: 280
        ratio: 0.62
        epsilon: 0.002
        onValueChanged: reveal._syncSlots()
    }

    // Beat 2: lush sweeping expansion from hero cutout to full screen
    SpringValue {
        id: expandSpring
        stiffness: 95
        ratio: 0.85
        epsilon: 0.001
        onValueChanged: reveal._syncSlots()
        onMovingChanged: {
            if (!expandSpring.moving && reveal.running && reveal._expanding && expandSpring.value >= 0.99)
                reveal.complete();
        }
    }

    Timer {
        id: holdTimer
        interval: 280
        repeat: false
        onTriggered: {
            if (!reveal.running)
                return;
            reveal._expanding = true;
            expandSpring.target = 1;
        }
    }

    function _syncSlots() {
        if (!reveal.running)
            return;
        const p1 = Math.max(0, Math.min(1, popSpring.value));
        const p2 = Math.max(0, Math.min(1, expandSpring.value));
        const total = p1 * 0.35 + p2 * 0.65;
        if (reveal.to)
            reveal.to.depthScale = 1.06 - 0.06 * total;
        if (reveal.from && reveal.from.visible) {
            reveal.from.opacity = 1 - 0.58 * p1;
            if (reveal.from.zoom >= 1.04)
                reveal.from.depthScale = 1 - 0.03 * p1;
        }
    }

    readonly property real _popVal: Math.max(0, popSpring.value)
    readonly property real _expVal: Math.max(0, expandSpring.value)
    // Keep the full expressive M3E silhouette through the cutout and first half of the sweep;
    // round smoothly into a circle only in the final stretch past the screen edges.
    readonly property real _morphProgress: Math.max(0, Math.min(1, (_expVal - 0.52) / 0.44))
    readonly property real _liveScale: _popVal * _cutoutScale + _expVal * (_maxScale - _cutoutScale)
    readonly property real _liveRot: -18 * (1 - Math.min(1.2, _popVal)) + 45 * Math.min(1, _expVal)

    readonly property string _svgPath: {
        if (!reveal.running)
            return "";
        const cubics = reveal._morph ? reveal._morph.asCubics(reveal._morphProgress) : Shapes.poly("circle").cubics;
        return Shapes.svg(cubics, reveal._baseSize, reveal._baseSize, 1);
    }

    // Offscreen mask: CurveRenderer Shape evaluated in a 256×256 coordinate box and scaled up
    // analytically by the GPU inside a layer active only while the reveal runs.
    Item {
        id: maskStage
        anchors.fill: parent
        visible: false
        layer.enabled: reveal.running
        layer.smooth: true
        layer.samples: 4

        Shape {
            id: maskShape
            width: reveal._baseSize
            height: reveal._baseSize
            x: reveal._center.x - width / 2
            y: reveal._center.y - height / 2
            scale: Math.max(0, reveal._liveScale)
            rotation: reveal._liveRot
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                strokeColor: "transparent"
                fillRule: ShapePath.WindingFill
                fillColor: "black"
                PathSvg {
                    path: reveal._svgPath
                }
            }
        }
    }

    Component {
        id: maskEffectComp
        MultiEffect {
            maskEnabled: true
            maskSource: maskStage
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
    }

    function _computeGeometry(s) {
        const w = Math.max(1, reveal.width), h = Math.max(1, reveal.height);
        // Keep the cutout comfortably on-screen if the origin was near/outside an edge
        const margin = Math.min(w, h) * 0.16;
        const cx = Math.max(margin, Math.min(w - margin, reveal.origin.x));
        const cy = Math.max(margin, Math.min(h - margin, reveal.origin.y));
        reveal._center = Qt.point(cx, cy);

        reveal._cutoutScale = (Math.min(w, h) * 0.54) / reveal._baseSize;

        const d0 = Math.hypot(cx, cy);
        const d1 = Math.hypot(w - cx, cy);
        const d2 = Math.hypot(cx, h - cy);
        const d3 = Math.hypot(w - cx, h - cy);
        const maxDist = Math.max(d0, d1, d2, d3, 1);
        const inset = Math.max(0.36, Shapes.info(s).inset * 0.5);
        reveal._maxScale = (maxDist / (reveal._baseSize * inset)) * 1.06;
    }

    function start() {
        const s = (reveal.shape && Shapes.hasPoly(reveal.shape)) ? reveal.shape : "cookie9";
        reveal._startShape = s;
        reveal._morph = s === "circle" ? null : Shapes.morph(s, "circle");
        reveal._computeGeometry(s);
        reveal._expanding = false;

        holdTimer.stop();
        popSpring.jump(0);
        expandSpring.jump(0);
        reveal.running = true;

        if (reveal.to) {
            reveal.to.opacity = 1;
            reveal.to.depthScale = 1.06;
            reveal.to.layer.enabled = true;
            reveal.to.layer.effect = maskEffectComp;
        }
        if (reveal.from && reveal.from.visible) {
            reveal.from.opacity = 1;
            reveal.from.depthScale = 1;
        }

        popSpring.target = 1;
        holdTimer.restart();
    }

    function complete() {
        if (!reveal.running)
            return;
        reveal.running = false;
        reveal._expanding = false;
        holdTimer.stop();
        popSpring.jump(1);
        expandSpring.jump(1);
        if (reveal.to) {
            reveal.to.layer.enabled = false;
            reveal.to.layer.effect = null;
            reveal.to.depthScale = 1;
            reveal.to.opacity = 1;
        }
        if (reveal.from) {
            reveal.from.opacity = 1;
            reveal.from.depthScale = 1;
        }
        reveal.finished();
    }
}
