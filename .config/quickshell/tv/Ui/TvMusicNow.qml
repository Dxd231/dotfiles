import QtQuick
import Quickshell.Services.Mpris
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The music now-playing page (page kind "musicNow", R5; Spotify's TV now-playing view in M3E). Over the cover,
// blurred soft (TvState.musicArt): the cover large on the left (a rounded square; a record's circle while it
// plays), title (Zen Maru when Japanese) and artist under it; on the right the synced lyrics (Lyrics, the main
// shell's service shared by a symlink: the current line big and emphasized, the rest dimmed, the column springing
// to keep the current line at a third of the panel) or the queue (from the daemon: the next songs, OK jumps there);
// along the foot a wavy seek bar (Left/Right ±10 s while focused) and the pills: shuffle · previous · Play/Pause
// (filled) · next · repeat, then Like and Queue/Lyrics (swaps the right panel). Its own navigator (TvState.musicNav):
// list (lyrics lines / queue rows) above seek above pills; the keys start on Play/Pause. OK on a lyrics line seeks
// to it. Lyrics are only fed while the page shows (their 40 ms tick).
Item {
    id: mn

    property var page: null
    readonly property bool _top: !!page && TvState.page === page
    readonly property bool shown: _top && TvState.shown

    Binding {
        target: TvState
        property: "musicNav"
        value: mn
        when: mn._top
    }
    // the lyrics follow Soloist and the queue is read only while this shows
    Binding {
        target: Lyrics
        property: "player"
        value: Soloist.player
        when: mn.shown
    }
    Binding {
        target: TvMusic
        property: "queueWanted"
        value: 1
        when: mn.shown
    }

    readonly property var player: TvMusic.player
    readonly property bool has: TvMusic.hasTrack
    readonly property bool playing: TvMusic.playing
    readonly property bool liked: has && TvMusic.likedSet[Soloist.trackUri] === true
    readonly property var queue: TvMusic.queue.slice(0, 30)
    readonly property var lines: Lyrics.lines || []
    function _isJp(s) { return /[぀-ヿ一-鿿]/.test(s || ""); }
    function _time(s) {
        s = Math.max(0, Math.round(s));
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    }

    // ---- navigator ----
    // view: lyrics | queue (the right panel); spot: list | seek | pills
    property string view: "lyrics"
    onPageChanged: if (page) {
        view = page.view || "lyrics";
        spot = "pills";
        act = 2;
    }
    property string spot: "pills"
    readonly property var acts: ["shuffle", "prev", "play", "next", "repeat", "like", "view"]
    property int act: 2
    property int li: 0
    readonly property int _listLen: view === "queue" ? queue.length : lines.length
    readonly property bool keys: _top && !TvState.playerOpen
    readonly property var item: null
    function move(dir) {
        if (spot === "pills") {
            if (dir === "left")
                act = Math.max(0, act - 1);
            else if (dir === "right")
                act = Math.min(acts.length - 1, act + 1);
            else if (dir === "up" && has)
                spot = "seek";
        } else if (spot === "seek") {
            if (dir === "left")
                TvMusic.seekBy(-10);
            else if (dir === "right")
                TvMusic.seekBy(10);
            else if (dir === "down")
                spot = "pills";
            else if (dir === "up" && _listLen > 0) {
                li = view === "lyrics" ? Math.max(0, Lyrics.activeIndex) : 0;
                spot = "list";
            }
        } else {
            if (dir === "up")
                li = Math.max(0, li - 1);
            else if (dir === "down") {
                if (li >= _listLen - 1)
                    spot = "seek";
                else
                    li++;
            }
        }
        return true;
    }
    function ok() {
        if (spot === "pills")
            pillAct(acts[act]);
        else if (spot === "seek")
            TvMusic.toggle();
        else if (view === "queue" && queue[li])
            TvMusic.skipTo(li + 1);
        else if (view === "lyrics" && lines[li])
            Lyrics.seekTo(lines[li]);
    }
    function pillAct(a) {
        switch (a) {
        case "shuffle": TvMusic.setShuffle(!player.shuffle); break;
        case "prev": TvMusic.prev(); break;
        case "play": TvMusic.toggle(); break;
        case "next": TvMusic.next(); break;
        case "repeat": TvMusic.cycleRepeat(); break;
        case "like":
            if (has)
                TvMusic.setLiked(Soloist.trackUri, !liked, ok => {
                    if (!ok)
                        TvState.say("Spotify didn't answer", "error");
                });
            break;
        case "view": view = view === "lyrics" ? "queue" : "lyrics"; break;
        }
    }
    function point(s, i, press) {
        if (!keys || !press && !TvState.pointerLive())
            return;
        spot = s;
        if (s === "pills")
            act = i;
        else if (s === "list")
            li = i;
        if (press)
            ok();
    }
    // the list's focus leaves with the panel it was in
    onViewChanged: if (spot === "list") spot = "pills"

    // the position, stepped once a second while it plays (the lyrics have their own finer clock)
    property real at: 0
    Timer {
        running: mn.playing && mn.shown
        triggeredOnStart: true
        interval: 1000
        repeat: true
        onTriggered: mn.at = TvMusic.songPos()
    }
    Connections {
        target: mn.player
        function onPositionChanged() { if (!mn.playing) mn.at = TvMusic.songPos(); }
        function onTrackTitleChanged() { mn.at = TvMusic.songPos(); }
    }

    // ---- layout ----
    readonly property int _coverX: 112
    readonly property int _coverY: 132
    readonly property int _cover: 440
    readonly property int _leftW: 560
    readonly property int _panelX: 728
    readonly property int _footY: 816

    // entrance: the cover settles, the text and the panel rise, the foot comes up
    SpringValue {
        id: inK
        target: mn.shown ? 1 : 0
        stiffness: 260
        ratio: 0.85
        epsilon: 0.002
    }

    // ---- cover + title ----
    Item {
        x: mn._coverX
        y: mn._coverY
        width: mn._leftW
        height: 620
        opacity: inK.value
        scale: 0.94 + 0.06 * inK.value

        SpringValue {
            id: breathe
            target: mn.playing ? 1 : 0.94
            stiffness: 260
            ratio: 0.7
            epsilon: 0.001
        }
        Item {
            id: platter
            width: mn._cover
            height: mn._cover
            scale: breathe.value

            // ambient tonal halo behind the cover
            Rectangle {
                anchors.centerIn: parent
                width: parent.width + 44
                height: parent.height + 44
                SpringValue {
                    id: mnHaloRad
                    target: mn.playing ? parent.width / 2 : Motion.shapeExtraLarge + 18
                    stiffness: 380
                    ratio: 0.8
                    epsilon: 0.1
                }
                radius: mnHaloRad.value
                color: Qt.alpha(TvState.accent, mn.playing ? 0.16 : 0.06)
                Behavior on color { ColorFade {} }
            }
            // vinyl rim frame
            Rectangle {
                anchors.centerIn: parent
                width: parent.width + 16
                height: parent.height + 16
                SpringValue {
                    id: mnRimRad
                    target: mn.playing ? parent.width / 2 : Motion.shapeExtraLarge + 6
                    stiffness: 380
                    ratio: 0.8
                    epsilon: 0.1
                }
                radius: mnRimRad.value
                color: Qt.alpha(Colors.surface_container_lowest, 0.85)
            }
            TvShapeArt {
                id: cover
                anchors.fill: parent
                source: mn.has ? mn.player.trackArtUrl : ""
                restShape: "squircle"
                focusShape: "circle"
                // a record while it plays
                active: mn.playing
                sourceSize: 720
            }
            // tactile vinyl center ring & spindle hole when playing
            Rectangle {
                anchors.centerIn: parent
                width: 44
                height: 44
                radius: width / 2
                color: Qt.alpha(Colors.surface_container_highest, 0.92)
                opacity: mn.playing && cover.loaded ? 1 : 0
                Behavior on opacity { Fade {} }
                Rectangle {
                    anchors.centerIn: parent
                    width: 14
                    height: 14
                    radius: width / 2
                    color: Colors.surface_dim
                }
            }
        }
        Column {
            anchors.top: platter.bottom
            anchors.topMargin: 28
            width: parent.width
            spacing: 4
            SwapText {
                width: parent.width
                role: "headlineMedium"
                preset: "hero"
                emphasized: true
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                jp: mn._isJp(value)
                value: mn.has ? mn.player.trackTitle : "Nothing playing"
            }
            SwapText {
                width: parent.width
                role: "titleLarge"
                color: TvState.accent
                elide: Text.ElideRight
                jp: mn._isJp(value)
                value: mn.has ? mn.player.trackArtist : ""
            }
            SwapText {
                width: parent.width
                visible: value !== ""
                role: "bodyLarge"
                color: Colors.on_surface_variant
                elide: Text.ElideRight
                jp: mn._isJp(value)
                value: mn.has ? mn.player.trackAlbum : ""
            }
        }
    }

    // ---- right panel: framed lyrics or queue ----
    Rectangle {
        id: panelCard
        x: mn._panelX
        y: 116
        width: parent.width - x - 64
        height: mn._footY - y - 28
        radius: Motion.shapeExtraLarge
        color: Qt.alpha(Colors.surface_container_low, 0.62)
        opacity: inK.value
        transform: Translate { y: 24 * (1 - inK.value) }

        // header bar with mode indicator & toggle chip
        Item {
            id: panelHead
            x: 28
            y: 14
            width: parent.width - 56
            height: 52

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: mn.view === "queue" ? "queue_music" : "lyrics"
                    size: 24
                    color: TvState.accent
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleLarge"
                    preset: "editorial"
                    emphasized: true
                    text: mn.view === "queue" ? "Up next" : "Synced lyrics"
                }
            }

            Rectangle {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: 36
                width: modeRow.implicitWidth + 28
                radius: height / 2
                color: TvState.tonal
                Behavior on color { ColorFade {} }
                StateLayer {
                    tint: TvState.onTonal
                    hovered: modeHover.hovered
                    pressed: modeTap.pressed
                }
                Row {
                    id: modeRow
                    anchors.centerIn: parent
                    spacing: 8
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: mn.view === "queue" ? "lyrics" : "queue_music"
                        size: 18
                        color: TvState.onTonal
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        preset: "badge"
                        emphasized: true
                        color: TvState.onTonal
                        text: mn.view === "queue" ? "Show lyrics" : "Up next · " + mn.queue.length
                    }
                }
                HoverHandler {
                    id: modeHover
                    cursorShape: Qt.PointingHandCursor
                }
                TapHandler {
                    id: modeTap
                    gesturePolicy: TapHandler.WithinBounds
                    onTapped: mn.view = mn.view === "lyrics" ? "queue" : "lyrics"
                }
            }
        }

        // subtle hairline separator
        Rectangle {
            x: 24
            y: 72
            width: parent.width - 48
            height: 1
            color: Qt.alpha(Colors.outline_variant, 0.35)
        }

        Item {
            id: panel
            x: 24
            y: 84
            width: parent.width - 48
            height: parent.height - y - 20
            clip: true

            // lyrics
            Item {
                id: lyr
                anchors.fill: parent
                opacity: mn.view === "lyrics" ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade { speed: "default" } }

                // the line in the middle of it all: the focused one while the keys walk the lines, else the sung one
                readonly property int centre: mn.spot === "list" && mn.view === "lyrics" ? mn.li : Math.max(0, Lyrics.activeIndex)
                SpringValue {
                    id: scrollY
                    target: lyrRep.count > lyr.centre && lyrRep.itemAt(lyr.centre)
                        ? lyr.height * 0.34 - lyrRep.itemAt(lyr.centre).y : 0
                    stiffness: 220
                    ratio: 0.9
                    epsilon: 0.3
                }
                Column {
                    id: lyrCol
                    width: parent.width
                    y: scrollY.value
                    spacing: 12
                    Repeater {
                        id: lyrRep
                        model: mn.lines
                        Item {
                            id: line
                            required property var modelData
                            required property int index
                            readonly property bool sung: index === Lyrics.activeIndex
                            readonly property bool focused: mn.keys && mn.spot === "list" && mn.view === "lyrics" && mn.li === index
                            readonly property int dist: Lyrics.activeIndex < 0 ? 99 : Math.abs(index - Lyrics.activeIndex)
                            readonly property real _vy: y + scrollY.value
                            readonly property real _edge: _vy < -4 || _vy + height > lyr.height + 4 ? 0
                                : _vy < 20 || _vy + height > lyr.height - 16 ? 0.15 : 1
                            readonly property real _baseOp: line.focused || line.sung ? 1 : line.dist === 1 ? 0.72 : line.dist === 2 ? 0.5 : line.index < Lyrics.activeIndex ? 0.32 : 0.42
                            width: lyrCol.width
                            height: t.implicitHeight + 20
                            Rectangle {
                                anchors.fill: parent
                                radius: line.focused ? Motion.shapeLarge : Motion.shapeMedium
                                color: line.focused ? TvState.accentContainer : line.sung ? Qt.alpha(TvState.accentContainer, 0.38) : "transparent"
                                Behavior on color { ColorFade {} }
                                StateLayer {
                                    tint: line.focused ? TvState.onAccentContainer : Colors.on_surface
                                    focused: line.focused
                                }
                            }
                            Rectangle {
                                x: 10
                                anchors.verticalCenter: parent.verticalCenter
                                width: 4
                                height: Math.max(16, parent.height - 22)
                                radius: 2
                                color: line.focused ? TvState.onAccentContainer : TvState.accent
                                opacity: line.sung || line.focused ? 1 : 0
                                Behavior on opacity { Fade {} }
                            }
                            StyledText {
                                id: t
                                x: 28
                                y: 10
                                width: parent.width - 44
                                role: line.sung ? "headlineLarge" : "headlineSmall"
                                emphasized: line.sung || line.focused
                                jp: mn._isJp(text)
                                wrapMode: Text.WordWrap
                                text: line.modelData.gap ? "• • •" : line.modelData.text || ""
                                color: line.focused ? TvState.onAccentContainer : line.sung ? Colors.on_surface : Colors.on_surface_variant
                                opacity: line._baseOp * line._edge
                                Behavior on opacity { Fade {} }
                            }
                            HoverHandler { onHoveredChanged: if (hovered) mn.point("list", line.index, false) }
                            TapHandler {
                                gesturePolicy: TapHandler.WithinBounds
                                onTapped: mn.point("list", line.index, true)
                            }
                        }
                    }
                }
                Column {
                    anchors.centerIn: parent
                    visible: mn.lines.length === 0
                    spacing: 14
                    ShapeBadge {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 72
                        height: 72
                        shapeRest: "cookie9"
                        calmRest: false
                        busy: Lyrics.loading
                        color: TvState.accentContainer
                        Icon {
                            anchors.centerIn: parent
                            name: Lyrics.loading ? "hourglass_top" : "lyrics"
                            size: 32
                            color: TvState.onAccentContainer
                        }
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "titleLarge"
                        emphasized: true
                        text: Lyrics.loading ? "Looking for lyrics…" : mn.has ? "No synced lyrics" : "Nothing playing"
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: !Lyrics.loading && mn.has
                        role: "bodyMedium"
                        color: Colors.on_surface_variant
                        text: "Enjoy the music or switch to Up next"
                    }
                }
            }

            // queue
            Item {
                id: q
                anchors.fill: parent
                opacity: mn.view === "queue" ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade { speed: "default" } }

                SpringValue {
                    id: qScroll
                    target: mn.view === "queue" && mn.spot === "list" ? -Math.max(0, (mn.li - 3) * 84) : 0
                    stiffness: 380
                    ratio: 0.85
                    epsilon: 0.3
                }
                Column {
                    width: parent.width
                    y: qScroll.value
                    spacing: 4
                    Repeater {
                        model: mn.queue
                        Item {
                            id: qr
                            required property var modelData
                            required property int index
                            readonly property bool focused: mn.keys && mn.spot === "list" && mn.view === "queue" && mn.li === index
                            readonly property bool first: index === 0
                            readonly property bool last: index === mn.queue.length - 1
                            readonly property color _bg: qr.focused ? TvState.accentContainer : Qt.alpha(Colors.surface_container_high, 0.78)
                            readonly property color _fg: qr.focused ? TvState.onAccentContainer : Colors.on_surface
                            readonly property color _fg2: qr.focused ? Qt.alpha(TvState.onAccentContainer, 0.8) : Colors.on_surface_variant
                            width: parent.width
                            height: 80
                            SpringValue {
                                id: qrc
                                target: qr.focused ? 1 : 0
                                stiffness: 800
                                ratio: 0.8
                                epsilon: 0.002
                            }
                            readonly property real _in: Motion.shapeExtraSmall + (Motion.shapeLarge - Motion.shapeExtraSmall) * qrc.value
                            Rectangle {
                                anchors.fill: parent
                                topLeftRadius: qr.first ? Motion.shapeLarge : qr._in
                                topRightRadius: qr.first ? Motion.shapeLarge : qr._in
                                bottomLeftRadius: qr.last ? Motion.shapeLarge : qr._in
                                bottomRightRadius: qr.last ? Motion.shapeLarge : qr._in
                                color: qr._bg
                                Behavior on color { ColorFade {} }
                                StateLayer {
                                    tint: qr._fg
                                    focused: qr.focused
                                }
                            }
                            StyledText {
                                x: 18
                                width: 28
                                anchors.verticalCenter: parent.verticalCenter
                                horizontalAlignment: Text.AlignHCenter
                                role: "labelLarge"
                                emphasized: qr.focused
                                color: qr._fg2
                                text: String(qr.index + 1)
                            }
                            ClippingRectangle {
                                id: qa
                                x: 56
                                anchors.verticalCenter: parent.verticalCenter
                                width: 52
                                height: 52
                                SpringValue {
                                    id: qaRad
                                    target: qr.focused ? Motion.shapeMedium : Motion.shapeSmall
                                    stiffness: 800
                                    ratio: 0.6
                                    epsilon: 0.1
                                }
                                radius: qaRad.value
                                color: Colors.surface_container_highest
                                Icon {
                                    anchors.centerIn: parent
                                    name: "music_note"
                                    size: 24
                                    color: Colors.on_surface_variant
                                }
                                Image {
                                    anchors.fill: parent
                                    source: qr.modelData.art || ""
                                    sourceSize: Qt.size(104, 104)
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                }
                            }
                            Row {
                                id: qTrail
                                anchors.right: parent.right
                                anchors.rightMargin: 20
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 12
                                InfoPill {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: qr.modelData.from === "queue"
                                    text: "Queued"
                                    container: qr.focused ? Qt.alpha(TvState.onAccentContainer, 0.16) : TvState.tonal
                                    content: qr.focused ? TvState.onAccentContainer : TvState.onTonal
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    visible: (qr.modelData.ms || 0) > 0
                                    role: "labelLarge"
                                    color: qr._fg2
                                    text: mn._time((qr.modelData.ms || 0) / 1000)
                                }
                            }
                            Column {
                                anchors.left: qa.right
                                anchors.leftMargin: 18
                                anchors.right: qTrail.left
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                StyledText {
                                    width: parent.width
                                    role: "titleMedium"
                                    emphasized: qr.focused
                                    elide: Text.ElideRight
                                    jp: mn._isJp(text)
                                    text: qr.modelData.title
                                    color: qr._fg
                                }
                                StyledText {
                                    width: parent.width
                                    role: "bodyMedium"
                                    elide: Text.ElideRight
                                    jp: mn._isJp(text)
                                    text: qr.modelData.artist
                                    color: qr._fg2
                                }
                            }
                            HoverHandler { onHoveredChanged: if (hovered) mn.point("list", qr.index, false) }
                            TapHandler {
                                gesturePolicy: TapHandler.WithinBounds
                                onTapped: mn.point("list", qr.index, true)
                            }
                        }
                    }
                }
                Column {
                    anchors.centerIn: parent
                    visible: mn.queue.length === 0
                    spacing: 14
                    ShapeBadge {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 72
                        height: 72
                        shapeRest: "cookie9"
                        calmRest: false
                        color: TvState.accentContainer
                        Icon {
                            anchors.centerIn: parent
                            name: "queue_music"
                            size: 32
                            color: TvState.onAccentContainer
                        }
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "titleLarge"
                        emphasized: true
                        text: "Nothing up next"
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "bodyMedium"
                        color: Colors.on_surface_variant
                        text: "Play an album or playlist to fill the queue"
                    }
                }
            }
        }
    }

    // ---- foot: seek bar dock, then floating transport dock ----
    Item {
        x: mn._coverX
        y: mn._footY
        width: parent.width - 2 * mn._coverX
        height: 168
        opacity: inK.value
        transform: Translate { y: 32 * (1 - inK.value) }

        Rectangle {
            id: seek
            width: parent.width
            height: 60
            radius: Motion.shapeExtraLarge
            readonly property bool focused: mn.keys && mn.spot === "seek"
            color: Qt.alpha(focused ? Colors.surface_container_high : Colors.surface_container, 0.72)
            Behavior on color { ColorFade {} }
            StateLayer {
                tint: TvState.accent
                focused: seek.focused
            }
            SpringValue {
                id: seekGrow
                target: seek.focused ? 1 : 0
                stiffness: 800
                ratio: 0.7
                epsilon: 0.002
            }
            StyledText {
                id: t0
                x: 28
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                preset: "clock"
                emphasized: seek.focused
                active: seek.focused
                color: seek.focused ? TvState.accent : Colors.on_surface_variant
                text: mn._time(mn.at)
            }
            WavyProgress {
                anchors.left: t0.right
                anchors.leftMargin: 20
                anchors.right: t1.left
                anchors.rightMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                height: 20 + 8 * seekGrow.value
                thickness: 6 + 2 * seekGrow.value
                handle: seek.focused
                waving: mn.playing && mn.shown
                value: mn.has && mn.player.length > 0 ? mn.at / mn.player.length : 0
                activeColor: TvState.accent
                trackColor: TvState.tonal
                TapHandler {
                    gesturePolicy: TapHandler.WithinBounds
                    onTapped: (point) => {
                        if (mn.has && mn.player.length > 0)
                            TvMusic.seek(point.position.x / parent.width * mn.player.length);
                        mn.at = TvMusic.songPos();
                    }
                }
                HoverHandler { onHoveredChanged: if (hovered) mn.point("seek", 0, false) }
            }
            StyledText {
                id: t1
                anchors.right: parent.right
                anchors.rightMargin: 28
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                preset: "clock"
                color: Colors.on_surface_variant
                text: mn.has ? mn._time(mn.player.length) : ""
            }
        }

        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 78
            width: transportDock.implicitWidth + 24
            height: 76
            radius: height / 2
            color: Qt.alpha(Colors.surface_container, 0.72)

            Row {
                id: transportDock
                anchors.centerIn: parent
                spacing: 12
            Repeater {
                model: mn.acts
                Item {
                    id: slot
                    required property string modelData
                    required property int index
                    readonly property bool focused: mn.keys && mn.spot === "pills" && mn.act === index
                    readonly property bool pill: modelData === "play" || modelData === "view"
                    // Like and the panel swap are a group of their own, a little apart from the transport
                    readonly property int gap: modelData === "like" ? 32 : 0
                    width: (pill ? p.implicitWidth : 56) + gap
                    height: 56
                    TvPill {
                        id: p
                        x: slot.gap
                        visible: slot.pill
                        filled: slot.modelData === "play"
                        icon: slot.modelData === "play" ? (mn.playing ? "pause" : "play_arrow") : mn.view === "lyrics" ? "queue_music" : "lyrics"
                        text: slot.modelData === "play" ? (mn.playing ? "Pause" : "Play") : mn.view === "lyrics" ? "Queue" : "Lyrics"
                        focused: slot.focused
                        pressed: slot.focused && TvState.pressing
                        onHovered: mn.point("pills", slot.index, false)
                        onClicked: mn.point("pills", slot.index, true)
                    }
                    TvBarButton {
                        visible: !slot.pill
                        x: slot.gap
                        readonly property bool on: slot.modelData === "shuffle" ? mn.player.shuffle
                            : slot.modelData === "repeat" ? mn.player.loopState !== MprisLoopState.None
                            : slot.modelData === "like" ? mn.liked : false
                        tonal: on
                        // toggles: outlined while off
                        filled: !(slot.modelData === "shuffle" || slot.modelData === "repeat" || slot.modelData === "like") || on
                        icon: slot.modelData === "shuffle" ? "shuffle"
                            : slot.modelData === "prev" ? "skip_previous"
                            : slot.modelData === "next" ? "skip_next"
                            : slot.modelData === "repeat" ? (mn.player.loopState === MprisLoopState.Track ? "repeat_one" : "repeat")
                            : "favorite"
                        focused: slot.focused
                        onClicked: mn.point("pills", slot.index, true)
                        HoverHandler { onHoveredChanged: if (hovered) mn.point("pills", slot.index, false) }
                    }
                }
            }
        }
        }
    }
}
