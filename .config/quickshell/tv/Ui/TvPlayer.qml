import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The player page: TV's own player view (Ui/TvYtView on the installed M3e plugin's core) inside TV; anime gets it in
// its `anime` mode (m3e-mpv's subtitle line, word card, mining and immersion tracking under TV's controls; R4b
// 2026-11-15, it replaced m3e-mpv's whole PlayerView). Opening, the item's poster on the right grows to
// fill the screen and the video fades in over it; Back pauses and the paused video shrinks back into the poster.
// The core lives on (paused) after Back, for the "Now playing" card; Home pauses it (unless it plays: then the mini
// player below), hiding TV quits it (TvState resets).
// G4 picture-in-picture: Back, Home or a tab change while the video PLAYS shrinks the frame into the bottom-right
// corner instead (TvState.mini; 480×270, shapeLarge, level 3) and it plays on while you browse: no controls or
// subtitles there (TvYtView.mini), a wavy progress line at its foot, the title and a pause/close row while hovered or
// focused (it is the top bar's stop after power). P / OK / a click grows it back; Space and the media keys pause it;
// Back on it / right click / ✕ stop it (paused, like a paused Back); the end of the file stops it too. A key-focused
// card under it stashes it off the right edge (a strip stays) until the focus moves on.
// Keys go to the view's key() (never to mpv).
// A queue (TvState.playing.queue: the next episodes, a playlist's videos) goes into mpv's playlist, so mpv plays on
// by itself; the files carry their start (YouTube's own position) as a per-file option. Ui/TvUpNext shows what
// comes next over the paused video (Down takes the keys there) and counts down at the end of the last file.
// Socket: the shared /tmp/m3e-mpv-socket (so the main shell's media and immersion chips follow it), unless a
// standalone m3e-mpv already answers there; then a private one. Chosen when the core is created.
// YouTube videos get the view's YouTube mode on a private socket instead (no immersion tracking, TV's own positions),
// so the main shell never sees them. One core at a time: the item's kind picks it.
Item {
    id: tp

    readonly property bool open: TvState.playerOpen
    // the page fully covers the screen: the stage below can stop drawing
    readonly property bool covering: open && zoom.value > 0.999
    readonly property var view: loader.item
    readonly property var player: view ? view.player : null
    onPlayerChanged: TvState.core = player
    // a YouTube item plays in TvYtView's YouTube mode, anything else in its anime mode
    readonly property bool yt: !!TvState.playing && !!TvState.playing.item && TvState.playing.item.kind === "youtube"
    readonly property bool ownCore: yt
    // the core has a render context (loadfile before that fails); a kind change makes a new core
    property bool coreReady: false

    visible: open || zoom.value > 0.001 || _miniFrom

    // ---- G4 mini player ----
    // the frame sits in (or grows from, or fades out of) the corner, rather than the poster / tile it came from
    property bool _miniFrom: false
    readonly property rect miniRect: Qt.rect(width - TvMetrics.miniMargin - TvMetrics.miniW + stash.value * (TvMetrics.miniMargin + TvMetrics.miniW - 56),
        height - TvMetrics.miniMargin - TvMetrics.miniH, TvMetrics.miniW, TvMetrics.miniH)
    // the keys focus a card under the corner: the mini player stashes itself off the right edge (a 56 px strip of it
    // stays, like Android's picture-in-picture stash) until the focus moves off; a click on the strip grows it as
    // ever. Keys only: a hovered card never moves it. Checked ten times a second, only while it is mini.
    property bool _stash: false
    function _underMini() {
        const c = TvState.focusedCard;
        if (!c || !c.visible || TvState.pointerMode || TvState.zone === "tabs")
            return false;
        const r = c.mapToItem(tp, 0, 0, c.width, c.height);
        const mx = width - TvMetrics.miniMargin - TvMetrics.miniW, my = height - TvMetrics.miniMargin - TvMetrics.miniH;
        return r.x < mx + TvMetrics.miniW && r.x + r.width > mx && r.y < my + TvMetrics.miniH && r.y + r.height > my;
    }
    Timer {
        interval: 100
        repeat: true
        running: TvState.mini && !tp.open
        onTriggered: tp._stash = tp._underMini()
        onRunningChanged: if (!running) tp._stash = false
    }
    SpringValue {
        id: stash
        target: tp._stash ? 1 : 0
        stiffness: 380
        ratio: 0.85
        epsilon: 0.002
    }
    readonly property bool miniFocus: TvState.mini && TvState.zone === "tabs" && TvState.barItem === "mini" && !TvState.page
    // shown in the corner: 1 while mini (or growing out of it), fades to 0 when stopped
    SpringValue {
        id: miniFade
        target: TvState.mini || tp.open ? 1 : 0
        stiffness: 320
        ratio: 1
        epsilon: 0.002
        onValueChanged: if (value < 0.003 && !TvState.mini && !tp.open) tp._miniFrom = false
    }
    SpringValue {
        id: miniGrow
        target: tp.miniFocus ? TvMetrics.focusScale : 1
        stiffness: 800
        ratio: 0.6
        epsilon: 0.0005
    }
    function enterMini() {
        _miniFrom = true;
        TvState.mini = true;
        view.closePanel();
        view.controls.shown = false;
        view.mini = true;
    }
    function stopMini() {
        TvState.mini = false;
        if (view)
            view.mini = false;
        leave();
    }

    // the cheat sheet (Ui/TvHelp) opens on the keys of where the player is; the video pauses under it and plays on
    // when it closes (if it was playing)
    Binding {
        target: TvState
        property: "helpAt"
        value: !tp.open || !tp.view ? "" : upNext.keys ? "shelf" : tp.view.helpAt
    }
    property bool _helpPaused: false
    Connections {
        target: TvState
        function onSheetChanged() {
            if (TvState.sheet === "help") {
                if (tp.open && tp.player && !tp.player.paused) {
                    tp.player.setProperty("pause", true);
                    tp._helpPaused = true;
                }
            } else if (tp._helpPaused) {
                tp._helpPaused = false;
                if (tp.open && tp.player)
                    tp.player.setProperty("pause", false);
            }
        }
    }

    // ---- the zoom: 0 = over the item's poster, 1 = full screen ----
    SpringValue {
        id: zoom
        target: tp.open ? 1 : 0
        stiffness: tp.open ? 220 : 320
        ratio: tp.open ? 0.9 : 1
        epsilon: 0.0005
        // grown out of the corner: a later paused Back shrinks to the poster / middle again
        onValueChanged: if (value > 0.999 && tp.open && !TvState.mini) tp._miniFrom = false
    }
    readonly property var _it: TvState.playing ? TvState.playing.item : (TvState.page ? TvState.page.item : null)
    // the poster TvBackdrop stands on the right for this item (none: grow from the middle instead)
    readonly property string _poster: {
        const it = _it;
        if (!it)
            return "";
        if (it.backdropBlur && it.backdropPoster)
            return it.backdropPoster;
        return !it.backdropWide && it.backdrop ? it.backdrop : "";
    }
    // the poster stands on the right only behind a Details page (TvBackdrop with the page's item): the player grows
    // from it only when it opened over one (Home's tiles, the Anime rows have no poster there)
    property bool _overDetails: false
    onOpenChanged: if (open) _overDetails = TvState.stack.length > 1 && TvState.stack[TvState.stack.length - 2].kind === "details"
    // a page asked for its own place to grow from (Home's Resume tile)
    readonly property bool _tile: !_overDetails && TvState.playFrom.width > 0
    readonly property bool _hasPoster: _poster !== "" && _overDetails
    readonly property real _aspect: _it && _it.posterAspect ? _it.posterAspect : 2 / 3
    readonly property rect _from: {
        if (_miniFrom)
            return miniRect;
        if (_tile)
            return TvState.playFrom;
        if (!_hasPoster)
            return Qt.rect(width * 0.06, height * 0.06, width * 0.88, height * 0.88);
        const h = TvMetrics.posterH, w = Math.round(h * _aspect);
        return Qt.rect(TvMetrics.posterRight - w, TvMetrics.posterTop, w, h);
    }
    function _mix(a, b) { return a + (b - a) * zoom.value; }

    // the stage dims to black behind the growing frame
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: Math.min(1, zoom.value * 1.25)
    }

    // the mini card's lift (outside the clip)
    Elevation {
        x: frame.x
        y: frame.y
        width: frame.width
        height: frame.height
        scale: frame.scale
        radius: frame.radius
        level: 3
        opacity: tp._miniFrom ? miniFade.value * (1 - zoom.value) : 0
        visible: opacity > 0.01
    }

    ClippingRectangle {
        id: frame
        x: tp._mix(tp._from.x, 0)
        y: tp._mix(tp._from.y, 0)
        width: tp._mix(tp._from.width, tp.width)
        height: tp._mix(tp._from.height, tp.height)
        radius: (tp._miniFrom ? Motion.shapeLarge : Motion.shapeExtraLarge) * (1 - zoom.value)
        color: "black"
        // with a poster the frame sits exactly over it at 0; from a tile it shows at once (the loading cover has the
        // tile's art) and fades only in the last bit of a close; without either it fades; the mini one fades in place
        opacity: tp._miniFrom ? miniFade.value : tp._hasPoster ? 1 : tp._tile ? Math.min(1, zoom.value * 6) : zoom.value
        scale: tp._miniFrom ? miniGrow.value : 1

        // the player at full size, scaled to cover the frame (the video crops to the poster's shape)
        Item {
            id: content
            width: tp.width
            height: tp.height
            anchors.centerIn: parent
            scale: Math.max(frame.width / Math.max(1, tp.width), frame.height / Math.max(1, tp.height))
            enabled: tp.open

            // A wheel notch = Up/Down (controls → seek bar → buttons → Up next). The settings sheet and the
            // Up next strip take their own wheel first. One step per notch, and a spin can't run through every zone
            // in one go (like held Up/Down, which don't repeat here).
            property real _wy: 0
            property double _wAt: 0
            WheelHandler {
                enabled: !!tp.view
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    if (Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y))
                        return;
                    content._wy += event.angleDelta.y;
                    if (Math.abs(content._wy) < 120)
                        return;
                    const name = content._wy < 0 ? "down" : "up";
                    content._wy = 0;
                    const now = Date.now();
                    if (now - content._wAt < 180)
                        return;
                    content._wAt = now;
                    if (upNext.keys)
                        upNext.key(name);
                    else
                        tp.view.key(name, false, true);
                }
            }

            Loader {
                id: loader
                anchors.fill: parent
                active: TvState.playing !== null && (tp.ownCore || tp.socket !== "")
                sourceComponent: tp.ownCore ? ytView : animeView
                onLoaded: {
                    tp.coreReady = false;
                    if (tp.open)
                        item.forceActiveFocus();
                }
                // (two components, so a kind change makes a new core on its own socket)
                Component {
                    id: animeView
                    TvYtView {
                        anime: true
                        ipcSocket: tp.socket
                        item: TvState.playing ? TvState.playing.item : null
                        title: TvState.playing ? TvState.playing.title : ""
                        onDownPressed: upNext.enter()
                        hasNext: tp.nextList.length > 0
                        onNextRequested: tp.pickNext(0)
                        ended: tp.ended
                        nextItems: tp.nextList.map(x => x.card)
                        onPickRequested: i => tp.pickNext(i)
                        tall: upNext.shown
                        shelfUp: upNext.shown
                        hasShelf: tp.shelfList.length > 0 || tp.shelfTabs.length > 0
                        clearTop: upNext.shown ? upNext.stripTop : -1
                    }
                }
                Component {
                    id: ytView
                    TvYtView {
                        ipcSocket: tp.ytSocket
                        item: TvState.playing ? TvState.playing.item : null
                        title: TvState.playing ? TvState.playing.title : ""
                        // Down from the buttons: the shelf (Up next's cards, About & comments tabs), playing or not
                        onDownPressed: upNext.enter()
                        // the ⏭ button plays Up next's first video
                        hasNext: tp.nextList.length > 0
                        onNextRequested: tp.pickNext(0)
                        // the end of the last video: its own end screen (Up next's cards, the countdown)
                        ended: tp.ended
                        nextItems: tp.nextList.map(x => x.card)
                        onPickRequested: i => tp.pickNext(i)
                        // Up next over it: the gradient reaches up behind the strip, the subtitles go above it
                        tall: upNext.shown
                        shelfUp: upNext.shown
                        hasShelf: tp.shelfList.length > 0 || tp.shelfTabs.length > 0
                        clearTop: upNext.shown ? upNext.stripTop : -1
                    }
                }
            }

            TvUpNext {
                id: upNext
                anchors.fill: parent
                // TvYtView's Down moves between its own zones and opens Up next from the buttons
                downKey: false
                scrim: false
                // SmartTube-style choice tabs for both YouTube (Queue, More from channel, Chapters, Recommended,
                // Subscriptions, plus About & Comments actions) and Anime (Seasons/parts or Episodes, plus Chapters)
                tabs: tp.shelfTabs
                tabSel: tp.shelfTabSel
                home: tp.shelfHome
                onTabPicked: i => {
                    const t = tp.shelfTabs[i];
                    if (!t)
                        return;
                    if (t.action) {
                        if (tp.view && tp.yt)
                            tp.view.openPanel(t.key);
                        return;
                    }
                    tp.shelfKey = t.key;
                    if (t.partKey) {
                        const p = tp.shelfParts.find(x => x.key === t.partKey);
                        if (p)
                            TvAnime.wantFrames(p);
                    }
                }
                // (closed, it opens on the default tab again)
                onShownChanged: if (!shown) tp.shelfKey = ""
                active: tp.open && !!tp.player && zoom.value > 0.95 && !(tp.view && (tp.view.panelUp || tp.view.endUp || tp.view.sheetUp))
                items: tp.shelfList.map(x => x.card)
                label: tp.ownCore ? tp.nextLabel : "Episodes"
                // Replaces the controls in-place at the bottom of the screen
                above: tp.height - 24
                hole: null
                paused: false
                // (the view has its own end screen)
                ended: false
                onPick: i => tp.pickShelf(i)
                onLeave: if (tp.view) {
                    tp.view.zone = "buttons";
                    tp.view.controls.show();
                    tp.view.forceActiveFocus();
                }
                onKeepCard: if (tp.view && tp.view.controls.shown) tp.view.controls.arm(); else if (tp.view) tp.view.controls.show()
            }
        }

        // the poster over the video until frames play (opening), and back over it as the frame shrinks (closing)
        Image {
            anchors.fill: parent
            source: tp._poster
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.height: TvMetrics.posterH
            opacity: tp.open ? art.value : 1 - zoom.value
            visible: tp._hasPoster && !tp._miniFrom && opacity > 0.001
        }
        // loading: until the new file's first frame plays, a cover hides the last file's frame (mpv keeps it
        // up while the next one opens): the file's art, dimmed, with the title and a loading indicator. It fades
        // out as frames come; a poster item shows its poster instead of the art.
        Item {
            id: cover
            anchors.fill: parent
            opacity: load.value
            visible: opacity > 0.001

            Image {
                anchors.fill: parent
                source: tp._hasPoster ? "" : (TvState.playing ? TvState.playing.art : "")
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: 1280
                visible: !tp._hasPoster
            }
            Rectangle {
                anchors.fill: parent
                color: "black"
                opacity: tp._hasPoster ? 0.35 : 0.6
            }
            Column {
                anchors.centerIn: parent
                width: Math.min(parent.width - 96, 1100)
                spacing: 28
                LoadingIndicator {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 96
                    height: 96
                    contained: true
                    containerColor: TvState.accentContainer
                    color: TvState.onAccentContainer
                    running: cover.visible
                }
                StyledText {
                    readonly property bool _jp: /[぀-ヿ一-鿿]/.test(text)
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    role: "headlineMedium"
                    emphasized: true
                    jp: _jp
                    color: "white"
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    text: TvState.playing ? TvState.playing.title : ""
                    visible: text !== "" && zoom.value > 0.6
                }
            }
        }
        SpringValue {
            id: load
            target: tp.open && !tp.videoUp ? 1 : 0
            stiffness: 260
            ratio: 1
            epsilon: 0.002
        }
        SpringValue {
            id: art
            target: tp.videoUp && zoom.value > 0.95 ? 0 : 1
            stiffness: 260
            ratio: 1
            epsilon: 0.002
        }
    }

    // ---- the mini card's face: pointer, title, pause / close, progress ----
    Item {
        id: miniFace
        x: frame.x
        y: frame.y
        width: frame.width
        height: frame.height
        scale: frame.scale
        visible: TvState.mini && !tp.open
        opacity: miniFade.value
        readonly property bool lit: miniHover.hovered || tp.miniFocus
        // the overlay card swallows the pointer (handlers alone would leak to the rows under it)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => mouse.button === Qt.RightButton ? TvState.stopMini() : TvState.growMini()
        }
        HoverHandler { id: miniHover }

        // title + buttons over a top scrim, while hovered or focused
        Item {
            anchors.fill: parent
            opacity: miniFace.lit ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            Rectangle {
                width: parent.width
                height: 80
                topLeftRadius: Motion.shapeLarge
                topRightRadius: Motion.shapeLarge
                color: Qt.alpha(Colors.surface_container_lowest, 0.78)
            }
            StyledText {
                x: 20
                y: 20
                width: parent.width - 40 - 2 * 56 - 16
                role: "titleMedium"
                emphasized: true
                color: "white"
                elide: Text.ElideRight
                jp: /[぀-ヿ一-鿿]/.test(text)
                text: TvState.playing ? TvState.playing.title : ""
            }
            Row {
                anchors.right: parent.right
                anchors.rightMargin: 12
                y: 12
                spacing: 8
                height: 56
                TvBarButton {
                    icon: tp.player && tp.player.paused ? "play_arrow" : "pause"
                    onClicked: TvState.pauseMini()
                }
                TvBarButton {
                    icon: "close"
                    onClicked: TvState.stopMini()
                }
            }
        }
        // where it is, always (thin, at the foot, over a flat tonal bar so bright video can't hide it)
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 36
            bottomLeftRadius: Motion.shapeLarge
            bottomRightRadius: Motion.shapeLarge
            color: Qt.alpha(Colors.surface_container_lowest, 0.72)
        }
        WavyProgress {
            x: 20
            width: parent.width - 40
            y: parent.height - height - 12
            height: 12
            thickness: 4
            amplitude: 2
            waving: !!tp.player && !tp.player.paused
            showStop: false
            value: tp.player && tp.player.duration > 0 ? tp.player.timePos / tp.player.duration : 0
            activeColor: TvState.accent
            trackColor: Qt.alpha("white", 0.4)
        }
    }

    // ---- the core ----
    property string socket: ""
    property string _pending: ""
    // frames are playing for the current file (the poster can fade)
    property bool videoUp: false
    readonly property string sharedSocket: "/tmp/m3e-mpv-socket"
    readonly property string privateSocket: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/qs-tv-mpv.sock"
    readonly property string ytSocket: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/qs-tv-yt.sock"

    Connections {
        target: TvState
        function onPlayRequested(path) { tp.load(path); }
        function onPlayerKey(name) {
            if (!tp.player) {
                // no core yet (still loading): Back still leaves
                if (name === "back")
                    TvState.back();
                return;
            }
            if (upNext.keys) {
                upNext.key(name);
                return;
            }
            tp.view.key(name, false);
        }
        function onPlayerOpenChanged() {
            if (TvState.playerOpen) {
                // out of the corner: the frame grows from it (play() of something new cleared mini first)
                tp._miniFrom = TvState.mini;
                TvState.mini = false;
                if (tp.view) {
                    tp.view.mini = false;
                    tp.view.forceActiveFocus();
                    if (tp.player && tp.player.paused)
                        tp.view.controls.show();
                }
            } else if (tp.player && tp.view && !tp.player.paused && !tp.ended && TvState.shown) {
                tp.enterMini();
            } else {
                tp.leave();
            }
        }
        function onPlayerSeek(by) { if (tp.player) tp.player.command(["seek", String(by), "relative"]); }
        function onMiniCmd(name) {
            if (!tp.player)
                return;
            if (name === "pause")
                tp.player.command(["cycle", "pause"]);
            else if (name === "stop")
                tp.stopMini();
        }
        // leaving TV quits the core (saving the position); its shutdown clears TvState.playing
        function onShownChanged() { if (!TvState.shown && tp.player) tp.player.command(["quit-watch-later"]); }
    }

    function load(path) {
        if (!player || !coreReady) {
            _loading();
            _pending = path;
            if (!ownCore && socket === "" && !probe.running)
                probe.running = true;
            return;
        }
        if (player.path === path && !player.idle) {
            player.setProperty("pause", false);
            return;
        }
        _loading();
        // the queue from this file on: the first replaces mpv's playlist, the rest append
        const p = TvState.playing;
        const all = p && p.queue ? p.queue : [{ path: path, start: 0 }];
        const from = Math.max(0, all.findIndex(q => q.path === path));
        const queue = all.slice(from);
        if (from > 0)
            TvState.playing = Object.assign({}, p, { queue: queue, at: 0 });
        if (queue.some(q => /^https?:/.test(q.path)))
            _streamOptions();
        const opts = q => q.start > 0 ? ["-1", "start=" + Math.floor(q.start)] : [];
        player.command(["loadfile", queue[0].path, "replace"].concat(opts(queue[0])));
        for (const q of queue.slice(1))
            player.command(["loadfile", q.path, "append"].concat(opts(q)));
        player.setProperty("pause", false);
    }

    // paused with the control card up (Enter, a pause), the card stays until play resumes, like a TV player's
    // (m3e-mpv's own card hides 1.5 s after the pointer leaves); Up next shows above it meanwhile
    Timer {
        running: tp.open && !!tp.player && tp.player.paused && !!tp.view && tp.view.controls.shown
        interval: 1000
        repeat: true
        onTriggered: tp.view.controls.arm()
    }

    // ---- up next ----
    // the last file played to its end (not a live stream: at the live edge mpv can report the end for a moment);
    // anime: any episode (its core keeps each file open at the end, A2)
    onEndedChanged: {
        if (ended && TvState.checkSleepOnEpisodeEnd())
            return;
        if (ended && TvState.mini)
            stopMini();
    }
    readonly property bool ended: !!player && player.eofReached && (!ownCore || player.playlistPos >= player.playlistCount - 1)
        && !(TvState.playing && TvState.playing.item && TvState.playing.item.live)
    // [{ card: { title, sub, byline, art, glyph, from }, at: mpv playlist index } | { card, at: -1, entry: a details-list
    // entry } | { card, at: -1, item: a feed item }]. A YouTube video past its queue: the channel's videos (up to
    // 10), then Recommended up to 16, so the end screen is never thin. An anime part's last episode: { card, at: -1,
    // part: a franchise part }: the part after it first (the end screen's hero, no countdown), then the franchise's others.
    readonly property var nextList: {
        const p = TvState.playing;
        TvYouTube.thumbsRev;
        if (!p)
            return [];
        const q = p.queue || [], it = p.item || {};
        if (q.length > p.at + 1)
            return q.slice(p.at + 1, p.at + 13).map((x, k) => {
                const ep = x.n !== undefined && x.n !== "";
                return { at: p.at + 1 + k,
                    // an episode is "Episode 9" (the show is the one playing), on its own frame (TvAnime's, made
                    // for the Anime page's strip), its number standing in until the frame is made
                    card: { title: ep ? "Episode " + x.n : x.title, sub: x.len || "", glyph: it.glyph || "movie", from: "queue",
                        byline: it.kind === "anime" ? it.title || "" : "", numeral: ep ? String(x.n) : "",
                        art: x.vid ? x.art || TvYouTube.thumbOf(x.vid) : x.art || TvAnime.frameOf(x.path) }
                };
            });
        if (it.kind === "anime") {
            const fr = TvAnime.franchiseOf(it);
            if (!fr)
                return [];
            const next = TvAnime.partAfter(it);
            const rest = fr.parts.filter(x => x.key !== it.key && !(next && x.key === next.key));
            const parts = next ? [next].concat(rest) : rest;
            return parts.map(x => ({ at: -1, part: x, card: { title: x.partLabel || x.title, byline: x.title, from: "part",
                next: !!next && x.key === next.key, glyph: "movie", action: x.primary || "Play", sub: x.movie ? x.duration || "" : x.episodes + (x.episodes === 1 ? " episode" : " episodes"),
                art: TvAnime.stillOf(x) || x.banner || x.thumb || "", poster: x.poster || "", watched: x.finished } }));
        }
        if (it.kind !== "youtube")
            return [];
        const m = /(?:v=|youtu\.be\/|shorts\/|live\/)([\w-]{11})/.exec(p.path || "");
        const have = {};
        have[m ? m[1] : it.vid || ""] = true;
        const out = [];
        for (const e of it.playlist ? [] : it.list || []) {
            if (out.length >= 10)
                break;
            if (have[e.vid] || e.live || e.url === p.path)
                continue;
            have[e.vid] = true;
            out.push({ at: -1, entry: e, card: { title: e.title, sub: e.len || "", byline: e.byline || "", from: "channel",
                glyph: "smart_display", art: TvYouTube.thumbOf(e.vid) } });
        }
        for (const r of TvYouTube.rec) {
            if (out.length >= 16)
                break;
            if (r.playlist || r.live || r.upcoming || !r.vid || have[r.vid])
                continue;
            have[r.vid] = true;
            out.push({ at: -1, item: r, card: { title: r.title, sub: r.duration || "", byline: r.byline || "", from: "rec",
                glyph: "smart_display", art: r.thumb || TvYouTube.thumbOf(r.vid) } });
        }
        return out;
    }
    readonly property string nextLabel: {
        const p = TvState.playing, it = p ? p.item || {} : {};
        if (p && (p.queue || []).length > p.at + 1)
            return it.kind === "anime" ? "Next episodes" : "Up next";
        return it.channel && nextList.length > 0 && nextList.every(x => x.card.from === "channel") ? "More from " + it.channel : "Up next";
    }
    // ---- the player's More videos / Episodes shelf (Down): choice tabs for YouTube & Anime ----
    // shelfKey: the tab the shelf shows ("" = default: playing part for anime, queue/channel/rec for YouTube)
    property string shelfKey: ""
    readonly property string _vid: {
        const p = TvState.playing;
        if (!p)
            return "";
        const m = /(?:v=|youtu\.be\/|shorts\/|live\/)([\w-]{11})/.exec(p.path || "");
        return m ? m[1] : (p.item && p.item.vid || "");
    }
    readonly property var _ytEntry: {
        const p = TvState.playing, it = p && p.item;
        if (!it || !it.playlist || !(it.list || []).length)
            return null;
        return it.list.find(e => e.vid === _vid || e.url === p.path) || null;
    }
    readonly property string _ytChannelId: _ytEntry ? _ytEntry.channelId || "" : (TvState.playing && TvState.playing.item ? TvState.playing.item.channelId || "" : "")
    readonly property string _ytChannel: _ytEntry ? _ytEntry.channel || "" : (TvState.playing && TvState.playing.item ? TvState.playing.item.channel || "" : "")
    on_YtChannelIdChanged: if (yt && _ytChannelId !== "") {
        const it = TvState.playing && TvState.playing.item;
        if (!it || it.playlist || !(it.list || []).length)
            TvYouTube.channelTab(_ytChannelId, "videos", _ytChannel);
    }
    readonly property var _ytChannelCards: {
        if (!yt)
            return [];
        TvYouTube.thumbsRev;
        TvYouTube.positions;
        const p = TvState.playing, it = p ? p.item || {} : {}, v = _vid, chName = _ytChannel;
        if (!it.playlist && (it.list || []).length > 0) {
            return it.list.filter(e => !e.upcoming && e.vid).slice(0, 24).map(e => {
                const now = e.vid === v;
                return {
                    at: -1, entry: e, playing: now,
                    card: {
                        title: e.title, sub: e.len || "",
                        byline: [chName || e.channel, e.byline].filter(x => x).join(" · "),
                        glyph: "smart_display", playing: now,
                        watched: TvYouTube.watchedOf(e.vid, e.done ? 1 : e.progress),
                        progress: now ? -1 : TvYouTube.progressOf(e.vid, e.progress),
                        art: TvYouTube.thumbOf(e.vid)
                    }
                };
            });
        }
        const tab = _ytChannelId ? TvYouTube.chanTabs[_ytChannelId + "/videos"] : null;
        return _ytFeedCards(tab ? tab.items : []);
    }
    function _ytFeedCards(list) {
        TvYouTube.thumbsRev;
        TvYouTube.positions;
        const v = _vid;
        return (list || []).filter(r => !r.playlist && !r.upcoming && r.vid).slice(0, 24).map(r => {
            const now = r.vid === v;
            return {
                at: -1, item: r, playing: now,
                card: {
                    title: r.title, sub: r.duration || "",
                    byline: r.byline || r.channel || "",
                    glyph: "smart_display", playing: now,
                    watched: TvYouTube.watchedOf(r.vid, r.progress),
                    progress: now ? -1 : TvYouTube.progressOf(r.vid, r.progress),
                    art: r.thumb || TvYouTube.thumbOf(r.vid)
                }
            };
        });
    }
    readonly property var _ytQueueCards: {
        if (!yt)
            return [];
        TvYouTube.thumbsRev;
        TvYouTube.positions;
        const p = TvState.playing, it = p ? p.item || {} : {}, q = p ? p.queue || [] : [], v = _vid;
        if (it.playlist && (it.list || []).length > 0) {
            return it.list.map(e => {
                const now = e.vid === v || e.url === p.path;
                const at = q.findIndex(x => x.path === e.url || (x.vid && x.vid === e.vid));
                return {
                    at: at, part: it, entry: e, playing: now,
                    card: {
                        title: e.title, sub: e.len || "",
                        byline: [e.channel || it.channel, e.byline].filter(x => x).join(" · "),
                        numeral: String(e.n || ""), glyph: "playlist_play", playing: now,
                        watched: TvYouTube.watchedOf(e.vid, e.done ? 1 : e.progress),
                        progress: now ? -1 : TvYouTube.progressOf(e.vid, e.progress),
                        art: TvYouTube.thumbOf(e.vid)
                    }
                };
            });
        }
        return q.map((x, idx) => {
            const now = idx === p.at;
            return {
                at: idx, playing: now,
                card: {
                    title: x.title, sub: x.len || "",
                    byline: x.channel || it.channel || "",
                    numeral: String(idx + 1), glyph: it.glyph || "smart_display", playing: now,
                    watched: x.vid ? TvYouTube.watchedOf(x.vid, 0) : false,
                    progress: now || !x.vid ? -1 : TvYouTube.progressOf(x.vid, 0),
                    art: x.vid ? x.art || TvYouTube.thumbOf(x.vid) : x.art || ""
                }
            };
        });
    }
    readonly property var _chapterCards: {
        const chs = view ? view.chapters || [] : [];
        if (chs.length === 0)
            return [];
        TvYouTube.thumbsRev;
        TvAnime.frames;
        const p = TvState.playing;
        const tPos = player ? player.timePos : 0;
        const curCh = view ? view.chapterAt(tPos) : -1;
        const baseArt = yt
            ? (TvYouTube.thumbOf(_vid) || (p && p.art) || "")
            : (p ? TvAnime.frameOf(p.path) || (shelfPart ? TvAnime.stillOf(shelfPart) || shelfPart.banner || shelfPart.thumb || "" : "") : "");
        return chs.map((ch, i) => {
            const now = i === curCh;
            const done = !now && tPos >= ch.end;
            const prog = now && ch.end > ch.start ? Math.max(0.02, Math.min(1, (tPos - ch.start) / (ch.end - ch.start))) : -1;
            const startStr = view.fmt(ch.start);
            const durStr = view.fmt(Math.max(1, ch.end - ch.start));
            return {
                at: -1, chapter: ch.start, playing: now,
                card: {
                    title: ch.title || ("Chapter " + (i + 1)),
                    sub: startStr,
                    byline: "Chapter " + (i + 1) + " · " + durStr,
                    numeral: String(i + 1),
                    glyph: "bookmarks",
                    playing: now,
                    watched: done,
                    progress: prog,
                    art: baseArt
                }
            };
        });
    }
    readonly property var _anime: !ownCore && TvState.playing && TvState.playing.item && TvState.playing.item.kind === "anime" ? TvState.playing.item : null
    readonly property var shelfParts: {
        const fr = _anime ? TvAnime.franchiseOf(_anime) : null;
        return fr && fr.parts.length > 1 ? fr.parts : [];
    }
    readonly property var shelfTabs: {
        const chs = view ? view.chapters || [] : [];
        if (yt) {
            const p = TvState.playing, it = p ? p.item || {} : {}, q = p ? p.queue || [] : [];
            const out = [];
            if (q.length > 1)
                out.push({ key: "queue", label: it.playlist && it.title ? _short(it.title) : "Queue", icon: "playlist_play" });
            if (_ytChannelCards.length > 0)
                out.push({ key: "channel", label: _ytChannel ? "More from " + _short(_ytChannel) : "Channel", icon: "video_library" });
            if (chs.length > 0)
                out.push({ key: "chapters", label: "Chapters", icon: "bookmarks" });
            if (TvYouTube.rec.length > 0 || out.length === 0)
                out.push({ key: "rec", label: "Recommended", icon: "explore" });
            if (TvYouTube.subs.length > 0)
                out.push({ key: "subs", label: "Subscriptions", icon: "subscriptions" });
            out.push({ key: "about", label: "About", icon: "info", action: true },
                { key: "comments", label: "Comments", icon: "comment", action: true });
            return out;
        }
        const parts = shelfParts.map(x => ({ key: "part:" + x.key, partKey: x.key, label: _short(x.partLabel || x.title), icon: x.movie ? "movie" : "video_library" }));
        if (chs.length > 0) {
            const base = parts.length > 0 ? parts : (_anime ? [{ key: "part:" + _anime.key, partKey: _anime.key, label: "Episodes", icon: "video_library" }] : []);
            return base.concat([{ key: "chapters", label: "Chapters", icon: "bookmarks" }]);
        }
        return parts;
    }
    readonly property string shelfActiveKey: {
        if (shelfKey !== "" && shelfTabs.some(t => t.key === shelfKey && !t.action))
            return shelfKey;
        if (!ownCore && _anime)
            return "part:" + _anime.key;
        const first = shelfTabs.find(t => !t.action);
        return first ? first.key : "";
    }
    readonly property int shelfTabSel: shelfTabs.findIndex(t => t.key === shelfActiveKey)
    // (the franchise's copy is fresh: watched marks and progress follow the library)
    readonly property var shelfPart: {
        if (!_anime)
            return null;
        const active = shelfActiveKey;
        const key = active.startsWith("part:") ? active.slice(5) : _anime.key;
        const fr = TvAnime.franchiseOf(_anime);
        return (fr ? fr.parts.find(x => x.key === key) : null) || (key === _anime.key ? _anime : null);
    }
    // [{ card, at: mpv playlist index | -1, part, entry, item, chapter, playing }]
    readonly property var shelfList: {
        const key = shelfActiveKey;
        if (key === "chapters")
            return _chapterCards;
        if (yt) {
            if (key === "queue")
                return _ytQueueCards;
            if (key === "channel")
                return _ytChannelCards;
            if (key === "subs")
                return _ytFeedCards(TvYouTube.subs);
            if (key === "rec")
                return _ytFeedCards(TvYouTube.rec);
            return nextList;
        }
        if (!shelfPart)
            return nextList;
        const p = TvState.playing, part = shelfPart, q = p.queue || [];
        const mine = part.key === _anime.key;
        const showTitle = _short(part.partLabel || part.title);
        TvAnime.frames;
        if ((part.list || []).length === 0)
            return [{ at: -1, part: part, entry: null, playing: mine,
                card: { title: showTitle, sub: part.duration || "", byline: part.title || "", glyph: "movie", playing: mine,
                    watched: part.finished, progress: mine ? -1 : part.progress, art: TvAnime.stillOf(part) || part.banner || part.thumb || "" } }];
        return part.list.map(e => {
            const now = mine && e.path === p.path;
            const at = mine ? q.findIndex(x => x.path === e.path) : -1;
            const epLabel = e.n !== undefined && e.n !== "" ? "Episode " + e.n : "";
            return { at: at, part: part, entry: e, playing: now,
                card: { title: e.title, sub: e.len || "", byline: [epLabel, showTitle].filter(x => x).join(" · "),
                    glyph: "movie", numeral: String(e.n || ""), playing: now,
                    watched: e.done, progress: now ? -1 : e.progress > 0 && !e.done ? e.progress : -1, art: TvAnime.frameOf(e.path) } };
        });
    }
    // the card the shelf opens on: the playing item/chapter/episode, else the part's episode to continue, else 0
    readonly property int shelfHome: {
        const i = shelfList.findIndex(x => x.playing);
        if (i >= 0)
            return i;
        return Math.max(0, shelfList.findIndex(x => x.entry && x.entry.current));
    }
    // a long part label (a folder name repeating the show's) down to what tells it apart: "Show ~Dear My Sister~" →
    // "Dear My Sister", "Show - Chikai no Finale" → "Chikai no Finale"
    function _short(s) {
        if (!s || s.length <= 24)
            return s || "";
        const m = /~\s*([^~]+?)\s*~\s*$/.exec(s) || /\s[-–:]\s+(.+)$/.exec(s);
        return m ? m[1] : s;
    }
    function pickShelf(i) {
        const x = shelfList[i];
        if (!x || !player)
            return;
        if (x.chapter !== undefined) {
            player.command(["seek", String(x.chapter), "absolute+exact"]);
            player.setProperty("pause", false);
            return;
        }
        if (x.playing)
            return;
        if (x.at >= 0) {
            _loading();
            player.command(["playlist-play-index", String(x.at)]);
            player.setProperty("pause", false);
        } else if (x.entry && yt) {
            if (x.part && x.part.playlist)
                TvState.act(x.part, x.entry);
            else {
                const own = TvYouTube.itemOf(x.entry);
                TvState.play(own, x.entry.url, { title: x.entry.title, art: own.backdrop, start: TvYouTube.startFor(x.entry.vid, x.entry.start || 0) });
            }
        } else if (x.item && yt) {
            TvState.play(x.item, x.item.url, { title: x.item.title, art: x.item.backdrop, start: TvYouTube.startFor(x.item.vid, x.item.start || 0) });
        } else if (x.part) {
            TvState.act(x.part, x.entry);
        }
    }

    // a YouTube video's Japanese subtitles, as a file (the transcript panel and mining need one)
    function _addSubs(url) {
        TvYouTube.subsFor(url, path => {
            // (a track picked in the YouTube player's settings stays on across a quality reload)
            if (path !== "" && tp.player && tp.player.path === url)
                tp.player.command(["sub-add", path, tp.view && tp.view.subPick ? "auto" : "select", "YouTube", "ja"]);
        });
    }
    // the video after this one (the queue's next, else Up next's first) resolves while this one plays
    function _prefetchNext() {
        const p = TvState.playing, x = nextList[0];
        if (!p || !x)
            return;
        const url = x.at >= 0 ? (p.queue[x.at] || {}).path : x.entry ? x.entry.url : "";
        if (url && /^https?:/.test(url))
            TvYouTube.prefetch(url);
    }
    onNextListChanged: if (videoUp) _prefetchNext()
    function pickNext(i) {
        const x = nextList[i];
        if (!x || !player)
            return;
        if (x.at >= 0) {
            _loading();
            // (a string: a JS number arrives as a double, which mpv refuses for an index)
            player.command(["playlist-play-index", String(x.at)]);
            player.setProperty("pause", false);
        } else if (x.entry) {
            const own = TvYouTube.itemOf(x.entry);
            TvState.play(own, x.entry.url, { title: x.entry.title, art: own.backdrop, start: x.entry.start || 0 });
        } else if (x.part) {
            TvState.act(x.part);
        } else if (x.item) {
            TvState.play(x.item, x.item.url, { title: x.item.title, art: x.item.backdrop, start: x.item.start || 0 });
        }
    }
    // a YouTube link: mpv's ytdl hook asks yt-dlp for ≤1080p without AV1, signed in like TV's YouTube worker
    // (mpv.conf's own ytdl-raw-options, the Japanese subs, stay)
    function _streamOptions() {
        player.setProperty("ytdl-format", TvYouTube.format);
        // the hook's yt-dlp is TV's wrapper: it answers from what the worker resolved ahead (TvYouTube.prefetch)
        player.command(["change-list", "script-opts", "append", "ytdl_hook-ytdl_path=" + Quickshell.shellDir + "/scripts/ytdl_fast.py"]);
        player.command(["change-list", "ytdl-raw-options", "remove", "cookies-from-browser"]);
        if (TvYouTube.cookies !== "" && TvYouTube.cookies !== "none")
            player.command(["change-list", "ytdl-raw-options", "append", "cookies-from-browser=firefox:" + TvYouTube.cookies]);
    }
    // a new file: the cover goes up at once (no frame of the last file shows through)
    function _loading() {
        videoUp = false;
        if (open) {
            load.velocity = 0;
            load.value = 1;
        }
    }
    // Back, Home, a tab change: pause, grab the frame for the Now playing card, hide the controls
    function leave() {
        if (!player)
            return;
        player.setProperty("pause", true);
        view.closePanel();
        view.controls.shown = false;
        TvState.nowProgress = player.duration > 0 ? player.timePos / player.duration : -1;
        player.mpv.grabToImage(r => TvState.nowGrab = r, Qt.size(640, 360));
    }

    // a file that ended before a frame played and left mpv idle didn't load (a stream that just ended and is
    // still processing, a removed video): say so and go back, instead of the loading cover staying up
    Timer {
        id: failCheck
        interval: 400
        onTriggered: if (tp.player && tp.player.idle && !tp.videoUp && TvState.playerOpen) {
            TvState.say("Couldn't play this video", "error");
            TvState.back();
        }
    }

    // does a standalone player own the shared socket?
    Process {
        id: probe
        command: ["socat", "-u", "OPEN:/dev/null", "UNIX-CONNECT:" + tp.sharedSocket]
        onExited: code => tp.socket = code === 0 ? tp.privateSocket : tp.sharedSocket
    }
    Connections {
        target: TvState
        function onPlayingChanged() {
            const p = TvState.playing;
            tp.shelfKey = "";
            if (!p)
                tp.socket = "";
            // the end screen's episode cards: frames of this part's episodes, the next part's still
            else if (p.item && p.item.kind === "anime") {
                TvAnime.wantFrames(p.item);
                const next = TvAnime.partAfter(p.item);
                if (next)
                    TvAnime.wantStill(next);
            } else if (p.item && p.item.kind === "youtube") {
                if (!TvYouTube.loaded)
                    TvYouTube.refreshFeeds(false);
                if (tp._ytChannelId !== "" && (p.item.playlist || !(p.item.list || []).length))
                    TvYouTube.channelTab(tp._ytChannelId, "videos", tp._ytChannel);
            }
        }
    }

    Connections {
        target: tp.player
        function onReady() {
            tp.coreReady = true;
            if (tp._pending !== "") {
                const path = tp._pending;
                tp._pending = "";
                tp.load(path);
            }
        }
        // mpv moved on in the queue: the cover, the title and Up next follow
        // (not the YouTube player's quality reload: the same video goes in next to itself)
        function onPlaylistPosChanged() { if (!(tp.view && tp.view.reloading)) TvState.queueMoved(tp.player.playlistPos); }
        function onEvent(name) {
            if (name === "start-file")
                tp._loading();
            else if (name === "playback-restart") {
                tp.videoUp = true;
                tp._prefetchNext();
            }
            else if (name === "file-loaded" && /^https?:.*youtu/.test(tp.player.path))
                tp._addSubs(tp.player.path);
            else if (name === "end-file" && !tp.videoUp)
                failCheck.restart();
        }
        function onShutdown() { TvState.playerGone(); }
    }
}
