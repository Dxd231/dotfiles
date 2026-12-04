import QtQuick
import qs
import qs.Components
import qs.Services

// An anime's details page (TvState page kind "anime", TvState.openAnime), the Google TV way: a full-bleed hero over
// the part's still (TvStage's backdrop), then shelves that the page scrolls to. Hero, top to bottom from y 148: an
// accent kicker ("Season 3 of 5"), the title in displayLarge (Zen Maru when Japanese), the romaji, then the AniList
// score in a cookie9 badge (it spins in once) beside "year · format · episodes · studio", the genres as small
// pills, the synopsis (three lines), where you are with its wavy progress, and Resume / Mark watched. Shelves: the
// franchise's parts (Seasons, 16:9 cards titled on the card; Left/Right swaps the page at once, hover only
// focuses, a click swaps), the part's Episodes (big 16:9 frames, entered on the episode to continue), and Related
// (AniList relations as 2:3 covers; one in the library opens its page, the rest say so). Going down slides the
// hero away, the backdrop blurs (`deep`) and a compact title stays pinned under the top bar. Extras come from
// anilist.py details (TvAnime.extrasOf). Its own navigator (TvState.animeNav); the pointer hovers (focus only, the
// page holds still) and clicks, the wheel steps the shelves, right click = Back (the stage's).
Item {
    id: ad

    property var page: null
    readonly property bool _top: !!page && TvState.page === page
    readonly property var it: page ? page.item : ({})
    readonly property var parts: it.parts || []
    readonly property int partAt: parts.findIndex(p => p.key === it.key)
    readonly property var x_: TvAnime.extrasOf(it.alId) || ({})
    readonly property var list: it.list || []
    readonly property var cur: list.find(e => e.current) || null

    Binding {
        target: TvState
        property: "animeNav"
        value: ad
        when: ad._top
    }

    // ---- data for the shelves ----
    // a long part name ("… ~ Subtitle ~", "Title - Subtitle"): its subtitle
    function _short(s) {
        if (s.length <= 18)
            return s;
        const m = /~\s*([^~]+?)\s*~\s*$/.exec(s) || /\s[-–:]\s+(.+)$/.exec(s);
        return m ? m[1] : s;
    }
    readonly property var epCards: { TvAnime.frames; return TvAnime.episodeCards(it); }
    // relation names AniList uses, said the TV way; CHARACTER (a cameo) and OTHER are left out, and so are the
    // franchise's own parts (Seasons & movies already shows them)
    readonly property var relNames: ({ SEQUEL: "Sequel", PREQUEL: "Prequel", SIDE_STORY: "Side story", SPIN_OFF: "Spin-off",
        ALTERNATIVE: "Alternative", PARENT: "Main story", SUMMARY: "Recap", COMPILATION: "Compilation", ADAPTATION: "Adaptation",
        SOURCE: "Source", CONTAINS: "Contains" })
    readonly property var relCards: (x_.related || []).filter(r => relNames[r.rel] !== undefined && !parts.some(p => p.alId === r.id)).map(r => {
        const own = TvAnime.library.find(p => p.alId === r.id);
        return {
            key: "rel:" + r.id, kind: "anime", title: r.title, jp: /[぀-ヿ一-鿿]/.test(r.title), caption: r.title,
            thumb: r.cover ? "file://" + r.cover : "", glyph: "movie", posterAspect: 2 / 3,
            detail: [relNames[r.rel], r.format === "MOVIE" ? "Movie" : r.format.replace("_", " "), r.year ? String(r.year) : ""]
                .filter(s => s !== "").join(" · ") + (own ? " · In library" : ""),
            own: own || null
        };
    })

    // the shelves on the page, top to bottom
    readonly property var shelves: [parts.length > 1 ? "seasons" : "", epCards.length > 0 ? "eps" : "", relCards.length > 0 ? "related" : ""]
        .filter(s => s !== "")
    // the hero's pills
    readonly property var actions: TvGuide.favoriteKeyOf(it) !== "" ? ["play", "mark", "heart"] : ["play", "mark"]
    readonly property bool _hearted: TvGuide.itemFavorite(it)

    // ---- navigator (TvState.animeNav) ----
    // spot: hero (the pills) | seasons | eps | related
    property string spot: "hero"
    property int action: 0
    property int epCol: 0
    property int relCol: 0
    // the season under the pointer (-1 = the shown one has the focus)
    property int seasonHover: -1
    readonly property int seasonCol: seasonHover >= 0 ? seasonHover : Math.max(0, partAt)
    // the backdrop blurs and the hero folds once the keys (or the wheel) took the focus to the shelves; hovering or
    // clicking a shelf only shows the focus there (nothing moves under the pointer)
    property bool _folded: false
    // the spot the layout shows (scroll, faded shelves): set only with the fold, by keys and the wheel, so a hover
    // never moves the page
    property string viewSpot: "hero"
    readonly property bool deep: _top && _folded

    function _epStart() { return Math.max(0, epCards.findIndex(e => e.current)); }
    // a new page (not a season swapped in: that keeps its seq) starts on the hero
    property int _seq: -1
    onPageChanged: if (page && page.seq !== _seq) {
        _seq = page.seq;
        spot = "hero";
        _folded = false;
        viewSpot = spot;
        action = 0;
        relCol = 0;
        seasonHover = -1;
        Qt.callLater(() => ad.epCol = ad._epStart());
        arrive.jump(0);
        arrive.target = 1;
        spin.jump(-140);
        spin.target = 0;
    }
    // a season swap: the new part's episodes, entered on its episode to continue
    property string _shownKey: ""
    onItChanged: if (it.key !== _shownKey) {
        _shownKey = it.key || "";
        // (the episode cards follow `it` in the same pass: read them once it settled)
        Qt.callLater(() => ad.epCol = ad._epStart());
    }
    onEpCardsChanged: if (epCol >= epCards.length) epCol = Math.max(0, epCards.length - 1)
    onShelvesChanged: if (spot !== "hero" && shelves.indexOf(spot) < 0) spot = "hero"

    function move(dir) {
        seasonHover = dir === "left" || dir === "right" || spot !== "seasons" ? seasonHover : -1;
        if (dir === "up" || dir === "down") {
            seasonHover = -1;
            const order = ["hero"].concat(shelves), i = order.indexOf(spot);
            const n = Math.max(0, Math.min(order.length - 1, i + (dir === "down" ? 1 : -1)));
            if (order[n] === "eps" && spot !== "eps")
                epCol = Math.min(epCol, epCards.length - 1);
            spot = order[n];
            _folded = spot !== "hero";
            viewSpot = spot;
            return true;
        }
        const d = dir === "right" ? 1 : -1;
        if (spot === "hero") {
            action = Math.max(0, Math.min(actions.length - 1, action + d));
        } else if (spot === "seasons") {
            seasonHover = -1;
            TvState.animePart(Math.max(0, Math.min(parts.length - 1, partAt + d)));
        } else if (spot === "eps") {
            epCol = Math.max(0, Math.min(epCards.length - 1, epCol + d));
        } else if (spot === "related") {
            relCol = Math.max(0, Math.min(relCards.length - 1, relCol + d));
        }
        return true;
    }
    function ok() {
        if (spot === "hero") {
            if (actions[action] === "play")
                _play(cur, playPill);
            else if (actions[action] === "heart") {
                const k = TvGuide.favoriteKeyOf(it);
                if (k !== "") {
                    const on = TvGuide.toggleFavorite(k);
                    TvState.say(on ? "Added to favorites" : "Removed from favorites", "favorite");
                }
            } else
                TvState.alt(it);
        } else if (spot === "seasons") {
            if (seasonHover >= 0 && seasonHover !== partAt) {
                TvState.animePart(seasonHover);
                seasonHover = -1;
            } else {
                move("down");
            }
        } else if (spot === "eps") {
            const c = epCards[epCol];
            if (c)
                _play(list.find(e => e.path === c.path) || null, epShelf.cardAt(epCol));
        } else if (spot === "related") {
            const r = relCards[relCol];
            if (!r)
                return;
            if (!r.own) {
                TvState.say("Not in your library", "info");
            } else {
                // a part of this franchise: its page swaps in; another show: its own page over this one
                const i = parts.findIndex(p => p.key === r.own.key);
                if (i >= 0) {
                    TvState.animePart(i);
                    spot = "hero";
                    _folded = false;
                    viewSpot = spot;
                } else {
                    TvState.openAnime(r.own);
                }
            }
        }
    }
    // the player grows from what was pressed (a pill, an episode card)
    function _play(entry, from) {
        if (from) {
            const p = from.mapToItem(null, 0, 0);
            TvState.launchFrom = Qt.rect(p.x, p.y, from.width, from.height);
        }
        TvState.act(it, entry);
    }
    // the pointer takes a spot (hover: focus only, after a real move), or takes it and presses OK (click)
    function point(s, i, press) {
        if (!_top || !press && !TvState.pointerLive())
            return;
        if (s === "seasons") {
            spot = "seasons";
            seasonHover = i === partAt ? -1 : i;
        } else {
            seasonHover = -1;
            spot = s;
            if (s === "hero")
                action = i;
            else if (s === "eps")
                epCol = i;
            else if (s === "related")
                relCol = i;
        }
        // (a click acts in place: the page doesn't fold or scroll under the pointer)
        if (press)
            ok();
    }

    // with the page folded, the shelves above the focused one fade out (the pinned title takes their place)
    function _shelfOpacity(name) {
        if (!_folded)
            return 1;
        const order = ["hero"].concat(shelves);
        return order.indexOf(name) < order.indexOf(viewSpot) ? 0 : 1;
    }

    // ---- motion ----
    // the push: 0 as the page opens, 1 in place; the hero's lines and the shelves follow it in a stagger
    SpringValue {
        id: arrive
        value: 1
        stiffness: 260
        ratio: 0.85
        epsilon: 0.002
    }
    function _in(delay) { return Math.max(0, Math.min(1, (arrive.value - delay) / (1 - delay))); }
    // the score badge spins in once
    SpringValue {
        id: spin
        stiffness: 160
        ratio: 0.55
        epsilon: 0.05
    }

    // the page scrolls to the shelf the keys took it to (its label 236 px down, under the pinned title); with the
    // pointer driving it holds where it is
    readonly property Item _shelfItem: viewSpot === "seasons" ? seasonShelf : viewSpot === "eps" ? epShelf : viewSpot === "related" ? relShelf : null
    readonly property real _want: _shelfItem && _folded ? Math.max(0, shelfCol.y + _shelfItem.y - 236) : 0
    property real _held: 0
    readonly property bool _holding: TvState.pointerMode
    on_HoldingChanged: if (_holding) _held = scrollY.value
    SpringValue {
        id: scrollY
        target: ad._holding ? ad._held : ad._want
        stiffness: 380
        ratio: 0.85
        epsilon: 0.3
    }
    // 0 on the hero, 1 once a shelf has the focus (the pinned header comes in, the hero fades)
    SpringValue {
        id: fold
        target: ad.deep ? 1 : 0
        stiffness: 380
        ratio: 0.9
        epsilon: 0.002
    }

    // ---- the page (it scrolls under a clip at the top bar's foot) ----
    Item {
        id: viewport
        y: 104
        width: ad.width
        height: ad.height - y
        clip: true

        Item {
            id: content
            width: ad.width
            y: -scrollY.value - viewport.y
            height: shelfCol.y + shelfCol.height + 96

            // ---- the hero ----
            Column {
                id: hero
                x: TvMetrics.safeX
                y: 148
                width: Math.round(ad.width * 0.5) - TvMetrics.safeX
                spacing: 0
                opacity: 1 - fold.value
                visible: opacity > 0.01

                // the kicker: which part this is
                SwapText {
                    width: parent.width
                    role: "titleMedium"
                    emphasized: true
                    color: TvState.accent
                    elide: Text.ElideRight
                    opacity: ad._in(0)
                    value: ad.parts.length > 1 ? (ad.it.partLabel || "") + "  ·  " + (ad.partAt + 1) + " of " + ad.parts.length
                        : ad.it.movie ? "Movie" : "Series"
                }
                Item { width: 1; height: 8 }
                Item {
                    width: parent.width
                    height: title.height
                    opacity: ad._in(0)
                    transform: Translate { y: 24 * (1 - ad._in(0)) }
                    SwapText {
                        id: title
                        width: parent.width
                        role: "displayLarge"
                        emphasized: true
                        jp: !!ad.it.jp
                        wrapMode: Text.WordWrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        value: ad.it.title || ""
                    }
                }
                Item { width: 1; height: 6 }
                SwapText {
                    width: parent.width
                    visible: value !== ""
                    role: "titleLarge"
                    elide: Text.ElideRight
                    opacity: ad._in(0.08)
                    value: ad.it.romaji || ""
                }
                Item { width: 1; height: 20 }

                // the score badge beside the meta line
                Row {
                    spacing: 16
                    opacity: ad._in(0.14)
                    transform: Translate { y: 20 * (1 - ad._in(0.14)) }
                    Item {
                        visible: (ad.x_.score || 0) > 0
                        width: 64
                        height: 64
                        ShapeBadge {
                            anchors.fill: parent
                            shapeRest: "cookie9"
                            color: TvState.accentContainer
                            turn: spin.value
                        }
                        Column {
                            anchors.centerIn: parent
                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                role: "titleLarge"
                                preset: "clock"
                                emphasized: true
                                color: TvState.onAccentContainer
                                text: ad.x_.score || ""
                            }
                        }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        SwapText {
                            role: "titleMedium"
                            emphasized: true
                            value: [ad.it.year ? String(ad.it.year) : "", ad.it.movie ? "Movie" : (ad.it.total || ad.list.length) + " episodes",
                                ad.x_.studio || ""].filter(s => s !== "").join("  ·  ")
                        }
                        SwapText {
                            visible: (ad.x_.score || 0) > 0
                            role: "labelLarge"
                            color: Colors.on_surface_variant
                            value: "AniList score"
                        }
                    }
                }
                Item { width: 1; height: (ad.x_.genres || []).length > 0 ? 16 : 0 }
                // the genres
                Row {
                    spacing: 8
                    visible: (ad.x_.genres || []).length > 0
                    opacity: ad._in(0.2)
                    transform: Translate { y: 20 * (1 - ad._in(0.2)) }
                    Repeater {
                        model: (ad.x_.genres || []).slice(0, 5)
                        InfoPill {
                            required property string modelData
                            text: modelData
                            container: Qt.alpha(Colors.surface_container_highest, 0.9)
                        }
                    }
                }
                Item { width: 1; height: (ad.x_.desc || "") !== "" ? 20 : 0 }
                // the synopsis
                StyledText {
                    width: Math.min(parent.width, 820)
                    visible: text !== ""
                    role: "bodyLarge"
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    color: Colors.on_surface_variant
                    opacity: ad._in(0.26)
                    transform: Translate { y: 20 * (1 - ad._in(0.26)) }
                    text: (ad.x_.desc || "").replace(/\n+/g, " ")
                }
                Item { width: 1; height: 24 }
                // where you are
                Column {
                    spacing: 10
                    opacity: ad._in(0.32)
                    transform: Translate { y: 20 * (1 - ad._in(0.32)) }
                    SwapText {
                        role: "titleMedium"
                        emphasized: true
                        color: TvState.accent
                        value: ad.it.finished ? "Watched" : ad.it.detail || ""
                    }
                    Item {
                        width: 1
                        height: 16
                        visible: (ad.it.progress ?? -1) > 0
                        WavyProgress {
                            width: 360
                            height: 16
                            value: Math.max(0, ad.it.progress ?? 0)
                            activeColor: TvState.accent
                        }
                    }
                }
                Item { width: 1; height: 28 }
                Row {
                    spacing: 24
                    opacity: ad._in(0.38)
                    transform: Translate { y: 20 * (1 - ad._in(0.38)) }
                    TvPill {
                        id: playPill
                        filled: true
                        icon: ad.it.primaryIcon || "play_arrow"
                        text: (ad.it.primary || "Play") + (ad.cur && !ad.it.movie ? " · " + ad.cur.title : "")
                        focused: ad._top && ad.spot === "hero" && ad.action === 0
                        pressed: focused && TvState.pressing
                        onHovered: ad.point("hero", 0, false)
                        onClicked: ad.point("hero", 0, true)
                    }
                    TvPill {
                        filled: false
                        icon: "check"
                        text: "Mark watched"
                        focused: ad._top && ad.spot === "hero" && ad.action === 1
                        pressed: focused && TvState.pressing
                        onHovered: ad.point("hero", 1, false)
                        onClicked: ad.point("hero", 1, true)
                    }
                    TvPill {
                        visible: ad.actions.indexOf("heart") >= 0
                        filled: false
                        active: ad._hearted
                        icon: "favorite"
                        iconFilled: ad._hearted
                        text: ad._hearted ? "Favorited" : "Favorite"
                        focused: ad._top && ad.spot === "hero" && ad.action === 2
                        pressed: focused && TvState.pressing
                        onHovered: ad.point("hero", 2, false)
                        onClicked: ad.point("hero", 2, true)
                    }
                }
            }

            // ---- the shelves ----
            Column {
                id: shelfCol
                y: Math.max(hero.y + hero.height + 72, 720)
                width: ad.width
                spacing: TvMetrics.rowGap
                opacity: ad._in(0.45)
                transform: Translate { y: 48 * (1 - ad._in(0.45)) }

                // the franchise's parts as shaped medallions: the part's still cut to its own shape, its name and
                // where it stands under it; the shown or focused one is cut to a cookie, the rest are circles
                Item {
                    id: seasonShelf
                    width: parent.width
                    height: 32 + 12 + 28 + 176 + 16 + 64
                    opacity: ad._shelfOpacity("seasons")
                    Behavior on opacity { Fade { speed: "default" } }
                    visible: ad.parts.length > 1 && opacity > 0.01

                    StyledText {
                        x: TvMetrics.safeX
                        role: "titleLarge"
                        preset: "editorial"
                        text: "Seasons & movies"
                    }
                    // the strip scrolls sideways once the parts don't fit; the focused one stays in view
                    Item {
                        id: medBox
                        x: TvMetrics.safeX - 24
                        y: 32 + 12
                        width: parent.width - 2 * TvMetrics.safeX + 48
                        height: parent.height - y
                        clip: true
                        readonly property real _step: 216
                        readonly property real _want: Math.max(0, Math.min(ad.parts.length * _step - width + 48, (ad.seasonCol - 2) * _step))
                        // the pointer drives: the strip holds where it is
                        property real _held: 0
                        readonly property bool _holding: TvState.pointerMode
                        on_HoldingChanged: if (_holding) _held = medScroll.value
                        SpringValue {
                            id: medScroll
                            target: medBox._holding ? medBox._held : medBox._want
                            stiffness: 380
                            ratio: 0.85
                            epsilon: 0.3
                        }
                        Repeater {
                            model: ad.parts
                            Item {
                                id: med
                                required property var modelData
                                required property int index
                                readonly property bool own: index === ad.partAt
                                readonly property bool focused: ad._top && ad.spot === "seasons" && index === ad.seasonCol
                                x: 24 + index * medBox._step - medScroll.value
                                y: 28
                                width: 192
                                height: medBox.height - 28
                                z: focused ? 2 : 0

                                SpringValue {
                                    id: medGrow
                                    target: med.focused ? (TvState.pressing ? TvMetrics.pressScale : TvMetrics.focusScale) : 1
                                    stiffness: 800
                                    ratio: 0.6
                                    epsilon: 0.0005
                                }
                                Item {
                                    id: medArt
                                    x: (med.width - 176) / 2
                                    width: 176
                                    height: 176
                                    scale: medGrow.value
                                    transformOrigin: Item.Bottom
                                    TvShapeArt {
                                        anchors.fill: parent
                                        source: TvAnime.stillOf(med.modelData) || med.modelData.thumb || ""
                                        restShape: "circle"
                                        focusShape: "cookie9"
                                        active: med.own || med.focused
                                        glyph: med.modelData.movie ? "movie" : "video_library"
                                        sourceSize: 384
                                    }
                                    // watched to the end: a check on the accent
                                    Rectangle {
                                        visible: !!med.modelData.finished
                                        x: parent.width - width - 4
                                        y: 4
                                        width: 40
                                        height: 40
                                        radius: width / 2
                                        color: TvState.accent
                                        Icon {
                                            anchors.centerIn: parent
                                            name: "check"
                                            size: 24
                                            color: TvState.onAccent
                                        }
                                    }
                                }
                                Column {
                                    y: 176 + 16 + 12 * (medGrow.value - 1) / (TvMetrics.focusScale - 1)
                                    width: med.width
                                    spacing: 2
                                    StyledText {
                                        width: parent.width
                                        horizontalAlignment: Text.AlignHCenter
                                        role: "titleMedium"
                                        emphasized: med.own || med.focused
                                        elide: Text.ElideRight
                                        color: med.own ? TvState.accent : Colors.on_surface
                                        text: ad._short(med.modelData.partLabel || med.modelData.title || "")
                                    }
                                    StyledText {
                                        width: parent.width
                                        horizontalAlignment: Text.AlignHCenter
                                        role: "labelLarge"
                                        elide: Text.ElideRight
                                        color: Colors.on_surface_variant
                                        text: med.own ? "Now showing" : med.modelData.finished ? "Watched"
                                            : med.modelData.started ? (med.modelData.detail || "").replace(/ · .*$/, "")
                                            : med.modelData.movie ? "Movie" : med.modelData.episodes + " episodes"
                                    }
                                }
                                HoverHandler {
                                    cursorShape: Qt.PointingHandCursor
                                    onPointChanged: if (hovered && !med.focused) ad.point("seasons", med.index, false)
                                }
                                TapHandler {
                                    gesturePolicy: TapHandler.WithinBounds
                                    onTapped: ad.point("seasons", med.index, true)
                                }
                            }
                        }
                    }
                }
                TvRow {
                    id: epShelf
                    visible: ad.epCards.length > 0
                    opacity: ad._shelfOpacity("eps")
                    Behavior on opacity { Fade { speed: "default" } }
                    rowData: ({ title: "Episodes", shape: "tile", items: ad.epCards, swap: ad.it.key || "" })
                    hosted: true
                    focused: ad._top && ad.spot === "eps"
                    col: ad.epCol
                    pressed: TvState.pressing
                    follow: !TvState.pointerMode
                    onCardHovered: c => ad.point("eps", c, false)
                    onCardClicked: c => ad.point("eps", c, true)
                }
                // the tiles keep their captions under them, focused or not: room for them, whatever the row's focus growth
                Item {
                    width: 1
                    height: Math.max(0, TvMetrics.tileCaptionH + 8 - TvMetrics.rowGap - (epShelf.height - epShelf._cardsY - TvMetrics.card("tile").h))
                    visible: epShelf.visible
                }
                TvRow {
                    id: relShelf
                    visible: ad.relCards.length > 0
                    rowData: ({ title: "Related", shape: "poster", items: ad.relCards })
                    hosted: true
                    focused: ad._top && ad.spot === "related"
                    col: ad.relCol
                    pressed: TvState.pressing
                    follow: !TvState.pointerMode
                    onCardHovered: c => ad.point("related", c, false)
                    onCardClicked: c => ad.point("related", c, true)
                }
            }
        }
    }

    // ---- the pinned header (the shelves have the focus): the title small, where you are ----
    Column {
        x: TvMetrics.safeX
        y: 112
        width: ad.width - 2 * TvMetrics.safeX
        spacing: 4
        opacity: fold.value
        visible: opacity > 0.01
        transform: Translate { y: -16 * (1 - fold.value) }
        SwapText {
            width: parent.width
            role: "headlineMedium"
            emphasized: true
            jp: !!ad.it.jp
            elide: Text.ElideRight
            value: ad.it.title || ""
        }
        SwapText {
            role: "titleMedium"
            color: TvState.accent
            emphasized: true
            value: (ad.parts.length > 1 ? (ad.it.partLabel || "") + "  ·  " : "") + (ad.it.finished ? "Watched" : ad.it.detail || "")
        }
    }
}
