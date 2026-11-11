import QtQuick
import Quickshell
import qs
import qs.Components
import qs.Services

// A file's tags as Finder shows them: up to three small dots overlapping, in the tag list's order; each is
// cut out of what is behind it by a ring of `gap` colour so they read as separate. A tag without a colour
// is a ring. New dots pop in on a fast spring and the row's width springs.
Item {
    id: dots

    property var tags: []
    property real size: 10
    // the colour behind the dots (the tile's fill), for the cut between them
    property color gap: Colors.surface
    property color ringColor: Colors.on_surface_variant
    readonly property var shown: Tags.sortTags(tags).slice(0, 3)
    readonly property real step: size * 0.62

    implicitWidth: shown.length ? size + step * (shown.length - 1) : 0
    implicitHeight: size
    width: ws.value
    height: implicitHeight
    SpringValue {
        id: ws
        target: dots.implicitWidth
        stiffness: 800
        ratio: 0.8
        epsilon: 0.05
    }

    Repeater {
        model: ScriptModel { values: dots.shown }
        delegate: Item {
            id: dot
            required property string modelData
            required property int index
            readonly property color tint: Tags.colorOf(modelData)
            readonly property bool ring: tint.a === 0
            width: dots.size
            height: dots.size
            // the first tag is drawn on top, the way Finder stacks them
            z: 3 - index
            x: xs.value
            SpringValue {
                id: xs
                target: dot.index * dots.step
                stiffness: 800
                ratio: 0.8
                instant: true
                Component.onCompleted: instant = false
            }
            scale: pop.value
            property bool _born: false
            Component.onCompleted: Qt.callLater(() => dot._born = true)
            SpringValue {
                id: pop
                target: dot._born ? 1 : 0
                stiffness: 800
                ratio: 0.6
                epsilon: 0.002
            }
            // the cut
            Rectangle {
                anchors.centerIn: parent
                width: parent.width + 3
                height: width
                radius: width / 2
                color: dots.gap
                visible: dot.index > 0 || dots.shown.length > 1
            }
            Rectangle {
                anchors.fill: parent
                radius: width / 2
                color: dot.ring ? "transparent" : dot.tint
                border.width: dot.ring ? 1.5 : 0
                border.color: dots.ringColor
                Behavior on color { ColorFade {} }
            }
        }
    }
}
