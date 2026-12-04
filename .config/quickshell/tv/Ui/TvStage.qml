import QtQuick
import qs
import qs.Components
import qs.Services

// Everything the TV window shows: the backdrop, the top bar, the section (its page: hero + rows, or its own layout) and the details page over
// it (an anime's own: TvAnimeDetails), the YouTube search page, a YouTube channel's page, plus the input: keys (arrows, OK, Back, Tab, Home, / = YouTube search, q / Menu = quick
// settings), the wheel and
// the pointer (hover moves the focus once it really moves, and holds the layout still: TvState.pointerMode).
// The wheel steps rows; with Shift (or a touchpad's sideways swipe), the cards of the row. Right click = Back. `reveal` (0..1) is the window's open/close spring:
// the backdrop settles 1.04 → 1 with it, and the bar, hero lines and rows replay their staggered entrance.
Item {
    id: stage

    property real reveal: 1

    focus: true

    // the home under the player page: it stops drawing once the player covers the screen
    Item {
        id: home
        anchors.fill: parent
        visible: !player.covering

        // the art behind follows the page's item, else the hero's (which waits for a tab change's swap); a section
        // page that draws its own art (backdrop: false) gets the blurred wallpaper. Search results hold theirs while
        // the pointer drives (a hovered result shows its focus only: the backdrop doesn't swap under the pointer).
        readonly property var art: TvState.page ? (TvState.page.kind === "search" ? _searchArt : TvState.item)
            : section.backdrop ? section.art : null
        readonly property string _detailRowThumb: {
            const p = TvState.page;
            if (!p || p.kind !== "details" || !p.item || !p.item.list || TvState.detailsRow < 0)
                return "";
            const row = p.item.list[TvState.detailsRow];
            return row && row.thumb ? row.thumb : "";
        }
        property var _searchArt: null
        function _followSearch(force) {
            if (force || !TvState.pointerMode)
                _searchArt = TvState.item;
        }
        Connections {
            target: TvState
            function onItemChanged() { home._followSearch(false); }
            function onPointerModeChanged() { home._followSearch(false); }
            function onPageChanged() { home._followSearch(true); }
        }
        TvBackdrop {
            anchors.fill: parent
            source: home._detailRowThumb !== "" ? home._detailRowThumb : home.art ? (home.art.backdrop || "") : ""
            wide: home.art ? !!home.art.backdropWide : true
            blur: home.art ? !!home.art.backdropBlur : false
            soft: home.art ? !!home.art.backdropSoft : false
            poster: home.art ? (home.art.backdropPoster || "") : ""
            aspect: home.art && home.art.posterAspect ? home.art.posterAspect : 2 / 3
            settle: 1.04 - 0.04 * stage.reveal
            settleFrom: home.art && home.art.backdropKick ? home.art.backdropKick : 1.03
            // rows took over the screen (a folded hero, the search grid): the art steps back
            compact: home.topKind === "search" || home.topKind === "channel" || !TvState.page && section.viewCompact
            deep: !TvState.page && section.viewDeep || home.topKind === "anime" && !!TvState.animeNav && TvState.animeNav.deep
        }

        // the section fades away under a page and back when it pops
        TvSection {
            id: section
            anchors.fill: parent
            enter: TvState.live
            opacity: TvState.page ? 0 : 1
            SpringValue { id: sectionScale; target: TvState.page ? 0.965 : 1; stiffness: 380; ratio: 0.8; epsilon: 0.001 }
            scale: sectionScale.value
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
        }

        // the details page on the stack (it stays under a player page), kept while it fades out after Back
        readonly property var detailsPage: {
            const d = TvState.stack.filter(p => p.kind === "details");
            return d.length > 0 ? d[d.length - 1] : null;
        }
        property var lastPage: null
        onDetailsPageChanged: if (detailsPage) lastPage = detailsPage
        TvDetails {
            anchors.fill: parent
            page: home.lastPage
            opacity: home.topKind === "details" ? 1 : 0
            SpringValue { id: detailsScale; target: home.topKind === "details" ? 1 : 0.965; stiffness: 380; ratio: 0.8; epsilon: 0.001 }
            scale: detailsScale.value
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
        }

        // an anime's details page (the newest on the stack; kept while it fades out after Back)
        readonly property var animePage: {
            const a = TvState.stack.filter(p => p.kind === "anime");
            return a.length > 0 ? a[a.length - 1] : null;
        }
        property var lastAnime: null
        onAnimePageChanged: if (animePage) lastAnime = animePage
        TvAnimeDetails {
            anchors.fill: parent
            page: home.lastAnime
            opacity: home.topKind === "anime" ? 1 : 0
            SpringValue { id: animeScale; target: home.topKind === "anime" ? 1 : 0.965; stiffness: 380; ratio: 0.8; epsilon: 0.001 }
            scale: animeScale.value
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
        }

        // the music now-playing page (the newest on the stack; kept while it fades out after Back)
        readonly property var musicPage: {
            const m = TvState.stack.filter(p => p.kind === "musicNow");
            return m.length > 0 ? m[m.length - 1] : null;
        }
        property var lastMusic: null
        onMusicPageChanged: if (musicPage) lastMusic = musicPage
        TvMusicNow {
            anchors.fill: parent
            page: home.lastMusic
            opacity: home.topKind === "musicNow" ? 1 : 0
            SpringValue { id: musicScale; target: home.topKind === "musicNow" ? 1 : 0.965; stiffness: 380; ratio: 0.8; epsilon: 0.001 }
            scale: musicScale.value
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
        }

        // the YouTube search page: shown while it is the top page under any player (a details page opened from
        // a result covers it, Back shows it again)
        readonly property var searchPage: TvState.stack.find(p => p.kind === "search") || null
        // the page on top under any player: it is the one shown (the others fade out under it)
        readonly property string topKind: {
            const s = TvState.stack.filter(p => p.kind !== "player");
            return s.length > 0 ? s[s.length - 1].kind : "";
        }
        readonly property bool searchOnTop: topKind === "search"
        property var lastSearch: null
        onSearchPageChanged: if (searchPage) lastSearch = searchPage
        TvSearch {
            anchors.fill: parent
            stage: stage
            page: home.lastSearch
            opacity: home.searchOnTop ? 1 : 0
            SpringValue { id: searchScale; target: home.searchOnTop ? 1 : 0.965; stiffness: 380; ratio: 0.8; epsilon: 0.001 }
            scale: searchScale.value
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
        }

        // a YouTube channel's page (the newest on the stack; kept while it fades out after Back)
        readonly property var channelPage: {
            const c = TvState.stack.filter(p => p.kind === "channel");
            return c.length > 0 ? c[c.length - 1] : null;
        }
        property var lastChannel: null
        onChannelPageChanged: if (channelPage) lastChannel = channelPage
        TvChannel {
            anchors.fill: parent
            page: home.lastChannel
            opacity: home.topKind === "channel" ? 1 : 0
            SpringValue { id: channelScale; target: home.topKind === "channel" ? 1 : 0.965; stiffness: 380; ratio: 0.8; epsilon: 0.001 }
            scale: channelScale.value
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
        }

        // the Settings page (kept while it fades out after Back)
        readonly property var settingsPage: TvState.stack.find(p => p.kind === "settings") || null
        property var lastSettings: null
        onSettingsPageChanged: if (settingsPage) lastSettings = settingsPage
        TvSettings {
            anchors.fill: parent
            stage: stage
            page: home.lastSettings
            opacity: home.topKind === "settings" ? 1 : 0
            SpringValue { id: settingsScale; target: home.topKind === "settings" ? 1 : 0.965; stiffness: 380; ratio: 0.8; epsilon: 0.001 }
            scale: settingsScale.value
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
        }

        // the Add game page (kept while it fades out after Back)
        readonly property var gameAddPage: TvState.stack.find(p => p.kind === "gameAdd") || null
        property var lastGameAdd: null
        onGameAddPageChanged: if (gameAddPage) lastGameAdd = gameAddPage
        TvGameAdd {
            anchors.fill: parent
            stage: stage
            page: home.lastGameAdd
            opacity: home.topKind === "gameAdd" ? 1 : 0
            SpringValue { id: gameAddScale; target: home.topKind === "gameAdd" ? 1 : 0.965; stiffness: 380; ratio: 0.8; epsilon: 0.001 }
            scale: gameAddScale.value
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
        }

        // a game's Change art page (kept while it fades out after Back)
        readonly property var gameArtPage: TvState.stack.find(p => p.kind === "gameArt") || null
        property var lastGameArt: null
        onGameArtPageChanged: if (gameArtPage) lastGameArt = gameArtPage
        TvGameArt {
            anchors.fill: parent
            stage: stage
            page: home.lastGameArt
            opacity: home.topKind === "gameArt" ? 1 : 0
            SpringValue { id: gameArtScale; target: home.topKind === "gameArt" ? 1 : 0.965; stiffness: 380; ratio: 0.8; epsilon: 0.001 }
            scale: gameArtScale.value
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
        }

        // Weekly Airing & Live Guide page (Arc 4 / G5)
        TvGuidePage {}

        TvTopBar {
            Appear { shown: TvState.live; lift: -16; from: 1; frameSpring: true }
        }
    }

    TvPlayer {
        id: player
        anchors.fill: parent
    }
    // the song card in the corner (Spotify playing while nothing of the Music tab shows it)
    TvMusicMini {
        anchors.fill: parent
    }
    // keys come back to the home when the player page closes
    Connections {
        target: TvState
        property int _stackLen: TvState.stack.length
        function onPlayerOpenChanged() { if (!TvState.playerOpen) stage.forceActiveFocus(); }
        function onLiveChanged() { if (TvState.live) hintBar.wake(); }
        function onSectionChanged() { hintBar.wake(); TvState.playCue("move"); }
        function onPageChanged() { hintBar.wake(); }
        function onZoneChanged() { TvState.playCue("move"); }
        function onRowChanged() { TvState.playCue("move"); }
        function onBarItemChanged() { TvState.playCue("move"); }
        function onHeroActionChanged() { TvState.playCue("move"); }
        function onDetailsRowChanged() { TvState.playCue("move"); }
        function onDetailsActionChanged() { TvState.playCue("move"); }
        function onDetailsChannelChanged() { TvState.playCue("move"); }
        function onDetailsCommentChanged() { TvState.playCue("move"); }
        function onSearchIndexChanged() { TvState.playCue("move"); }
        function onSearchRecentChanged() { TvState.playCue("move"); }
        function onSheetChanged() { if (TvState.sheet !== "") TvState.playCue("sheet"); }
        function onStackChanged() {
            const n = TvState.stack.length;
            if (n > _stackLen && !TvState.playerOpen)
                TvState.playCue("open");
            else if (n < _stackLen)
                TvState.playCue("back");
            _stackLen = n;
        }
    }

    // subtle bottom-right contextual remote/key hint pill; auto-hides after 7 s of inactivity or during playback/sheets
    Item {
        id: hintBar
        property bool awake: false
        function wake() {
            awake = true;
            hintIdle.restart();
        }
        Timer {
            id: hintIdle
            interval: 7000
            onTriggered: hintBar.awake = false
        }
        readonly property bool shown: TvState.live && awake && !TvState.playerOpen && !TvState.sheet && !TvState.mini && !TvState.reading
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.rightMargin: TvMetrics.safeX
        anchors.bottomMargin: 24
        width: hintRow.implicitWidth + 28
        height: 40
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "default" } }

        Elevation {
            anchors.fill: parent
            level: 1
            radius: height / 2
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Qt.alpha(Colors.surface_container_high, 0.78)
            StateLayer {
                tint: Colors.on_surface
                hovered: hintHover.hovered
            }
        }
        Row {
            id: hintRow
            anchors.centerIn: parent
            spacing: 16
            Repeater {
                model: TvState.page
                    ? [{ cap: "OK", text: "Select" }, { cap: "Esc", text: "Back" }, { cap: "?", text: "Keys" }]
                    : [{ cap: "OK", text: "Open" }, { cap: "Q", text: "Quick" }, { cap: "?", text: "Keys" }]
                delegate: Row {
                    required property var modelData
                    spacing: 6
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(24, capLbl.implicitWidth + 12)
                        height: 24
                        radius: Motion.shapeExtraSmall
                        color: Colors.surface_container_highest
                        StyledText {
                            id: capLbl
                            anchors.centerIn: parent
                            role: "labelSmall"
                            emphasized: true
                            color: Colors.on_surface
                            text: modelData.cap
                        }
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelMedium"
                        color: Colors.on_surface_variant
                        text: modelData.text
                    }
                }
            }
        }
        HoverHandler { id: hintHover }
        TapHandler {
            gesturePolicy: TapHandler.WithinBounds
            onTapped: TvState.openSheet("help")
        }
    }

    // over a playing video the bottom belongs to the player's controls: the toast moves to the top
    TvToast { overVideo: player.covering }

    // ---- input ----
    Keys.onPressed: event => {
        // the player page: its keys go to mpv; what mpv leaves (held-key repeats) must not move the home below
        if (TvState.playerOpen) {
            event.accepted = true;
            return;
        }
        // read idleAmbient BEFORE keysDrive() so the waking key doesn't also move focus
        if (TvState.idleAmbient) {
            TvState.wakeAmbient();
            event.accepted = true;
            return;
        }
        TvState.keysDrive();
        hintBar.wake();
        // the mini player (G4): Space and the media keys play / pause it from anywhere, P grows it back
        if (TvState.mini && !TvState.sheet) {
            switch (event.key) {
            case Qt.Key_Space:
            case Qt.Key_MediaPlay:
            case Qt.Key_MediaPause:
            case Qt.Key_MediaTogglePlayPause:
                if (!event.isAutoRepeat)
                    TvState.pauseMini();
                event.accepted = true;
                return;
            case Qt.Key_P:
                if (!event.isAutoRepeat)
                    TvState.growMini();
                event.accepted = true;
                return;
            }
        }
        // no video in the corner: the media keys are Spotify's, from anywhere in TV
        switch (event.key) {
        case Qt.Key_MediaPlay:
        case Qt.Key_MediaPause:
        case Qt.Key_MediaTogglePlayPause:
            if (!event.isAutoRepeat)
                TvMusic.toggleSong();
            event.accepted = true;
            return;
        case Qt.Key_MediaNext:
            if (TvMusic.hasTrack)
                TvMusic.next();
            event.accepted = true;
            return;
        case Qt.Key_MediaPrevious:
            if (TvMusic.hasTrack)
                TvMusic.prev();
            event.accepted = true;
            return;
        }
        switch (event.key) {
        case Qt.Key_Up: TvState.move("up"); break;
        case Qt.Key_Down: TvState.move("down"); break;
        case Qt.Key_Left: TvState.move("left"); break;
        case Qt.Key_Right: TvState.move("right"); break;
        case Qt.Key_Return:
        case Qt.Key_Enter:
        case Qt.Key_Space:
        case Qt.Key_Select:
            if (!event.isAutoRepeat) {
                TvState.pressing = true;
                okHold.restart();
            }
            break;
        // the cheat sheet (Ui/TvHelp); OK held opens it too (okHold)
        case Qt.Key_Question:
        case Qt.Key_F1:
            if (!event.isAutoRepeat)
                TvState.openSheet("help");
            break;
        case Qt.Key_Escape:
        case Qt.Key_Back:
        case Qt.Key_Backspace: {
            const n = TvState.stack.length;
            TvState.back();
            if (TvState.stack.length === n)
                TvState.playCue("back");
            break;
        }
        // (Shift+Tab is Backtab only where the keymap makes it ISO_Left_Tab; a virtual keyboard sends Tab + Shift)
        case Qt.Key_Tab: TvState.stepSection(event.modifiers & Qt.ShiftModifier ? -1 : 1); break;
        case Qt.Key_Backtab: TvState.stepSection(-1); break;
        case Qt.Key_HomePage: TvState.home(); break;
        // quick settings
        case Qt.Key_Q:
        case Qt.Key_Menu:
            TvState.openSheet("quick");
            break;
        // Vibe mood dial (S2): V opens or closes cleanly; R rerolls inside
        case Qt.Key_V:
            if (!event.isAutoRepeat && (!TvState.page || TvState.sheet === "vibe"))
                TvState.openVibe();
            break;
        case Qt.Key_R:
            if (!event.isAutoRepeat && TvState.sheet === "vibe") {
                TvState.sheetKey("reroll");
                break;
            }
            return;
        // Ask Gemini concierge (G6)
        case Qt.Key_G:
            if (!event.isAutoRepeat && !TvState.page)
                TvState.openAsk();
            break;
        case Qt.Key_Slash:
            if (TvState.page)
                return;
            TvState.openSearch("");
            break;
        // Skip focused anime recommendation (For you row)
        case Qt.Key_X:
        case Qt.Key_Delete:
            if (!event.isAutoRepeat && !TvState.page && TvState.nav && typeof TvState.nav.skipFocusedRec === "function"
                && TvState.nav.skipFocusedRec()) {
                TvState.playCue("back");
                break;
            }
            return;
        // Undo active toast action (e.g. skipped recommendation)
        case Qt.Key_Z:
            if (!event.isAutoRepeat && TvState.toast && typeof TvState.toast.onAction === "function"
                && TvState.runToastAction()) {
                TvState.playCue("select");
                break;
            }
            return;
        default: return;
        }
        event.accepted = true;
    }
    Keys.onReleased: event => {
        if (TvState.playerOpen) {
            event.accepted = true;
            return;
        }
        if (event.isAutoRepeat)
            return;
        okHold.stop();
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space && !TvState.mini || event.key === Qt.Key_Select) {
            if (TvState.pressing) {
                TvState.pressing = false;
                const n = TvState.stack.length, s = TvState.sheet;
                TvState.ok();
                if (TvState.stack.length === n && TvState.sheet === s && !TvState.idleAmbient)
                    TvState.playCue("select");
            }
            event.accepted = true;
        }
    }

    // OK held this long opens the cheat sheet (for a remote with only arrows, OK and Back); its release then acts
    // on nothing
    Timer {
        id: okHold
        interval: 800
        onTriggered: if (TvState.pressing) {
            TvState.pressing = false;
            TvState.openSheet("help");
        }
    }

    // one row or card per wheel notch (a touchpad's small deltas add up to a notch)
    property real _wy: 0
    property real _wx: 0
    WheelHandler {
        enabled: !TvState.playerOpen
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            if (TvState.idleAmbient) {
                TvState.wakeAmbient();
                return;
            }
            TvState.keysDrive();
        hintBar.wake();
            // rows only, unless Shift is held (a wheel's stray sideways delta never moves the cards); a touchpad's
            // mostly sideways swipe moves along the cards
            const pad = event.device && event.device.type === PointerDevice.TouchPad;
            const sideways = !!(event.modifiers & Qt.ShiftModifier)
                || pad && Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y);
            if (sideways) {
                stage._wx += event.angleDelta.x !== 0 ? event.angleDelta.x : event.angleDelta.y;
                while (Math.abs(stage._wx) >= 120) {
                    TvState.move(stage._wx < 0 ? "right" : "left");
                    stage._wx -= 120 * Math.sign(stage._wx);
                }
            } else {
                stage._wy += event.angleDelta.y;
                while (Math.abs(stage._wy) >= 120) {
                    TvState.move(stage._wy < 0 ? "down" : "up");
                    stage._wy -= 120 * Math.sign(stage._wy);
                }
            }
        }
    }
    // (real pointer moves are spotted by the pointer layer over the whole window, in shell.qml)
    // the mouse's back button and the right button = Back
    TapHandler {
        acceptedButtons: Qt.BackButton | Qt.RightButton
        onTapped: {
            const n = TvState.stack.length;
            TvState.back();
            if (TvState.stack.length === n)
                TvState.playCue("back");
        }
    }
}
