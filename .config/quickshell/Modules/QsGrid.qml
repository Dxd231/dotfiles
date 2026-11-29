import QtQuick
import qs

// Quick-settings tile grid: `columns` columns, `gap` both ways, rows `rowHeight` high. Large tiles span 2
// columns, small (iconOnly) tiles 1, packed row-major in declaration order; a tile that does not fit starts
// the next row. Each tile gets its row neighbours for the container bounce.
Item {
    id: grid

    property int columns: 4
    property int gap: 8
    property int rowHeight: 52
    readonly property real cell: (width - gap * (columns - 1)) / columns
    property int rows: 0

    implicitHeight: rows > 0 ? rows * rowHeight + (rows - 1) * gap : 0

    function relayout(): void {
        const tiles = [];
        for (let i = 0; i < children.length; i++) {
            const c = children[i];
            if (c.qsTile === true && c.visible)
                tiles.push(c);
        }
        let col = 0;
        let row = 0;
        let prev = null;
        for (const t of tiles) {
            const span = t.iconOnly ? 1 : 2;
            if (col + span > columns) {
                row++;
                col = 0;
                prev = null;
            }
            t.x = col * (cell + gap);
            t.y = row * (rowHeight + gap);
            t.width = span * cell + (span - 1) * gap;
            t.height = rowHeight;
            t.prevTile = prev;
            t.nextTile = null;
            if (prev)
                prev.nextTile = t;
            t.bounceEnd = col + span < columns;
            prev = t;
            col += span;
        }
        rows = tiles.length > 0 ? row + 1 : 0;
    }

    onWidthChanged: Qt.callLater(relayout)
    onChildrenChanged: Qt.callLater(relayout)
    Component.onCompleted: relayout()
}
