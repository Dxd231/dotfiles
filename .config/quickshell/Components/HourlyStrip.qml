pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components

// A connected row of small pills, one per hour (or per day): a label on top, the condition's icon, the value and
// an optional second line (rain %, or the low). The row is split evenly, 2 px apart, round at both ends with
// small inner corners; the `selected` one (now, today) is fully round in the accent colour. `items` is
// [{ label, icon, value, sub }]; the delegates are kept while the items change, so an hour rolling off the left
// only cross-fades each cell (SwapText) instead of rebuilding the row.
Item {
    id: root

    property var items: []
    property int selected: -1
    property color container: Colors.surface_container_highest
    property color content: Colors.on_surface_variant
    property color selectedContainer: Colors.primary
    property color selectedContent: Colors.on_primary
    property real gap: 2
    property real iconSize: 18

    implicitHeight: 76
    readonly property int count: items.length
    // the second line is kept in every cell while any cell has one, so the columns line up
    readonly property bool hasSub: items.some(i => i.sub && i.sub !== "")
    readonly property real cell: count > 0 ? (width - gap * (count - 1)) / count : 0

    Repeater {
        model: root.count
        delegate: Rectangle {
            id: seg
            required property int index
            readonly property var item: root.items[index] || ({})
            readonly property bool current: index === root.selected
            readonly property real outer: height / 2
            readonly property real inner: current ? height / 2 : Motion.shapeSmall

            x: index * (root.cell + root.gap)
            width: root.cell
            height: root.height
            color: current ? root.selectedContainer : root.container
            Behavior on color { ColorFade {} }
            topLeftRadius: index === 0 || current ? outer : inner
            bottomLeftRadius: index === 0 || current ? outer : inner
            topRightRadius: index === root.count - 1 || current ? outer : inner
            bottomRightRadius: index === root.count - 1 || current ? outer : inner
            Behavior on topLeftRadius { Spring { speed: "fast" } }
            Behavior on bottomLeftRadius { Spring { speed: "fast" } }
            Behavior on topRightRadius { Spring { speed: "fast" } }
            Behavior on bottomRightRadius { Spring { speed: "fast" } }
            clip: true

            Column {
                anchors.centerIn: parent
                spacing: 2

                SwapText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    role: "labelSmall"
                    emphasized: seg.current
                    color: seg.current ? root.selectedContent : root.content
                    value: seg.item.label || ""
                }
                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    size: root.iconSize
                    name: seg.item.icon || "cloud"
                    color: seg.current ? root.selectedContent : root.content
                }
                SwapText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    role: "labelMedium"
                    emphasized: true
                    color: seg.current ? root.selectedContent : root.content
                    value: seg.item.value || ""
                }
                SwapText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    role: "labelSmall"
                    visible: root.hasSub
                    color: Qt.alpha(seg.current ? root.selectedContent : root.content, 0.8)
                    value: seg.item.sub || ""
                }
            }
        }
    }
}
