import QtQuick
import qs
import qs.Components

// A folder seen from outside (FilePreview's `dirView` in the preview pane, Quick Look, Get Info and the
// gallery hero): its first items as small thumbnail tiles with their names, every tile one shape, rising in
// one after another. When the folder holds more than the helper sent, the last cell says how many more.
// Rows that don't fit scroll.
Item {
    id: peek

    // the helper's peek `items` (full entries) and the folder's item count
    property var items: []
    property int count: 0
    property real minCell: 88
    readonly property real gap: 8

    readonly property int cols: Math.max(2, Math.min(6, Math.floor((width + gap) / (minCell + gap))))
    readonly property real cellW: Math.max(1, (width - (cols - 1) * gap) / cols)
    readonly property real cellH: cellW + 24
    // the last cell turns into "+N" when there is more than was sent
    readonly property bool _more: count > items.length && items.length > 0
    readonly property int _cells: items.length
    readonly property int rows: Math.ceil(_cells / cols)
    implicitHeight: rows > 0 ? rows * cellH + (rows - 1) * gap : 0

    Flickable {
        id: flick
        anchors.fill: parent
        contentHeight: peek.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: contentHeight > height

        Repeater {
            model: peek.items
            delegate: Item {
                id: cell
                required property var modelData
                required property int index
                readonly property bool moreCell: peek._more && index === peek._cells - 1
                x: (index % peek.cols) * (peek.cellW + peek.gap)
                y: Math.floor(index / peek.cols) * (peek.cellH + peek.gap)
                width: peek.cellW
                height: peek.cellH

                Appear {
                    delay: Math.min(cell.index, 11) * 25
                    frameSpring: true
                }

                Thumb {
                    visible: !cell.moreCell
                    width: parent.width
                    height: width
                    entry: cell.modelData
                    radius: Motion.shapeMedium
                    glyphSize: Math.round(width * 0.36)
                    opacity: cell.modelData.hidden ? 0.55 : 1
                }
                Rectangle {
                    visible: cell.moreCell
                    width: parent.width
                    height: width
                    radius: Motion.shapeMedium
                    color: Colors.surface_container_highest
                    StyledText {
                        anchors.centerIn: parent
                        role: "titleMedium"
                        preset: "clock"
                        emphasized: true
                        color: Colors.on_surface_variant
                        text: "+" + (peek.count - peek._cells + 1)
                    }
                }
                StyledText {
                    y: parent.width + 6
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    role: "labelMedium"
                    elide: Text.ElideMiddle
                    color: Colors.on_surface_variant
                    text: cell.moreCell ? "more" : cell.modelData.name
                }
            }
        }
    }
}
