import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import qs

// An image cropped to a named shape (Shapes.qml), with a shape skeleton while it loads: a
// surface_container_high shape with a slow highlight sweep. When the picture arrives it fades in and the
// outline springs from cookie4 to `shape` (the real Android morph). The outline is stretched to the item's
// own size, so a tall cover gets a stretched calm shape; keep masks to calm / festive shapes, and they never
// spin (see Shapes.qml).
Item {
    id: root

    property url source
    property var shape: "cookie4"
    // set while the pointer is over the card etc.: morphs to `activeShape`
    property var activeShape: shape
    property bool active: false
    property int sourceWidth: 0
    property int fillMode: Image.PreserveAspectCrop
    property color placeholder: Colors.surface_container_high
    property color scrimColor: "transparent"
    property real scrimOpacity: 0
    readonly property bool loaded: img.status === Image.Ready
    readonly property int status: img.status

    property var _from: "cookie4"
    property var _to: "cookie4"
    readonly property real _morph: morphSpring.value
    readonly property var _want: !loaded ? "cookie4" : active ? activeShape : shape
    on_WantChanged: {
        _from = _to;
        _to = _want;
        morphSpring.jump(0);
        morphSpring.target = 1;
    }
    Component.onCompleted: {
        _to = _want;
        _from = _to;
    }
    SpringValue {
        id: morphSpring
        target: 1
        stiffness: Motion.landingStiffness
        ratio: Motion.landingRatio
        epsilon: 0.001
    }

    // the outline as a mask (supersampled + 4x MSAA + mipmap so curved/rotating silhouettes stay razor-smooth)
    Item {
        id: maskItem
        anchors.fill: parent
        visible: false
        layer.enabled: true
        layer.smooth: true
        layer.mipmap: true
        layer.samples: 4
        layer.textureSize: width > 0 && height > 0
            ? Qt.size(Math.min(1024, Math.ceil(width * 2)), Math.min(1024, Math.ceil(height * 2)))
            : Qt.size(0, 0)
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                strokeColor: "transparent"
                fillRule: ShapePath.WindingFill
                fillColor: "black"
                PathSvg { path: root._path }
            }
        }
    }

    Item {
        anchors.fill: parent
        opacity: root.loaded ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Motion.expressiveDefaultEffectsDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveDefaultEffects } }
        layer.enabled: true
        layer.smooth: true
        layer.mipmap: true
        layer.textureSize: width > 0 && height > 0
            ? Qt.size(Math.min(1024, Math.ceil(width * 2)), Math.min(1024, Math.ceil(height * 2)))
            : Qt.size(0, 0)
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: maskItem
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
        Image {
            id: img
            anchors.fill: parent
            source: root.source
            fillMode: root.fillMode
            asynchronous: true
            smooth: true
            mipmap: true
            sourceSize.width: root.sourceWidth > 0 ? root.sourceWidth : 0
        }
        Rectangle {
            anchors.fill: parent
            color: root.scrimColor
            opacity: root.scrimOpacity
            visible: opacity > 0.005
            Behavior on opacity { Fade {} }
        }
    }

    readonly property string _a: Shapes.forSize(root._from, Math.min(width, height))
    readonly property string _b: Shapes.forSize(root._to, Math.min(width, height))
    readonly property var _m: _a === _b ? null : Shapes.morph(_a, _b)
    readonly property string _path: {
        if (width <= 0 || height <= 0)
            return "";
        return Shapes.svgStretch(_m === null ? Shapes.poly(_b).cubics : _m.asCubics(_morph), width, height);
    }

    // skeleton
    Shape {
        anchors.fill: parent
        opacity: img.status === Image.Loading ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: Motion.expressiveDefaultEffectsDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveDefaultEffects } }
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            strokeColor: "transparent"
            fillRule: ShapePath.WindingFill
            fillColor: root.placeholder
            PathSvg { path: root._path }
        }
        ShapePath {
            id: pulse
            property real alpha: 0.03
            strokeWidth: -1
            strokeColor: "transparent"
            fillRule: ShapePath.WindingFill
            fillColor: Qt.alpha(Colors.on_surface, pulse.alpha)
            PathSvg { path: root._path }
        }
        SequentialAnimation {
            // only while the skeleton shows (Loading): a failed or empty picture left it running forever, and any
            // running animation keeps its whole window rendering every frame
            running: img.status === Image.Loading && root.visible && root.width > 0
            loops: Animation.Infinite
            NumberAnimation { target: pulse; property: "alpha"; to: 0.09; duration: 750; easing.type: Easing.InOutSine }
            NumberAnimation { target: pulse; property: "alpha"; to: 0.02; duration: 750; easing.type: Easing.InOutSine }
        }
    }
}
