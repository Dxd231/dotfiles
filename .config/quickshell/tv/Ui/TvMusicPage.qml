import QtQuick
import qs
import qs.Components
import qs.Services

// The Music tab's own page (R5, plan continue-distributed-harp.md; Google TV's content-first hero over shelves).
// The hero is the song playing on TV's own Spotify (TvMusic over Soloist): the cover (a rounded square; a record's
// circle while the keys are on it, the one shape here that means something), title (Zen Maru when Japanese), artist · album · where it plays from, a wavy
// progress stepped once a second, and the transport: previous · Play/Pause (filled) · next, Like, Queue, Lyrics
// (both open the now-playing page). With the keys on a shelf the hero previews the focused card instead (its art in
// the card's shape, title, meta pills); it follows keys, wheel and clicks only, never hover. Shelves: Recently
// played, Playlists, Albums, Your top artists (circles), Liked songs; the focused shelf's
// label is pinned under the hero, shelves above it fade out. OK on a song plays it, on a list or an artist opens its
// details. The backdrop is the hero's art, soft (blurred, darkened).
Item {
    id: pg

    // the page contract (TvSection)
    property string section: "music"
    property var heroItem: null
    property bool enter: true
    readonly property var nav: pg

    // ---- data ----
    readonly property var rows: TvData.rows("music")
    readonly property var player: TvMusic.player
    readonly property bool has: TvMusic.hasTrack
    readonly property bool playing: TvMusic.playing
    // nothing on Spotify's player: the last song played, one OK away
    readonly property var last: TvMusic.recent[0] || null
    readonly property bool liked: has && TvMusic.likedSet[Soloist.trackUri] === true
    Component.onCompleted: {
        if (Soloist.trackUri)
            TvMusic.checkLiked([Soloist.trackUri]);
        _follow(true);
    }

    // ---- navigator (TvState.nav) ----
    // spot: hero (act = the transport pill) | rows (row, its column in cols)
    property string spot: "hero"
    readonly property var acts: has ? ["prev", "play", "next", "like", "queue", "lyrics", "search"]
        : last ? ["play", "search"] : ["search"]
    property int act: 1
    readonly property int _play: Math.max(0, acts.indexOf("play"))
    property int row: 0
    property var cols: ({})
    readonly property int col: Math.min(cols[row] || 0, Math.max(0, (rows[row] ? rows[row].items.length : 1) - 1))
    readonly property bool keys: TvState.zone === "rows" && !TvState.page && TvState.nav === pg
    readonly property var item: spot === "rows" && rows[row] ? rows[row].items[col] || null : null
    readonly property bool atStart: spot === (acts.length ? "hero" : "rows") && (spot === "rows" ? row === 0 && col === 0 : act === _play)
    function toStart() {
        spot = acts.length ? "hero" : "rows";
        act = _play;
        row = 0;
        cols = {};
        _follow(true);
    }
    onActsChanged: act = Math.min(act, Math.max(0, acts.length - 1))
    onRowsChanged: if (spot === "rows" && rows.length === 0) toStart()
    function _setCol(c) {
        const next = Object.assign({}, cols);
        next[row] = c;
        cols = next;
    }
    function move(dir) {
        if (spot === "hero") {
            if (dir === "left")
                act = Math.max(0, act - 1);
            else if (dir === "right")
                act = Math.min(acts.length - 1, act + 1);
            else if (dir === "down" && rows.length > 0)
                spot = "rows";
            else if (dir === "up")
                return false;
        } else {
            const n = rows[row] ? rows[row].items.length : 0;
            if (dir === "left")
                _setCol(Math.max(0, col - 1));
            else if (dir === "right")
                _setCol(Math.min(n - 1, col + 1));
            else if (dir === "down")
                row = Math.min(rows.length - 1, row + 1);
            else if (dir === "up") {
                if (row > 0)
                    row--;
                else if (acts.length)
                    spot = "hero";
                else
                    return false;
            }
        }
        _follow(true);
        return true;
    }
    function ok() {
        if (spot === "hero")
            heroAct(acts[act]);
        else if (item)
            _open(item);
    }
    function heroAct(a) {
        switch (a) {
        case "prev": TvMusic.prev(); break;
        case "next": TvMusic.next(); break;
        case "play": TvMusic.toggle(); break;
        case "like":
            TvMusic.setLiked(Soloist.trackUri, !liked, ok => {
                if (!ok)
                    TvState.say("Spotify didn't answer", "error");
            });
            break;
        case "queue": TvState.openMusicNow("queue"); break;
        case "lyrics": TvState.openMusicNow("lyrics"); break;
        case "search": TvState.openSearch("", "spotify"); break;
        }
    }
    // a song plays at once (from its album, or Liked from it on); a list or an artist opens its details
    function _open(it) {
        if (it.uri && !it.artist && it.uri.startsWith("spotify:track:"))
            TvState.act(it, null);
        else
            TvState.openDetails(it);
    }
    // the pointer: s = "hero" (i = the pill) or "row" (i = the card, r = its row); hover focuses, click acts
    function point(s, i, press, r) {
        if (TvState.page)
            return;
        if (!press && !TvState.pointerLive())
            return;
        spot = s;
        if (s === "hero")
            act = i;
        else {
            row = r ?? row;
            _setCol(i);
        }
        TvState.zone = "rows";
        if (press) {
            _follow(true);
            ok();
        }
    }

    // ---- what the hero shows: the song, or the focused card (keys, wheel, clicks; the pointer only focuses) ----
    property var preview: null
    property int viewRow: 0
    function _follow(force) {
        if (!force && TvState.pointerMode)
            return;
        preview = spot === "rows" ? item : null;
        viewRow = spot === "rows" ? row : -1;
    }
    onItemChanged: _follow(false)
    Connections {
        target: TvState
        function onPointerModeChanged() { pg._follow(false); }
    }
    readonly property string songArt: has ? player.trackArtUrl : last ? last.thumb : ""
    readonly property var art: preview && preview.backdrop ? { backdrop: preview.backdrop, backdropWide: true, backdropSoft: true }
        : songArt ? { backdrop: songArt, backdropWide: true, backdropSoft: true } : null
    // the tab's colours follow this art (TvState.tintUrl)
    Binding {
        target: TvState
        property: "musicHeroArt"
        value: pg.art ? pg.art.backdrop : ""
    }
    // the shelves took the screen (the focus is past the first one): the art steps back
    readonly property bool backdropCompact: viewRow > 0

    // the song's position, stepped once a second while it plays and shows (the wave never runs)
    property real songAt: 0
    Timer {
        running: pg.playing && TvState.shown && !TvState.page && pg.visible
        triggeredOnStart: true
        interval: 1000
        repeat: true
        onTriggered: pg.songAt = TvMusic.songPos()
    }
    Connections {
        target: pg.player
        function onPositionChanged() { if (!pg.playing) pg.songAt = TvMusic.songPos(); }
        function onTrackTitleChanged() { pg.songAt = TvMusic.songPos(); }
    }
    function _time(s) {
        s = Math.max(0, Math.round(s));
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    }
    function _isJp(s) { return /[぀-ヿ一-鿿]/.test(s || ""); }

    // ---- layout ----
    readonly property int _top: 124
    readonly property int _cover: 368
    readonly property real _textX: TvMetrics.safeX + _cover + 52
    readonly property real _textW: width - _textX - TvMetrics.safeX
    readonly property bool _show: !preview
    // the hero fades as the shelves take over (focus past the first one)
    SpringValue {
        id: heroK
        target: pg.viewRow > 0 ? 0 : 1
        stiffness: 380
        ratio: 0.85
        epsilon: 0.003
    }

    Item {
        id: hero
        anchors.fill: parent
        opacity: heroK.value
        visible: opacity > 0.01 && (pg.has || pg.last || !!pg.preview)
        Appear { shown: pg.enter; lift: 16; from: 0.98; frameSpring: true }

        // the cover: the song's (a record on focus), or the focused card's (an artist round). A playing song breathes a little bigger than a paused one.
        SpringValue {
            id: breathe
            target: pg._show && !pg.playing ? 0.94 : 1
            stiffness: 260
            ratio: 0.7
            epsilon: 0.001
        }
        Item {
            id: platter
            x: TvMetrics.safeX
            y: pg._top
            width: pg._cover
            height: pg._cover
            scale: breathe.value

            Rectangle {
                anchors.centerIn: parent
                width: parent.width + 36
                height: parent.height + 36
                SpringValue {
                    id: mpHaloRad
                    target: cover.active ? parent.width / 2 : Motion.shapeExtraLarge + 14
                    stiffness: 380
                    ratio: 0.8
                    epsilon: 0.1
                }
                radius: mpHaloRad.value
                color: Qt.alpha(TvState.accent, pg._show && pg.playing ? 0.16 : 0.06)
                Behavior on color { ColorFade {} }
            }
            Rectangle {
                anchors.centerIn: parent
                width: parent.width + 12
                height: parent.height + 12
                SpringValue {
                    id: mpRimRad
                    target: cover.active ? parent.width / 2 : Motion.shapeExtraLarge + 4
                    stiffness: 380
                    ratio: 0.8
                    epsilon: 0.1
                }
                radius: mpRimRad.value
                color: Qt.alpha(Colors.surface_container_lowest, 0.82)
            }
            TvShapeArt {
                id: cover
                anchors.fill: parent
                source: pg.preview ? pg.preview.thumb || "" : pg.songArt
                restShape: pg.preview ? pg.preview.artShape || "squircle" : "squircle"
                focusShape: pg.preview ? pg.preview.artFocus || "circle" : "circle"
                active: pg._show ? pg.keys && pg.spot === "hero" : !!pg.preview.artShape
                glyph: pg.preview ? pg.preview.glyph || "music_note" : "music_note"
                sourceSize: 640
                readonly property bool spinning: pg._show && pg.playing && cover.loaded && cover.active
                FrameAnimation {
                    running: cover.spinning || (!cover.active && Math.abs(cover.rotation) > 0.1)
                    onTriggered: {
                        if (cover.spinning) {
                            cover.rotation = (cover.rotation + frameTime * 15) % 360;
                        } else if (!cover.active) {
                            const diff = cover.rotation > 180 ? 360 - cover.rotation : -cover.rotation;
                            cover.rotation = Math.abs(diff) < 0.2 ? 0 : (cover.rotation + diff * Math.min(1, frameTime * 8) + 360) % 360;
                        }
                    }
                }
                HoverHandler { cursorShape: pg._show && pg.has ? Qt.PointingHandCursor : Qt.ArrowCursor }
                TapHandler {
                    gesturePolicy: TapHandler.WithinBounds
                    onTapped: if (pg._show && pg.has) TvState.openMusicNow("lyrics")
                }
            }
            Rectangle {
                anchors.centerIn: parent
                width: 36
                height: 36
                radius: width / 2
                color: Qt.alpha(Colors.surface_container_highest, 0.92)
                opacity: cover.active && pg._show && pg.playing && cover.loaded ? 1 : 0
                Behavior on opacity { Fade {} }
                Rectangle {
                    anchors.centerIn: parent
                    width: 12
                    height: 12
                    radius: width / 2
                    color: Colors.surface_dim
                }
            }
        }

        Column {
            id: text
            x: pg._textX
            width: Math.min(pg._textW, 960)
            anchors.verticalCenter: platter.verticalCenter
            spacing: 8

            Row {
                width: parent.width
                spacing: 10
                ShapeBadge {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 28
                    height: 28
                    shapeRest: "cookie9"
                    calmRest: false
                    color: TvState.accentContainer
                    Icon {
                        anchors.centerIn: parent
                        name: pg.preview ? (pg.preview.glyph || "album") : pg.playing ? "graphic_eq" : "music_note"
                        size: 16
                        color: TvState.onAccentContainer
                    }
                }
                SwapText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleMedium"
                    preset: pg.playing && !pg.preview ? "live" : "eyebrow"
                    emphasized: true
                    color: TvState.accent
                    width: parent.width - 38
                    elide: Text.ElideRight
                    jp: pg._isJp(value)
                    value: pg.preview ? (pg.rows[pg.viewRow] ? pg.rows[pg.viewRow].title : "")
                        : !pg.has ? "Last played"
                        : (pg.playing ? "Now playing" : "Paused") + (Soloist.contextName ? "  ·  " + Soloist.contextName : "")
                }
            }
            SwapText {
                role: "displayMedium"
                preset: "hero"
                emphasized: true
                width: parent.width
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                jp: pg._isJp(value)
                value: pg.preview ? pg.preview.title || "" : pg.has ? pg.player.trackTitle : pg.last ? pg.last.title : ""
            }
            SwapText {
                role: "titleLarge"
                color: Colors.on_surface_variant
                width: parent.width
                elide: Text.ElideRight
                jp: pg._isJp(value)
                value: pg.preview ? (pg.preview.meta || []).join("  ·  ")
                    : pg.has ? [pg.player.trackArtist, pg.player.trackAlbum].filter(s => !!s).join("  ·  ")
                    : pg.last ? pg.last.detail || "" : ""
            }
            Item { width: 1; height: 8 }

            // the song: where it is, then the transport. A preview shows its pills instead.
            Item {
                width: parent.width
                height: 24
                opacity: pg._show && pg.has ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade { speed: "default" } }
                WavyProgress {
                    id: wave
                    anchors.verticalCenter: parent.verticalCenter
                    width: 560
                    height: 20
                    waving: pg.playing && TvState.shown && !TvState.page && pg.visible
                    value: pg.has && pg.player.length > 0 ? pg.songAt / pg.player.length : 0
                    activeColor: TvState.accent
                    trackColor: TvState.tonal
                }
                StyledText {
                    anchors.left: wave.right
                    anchors.leftMargin: 20
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    preset: "clock"
                    emphasized: true
                    color: Qt.alpha(Colors.on_surface, 0.86)
                    text: pg.has ? pg._time(pg.songAt) + " / " + pg._time(pg.player.length) : ""
                }
            }
            Item { width: 1; height: 6; visible: pg._show && pg.has }

            Item {
                width: parent.width
                height: 72
                // the transport (and Like, Queue, Lyrics): the keys land on Play/Pause
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: transport.implicitWidth + 24
                    height: 72
                    radius: height / 2
                    color: Qt.alpha(Colors.surface_container_low, 0.58)
                    opacity: pg._show ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { Fade { speed: "default" } }

                    Row {
                        id: transport
                        anchors.centerIn: parent
                        spacing: 12
                        Repeater {
                            model: pg.acts
                            Item {
                                id: slot
                                required property string modelData
                                required property int index
                                readonly property bool focused: pg.keys && pg.spot === "hero" && pg.act === index
                                readonly property bool pill: modelData === "play" || modelData === "queue" || modelData === "lyrics" || modelData === "search"
                                // a little gap before Like: the transport is one group, the rest another
                                width: (pill ? p.implicitWidth : 56) + (modelData === "like" ? 20 : 0)
                                height: 56
                                TvPill {
                                    id: p
                                    visible: slot.pill
                                    filled: slot.modelData === "play"
                                    icon: slot.modelData === "play" ? (pg.playing ? "pause" : "play_arrow")
                                        : slot.modelData === "queue" ? "queue_music"
                                        : slot.modelData === "search" ? "search" : "lyrics"
                                    text: slot.modelData === "play" ? (pg.playing ? "Pause" : "Play")
                                        : slot.modelData === "queue" ? "Queue"
                                        : slot.modelData === "search" ? "Search" : "Lyrics"
                                    focused: slot.focused
                                    pressed: slot.focused && TvState.pressing
                                    onHovered: pg.point("hero", slot.index, false)
                                    onClicked: pg.point("hero", slot.index, true)
                                }
                                TvBarButton {
                                    visible: !slot.pill
                                    x: slot.modelData === "like" ? 20 : 0
                                    tonal: slot.modelData === "like" && pg.liked
                                    icon: slot.modelData === "prev" ? "skip_previous" : slot.modelData === "next" ? "skip_next" : "favorite"
                                    // Like: outlined until the song is in Liked songs
                                    filled: slot.modelData !== "like" || pg.liked
                                    focused: slot.focused
                                    onClicked: pg.point("hero", slot.index, true)
                                    HoverHandler { onHoveredChanged: if (hovered) pg.point("hero", slot.index, false) }
                                }
                            }
                        }
                    }
                }
                // a preview: its pills (kind, count, year)
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    opacity: pg._show ? 0 : 1
                    visible: opacity > 0.01
                    Behavior on opacity { Fade { speed: "default" } }
                    Repeater {
                        model: pg.preview ? pg.preview.pills || [] : []
                        InfoPill {
                            required property string modelData
                            text: modelData
                            jp: pg._isJp(modelData)
                            container: Qt.alpha(Colors.surface_container_highest, 0.9)
                        }
                    }
                }
            }
        }
    }

    // ---- empty (signed out, quota, loading, nothing) ----
    Column {
        x: TvMetrics.safeX
        y: TvMetrics.heroTop
        spacing: 24
        visible: !pg.has && !pg.last && pg.rows.length === 0
        Appear { shown: pg.enter && parent.visible; lift: 16; frameSpring: true }
        ShapeBadge {
            width: 96
            height: 96
            shapeRest: "cookie9"
            color: TvState.accentContainer
            Icon {
                anchors.centerIn: parent
                name: "music_note"
                size: 40
                color: TvState.onAccentContainer
            }
        }
        StyledText {
            role: "headlineLarge"
            preset: "editorial"
            emphasized: true
            text: TvData.emptyText.music || "Nothing here yet"
        }
    }

    // ---- shelves: the focused one's label pinned under the hero, the ones above fade out ----
    Column {
        id: stack
        width: pg.width
        spacing: TvMetrics.rowGap
        readonly property Item pinned: rep.count > 0 ? rep.itemAt(Math.max(0, Math.min(rep.count - 1, pg.viewRow))) : null
        SpringValue {
            id: pin
            target: TvMetrics.pinY - (stack.pinned ? stack.pinned.y : 0)
            stiffness: 380
            ratio: 0.85
            epsilon: 0.3
        }
        y: pin.value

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
                readonly property var modelData: rowModel.byKey[key] || ({ title: "", shape: "square", items: [] })
                width: stack.width
                height: r.height
                Appear { shown: pg.enter; delay: 160 + 60 * wrap.index; lift: 24; from: 1; frameSpring: true }
                TvRow {
                    id: r
                    width: parent.width
                    rowData: wrap.modelData
                    index: wrap.index
                    hosted: true
                    focused: pg.keys && pg.spot === "rows" && pg.row === wrap.index
                    col: pg.cols[wrap.index] || 0
                    pressed: TvState.pressing
                    follow: !TvState.pointerMode
                    opacity: wrap.index < pg.viewRow ? 0 : focused || wrap.index === Math.max(0, pg.viewRow) && !(pg.keys && pg.spot === "rows") ? 1 : TvMetrics.rowBelow
                    Behavior on opacity { Fade { speed: "default" } }
                    enabled: opacity > 0.5
                    onCardHovered: c => pg.point("row", c, false, wrap.index)
                    onCardClicked: c => pg.point("row", c, true, wrap.index)
                }
            }
        }
    }
}
