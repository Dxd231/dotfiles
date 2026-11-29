pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components

// A connected row of small pills, one per hour (or per day): a label on top, the condition's icon, the value and
// an optional second line (rain %, or the low). The row is split evenly, 2 px apart, round at both ends with
// small inner corners; the `selected` one (now, today) is fully round in the accent colour. `items` is
// [{ label, icon, value, sub }]; the delegates are kept while the items change, so an hour rolling off the left
// only cross-fades each cell (SwapText) instead of rebuilding the row. An item's optional `tint` colours its icon
// (the weather's own colour); the selected cell keeps its on-accent colour.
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
    property real outerRadius: height / 2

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
            readonly property real outer: root.outerRadius
            readonly property real inner: current ? root.outerRadius : Motion.shapeSmall

            SpringValue { id: tlSpring; target: seg.index === 0 || seg.current ? seg.outer : seg.inner; stiffness: 800; ratio: 0.6 }
            SpringValue { id: blSpring; target: seg.index === 0 || seg.current ? seg.outer : seg.inner; stiffness: 800; ratio: 0.6 }
            SpringValue { id: trSpring; target: seg.index === root.count - 1 || seg.current ? seg.outer : seg.inner; stiffness: 800; ratio: 0.6 }
            SpringValue { id: brSpring; target: seg.index === root.count - 1 || seg.current ? seg.outer : seg.inner; stiffness: 800; ratio: 0.6 }

            x: index * (root.cell + root.gap)
            width: root.cell
            height: root.height
            color: current ? root.selectedContainer : root.container
            Behavior on color { ColorFade {} }
            topLeftRadius: tlSpring.value
            bottomLeftRadius: blSpring.value
            topRightRadius: trSpring.value
            bottomRightRadius: brSpring.value
            clip: true

            Column {
                anchors.centerIn: parent
                spacing: 2

                SwapText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    role: "labelSmall"
                    emphasized: seg.current
                    preset: "clock"
                    color: seg.current ? root.selectedContent : root.content
                    value: seg.item.label || ""
                }
                WeatherIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: !!seg.item.svg
                    size: root.iconSize
                    name: seg.item.svg || "cloudy"
                }
                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: !seg.item.svg
                    size: root.iconSize
                    name: seg.item.icon || "cloud"
                    color: seg.current ? root.selectedContent : seg.item.tint || root.content
                }
                SwapText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    role: "labelMedium"
                    emphasized: true
                    preset: "badge"
                    color: seg.current ? root.selectedContent : root.content
                    value: seg.item.value || ""
                }
                SwapText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    role: "labelSmall"
                    visible: root.hasSub
                    color: Qt.alpha(seg.current ? root.selectedContent : root.content, 0.8)
                    // a space, not "": an empty line has no height, and the cell's column would sit lower
                    value: seg.item.sub || " "
                }
            }
        }
    }
}
