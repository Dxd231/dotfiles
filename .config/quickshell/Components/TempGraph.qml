pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs
import qs.Components

// Daily highs and lows as two rounded lines over a filled band between them (oldest day first), with a dot pair
// on `nowIndex` (today) and the hottest and coldest values written beside their points. `points` is
// [{ max, min, label }]; the labels (a weekday letter) run along the bottom. The paths are computed once per data
// or size change: nothing here runs between changes.
Item {
    id: root

    property var points: []
    property int nowIndex: -1
    property color maxColor: Colors.primary
    property color minColor: Colors.tertiary
    property color bandColor: Qt.alpha(Colors.primary, 0.14)
    property color labelColor: Colors.on_surface_variant
    property real thickness: 3

    readonly property int count: points.length
    readonly property bool hasLabels: points.some(p => p.label && p.label !== "")
    // room for the value labels above and below, and the day letters at the bottom
    readonly property real padTop: 18
    readonly property real padBottom: 18 + (hasLabels ? 18 : 0)
    readonly property real padX: 14

    readonly property var _range: {
        let lo = 1e9, hi = -1e9;
        for (const p of points) {
            if (p.min !== null && p.min !== undefined)
                lo = Math.min(lo, p.min);
            if (p.max !== null && p.max !== undefined)
                hi = Math.max(hi, p.max);
        }
        if (lo > hi)
            return { lo: 0, hi: 1 };
        return hi - lo < 4 ? { lo: lo - 2, hi: hi + 2 } : { lo: lo, hi: hi };
    }
    function xAt(i) {
        return count > 1 ? padX + i / (count - 1) * (width - 2 * padX) : width / 2;
    }
    function yAt(v) {
        const span = height - padTop - padBottom;
        return padTop + (1 - (v - _range.lo) / (_range.hi - _range.lo)) * span;
    }
    readonly property var _hi: points.map((p, i) => Qt.point(xAt(i), yAt(p.max)))
    readonly property var _lo: points.map((p, i) => Qt.point(xAt(i), yAt(p.min)))
    // the band runs along the highs and back along the lows
    readonly property var _band: _hi.concat(_lo.slice().reverse())
    readonly property int _hottest: {
        let k = -1;
        points.forEach((p, i) => { if (k < 0 || p.max > points[k].max) k = i; });
        return k;
    }
    readonly property int _coldest: {
        let k = -1;
        points.forEach((p, i) => { if (k < 0 || p.min < points[k].min) k = i; });
        return k;
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            strokeColor: "transparent"
            fillColor: root.bandColor
            PathPolyline { path: root.count > 1 ? root._band : [] }
        }
        ShapePath {
            strokeColor: root.minColor
            Behavior on strokeColor { ColorFade {} }
            strokeWidth: root.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathPolyline { path: root.count > 1 ? root._lo : [] }
        }
        ShapePath {
            strokeColor: root.maxColor
            Behavior on strokeColor { ColorFade {} }
            strokeWidth: root.thickness
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathPolyline { path: root.count > 1 ? root._hi : [] }
        }
    }

    // today: a faint upright through both lines and a dot on each
    Rectangle {
        visible: root.nowIndex >= 0 && root.nowIndex < root.count
        x: root.xAt(root.nowIndex) - width / 2
        y: root.padTop - 6
        width: 2
        height: root.height - root.padTop - root.padBottom + 12
        radius: Motion.shapeFull
        color: Qt.alpha(root.labelColor, 0.3)
    }
    Rectangle {
        visible: root.nowIndex >= 0 && root.nowIndex < root.count
        x: root.xAt(root.nowIndex) - width / 2
        y: visible ? root._hi[root.nowIndex].y - height / 2 : 0
        width: 10
        height: 10
        radius: Motion.shapeFull
        color: root.maxColor
    }
    Rectangle {
        visible: root.nowIndex >= 0 && root.nowIndex < root.count
        x: root.xAt(root.nowIndex) - width / 2
        y: visible ? root._lo[root.nowIndex].y - height / 2 : 0
        width: 10
        height: 10
        radius: Motion.shapeFull
        color: root.minColor
    }

    // the extremes, written just off their points
    StyledText {
        visible: root._hottest >= 0
        role: "labelSmall"
        emphasized: true
        color: root.maxColor
        text: visible ? Math.round(root.points[root._hottest].max) + "°" : ""
        x: Math.max(0, Math.min(root.width - width, root.xAt(root._hottest) - width / 2))
        y: visible ? root._hi[root._hottest].y - height - 6 : 0
    }
    StyledText {
        visible: root._coldest >= 0
        role: "labelSmall"
        emphasized: true
        color: root.minColor
        text: visible ? Math.round(root.points[root._coldest].min) + "°" : ""
        x: Math.max(0, Math.min(root.width - width, root.xAt(root._coldest) - width / 2))
        y: visible ? root._lo[root._coldest].y + 6 : 0
    }

    // day letters along the bottom
    Repeater {
        model: root.hasLabels ? root.count : 0
        delegate: StyledText {
            required property int index
            readonly property var point: root.points[index] || ({})
            role: "labelSmall"
            emphasized: index === root.nowIndex
            color: index === root.nowIndex ? Colors.on_surface : root.labelColor
            text: point.label || ""
            x: root.xAt(index) - width / 2
            y: root.height - height
        }
    }
}
