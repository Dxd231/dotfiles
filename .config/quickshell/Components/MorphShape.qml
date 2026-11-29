import QtQuick
import QtQuick.Shapes
import qs

// A filled M3 Expressive shape that morphs between two of the real shapes (Shapes.poly) the Android way:
// corners travel to matching corners. Set `fromShape` and `shape`, then animate `morph` 0 -> 1 (overshoot
// past 1 extrapolates, like Compose). Drawn at Shapes.spinFit, so turning it never leaves the box.
// MaterialShape is the self-driving twin (it springs on its own); this one is driven by the caller.
Item {
    id: root

    // a name from Shapes (numbers from before the names still resolve)
    property var shape: "cookie4"
    property var fromShape: "cookie4"
    // optional second "from" shape blended in by fromMix (0..1), for re-targeting mid-morph without a jump;
    // the start outline is rebuilt only when these change, not per frame
    property var fromShape2: null
    property real fromMix: 0
    property real morph: 1
    property real spin: 0
    property color color: Colors.primary
    // draw thin shapes even when small (see the rule in Shapes)
    property bool allowThin: false
    // CurveRenderer leaves uneven edge pixels on small shapes on the NVIDIA card; small badges draw with the
    // geometry renderer inside a 4x MSAA layer instead (the same fix as Icon.qml)
    property int rendererType: Shape.CurveRenderer

    Behavior on color { ColorFade {} }

    implicitWidth: 180
    implicitHeight: 180

    readonly property real _size: Math.min(width, height)
    readonly property string _a: Shapes.forSize(fromShape, _size, allowThin)
    readonly property string _b: Shapes.forSize(shape, _size, allowThin)
    readonly property string _a2: fromShape2 === null ? "" : Shapes.forSize(fromShape2, _size, allowThin)

    // the Morph from the start outline to `shape`, or null when there is nothing to morph
    readonly property var _morph: {
        if (_a2 !== "" && fromMix > 0)
            return Shapes.morphFromCubics(Shapes.morph(_a, _a2).asCubics(fromMix), _b);
        return _a === _b ? null : Shapes.morph(_a, _b);
    }
    readonly property real _fitFrom: _a2 !== "" ? (1 - fromMix) * Shapes.spinFit([_a]) + fromMix * Shapes.spinFit([_a2]) : Shapes.spinFit([_a])
    readonly property real _fitTo: Shapes.spinFit([_b])

    readonly property string _path: {
        // a hidden shape keeps no outline: the heatmaps alone hold hundreds of hidden ones
        if (!visible || width <= 0 || height <= 0)
            return "";
        const m = morph;
        const t = Math.max(0, Math.min(1, m));
        const fit = (1 - t) * _fitFrom + t * _fitTo;
        const cubics = _morph === null ? Shapes.poly(_b).cubics : _morph.asCubics(m);
        return Shapes.svg(cubics, width, height, fit);
    }

    Shape {
        anchors.fill: parent
        // a quarter turn per morph on top of the slow drift
        rotation: root.spin + root.morph * 90
        preferredRendererType: root.rendererType

        ShapePath {
            strokeWidth: -1
            strokeColor: "transparent"
            fillColor: root.color
            fillRule: ShapePath.WindingFill
            PathSvg { path: root._path }
        }
    }
}
