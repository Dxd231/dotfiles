import QtQuick
import QtQuick.Effects
import Quickshell.Io
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Home's own page (R1, plan tv-tabs-own-character.md): a glance-and-resume bento over the focused thing's
// blurred art (G1, else the blurred wallpaper).
// A greeting by the time of day (おはよう / こんにちは / こんばんは, Zen Maru) and the date; a big Resume tile
// on the left (the newest thing to continue: its art, title, progress, Resume + Details pills); on the right a
// Weather tile (glance only: the condition in its own shape) over a Now playing tile (TV's own Spotify, else the shell's other player; art in
// a shape that morphs on focus; OK plays / pauses, or plays the last song when nothing plays); under them the rest
// of Continue as one row. The page is its own navigator (TvState.nav): spatial, resume ⇄ song across, both down
// to the row. Entrance: the tiles fill in one after another (60 ms apart), then the row rises.
Item {
    id: pg

    // the page contract (TvSection)
    property string section: "home"
    property var heroItem: null
    property bool enter: true
    // G1 content-first (Google TV): the art behind the bento is the focused thing's, blurred and darkened over the
    // whole screen (soft) so it only sets the mood; the focus's art follows keys, wheel and clicks, never hover
    // (the pointer only moves the focus look). Nothing with art (the song, an empty Home) = the blurred wallpaper.
    property var art: null
    function _followArt(force) {
        if (!force && TvState.pointerMode && _touched)
            return;
        const it = item;
        art = it && it.backdrop ? { backdrop: it.backdrop, backdropWide: true, backdropSoft: true } : null;
    }
    onItemChanged: _followArt(false)
    Component.onCompleted: _followArt(true)
    Connections {
        target: TvState
        function onPointerModeChanged() { pg._followArt(false); }
    }
    readonly property var nav: pg

    // ---- data ----
    readonly property var _cont: {
        const r = TvData.rows("home").find(x => x.key === "continue");
        return r ? r.items : [];
    }
    readonly property var resumeItem: _cont[0] || null
    readonly property var rowData: ({ key: "continue", title: "Continue", shape: "wide", items: _cont.slice(1) })
    readonly property var song: TvMusic.song
    // nothing playing: the last song played, one OK away
    readonly property var lastSong: TvMusic.recent[0] || null
    readonly property bool hasSong: !!song || !!lastSong

    // ---- navigator (see TvState.nav) ----
    // spot: resume | song | row; action: the Resume tile's pill (0 Resume, 1 Details); col: the row's card
    property string spot: "resume"
    property int action: 0
    property int col: 0
    // the tile Up from the row returns to
    property string _above: "resume"
    readonly property string _first: resumeItem ? "resume" : hasSong ? "song" : "row"
    // the keys are on this page
    readonly property bool keys: TvState.zone === "rows" && !TvState.page && TvState.nav === pg
    readonly property var item: spot === "resume" ? resumeItem : spot === "song" ? (song ? null : lastSong) : rowData.items[col] || null
    readonly property bool atStart: spot === _first && action === 0 && col === 0
    function toStart() {
        spot = _first;
        action = 0;
        col = 0;
        _touched = false;
    }
    // the focus hasn't been moved since the page opened (or Home / Back reset it): it follows the data as it comes in
    property bool _touched: false
    // …and a tile that went away (nothing left to resume, no song) hands the focus to what is there
    on_FirstChanged: if (!_touched || spot === "resume" && !resumeItem || spot === "song" && !hasSong || spot === "row" && rowData.items.length === 0) toStart()
    function move(dir) {
        _touched = true;
        const rowLen = rowData.items.length;
        if (spot === "resume") {
            if (dir === "left")
                action = 0;
            else if (dir === "right") {
                if (action === 0)
                    action = 1;
                else if (hasSong)
                    spot = "song";
            } else if (dir === "down") {
                if (rowLen > 0) {
                    _above = "resume";
                    spot = "row";
                }
            } else {
                return false;
            }
        } else if (spot === "song") {
            if (dir === "left") {
                if (resumeItem) {
                    spot = "resume";
                    action = 1;
                }
            } else if (dir === "down") {
                if (rowLen > 0) {
                    _above = "song";
                    spot = "row";
                }
            } else if (dir === "up") {
                return false;
            }
        } else {
            if (dir === "left")
                col = Math.max(0, col - 1);
            else if (dir === "right")
                col = Math.min(rowLen - 1, col + 1);
            else if (dir === "up") {
                const back = _above === "song" && hasSong || !resumeItem ? "song" : "resume";
                if (back === "song" && !hasSong)
                    return false;
                spot = back;
            }
        }
        return true;
    }
    function ok() {
        if (spot === "resume" && resumeItem) {
            if (action === 0) {
                // the player grows out of the tile
                TvState.launchFrom = resumeTile.mapToItem(null, 0, 0, resumeTile.width, resumeTile.height);
                TvState.act(resumeItem, null);
                TvState.launchFrom = Qt.rect(0, 0, 0, 0);
            }
            else if (resumeItem.kind === "manga")
                TvState.showSeries(resumeItem);
            else
                TvState.openDetails(resumeItem);
        } else if (spot === "song") {
            if (song)
                TvMusic.toggleSong();
            else if (lastSong)
                TvState.act(lastSong, null);
        } else if (rowData.items[col]) {
            TvState.openDetails(rowData.items[col]);
        }
    }
    // the pointer takes a spot (hover), or takes it and presses OK (click)
    function point(s, i, press) {
        if (TvState.page)
            return;
        if (!press && !TvState.pointerLive())
            return;
        _touched = true;
        spot = s;
        if (s === "resume")
            action = i;
        else if (s === "row")
            col = i;
        TvState.zone = "rows";
        if (press) {
            _followArt(true);
            ok();
        }
    }

    // ---- clock (greeting) and the song's position, both stepped, never animated ----
    property date now: new Date()
    Timer {
        running: TvState.shown
        triggeredOnStart: true
        interval: (60 - pg.now.getSeconds()) * 1000 + 50
        repeat: true
        onTriggered: pg.now = new Date()
    }
    readonly property string greeting: {
        const h = now.getHours();
        return h >= 5 && h < 10 ? "おはよう" : h >= 10 && h < 18 ? "こんにちは" : "こんばんは";
    }
    property real songAt: 0
    Timer {
        running: !!pg.song && pg.song.playing && TvState.shown && !TvState.playerOpen && pg.visible
        triggeredOnStart: true
        interval: 1000
        repeat: true
        onTriggered: pg.songAt = TvMusic.songPos()
    }
    onSongChanged: songAt = TvMusic.songPos()

    // ---- weather (the main shell's weather.json, as the top bar reads it) ----
    FileView {
        id: weatherFile
        path: Paths.state + "/weather.json"
        watchChanges: true
        onFileChanged: reload()
    }
    readonly property var _fc: {
        try {
            return JSON.parse(weatherFile.text() || "{}").forecast || null;
        } catch (e) {
            return null;
        }
    }
    readonly property var _wNow: _fc && _fc.now ? _fc.now : null
    readonly property var _wToday: {
        if (!_fc || !_fc.daily)
            return null;
        const d = new Date(now.getTime() + ((_fc.utcOffset || 0) + now.getTimezoneOffset() * 60) * 1000);
        const key = Qt.formatDate(d, "yyyy-MM-dd");
        return _fc.daily.find(x => x.date === key) || null;
    }
    // WMO code → words, glyph and shape (the main shell's Weather.condition, shapes only: the colour is the role's)
    function cond(code, day) {
        if (code <= 1) return { label: code === 0 ? "Clear" : "Mostly clear", icon: day ? "sunny" : "bedtime", shape: day ? "sunny" : "circle" };
        if (code === 2) return { label: "Partly cloudy", icon: day ? "partly_cloudy_day" : "partly_cloudy_night", shape: "cookie9" };
        if (code === 3) return { label: "Overcast", icon: "cloud", shape: "clover8" };
        if (code === 45 || code === 48) return { label: "Fog", icon: "foggy", shape: "pill" };
        if (code >= 71 && code <= 77 || code === 85 || code === 86) return { label: "Snow", icon: "weather_snowy", shape: "flower" };
        if (code >= 95) return { label: "Thunderstorm", icon: "thunderstorm", shape: "boom" };
        if (code >= 80) return { label: code === 80 ? "Showers" : "Heavy showers", icon: code === 80 ? "rainy_light" : "rainy_heavy", shape: "cookie4" };
        if (code >= 51) return { label: code === 65 ? "Heavy rain" : code >= 61 ? "Rain" : "Drizzle", icon: code === 65 ? "rainy_heavy" : code >= 61 ? "rainy" : "rainy_light", shape: "cookie4" };
        return { label: "–", icon: "cloud", shape: "circle" };
    }
    readonly property var _wc: _wNow ? cond(_wNow.code, _wNow.isDay !== false) : null

    // ---- layout ----
    readonly property real _w: width - 2 * TvMetrics.safeX
    readonly property int _gap: 24
    readonly property int _top: 216
    readonly property int _h: 440
    readonly property int _sideW: 520
    readonly property real _sideH: (_h - _gap) / 2

    // greeting
    Column {
        id: greetCol
        x: TvMetrics.safeX
        y: 104
        spacing: 4
        Appear { shown: pg.enter; delay: 0; lift: 12; from: 1; frameSpring: true }
        SwapText {
            role: "headlineLarge"
            emphasized: true
            jp: true
            value: pg.greeting
        }
        SwapText {
            role: "titleMedium"
            preset: "eyebrow"
            color: Colors.on_surface_variant
            value: Qt.formatDate(pg.now, "dddd, d MMMM")
        }
    }

    // S2: Time-aware Vibe pill right-aligned above the Resume hero card (matches greeting vertical center, clear of top-right toasts)
    Item {
        id: vibeBtn
        anchors.right: resumeTile.right
        anchors.verticalCenter: greetCol.verticalCenter
        height: 44
        width: vibeRow.implicitWidth + 32

        Appear { shown: pg.enter; delay: 30; lift: 12; from: 1; frameSpring: true }

        SpringValue {
            id: vibeScale
            target: vibeTap.pressed ? 0.96 : (vibeHover.hovered ? 1.04 : 1.0)
            stiffness: 700
            ratio: 0.72
            epsilon: 0.001
        }

        Rectangle {
            anchors.fill: parent
            scale: vibeScale.value
            radius: height / 2
            color: vibeHover.hovered ? TvState.accent : Qt.alpha(TvState.accentContainer, 0.90)
            Behavior on color { ColorFade {} }

            StateLayer {
                tint: vibeHover.hovered ? TvState.textOnAccent : TvState.textOnAccentContainer
                hovered: vibeHover.hovered
                pressed: vibeTap.pressed
                radius: parent.radius
            }

            Row {
                id: vibeRow
                anchors.centerIn: parent
                spacing: 8
                Icon {
                    name: TvWatchlist.vibeMeta.icon
                    size: 18
                    color: vibeHover.hovered ? TvState.textOnAccent : TvState.textOnAccentContainer
                    Behavior on color { ColorFade {} }
                    anchors.verticalCenter: parent.verticalCenter
                }
                StyledText {
                    role: "labelLarge"
                    preset: "badge"
                    emphasized: true
                    active: vibeHover.hovered
                    color: vibeHover.hovered ? TvState.textOnAccent : TvState.textOnAccentContainer
                    Behavior on color { ColorFade {} }
                    text: TvWatchlist.vibeMeta.title
                    anchors.verticalCenter: parent.verticalCenter
                }
                KeyCap {
                    text: "V"
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
        HoverHandler { id: vibeHover; cursorShape: Qt.PointingHandCursor }
        TapHandler {
            id: vibeTap
            gesturePolicy: TapHandler.WithinBounds
            onTapped: TvState.openVibe()
        }
    }

    // ---- Resume tile ----
    Item {
        id: resumeTile
        x: TvMetrics.safeX
        y: pg._top
        width: pg._w - pg._sideW - pg._gap
        height: pg._h
        readonly property bool focused: pg.keys && pg.spot === "resume"
        readonly property var it: pg.resumeItem || ({})
        readonly property bool narrow: !!pg.resumeItem && pg.resumeItem.backdropWide === false
        // a manga volume being read: its open spread at screen size (null until the pages are made)
        readonly property var spread: TvManga.bigSpread(pg.resumeItem)
        z: focused ? 2 : 0
        Appear { shown: pg.enter; delay: 60; lift: 24; from: 0.96; frameSpring: true }

        TvTileFace {
            id: rFace
            anchors.fill: parent
            focused: resumeTile.focused
            pressed: false
            grow: 1.02

            // wide art fills the tile. A poster: a real blur of itself fills it (decoded small, blurred once by
            // MultiEffect; a 48 px decode stretched over the tile looked smeared and blocky), and the crisp poster
            // stands right. A manga volume being read: its open spread, sharp, fills it instead (as on the Manga tab)
            Image {
                anchors.fill: parent
                visible: !resumeTile.narrow
                source: resumeTile.narrow ? "" : resumeTile.it.backdrop || resumeTile.it.thumb || ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: 1280
                smooth: true
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { Fade {} }
            }
            Image {
                id: blurSrc
                anchors.fill: parent
                visible: false
                source: resumeTile.narrow && !resumeTile.spread ? resumeTile.it.backdrop || resumeTile.it.thumb || "" : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: 320
                smooth: true
            }
            MultiEffect {
                anchors.fill: parent
                source: blurSrc
                visible: resumeTile.narrow && !resumeTile.spread
                blurEnabled: true
                blur: 1
                blurMax: 48
                autoPaddingEnabled: false
                saturation: 0.1
                opacity: blurSrc.status === Image.Ready ? 0.6 : 0
                Behavior on opacity { Fade {} }
            }
            Row {
                id: spreadFill
                readonly property var pages: resumeTile.spread ? resumeTile.spread.pages : []
                readonly property real _sum: resumeTile.spread ? (resumeTile.spread.aspects || []).reduce((x, y) => x + y, 0) || 1.4 : 1.4
                property int _loaded: 0
                onPagesChanged: _loaded = 0
                anchors.centerIn: parent
                // cover the tile: full width, cropped top and bottom
                height: Math.max(parent.height, parent.width / _sum)
                opacity: pages.length > 0 && _loaded >= pages.length ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade { speed: "default" } }
                Repeater {
                    model: spreadFill.pages
                    Image {
                        required property string modelData
                        required property int index
                        height: spreadFill.height
                        width: Math.ceil(height * ((resumeTile.spread.aspects || [])[index] || 0.7))
                        source: modelData
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                        mipmap: true
                        onStatusChanged: if (status === Image.Ready) spreadFill._loaded++
                        Component.onCompleted: if (status === Image.Ready) spreadFill._loaded++
                    }
                }
            }
            // white pages step back a little, so the cover stands out
            Rectangle {
                anchors.fill: parent
                color: Colors.scrim
                opacity: 0.3 * spreadFill.opacity
                visible: spreadFill.visible
            }
            // the poster's shadow (it stands over the art)
            Elevation {
                visible: resumeTile.narrow
                anchors.fill: posterClip
                level: 3
                radius: Motion.shapeLarge
            }
            ClippingRectangle {
                id: posterClip
                visible: resumeTile.narrow
                anchors.right: parent.right
                anchors.rightMargin: 40
                anchors.verticalCenter: parent.verticalCenter
                height: parent.height - 80
                width: height * (resumeTile.it.posterAspect || 2 / 3)
                radius: Motion.shapeLarge
                color: Colors.surface_container_high
                Image {
                    anchors.fill: parent
                    source: resumeTile.it.backdropPoster || resumeTile.it.thumb || ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.height: 720
                }
            }
            // solid M3E tonal scrim for hero text legibility
            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Colors.surface, 0.72)
            }

            Column {
                anchors.left: parent.left
                anchors.leftMargin: 48
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 44
                width: parent.width * 0.55
                spacing: 12
                visible: !!pg.resumeItem

                SwapText {
                    role: "titleMedium"
                    preset: resumeTile.it.detail === "Now playing" ? "live" : "eyebrow"
                    emphasized: true
                    color: TvState.accent
                    value: resumeTile.it.detail === "Now playing" || resumeTile.it.detail === "Paused" ? resumeTile.it.detail
                        : "Pick up where you left off"
                }
                SwapText {
                    width: parent.width
                    role: "displaySmall"
                    preset: "hero"
                    emphasized: true
                    jp: !!resumeTile.it.jp
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    value: resumeTile.it.title || ""
                }
                SwapText {
                    width: parent.width
                    role: "titleMedium"
                    color: Colors.on_surface_variant
                    jp: !!resumeTile.it.jp
                    elide: Text.ElideRight
                    value: (resumeTile.it.meta || []).join(" · ")
                }
                Collapse {
                    width: parent.width
                    open: (resumeTile.it.progress ?? -1) > 0
                    frameSpring: true
                    gap: 8
                    Item {
                        implicitHeight: 16
                        WavyProgress {
                            width: 360
                            height: 16
                            value: resumeTile.it.progress ?? 0
                            // the wave only while it plays (the mini player); paused, a flat line
                            amplitude: resumeTile.it.detail === "Now playing" ? 2.5 : 0
                            activeColor: TvState.accent
                        }
                    }
                }
                // L3: Expressive "Playing now" live badge when a game is running on tvgame
                Rectangle {
                    visible: !!resumeTile.it.running
                    height: 32
                    width: liveGameRow.implicitWidth + 24
                    radius: height / 2
                    color: TvState.accentContainer
                    Row {
                        id: liveGameRow
                        anchors.centerIn: parent
                        spacing: 8
                        Rectangle {
                            width: 10; height: 10; radius: Motion.shapeFull
                            color: TvState.accent
                            anchors.verticalCenter: parent.verticalCenter
                        }
                        StyledText {
                            role: "labelLarge"
                            preset: "live"
                            emphasized: true
                            color: TvState.textOnAccentContainer
                            text: "Playing now"
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
                Item { width: 1; height: 12 }
                Row {
                    spacing: 24
                    TvPill {
                        filled: true
                        icon: resumeTile.it.primaryIcon || "play_arrow"
                        text: resumeTile.it.primary || "Resume"
                        focused: resumeTile.focused && pg.action === 0
                        pressed: focused && TvState.pressing
                        onHovered: pg.point("resume", 0, false)
                        onClicked: pg.point("resume", 0, true)
                    }
                    TvPill {
                        filled: false
                        icon: resumeTile.it.running ? "close" : ""
                        text: resumeTile.it.running ? "Quit game" : "Details"
                        focused: resumeTile.focused && pg.action === 1
                        pressed: focused && TvState.pressing
                        onHovered: pg.point("resume", 1, false)
                        onClicked: {
                            if (resumeTile.it.running)
                                TvState.quitGame();
                            else
                                pg.point("resume", 1, true);
                        }
                    }
                }
            }

            // nothing to continue: a calm shape and one sentence
            Column {
                anchors.centerIn: parent
                spacing: 20
                visible: !pg.resumeItem
                ShapeBadge {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 112
                    height: 112
                    shapeRest: "cookie9"
                    color: TvState.accentContainer
                    Icon {
                        anchors.centerIn: parent
                        name: "play_circle"
                        size: 48
                        color: TvState.textOnAccentContainer
                    }
                }
                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    role: "headlineSmall"
                    preset: "editorial"
                    emphasized: true
                    text: "Nothing to continue yet"
                }
            }
        }
    }

    // ---- Weather tile (glance only) ----
    Item {
        id: weatherTile
        x: resumeTile.x + resumeTile.width + pg._gap
        y: pg._top
        width: pg._sideW
        height: pg._sideH
        Appear { shown: pg.enter; delay: 120; lift: 24; from: 0.96; frameSpring: true }

        // a filled tertiary card, text first and the condition's shape at the far end (no rim), so it never reads
        // as the dark Now playing tile under it with its record on the left
        TvTileFace {
            anchors.fill: parent
            color: Colors.tertiary_container

            Item {
                id: wShape
                anchors.right: parent.right
                anchors.rightMargin: 32
                anchors.verticalCenter: parent.verticalCenter
                width: 136
                height: 136
                // the shape springs to the new condition's (once, when it changes)
                property string from: pg._wc ? pg._wc.shape : "circle"
                property string to: from
                SpringValue {
                    id: wMorph
                    value: 1
                    stiffness: 420
                    ratio: 0.7
                    epsilon: 0.002
                }
                Connections {
                    target: pg
                    function on_WcChanged() {
                        const next = pg._wc ? pg._wc.shape : "circle";
                        if (next === wShape.to)
                            return;
                        wShape.from = wShape.to;
                        wShape.to = next;
                        wMorph.jump(0);
                        wMorph.target = 1;
                    }
                }
                MorphShape {
                    anchors.fill: parent
                    fromShape: wShape.from
                    shape: wShape.to
                    morph: wMorph.value
                    color: Colors.tertiary
                }
                Icon {
                    anchors.centerIn: parent
                    name: pg._wc ? pg._wc.icon : "cloud_off"
                    size: 56
                    color: Colors.on_tertiary
                }
            }
            Column {
                anchors.left: parent.left
                anchors.leftMargin: 32
                anchors.right: wShape.left
                anchors.rightMargin: 24
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                RollingDigits {
                    role: "displayMedium"
                    preset: "hero"
                    emphasized: true
                    color: Colors.on_tertiary_container
                    text: pg._wNow ? Math.round(pg._wNow.temp) + "°" : "–"
                }
                SwapText {
                    width: parent.width
                    role: "titleLarge"
                    preset: "editorial"
                    color: Colors.on_tertiary_container
                    elide: Text.ElideRight
                    value: pg._wc ? pg._wc.label : "No forecast yet"
                }
                SwapText {
                    width: parent.width
                    role: "bodyLarge"
                    color: Qt.alpha(Colors.on_tertiary_container, 0.8)
                    elide: Text.ElideRight
                    value: pg._wToday ? "H " + Math.round(pg._wToday.max) + "° · L " + Math.round(pg._wToday.min) + "°"
                        + (pg._wToday.popMax > 0 ? " · rain " + pg._wToday.popMax + "%" : "") : ""
                }
            }
        }
    }

    // ---- Now playing tile ----
    Item {
        id: songTile
        x: weatherTile.x
        y: pg._top + pg._sideH + pg._gap
        width: pg._sideW
        height: pg._sideH
        readonly property bool focused: pg.keys && pg.spot === "song"
        readonly property var s: pg.song
        readonly property var last: pg.lastSong
        z: focused ? 2 : 0
        visible: pg.hasSong || !TvMusic.loaded
        Appear { shown: pg.enter; delay: 180; lift: 24; from: 0.96; frameSpring: true }

        TvTileFace {
            anchors.fill: parent
            color: Colors.surface_container
            focused: songTile.focused
            pressed: songTile.focused && TvState.pressing

            // dark blurred cover art behind the Now Playing tile
            Image {
                id: songBlurSrc
                anchors.fill: parent
                visible: false
                source: sArt.source
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: 320
                smooth: true
            }
            MultiEffect {
                anchors.fill: parent
                source: songBlurSrc
                blurEnabled: true
                blur: 1
                blurMax: 48
                autoPaddingEnabled: false
                brightness: -0.22
                saturation: 0.15
                opacity: songBlurSrc.status === Image.Ready ? 1 : 0
                Behavior on opacity { Fade {} }
            }
            Rectangle {
                anchors.fill: parent
                visible: songBlurSrc.status === Image.Ready
                color: Qt.alpha(Colors.scrim, 0.52)
            }
            TvShapeArt {
                id: sArt
                x: 24
                anchors.verticalCenter: parent.verticalCenter
                width: 160
                height: 160
                restShape: "circle"
                focusShape: "cookie9"
                active: songTile.focused
                source: songTile.s ? songTile.s.art : songTile.last ? songTile.last.thumb : ""
            }
            Column {
                anchors.left: sArt.right
                anchors.leftMargin: 24
                anchors.right: parent.right
                anchors.rightMargin: 28
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                SwapText {
                    role: "titleSmall"
                    emphasized: true
                    color: TvState.accent
                    value: !songTile.s ? "Last played" : songTile.s.playing ? "Now playing" : "Paused"
                }
                SwapText {
                    width: parent.width
                    role: "titleLarge"
                    emphasized: true
                    jp: /[぀-ヿ一-鿿]/.test(value)
                    wrapMode: Text.WordWrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    value: songTile.s ? songTile.s.title : songTile.last ? songTile.last.title : ""
                }
                SwapText {
                    width: parent.width
                    role: "bodyLarge"
                    color: Colors.on_surface_variant
                    jp: /[぀-ヿ一-鿿]/.test(value)
                    elide: Text.ElideRight
                    value: songTile.s ? songTile.s.artist : songTile.last ? songTile.last.detail : ""
                }
                Item { width: 1; height: 6 }
                Row {
                    spacing: 16
                    // play / pause: what OK does
                    Rectangle {
                        width: 48
                        height: 48
                        radius: height / 2
                        color: songTile.focused ? TvState.accent : TvState.accentContainer
                        Behavior on color { ColorFade {} }
                        Icon {
                            anchors.centerIn: parent
                            name: songTile.s && songTile.s.playing ? "pause" : "play_arrow"
                            size: 28
                            color: songTile.focused ? TvState.textOnAccent : TvState.textOnAccentContainer
                        }
                    }
                    WavyProgress {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !!songTile.s && songTile.s.length > 0
                        width: Math.max(0, songTile.width - sArt.width - 24 - 28 - 24 - 48 - 16)
                        height: 16
                        waving: !!(songTile.s && songTile.s.playing) && TvState.shown && !TvState.page && pg.visible
                        value: songTile.s && songTile.s.length > 0 ? pg.songAt / songTile.s.length : 0
                        activeColor: TvState.accent
                        trackColor: TvState.tonal
                    }
                }
            }
            HoverHandler {
                cursorShape: Qt.PointingHandCursor
                onHoveredChanged: if (hovered) pg.point("song", 0, false)
            }
            TapHandler {
                gesturePolicy: TapHandler.WithinBounds
                onTapped: pg.point("song", 0, true)
            }
        }
    }

    // ---- Bottom shelf: Continue OR Unified Watchlist (G3) ----
    property bool showWatchlist: false
    readonly property var _wlRowData: ({ key: "watchlist", title: "Watchlist", shape: "wide", items: TvWatchlist.filtered })
    readonly property var activeRowData: showWatchlist ? _wlRowData : pg.rowData

    Item {
        y: pg._top + pg._h + 36
        width: pg.width
        height: contRow.height + 4
        visible: pg.rowData.items.length > 0 || TvWatchlist.items.length > 0
        Appear { shown: pg.enter; delay: 240; lift: 24; from: 1; frameSpring: true }

        // Harmonized M3E connected switcher + Watchlist filter chips (uses TvState.accent, never clashing beige!)
        Row {
            anchors.right: parent.right
            anchors.rightMargin: TvMetrics.safeX
            y: -6
            z: 5
            spacing: 12

            Rectangle {
                visible: pg.showWatchlist
                height: 40
                width: wlFilterRow.implicitWidth + 8
                radius: height / 2
                color: Qt.alpha(Colors.surface_container, 0.84)
                Row {
                    id: wlFilterRow
                    anchors.centerIn: parent
                    spacing: 2
                    Repeater {
                        model: [
                            { id: "all", label: "All" },
                            { id: "anime", label: "Anime" },
                            { id: "youtube", label: "YouTube" },
                            { id: "manga", label: "Manga" },
                            { id: "games", label: "Games" }
                        ]
                        delegate: Rectangle {
                            id: wf
                            required property var modelData
                            readonly property bool sel: TvWatchlist.filter === modelData.id
                            height: 32
                            width: wfTxt.implicitWidth + 24
                            radius: height / 2
                            color: sel ? TvState.accentContainer : "transparent"
                            Behavior on color { ColorFade {} }
                            StyledText {
                                id: wfTxt
                                anchors.centerIn: parent
                                role: "labelLarge"
                                emphasized: wf.sel
                                color: wf.sel ? TvState.textOnAccentContainer : Colors.on_surface_variant
                                text: wf.modelData.label
                            }
                            HoverHandler { cursorShape: Qt.PointingHandCursor }
                            TapHandler {
                                gesturePolicy: TapHandler.WithinBounds
                                onTapped: TvWatchlist.setFilter(wf.modelData.id)
                            }
                        }
                    }
                }
            }

            Rectangle {
                height: 40
                width: modeSwitchRow.implicitWidth + 8
                radius: height / 2
                color: Qt.alpha(Colors.surface_container, 0.84)
                Row {
                    id: modeSwitchRow
                    anchors.centerIn: parent
                    spacing: 2
                    Rectangle {
                        height: 32
                        width: cLbl.implicitWidth + 26
                        radius: height / 2
                        color: !pg.showWatchlist ? TvState.accent : "transparent"
                        Behavior on color { ColorFade {} }
                        StyledText {
                            id: cLbl
                            anchors.centerIn: parent
                            role: "labelLarge"
                            emphasized: !pg.showWatchlist
                            color: !pg.showWatchlist ? TvState.textOnAccent : Colors.on_surface_variant
                            text: "Continue"
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            gesturePolicy: TapHandler.WithinBounds
                            onTapped: { pg.showWatchlist = false; pg.col = 0; }
                        }
                    }
                    Rectangle {
                        height: 32
                        width: wLbl.implicitWidth + 26
                        radius: height / 2
                        color: pg.showWatchlist ? TvState.accent : "transparent"
                        Behavior on color { ColorFade {} }
                        StyledText {
                            id: wLbl
                            anchors.centerIn: parent
                            role: "labelLarge"
                            emphasized: pg.showWatchlist
                            color: pg.showWatchlist ? TvState.textOnAccent : Colors.on_surface_variant
                            text: "Watchlist (" + TvWatchlist.counts.all + ")"
                        }
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        TapHandler {
                            gesturePolicy: TapHandler.WithinBounds
                            onTapped: { pg.showWatchlist = true; pg.col = 0; }
                        }
                    }
                }
            }
        }

        TvRow {
            id: contRow
            width: parent.width
            rowData: pg.activeRowData
            hosted: true
            focused: pg.keys && pg.spot === "row"
            col: pg.col
            pressed: TvState.pressing
            follow: !TvState.pointerMode
            opacity: focused ? 1 : TvMetrics.rowBelow
            Behavior on opacity { Fade { speed: "default" } }
            onCardHovered: c => pg.point("row", c, false)
            onCardClicked: c => {
                if (pg.showWatchlist) {
                    const it = pg.activeRowData.items[c];
                    if (it) TvState.openDetails(it);
                } else {
                    pg.point("row", c, true);
                }
            }
        }
    }
}
