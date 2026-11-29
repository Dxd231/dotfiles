import QtQuick
import qs
import qs.Components
import qs.Services

// One TV row: a titleLarge label 16 px above a strip of cards that runs off the right edge. The strip's scroll
// springs so the focused card stays one card in from the left (the card before it peeks), and stops once the
// last card is in. Cards fade out over half a card as they scroll past the left safe edge. The focused row grows by the caption's
// height, so the rows under it slide down instead of the caption covering their labels.
Item {
    id: row

    property var rowData: ({ title: "", shape: "wide", items: [] })
    property int index: 0
    property bool focused: false
    property int col: 0
    property bool pressed: false
    // a page with its own navigator holds this row: hover and click go to it (cardHovered/cardClicked) instead of
    // TvState's shared rows
    property bool hosted: false
    signal cardHovered(int c)
    signal cardClicked(int c)
    // 0: only the label shows (the row peeking under the focused one); the cards take no pointer then
    property real cardsOpacity: 1
    Behavior on cardsOpacity { Fade { speed: "default" } }
    readonly property real labelWidth: label.implicitWidth
    // rowData.swap: the row's content was swapped (a filter): the strip rises in again from its start
    readonly property string _swap: rowData.swap || ""
    on_SwapChanged: {
        scroll.instant = true;
        Qt.callLater(() => scroll.instant = false);
        stripIn.replay();
    }

    readonly property var _m: TvMetrics.card(rowData.shape)
    readonly property bool _app: rowData.shape === "app"
    readonly property real _step: _m.w + TvMetrics.cardGap
    readonly property real _labelH: Typography.lineHeight("titleLarge")
    // more room under the label (the page puts something taller than the label beside it, e.g. a filter group)
    property real headExtra: 0
    // a book pulled off the shelf grows up from the plank: room for it under the label
    readonly property real _cardsY: _labelH + TvMetrics.labelGap + headExtra + (rowData.shape === "shelf" ? 28 : 0)

    SpringValue {
        id: extra
        target: row._app ? TvMetrics.appNameH + (row.focused ? 8 : 0) : (row.focused ? TvMetrics.captionH : 0)
        stiffness: 700
        ratio: 0.9
        epsilon: 0.2
    }
    width: parent ? parent.width : 1920
    readonly property bool _shelf: rowData.shape === "shelf"
    height: _cardsY + _m.h + (_shelf ? TvMetrics.plankH : 0) + extra.value

    // the strip's room on screen, and how far it may scroll
    readonly property real _room: width - 2 * TvMetrics.safeX
    readonly property real _total: rowData.items.length * _step - TvMetrics.cardGap
    // false while the pointer drives: the strip holds where it is instead of following the focused card
    property bool follow: true
    readonly property real _want: Math.max(0, Math.min(_total - _room, (col - 1) * _step))
    property real _held: 0
    // when keys or the wheel take over from the pointer, the strip stays where the pointer left it (anchored)
    // instead of sliding the hovered card one in from the left; the next step along the row ends that
    property bool _anchored: false
    onFollowChanged: {
        if (!follow) {
            _held = _anchored ? _held : _want;
        } else {
            _anchored = Math.abs(_held - _want) > 0.5;
        }
    }
    onColChanged: {
        if (follow) _anchored = false;
        if (focused) TvState.playCue("move");
    }
    Component.onCompleted: _held = _want
    SpringValue {
        id: scroll
        target: !row.follow || row._anchored ? Math.min(row._held, Math.max(0, row._total - row._room)) : row._want
        stiffness: 380
        ratio: 0.85
        epsilon: 0.3
    }

    StyledText {
        id: label
        x: TvMetrics.safeX
        role: "titleLarge"
        preset: "editorial"
        emphasized: row.focused
        active: row.focused
        jp: !!row.rowData.jp
        text: row.rowData.title
        color: row.focused ? Colors.on_surface : Qt.alpha(Colors.on_surface, 0.78)
        Behavior on color { ColorFade {} }
    }

    // the shelf's plank the books stand on (a light lip over its front edge), from the safe edge off the right
    Item {
        visible: row._shelf
        x: TvMetrics.safeX - 28
        y: row._cardsY + row._m.h - 2
        width: row.width - x
        height: TvMetrics.plankH
        Elevation {
            anchors.fill: parent
            level: 2
            radius: Motion.shapeExtraSmall
        }
        Rectangle {
            anchors.fill: parent
            radius: Motion.shapeExtraSmall
            color: Colors.secondary_container
            Rectangle {
                width: parent.width
                height: 4
                radius: Motion.shapeExtraSmall
                color: Colors.surface_bright
            }
        }
    }

    Item {
        id: cards
        opacity: row.cardsOpacity
        visible: opacity > 0.01
        enabled: opacity > 0.5

        Item {
            id: strip
            x: TvMetrics.safeX - scroll.value
            y: row._cardsY
            width: row._total
            height: row._m.h
            Appear {
                id: stripIn
                instant: true
                lift: 16
                from: 0.98
                frameSpring: true
            }

            Repeater {
                id: slots
                model: KeyedModel {
                    id: cardModel
                    values: row.rowData.items
                }
                Item {
                    id: slot
                    required property string key
                    required property int index
                    readonly property var modelData: cardModel.byKey[key] || ({})
                    readonly property bool _focus: row.focused && index === row.col
                    x: index * row._step
                    width: row._m.w
                    height: row._m.h
                    // on top while it grows over its neighbours
                    z: _focus ? 2 : 0
                    // fades from the live position as it crosses the left safe edge, gone after half a card
                    opacity: Math.max(0, Math.min(1, 1 + (x - scroll.value) / (row._m.w / 2)))

                    // the card is built over a few frames (a row of 14 cards built at once froze the screen for ~190 ms);
                    // until then a plain card-shaped plate holds its place
                    Rectangle {
                        width: row._m.w
                        height: row._m.h
                        radius: row._app ? width / 2 : row._shelf ? Motion.shapeMedium : TvMetrics.restRadius
                        color: Qt.alpha(Colors.surface_container_high, 0.72)
                        opacity: cardLoader.status === Loader.Ready ? 0 : 1
                        visible: opacity > 0
                        Behavior on opacity { Fade {} }
                    }
                    Loader {
                        id: cardLoader
                        asynchronous: true
                        opacity: status === Loader.Ready ? 1 : 0
                        Behavior on opacity { Fade {} }
                        sourceComponent: Component {
                            TvCard {
                                item: slot.modelData
                                shape: row.rowData.shape
                                focused: slot._focus
                                pressed: slot._focus && row.pressed
                                dimmed: row.focused && !slot._focus
                                // not a row faded out above the pinned one, nor a card faded past the left edge
                                onHovered: {
                                    if (!TvState.pointerLive() || row.opacity <= 0.5 || slot.opacity <= 0.5)
                                        return;
                                    if (row.hosted)
                                        row.cardHovered(slot.index);
                                    else
                                        TvState.focusCard(row.index, slot.index);
                                }
                                onClicked: {
                                    // a card faded past the left edge is no target
                                    if (slot.opacity <= 0.5)
                                        return;
                                    if (row.hosted) {
                                        row.cardClicked(slot.index);
                                        return;
                                    }
                                    TvState.focusCard(row.index, slot.index);
                                    TvState.ok();
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // card i's slot (a page grows the player from it), null when it isn't built
    function cardAt(i) { return i >= 0 && i < slots.count ? slots.itemAt(i) : null; }

    // ---- pointer paging: round arrows at the strip's ends while the pointer is over this row ----
    // each click pages a screen of cards less one (the strip holds there; keys later step on from the focus)
    readonly property real _maxScroll: Math.max(0, _total - _room)
    function pageBy(dir) {
        const page = Math.max(1, Math.floor(_room / _step) - 1) * _step;
        const from = !follow || _anchored ? Math.min(_held, _maxScroll) : _want;
        _held = Math.max(0, Math.min(_maxScroll, Math.round((from + dir * page) / _step) * _step));
        _anchored = follow;
    }
    // (a hovered arrow keeps the hover from the cards under it, but not from the row)
    HoverHandler { id: rowHover }
    readonly property bool _paging: TvState.pointerMode && rowHover.hovered && enabled && cardsOpacity > 0.5
    Repeater {
        model: [-1, 1]
        Item {
            id: arrow
            required property int modelData
            readonly property bool more: modelData < 0 ? scroll.target > 0.5 : scroll.target < row._maxScroll - 0.5
            x: modelData < 0 ? TvMetrics.safeX - 28 : row.width - TvMetrics.safeX - 28
            y: row._cardsY
            width: 56
            height: row._m.h
            z: 3
            SpringValue {
                id: shown
                target: row._paging && arrow.more ? 1 : 0
                stiffness: 600
                ratio: 0.8
                epsilon: 0.002
            }
            opacity: shown.value
            scale: 0.6 + 0.4 * shown.value
            visible: shown.value > 0.01
            enabled: shown.target > 0
            TvBarButton {
                icon: arrow.modelData < 0 ? "chevron_left" : "chevron_right"
                onClicked: row.pageBy(arrow.modelData)
            }
        }
    }
}
