pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
import qs
import qs.Components
import qs.Services

// The own Spotify client's full-screen player (SUPER+S, `qs ipc call spotify toggle`). Playback is Soloist's
// (Services/Soloist.qml: now playing and transport), the queue comes from the Web API (Services/Spotify.qml).
// Left: a record that turns while playing (grab and turn it to scrub, a quarter song a turn, flick it to coast) with the cover as its label in a
// fixed cookie shape, a turning halo behind it that changes shape with every track, title, wavy progress and
// the transport. Right: the synced lyrics, or the queue in their place. Behind it all a blurred wash of the cover,
// and every accent is taken from the cover's colours (fetched to the cache: ColorQuantizer reads local files only).
//
// Four pages, picked by the pill tabs at the top: Home (Modules/SpotifyHome.qml), Now playing (above),
// Library (Modules/SpotifyLibrary.qml), and Search; a small now-playing pill at the bottom leads back from the other pages.
//
// Keys: Esc closes (the sheet / queue first), Ctrl+1-4 or Ctrl+Tab page, / on Home or Library searches, Space play/pause, ←/→ seek 5 s,
// ↑/↓ volume, n/p next/previous, q queue, s shuffle, r repeat, ? the key sheet. Home and Library take the arrows, Enter, Tab and 1-4.
PanelWindow {
    id: win

    // false while Lazy is still building this view (shell.qml), so it sees the open as a change
    property bool armed: true
    readonly property bool active: Spotify.open && armed
    readonly property var player: Soloist.player
    readonly property bool hasTrack: Soloist.connected && Soloist.hasTrack
    readonly property bool playing: player.playbackState === MprisPlaybackState.Playing
    property bool showQueue: false
    property bool queueManual: false    // user explicitly toggled Lyrics/Queue on the current track
    function setQueueManual(show) {
        queueManual = true;
        showQueue = show;
    }
    function syncQueueToLyrics() {
        if (!active || !hasTrack || queueManual || Lyrics.loading)
            return;
        showQueue = !Lyrics.hasLyrics;
    }
    Component.onCompleted: if (active) syncQueueToLyrics()
    property bool showKeys: false       // the `?` sheet of keys
    property bool showDevices: false    // Connect device switcher popover
    onShowDevicesChanged: if (showDevices && Spotify.signedIn) Spotify.loadDevices()
    // "home" | "now" | "library" | "search" (opens on Now)
    property string page: "now"
    readonly property bool onHome: page === "home"
    readonly property bool onNow: page === "now"
    readonly property bool onLib: page === "library" || page === "search"
    // jump to an artist's sheet from any page (Now artist line, track menu, Home)
    function openArtist(id, uri, name, cover) {
        const aid = id || (uri && uri.indexOf("spotify:artist:") === 0 ? uri.slice(15) : "");
        const auri = uri || (aid ? "spotify:artist:" + aid : "");
        if (!aid)
            return;
        if (!onLib)
            page = "library";
        Qt.callLater(() => library.openItem({
            uri: auri, sid: aid, name: name || "", sub: "Artist", cover: cover || "",
            kind: "artist", readable: true
        }, null));
    }
    // jump to a playlist/album sheet from Home
    function openContext(item) {
        if (!item || !item.uri)
            return;
        if (!onLib)
            page = "library";
        Qt.callLater(() => library.openItem(item, null));
    }

    readonly property var pages: ["home", "now", "library", "search"]
    readonly property int pageSlot: onHome ? 0 : onNow ? 1 : 2
    // the keys go back to the player (the search field gives them up with this)
    function takeKeys() { scene.forceActiveFocus(); }
    // the track menu, the playlist picker and the toast (Modules/SpotifyPlaylistMenu.qml)
    readonly property Item plMenu: playlistMenu
    // the song that plays, to a playlist
    function addNowToPlaylist(item) {
        if (Soloist.trackUri !== "")
            playlistMenu.pickFor([Soloist.trackUri], player.trackTitle, item, item ? 0 : undefined, item ? item.height + 8 : undefined);
    }
    // the song that plays, saved to Liked Songs or taken out
    function likeNow() {
        if (Soloist.trackUri !== "")
            playlistMenu.like(Soloist.trackUri, player.trackTitle);
    }
    // directional 4-tab slide on 100 Hz SpringValue: Home (0) ↔ Now (1) ↔ Library/Search (2)
    SpringValue {
        id: pagePos
        target: win.pageSlot
        stiffness: 380
        ratio: 0.82
        epsilon: 0.002
    }

    function formatTime(sec) {
        if (isNaN(sec) || sec < 0)
            return "0:00";
        const s = Math.floor(sec % 60);
        return Math.floor(sec / 60) + ":" + (s < 10 ? "0" : "") + s;
    }

    screen: Quickshell.screens.find(s => s.name === Spotify.screenName) ?? Quickshell.screens[0]
    WlrLayershell.namespace: "quickshell:spotify"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: "transparent"
    visible: active || scene.t > 0.01

    onActiveChanged: {
        if (active) {
            scene.forceActiveFocus();
            syncQueueToLyrics();
        } else {
            showQueue = false;
            queueManual = false;
            showKeys = false;
            showDevices = false;
        }
    }

    // ---- the cover's colours (Services/Spotify.qml keeps them current while this is closed) ----
    readonly property string artUrl: player.trackArtUrl
    readonly property var seedHs: Spotify.coverHs
    readonly property real _h: seedHs.h
    readonly property real _s: seedHs.s
    // M3E Dark Tonal Spot roles derived from the cover's hue/saturation:
    // - Neutral surfaces (base, vinyl, container, ink) keep low chroma (<= 0.18) like M3 surface / surface_container_high.
    // - Primary (accent, pillBg) and Tertiary (+60° hue) follow M3 Tone 80 / 20 / 30 / 90 without over-saturating,
    //   and monochrome covers (_s < 0.12) stay neutral instead of forcing artificial chroma.
    readonly property bool _mono: _s < 0.12
    property color accent: Qt.hsla(_h, _mono ? _s : Math.min(0.72, Math.max(0.36, _s * 0.92)), 0.80, 1)
    property color textOnAccent: Qt.hsla(_h, _mono ? _s : Math.min(0.58, _s * 0.75), 0.16, 1)
    property color tertiary: Qt.hsla((_h + 0.167) % 1.0, _mono ? _s : Math.min(0.62, Math.max(0.30, _s * 0.82)), 0.78, 1)
    property color textOnTertiary: Qt.hsla((_h + 0.167) % 1.0, _mono ? _s : Math.min(0.50, _s * 0.68), 0.16, 1)
    property color pillBg: Qt.hsla(_h, _mono ? _s : Math.min(0.46, Math.max(0.22, _s * 0.58)), 0.26, 1)
    property color textOnPill: Qt.hsla(_h, _mono ? _s : Math.min(0.45, _s * 0.60), 0.91, 1)
    property color container: Qt.hsla(_h, Math.min(0.18, _s * 0.22), 0.16, 1)
    property color textOnContainer: Qt.hsla(_h, Math.min(0.14, _s * 0.18), 0.90, 1)
    property color ink: Qt.hsla(_h, Math.min(0.10, _s * 0.12), 0.92, 1)
    property color base: Qt.hsla(_h, Math.min(0.14, _s * 0.16), 0.07, 1)
    property color vinyl: Qt.hsla(_h, Math.min(0.14, _s * 0.16), 0.10, 1)
    Behavior on accent { ColorFade { speed: "slow" } }
    Behavior on textOnAccent { ColorFade { speed: "slow" } }
    Behavior on tertiary { ColorFade { speed: "slow" } }
    Behavior on textOnTertiary { ColorFade { speed: "slow" } }
    Behavior on pillBg { ColorFade { speed: "slow" } }
    Behavior on textOnPill { ColorFade { speed: "slow" } }
    Behavior on container { ColorFade { speed: "slow" } }
    Behavior on textOnContainer { ColorFade { speed: "slow" } }
    Behavior on ink { ColorFade { speed: "slow" } }
    Behavior on base { ColorFade { speed: "slow" } }
    Behavior on vinyl { ColorFade { speed: "slow" } }
    readonly property color inkDim: Qt.alpha(ink, 0.68)

    // ---- the cover keeps one shape (the hero; the library marks the playing item with it too) ----
    readonly property string coverShape: "cookie9"
    property int trackCount: 0
    property real washSpin: 0
    Connections {
        target: Soloist
        function onTrackUriChanged() {
            if (Soloist.trackUri === "")
                return;
            win.trackCount++;
            win.queueManual = false;
            cover.pop();
            if (win.showQueue)
                queueReload.restart();
        }
    }
    Connections {
        target: Lyrics
        function onCurrentTrackKeyChanged() {
            win.queueManual = false;
        }
        function onLyricsDetected(detected) {
            if (!win.active || !win.hasTrack || win.queueManual)
                return;
            win.showQueue = !detected;
        }
    }
    FrameAnimation {
        running: win.playing && win.visible
        onTriggered: win.washSpin = (win.washSpin + frameTime * 1.5) % 360
    }

    // ---- the record: turns while playing, spins down on a spring when paused, a held record stops ----
    property real vinylAngle: 0
    property real vinylSpeed: playing && !scrub.held ? 50 : 0 // degrees per second
    Behavior on vinylSpeed { Spring { speed: "slow" } }
    FrameAnimation {
        running: win.visible && win.onNow && !scrub.held && Math.abs(win.vinylSpeed) > 0.05
        onTriggered: win.vinylAngle = (win.vinylAngle + frameTime * win.vinylSpeed) % 360
    }

    // the seek bar and the record share one preview while either is held
    readonly property bool scrubbing: seek.pressed || scrub.held
    readonly property real scrubFrac: seek.pressed ? seek.frac
        : scrub.held && player.length > 0 ? scrub.target / player.length : 0

    // ---- queue (Web API) ----
    onShowQueueChanged: if (showQueue) Spotify.loadQueue()
    Timer {
        id: queueReload
        interval: 800
        onTriggered: Spotify.loadQueue()
    }

    // ---- volume: one command per settle, not one per pixel of a drag ----
    property real volPending: 0
    Timer {
        id: volTimer
        interval: 140
        onTriggered: win.player.volume = win.volPending
    }
    function setVolume(v) {
        volPending = Math.max(0, Math.min(1, v));
        volTimer.restart();
    }
    readonly property real volShown: volTimer.running ? volPending : player.volume

    // ================================================================ scene
    Item {
        id: scene
        anchors.fill: parent
        focus: true

        property real t: win.active ? 1 : 0
        Behavior on t { Fade { speed: "slow" } }
        opacity: t

        Keys.onPressed: ev => {
            const k = ev.key;
            const p = win.player;
            let ok = true;
            const ctrl = ev.modifiers & Qt.ControlModifier;
            // `?` shows the key sheet; Esc takes it away before anything else
            if (k === Qt.Key_Question || (win.showKeys && k === Qt.Key_Escape)) {
                win.showKeys = !win.showKeys;
                ev.accepted = true;
                return;
            }
            // the track menu / playlist picker takes every key while it is up
            if (playlistMenu.open) {
                playlistMenu.handleKey(ev);
                ev.accepted = true;
                return;
            }
            if (ctrl && k >= Qt.Key_1 && k <= Qt.Key_4) {
                win.page = win.pages[k - Qt.Key_1];
                ev.accepted = true;
                return;
            }
            if (ctrl && (k === Qt.Key_Tab || k === Qt.Key_Backtab)) {
                const n = win.pages.length;
                win.page = win.pages[(win.pages.indexOf(win.page) + (k === Qt.Key_Backtab ? n - 1 : 1)) % n];
                ev.accepted = true;
                return;
            }
            // `/` on Home or Library jumps to Search
            if (k === Qt.Key_Slash && (win.onHome || (win.page === "library" && !library.sheetOpen))) {
                win.page = "search";
                ev.accepted = true;
                return;
            }
            if (win.onHome && homePage.handleKey(ev)) {
                ev.accepted = true;
                return;
            }
            if (win.onLib && library.handleKey(ev)) {
                ev.accepted = true;
                return;
            }
            if (k === Qt.Key_Escape) {
                if (win.showDevices)
                    win.showDevices = false;
                else if (win.showQueue && (win.queueManual || Lyrics.hasLyrics))
                    win.setQueueManual(false);
                else
                    Spotify.open = false;
            } else if (!win.hasTrack) {
                ok = false;
            } else if (k === Qt.Key_Space) {
                p.togglePlaying();
            } else if (k === Qt.Key_Left || k === Qt.Key_Right) {
                p.position = Math.max(0, Math.min(p.length, p.position + (k === Qt.Key_Left ? -5 : 5)));
            } else if (k === Qt.Key_Up || k === Qt.Key_Down) {
                win.setVolume(win.volShown + (k === Qt.Key_Up ? 0.05 : -0.05));
            } else if (k === Qt.Key_N) {
                p.next();
            } else if (k === Qt.Key_P) {
                p.previous();
            } else if (k === Qt.Key_Q) {
                win.page = "now";
                win.setQueueManual(!win.showQueue);
            } else if (k === Qt.Key_S) {
                p.shuffle = !p.shuffle;
            } else if (k === Qt.Key_A) {
                win.addNowToPlaylist(win.onNow ? addBtn : null);
            } else if (k === Qt.Key_L) {
                win.likeNow();
            } else if (k === Qt.Key_R) {
                p.loopState = p.loopState === MprisLoopState.None ? MprisLoopState.Playlist
                    : p.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None;
            } else {
                ok = false;
            }
            ev.accepted = ok;
        }

        // nothing under the player gets the pointer
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onWheel: w => w.accepted = true
        }

        // ---- backdrop: the palette's darkest tone, the blurred cover melting in on every track, a scrim ----
        Rectangle {
            anchors.fill: parent
            color: win.base
        }
        Item {
            id: wash
            readonly property real side: Math.hypot(scene.width, scene.height) * 1.1
            width: side
            height: side
            anchors.centerIn: parent
            opacity: 0.42
            // the layer is cached: turning the item turns the texture, the blur is not redone per frame
            rotation: win.washSpin
            layer.enabled: true
            layer.smooth: true
            layer.textureSize: Qt.size(Math.max(1, width / 8), Math.max(1, height / 8))
            layer.effect: MultiEffect {
                blurEnabled: true
                blur: 1
                blurMax: 64
                blurMultiplier: 2
                autoPaddingEnabled: false
                saturation: 0.0
            }
        }
        Component {
            id: washLayer
            Image {
                id: wl
                property int seq: 0
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize.width: 256
                opacity: 0
                scale: 1.08
                function go() {
                    if (status === Image.Ready)
                        melt.start();
                    else if (status === Image.Error)
                        destroy();
                }
                onStatusChanged: go()
                Component.onCompleted: go()
                ParallelAnimation {
                    id: melt
                    NumberAnimation {
                        target: wl; property: "opacity"; to: 1
                        duration: Motion.extraLong1
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Motion.expressiveDefaultEffects
                    }
                    NumberAnimation {
                        target: wl; property: "scale"; to: 1
                        duration: Motion.extraLong1
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Motion.expressiveDefaultEffects
                    }
                    onFinished: {
                        for (const c of wash.children)
                            if (c !== wl && c.seq !== undefined && c.seq < wl.seq)
                                c.destroy();
                    }
                }
            }
        }
        property int washSeq: 0
        property string washUrl: ""
        function pushWash() {
            if (!win.visible || win.artUrl === "" || win.artUrl === washUrl)
                return;
            washUrl = win.artUrl;
            washLayer.createObject(wash, { source: win.artUrl, seq: ++washSeq });
        }
        Connections {
            target: win
            function onArtUrlChanged() { scene.pushWash(); }
            function onVisibleChanged() {
                if (win.visible) {
                    scene.pushWash();
                } else {
                    // nothing kept while closed
                    for (const c of wash.children)
                        c.destroy();
                    scene.washUrl = "";
                }
            }
        }
        // flat on purpose: a wide 8-bit gradient here bands into visible vertical stripes (no dithering in Qt Quick)
        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(win.base, 0.62)
        }

        // ---- top: the page tabs, where it plays, and close ----
        Item {
            id: top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 32
            height: 48

            Row {
                id: tabs
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Appear { shown: win.active; delay: 40 }
                Repeater {
                    model: [
                        { key: "home", label: "Home", icon: "home" },
                        { key: "now", label: "Now playing", icon: "music_note" },
                        { key: "library", label: "Library", icon: "library_music" },
                        { key: "search", label: "Search", icon: "search" }
                    ]
                    ConnectedButton {
                        required property var modelData
                        required property int index
                        implicitHeight: 48
                        position: index === 0 ? "first" : index === 3 ? "last" : "middle"
                        selected: win.page === modelData.key
                        showCheck: false
                        iconFilled: selected
                        icon: modelData.icon
                        text: modelData.label
                        color: selected ? win.accent : Qt.alpha(win.container, 0.85)
                        contentColor: selected ? win.textOnAccent : win.textOnContainer
                        wheelEnabled: true
                        onScrolled: w => {
                            const d = w.angleDelta.y !== 0 ? w.angleDelta.y : -w.angleDelta.x;
                            if (Math.abs(d) >= 60)
                                win.page = win.pages[Math.max(0, Math.min(win.pages.length - 1, win.pages.indexOf(win.page) + (d < 0 ? 1 : -1)))];
                        }
                        onClicked: win.page = modelData.key
                    }
                }
            }

            Clickable {
                id: devicePill
                anchors.right: closeBtn.left
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                height: 40
                width: deviceRow.implicitWidth + 32
                Behavior on width { Spring {} }
                restRadius: height / 2
                pressedRadius: Motion.shapeMedium
                color: win.showDevices ? win.accent : Qt.alpha(win.container, 0.85)
                contentColor: win.showDevices ? win.textOnAccent : win.textOnContainer
                clip: true
                enabled: Spotify.signedIn
                onClicked: win.showDevices = !win.showDevices
                Appear { shown: win.active; delay: 60 }
                Tooltip { text: "Switch playback device"; below: true }
                Row {
                    id: deviceRow
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    // three pill bars breathing on sine curves while it plays here, like the bar's media chip; dots otherwise
                    Row {
                        id: bars
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        readonly property bool live: win.playing && Soloist.isActive && win.visible
                        Repeater {
                            model: 3
                            Rectangle {
                                id: eqBar
                                required property int index
                                anchors.verticalCenter: parent.verticalCenter
                                width: 4
                                radius: Motion.shapeFull
                                height: 4
                                color: devicePill.contentColor
                                SequentialAnimation on height {
                                    running: bars.live
                                    loops: Animation.Infinite
                                    // paused mid-swing: the bar settles to rest instead of snapping
                                    onRunningChanged: {
                                        if (running)
                                            eqRest.stop();
                                        else if (eqBar.height !== 4)
                                            eqRest.restart();
                                    }
                                    NumberAnimation { to: [12, 18, 10][eqBar.index]; duration: 260 + eqBar.index * 55; easing.type: Easing.InOutSine }
                                    NumberAnimation { to: 4; duration: 260 + eqBar.index * 55; easing.type: Easing.InOutSine }
                                }
                                NumberAnimation {
                                    id: eqRest
                                    target: eqBar
                                    property: "height"
                                    to: 4
                                    duration: Motion.short4
                                    easing.type: Easing.OutCubic
                                }
                            }
                        }
                    }
                    SwapText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        emphasized: true
                        preset: bars.live ? "live" : "badge"
                        active: win.showDevices || bars.live
                        color: devicePill.contentColor
                        value: !Soloist.connected ? "Soloist isn't running"
                            : !Soloist.loggedIn ? "Soloist is signed out"
                            : Soloist.isActive ? "Listening here"
                            : "Playing on another device"
                    }
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: Spotify.signedIn
                        name: "devices"
                        size: 16
                        color: devicePill.contentColor
                    }
                }
            }

            IconButton {
                id: closeBtn
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                size: "m"
                icon: "close"
                color: Qt.alpha(win.container, 0.85)
                contentColor: win.textOnContainer
                onClicked: Spotify.open = false
                Appear { shown: win.active; delay: 90 }
                Tooltip { text: "Close"; keys: "Esc"; below: true }
            }

            // ---- the Web API sign-in, on every page: signed out, in the browser, unreachable, or running out ----
            Rectangle {
                id: banner
                readonly property string kind: Spotify.authState === "signed_out" ? "out"
                    : Spotify.authState === "waiting" ? "waiting"
                    : !Spotify.signedIn ? ""
                    : Spotify.offline ? "offline"
                    : Spotify.expiring ? "expiring" : ""
                // keep the last words while it fades out
                property string shownKind: ""
                onKindChanged: if (kind !== "") shownKind = kind
                Component.onCompleted: shownKind = kind
                readonly property var look: ({
                    out: { icon: "login", text: Spotify.expired ? "Your Spotify sign-in ran out" : "Signed out of Spotify", action: "Sign in" },
                    waiting: { icon: "", text: "Finish signing in in the browser", action: "Open again" },
                    offline: { icon: "cloud_off", text: "Can't reach Spotify", action: "" },
                    expiring: { icon: "schedule", text: Spotify.daysLeft === 0 ? "Spotify sign-in ends today"
                        : "Spotify sign-in ends in " + Spotify.daysLeft + (Spotify.daysLeft === 1 ? " day" : " days"), action: "Sign in again" }
                })[shownKind] || { icon: "", text: "", action: "" }

                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: parent.verticalCenter
                height: 48
                readonly property real endPad: bannerBtn.visible ? 10 + bannerBtn.implicitWidth + 8 : 20
                width: 16 + 24 + 10 + bannerLabel.implicitWidth + endPad
                Behavior on width { Spring { speed: "fast" } }
                radius: height / 2
                color: Qt.alpha(win.container, 0.85)
                clip: true
                Appear { shown: win.active && banner.kind !== ""; delay: 120 }
                visible: opacity > 0.01

                Item {
                    id: bannerIconBox
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    width: 24
                    height: 24
                    Icon {
                        anchors.centerIn: parent
                        visible: banner.shownKind !== "waiting"
                        name: banner.look.icon || "login"
                        size: 22
                        color: win.textOnContainer
                    }
                    LoadingIndicator {
                        anchors.fill: parent
                        visible: banner.shownKind === "waiting"
                        running: visible && banner.opacity > 0.01 && win.visible
                        color: win.accent
                    }
                }
                Item {
                    anchors.left: bannerIconBox.right
                    anchors.leftMargin: 10
                    anchors.right: parent.right
                    anchors.rightMargin: banner.endPad
                    height: parent.height
                    clip: true
                    SwapText {
                        id: bannerLabel
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        emphasized: true
                        color: win.textOnContainer
                        value: banner.look.text
                    }
                }
                Button {
                    id: bannerBtn
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    visible: banner.look.action !== ""
                    size: "xs"
                    text: banner.look.action
                    color: win.accent
                    contentColor: win.textOnAccent
                    onClicked: Spotify.login()
                }
            }
        }

        // ---- `?`: every key of the overlay on one card, over a scrim; a click anywhere or Esc closes it ----
        Item {
            id: keySheet
            anchors.fill: parent
            z: 20
            visible: keyCard.opacity > 0.01
            readonly property var groups: [
                { title: "Player", rows: [
                    [["Space"], "Play / pause"], [["←", "→"], "Seek 5 s"], [["↑", "↓"], "Volume"],
                    [["N"], "Next"], [["P"], "Previous"], [["S"], "Shuffle"], [["R"], "Repeat"], [["Q"], "Queue"],
                    [["A"], "Add to playlist"], [["L"], "Like or unlike"]] },
                { title: "Library & Sheets", rows: [
                    [["Tab", "1–4"], "Section"], [["←", "→", "↑", "↓"], "Move"], [["Enter"], "Open or play"],
                    [["Shift", "Enter"], "Add to queue"], [["Ctrl", "F"], "Filter tracks"], [["A"], "Add to playlist"],
                    [["L"], "Like or unlike"], [["PgUp", "PgDn"], "Scroll a playlist"],
                    [["Alt", "↑", "↓"], "Move in playlist"], [["Del"], "Remove or delete"], [["E"], "Edit playlist"]] },
                { title: "Home & Search", rows: [
                    [["/"], "Jump to search"], [["↓"], "Into the results"], [["Enter"], "Play or open"],
                    [["Shift", "Enter"], "Add to queue"], [["A"], "Add to playlist"], [["L"], "Like or unlike"]] },
                { title: "Anywhere", rows: [
                    [["Ctrl", "1–4"], "Page"], [["Ctrl", "Tab"], "Next page"], [["?"], "These keys"], [["Esc"], "Back, then close"]] }
            ]

            Rectangle {
                anchors.fill: parent
                color: win.base
                opacity: win.showKeys ? 0.55 : 0
                Behavior on opacity { Fade { speed: "default" } }
            }
            MouseArea {
                anchors.fill: parent
                enabled: win.showKeys
                acceptedButtons: Qt.AllButtons
                onClicked: win.showKeys = false
                onWheel: w => w.accepted = true
            }

            Rectangle {
                id: keyCard
                anchors.centerIn: parent
                width: keyGrid.implicitWidth + 64
                height: keyCol.implicitHeight + 64
                radius: Motion.shapeExtraLarge
                color: win.container
                // not Appear: that only plays the entrance and would leave the card up after Esc
                opacity: win.showKeys ? 1 : 0
                scale: win.showKeys ? 1 : 0.94
                transform: Translate { y: win.showKeys ? 0 : 16; Behavior on y { Spring { speed: "default" } } }
                Behavior on opacity { Fade { speed: "default" } }
                Behavior on scale { Spring { speed: "default" } }
                // clicks on the card stay on it
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                }

                Column {
                    id: keyCol
                    anchors.centerIn: parent
                    spacing: 24
                    StyledText {
                        role: "headlineSmall"
                        emphasized: true
                        preset: "editorial"
                        color: win.textOnContainer
                        text: "Keys"
                    }
                    Row {
                        id: keyGrid
                        spacing: 40
                        Repeater {
                            model: keySheet.groups
                            Column {
                                required property var modelData
                                spacing: 10
                                StyledText {
                                    role: "titleMedium"
                                    emphasized: true
                                    preset: "eyebrow"
                                    color: win.accent
                                    text: modelData.title
                                }
                                Repeater {
                                    model: modelData.rows
                                    Row {
                                        required property var modelData
                                        spacing: 12
                                        Row {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 132
                                            spacing: 4
                                            Repeater {
                                                model: modelData[0]
                                                KeyCap {
                                                    required property string modelData
                                                    large: true
                                                    tint: win.textOnContainer
                                                    text: modelData
                                                }
                                            }
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "bodyLarge"
                                            color: win.textOnContainer
                                            text: modelData[1]
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---- nothing to show: Soloist is down or signed out (Restart), or nothing is playing (Play here) ----
        Column {
            id: idle
            readonly property bool down: !Soloist.connected || !Soloist.loggedIn
            anchors.centerIn: parent
            spacing: 20
            opacity: win.hasTrack || !win.onNow ? 0 : 1
            scale: win.hasTrack || !win.onNow ? 0.9 : 1
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
            Behavior on scale { Spring { speed: "default" } }

            MorphShape {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 160
                height: 160
                shape: idle.down ? "pentagon" : "cookie9"
                fromShape: "cookie9"
                color: win.container
                Icon {
                    anchors.centerIn: parent
                    name: "music_note"
                    size: 56
                    color: win.textOnContainer
                }
            }
            SwapText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "headlineMedium"
                emphasized: true
                preset: "editorial"
                color: win.ink
                value: Soloist.restarting ? "Restarting Soloist…"
                    : !Soloist.connected ? "Soloist isn't running"
                    : !Soloist.loggedIn ? "Soloist is signed out"
                    : "Nothing playing"
            }
            SwapText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "bodyLarge"
                color: win.inkDim
                value: !Soloist.connected ? "The player that plays Spotify on this computer has stopped"
                    : !Soloist.loggedIn ? "If a restart doesn't help, pick Quickshell once in Spotify on your phone"
                    : "Start something here, or move what plays elsewhere to this device"
            }
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(playHere.width, restartBtn.width)
                height: 48
                Button {
                    id: playHere
                    anchors.centerIn: parent
                    readonly property bool shown: !idle.down && Spotify.signedIn
                    opacity: shown ? 1 : 0
                    scale: shown ? 1 : 0.85
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }
                    Behavior on scale { Spring { speed: "fast" } }
                    size: "m"
                    icon: "play_arrow"
                    text: "Play here"
                    color: win.accent
                    contentColor: win.textOnAccent
                    onClicked: Spotify.transferHere()
                }
                Button {
                    id: restartBtn
                    anchors.centerIn: parent
                    readonly property bool shown: idle.down
                    opacity: shown ? 1 : 0
                    scale: shown ? 1 : 0.85
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }
                    Behavior on scale { Spring { speed: "fast" } }
                    enabled: !Soloist.restarting
                    size: "m"
                    icon: "restart_alt"
                    text: Soloist.restarting ? "Restarting…" : "Restart Soloist"
                    color: win.accent
                    contentColor: win.textOnAccent
                    onClicked: Soloist.restart()
                }
            }
        }

        // ================================================================ left: cover and transport
        Item {
            id: left
            readonly property real colW: Math.min(scene.width * 0.36, 540)
            anchors.left: parent.left
            anchors.leftMargin: Math.max(48, scene.width * 0.07)
            anchors.top: top.bottom
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 32
            width: colW
            opacity: win.hasTrack && win.onNow ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
            transform: Translate { x: (1 - pagePos.value) * 80 }

            Column {
                id: col
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                spacing: 0

                // cover + morphing halo + elevated vinyl + live medallion
                Item {
                    id: cover
                    readonly property real size: Math.min(left.colW * 0.82, scene.height * 0.42)
                    readonly property bool live: win.playing && win.visible && win.onNow
                    width: parent.width
                    height: size * 1.18
                    // a new track: the cover dips and springs back
                    property real squish: 1
                    property bool squishSpring: true
                    Behavior on squish { enabled: cover.squishSpring; Spring { speed: "slow" } }
                    function pop() {
                        squishSpring = false;
                        squish = 0.88;
                        squishSpring = true;
                        squish = 1;
                    }
                    Appear { shown: win.active; delay: 80; from: 0.8; frameSpring: true }

                    // elevation shadow under the vinyl platter
                    Elevation {
                        anchors.centerIn: disc
                        width: disc.width
                        height: disc.height
                        scale: disc.scale
                        radius: width / 2
                        level: scrub.held ? 5 : win.playing ? 3 : 2
                        shadowColor: Qt.darker(win.base, 2.0)
                    }
                    // the record: a round disc with tonal grooves, the cover as its label in the cover shape
                    Item {
                        id: disc
                        anchors.centerIn: parent
                        width: cover.size
                        height: cover.size
                        rotation: win.vinylAngle
                        scale: cover.squish * (scrub.held ? 1.03 : scrub.containsMouse ? 1.015 : win.playing ? 1 : 0.94)
                        Behavior on scale { Spring { speed: "default" } }

                        MorphShape {
                            anchors.fill: parent
                            shape: "circle"
                            fromShape: "circle"
                            color: win.vinyl
                        }
                        Repeater {
                            model: [0.94, 0.87, 0.8, 0.74]
                            Rectangle {
                                required property real modelData
                                required property int index
                                anchors.centerIn: parent
                                width: disc.width * modelData
                                height: width
                                radius: width / 2
                                color: "transparent"
                                // a groove is a lighter ring: an ink circle under a slightly smaller disc-coloured one
                                Rectangle {
                                    anchors.fill: parent
                                    radius: width / 2
                                    color: Qt.alpha(win.ink, index % 2 ? 0.04 : 0.07)
                                }
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.width - disc.width * 0.012
                                    height: width
                                    radius: width / 2
                                    color: win.vinyl
                                }
                            }
                        }
                        ShapeMask {
                            anchors.centerIn: parent
                            width: disc.width * 0.66
                            height: width
                            source: win.artUrl
                            sourceWidth: 480
                            placeholder: win.container
                            shape: win.coverShape
                        }
                        // spindle
                        Rectangle {
                            anchors.centerIn: parent
                            width: Math.max(8, disc.width * 0.04)
                            height: width
                            radius: width / 2
                            color: win.base
                        }
                    }
                    // grab and turn the record to scrub: clockwise forward, a full turn is a quarter of the song.
                    // Flick it and let go: it coasts on with friction and seeks once it settles; grab it to stop it.
                    MouseArea {
                        id: scrub
                        anchors.fill: disc
                        hoverEnabled: true
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        readonly property real secPerTurn: Math.max(20, win.player.length / 4)
                        readonly property bool held: pressed || coasting
                        property bool coasting: false
                        property real lastA: 0
                        property real lastT: 0
                        property real velocity: 0 // degrees per second, smoothed over the last moves
                        property real turned: 0
                        property real startPos: 0
                        readonly property real target: Math.max(0, Math.min(win.player.length,
                            startPos + turned / 360 * secPerTurn))
                        function angle(m) { return Math.atan2(m.y - height / 2, m.x - width / 2) * 180 / Math.PI; }
                        function turn(d) {
                            turned += d;
                            win.vinylAngle = (win.vinylAngle + d) % 360;
                        }
                        function settle() {
                            coasting = false;
                            if (Math.abs(turned) > 1)
                                win.player.position = target;
                        }
                        onPressed: m => {
                            // only the record itself, not the square around it
                            if (Math.hypot(m.x - width / 2, m.y - height / 2) > width / 2 || win.player.length <= 0) {
                                m.accepted = false;
                                return;
                            }
                            lastA = angle(m);
                            lastT = Date.now();
                            velocity = 0;
                            if (coasting) {
                                // caught mid-coast: keep counting from where it got to
                                coasting = false;
                                return;
                            }
                            turned = 0;
                            startPos = win.player.position;
                        }
                        onPositionChanged: m => {
                            if (!pressed)
                                return;
                            const a = angle(m);
                            let d = a - lastA;
                            if (d > 180) d -= 360;
                            if (d < -180) d += 360;
                            const now = Date.now();
                            const dt = Math.max(1, now - lastT) / 1000;
                            velocity = 0.6 * (d / dt) + 0.4 * velocity;
                            lastA = a;
                            lastT = now;
                            turn(d);
                        }
                        onReleased: {
                            // a still hand at release means no flick
                            if (Date.now() - lastT > 80 || Math.abs(velocity) < 120 || (target <= 0 && velocity < 0)
                                    || (target >= win.player.length && velocity > 0))
                                settle();
                            else {
                                velocity = Math.max(-1800, Math.min(1800, velocity));
                                coasting = true;
                            }
                        }
                        FrameAnimation {
                            running: scrub.coasting
                            onTriggered: {
                                const v = scrub.velocity * Math.exp(-2.5 * frameTime);
                                scrub.velocity = v;
                                scrub.turn(v * frameTime);
                                const end = (scrub.target <= 0 && v < 0) || (scrub.target >= win.player.length && v > 0);
                                if (!win.visible || Math.abs(v) < 25 || end)
                                    scrub.settle();
                            }
                        }
                    }
                    // pop-in spinning cookie9 live medallion at the bottom-right of the platter
                    SpringValue {
                        id: liveBadgeScale
                        target: (win.playing || scrub.held) && win.active ? 1 : 0
                        stiffness: 420
                        ratio: 0.62
                    }
                    ShapeBadge {
                        id: liveMedallion
                        width: 48
                        height: 48
                        x: disc.x + disc.width - width * 0.72
                        y: disc.y + disc.height - height * 0.72
                        shapeRest: "cookie9"
                        shapeActive: "sunny"
                        calmRest: false
                        active: scrub.held
                        spinning: cover.live && !scrub.held
                        spinSpeed: 28
                        color: win.accent
                        scale: liveBadgeScale.value
                        opacity: Math.min(1, liveBadgeScale.value)
                        visible: liveBadgeScale.value > 0.02
                        Icon {
                            anchors.centerIn: parent
                            name: "graphic_eq"
                            size: 22
                            color: win.textOnAccent
                        }
                    }
                    // where the scrub lands, on the label while the record is held or coasting (does not turn with it)
                    Rectangle {
                        id: scrubPill
                        anchors.centerIn: disc
                        readonly property real delta: scrub.target - scrub.startPos
                        width: pillRow.implicitWidth + 32
                        Behavior on width { Spring {} }
                        height: 48
                        radius: height / 2
                        color: win.accent
                        clip: true
                        opacity: scrub.held ? 1 : 0
                        visible: opacity > 0.01
                        scale: scrub.held ? 1 : 0.8
                        Behavior on opacity { Fade { speed: "default" } }
                        Behavior on scale { Spring { speed: "default" } }
                        Row {
                            id: pillRow
                            anchors.left: parent.left
                            anchors.leftMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 10
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleLarge"
                                emphasized: true
                                preset: "clock"
                                active: true
                                fadeColor: false
                                color: win.textOnAccent
                                text: win.formatTime(scrub.target)
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                preset: "badge"
                                fadeColor: false
                                color: Qt.alpha(win.textOnAccent, 0.7)
                                text: (scrubPill.delta < 0 ? "−" : "+") + win.formatTime(Math.abs(scrubPill.delta))
                            }
                        }
                    }
                }

                Item { width: 1; height: 20 }

                // title, artist, context
                SwapText {
                    id: nowTitleText
                    width: parent.width
                    role: "displaySmall"
                    emphasized: true
                    jp: true
                    preset: "cinematic"
                    color: win.ink
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    value: win.player.trackTitle
                    Appear { shown: win.active; delay: 140 }
                }
                Item { width: 1; height: 4 }
                Item {
                    width: parent.width
                    height: nowArtistText.implicitHeight
                    readonly property bool canOpen: Soloist.trackArtists.length > 0 && Spotify.signedIn
                    SwapText {
                        id: nowArtistText
                        width: parent.width
                        role: "titleLarge"
                        jp: true
                        preset: "cinematicSub"
                        color: nowArtistHit.containsMouse && parent.canOpen ? win.accent : win.inkDim
                        Behavior on color { ColorFade {} }
                        elide: Text.ElideRight
                        value: win.player.trackArtist
                        Appear { shown: win.active; delay: 170 }
                    }
                    MouseArea {
                        id: nowArtistHit
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: Math.min(parent.width, nowArtistText.implicitWidth)
                        hoverEnabled: true
                        cursorShape: parent.canOpen ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: {
                            if (!parent.canOpen)
                                return;
                            const a = Soloist.trackArtists[0];
                            win.openArtist(a.id, a.uri, a.name, "");
                        }
                    }
                }
                Item { width: 1; height: Soloist.contextName !== "" ? 12 : 0 }
                Clickable {
                    id: ctxPill
                    visible: Soloist.contextName !== ""
                    readonly property bool canOpen: Soloist.contextUri !== "" && Spotify.signedIn
                    enabled: canOpen
                    width: Math.min(parent.width, ctxRow.implicitWidth + 28)
                    Behavior on width { Spring {} }
                    height: 34
                    restRadius: height / 2
                    pressedRadius: Motion.shapeMedium
                    color: Qt.alpha(win.container, 0.85)
                    contentColor: win.textOnContainer
                    clip: true
                    onClicked: {
                        if (!canOpen)
                            return;
                        Spotify.resolveContext(Soloist.contextUri, Soloist.contextName, item => win.openContext(item));
                    }
                    Appear { shown: win.active; delay: 200 }
                    Tooltip { text: ctxPill.canOpen ? "Open " + Soloist.contextName : "" }
                    Row {
                        id: ctxRow
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: Soloist.contextUri.indexOf("spotify:album:") === 0 ? "album"
                                : Soloist.contextUri.indexOf("spotify:artist:") === 0 ? "person" : "playlist_play"
                            size: 18
                            color: win.textOnContainer
                        }
                        SwapText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, col.width - 70)
                            role: "labelLarge"
                            jp: true
                            elide: Text.ElideRight
                            color: win.textOnContainer
                            value: Soloist.contextName
                        }
                    }
                }

                Item { width: 1; height: 24 }

                // progress: click or drag to seek
                Item {
                    width: parent.width
                    height: 28
                    Appear { shown: win.active; delay: 230 }
                    WavyProgress {
                        id: progress
                        anchors.fill: parent
                        thickness: 8
                        amplitude: 3
                        wavelength: 30
                        handle: true
                        handlePressed: win.scrubbing
                        handleHeight: 28
                        showStop: false
                        waving: win.playing && !win.scrubbing && win.visible && win.onNow
                        activeColor: win.accent
                        trackColor: Qt.alpha(win.ink, 0.18)
                        value: win.scrubbing ? win.scrubFrac : win.player.length > 0 ? win.player.position / win.player.length : 0
                    }
                    MouseArea {
                        id: seek
                        anchors.fill: parent
                        anchors.topMargin: -8
                        anchors.bottomMargin: -8
                        cursorShape: Qt.PointingHandCursor
                        property real frac: 0
                        function at(x) { frac = Math.max(0, Math.min(1, x / width)); }
                        onPressed: m => at(m.x)
                        onPositionChanged: m => at(m.x)
                        onReleased: win.player.position = frac * win.player.length
                    }
                }
                Item {
                    width: parent.width
                    height: 24
                    StyledText {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelMedium"
                        preset: "clock"
                        active: win.scrubbing
                        color: win.inkDim
                        text: win.formatTime(win.scrubbing ? win.scrubFrac * win.player.length : win.player.position)
                    }
                    StyledText {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelMedium"
                        preset: "clock"
                        active: win.scrubbing
                        color: win.inkDim
                        text: "-" + win.formatTime(win.player.length - (win.scrubbing ? win.scrubFrac * win.player.length : win.player.position))
                    }
                }

                Item { width: 1; height: 14 }

                // transport dock: sculpted translucent M3E floating toolbar; the pressed button widens and neighbours give way
                Item {
                    id: transportWrap
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: transport.implicitWidth + 24
                    height: 80
                    Appear { shown: win.active; delay: 240; from: 0.92 }

                    Elevation {
                        anchors.fill: transportDock
                        radius: transportDock.radius
                        level: 2
                        shadowColor: Qt.darker(win.base, 2.0)
                    }
                    Rectangle {
                        id: transportDock
                        anchors.fill: parent
                        radius: Motion.shapeExtraExtraLarge
                        color: Qt.alpha(win.container, 0.56)
                    }
                    Row {
                        id: transport
                        anchors.centerIn: parent
                        spacing: 8
                        readonly property int pressedIndex: prev.pressed ? 0 : play.pressed ? 1 : next.pressed ? 2 : -1
                        function widthFor(i, base) {
                            if (pressedIndex < 0)
                                return base;
                            if (pressedIndex === i)
                                return base * 1.15;
                            return base - (pressedIndex === 1 ? 104 : 60) * 0.15 / 2;
                        }

                        IconButton {
                            id: shuffleBtn
                            anchors.verticalCenter: parent.verticalCenter
                            size: "s"
                            icon: "shuffle"
                            checkable: true
                            checked: win.player.shuffle
                            color: checked ? win.accent : Qt.alpha(win.ink, 0.08)
                            contentColor: checked ? win.textOnAccent : win.ink
                            onClicked: win.player.shuffle = !win.player.shuffle
                            Appear { shown: win.active; delay: 300 }
                            Tooltip { text: win.player.shuffle ? "Shuffle on" : "Shuffle off"; keys: "S" }
                        }
                        IconButton {
                            id: prev
                            anchors.verticalCenter: parent.verticalCenter
                            size: "m"
                            icon: "skip_previous"
                            width: transport.widthFor(0, 60)
                            Behavior on width { Spring {} }
                            color: Qt.alpha(win.ink, 0.10)
                            contentColor: win.ink
                            onClicked: win.player.previous()
                            Appear { shown: win.active; delay: 260 }
                            Tooltip { text: "Previous"; keys: "P" }
                        }
                        IconButton {
                            id: play
                            anchors.verticalCenter: parent.verticalCenter
                            size: "l"
                            icon: win.playing ? "pause" : "play_arrow"
                            iconSize: 38
                            width: transport.widthFor(1, 104)
                            Behavior on width { Spring {} }
                            // round while paused, squircle-square while playing
                            restRadius: win.playing ? Motion.shapeExtraLarge : height / 2
                            color: win.accent
                            contentColor: win.textOnAccent
                            onClicked: win.player.togglePlaying()
                            Appear { shown: win.active; delay: 240; from: 0.6 }
                            Tooltip { text: win.playing ? "Pause" : "Play"; keys: "Space" }
                        }
                        IconButton {
                            id: next
                            anchors.verticalCenter: parent.verticalCenter
                            size: "m"
                            icon: "skip_next"
                            width: transport.widthFor(2, 60)
                            Behavior on width { Spring {} }
                            color: Qt.alpha(win.ink, 0.10)
                            contentColor: win.ink
                            onClicked: win.player.next()
                            Appear { shown: win.active; delay: 280 }
                            Tooltip { text: "Next"; keys: "N" }
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            size: "s"
                            icon: win.player.loopState === MprisLoopState.Track ? "repeat_one" : "repeat"
                            checkable: true
                            checked: win.player.loopState !== MprisLoopState.None
                            color: checked ? win.accent : Qt.alpha(win.ink, 0.08)
                            contentColor: checked ? win.textOnAccent : win.ink
                            onClicked: win.player.loopState = win.player.loopState === MprisLoopState.None ? MprisLoopState.Playlist
                                : win.player.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None
                            Appear { shown: win.active; delay: 320 }
                            Tooltip { text: win.player.loopState === MprisLoopState.Track ? "Repeat track"
                                : win.player.loopState === MprisLoopState.Playlist ? "Repeat playlist" : "Repeat off"; keys: "R" }
                        }
                    }
                }

                Item { width: 1; height: 18 }

                // volume, like, and add-to-playlist
                Item {
                    width: parent.width
                    height: 44
                    Appear { shown: win.active; delay: 360 }
                    IconButton {
                        id: muteBtn
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        size: "s"
                        icon: win.volShown <= 0.001 ? "volume_off" : win.volShown < 0.5 ? "volume_down" : "volume_up"
                        color: "transparent"
                        contentColor: win.ink
                        property real before: 0.5
                        onClicked: {
                            if (win.volShown > 0.001) {
                                before = win.volShown;
                                win.setVolume(0);
                            } else {
                                win.setVolume(before);
                            }
                        }
                        Tooltip { text: win.volShown <= 0.001 ? "Unmute" : "Mute" }
                    }
                    Slider {
                        anchors.left: muteBtn.right
                        anchors.leftMargin: 8
                        anchors.right: likeBtn.left
                        anchors.rightMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        size: "xs"
                        value: win.volShown
                        activeColor: win.accent
                        inactiveColor: Qt.alpha(win.ink, 0.18)
                        bubbleColor: win.container
                        bubbleTextColor: win.textOnContainer
                        onMoved: v => win.setVolume(v)
                    }
                    // the song that plays, in Liked Songs or not: a toggle whose shape is the state (outlined glyph on a
                    // circle off; on, the circle becomes a solid heart and the glyph shrinks away); hover and press tint the shape like a state layer
                    Item {
                        id: likeBtn
                        readonly property bool checked: Spotify.likedSet[Soloist.trackUri] === true
                        readonly property color content: checked ? win.textOnAccent : win.textOnContainer
                        anchors.right: addBtn.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        width: 40
                        height: 40
                        enabled: Soloist.trackUri !== ""
                        opacity: enabled ? 1 : 0.38
                        Behavior on opacity { Fade {} }
                        ShapeIcon {
                            anchors.fill: parent
                            scale: likeMouse.pressed ? 0.9 : 1
                            Behavior on scale { Spring { speed: "fast" } }
                            shape: likeBtn.checked ? "heart" : "circle"
                            color: Qt.tint(likeBtn.checked ? win.accent : win.container,
                                Qt.alpha(likeBtn.content, likeMouse.pressed ? Motion.statePressed : likeMouse.containsMouse ? Motion.stateHover : 0))
                            icon: "favorite"
                            iconSize: 20
                            iconFilled: likeBtn.checked
                            iconShown: !likeBtn.checked
                            iconColor: likeBtn.content
                        }
                        MouseArea {
                            id: likeMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: win.likeNow()
                        }
                        Tooltip { hovered: likeMouse.containsMouse; text: likeBtn.checked ? "Unlike song" : "Like song"; keys: "L" }
                    }
                    // the song that plays, to one of your playlists
                    IconButton {
                        id: addBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        size: "s"
                        icon: "playlist_add"
                        color: win.container
                        contentColor: win.textOnContainer
                        highlighted: playlistMenu.open
                        onClicked: win.addNowToPlaylist(addBtn)
                        Tooltip { text: "Add to playlist"; keys: "A" }
                    }
                }
            }
        }

        // ================================================================ right: framed translucent panel (lyrics ⇄ queue)
        Item {
            id: right
            anchors.left: left.right
            anchors.leftMargin: Math.max(48, scene.width * 0.06)
            anchors.right: parent.right
            anchors.rightMargin: Math.max(48, scene.width * 0.06)
            anchors.top: top.bottom
            anchors.topMargin: 16
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 32
            opacity: win.hasTrack && win.onNow ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
            transform: Translate { x: (1 - pagePos.value) * 80 }

            Elevation {
                anchors.fill: panelCard
                radius: panelCard.radius
                level: 3
                shadowColor: Qt.darker(win.base, 2.0)
            }
            Rectangle {
                id: panelCard
                anchors.fill: parent
                radius: Motion.shapeExtraLargeIncreased
                color: Qt.alpha(win.container, 0.48)
                clip: true
                Appear { shown: win.active; delay: 140; from: 0.96 }

                // ---- panel header: expressive badge + title on left, gliding Lyrics/Queue switcher on right ----
                Item {
                    id: panelHead
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 20
                    anchors.bottomMargin: 0
                    height: 44
                    z: 5

                    Row {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12

                        ShapeBadge {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 38
                            height: 38
                            shapeRest: "cookie9"
                            shapeActive: "clover4"
                            calmRest: false
                            active: win.showQueue
                            color: Qt.alpha(win.accent, 0.22)
                            Icon {
                                anchors.centerIn: parent
                                name: win.showQueue ? "queue_music" : "lyrics"
                                size: 20
                                color: win.accent
                            }
                        }
                        SwapText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "headlineSmall"
                            emphasized: true
                            preset: "editorial"
                            color: win.ink
                            value: win.showQueue ? "Up next" : "Lyrics"
                        }
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            height: 26
                            width: qCountText.implicitWidth + 20
                            radius: height / 2
                            color: Qt.alpha(win.accent, 0.18)
                            opacity: win.showQueue && Spotify.signedIn && Spotify.queueItems.length > 0 ? 1 : 0
                            scale: opacity > 0.5 ? 1 : 0.85
                            visible: opacity > 0.01
                            Behavior on opacity { Fade {} }
                            Behavior on scale { Spring { speed: "fast" } }
                            StyledText {
                                id: qCountText
                                anchors.centerIn: parent
                                role: "labelMedium"
                                emphasized: true
                                preset: "badge"
                                color: win.accent
                                text: Spotify.queueItems.length + (Spotify.queueItems.length === 1 ? " track" : " tracks")
                            }
                        }
                    }

                    // gliding pill switcher: Lyrics | Queue (key Q)
                    Rectangle {
                        id: modeDock
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        height: 40
                        width: lyrTab.width + queTab.width + 8
                        radius: height / 2
                        color: Qt.alpha(win.base, 0.36)

                        SpringValue {
                            id: modePillX
                            target: win.showQueue ? queTab.x : lyrTab.x
                            stiffness: 520
                            ratio: 0.78
                        }
                        SpringValue {
                            id: modePillW
                            target: win.showQueue ? queTab.width : lyrTab.width
                            stiffness: 520
                            ratio: 0.78
                        }
                        Rectangle {
                            y: 4
                            x: modePillX.value
                            width: modePillW.value
                            height: parent.height - 8
                            radius: height / 2
                            color: win.accent
                        }
                        Item {
                            id: lyrTab
                            x: 4
                            y: 4
                            height: parent.height - 8
                            width: lyrTabRow.implicitWidth + 28
                            Row {
                                id: lyrTabRow
                                anchors.centerIn: parent
                                spacing: 6
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "lyrics"
                                    size: 16
                                    color: !win.showQueue ? win.textOnAccent : win.textOnContainer
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelLarge"
                                    emphasized: true
                                    preset: "badge"
                                    active: !win.showQueue
                                    color: !win.showQueue ? win.textOnAccent : win.textOnContainer
                                    text: "Lyrics"
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.setQueueManual(false)
                            }
                        }
                        Item {
                            id: queTab
                            x: lyrTab.x + lyrTab.width
                            y: 4
                            height: parent.height - 8
                            width: queTabRow.implicitWidth + 28
                            Row {
                                id: queTabRow
                                anchors.centerIn: parent
                                spacing: 6
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "playlist_play"
                                    size: 18
                                    color: win.showQueue ? win.textOnAccent : win.textOnContainer
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelLarge"
                                    emphasized: true
                                    preset: "badge"
                                    active: win.showQueue
                                    color: win.showQueue ? win.textOnAccent : win.textOnContainer
                                    text: "Queue"
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: win.setQueueManual(true)
                            }
                        }
                    }
                }

                // ---- content area inside the framed card ----
                Item {
                    id: panelBody
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: panelHead.bottom
                    anchors.topMargin: 12
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.bottomMargin: 16
                    clip: true

                    LyricViewer {
                        id: lyrics
                        width: parent.width
                        height: parent.height
                        lineRole: "displaySmall"
                        textColor: win.ink
                        accent: win.accent
                        container: win.container
                        textOnContainer: win.textOnContainer
                        textOnAccent: win.textOnAccent
                        track: Qt.alpha(win.ink, 0.18)
                        opacity: win.showQueue ? 0 : 1
                        x: win.showQueue ? -40 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade { speed: "default" } }
                        Behavior on x { Spring { speed: "default" } }
                    }

                    Item {
                        id: queue
                        width: parent.width
                        height: parent.height
                        opacity: win.showQueue ? 1 : 0
                        x: win.showQueue ? 0 : 40
                        visible: opacity > 0.01
                        Behavior on opacity { Fade { speed: "default" } }
                        Behavior on x { Spring { speed: "default" } }

                        // not signed in to the Web API: the queue needs it
                        Column {
                            anchors.centerIn: parent
                            spacing: 16
                            visible: !Spotify.signedIn
                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                role: "bodyLarge"
                                color: win.inkDim
                                // the sign-in button is the banner at the top
                                text: Spotify.authState === "waiting" ? "Finish signing in in the browser…" : "Sign in above to see the queue"
                            }
                        }
                        StyledText {
                            anchors.centerIn: parent
                            visible: Spotify.signedIn && Spotify.queueItems.length === 0
                            role: "bodyLarge"
                            color: win.inkDim
                            text: "Nothing queued"
                        }

                        ListView {
                            id: queueList
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            clip: true
                            spacing: 3
                            // only while the queue is showing (the rows hold covers)
                            model: win.showQueue && win.active ? Spotify.queueItems : []
                            boundsBehavior: Flickable.StopAtBounds

                            delegate: Clickable {
                                id: row
                                required property var modelData
                                required property int index
                                width: queueList.width
                                height: 68
                                // connected expressive list: outer corners large, inner corners morph on hover/press
                                readonly property bool first: index === 0
                                readonly property bool last: index === queueList.count - 1
                                readonly property bool lit: hovered || qMoreBtn.hovered
                                readonly property real stateR: pressed ? Motion.shapeLarge : lit ? Motion.shapeMedium : Motion.shapeExtraSmall
                                restRadius: Motion.shapeSmall
                                topLeftRadius: first ? Motion.shapeLarge : stateR
                                topRightRadius: first ? Motion.shapeLarge : stateR
                                bottomLeftRadius: last ? Motion.shapeLarge : stateR
                                bottomRightRadius: last ? Motion.shapeLarge : stateR
                                Behavior on topLeftRadius { Spring { speed: "fast" } }
                                Behavior on topRightRadius { Spring { speed: "fast" } }
                                Behavior on bottomLeftRadius { Spring { speed: "fast" } }
                                Behavior on bottomRightRadius { Spring { speed: "fast" } }
                                color: lit ? Qt.alpha(win.accent, 0.16) : Qt.alpha(win.ink, 0.06)
                                contentColor: win.textOnContainer
                                acceptedButtons: Qt.LeftButton | Qt.RightButton
                                onClicked: m => {
                                    if (m.button === Qt.RightButton) {
                                        playlistMenu.menuFor(row.modelData.uri, row.modelData.name, row, m.x, m.y);
                                    } else {
                                        Soloist.skip(row.index + 1);
                                        queueReload.restart();
                                    }
                                }
                                Appear { shown: win.showQueue; delay: Math.min(row.index, 10) * 26 }

                                // queue position index
                                StyledText {
                                    id: qIdx
                                    anchors.left: parent.left
                                    anchors.leftMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 24
                                    horizontalAlignment: Text.AlignHCenter
                                    role: "labelMedium"
                                    emphasized: row.lit
                                    preset: "clock"
                                    active: row.lit
                                    color: row.lit ? win.accent : win.inkDim
                                    text: (row.index + 1 < 10 ? "0" : "") + (row.index + 1)
                                }
                                SpringValue {
                                    id: qArtZoom
                                    target: row.lit ? 1.06 : 1.0
                                    stiffness: 620
                                    ratio: 0.68
                                    epsilon: 0.001
                                }
                                SpringValue {
                                    id: qPlayPop
                                    target: row.lit ? 1.0 : 0.0
                                    stiffness: 680
                                    ratio: 0.68
                                    epsilon: 0.002
                                }
                                ShapeMask {
                                    id: rowArt
                                    anchors.left: qIdx.right
                                    anchors.leftMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 48
                                    height: 48
                                    scale: qArtZoom.value
                                    source: row.modelData.cover
                                    sourceWidth: 96
                                    placeholder: win.container
                                    shape: "squircle"
                                    activeShape: "squircle"
                                    active: row.lit
                                    scrimColor: Qt.alpha(win.base, 0.42)
                                    scrimOpacity: row.lit ? 1 : 0
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: 26
                                        height: 26
                                        radius: 13
                                        color: win.accent
                                        opacity: qPlayPop.value
                                        scale: 0.65 + 0.35 * qPlayPop.value
                                        visible: qPlayPop.value > 0.02
                                        Icon {
                                            anchors.centerIn: parent
                                            name: "play_arrow"
                                            filled: true
                                            size: 16
                                            color: win.textOnAccent
                                        }
                                    }
                                }
                                Column {
                                    anchors.left: rowArt.right
                                    anchors.leftMargin: 14
                                    anchors.right: qMoreWrap.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    StyledText {
                                        width: parent.width
                                        role: "titleMedium"
                                        emphasized: true
                                        jp: true
                                        elide: Text.ElideRight
                                        color: row.lit ? win.accent : win.ink
                                        text: row.modelData.name
                                    }
                                    StyledText {
                                        width: parent.width
                                        role: "bodyMedium"
                                        jp: true
                                        elide: Text.ElideRight
                                        color: win.inkDim
                                        text: row.modelData.artist
                                    }
                                }
                                SpringValue {
                                    id: qMorePop
                                    target: row.lit ? 1.0 : 0.0
                                    stiffness: 640
                                    ratio: 0.72
                                    epsilon: 0.002
                                }
                                Item {
                                    id: qMoreWrap
                                    anchors.right: durPill.left
                                    anchors.rightMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 32 * qMorePop.value
                                    height: 32
                                    visible: qMorePop.value > 0.02
                                    IconButton {
                                        id: qMoreBtn
                                        anchors.centerIn: parent
                                        size: "xs"
                                        icon: "more_vert"
                                        iconSize: 18
                                        scale: 0.6 + 0.4 * qMorePop.value
                                        opacity: qMorePop.value
                                        color: "transparent"
                                        contentColor: win.ink
                                        onClicked: {
                                            const pt = qMoreBtn.mapToItem(row, qMoreBtn.width / 2, qMoreBtn.height);
                                            playlistMenu.menuFor(row.modelData.uri, row.modelData.name, row, pt.x, pt.y);
                                        }
                                        Tooltip { text: "More options" }
                                    }
                                }
                                Rectangle {
                                    id: durPill
                                    anchors.right: parent.right
                                    anchors.rightMargin: 14
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 28
                                    width: dur.implicitWidth + 18
                                    radius: height / 2
                                    color: row.lit ? win.tertiary : win.pillBg
                                    Behavior on color { ColorFade {} }
                                    StyledText {
                                        id: dur
                                        anchors.centerIn: parent
                                        role: "labelMedium"
                                        emphasized: true
                                        preset: "badge"
                                        active: row.lit
                                        color: row.lit ? win.textOnTertiary : win.textOnPill
                                        text: win.formatTime(row.modelData.ms / 1000)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ================================================================ home page
        SpotifyHome {
            id: homePage
            view: win
            shown: win.active && win.onHome
            anchors.left: parent.left
            anchors.leftMargin: Math.max(48, scene.width * 0.07)
            anchors.right: parent.right
            anchors.rightMargin: Math.max(48, scene.width * 0.06)
            anchors.top: top.bottom
            anchors.topMargin: 24
            anchors.bottom: parent.bottom
            anchors.bottomMargin: win.hasTrack ? 112 : 32
            Behavior on anchors.bottomMargin { Spring {} }
            opacity: win.onHome ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
            transform: Translate { x: (0 - pagePos.value) * 80 }
        }

        // ================================================================ library page
        SpotifyLibrary {
            id: library
            view: win
            shown: win.active && win.onLib
            searchMode: win.page === "search"
            anchors.left: parent.left
            anchors.leftMargin: Math.max(48, scene.width * 0.07)
            anchors.right: parent.right
            anchors.rightMargin: Math.max(48, scene.width * 0.06)
            anchors.top: top.bottom
            anchors.topMargin: 24
            anchors.bottom: parent.bottom
            anchors.bottomMargin: win.hasTrack ? 112 : 32
            Behavior on anchors.bottomMargin { Spring {} }
            opacity: win.onLib ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
            transform: Translate { x: (2 - pagePos.value) * 80 }
        }

        // ---- on Home / Library / Search: what plays, and the way back ----
        SpringValue {
            id: miniY
            target: scene.height - (mini.up ? mini.height + 28 : -12)
            stiffness: 420
            ratio: 0.78
            epsilon: 0.2
        }
        Clickable {
            id: mini
            readonly property bool up: !win.onNow && win.hasTrack && win.active
            readonly property bool liked: Spotify.likedSet[Soloist.trackUri] === true
            anchors.horizontalCenter: parent.horizontalCenter
            y: miniY.value
            opacity: up ? 1 : 0
            Behavior on opacity { Fade {} }
            visible: opacity > 0.01
            height: 66
            readonly property real actionsW: miniActions.implicitWidth
            readonly property real textCap: Math.max(140, scene.width * 0.56 - (10 + 44 + 14 + 14 + actionsW + 12))
            readonly property real textW: Math.min(Math.max(titleText.implicitWidth, artistText.implicitWidth), textCap)
            width: Math.min(scene.width * 0.56, 10 + 44 + 14 + textW + 14 + actionsW + 12)
            Behavior on width { Spring {} }
            color: Qt.alpha(win.container, 0.94)
            contentColor: win.textOnContainer
            clip: true
            onClicked: win.page = "now"

            ShapeMask {
                id: miniArt
                anchors.left: parent.left
                anchors.leftMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                width: 44
                height: 44
                source: win.artUrl
                sourceWidth: 88
                placeholder: win.container
                shape: win.coverShape
                scale: win.playing ? 1 : 0.9
                Behavior on scale { Spring {} }
            }
            Item {
                anchors.left: miniArt.right
                anchors.leftMargin: 14
                anchors.right: miniActions.left
                anchors.rightMargin: 14
                height: parent.height
                clip: true
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    SwapText {
                        id: titleText
                        width: parent.width
                        role: "titleMedium"
                        emphasized: true
                        jp: true
                        elide: Text.ElideRight
                        color: win.ink
                        value: win.player.trackTitle
                    }
                    SwapText {
                        id: artistText
                        width: parent.width
                        role: "bodyMedium"
                        jp: true
                        elide: Text.ElideRight
                        color: win.inkDim
                        value: win.player.trackArtist
                    }
                }
            }
            Row {
                id: miniActions
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4

                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    size: "xs"
                    icon: "favorite"
                    iconSize: 18
                    iconFilled: mini.liked
                    color: mini.liked ? Qt.alpha(win.accent, 0.18) : "transparent"
                    contentColor: mini.liked ? win.accent : win.inkDim
                    onClicked: win.likeNow()
                    Tooltip { text: mini.liked ? "Unlike song" : "Like song"; keys: "L" }
                }
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    size: "xs"
                    icon: "skip_previous"
                    iconSize: 20
                    color: "transparent"
                    contentColor: win.ink
                    onClicked: win.player.previous()
                    Tooltip { text: "Previous"; keys: "P" }
                }
                IconButton {
                    id: miniPlayBtn
                    anchors.verticalCenter: parent.verticalCenter
                    size: "s"
                    icon: win.playing ? "pause" : "play_arrow"
                    restRadius: win.playing ? Motion.shapeMedium : height / 2
                    color: win.accent
                    contentColor: win.textOnAccent
                    onClicked: win.player.togglePlaying()
                    Tooltip { text: win.playing ? "Pause" : "Play"; keys: "Space" }
                }
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    size: "xs"
                    icon: "skip_next"
                    iconSize: 20
                    color: "transparent"
                    contentColor: win.ink
                    onClicked: win.player.next()
                    Tooltip { text: "Next"; keys: "N" }
                }
            }
            // subtle bottom progress bar inset cleanly along the pill's flat bottom chord
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: parent.height / 2
                anchors.rightMargin: parent.height / 2
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 4
                height: 3
                radius: height / 2
                color: Qt.alpha(win.ink, 0.14)
                Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width * (win.player.length > 0 ? Math.max(0, Math.min(1, win.player.position / win.player.length)) : 0)
                    radius: parent.radius
                    color: win.accent
                }
            }
        }

        // ---- Connect device switcher popover (anchored below devicePill) ----
        Item {
            id: deviceOverlay
            anchors.fill: parent
            z: 18
            visible: deviceCard.opacity > 0.01

            MouseArea {
                anchors.fill: parent
                enabled: win.showDevices
                acceptedButtons: Qt.AllButtons
                onClicked: win.showDevices = false
                onWheel: w => w.accepted = true
            }

            Elevation {
                anchors.fill: deviceCard
                radius: deviceCard.radius
                level: 4
                opacity: deviceCard.opacity
            }
            Rectangle {
                id: deviceCard
                width: 312
                height: devCol.implicitHeight + 32
                x: Math.min(parent.width - width - 32, Math.max(32, top.x + devicePill.x + devicePill.width - width))
                y: top.y + top.height + 10
                radius: Motion.shapeExtraLarge
                color: win.container
                opacity: win.showDevices ? 1 : 0
                scale: win.showDevices ? 1 : 0.92
                transformOrigin: Item.TopRight
                Behavior on opacity { Fade { speed: "fast" } }
                Behavior on scale { Spring { speed: "fast" } }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                }

                Column {
                    id: devCol
                    x: 16
                    y: 16
                    width: parent.width - 32
                    spacing: 10

                    Item {
                        width: parent.width
                        height: 32
                        Row {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "devices"
                                size: 20
                                color: win.accent
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleMedium"
                                emphasized: true
                                preset: "editorial"
                                color: win.textOnContainer
                                text: "Connect to a device"
                            }
                        }
                        IconButton {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            size: "xs"
                            icon: "refresh"
                            color: Qt.alpha(win.ink, 0.10)
                            contentColor: win.ink
                            onClicked: Spotify.loadDevices()
                            Tooltip { text: "Refresh devices"; below: true }
                        }
                    }

                    Item {
                        width: parent.width
                        height: 52
                        visible: Spotify.devicesLoading && Spotify.devices.length === 0
                        LoadingIndicator {
                            anchors.centerIn: parent
                            width: 32
                            height: 32
                            running: parent.visible && win.showDevices
                            color: win.accent
                        }
                    }
                    StyledText {
                        width: parent.width
                        visible: !Spotify.devicesLoading && Spotify.devices.length === 0
                        horizontalAlignment: Text.AlignHCenter
                        role: "bodyMedium"
                        color: win.inkDim
                        text: "No Spotify devices found"
                    }

                    Column {
                        width: parent.width
                        spacing: 3
                        visible: Spotify.devices.length > 0
                        Repeater {
                            model: Spotify.devices
                            delegate: Clickable {
                                id: devRow
                                required property var modelData
                                required property int index
                                readonly property bool first: index === 0
                                readonly property bool last: index === Spotify.devices.length - 1
                                readonly property bool activeDev: !!modelData.active
                                width: parent ? parent.width : 0
                                height: 48
                                readonly property real stateR: activeDev || pressed ? Motion.shapeLarge : hovered ? Motion.shapeMedium : Motion.shapeExtraSmall
                                topLeftRadius: first ? Motion.shapeLarge : stateR
                                topRightRadius: first ? Motion.shapeLarge : stateR
                                bottomLeftRadius: last ? Motion.shapeLarge : stateR
                                bottomRightRadius: last ? Motion.shapeLarge : stateR
                                Behavior on topLeftRadius { Spring { speed: "fast" } }
                                Behavior on topRightRadius { Spring { speed: "fast" } }
                                Behavior on bottomLeftRadius { Spring { speed: "fast" } }
                                Behavior on bottomRightRadius { Spring { speed: "fast" } }
                                color: activeDev ? win.accent : Qt.alpha(win.ink, 0.08)
                                contentColor: activeDev ? win.textOnAccent : win.ink
                                onClicked: {
                                    win.showDevices = false;
                                    Spotify.transferTo(devRow.modelData.id, true, () => {
                                        playlistMenu.say("devices", "Playing on " + devRow.modelData.name);
                                    });
                                }
                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: 14
                                    anchors.rightMargin: 14
                                    spacing: 10
                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: {
                                            const t = String(devRow.modelData.type || "").toLowerCase();
                                            if (t.indexOf("phone") >= 0 || t.indexOf("tablet") >= 0) return "mobile";
                                            if (t.indexOf("speaker") >= 0 || t.indexOf("avr") >= 0) return "speaker";
                                            if (t.indexOf("tv") >= 0) return "tv";
                                            return "computer";
                                        }
                                        size: 20
                                        color: devRow.contentColor
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 76
                                        role: "labelLarge"
                                        emphasized: devRow.activeDev
                                        elide: Text.ElideRight
                                        color: devRow.contentColor
                                        text: devRow.modelData.name
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: devRow.modelData.volume >= 0
                                        role: "labelSmall"
                                        preset: "badge"
                                        color: Qt.alpha(devRow.contentColor, 0.78)
                                        text: devRow.modelData.volume + "%"
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---- right-click menu, playlist picker, toast: over every page, under the key sheet ----
        SpotifyPlaylistMenu {
            id: playlistMenu
            view: win
            anchors.fill: parent
            z: 15
            bottomGap: !win.onNow && win.hasTrack ? 112 : 32
        }
    }
}
