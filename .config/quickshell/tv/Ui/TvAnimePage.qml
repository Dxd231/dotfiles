import QtQuick
import qs
import qs.Components
import qs.Services

// Anime's own page (R4, plan tv-tabs-own-character.md): cinematic. The backdrop is a full-HD still from the show
// (tv_anime.py serve picks the most detailed of three frames where you left off, else 5 min into the episode to
// play; the AniList banner or the shared backdrop art stands in until it is made), cut in with a 1.06 → 1 settle.
// Over it, on the left: the Japanese title large in Zen Maru, the romaji under it, the meta line, where you are
// (episode + wavy progress), then Resume/Play, Episodes (or Parts) and Mark watched. Below, a stack of rows pinned
// like TvRowsPage (the focused row's label on TvMetrics.pinY, rows above fade out, from the second row the hero
// folds to its title):
// - the hero's strips: its episodes as 16:9 frames (made as they are needed, the number standing in), or for a
//   franchise first its parts (seasons, specials, movies) and then the episodes of the part focused there;
// - Continue watching (16:9), then Library (one 400×225 banner card per franchise, the next parts' art sliding out
//   flat behind it on focus only) with a connected button group by its label: All · Watching · Not started · Finished · Movies. The
//   group is a focus stop between the two rows; Left/Right there swap the row at once (it rises in again).
// Calm (2026-11-15 revision): only the pinned row shows its cards, the next row peeks as its label alone, and while
// the focus is in Continue or Library the still behind blurs (backdropDeep).
// The hero follows the card focused in the library rows; going up from there reaches its strips. OK: an episode
// plays from there (on through the part); a Continue card or a movie plays; a franchise poster takes the hero and
// the keys go up to its parts; another poster takes the hero and the keys go up to its Play pill.
// The page is its own navigator (TvState.nav).
Item {
    id: pg

    // the page contract (TvSection)
    property string section: "anime"
    property var heroItem: null
    property bool enter: true
    readonly property bool backdrop: true
    readonly property bool backdropCompact: spot === "rows" && viewRow > 0
    readonly property bool backdropDeep: spot === "rows" && rowI >= strips.length
    readonly property var nav: pg

    // ---- data ----
    readonly property var cont: TvAnime.continueItems
    readonly property var lib: TvAnime.franchises
    // a Library card (16:9 art, the title on it): an AniList banner only when it is really widescreen (most are
    // 4.75:1 strips a 16:9 card crops to a face), else the full-HD still of the part to go on with, else its own art
    // (frame, banner, its cover over a blur); a franchise looks at the part to go on with first
    function _libCard(x) {
        const p = x.franchise ? x.cont : x;
        const fit = [p].concat(x.franchise ? x.parts : []).find(q => q.bannerFits);
        const still = TvAnime.stillOf(p);
        const pic = p.bannerFits ? p.banner : still !== "" ? still : fit ? fit.banner : "";
        return Object.assign({}, x, {
            thumb: pic || p.thumb || x.thumb, thumbNarrow: pic === "" && !!p.thumbNarrow, onCardTitle: true, stack: 0
        });
    }
    // the Library row's filter (only the ones with something in them are offered)
    property string filter: "all"
    readonly property var filters: [
        { k: "all", t: "All", items: lib },
        { k: "watching", t: "Watching", items: lib.filter(f => f.started && !f.finished) },
        { k: "new", t: "Not started", items: lib.filter(f => !f.started) },
        { k: "done", t: "Finished", items: lib.filter(f => f.finished) },
        { k: "movies", t: "Movies", items: TvAnime.movies }
    ].filter(f => f.k === "all" || f.items.length > 0)
    readonly property int filterI: Math.max(0, filters.findIndex(f => f.k === filter))
    readonly property string _filt: filters[filterI] ? filters[filterI].k : "all"
    readonly property var libRows: [
        { key: "continue", title: "Continue watching", shape: "wide", items: cont },
        { key: "library", title: "Library", shape: "banner", swap: _filt, items: (filters[filterI] ? filters[filterI].items : []).map(_libCard) },
        { key: "recs", title: "For you", shape: "poster", items: TvGuide.recItems }
    ].filter(r => r.items.length > 0)
    readonly property int libI: rows.findIndex(r => r.key === "library")
    // the focus is on the Library row's filter group (rowI === libI)
    property bool atFilter: false
    readonly property bool _hasFilter: filters.length > 1
    function setFilter(i) {
        const f = filters[Math.max(0, Math.min(filters.length - 1, i))];
        if (!f || f.k === _filt)
            return;
        filter = f.k;
        // a swapped row starts on its first card
        const next = Object.assign({}, _cols);
        delete next.library;
        _cols = next;
    }

    // every part and franchise by key, so the hero follows a refresh of the data
    readonly property var _byKey: {
        const m = {};
        for (const f of lib) {
            m[f.key] = f;
            for (const p of f.parts)
                m[p.key] = p;
        }
        for (const p of cont)
            m[p.key] = p;
        return m;
    }
    // the hero: a franchise or a part, by key ("" = the default: the show watched last)
    property string heroKey: ""
    readonly property var hero: _byKey[heroKey] || cont[0] || lib[0] || null
    readonly property bool _fr: !!hero && !!hero.franchise
    // the franchise's part shown (the parts strip's column), the one to go on with at first
    property int partCol: 0
    function _partStart() {
        // (by key: a relabelled part is a copy)
        return hero && hero.franchise && hero.cont ? Math.max(0, hero.parts.findIndex(p => p.key === hero.cont.key)) : 0;
    }
    onHeroChanged: {
        const k = hero ? hero.key : "";
        if (k !== _heroWas) {
            _heroWas = k;
            partCol = _partStart();
        }
    }
    property string _heroWas: ""
    readonly property var part: !hero ? null : hero.franchise ? hero.parts[Math.max(0, Math.min(partCol, hero.parts.length - 1))] : hero

    // the strips over the library rows: a franchise's parts, then the shown part's episodes
    readonly property var strips: {
        const s = [];
        if (!hero)
            return s;
        // (hero.parts, not _fr: that binding can lag a hero swap by one evaluation)
        if (hero.franchise && hero.parts)
            s.push({
                key: "parts:" + hero.key, title: "Seasons & movies", shape: "wide", at: _partStart(),
                items: hero.parts.map(p => Object.assign({}, p, {
                    key: "pt:" + p.key, thumb: p.banner || p.thumb, thumbNarrow: p.banner === "" && p.thumbNarrow,
                    watched: p.finished, caption: p.title, detail: p.partLabel + " · " + p.detail, progress: -1, duration: ""
                }))
            });
        if (part && (part.list || []).length > 0) {
            const eps = TvAnime.episodeCards(part);
            s.push({ key: "eps:" + part.key, title: _fr ? part.partLabel : "Episodes", shape: "wide", items: eps,
                at: Math.max(0, eps.findIndex(e => e.current)) });
        }
        return s;
    }
    readonly property var rows: strips.concat(libRows)

    // ---- navigator (see TvState.nav) ----
    // spot: hero | rows; action: the hero's pill (an index into actions); rowI: the row; each row keeps its column
    // by key (a strip starts on its current entry)
    property string spot: "hero"
    property int action: 0
    property int rowI: 0
    property var _cols: ({})
    readonly property var actions: {
        if (!part)
            return [];
        const a = ["play"];
        if (_fr)
            a.push("parts");
        else if ((part.list || []).length > 0)
            a.push("episodes");
        if (!part.finished && (part.list || []).length > 0)
            a.push("mark");
        if (TvGuide.favoriteKeyOf(part) !== "")
            a.push("heart");
        return a;
    }
    function colOf(i) {
        const r = rows[i];
        if (!r)
            return 0;
        const c = _cols[r.key] ?? r.at ?? 0;
        return Math.max(0, Math.min(r.items.length - 1, c));
    }
    // follow = false (the pointer): only the focus moves; the hero, art and strips wait for a key, wheel or click
    function _setCol(i, c, follow) {
        const r = rows[i];
        if (!r)
            return;
        const next = Object.assign({}, _cols);
        next[r.key] = Math.max(0, Math.min(r.items.length - 1, c));
        _cols = next;
        if (follow !== false)
            _follow(i);
    }
    // a step that lands on a card: the parts strip picks the part shown, a library card takes the hero
    function _follow(i) {
        const r = rows[i];
        if (!r)
            return;
        const c = colOf(i);
        if (r.key.startsWith("parts:")) {
            partCol = c;
        } else if (i >= strips.length) {
            const x = r.items[c];
            if (x && x.key !== heroKey) {
                heroKey = x.key;
                // the hero changed: its strips start on their current entries again
                const next = Object.assign({}, _cols);
                Object.keys(next).filter(k => k.startsWith("parts:") || k.startsWith("eps:")).forEach(k => delete next[k]);
                _cols = next;
            }
        }
    }
    readonly property bool keys: TvState.zone === "rows" && !TvState.page && TvState.nav === pg
    readonly property var item: {
        _cols;
        return spot === "hero" ? part : (rows[rowI] ? rows[rowI].items[colOf(rowI)] || null : null);
    }
    readonly property bool atStart: spot === "hero" && action === 0 && heroKey === "" && Object.keys(_cols).length === 0 && filter === "all"
    function toStart() {
        atFilter = false;
        filter = "all";
        spot = "hero";
        action = 0;
        rowI = 0;
        heroKey = "";
        _cols = {};
        partCol = _partStart();
    }
    // the focused row stays focused when rows come or go above it (a franchise's parts strip, an emptied row)
    property string _rowKey: ""
    onRowIChanged: {
        if (rowI !== libI)
            atFilter = false;
        _rowKey = rows[rowI] ? rows[rowI].key : "";
        _view();
    }
    onRowsChanged: {
        if (spot !== "rows")
            return;
        let i = rows.findIndex(r => r.key === _rowKey);
        // an episode strip swapped for another part's: the same place
        if (i < 0 && _rowKey.startsWith("eps:"))
            i = rows.findIndex(r => r.key.startsWith("eps:"));
        rowI = i >= 0 ? i : Math.max(0, Math.min(rowI, rows.length - 1));
        if (rows.length === 0)
            spot = "hero";
        if (rowI !== libI || !_hasFilter)
            atFilter = false;
    }
    onActionsChanged: action = Math.min(action, Math.max(0, actions.length - 1))

    function move(dir) {
        if (spot === "hero") {
            if (dir === "left")
                action = Math.max(0, action - 1);
            else if (dir === "right")
                action = Math.min(actions.length - 1, action + 1);
            else if (dir === "down") {
                if (rows.length === 0)
                    return true;
                spot = "rows";
                rowI = 0;
                atFilter = libI === 0 && _hasFilter;
            } else
                return false;
        } else if (atFilter) {
            // the filter group: Left/Right swap the Library row, Down goes into it, Up leaves for the row above
            if (dir === "left" || dir === "right")
                setFilter(filterI + (dir === "right" ? 1 : -1));
            else if (dir === "down") {
                atFilter = false;
                _follow(rowI);
            } else if (rowI > 0) {
                rowI = rowI - 1;
                _follow(rowI);
            } else
                spot = "hero";
        } else if (dir === "left" || dir === "right") {
            _setCol(rowI, colOf(rowI) + (dir === "right" ? 1 : -1));
        } else if (dir === "down") {
            if (rowI + 1 === libI && _hasFilter) {
                rowI = libI;
                atFilter = true;
            } else {
                rowI = Math.min(rows.length - 1, rowI + 1);
                _follow(rowI);
            }
        } else if (rowI === libI && _hasFilter) {
            atFilter = true;
        } else if (rowI > 0) {
            rowI = rowI - 1;
            _follow(rowI);
        } else {
            spot = "hero";
        }
        return true;
    }
    function _down(to) {
        const i = rows.findIndex(r => r.key.startsWith(to));
        if (i < 0)
            return;
        spot = "rows";
        rowI = i;
    }
    function ok() {
        if (spot === "hero") {
            switch (actions[action]) {
            case "play": TvState.act(part, null); break;
            case "parts": _down("parts:"); break;
            case "episodes": _down("eps:"); break;
            case "mark": TvState.alt(part); break;
            case "heart": {
                const k = TvGuide.favoriteKeyOf(part);
                if (k !== "") {
                    const on = TvGuide.toggleFavorite(k);
                    TvState.say(on ? "Added to favorites" : "Removed from favorites", "favorite");
                }
                break;
            }
            }
            return;
        }
        if (atFilter) {
            atFilter = false;
            _follow(rowI);
            return;
        }
        const r = rows[rowI], x = item;
        if (!r || !x)
            return;
        if (r.key.startsWith("parts:")) {
            // the part under the focus (a hovered card hasn't been shown yet)
            partCol = colOf(rowI);
            // a part with episodes: down to them; a movie plays
            if ((part.list || []).length > 0)
                _down("eps:");
            else
                TvState.act(part, null);
        } else if (r.key.startsWith("eps:")) {
            TvState.act(part, { path: x.path });
        } else if (r.key === "continue") {
            TvState.act(_byKey[x.key] || x, null);
        } else if (r.key === "recs") {
            TvState.act(x, null);
        } else {
            // a Library card opens the show's details page (a franchise: its parts as tabs over the episodes)
            TvState.openAnime(_byKey[x.key] || x);
        }
    }
    function skipFocusedRec() {
        const r = rows[rowI], x = item;
        if (spot !== "rows" || !r || r.key !== "recs" || !x)
            return false;
        TvGuide.skipRec(x);
        return true;
    }
    // the pointer takes a spot (hover), or takes it and presses OK (click); i = the pill, or the row's column
    function point(s, r, i, press) {
        if (TvState.page)
            return;
        if (!press && !TvState.pointerLive())
            return;
        if (s === "hero") {
            spot = "hero";
            action = i;
        } else if (s === "filter") {
            rowI = libI;
            spot = "rows";
            atFilter = true;
            if (press)
                setFilter(i);
            TvState.zone = "rows";
            return;
        } else {
            rowI = r;
            spot = "rows";
            atFilter = false;
            // hover moves only the focus look (nothing in the layout may move under a resting pointer); a click's
            // ok() then shows or plays what was clicked
            _setCol(r, i, false);
        }
        TvState.zone = "rows";
        if (press) {
            ok();
            // a click may move the stack (hover never does): show the row the click led to, as a key would
            viewRow = spot === "rows" ? rowI : 0;
        }
    }

    // a click on a row peeking as its label: the stack moves to it (a click may move things; hover never does)
    function goRow(i) {
        if (TvState.page || !rows[i])
            return;
        spot = "rows";
        rowI = i;
        atFilter = i === libI && _hasFilter;
        if (!atFilter)
            _follow(i);
        viewRow = i;
        TvState.zone = "rows";
    }

    // ---- pictures: the shown part's still and its episodes' frames, asked for once the focus rests a moment ----
    Timer {
        id: askPics
        interval: 180
        onTriggered: {
            TvAnime.wantStill(pg.part);
            if (pg.strips.some(s => s.key.startsWith("eps:")))
                TvAnime.wantFrames(pg.part);
        }
    }
    // stills made ahead for what the hero shows first: the shows being watched, each franchise's part to go on with
    property bool _warmed: false
    function _warm() {
        if (_warmed || lib.length === 0)
            return;
        _warmed = true;
        TvAnime.warmStills(cont.concat(lib.map(f => f.cont)));
    }
    onLibChanged: Qt.callLater(_warm)
    Component.onCompleted: {
        askPics.restart();
        Qt.callLater(_warm);
    }

    // ---- the backdrop's art: the still, else (after a short wait for it) the banner or the shared art ----
    readonly property string _still: TvAnime.stillOf(part)
    property var art: null
    property string _artFor: ""
    function _pickArt(waited) {
        const p = part;
        if (!p) {
            art = null;
            return;
        }
        const s = TvAnime.stillOf(p);
        if (s !== "") {
            art = { backdrop: s, backdropWide: true, backdropKick: 1.06 };
        } else if (waited || TvAnime.stills[TvAnime.stillKey(p.stillPath, p.stillAt)] === "" || _artFor === "") {
            art = p.banner !== "" ? { backdrop: p.banner, backdropWide: true, backdropKick: 1.06 }
                : Object.assign({}, p, { backdropKick: 1.06 });
        } else {
            // keep the old picture a moment: the still may be there in time, and one cut beats two
            stillWait.restart();
            return;
        }
        _artFor = p.key;
    }
    Timer {
        id: stillWait
        interval: 900
        onTriggered: pg._pickArt(true)
    }
    onPartChanged: {
        askPics.restart();
        _pickArt(false);
    }
    on_StillChanged: if (_still !== "") _pickArt(false)

    // ---- layout: the stack follows the focus while keys drive; under the pointer it holds (TvRowsPage) ----
    property int viewRow: 0
    function _view() {
        if (TvState.pointerMode)
            return;
        viewRow = spot === "rows" ? rowI : 0;
    }
    onSpotChanged: {
        if (spot === "hero")
            atFilter = false;
        _view();
    }
    Connections {
        target: TvState
        function onPointerModeChanged() { pg._view(); }
    }
    readonly property bool compact: spot === "rows" && viewRow > 0

    // ---- the hero text, on the left ----
    Item {
        id: heroText
        x: TvMetrics.safeX
        width: Math.round(pg.width * 0.5) - TvMetrics.safeX
        height: col.height
        // (while the focus is in Continue or Library the focused card names the show, and hover never swaps the hero)
        opacity: pg.backdropDeep ? 0 : 1
        Behavior on opacity { Fade { speed: "default" } }
        visible: !!pg.hero && opacity > 0.01
        readonly property var it: pg.hero || ({})
        readonly property var pt: pg.part || ({})

        SpringValue {
            id: ypos
            target: pg.compact ? TvMetrics.pinY - TvMetrics.compactGap - col.height : 196
            stiffness: 380
            ratio: 0.8
            epsilon: 0.3
        }
        y: ypos.value
        readonly property real _small: Typography.size("headlineLarge") / Typography.size("displayLarge")
        SpringValue {
            id: tscale
            target: pg.compact ? heroText._small : 1
            stiffness: 380
            ratio: 0.8
            epsilon: 0.002
        }

        Column {
            id: col
            width: heroText.width

            // the Japanese title, large, in Zen Maru
            Item {
                width: parent.width
                height: title.height * tscale.value
                Appear { shown: pg.enter; delay: 0; lift: 12; from: 1; frameSpring: true }
                SwapText {
                    id: title
                    width: heroText.width
                    transformOrigin: Item.TopLeft
                    scale: tscale.value
                    role: "displayLarge"
                    emphasized: true
                    jp: !!heroText.it.jp
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    value: heroText.it.title || ""
                }
            }
            // the romaji, then the meta line
            Collapse {
                width: parent.width
                open: !pg.compact
                frameSpring: true
                gap: 8
                Item {
                    implicitHeight: names.implicitHeight
                    Appear { shown: pg.enter; delay: 40; lift: 12; from: 1; frameSpring: true }
                    Column {
                        id: names
                        width: parent.width
                        spacing: 6
                        SwapText {
                            width: parent.width
                            visible: value !== ""
                            role: "titleLarge"
                            color: Colors.on_surface
                            elide: Text.ElideRight
                            value: heroText.it.romaji || ""
                        }
                        SwapText {
                            width: parent.width
                            role: "titleMedium"
                            color: Colors.on_surface_variant
                            elide: Text.ElideRight
                            // a part: year · format · episodes (where you are has its own line below)
                            value: (pg._fr ? heroText.it.meta || [] : heroText.it.pills || []).join(" · ")
                        }
                    }
                }
            }
            // where you are: the part (in a franchise), the episode, its wavy progress
            Collapse {
                width: parent.width
                open: !pg.compact
                frameSpring: true
                gap: 20
                Item {
                    implicitHeight: where.implicitHeight
                    Appear { shown: pg.enter; delay: 80; lift: 12; from: 1; frameSpring: true }
                    Column {
                        id: where
                        width: parent.width
                        spacing: 10
                        SwapText {
                            width: parent.width
                            role: "titleMedium"
                            emphasized: true
                            color: TvState.accent
                            elide: Text.ElideRight
                            value: (pg._fr ? heroText.pt.partLabel + " · " : "") + (heroText.pt.finished ? "Watched" : heroText.pt.detail || "")
                        }
                        Item {
                            width: 1
                            height: 16
                            visible: (heroText.pt.progress ?? -1) > 0
                            WavyProgress {
                                width: 360
                                height: 16
                                value: Math.max(0, heroText.pt.progress ?? 0)
                                activeColor: TvState.accent
                            }
                        }
                    }
                }
            }
            Collapse {
                id: pills
                width: parent.width
                open: !pg.compact
                frameSpring: true
                gap: 28
                // clip only while folding: a focused pill grows 1.1 from its centre and lifts past the edges
                clip: pills.reveal < 0.999
                Item {
                    implicitHeight: 56
                    Appear { shown: pg.enter; delay: 120; lift: 12; from: 1; frameSpring: true }
                    Row {
                        spacing: 24
                        Repeater {
                            model: pg.actions
                            TvPill {
                                required property string modelData
                                required property int index
                                readonly property bool _hearted: modelData === "heart" && TvGuide.itemFavorite(heroText.it)
                                filled: modelData === "play"
                                active: _hearted
                                icon: modelData === "play" ? heroText.pt.primaryIcon || "play_arrow"
                                    : modelData === "mark" ? "check"
                                    : modelData === "heart" ? "favorite" : ""
                                iconFilled: modelData === "heart" ? _hearted : true
                                text: modelData === "play" ? heroText.pt.primary || "Play"
                                    : modelData === "parts" ? "Seasons & movies"
                                    : modelData === "episodes" ? "Episodes"
                                    : modelData === "heart" ? (_hearted ? "Favorited" : "Favorite")
                                    : "Mark watched"
                                focused: pg.keys && pg.spot === "hero" && pg.action === index
                                pressed: focused && TvState.pressing
                                onHovered: pg.point("hero", 0, index, false)
                                onClicked: pg.point("hero", 0, index, true)
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- nothing in the library ----
    Column {
        x: TvMetrics.safeX
        y: TvMetrics.heroTop
        spacing: 24
        visible: !pg.hero
        Appear { shown: !pg.hero && pg.enter; lift: 16; frameSpring: true }
        ShapeBadge {
            width: 96
            height: 96
            shapeRest: "cookie9"
            color: TvState.accentContainer
            Icon {
                anchors.centerIn: parent
                name: "movie"
                size: 40
                color: TvState.onAccentContainer
            }
        }
        StyledText {
            role: "headlineLarge"
            emphasized: true
            text: TvAnime.loaded ? "No anime in the library yet" : "Looking for anime…"
        }
    }

    // ---- the rows ----
    Column {
        id: stack
        width: parent.width
        spacing: TvMetrics.rowGap

        readonly property Item focusedRow: rep.count > 0 ? rep.itemAt(Math.min(rep.count - 1, pg.viewRow)) : null
        readonly property bool _pinRecs: !!pg.rows[pg.viewRow] && pg.rows[pg.viewRow].key === "recs"
        SpringValue {
            id: pin
            target: (stack._pinRecs ? 540 : TvMetrics.pinY) - (stack.focusedRow ? stack.focusedRow.y : 0)
            stiffness: 380
            ratio: 0.85
            epsilon: 0.3
        }
        y: pin.value

        // keyed: a new hero swaps only its strips (they rise in), the library rows stay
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
                readonly property var rowData: rowModel.byKey[key] || ({ title: "", shape: "wide", items: [] })
                readonly property bool isRecs: key === "recs"
                width: stack.width
                height: isRecs ? recR.height : r.height
                Appear { shown: pg.enter; delay: 160 + 60 * Math.min(wrap.index, 4); lift: 24; from: 1; frameSpring: true }

                // the pinned row shows its cards, the one under it only its label, the rest nothing
                readonly property bool pinned: index === pg.viewRow
                readonly property bool peek: index === pg.viewRow + 1
                TvRow {
                    id: r
                    visible: !wrap.isRecs
                    width: parent.width
                    rowData: wrap.isRecs ? ({ title: "", shape: "wide", items: [] }) : wrap.rowData
                    index: wrap.index
                    hosted: true
                    // the filter group (48 px, centred on the label) and the focused card's 1.1 growth keep clear
                    headExtra: wrap.key === "library" && pg._hasFilter
                        ? Math.ceil((48 - Typography.lineHeight("titleLarge")) / 2 + TvMetrics.card("banner").h * (TvMetrics.focusScale - 1) / 2) : 0
                    focused: !wrap.isRecs && pg.keys && pg.spot === "rows" && pg.rowI === wrap.index && !pg.atFilter
                    col: { pg._cols; pg.rows; return pg.colOf(wrap.index); }
                    pressed: TvState.pressing
                    follow: !TvState.pointerMode
                    opacity: wrap.pinned ? 1 : wrap.peek ? TvMetrics.rowBelow : 0
                    Behavior on opacity { Fade { speed: "default" } }
                    cardsOpacity: wrap.pinned ? 1 : 0
                    // a row faded out above the pinned one takes no pointer (clicks reach the hero under it)
                    enabled: !wrap.isRecs && opacity > 0.5
                    onCardHovered: c => pg.point("rows", wrap.index, c, false)
                    onCardClicked: c => pg.point("rows", wrap.index, c, true)
                    onCardSkipped: c => {
                        const x = wrap.rowData && wrap.rowData.items ? wrap.rowData.items[c] : null;
                        if (x)
                            TvGuide.skipRec(x);
                    }
                }
                TvRecRow {
                    id: recR
                    visible: wrap.isRecs
                    width: parent.width
                    rowData: wrap.isRecs ? wrap.rowData : ({ title: "", shape: "poster", items: [] })
                    index: wrap.index
                    hosted: true
                    focused: wrap.isRecs && pg.keys && pg.spot === "rows" && pg.rowI === wrap.index && !pg.atFilter
                    col: { pg._cols; pg.rows; return pg.colOf(wrap.index); }
                    pressed: TvState.pressing
                    follow: !TvState.pointerMode
                    opacity: wrap.pinned ? 1 : wrap.peek ? TvMetrics.rowBelow : 0
                    Behavior on opacity { Fade { speed: "default" } }
                    cardsOpacity: wrap.pinned ? 1 : 0
                    enabled: wrap.isRecs && opacity > 0.5
                    onCardHovered: c => pg.point("rows", wrap.index, c, false)
                    onCardClicked: c => pg.point("rows", wrap.index, c, true)
                    onCardSkipped: c => {
                        const x = wrap.rowData && wrap.rowData.items ? wrap.rowData.items[c] : null;
                        if (x)
                            TvGuide.skipRec(x);
                    }
                }
                // a peeking row's label takes a click
                MouseArea {
                    x: TvMetrics.safeX
                    width: wrap.isRecs ? recR.labelWidth : r.labelWidth
                    height: wrap.isRecs ? 44 : Typography.lineHeight("titleLarge")
                    visible: wrap.peek
                    cursorShape: Qt.PointingHandCursor
                    onClicked: pg.goRow(wrap.index)
                }
                // the Library row's filter, a connected button group by its label; focused, it grows from its left end
                Loader {
                    active: wrap.key === "library" && pg._hasFilter
                    x: TvMetrics.safeX + r.labelWidth + 32
                    y: Math.round((Typography.lineHeight("titleLarge") - 48) / 2)
                    sourceComponent: Component {
                        Row {
                            id: group
                            readonly property bool focusedHere: pg.keys && pg.spot === "rows" && pg.atFilter
                            spacing: 2
                            opacity: wrap.pinned ? (focusedHere ? 1 : 0.8) : 0
                            visible: opacity > 0.01
                            enabled: wrap.pinned
                            Behavior on opacity { Fade { speed: "default" } }
                            transformOrigin: Item.Left
                            scale: grow.value
                            SpringValue {
                                id: grow
                                target: group.focusedHere ? (TvState.pressing ? TvMetrics.pressScale : TvMetrics.focusScale) : 1
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.0005
                            }
                            Repeater {
                                model: pg.filters
                                ConnectedButton {
                                    required property var modelData
                                    required property int index
                                    height: 48
                                    position: pg.filters.length === 1 ? "only" : index === 0 ? "first" : index === pg.filters.length - 1 ? "last" : "middle"
                                    text: modelData.t
                                    selected: pg.filterI === index
                                    tone: selected && group.focusedHere ? "primary" : "tonal"
                                    onHoveredChanged: if (hovered) pg.point("filter", 0, index, false)
                                    onClicked: pg.point("filter", 0, index, true)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
