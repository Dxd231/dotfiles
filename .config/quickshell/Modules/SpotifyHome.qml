pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The Home page of the own Spotify player (Modules/SpotifyView.qml, Ctrl+1): editorial greeting,
// "Jump back in" full-bleed cinema cards (recent playlists / albums / artists, played with playContext),
// "Your top artists" (circle portrait strip with rank badges, opens the artist sheet), "On repeat"
// (short-term top tracks) and "Recently played" (first 10). Loaded on first visit with a 10-minute
// throttle in Services/Spotify.qml. Colours come from the view's cover palette.
//
// Keys (handleKey, called by the view): arrows move across sections and grids, Enter plays or opens,
// Shift+Enter queues a track, A adds to playlist, L likes/unlikes, / jumps to Search.
Item {
    id: home

    required property var view
    property bool shown: false

    readonly property var jumpItems: Spotify.home.jumpBackIn || []
    readonly property var topArtists: Spotify.home.topArtists || []
    readonly property var topTracks: Spotify.home.topTracks || []
    readonly property var recentTracks: (Spotify.recent || []).slice(0, 10)
    readonly property bool hasAny: jumpItems.length + topArtists.length + topTracks.length + recentTracks.length > 0
    readonly property bool loading: Spotify.signedIn && Spotify.home.loading && !hasAny

    property bool kbActive: false
    property string fSec: ""
    property int fIdx: 0
    property int hoveredJump: -1
    property int hoveredArtist: -1
    property string greetingWord: "Welcome back"

    function updateGreeting() {
        const h = new Date().getHours();
        greetingWord = h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening";
    }

    onShownChanged: {
        if (shown) {
            updateGreeting();
            if (Spotify.signedIn)
                Spotify.loadHome(false);
        } else {
            kbActive = false;
            hoveredJump = -1;
            hoveredArtist = -1;
        }
    }

    Connections {
        target: Spotify
        function onSignedInChanged() {
            if (home.shown && Spotify.signedIn)
                Spotify.loadHome(false);
        }
    }

    // pointer movement hides keyboard focus
    HoverHandler {
        property point last: Qt.point(-1, -1)
        onPointChanged: {
            const p = point.position;
            if (Math.abs(p.x - last.x) + Math.abs(p.y - last.y) > 2)
                home.kbActive = false;
            last = p;
        }
    }

    // ---- actions ----
    function pickJump(c) {
        if (!c)
            return;
        if (c.kind === "artist") {
            view.openArtist(c.id || c.sid, c.uri, c.name, c.cover);
            return;
        }
        if (Soloist.contextUri !== "" && Soloist.contextUri === c.uri)
            view.player.togglePlaying();
        else
            Spotify.playContext(c.uri);
    }

    function openJumpSheet(c) {
        if (!c)
            return;
        if (c.kind === "artist") {
            view.openArtist(c.id || c.sid, c.uri, c.name, c.cover);
        } else {
            view.openContext({
                uri: c.uri,
                sid: c.id || c.sid || "",
                name: c.name || "",
                sub: c.sub || "",
                cover: c.cover || "",
                kind: c.kind || "playlist",
                readable: c.readable !== false
            });
        }
    }

    function pickArtist(a) {
        if (!a)
            return;
        view.openArtist(a.id, a.uri, a.name, a.cover);
    }

    function playTrackList(list, i) {
        if (!list || i < 0 || i >= list.length)
            return;
        Spotify.playUris(list.slice(i, i + 25).map(t => t.uri), 0);
    }

    // ---- keyboard navigation ----
    readonly property var order: {
        const o = [];
        if (jumpItems.length > 0)
            o.push("jump");
        if (topArtists.length > 0)
            o.push("artists");
        if (topTracks.length > 0)
            o.push("topTracks");
        if (recentTracks.length > 0)
            o.push("recent");
        return o;
    }

    readonly property int jumpCols: Math.max(2, Math.min(4, Math.floor((flick.width - 24) / 260)))

    function countOf(sec) {
        if (sec === "jump") return jumpItems.length;
        if (sec === "artists") return topArtists.length;
        if (sec === "topTracks") return topTracks.length;
        if (sec === "recent") return recentTracks.length;
        return 0;
    }

    function ensureFocus() {
        if (order.length === 0)
            return false;
        if (order.indexOf(fSec) < 0) {
            fSec = order[0];
            fIdx = 0;
        } else {
            fIdx = Math.max(0, Math.min(countOf(fSec) - 1, fIdx));
        }
        return true;
    }

    function moveTo(sec, idx) {
        fSec = sec;
        fIdx = Math.max(0, Math.min(countOf(sec) - 1, idx));
        kbActive = true;
        reveal();
    }

    function moveVertical(dir) {
        if (!ensureFocus())
            return;
        if (!kbActive) {
            kbActive = true;
            reveal();
            return;
        }
        if (fSec === "jump") {
            const next = fIdx + dir * jumpCols;
            if (next >= 0 && next < jumpItems.length) {
                moveTo("jump", next);
                return;
            }
        } else if (fSec === "topTracks" || fSec === "recent") {
            const next = fIdx + dir;
            if (next >= 0 && next < countOf(fSec)) {
                moveTo(fSec, next);
                return;
            }
        }
        const at = order.indexOf(fSec) + dir;
        if (at >= 0 && at < order.length) {
            const sec = order[at];
            const idx = (sec === "topTracks" || sec === "recent")
                ? (dir > 0 ? 0 : countOf(sec) - 1)
                : Math.min(fIdx % Math.max(1, jumpCols), countOf(sec) - 1);
            moveTo(sec, idx);
        }
    }

    function moveHorizontal(dir) {
        if (!ensureFocus())
            return;
        if (!kbActive) {
            kbActive = true;
            reveal();
            return;
        }
        if (fSec === "jump" || fSec === "artists") {
            const next = fIdx + dir;
            if (next >= 0 && next < countOf(fSec))
                moveTo(fSec, next);
        }
    }

    function reveal() {
        Qt.callLater(() => {
            let item = null;
            if (fSec === "jump")
                item = jumpRep.itemAt(fIdx);
            else if (fSec === "artists") {
                artistStrip.reveal(fIdx);
                item = artistStrip;
            } else if (fSec === "topTracks")
                item = topTrackRep.itemAt(fIdx);
            else if (fSec === "recent")
                item = recentTrackRep.itemAt(fIdx);
            if (item)
                flick.show(item);
        });
    }

    function handleKey(ev) {
        const k = ev.key;
        const enter = k === Qt.Key_Return || k === Qt.Key_Enter;
        const shift = ev.modifiers & Qt.ShiftModifier;
        if (k === Qt.Key_Up || k === Qt.Key_Down) {
            moveVertical(k === Qt.Key_Up ? -1 : 1);
            return true;
        }
        if (k === Qt.Key_Left || k === Qt.Key_Right) {
            if (fSec === "jump" || fSec === "artists" || !kbActive) {
                moveHorizontal(k === Qt.Key_Left ? -1 : 1);
                return true;
            }
            return false;
        }
        if (!kbActive || !ensureFocus())
            return false;
        if (fSec === "topTracks" || fSec === "recent") {
            const list = fSec === "topTracks" ? topTracks : recentTracks;
            const t = list[fIdx];
            const rep = fSec === "topTracks" ? topTrackRep : recentTrackRep;
            if (!t)
                return false;
            if (k === Qt.Key_L) {
                view.plMenu.like(t.uri, t.name);
                return true;
            }
            if (k === Qt.Key_A) {
                view.plMenu.pickFor([t.uri], t.name, rep.itemAt(fIdx));
                return true;
            }
            if (enter) {
                if (shift)
                    view.plMenu.queue(t.uri, t.name);
                else
                    playTrackList(list, fIdx);
                return true;
            }
        } else if (enter) {
            if (fSec === "jump")
                pickJump(jumpItems[fIdx]);
            else if (fSec === "artists")
                pickArtist(topArtists[fIdx]);
            return true;
        }
        return false;
    }

    // ---- loading state ----
    LoadingIndicator {
        anchors.centerIn: parent
        width: 68
        height: 68
        visible: home.loading
        running: visible && home.shown && home.view.active
        color: home.view.accent
    }

    // ---- signed-out / empty state ----
    Column {
        anchors.centerIn: parent
        spacing: 16
        opacity: !home.loading && (!Spotify.signedIn || (!home.hasAny && !Spotify.home.topDenied)) ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }

        ShapeBadge {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 84
            height: 84
            shapeRest: "cookie9"
            shapeActive: "sunny"
            calmRest: false
            ownHover: false
            color: Qt.alpha(home.view.accent, 0.22)
            Icon {
                anchors.centerIn: parent
                name: Spotify.signedIn ? "music_note" : "login"
                size: 38
                color: home.view.accent
            }
        }
        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            role: "headlineSmall"
            emphasized: true
            preset: "editorial"
            color: home.view.ink
            text: !Spotify.signedIn ? "Sign in to see your Home" : "Nothing here yet"
        }
        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            role: "bodyLarge"
            color: home.view.inkDim
            text: !Spotify.signedIn
                ? "Connect your Spotify account for Jump back in, top artists, and recent plays"
                : "Play a few tracks and your Home shelves will fill right in"
        }
        Button {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: !Spotify.signedIn
            size: "m"
            icon: "login"
            text: Spotify.authState === "waiting" ? "Open browser again" : "Sign in"
            color: home.view.accent
            contentColor: home.view.textOnAccent
            onClicked: Spotify.login()
        }
    }

    // ---- main scrollable content ----
    Flickable {
        id: flick
        anchors.fill: parent
        anchors.leftMargin: -12
        anchors.rightMargin: -12
        contentWidth: width
        contentHeight: col.implicitHeight + 36
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        opacity: Spotify.signedIn && (home.hasAny || Spotify.home.topDenied) ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }

        function scrollTo(y) {
            const to = Math.max(0, Math.min(y, Math.max(0, contentHeight - height)));
            if (Math.abs(to - contentY) < 0.5)
                return;
            scrollAnim.stop();
            scrollAnim.from = contentY;
            scrollAnim.to = to;
            scrollAnim.start();
        }
        function show(item) {
            const top = item.mapToItem(col, 0, 0).y - 16;
            const bottom = top + item.height + 32;
            if (top < contentY)
                scrollTo(top);
            else if (bottom > contentY + height)
                scrollTo(bottom - height);
        }
        NumberAnimation {
            id: scrollAnim
            target: flick
            property: "contentY"
            duration: Motion.medium2
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.emphasizedDecelerate
        }

        Column {
            id: col
            x: 12
            width: flick.width - 24
            spacing: 34

            // ================================================================ Editorial Header
            Item {
                width: parent.width
                height: 60
                Appear { shown: home.shown; delay: 30 }

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 14

                    ShapeBadge {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 48
                        height: 48
                        shapeRest: "cookie9"
                        shapeActive: "sunny"
                        calmRest: false
                        ownHover: true
                        color: home.view.accent
                        Icon {
                            anchors.centerIn: parent
                            name: "auto_awesome"
                            filled: true
                            size: 24
                            color: home.view.textOnAccent
                        }
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        StyledText {
                            role: "headlineMedium"
                            emphasized: true
                            jp: true
                            color: home.view.ink
                            text: home.greetingWord + (Spotify.userName !== "" ? ", " + Spotify.userName : "")
                        }
                        StyledText {
                            role: "bodyMedium"
                            color: home.view.inkDim
                            text: Spotify.home.loading ? "Refreshing your mix…" : "Picked from your recent listening"
                        }
                    }
                }

                IconButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    size: "s"
                    icon: "refresh"
                    enabled: !Spotify.home.loading
                    color: Qt.alpha(home.view.container, 0.85)
                    contentColor: home.view.textOnContainer
                    onClicked: Spotify.loadHome(true)
                    Tooltip { text: "Refresh Home"; below: true }
                }
            }

            // ================================================================ Scope notice (top-read 403)
            Rectangle {
                width: parent.width
                height: scopeRow.implicitHeight + 32
                visible: Spotify.home.topDenied
                radius: Motion.shapeExtraLarge
                color: Qt.alpha(home.view.container, 0.85)
                Appear { shown: home.shown && Spotify.home.topDenied; delay: 50 }

                Item {
                    id: scopeRow
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 22
                    anchors.rightMargin: 18
                    implicitHeight: Math.max(scopeText.implicitHeight, scopeBtn.implicitHeight)

                    Row {
                        id: scopeText
                        anchors.left: parent.left
                        anchors.right: scopeBtn.left
                        anchors.rightMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 14

                        ShapeBadge {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 40
                            height: 40
                            shapeRest: "clover4"
                            shapeActive: "clover4"
                            calmRest: false
                            ownHover: false
                            color: home.view.tertiary
                            Icon {
                                anchors.centerIn: parent
                                name: "auto_awesome"
                                size: 20
                                color: home.view.textOnTertiary
                            }
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - 54
                            spacing: 2
                            StyledText {
                                width: parent.width
                                role: "titleMedium"
                                emphasized: true
                                preset: "editorial"
                                color: home.view.textOnContainer
                                text: "Sign in again for Top artists & On repeat"
                            }
                            StyledText {
                                width: parent.width
                                role: "bodyMedium"
                                wrapMode: Text.Wrap
                                color: Qt.alpha(home.view.textOnContainer, 0.78)
                                text: "Your current Spotify sign-in predates top-listening permissions"
                            }
                        }
                    }

                    Button {
                        id: scopeBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        size: "s"
                        icon: "login"
                        text: "Sign in again"
                        color: home.view.accent
                        contentColor: home.view.textOnAccent
                        onClicked: Spotify.login()
                    }
                }
            }

            // ================================================================ 1. Jump back in (Cinema Grid)
            Column {
                id: jumpSection
                width: parent.width
                spacing: 14
                visible: home.jumpItems.length > 0

                SectionHeader {
                    view: home.view
                    icon: "bolt"
                    title: "Jump back in"
                    badge: home.jumpItems.length + (home.jumpItems.length === 1 ? " mix" : " mixes")
                    shown: home.shown
                    delay: 60
                }

                Grid {
                    id: jumpGrid
                    width: parent.width
                    columns: home.jumpCols
                    columnSpacing: 16
                    rowSpacing: 16
                    readonly property real cardW: Math.floor((width - (columns - 1) * columnSpacing) / columns)
                    readonly property real cardH: Math.round(cardW * 0.78)
                    readonly property bool anyLit: home.hoveredJump >= 0 || (home.kbActive && home.fSec === "jump")

                    Repeater {
                        id: jumpRep
                        model: home.jumpItems
                        delegate: Item {
                            id: jCell
                            required property var modelData
                            required property int index
                            width: jumpGrid.cardW
                            height: jumpGrid.cardH
                            readonly property bool focused: home.kbActive && home.fSec === "jump" && home.fIdx === index
                            readonly property bool _hovered: jHit.containsMouse || jPlayHit.containsMouse
                            readonly property bool lit: _hovered || focused
                            readonly property bool here: Soloist.contextUri !== "" && Soloist.contextUri === modelData.uri
                            readonly property bool playingHere: here && home.view.playing
                            z: lit ? 4 : here ? 2 : 1

                            on_HoveredChanged: {
                                if (_hovered)
                                    home.hoveredJump = index;
                                else if (home.hoveredJump === index)
                                    home.hoveredJump = -1;
                            }
                            Component.onDestruction: {
                                if (home.hoveredJump === index)
                                    home.hoveredJump = -1;
                            }

                            opacity: jumpGrid.anyLit && !lit && !here ? 0.68 : 1.0
                            Behavior on opacity { Fade {} }

                            SpringValue {
                                id: jScale
                                target: jHit.pressed ? 0.96 : jCell.lit ? 1.05 : 1.0
                                stiffness: 740
                                ratio: 0.62
                                epsilon: 0.0005
                            }
                            SpringValue {
                                id: jRad
                                target: jCell.lit || jCell.here ? Motion.shapeExtraLargeIncreased : Motion.shapeLarge
                                stiffness: 720
                                ratio: 0.78
                                epsilon: 0.05
                            }
                            SpringValue {
                                id: jArtZoom
                                target: jCell.lit || jCell.here ? 1.08 : 1.0
                                stiffness: 320
                                ratio: 0.85
                                epsilon: 0.001
                            }
                            SpringValue {
                                id: jMedallion
                                target: jCell.lit || jCell.here ? 1.0 : 0.0
                                stiffness: jCell.lit || jCell.here ? 540 : 680
                                ratio: jCell.lit || jCell.here ? 0.58 : 1.0
                                epsilon: 0.002
                            }

                            Item {
                                anchors.fill: parent
                                Appear { shown: home.shown; delay: 70 + Math.min(jCell.index, 7) * 28 }

                                Item {
                                    anchors.fill: parent
                                    scale: jScale.value

                                    Elevation {
                                        anchors.fill: parent
                                        radius: jRad.value
                                        level: jCell.lit ? 3 : jCell.here ? 2 : 1
                                        shadowColor: home.view.base
                                    }

                                    ClippingRectangle {
                                        anchors.fill: parent
                                        radius: jRad.value
                                        color: home.view.container

                                        Image {
                                            anchors.fill: parent
                                            visible: (jCell.modelData.cover || "") !== ""
                                            source: jCell.modelData.cover || ""
                                            fillMode: Image.PreserveAspectCrop
                                            sourceSize.width: 480
                                            asynchronous: true
                                            smooth: true
                                            scale: jArtZoom.value
                                        }

                                        // fallback artwork
                                        Item {
                                            anchors.fill: parent
                                            visible: (jCell.modelData.cover || "") === ""
                                            Rectangle {
                                                anchors.fill: parent
                                                color: home.view.container
                                            }
                                            Icon {
                                                anchors.centerIn: parent
                                                anchors.verticalCenterOffset: -14
                                                name: jCell.modelData.kind === "album" ? "album"
                                                    : jCell.modelData.kind === "artist" ? "artist" : "queue_music"
                                                size: parent.height * 0.34
                                                color: Qt.alpha(home.view.textOnContainer, 0.55)
                                                scale: jArtZoom.value
                                            }
                                        }

                                        // solid M3E tonal scrim over cover art
                                        Rectangle {
                                            anchors.fill: parent
                                            color: Qt.alpha(home.view.base, 0.56)
                                        }

                                        // soft borderless accent wash on focus / playing
                                        Rectangle {
                                            anchors.fill: parent
                                            color: Qt.alpha(home.view.accent, jCell.here ? 0.16 : jCell.lit ? 0.09 : 0)
                                            Behavior on color { ColorFade {} }
                                        }

                                        // M3E state layer
                                        Rectangle {
                                            anchors.fill: parent
                                            color: home.view.ink
                                            opacity: jHit.pressed ? Motion.statePressed : jCell.focused ? Motion.stateFocus
                                                : jCell.lit ? Motion.stateHover : 0
                                            visible: opacity > 0.001
                                            Behavior on opacity { Fade {} }
                                        }

                                        // top-left eyebrow pill: solid vivid Playing pill or kind tag
                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.margins: 12
                                            height: 26
                                            width: jTagRow.implicitWidth + 18
                                            radius: height / 2
                                            color: jCell.here ? home.view.accent : home.view.pillBg
                                            Behavior on color { ColorFade {} }
                                            Row {
                                                id: jTagRow
                                                anchors.centerIn: parent
                                                spacing: 5
                                                Icon {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    visible: jCell.here
                                                    name: jCell.playingHere ? "graphic_eq" : "pause"
                                                    size: 14
                                                    color: home.view.textOnAccent
                                                }
                                                StyledText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    role: "labelSmall"
                                                    emphasized: true
                                                    preset: jCell.playingHere ? "live" : "badge"
                                                    active: jCell.lit || jCell.here
                                                    color: jCell.here ? home.view.textOnAccent : home.view.textOnPill
                                                    text: jCell.here ? (jCell.playingHere ? "Playing" : "Paused")
                                                        : jCell.modelData.kind === "album" ? "Album"
                                                        : jCell.modelData.kind === "artist" ? "Artist" : "Playlist"
                                                }
                                            }
                                        }

                                        // editorial bottom title & subtitle
                                        Column {
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            anchors.leftMargin: 16
                                            anchors.rightMargin: 16
                                            anchors.bottomMargin: 14
                                            spacing: 2
                                            StyledText {
                                                width: parent.width
                                                role: "titleMedium"
                                                emphasized: true
                                                jp: true
                                                maximumLineCount: 2
                                                wrapMode: Text.Wrap
                                                elide: Text.ElideRight
                                                color: jCell.here ? home.view.accent : home.view.ink
                                                text: jCell.modelData.name || ""
                                            }
                                            StyledText {
                                                width: parent.width
                                                role: "bodySmall"
                                                jp: true
                                                elide: Text.ElideRight
                                                color: home.view.inkDim
                                                text: jCell.modelData.sub || ""
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: jHit
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: m => {
                                            if (m.button === Qt.RightButton)
                                                home.openJumpSheet(jCell.modelData);
                                            else
                                                home.pickJump(jCell.modelData);
                                        }
                                    }

                                    // pop-in / spinning cookie9 play medallion (CPU-gated)
                                    Item {
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 12
                                        width: 44
                                        height: 44
                                        scale: jMedallion.value
                                        opacity: Math.min(1, jMedallion.value * 1.2)
                                        visible: jMedallion.value > 0.01

                                        ShapeBadge {
                                            anchors.fill: parent
                                            shapeRest: "cookie9"
                                            shapeActive: "cookie9"
                                            calmRest: false
                                            ownHover: false
                                            spinning: jCell.playingHere && home.shown && home.view.active
                                            spinSpeed: 24
                                            color: home.view.accent
                                            badgeScale: jPlayHit.pressed ? 0.90 : jPlayHit.containsMouse ? 1.12 : 1.0

                                            Icon {
                                                anchors.centerIn: parent
                                                name: jCell.playingHere
                                                    ? (jPlayHit.containsMouse ? "pause" : "graphic_eq")
                                                    : (jCell.modelData.kind === "artist" ? "arrow_forward" : "play_arrow")
                                                filled: true
                                                size: 22
                                                color: home.view.textOnAccent
                                            }
                                        }

                                        MouseArea {
                                            id: jPlayHit
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: home.pickJump(jCell.modelData)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ================================================================ 2. Your top artists (Circle Strip)
            Column {
                id: artistSection
                width: parent.width
                spacing: 14
                visible: home.topArtists.length > 0

                SectionHeader {
                    view: home.view
                    icon: "artist"
                    title: "Your top artists"
                    badge: "This month"
                    shown: home.shown
                    delay: 120
                }

                ListView {
                    id: artistStrip
                    width: parent.width
                    height: 236
                    orientation: ListView.Horizontal
                    clip: true
                    spacing: 12
                    boundsBehavior: Flickable.StopAtBounds
                    model: home.topArtists
                    readonly property real cellW: 176
                    readonly property bool anyLit: home.hoveredArtist >= 0 || (home.kbActive && home.fSec === "artists")

                    function reveal(i) {
                        const left = i * (cellW + spacing);
                        let to = contentX;
                        if (left < contentX)
                            to = left;
                        else if (left + cellW > contentX + width)
                            to = left + cellW - width;
                        to = Math.max(0, Math.min(to, Math.max(0, contentWidth - width)));
                        if (Math.abs(to - contentX) < 0.5)
                            return;
                        aScroll.stop();
                        aScroll.from = contentX;
                        aScroll.to = to;
                        aScroll.start();
                    }
                    NumberAnimation {
                        id: aScroll
                        target: artistStrip
                        property: "contentX"
                        duration: Motion.medium2
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Motion.emphasizedDecelerate
                    }

                    delegate: Item {
                        id: aCell
                        required property var modelData
                        required property int index
                        width: artistStrip.cellW
                        height: artistStrip.height
                        readonly property bool focused: home.kbActive && home.fSec === "artists" && home.fIdx === index
                        readonly property bool _hovered: aHit.containsMouse
                        readonly property bool lit: _hovered || focused
                        readonly property string firstGenre: (modelData.genres && modelData.genres.length > 0) ? modelData.genres[0] : ""

                        on_HoveredChanged: {
                            if (_hovered)
                                home.hoveredArtist = index;
                            else if (home.hoveredArtist === index)
                                home.hoveredArtist = -1;
                        }
                        Component.onDestruction: {
                            if (home.hoveredArtist === index)
                                home.hoveredArtist = -1;
                        }

                        opacity: artistStrip.anyLit && !lit ? 0.68 : 1.0
                        Behavior on opacity { Fade {} }

                        SpringValue {
                            id: aScale
                            target: aHit.pressed ? 0.94 : aCell.lit ? 1.08 : 1.0
                            stiffness: 680
                            ratio: 0.62
                            epsilon: 0.0005
                        }

                        Appear { shown: home.shown; delay: 140 + Math.min(aCell.index, 8) * 26 }

                        Item {
                            id: aPortrait
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 12
                            width: 146
                            height: 146
                            scale: aScale.value

                            Elevation {
                                anchors.fill: parent
                                radius: width / 2
                                level: aCell.lit ? 3 : 1
                                shadowColor: home.view.base
                            }

                            ShapeMask {
                                anchors.fill: parent
                                source: aCell.modelData.cover || ""
                                sourceWidth: 292
                                placeholder: home.view.container
                                shape: "circle"
                                scrimColor: home.view.ink
                                scrimOpacity: aHit.pressed ? Motion.statePressed : aCell.focused ? Motion.stateFocus
                                    : aCell.lit ? Motion.stateHover : 0
                            }

                            // rank medallion (#1 gets a cookie9 accent medallion, #2-3 get tertiary pill, rest pillBg)
                            ShapeBadge {
                                visible: aCell.index === 0
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                width: 38
                                height: 38
                                shapeRest: "cookie9"
                                shapeActive: "sunny"
                                calmRest: false
                                ownHover: false
                                active: aCell.lit
                                color: home.view.accent
                                StyledText {
                                    anchors.centerIn: parent
                                    role: "labelLarge"
                                    emphasized: true
                                    preset: "badge"
                                    active: aCell.lit
                                    color: home.view.textOnAccent
                                    text: "#1"
                                }
                            }
                            Rectangle {
                                visible: aCell.index > 0
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 28
                                width: Math.max(32, rankLbl.implicitWidth + 16)
                                radius: height / 2
                                color: aCell.index < 3 ? home.view.tertiary : home.view.pillBg
                                StyledText {
                                    id: rankLbl
                                    anchors.centerIn: parent
                                    role: "labelMedium"
                                    emphasized: true
                                    preset: "badge"
                                    active: aCell.lit
                                    color: aCell.index < 3 ? home.view.textOnTertiary : home.view.textOnPill
                                    text: "#" + (aCell.index + 1)
                                }
                            }
                        }

                        MouseArea {
                            id: aHit
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: home.pickArtist(aCell.modelData)
                        }

                        Column {
                            anchors.top: aPortrait.bottom
                            anchors.topMargin: 12
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 6
                            anchors.rightMargin: 6
                            spacing: 2
                            StyledText {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                role: "titleMedium"
                                emphasized: true
                                jp: true
                                elide: Text.ElideRight
                                color: aCell.lit ? home.view.accent : home.view.ink
                                text: aCell.modelData.name || ""
                            }
                            StyledText {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                role: "bodySmall"
                                jp: true
                                elide: Text.ElideRight
                                color: home.view.inkDim
                                text: aCell.firstGenre !== "" ? aCell.firstGenre : "Artist"
                            }
                        }
                    }
                }
            }

            // ================================================================ 3. On repeat (Top tracks)
            Column {
                id: repeatSection
                width: parent.width
                spacing: 12
                visible: home.topTracks.length > 0

                SectionHeader {
                    view: home.view
                    icon: "local_fire_department"
                    title: "On repeat"
                    badge: home.topTracks.length + " songs"
                    shown: home.shown
                    delay: 180
                }

                Column {
                    id: topTrackCol
                    width: parent.width
                    spacing: 3
                    Repeater {
                        id: topTrackRep
                        model: home.topTracks
                        delegate: SpotifyTrackRow {
                            id: trTop
                            required property var modelData
                            view: home.view
                            width: topTrackCol.width
                            count: home.topTracks.length
                            art: modelData.cover
                            title: modelData.name
                            subtitle: modelData.artist
                            duration: modelData.ms
                            trackUri: modelData.uri
                            focused: home.kbActive && home.fSec === "topTracks" && home.fIdx === index
                            rowColor: Qt.alpha(home.view.container, 0.72)
                            Appear { shown: home.shown; delay: 200 + Math.min(trTop.index, 9) * 22 }
                            onPlay: home.playTrackList(home.topTracks, index)
                            onMenu: (x, y) => home.view.plMenu.menuFor(trTop.modelData.uri, trTop.modelData.name, trTop, x, y, trTop.modelData)
                        }
                    }
                }
            }

            // ================================================================ 4. Recently played (first 10)
            Column {
                id: recentSection
                width: parent.width
                spacing: 12
                visible: home.recentTracks.length > 0

                SectionHeader {
                    view: home.view
                    icon: "history"
                    title: "Recently played"
                    badge: home.recentTracks.length + " songs"
                    shown: home.shown
                    delay: 240
                }

                Column {
                    id: recentTrackCol
                    width: parent.width
                    spacing: 3
                    Repeater {
                        id: recentTrackRep
                        model: home.recentTracks
                        delegate: SpotifyTrackRow {
                            id: trRec
                            required property var modelData
                            view: home.view
                            width: recentTrackCol.width
                            count: home.recentTracks.length
                            art: modelData.cover
                            title: modelData.name
                            subtitle: modelData.artist
                            duration: modelData.ms
                            trackUri: modelData.uri
                            focused: home.kbActive && home.fSec === "recent" && home.fIdx === index
                            rowColor: Qt.alpha(home.view.container, 0.72)
                            Appear { shown: home.shown; delay: 260 + Math.min(trRec.index, 9) * 22 }
                            onPlay: home.playTrackList(home.recentTracks, index)
                            onMenu: (x, y) => home.view.plMenu.menuFor(trRec.modelData.uri, trRec.modelData.name, trRec, x, y, trRec.modelData)
                        }
                    }
                }
            }
        }
    }

    // ---- shared expressive section header ----
    component SectionHeader: Row {
        id: sh
        required property var view
        required property string icon
        required property string title
        property string badge: ""
        property bool shown: true
        property int delay: 0

        spacing: 10
        Appear { shown: sh.shown; delay: sh.delay }

        ShapeBadge {
            anchors.verticalCenter: parent.verticalCenter
            width: 32
            height: 32
            shapeRest: "clover4"
            shapeActive: "clover4"
            calmRest: false
            ownHover: false
            color: sh.view.pillBg
            Icon {
                anchors.centerIn: parent
                name: sh.icon
                filled: true
                size: 18
                color: sh.view.textOnPill
            }
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            role: "titleLarge"
            emphasized: true
            preset: "editorial"
            color: sh.view.ink
            text: sh.title
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            visible: sh.badge !== ""
            height: 26
            width: shBadgeText.implicitWidth + 20
            radius: height / 2
            color: sh.view.pillBg
            StyledText {
                id: shBadgeText
                anchors.centerIn: parent
                role: "labelMedium"
                emphasized: true
                preset: "badge"
                color: sh.view.textOnPill
                text: sh.badge
            }
        }
    }
}
