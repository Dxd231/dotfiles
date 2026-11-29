import QtQuick
import QtQuick.Effects
import qs

// A still M3 Expressive shape with an icon on the shape's own visual middle (its area centroid, Shapes.info), for the
// lopsided shapes whose middle isn't the box's: fan, heart, ghostish. Changing `shape` morphs there (MaterialShape)
// and the icon glides to the new middle. `turn` faces the shape another way in quarter turns (degrees: the fan's
// square corner is bottom-left at 0, -90 puts it bottom-right). Children are cropped to the shape (a picture
// showing through), so an Appear goes on a wrapper, not inside. Lopsided shapes never spin; see the rules in Shapes.qml.
Item {
    id: root

    property string shape: "circle"
    property real turn: 0
    property color color: Colors.secondary_container
    property string icon: ""
    property real iconSize: 24
    property color iconColor: Colors.on_secondary_container
    property bool iconFilled: true
    // false shrinks the icon away (a shape that says it alone, like the liked heart)
    property bool iconShown: true
    // the shape's own spring (MaterialShape): Compose's loading-indicator spring by default
    property real stiffness: 200
    property real ratio: 0.6
    default property alias content: holder.data
    // hidden badges (a dock cell that is not the stack) keep no mask layer
    readonly property bool _cropping: visible && holder.children.length > 0

    implicitWidth: 96
    implicitHeight: 96

    // the centroid of `shape` in this box, turned with it
    readonly property point middle: {
        const i = Shapes.info(shape), s = Math.min(width, height);
        const a = turn * Math.PI / 180, c = Math.cos(a), n = Math.sin(a);
        return Qt.point(width / 2 + (i.cx * c - i.cy * n) * s, height / 2 + (i.cx * n + i.cy * c) * s);
    }

    MaterialShape {
        id: fill
        anchors.fill: parent
        shape: root.shape
        spin: root.turn
        color: root.color
        stiffness: root.stiffness
        ratio: root.ratio
    }

    // the same outline as a mask for the children
    MaterialShape {
        id: mask
        anchors.fill: parent
        visible: false
        layer.enabled: root._cropping
        layer.smooth: true
        shape: root.shape
        spin: root.turn
        color: "white"
        stiffness: root.stiffness
        ratio: root.ratio
    }
    Item {
        id: holder
        anchors.fill: parent
        visible: root._cropping
        layer.enabled: root._cropping
        layer.smooth: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: mask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
    }

    Icon {
        visible: root.icon !== ""
        x: root.middle.x - size / 2
        y: root.middle.y - size / 2
        size: root.iconSize
        name: root.icon
        filled: root.iconFilled
        color: root.iconColor
        scale: root.iconShown ? 1 : 0.4
        opacity: root.iconShown ? 1 : 0
        Behavior on scale { Spring { speed: "fast" } }
        Behavior on opacity { Fade {} }
        Behavior on x { Spring { speed: "fast" } }
        Behavior on y { Spring { speed: "fast" } }
    }
}
