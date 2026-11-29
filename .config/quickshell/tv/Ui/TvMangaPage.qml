import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Manga's own page (R3, plan tv-tabs-own-character.md): a reading room. Over the blurred wallpaper with a warm
// wash of the tab's role rising from the floor, top to bottom:
// - the hero: the open two-page spread you stopped on, sharp and large (TvManga.bigSpread; the cover stands in
//   until the pages are in), its series title set vertically beside it when it is Japanese (TvTategaki), and on
//   the left the volume, "p. 84 / 192" in big rolling digits, the wavy progress, Continue + Volumes pills
//   (Volumes = down to that series' shelf, on the volume shown);
// - the Continue reading shelf: every volume being read, as covers standing on a plank (TvRow shape "shelf";
//   focus pulls a book out and tips it towards you); the hero follows the book focused here;
// - one shelf per series with all its volumes (TvManga.shelves, the series read last first; focus starts on the
//   volume to read next). Going down a shelf scrolls the room up by one (the hero fades away).
// No details page: OK on a book opens the main shell's reader on it (TvState.read).
// The page is its own navigator (TvState.nav). Entrance: the spread settles, the title and text rise, the shelves
// slide in from the right.
Item {
    id: pg

    // the page contract (TvSection)
    property string section: "manga"
    property var heroItem: null
    property bool enter: true
    readonly property bool backdrop: false
    readonly property var nav: pg

    // ---- data ----
    readonly property var cont: TvManga.continueItems
    readonly property var contRow: ({ key: "continue", title: "Continue reading", shape: "shelf", items: cont, at: 0 })
    // the shelves top to bottom
    readonly property var shelves: (cont.length > 0 ? [contRow] : []).concat(TvManga.shelves)
    // the hero shows the Continue book focused last (the newest one at first)
    property int heroCol: 0
    readonly property var heroIt: cont[Math.min(heroCol, cont.length - 1)] || null

    // ---- navigator (see TvState.nav) ----
    // spot: hero | rows; action: the hero's pill (0 Continue, 1 Volumes); rowI: the shelf; each shelf keeps its
    // column by key (a series shelf starts on the volume to read next)
    property string spot: "hero"
    property int action: 0
    property int rowI: 0
    property var _cols: ({})
    function colOf(i) {
        const r = shelves[i];
        if (!r)
            return 0;
        const c = _cols[r.key] ?? r.at ?? 0;
        return Math.max(0, Math.min(r.items.length - 1, c));
    }
    function _setCol(i, c) {
        const r = shelves[i];
        if (!r)
            return;
        const next = Object.assign({}, _cols);
        next[r.key] = Math.max(0, Math.min(r.items.length - 1, c));
        _cols = next;
        if (r.key === "continue")
            heroCol = next[r.key];
    }
    readonly property string _first: heroIt || shelves.length === 0 ? "hero" : "rows"
    readonly property bool keys: TvState.zone === "rows" && !TvState.page && TvState.nav === pg
    readonly property var item: {
        _cols;
        return spot === "hero" ? heroIt : (shelves[rowI] ? shelves[rowI].items[colOf(rowI)] || null : null);
    }
    readonly property bool atStart: spot === _first && action === 0 && rowI === 0 && Object.keys(_cols).length === 0
    function toStart() {
        spot = _first;
        action = 0;
        rowI = 0;
        _cols = {};
        heroCol = 0;
        _touched = false;
    }
    // untouched since the page opened: the focus follows the data as it arrives; a spot whose data went away hands on
    property bool _touched: false
    on_FirstChanged: if (!_touched || spot === "hero" && !heroIt) toStart()
    // the focused shelf stays focused when shelves come or go above it (the Continue shelf, a re-sorted series)
    property string _rowKey: ""
    onRowIChanged: {
        _rowKey = shelves[rowI] ? shelves[rowI].key : "";
        _view();
    }
    onShelvesChanged: {
        const i = shelves.findIndex(r => r.key === _rowKey);
        rowI = i >= 0 ? i : Math.max(0, Math.min(rowI, shelves.length - 1));
        if (spot === "rows" && shelves.length === 0)
            spot = "hero";
        _tryJump();
    }

    // the series' shelf, on one volume (the hero's Volumes pill; Home's, through TvState.mangaJump)
    property var _jump: null
    function showSeries(series, vol) {
        _jump = { series: series, volume: vol };
        _tryJump();
    }
    function _tryJump() {
        if (!_jump)
            return;
        const i = shelves.findIndex(r => r.series === _jump.series);
        if (i < 0)
            return;
        const c = shelves[i].items.findIndex(x => x.volume === _jump.volume);
        _jump = null;
        _touched = true;
        _setCol(i, c >= 0 ? c : shelves[i].at);
        rowI = i;
        spot = "rows";
        TvState.zone = "rows";
    }
    Connections {
        target: TvState
        function onMangaJumpChanged() { pg._takeJump(); }
    }
    function _takeJump() {
        const j = TvState.mangaJump;
        if (!j)
            return;
        TvState.mangaJump = null;
        showSeries(j.series, j.volume);
    }
    Component.onCompleted: _takeJump()

    function move(dir) {
        _touched = true;
        if (spot === "hero") {
            if (dir === "left")
                action = 0;
            else if (dir === "right")
                action = 1;
            else if (dir === "down") {
                if (shelves.length > 0) {
                    spot = "rows";
                    rowI = 0;
                    if (shelves[0].key === "continue")
                        _setCol(0, heroCol);
                }
            } else
                return false;
        } else if (dir === "left" || dir === "right") {
            _setCol(rowI, colOf(rowI) + (dir === "right" ? 1 : -1));
        } else if (dir === "down") {
            rowI = Math.min(shelves.length - 1, rowI + 1);
        } else if (rowI > 0) {
            rowI = rowI - 1;
        } else if (heroIt) {
            spot = "hero";
            action = 0;
        } else {
            return false;
        }
        return true;
    }
    function ok() {
        if (spot === "hero") {
            if (!heroIt)
                return;
            if (action === 0)
                TvState.act(heroIt, null);
            else
                showSeries(heroIt.series, heroIt.volume);
        } else if (item) {
            TvState.act(item, null);
        }
    }
    // the pointer takes a spot (hover), or takes it and presses OK (click); i = the pill, or the shelf's column
    function point(s, r, i, press) {
        if (TvState.page)
            return;
        if (!press && !TvState.pointerLive())
            return;
        _touched = true;
        if (s === "hero") {
            spot = "hero";
            action = i;
        } else {
            _setCol(r, i);
            rowI = r;
            spot = "rows";
        }
        TvState.zone = "rows";
        if (press) {
            ok();
            viewRow = spot === "rows" ? rowI : 0;
        }
    }

    // ---- layout ----
    readonly property int _heroTop: 124
    readonly property int _spreadH: 452
    readonly property int _shelfTop: 632
    readonly property int _shelfPitch: 404
    // the room follows the focus while keys drive; under the pointer it holds (hover never scrolls it), and a
    // click moves it as a key would
    property int viewRow: 0
    function _view() {
        if (!TvState.pointerMode)
            viewRow = spot === "rows" ? rowI : 0;
    }
    onSpotChanged: _view()
    Connections {
        target: TvState
        function onPointerModeChanged() { pg._view(); }
    }
    // going down the shelves scrolls the room up, one shelf per step (the focused one sits where the first stood)
    SpringValue {
        id: roomY
        target: -pg.viewRow * pg._shelfPitch
        stiffness: 380
        ratio: 0.85
        epsilon: 0.3
    }

    Item {
        id: room
        width: pg.width
        height: pg.height
        y: roomY.value

        // ---- the hero ----
        Item {
            id: hero
            width: pg.width
            height: pg._shelfTop
            // fades as the room scrolls it away
            opacity: Math.max(0, 1 + roomY.value / (pg._shelfPitch * 0.6))
            visible: opacity > 0.01

            // the item on screen: a new one waits for the spread's fade-out
            property var hi: pg.heroIt
            property real swapK: 1
            Connections {
                target: pg
                function onHeroItChanged() {
                    if (!hero.hi || !pg.heroIt || hero.hi.volume !== pg.heroIt.volume)
                        heroSwap.restart();
                    else
                        hero.hi = pg.heroIt;
                }
            }
            SequentialAnimation {
                id: heroSwap
                NumberAnimation { target: hero; property: "swapK"; to: 0; duration: Motion.expressiveFastEffectsDuration; easing.type: Easing.OutCubic }
                ScriptAction { script: hero.hi = pg.heroIt }
                NumberAnimation { target: hero; property: "swapK"; to: 1; duration: Motion.expressiveDefaultEffectsDuration; easing.type: Easing.OutCubic }
            }
            readonly property var it: hi || ({})
            readonly property var big: TvManga.bigSpread(hi)
            readonly property real _sum: big ? (big.aspects || []).reduce((x, y) => x + y, 0) || 1.4 : 1.4
            // the Japanese head of the title ("東方茨歌仙 -Wild and Horned Hermit." → 東方茨歌仙): Latin set
            // sideways letter by letter reads badly, so the vertical title keeps only that
            readonly property string _jpTitle: {
                const t = hi && hi.jp ? hi.title || "" : "";
                const cut = t.search(/\s*[-–:|(\[]?\s*[A-Za-z]{2}/);
                return (cut < 0 ? t : t.slice(0, cut)).replace(/[\s\-–:|]+$/, "");
            }
            readonly property bool _tate: _jpTitle !== ""

            // the vertical series title, right of the spread (Japanese titles only)
            TvTategaki {
                id: tate
                x: spreadBox.x + spreadBox.width + 40
                y: pg._heroTop + 8
                width: implicitWidth
                height: implicitHeight
                visible: hero._tate
                text: hero._jpTitle
                role: "displaySmall"
                maxRows: Math.floor((pg._spreadH - 16) / cell)
                Appear { shown: pg.enter; delay: 160; lift: 16; from: 1; frameSpring: true }
            }

            // the open spread (the cover stands in until its pages are in)
            Item {
                id: spreadBox
                readonly property real _w: Math.min(980, Math.round(pg._spreadH * hero._sum))
                width: _w
                height: pg._spreadH
                // the spread and its vertical title as one group, centred right of the text column
                readonly property real _groupW: width + (hero._tate ? 40 + tate.width : 0)
                readonly property real _left: TvMetrics.safeX + 600
                x: Math.max(_left, _left + (pg.width - TvMetrics.safeX - _left - _groupW) / 2)
                y: pg._heroTop
                visible: !!hero.hi
                opacity: hero.swapK
                Appear { shown: pg.enter; delay: 40; lift: 0; from: 0.96; frameSpring: true }

                Elevation {
                    anchors.fill: parent
                    level: 3
                    radius: Motion.shapeLarge
                }
                ClippingRectangle {
                    id: pagesClip
                    anchors.fill: parent
                    radius: Motion.shapeLarge
                    color: Colors.surface_container_high

                    // the cover, centred, while the pages load (or for a volume with none to show)
                    Image {
                        anchors.centerIn: parent
                        height: parent.height
                        width: height * 0.7
                        source: hero.it.thumb || ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize.height: 720
                        opacity: !pagesRow.ready && status === Image.Ready ? 1 : 0
                        Behavior on opacity { Fade { speed: "default" } }
                    }
                    Row {
                        id: pagesRow
                        readonly property var pages: hero.big ? hero.big.pages : []
                        property int _loaded: 0
                        readonly property bool ready: pages.length > 0 && _loaded >= pages.length
                        onPagesChanged: _loaded = 0
                        anchors.centerIn: parent
                        height: parent.height
                        opacity: ready ? 1 : 0
                        Behavior on opacity { Fade { speed: "default" } }
                        Repeater {
                            model: pagesRow.pages
                            Image {
                                required property string modelData
                                required property int index
                                height: pagesRow.height
                                width: Math.round(height * ((hero.big.aspects || [])[index] || 0.7))
                                source: modelData
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true
                                mipmap: true
                                onStatusChanged: if (status === Image.Ready) pagesRow._loaded++
                                Component.onCompleted: if (status === Image.Ready) pagesRow._loaded++
                            }
                        }
                    }
                    // the gutter between the two pages: a crisp flat tonal fold line
                    Rectangle {
                        visible: pagesRow.ready && pagesRow.pages.length > 1
                        readonly property real at: pagesRow.x + Math.round(pagesRow.height * ((hero.big ? hero.big.aspects : [])[0] || 0.7))
                        x: at - width / 2
                        width: 2
                        height: parent.height
                        color: Qt.alpha(Colors.scrim, 0.28)
                    }
                }
            }

            // the text column on the left
            Column {
                id: heroText
                x: TvMetrics.safeX
                width: Math.max(360, spreadBox.x - TvMetrics.safeX - 56)
                anchors.bottom: spreadBox.bottom
                spacing: 10
                visible: !!hero.hi
                Appear { shown: pg.enter; delay: 100; lift: 16; from: 1; frameSpring: true }

                SwapText {
                    role: "titleMedium"
                    emphasized: true
                    color: TvState.accent
                    value: "Where you left off"
                }
                // the series title here when it isn't set vertically
                SwapText {
                    visible: !hero._tate
                    width: parent.width
                    role: "displaySmall"
                    emphasized: true
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    value: hero.it.title || ""
                }
                SwapText {
                    width: parent.width
                    role: hero._tate ? "headlineMedium" : "titleLarge"
                    emphasized: hero._tate
                    jp: !!hero.it.jp
                    color: hero._tate ? Colors.on_surface : Colors.on_surface_variant
                    elide: Text.ElideRight
                    value: hero.it.volTitle || ""
                }
                Item { width: 1; height: 8 }
                // p. 84 / 192
                Row {
                    spacing: 12
                    StyledText {
                        anchors.baseline: pageNo.bottom
                        anchors.baselineOffset: -14
                        role: "titleLarge"
                        color: Colors.on_surface_variant
                        text: "p."
                    }
                    RollingDigits {
                        id: pageNo
                        role: "displayLarge"
                        preset: "clock"
                        text: String((hero.it.page ?? 0) + 1)
                    }
                    StyledText {
                        anchors.baseline: pageNo.bottom
                        anchors.baselineOffset: -14
                        role: "headlineSmall"
                        preset: "clock"
                        color: Colors.on_surface_variant
                        text: "/ " + (hero.it.pages || 0)
                    }
                }
                Item {
                    width: 1
                    height: 16
                    WavyProgress {
                        width: Math.min(420, heroText.width)
                        height: 16
                        value: Math.max(0, hero.it.progress ?? 0)
                        activeColor: TvState.accent
                    }
                }
                Item { width: 1; height: 16 }
                Row {
                    spacing: 24
                    TvPill {
                        filled: true
                        icon: "menu_book"
                        text: "Continue"
                        focused: pg.keys && pg.spot === "hero" && pg.action === 0
                        pressed: focused && TvState.pressing
                        onHovered: pg.point("hero", 0, 0, false)
                        onClicked: pg.point("hero", 0, 0, true)
                    }
                    TvPill {
                        filled: false
                        text: "Volumes"
                        focused: pg.keys && pg.spot === "hero" && pg.action === 1
                        pressed: focused && TvState.pressing
                        onHovered: pg.point("hero", 0, 1, false)
                        onClicked: pg.point("hero", 0, 1, true)
                    }
                }
            }

            // nothing open: a calm shape and one sentence where the spread would be
            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                y: pg._heroTop + 120
                spacing: 20
                visible: !hero.hi
                Appear { shown: pg.enter && !hero.hi; delay: 60; lift: 16; from: 0.96; frameSpring: true }
                ShapeBadge {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 112
                    height: 112
                    shapeRest: "cookie9"
                    color: TvState.accentContainer
                    Icon {
                        anchors.centerIn: parent
                        name: "menu_book"
                        size: 48
                        color: TvState.onAccentContainer
                    }
                }
                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    role: "headlineSmall"
                    emphasized: true
                    text: TvManga.loaded ? (pg.shelves.length > 0 ? "No volume open right now" : "No manga in the library yet") : "Looking for manga…"
                }
                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: TvManga.loaded && pg.shelves.length > 0
                    role: "titleMedium"
                    color: Colors.on_surface_variant
                    text: "Pick one from the shelf"
                }
            }
        }

        // ---- the shelves: they slide in from the right, one after the other ----
        // a shelf is built once the focus comes within two of it (a library of many series stays cheap)
        property int _reach: 2
        Connections {
            target: pg
            function onRowIChanged() { room._reach = Math.max(room._reach, pg.rowI + 2); }
        }
        Repeater {
            model: KeyedModel {
                id: shelfModel
                values: pg.shelves
            }
            Item {
                id: shelf
                required property string key
                required property int index
                readonly property var rowData: shelfModel.byKey[key] || ({ title: "", shape: "shelf", items: [] })
                readonly property bool _focus: pg.keys && pg.spot === "rows" && pg.rowI === index
                y: pg._shelfTop + index * pg._shelfPitch
                width: pg.width
                height: pg._shelfPitch
                // the shelves scrolled away above the one over the focus fade out (they'd run under the top bar)
                visible: index <= room._reach && opacity > 0.01
                opacity: (index < pg.viewRow - 1 ? 0 : 1) * (1 - slideIn.value / 480)
                Behavior on opacity { Fade { speed: "default" } }
                transform: Translate { x: slideIn.value }
                SpringValue {
                    id: slideIn
                    stiffness: 380
                    ratio: 0.85
                    epsilon: 0.3
                }
                Timer {
                    id: slideWait
                    interval: 160 + 80 * Math.min(shelf.index, 3)
                    onTriggered: slideIn.target = 0
                }
                function replay() {
                    slideIn.jump(240);
                    slideWait.restart();
                }
                Component.onCompleted: if (pg.enter) replay()
                Connections {
                    target: pg
                    function onEnterChanged() { if (pg.enter) shelf.replay(); }
                }

                Loader {
                    width: parent.width
                    active: shelf.index <= room._reach
                    sourceComponent: TvRow {
                        width: shelf.width
                        rowData: shelf.rowData
                        hosted: true
                        focused: shelf._focus
                        col: { pg._cols; return pg.colOf(shelf.index); }
                        pressed: TvState.pressing
                        follow: !TvState.pointerMode
                        opacity: focused || pg.spot === "hero" && shelf.index === 0 ? 1 : TvMetrics.rowBelow
                        Behavior on opacity { Fade { speed: "default" } }
                        onCardHovered: c => pg.point("rows", shelf.index, c, false)
                        onCardClicked: c => pg.point("rows", shelf.index, c, true)
                    }
                }
            }
        }
    }
}
