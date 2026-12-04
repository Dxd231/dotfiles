import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Expressive cinema poster shelf for Anime's "For you" recommendations row.
// Matches TvRow's navigation and pointer-anchor contract (hover NEVER scrolls the strip),
// with a spinning cookie9 header, full reason pill, quiet editorial source label,
// tall 224×336 full-bleed poster cards, spring art zoom, corner morph (16→32),
// pop-in cookie9 match % medallions, Planning badge, focused Skip pill, and sibling dimming.
Item {
    id: row

    property var rowData: ({ title: "", shape: "poster", items: [] })
    property int index: 0
    property bool focused: false
    property int col: 0
    property bool pressed: false
    property bool hosted: false
    signal cardHovered(int c)
    signal cardClicked(int c)
    signal cardSkipped(int c)

    property real cardsOpacity: 1
    Behavior on cardsOpacity { Fade { speed: "default" } }
    readonly property real labelWidth: headerRow.implicitWidth

    // Tall cinema poster geometry (2:3)
    readonly property int cardW: 224
    readonly property int cardH: 336
    readonly property int cardGap: 26
    readonly property real _step: cardW + cardGap
    readonly property int _headerH: 44
    readonly property int _cardsY: _headerH + 34

    width: parent ? parent.width : 1920
    height: _cardsY + cardH + 24

    // Horizontal strip scroll (identical pointer-anchor behaviour to TvRow: hover never moves layout)
    readonly property real _room: width - 2 * TvMetrics.safeX
    readonly property real _total: Math.max(0, (rowData.items || []).length * _step - cardGap)
    property bool follow: true
    readonly property real _want: Math.max(0, Math.min(_total - _room, (col - 1) * _step))
    property real _held: 0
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

    // Active recommendation (for the header's full reason pill & quiet source label)
    readonly property var _items: rowData.items || []
    readonly property var _activeItem: _items.length > 0 ? _items[Math.max(0, Math.min(_items.length - 1, col))] : null
    readonly property string _activeReason: {
        if (!_activeItem)
            return "";
        return _activeItem.reason || (_activeItem.becauseOf ? ("Like " + _activeItem.becauseOf) : "");
    }
    readonly property string _activeSources: {
        const s = _activeItem && _activeItem.sources ? _activeItem.sources : [];
        const names = [];
        for (let i = 0; i < s.length; i++) {
            const k = String(s[i] || "").toLowerCase();
            if (k === "anilist" && names.indexOf("AniList") < 0)
                names.push("AniList");
            else if (k === "mal" && names.indexOf("MAL") < 0)
                names.push("MAL");
        }
        return names.join(" · ");
    }

    // CPU-gated live motion flag
    readonly property bool _animLive: row.visible && row.cardsOpacity > 0.5 && row.focused

    // ---- Expressive Row Header ----
    Row {
        id: headerRow
        x: TvMetrics.safeX
        height: row._headerH
        spacing: 14

        ShapeBadge {
            anchors.verticalCenter: parent.verticalCenter
            width: 36
            height: 36
            shapeRest: "cookie9"
            calmRest: false
            spinning: row._animLive
            spinSpeed: 18
            color: row.focused ? TvState.accent : TvState.accentContainer
            Behavior on color { ColorFade {} }
            Icon {
                anchors.centerIn: parent
                name: "auto_awesome"
                size: 18
                color: row.focused ? TvState.textOnAccent : TvState.textOnAccentContainer
                Behavior on color { ColorFade {} }
            }
        }

        StyledText {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            role: "titleLarge"
            preset: "editorial"
            emphasized: true
            jp: !!row.rowData.jp
            text: row.rowData.title
            color: row.focused ? Colors.on_surface : Qt.alpha(Colors.on_surface, 0.78)
            Behavior on color { ColorFade {} }
        }

        // Vivid solid count pill ("17 picks")
        Rectangle {
            visible: row._items.length > 0 && row.cardsOpacity > 0.01
            opacity: row.cardsOpacity
            anchors.verticalCenter: parent.verticalCenter
            height: 30
            width: countLbl.implicitWidth + 22
            radius: height / 2
            color: Colors.tertiary_container
            StyledText {
                id: countLbl
                anchors.centerIn: parent
                role: "labelMedium"
                preset: "clock"
                emphasized: true
                color: Colors.on_tertiary_container
                text: row._items.length + (row._items.length === 1 ? " pick" : " picks")
            }
        }

        // Vivid solid reason pill ("Like <show> · 5 h · Tag"), width springs cleanly inside a clip
        Rectangle {
            id: seedPill
            visible: row._activeReason !== "" && row.cardsOpacity > 0.01
            opacity: row.cardsOpacity
            anchors.verticalCenter: parent.verticalCenter
            height: 30
            radius: height / 2
            color: TvState.accent
            clip: true
            SpringValue {
                id: seedPillW
                target: Math.min(540, seedSwap.implicitWidth + 24)
                stiffness: 520
                ratio: 0.85
                epsilon: 0.5
            }
            width: Math.max(60, seedPillW.value)
            SwapText {
                id: seedSwap
                x: 12
                width: Math.min(516, implicitWidth)
                anchors.verticalCenter: parent.verticalCenter
                role: "labelMedium"
                emphasized: true
                jp: /[぀-ヿ一-鿿]/.test(row._activeReason)
                color: TvState.textOnAccent
                elide: Text.ElideRight
                value: row._activeReason
            }
        }

        // Quiet editorial source label ("AniList · MAL") — no decorative pill
        SwapText {
            visible: row._activeSources !== "" && row.cardsOpacity > 0.01
            opacity: row.cardsOpacity
            anchors.verticalCenter: parent.verticalCenter
            role: "labelMedium"
            color: Colors.on_surface_variant
            value: row._activeSources
        }
    }

    // ---- Tall Cinema Poster Strip ----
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
            height: row.cardH

            Repeater {
                id: slots
                model: KeyedModel {
                    id: cardModel
                    values: row._items
                }
                Item {
                    id: slot
                    required property string key
                    required property int index
                    readonly property var item: cardModel.byKey[key] || ({})
                    readonly property bool isFocused: row.focused && index === row.col
                    readonly property bool isDown: isFocused && (row.pressed || cardTap.pressed)
                    readonly property bool isDimmed: row.focused && !isFocused
                    readonly property int matchPct: item.matchScore || 0
                    readonly property int score: item.score || 0
                    readonly property int medalValue: matchPct > 0 ? matchPct : score
                    readonly property bool planning: !!item.planning
                    readonly property string badgeMeta: {
                        const f = (item.format || "TV").replace("_", " ");
                        return item.year ? (f + " · " + item.year) : f;
                    }

                    x: index * row._step
                    width: row.cardW
                    height: row.cardH
                    z: isFocused ? 4 : 0
                    // Fade past left safe edge like TvRow
                    readonly property real edgeFade: Math.max(0, Math.min(1, 1 + (x - scroll.value) / (row.cardW / 2)))
                    opacity: edgeFade * (isDimmed ? 0.68 : 1.0)
                    Behavior on opacity { Fade {} }

                    SpringValue {
                        id: grow
                        target: slot.isFocused ? (slot.isDown ? 1.02 : 1.08) : 1.0
                        stiffness: 740
                        ratio: 0.62
                        epsilon: 0.0005
                    }
                    SpringValue {
                        id: corner
                        target: slot.isFocused ? (slot.isDown ? Motion.shapeMedium : Motion.shapeExtraLargeIncreased) : Motion.shapeLarge
                        stiffness: 720
                        ratio: 0.78
                        epsilon: 0.05
                    }
                    SpringValue {
                        id: artZoom
                        target: slot.isFocused ? 1.08 : 1.0
                        stiffness: 320
                        ratio: 0.85
                        epsilon: 0.001
                    }
                    SpringValue {
                        id: pop
                        target: slot.isFocused ? 1 : 0
                        stiffness: slot.isFocused ? 540 : 680
                        ratio: slot.isFocused ? 0.58 : 1.0
                        epsilon: 0.002
                    }

                    Item {
                        id: face
                        anchors.fill: parent
                        scale: grow.value
                        transformOrigin: Item.Center

                        Elevation {
                            anchors.fill: parent
                            level: slot.isFocused ? 3 : 1
                            radius: corner.value
                        }

                        ClippingRectangle {
                            anchors.fill: parent
                            radius: corner.value
                            color: Colors.surface_container_high

                            // Placeholder glyph while cover decodes
                            Icon {
                                anchors.centerIn: parent
                                name: "auto_awesome"
                                size: 48
                                color: Colors.on_surface_variant
                                visible: posterArt.status !== Image.Ready
                            }

                            // Full-bleed poster with independent spring zoom on focus
                            Image {
                                id: posterArt
                                anchors.fill: parent
                                source: slot.item.thumb || ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true
                                sourceSize: Qt.size(Math.round(row.cardW * 1.4), Math.round(row.cardH * 1.4))
                                scale: artZoom.value
                                opacity: status === Image.Ready ? 1 : 0
                                Behavior on opacity { Fade { speed: "default" } }
                            }

                            // Subtle accent tonal wash on focus
                            Rectangle {
                                anchors.fill: parent
                                color: Qt.alpha(TvState.accent, slot.isFocused ? 0.10 : 0)
                                Behavior on color { ColorFade {} }
                            }

                            // Top-left Planning badge (only when on user's AniList Planning list)
                            Rectangle {
                                visible: slot.planning
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.margins: 10
                                height: 26
                                width: planRow.implicitWidth + 16
                                radius: height / 2
                                color: Colors.secondary_container
                                Row {
                                    id: planRow
                                    anchors.centerIn: parent
                                    spacing: 4
                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: "bookmark"
                                        filled: true
                                        size: 13
                                        color: Colors.on_secondary_container
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelSmall"
                                        preset: "badge"
                                        emphasized: true
                                        color: Colors.on_secondary_container
                                        text: "Planning"
                                    }
                                }
                            }

                            // Top-right expressive cookie9 match % medallion (pops & spins on focus; text stays level)
                            Item {
                                visible: slot.medalValue > 0
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 8
                                width: 48
                                height: 48
                                scale: 0.88 + 0.20 * pop.value

                                ShapeBadge {
                                    anchors.fill: parent
                                    shapeRest: "cookie9"
                                    calmRest: false
                                    turn: -32 * (1 - pop.value)
                                    spinning: slot.isFocused && row._animLive
                                    spinSpeed: 16
                                    color: slot.isFocused ? TvState.accent : Colors.tertiary_container
                                    Behavior on color { ColorFade {} }
                                    StyledText {
                                        anchors.centerIn: parent
                                        role: "labelMedium"
                                        preset: "clock"
                                        emphasized: true
                                        color: slot.isFocused ? TvState.textOnAccent : Colors.on_tertiary_container
                                        Behavior on color { ColorFade {} }
                                        text: slot.medalValue + "%"
                                    }
                                }
                            }

                            // Bottom flat M3E tonal footer band: clean title + quiet meta + focused Skip pill
                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: footerCol.implicitHeight + 22
                                color: Qt.alpha(Colors.surface_container_lowest, 0.88)

                                Column {
                                    id: footerCol
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 12
                                    spacing: 6

                                    // Show title (JP Rounded Mplus or Romaji, 2 lines)
                                    StyledText {
                                        width: parent.width
                                        role: "titleMedium"
                                        emphasized: true
                                        jp: !!slot.item.jp
                                        text: slot.item.title || ""
                                        color: Colors.on_surface
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }

                                    // Quiet format · year on left + focused Skip button on right
                                    Item {
                                        width: parent.width
                                        height: 26

                                        StyledText {
                                            anchors.left: parent.left
                                            anchors.right: skipPill.visible ? skipPill.left : parent.right
                                            anchors.rightMargin: skipPill.visible ? 8 : 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "labelSmall"
                                            color: Colors.on_surface_variant
                                            elide: Text.ElideRight
                                            text: slot.badgeMeta
                                        }

                                        Rectangle {
                                            id: skipPill
                                            visible: pop.value > 0.02
                                            opacity: pop.value
                                            scale: 0.78 + 0.22 * pop.value
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            height: 26
                                            width: skipRow.implicitWidth + 16
                                            radius: height / 2
                                            color: skipHover.hovered ? Colors.error_container : Colors.surface_container_highest
                                            Behavior on color { ColorFade {} }

                                            Row {
                                                id: skipRow
                                                anchors.centerIn: parent
                                                spacing: 4
                                                Icon {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    name: "close"
                                                    size: 13
                                                    color: skipHover.hovered ? Colors.on_error_container : Colors.on_surface_variant
                                                    Behavior on color { ColorFade {} }
                                                }
                                                StyledText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    role: "labelSmall"
                                                    emphasized: true
                                                    color: skipHover.hovered ? Colors.on_error_container : Colors.on_surface_variant
                                                    Behavior on color { ColorFade {} }
                                                    text: "Skip"
                                                }
                                            }
                                            HoverHandler {
                                                id: skipHover
                                                cursorShape: Qt.PointingHandCursor
                                            }
                                            TapHandler {
                                                id: skipTap
                                                gesturePolicy: TapHandler.WithinBounds
                                                onTapped: row.cardSkipped(slot.index)
                                            }
                                        }
                                    }
                                }
                            }

                            StateLayer {
                                tint: Colors.on_surface
                                focused: slot.isFocused
                                hovered: cardHover.hovered && !skipHover.hovered
                                pressed: slot.isDown && !skipHover.hovered
                            }
                        }
                    }

                    HoverHandler {
                        id: cardHover
                        onPointChanged: {
                            if (!hovered || slot.isFocused)
                                return;
                            if (!TvState.pointerLive() || row.opacity <= 0.5 || slot.edgeFade <= 0.5)
                                return;
                            if (row.hosted)
                                row.cardHovered(slot.index);
                            else
                                TvState.focusCard(row.index, slot.index);
                        }
                    }
                    TapHandler {
                        id: cardTap
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: {
                            if (slot.edgeFade <= 0.5 || skipHover.hovered)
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

    function cardAt(i) { return i >= 0 && i < slots.count ? slots.itemAt(i) : null; }

    // ---- Pointer paging arrows (same as TvRow) ----
    readonly property real _maxScroll: Math.max(0, _total - _room)
    function pageBy(dir) {
        const page = Math.max(1, Math.floor(_room / _step) - 1) * _step;
        const from = !follow || _anchored ? Math.min(_held, _maxScroll) : _want;
        _held = Math.max(0, Math.min(_maxScroll, Math.round((from + dir * page) / _step) * _step));
        _anchored = follow;
    }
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
            height: row.cardH
            z: 6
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
