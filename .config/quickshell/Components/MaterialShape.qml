import QtQuick
import QtQuick.Shapes
import qs

// One real M3 Expressive shape (Shapes.poly, from the androidx port). Changing `shape` morphs there the
// Android way: corners travel to matching corners, on Compose's loading-indicator spring (damping 0.6,
// stiffness 200). A change mid-morph re-targets from the outline on screen. `manual` hands the morph to
// the caller instead: set `fromShape`, `shape` and `progress` (0..1, overshoot extrapolates like Compose).
Item {
    id: root

    property string shape: "circle"
    property color color: Colors.primary
    // degrees, on top of whatever rotation the caller gives the item
    property real spin: 0
    // the unit square's side as a share of the smaller side of the box; a spinning shape takes
    // Shapes.spinFit([...]) so its corners never leave the box
    property real fit: 1
    property bool manual: false
    property string fromShape: shape
    property real progress: 1
    property real stiffness: 200
    property real ratio: 0.6
    property int rendererType: Shape.CurveRenderer
    readonly property bool morphing: spring.moving

    property var _morph: null
    property string _shown: shape
    property bool _ready: false

    Component.onCompleted: {
        _shown = shape;
        _ready = true;
    }

    onShapeChanged: {
        if (!_ready || manual)
            return;
        if (_morph && spring.moving)
            _morph = Shapes.morphFromCubics(_morph.asCubics(spring.value), shape);
        else if (_shown !== shape)
            _morph = Shapes.morph(_shown, shape);
        else
            return;
        spring.jump(0);
        spring.target = 1;
    }

    SpringValue {
        id: spring
        stiffness: root.stiffness
        ratio: root.ratio
        epsilon: 0.002
        onMovingChanged: {
            if (!moving && root._morph && value === 1) {
                root._shown = root.shape;
                root._morph = null;
            }
        }
    }

    readonly property var _cubics: {
        // a hidden shape keeps no outline, unless it is a layer (a mask source is hidden but drawn)
        if ((!visible && !layer.enabled) || width <= 0 || height <= 0)
            return [];
        if (manual)
            return fromShape === shape ? Shapes.poly(shape).cubics : Shapes.morph(fromShape, shape).asCubics(progress);
        if (_morph)
            return _morph.asCubics(spring.value);
        return Shapes.poly(_shown).cubics;
    }

    Behavior on color { ColorFade {} }

    implicitWidth: 96
    implicitHeight: 96

    Shape {
        anchors.fill: parent
        rotation: root.spin
        preferredRendererType: root.rendererType

        ShapePath {
            strokeWidth: -1
            strokeColor: "transparent"
            fillColor: root.color
            fillRule: ShapePath.WindingFill
            PathSvg {
                path: Shapes.svg(root._cubics, root.width, root.height, root.fit)
            }
        }
    }
}
