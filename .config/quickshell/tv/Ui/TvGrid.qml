import QtQuick
import qs
import qs.Components
import qs.Services

// A vertical grid of TV cards, `cols` across, that scrolls to keep the focused line `keepLine` lines from its top
// (it holds still while the pointer drives, TvState.pointerMode). Focus is the cards' own (1.1, level 3, 16 → 28,
// the rest at 85 %). It is also a navigator (see TvState.nav): move(dir) walks the cells, stops at the line ends
// and the last line, and returns false from the first line upward; `item`, `atStart`, toStart().
// restart() plays the entrance: the cells fill in on a diagonal from the top left, one spring for the whole grid.
// Keyed (items need a `key`), so a refresh rebinds cards instead of rebuilding the grid.
Item {
    id: grid

    property var items: []
    property string shape: "wide"
    property int cols: 4
    // the focused cell (-1 = none: the keys are somewhere else on the page, e.g. a search field)
    property int index: 0
    // the grid has the keys: the focused cell shows its focus
    property bool keys: false
    property bool pressed: false
    property int keepLine: 1
    // room left of the first column: a focused card grows 1.1 from its centre
    property real padX: TvMetrics.safeX + 8
    property real padTop: 24
    // once it scrolls, the line above the focused one sits this far from the top (a page header above the first
    // line, inside padTop, scrolls away with it: scrollY)
    property real padTopScrolled: padTop
    // room under each card: the focused card's caption (a tile's caption is always there)
    property real captionH: shape === "tile" ? TvMetrics.tileCaptionH : TvMetrics.captionH
    signal hoveredIndex(int i)
    signal clickedIndex(int i)

    readonly property var _m: TvMetrics.card(shape)
    readonly property real pitchX: _m.w + TvMetrics.cardGap + 8
    readonly property real pitchY: _m.h + captionH + TvMetrics.cardGap
    readonly property int count: items.length

    // ---- navigator ----
    readonly property var item: index >= 0 ? items[index] || null : null
    readonly property bool atStart: index <= 0
    function toStart() { index = Math.min(0, count - 1); }
    function move(dir) {
        if (count === 0)
            return false;
        const i = Math.max(0, index), c = i % cols;
        if (dir === "left") {
            index = c > 0 ? i - 1 : i;
        } else if (dir === "right") {
            index = c < cols - 1 && i + 1 < count ? i + 1 : i;
        } else if (dir === "down") {
            // the line below, or its last cell when that line is short
            if (Math.floor(i / cols) < Math.floor((count - 1) / cols))
                index = Math.min(count - 1, i + cols);
        } else {
            if (i - cols < 0)
                return false;
            index = i - cols;
        }
        return true;
    }

    // ---- entrance ----
    SpringValue {
        id: rise
        value: 1
        stiffness: 220
        ratio: 1
        epsilon: 0.002
    }
    function restart() {
        rise.jump(0);
        rise.target = 1;
    }

    // ---- scroll ----
    readonly property int _line: Math.floor(Math.max(0, index) / cols)
    readonly property real _want: _line <= keepLine ? 0 : padTop - padTopScrolled + (_line - keepLine) * pitchY
    property real _held: 0
    Connections {
        target: TvState
        function onPointerModeChanged() { if (TvState.pointerMode) grid._held = grid._want; }
    }
    function resetScroll() {
        _held = 0;
        // jump() writes target, which drops its binding: bind it again or the grid never scrolls after this
        scroll.jump(0);
        scroll.target = Qt.binding(() => TvState.pointerMode ? grid._held : grid._want);
    }
    SpringValue {
        id: scroll
        target: TvState.pointerMode ? grid._held : grid._want
        stiffness: 380
        ratio: 0.85
        epsilon: 0.3
    }
    readonly property int _firstLine: Math.floor(Math.max(0, scroll.value - padTop + padTopScrolled) / pitchY)
    readonly property real scrollY: scroll.value

    clip: true

    Item {
        y: grid.padTop - scroll.value
        Repeater {
            model: KeyedModel {
                id: cells
                values: grid.items
            }
            Item {
                id: cell
                required property string key
                required property int index
                readonly property var modelData: cells.byKey[key] || ({})
                readonly property bool _focus: grid.keys && grid.index === index
                readonly property int _line: Math.floor(index / grid.cols)
                // the diagonal it fills in on (0 = top left of what's on screen, 1 = the far corner)
                readonly property real _d: Math.max(0, Math.min(1, (_line - grid._firstLine + index % grid.cols) / (grid.cols + 2)))
                readonly property real _in: Math.max(0, Math.min(1, rise.value * 1.6 - 0.6 * _d))
                x: grid.padX + (index % grid.cols) * grid.pitchX
                y: _line * grid.pitchY
                width: grid._m.w
                height: grid._m.h
                z: _focus ? 2 : 0
                opacity: _in
                transform: Translate { y: 32 * (1 - cell._in) }

                TvCard {
                    item: cell.modelData
                    shape: grid.shape
                    focused: cell._focus
                    pressed: cell._focus && grid.pressed
                    dimmed: grid.keys && grid.index >= 0 && !cell._focus
                    onHovered: grid.hoveredIndex(cell.index)
                    onClicked: grid.clickedIndex(cell.index)
                }
            }
        }
    }
}
