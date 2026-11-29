import QtQuick
import qs
import qs.Components
import qs.Services

// The shared section layout (every tab without a page of its own): the hero over a stack of rows. The stack's y
// springs so the focused row's label lands on TvMetrics.pinY; rows above it fade out, rows below sit at 0.6. Under
// the pointer the layout holds still (see viewRow). An empty section shows a calm shape and one sentence where the
// hero would be. TvSection hosts it and does the tab-change cross-fade.
Item {
    id: pg

    // the page contract (TvSection sets these; a page of its own keeps the same names)
    property string section: ""
    property var heroItem: null
    property bool enter: true
    // the rows took over the screen: the backdrop steps back
    readonly property bool backdropCompact: viewCompact
    readonly property var rows: TvData.rows(section)

    // the layout follows the focus while keys drive; under the pointer it holds (TvState.pointerMode), except
    // on a tab change
    property int viewRow: 0
    property bool viewCompact: false
    function _follow(force) {
        if (!force && TvState.pointerMode)
            return;
        viewRow = TvState.row;
        viewCompact = TvState.compact;
    }
    Connections {
        target: TvState
        function onRowChanged() { pg._follow(false); }
        function onCompactChanged() { pg._follow(false); }
        function onPointerModeChanged() { pg._follow(false); }
    }
    onSectionChanged: _follow(true)
    Component.onCompleted: _follow(true)

    TvHero {
        item: pg.heroItem
        compact: pg.viewCompact
        enter: pg.enter
        visible: pg.rows.length > 0
    }

    // ---- empty section ----
    Column {
        x: TvMetrics.safeX
        y: TvMetrics.heroTop
        spacing: 24
        visible: pg.rows.length === 0
        Appear { shown: pg.rows.length === 0 && pg.enter; lift: 16; frameSpring: true }

        ShapeBadge {
            width: 96
            height: 96
            shapeRest: "cookie9"
            color: Colors.secondary_container
            Icon {
                anchors.centerIn: parent
                name: "sports_esports"
                size: 40
                color: Colors.on_secondary_container
            }
        }
        StyledText {
            role: "headlineLarge"
            emphasized: true
            text: TvData.emptyText[pg.section] || "Nothing here yet"
        }
    }

    // ---- rows ----
    Item {
        id: stackClip
        anchors.fill: parent

        Column {
            id: stack
            width: parent.width
            spacing: TvMetrics.rowGap

            readonly property Item focusedRow: rep.count > 0 ? rep.itemAt(Math.min(rep.count - 1, pg.viewRow)) : null
            SpringValue {
                id: pin
                target: TvMetrics.pinY - (stack.focusedRow ? stack.focusedRow.y : 0)
                stiffness: 380
                ratio: 0.85
                epsilon: 0.3
            }
            y: pin.value

            // keyed, so a refresh that changes one row rebinds the cards instead of rebuilding the whole stack
            Repeater {
                id: rep
                model: KeyedModel {
                    id: rowModel
                    values: pg.rows
                }
                Item {
                    id: wrap
                    required property string key
                    required property int index
                    readonly property var modelData: rowModel.byKey[key] || ({ title: "", shape: "wide", items: [] })
                    width: stack.width
                    height: r.height
                    Appear { shown: pg.enter; delay: 160 + 60 * wrap.index; lift: 24; from: 1; frameSpring: true }

                    TvRow {
                        id: r
                        width: parent.width
                        rowData: wrap.modelData
                        index: wrap.index
                        readonly property bool _inRows: TvState.zone === "rows" && !TvState.page
                        focused: _inRows && TvState.row === wrap.index
                        col: { TvState._cols; return TvState.colOf(wrap.index); }
                        pressed: TvState.pressing
                        follow: !TvState.pointerMode
                        opacity: wrap.index < pg.viewRow ? 0 : (focused || (!_inRows && wrap.index === 0)) ? 1 : TvMetrics.rowBelow
                        Behavior on opacity { Fade { speed: "default" } }
                        // a row faded out above the pinned one takes no pointer (clicks reach the hero under it)
                        enabled: opacity > 0.5
                    }
                }
            }
        }
    }
}
