import QtQuick
import qs
import qs.Components
import qs.Services

// The weather as an M3 Expressive shape with the condition's Material Symbol inside (clear = sunny, night =
// circle, partly cloudy = cookie9, overcast = clover8, fog = pill, rain = cookie4, snow = flower, storm = boom;
// the table is Weather.condition). The shape morphs and the icon pops only when the condition changes, so nothing
// runs between changes. Give it the WMO `code` and `isDay`; `size` sets both sides.
Item {
    id: root

    property int code: -1
    property bool isDay: true
    property real size: 64
    property color color: Colors.primary
    property color iconColor: Colors.on_primary

    readonly property var cond: Weather.condition(code, isDay)
    readonly property string label: cond.label

    implicitWidth: size
    implicitHeight: size

    // the shape on show and the one it is leaving; `morph` runs 0 -> 1 between them
    property string shape: cond.shape
    property string fromShape: cond.shape
    onCondChanged: {
        if (cond.shape === shape)
            return;
        fromShape = shape;
        shape = cond.shape;
        morph.jump(0);
        morph.target = 1;
    }
    SpringValue {
        id: morph
        target: 1
        stiffness: 380
        ratio: 0.8
        epsilon: 0.002
    }
    // the glyph fits inside the shape's valleys, so it shrinks a little for the lobed ones
    SpringValue {
        id: glyphSize
        target: Math.min(root.size * 0.5, Shapes.glyphMax(root.shape, root.size))
        stiffness: 380
        ratio: 0.8
    }

    MorphShape {
        anchors.fill: parent
        fromShape: root.fromShape
        shape: root.shape
        morph: morph.value
        color: root.color
    }
    Icon {
        anchors.centerIn: parent
        name: root.cond.icon
        size: glyphSize.value
        color: root.iconColor
    }
}
