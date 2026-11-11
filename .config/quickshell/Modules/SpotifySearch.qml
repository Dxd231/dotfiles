pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// The Search page of the own Spotify player: a pill field (type-ahead, 300 ms debounce), then a best-match card beside
// the tracks, a strip of albums and a strip of artists (Development Mode returns 10 of each at most). It lives inside
// Modules/SpotifyLibrary.qml (`lib`, searchMode), which owns the side sheet: an album or artist opens there, a track
// plays. Colours come from the view's cover palette.
//
// Keys (handleKey): typing goes to the field; Down leaves it for the results, Up comes back, arrows move, Enter plays
// or opens, Shift+Enter queues a track, `/` returns to the field, Esc goes field-ward, then closes the overlay.
Item {
    id: pane

    required property var lib
    property bool shown: false
    // only on the Search page (the library's own head and body fade out while this fades in)
    opacity: lib.searchMode ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { Fade {} }

    readonly property var view: lib.view
    readonly property var res: Spotify.searchResults
    readonly property bool hasResults: res.tracks.length + res.albums.length + res.artists.length > 0
    readonly property string query: field.text.trim()

    // the keyboard focus: "field" | "top" | "tracks" | "albums" | "artists"
    property string fSec: "field"
    property int fIdx: 0

    // ---- the best match: an artist named exactly like the query, else the first track, album or artist ----
    readonly property var best: {
        const r = res;
        const q = query.toLowerCase();
        const a = r.artists[0];
        if (a && a.name.toLowerCase() === q)
            return asArtist(a);
        if (r.tracks.length > 0) {
            const t = r.tracks[0];
            return { kind: "track", uri: t.uri, sid: t.id, name: t.name, sub: t.artist, cover: t.cover };
        }
        if (r.albums.length > 0)
            return asAlbum(r.albums[0]);
        if (a)
            return asArtist(a);
        return null;
    }
    function asArtist(a) {
        return { kind: "artist", uri: a.uri, sid: a.id, name: a.name, sub: "Artist", cover: a.cover, readable: true };
    }
    function asAlbum(a) {
        return { kind: "album", uri: a.uri, sid: a.id, name: a.name, sub: a.artist + (a.year ? " · " + a.year : ""),
            cover: a.cover, readable: true };
    }

    // ---- actions ----
    function playTrack(i) {
        Spotify.playUris(res.tracks.slice(i, i + 10).map(t => t.uri), 0);
    }
    function pickBest() {
        const b = best;
        if (!b)
            return;
        if (b.kind === "track")
            playTrack(0);
        else
            lib.openItem(b, null);
    }
    function pickAlbum(i) { lib.openItem(asAlbum(res.albums[i]), null); }
    function pickArtist(i) { lib.openItem(asArtist(res.artists[i]), null); }

    function focusField() {
        fSec = "field";
        fIdx = 0;
        lib.kbActive = false;
        field.forceActiveFocus();
    }
    function leaveField() {
        lib.view.takeKeys();
    }

    // ---- search as you type ----
    Timer {
        id: debounce
        interval: 300
        onTriggered: Spotify.search(pane.query)
    }
    onShownChanged: {
        if (shown) {
            focusField();
            Qt.callLater(pane.focusField);
        } else {
            debounce.stop();
        }
    }
    // the overlay closed: the field and its results go (the library lists linger in Spotify, these do not)
    Connections {
        target: Spotify
        function onOpenChanged() {
            if (!Spotify.open) {
                debounce.stop();
                Spotify.search("");
                field.text = "";
                pane.fSec = "field";
            }
        }
    }

    // ---- keys ----
    readonly property var order: {
        const o = [];
        if (best)
            o.push("top");
        if (res.tracks.length > 0)
            o.push("tracks");
        if (res.albums.length > 0)
            o.push("albums");
        if (res.artists.length > 0)
            o.push("artists");
        return o;
    }
    function countOf(sec) {
        return sec === "tracks" ? res.tracks.length : sec === "albums" ? res.albums.length
            : sec === "artists" ? res.artists.length : 1;
    }
    function moveTo(sec, idx) {
        fSec = sec;
        fIdx = Math.max(0, Math.min(countOf(sec) - 1, idx));
        lib.kbActive = true;
        reveal();
    }
    // one step down (+1) or up (-1) through the stack: field, best match, tracks, albums, artists
    function vertical(d) {
        if (fSec === "field") {
            if (d > 0 && order.length > 0) {
                leaveField();
                moveTo(order[0], 0);
            }
            return;
        }
        if (fSec === "tracks" && fIdx + d >= 0 && fIdx + d < res.tracks.length) {
            moveTo("tracks", fIdx + d);
            return;
        }
        const at = order.indexOf(fSec) + d;
        if (at < 0) {
            focusField();
            flick.scrollTo(0);
        } else if (at < order.length) {
            const sec = order[at];
            moveTo(sec, sec === "tracks" ? (d > 0 ? 0 : res.tracks.length - 1) : Math.min(fIdx, countOf(sec) - 1));
        }
    }
    function handleKey(ev) {
        const k = ev.key;
        const enter = k === Qt.Key_Return || k === Qt.Key_Enter;
        const shift = ev.modifiers & Qt.ShiftModifier;
        if (fSec === "field") {
            if (k === Qt.Key_Down) {
                vertical(1);
                return true;
            }
            if (k === Qt.Key_Escape && field.text !== "") {
                field.text = "";
                debounce.stop();
                Spotify.search("");
                return true;
            }
            return false;
        }
        if (k === Qt.Key_Slash) {
            focusField();
            return true;
        }
        if (k === Qt.Key_Escape) {
            focusField();
            return true;
        }
        if (k === Qt.Key_Up || k === Qt.Key_Down) {
            vertical(k === Qt.Key_Up ? -1 : 1);
            return true;
        }
        if ((k === Qt.Key_Left || k === Qt.Key_Right) && (fSec === "albums" || fSec === "artists")) {
            moveTo(fSec, fIdx + (k === Qt.Key_Left ? -1 : 1));
            return true;
        }
        if (k === Qt.Key_A && fSec === "tracks" && res.tracks[fIdx]) {
            lib.pickFor(res.tracks[fIdx].uri, res.tracks[fIdx].name, trackRepeater.itemAt(fIdx));
            return true;
        }
        if (enter) {
            if (fSec === "top")
                pickBest();
            else if (fSec === "tracks" && shift)
                lib.queue(res.tracks[fIdx].uri, res.tracks[fIdx].name);
            else if (fSec === "tracks")
                playTrack(fIdx);
            else if (fSec === "albums")
                pickAlbum(fIdx);
            else
                pickArtist(fIdx);
            return true;
        }
        return false;
    }

    // keep the focused part in view: the page scrolls down to it, a strip scrolls sideways
    function reveal() {
        Qt.callLater(() => {
            let item = null;
            if (fSec === "top")
                item = topCard;
            else if (fSec === "tracks")
                item = trackRepeater.itemAt(fIdx);
            else if (fSec === "albums") {
                albumStrip.reveal(fIdx);
                item = albumStrip;
            } else if (fSec === "artists") {
                artistStrip.reveal(fIdx);
                item = artistStrip;
            }
            if (item)
                flick.show(item);
        });
    }

    // ================================================================ the field
    Item {
        id: head
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 48

        TextField {
            id: field
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(560, parent.width)
            compact: true
            label: "Search songs, albums, artists"
            leadingIcon: "search"
            key: "/"
            color: Qt.alpha(pane.view.ink, 0.1)
            inkColor: pane.view.ink
            inkDimColor: pane.view.inkDim
            accentColor: pane.view.accent
            textOnAccentColor: pane.view.textOnAccent
            Appear { shown: pane.shown; delay: 60 }
            onEdited: {
                pane.fSec = "field";
                lib.kbActive = false;
                debounce.restart();
            }
            onAccepted: {
                debounce.stop();
                Spotify.search(pane.query);
                if (pane.hasResults)
                    pane.vertical(1);
            }
            onCleared: {
                debounce.stop();
                Spotify.search("");
            }
            onFocusedChanged: if (focused) pane.fSec = "field"
        }

        Row {
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            opacity: pane.hasResults && !Spotify.searching ? 1 : 0
            Behavior on opacity { Fade {} }
            SwapText {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                color: pane.view.inkDim
                value: pane.res.tracks.length + " songs · " + pane.res.albums.length + " albums · " + pane.res.artists.length + " artists"
            }
        }
    }

    // ================================================================ body
    Item {
        id: body
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: head.bottom
        anchors.topMargin: 16
        anchors.bottom: parent.bottom

        LoadingIndicator {
            anchors.centerIn: parent
            width: 64
            height: 64
            visible: Spotify.signedIn && Spotify.searching && !pane.hasResults
            running: visible
            color: pane.view.accent
        }
        // nothing typed yet, or nothing found
        Column {
            anchors.centerIn: parent
            spacing: 12
            opacity: !Spotify.searching && !pane.hasResults ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: pane.query === "" ? "search" : "search_off"
                size: 48
                color: pane.view.inkDim
            }
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "bodyLarge"
                color: pane.view.inkDim
                text: !Spotify.signedIn ? "Sign in above to search"
                    : Spotify.error !== "" ? Spotify.error
                    : pane.query === "" ? "Find something to play" : "Nothing found for “" + pane.query + "”"
            }
        }

        Flickable {
            id: flick
            anchors.fill: parent
            anchors.leftMargin: -12
            anchors.rightMargin: -12
            contentWidth: width
            contentHeight: col.implicitHeight + 24
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            opacity: pane.hasResults ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }

            function scrollTo(y) {
                const to = Math.max(0, Math.min(y, contentHeight - height));
                if (Math.abs(to - contentY) < 0.5)
                    return;
                scroll.stop();
                scroll.from = contentY;
                scroll.to = to;
                scroll.start();
            }
            // bring an item inside col fully into view
            function show(item) {
                const top = item.mapToItem(col, 0, 0).y - 12;
                const bottom = top + item.height + 24;
                if (top < contentY)
                    scrollTo(top);
                else if (bottom > contentY + height)
                    scrollTo(bottom - height);
            }
            NumberAnimation {
                id: scroll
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
                spacing: 28

                // ---- best match beside the tracks ----
                Row {
                    id: topRow
                    width: parent.width
                    spacing: 24

                    Column {
                        width: 300
                        spacing: 10
                        visible: pane.best !== null
                        StyledText {
                            role: "titleLarge"
                            emphasized: true
                            color: pane.view.ink
                            text: "Best match"
                        }
                        Clickable {
                            id: topCard
                            readonly property var b: pane.best
                            readonly property bool focused: pane.lib.kbActive && pane.fSec === "top"
                            width: parent.width
                            height: 300
                            restRadius: Motion.shapeExtraLarge
                            color: Qt.alpha(pane.view.container, 0.85)
                            contentColor: pane.view.textOnContainer
                            highlighted: focused
                            onClicked: pane.pickBest()
                            Appear { shown: pane.shown && pane.best !== null; delay: 80 }

                            ShapeMask {
                                id: topArt
                                x: 24
                                y: 24
                                width: 132
                                height: 132
                                source: topCard.b ? topCard.b.cover : ""
                                sourceWidth: 264
                                placeholder: Qt.alpha(pane.view.ink, 0.1)
                                shape: topCard.b && topCard.b.kind === "artist" ? "circle" : "squircle"
                                scale: topCard.hovered || topCard.focused ? 1.04 : 1
                                Behavior on scale { Spring { speed: "fast" } }
                            }
                            Column {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.margins: 24
                                spacing: 2
                                StyledText {
                                    role: "labelLarge"
                                    color: Qt.alpha(pane.view.textOnContainer, 0.7)
                                    text: topCard.b ? (topCard.b.kind === "track" ? "Song" : topCard.b.kind === "album" ? "Album" : "Artist") : ""
                                }
                                SwapText {
                                    width: parent.width
                                    role: "headlineSmall"
                                    emphasized: true
                                    jp: true
                                    elide: Text.ElideRight
                                    color: pane.view.textOnContainer
                                    value: topCard.b ? topCard.b.name : ""
                                }
                                StyledText {
                                    width: parent.width
                                    role: "bodyMedium"
                                    jp: true
                                    elide: Text.ElideRight
                                    color: Qt.alpha(pane.view.textOnContainer, 0.7)
                                    text: topCard.b ? topCard.b.sub : ""
                                }
                            }
                            IconButton {
                                anchors.right: parent.right
                                anchors.top: topArt.bottom
                                anchors.rightMargin: 24
                                size: "m"
                                icon: topCard.b && topCard.b.kind === "track" ? "play_arrow" : "arrow_forward"
                                color: pane.view.accent
                                contentColor: pane.view.textOnAccent
                                onClicked: pane.pickBest()
                            }
                        }
                    }

                    Column {
                        width: parent.width - (pane.best ? 324 : 0)
                        spacing: 10
                        visible: pane.res.tracks.length > 0
                        StyledText {
                            role: "titleLarge"
                            emphasized: true
                            color: pane.view.ink
                            text: "Songs"
                        }
                        Column {
                            id: trackCol
                            width: parent.width
                            spacing: 2
                            Repeater {
                                id: trackRepeater
                                model: pane.res.tracks
                                delegate: SpotifyTrackRow {
                                    id: trow
                                    required property var modelData
                                    view: pane.view
                                    width: trackCol.width
                                    count: pane.res.tracks.length
                                    art: modelData.cover
                                    title: modelData.name
                                    subtitle: modelData.artist
                                    duration: modelData.ms
                                    trackUri: modelData.uri
                                    focused: pane.lib.kbActive && pane.fSec === "tracks" && pane.fIdx === index
                                    rowColor: Qt.alpha(pane.view.container, 0.7)
                                    Appear { shown: pane.shown; delay: Math.min(trow.index, 10) * 22 }
                                    onPlay: pane.playTrack(index)
                                    onMenu: (x, y) => pane.view.plMenu.menuFor(trow.modelData.uri, trow.modelData.name, trow, x, y)
                                }
                            }
                        }
                    }
                }

                // ---- albums ----
                Column {
                    width: parent.width
                    spacing: 10
                    visible: pane.res.albums.length > 0
                    StyledText {
                        role: "titleLarge"
                        emphasized: true
                        color: pane.view.ink
                        text: "Albums"
                    }
                    Strip {
                        id: albumStrip
                        host: pane
                        sec: "albums"
                        items: pane.res.albums
                        circle: false
                        onPicked: i => pane.pickAlbum(i)
                    }
                }

                // ---- artists ----
                Column {
                    width: parent.width
                    spacing: 10
                    visible: pane.res.artists.length > 0
                    StyledText {
                        role: "titleLarge"
                        emphasized: true
                        color: pane.view.ink
                        text: "Artists"
                    }
                    Strip {
                        id: artistStrip
                        host: pane
                        sec: "artists"
                        items: pane.res.artists
                        circle: true
                        onPicked: i => pane.pickArtist(i)
                    }
                }
            }
        }
    }

    // ================================================================ a sideways strip of covers
    component Strip: ListView {
        id: strip
        required property var host
        required property string sec
        required property var items
        required property bool circle
        signal picked(int index)

        width: parent.width
        height: 230
        orientation: ListView.Horizontal
        clip: true
        spacing: 8
        boundsBehavior: Flickable.StopAtBounds
        model: strip.items

        function reveal(i) {
            const left = i * (cellW + spacing);
            let to = contentX;
            if (left < contentX)
                to = left;
            else if (left + cellW > contentX + width)
                to = left + cellW - width;
            to = Math.max(0, Math.min(to, contentWidth - width));
            if (Math.abs(to - contentX) < 0.5)
                return;
            sideScroll.stop();
            sideScroll.from = contentX;
            sideScroll.to = to;
            sideScroll.start();
        }
        readonly property real cellW: 176
        NumberAnimation {
            id: sideScroll
            target: strip
            property: "contentX"
            duration: Motion.medium2
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.emphasizedDecelerate
        }

        delegate: Item {
            id: cell
            required property var modelData
            required property int index
            width: strip.cellW
            height: strip.height
            readonly property bool focused: strip.host.lib.kbActive && strip.host.fSec === strip.sec && strip.host.fIdx === index
            readonly property bool lit: hit.containsMouse || focused
            Appear { shown: strip.host.shown; delay: Math.min(cell.index, 8) * 24 }

            Item {
                id: art
                width: 152
                height: 152
                x: 4
                y: 4
                scale: hit.pressed ? 0.96 : cell.lit ? 1.04 : 1
                Behavior on scale { Spring { speed: "fast" } }
                ShapeMask {
                    anchors.fill: parent
                    source: cell.modelData.cover
                    sourceWidth: 304
                    placeholder: strip.host.view.container
                    shape: strip.circle ? "circle" : "squircle"
                }
                MorphShape {
                    anchors.fill: parent
                    shape: strip.circle ? "circle" : "squircle"
                    fromShape: shape
                    color: strip.host.view.ink
                    opacity: hit.pressed ? Motion.statePressed : cell.focused ? Motion.stateFocus
                        : cell.lit ? Motion.stateHover : 0
                    visible: opacity > 0.001
                    Behavior on opacity { Fade {} }
                }
            }
            MouseArea {
                id: hit
                anchors.fill: art
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: strip.picked(cell.index)
            }
            Column {
                anchors.top: art.bottom
                anchors.topMargin: 8
                anchors.left: art.left
                width: art.width
                StyledText {
                    width: parent.width
                    horizontalAlignment: strip.circle ? Text.AlignHCenter : Text.AlignLeft
                    role: "titleMedium"
                    emphasized: true
                    jp: true
                    elide: Text.ElideRight
                    color: strip.host.view.ink
                    text: cell.modelData.name
                }
                StyledText {
                    width: parent.width
                    horizontalAlignment: strip.circle ? Text.AlignHCenter : Text.AlignLeft
                    role: "bodyMedium"
                    jp: true
                    elide: Text.ElideRight
                    color: strip.host.view.inkDim
                    text: strip.circle ? "Artist" : cell.modelData.artist + (cell.modelData.year ? " · " + cell.modelData.year : "")
                }
            }
        }
    }
}
