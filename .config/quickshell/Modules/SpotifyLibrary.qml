pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// The Library page of the own Spotify player (Modules/SpotifyView.qml): section pills (Playlists, Albums, Liked,
// Recent), playlists and albums as a grid of squircle covers (the playing one
// turns the now-playing cookie; hover only lifts and tints),
// Liked and Recent as track rows, and a side sheet with an album's or playlist's tracks. Colours come from the
// view (the cover palette). The lists live in a ListModel filled from Services/Spotify only while the page is
// showing, so paging appends instead of rebuilding, and nothing is held while the overlay is closed.
//
// The same page also carries Search (searchMode): the sheet then opens an album, an artist's albums or a playlist from
// the results too.
//
// Keys (handleKey, called by the view): Tab / Shift+Tab or 1-4 switch section, arrows move, Enter opens or plays,
// Shift+Enter queues a track, A adds the focused track (or, in an album's sheet with nothing focused, the album) to a
// playlist, PageUp / PageDown page the sheet, Esc closes the sheet. An opened sheet starts at the track playing. Right-click a track for its menu (queue / playlist); the wheel over the pills
// switches section.
Item {
    id: lib

    required property var view
    // the page is up and the overlay open
    property bool shown: false
    // this page is Search (Modules/SpotifySearch.qml fills it) rather than the library lists; the side sheet is shared
    property bool searchMode: false
    // a function, not a binding: the change handlers below run before a derived property would be re-evaluated
    function listing() { return shown && !searchMode; }

    readonly property var sections: [
        { key: "playlists", label: "Playlists", icon: "queue_music", empty: "No playlists yet" },
        { key: "albums", label: "Albums", icon: "album", empty: "No saved albums" },
        { key: "liked", label: "Liked", icon: "favorite", empty: "No liked songs" },
        { key: "recent", label: "Recent", icon: "history", empty: "Nothing played lately" }
    ]
    property int sectionIndex: 0
    readonly property string section: sections[sectionIndex].key
    readonly property bool gridMode: section === "playlists" || section === "albums"
    readonly property bool loading: !!Spotify.busy[section] && listModel.count === 0

    // the keyboard has moved the focus: show it (the pointer hides it again)
    property bool kbActive: false

    // the album / playlist in the side sheet; kept while the sheet slides out
    property bool sheetOpen: false
    property var sheetItem: ({ uri: "", sid: "", name: "", sub: "", cover: "", kind: "", readable: true, })
    // an artist's album opened from the artist's sheet: the way back
    property var sheetBack: null
    readonly property bool sheetArtist: sheetItem.kind === "artist"
    readonly property var sheetTracks: sheetOpen && Spotify.detail.uri === sheetItem.uri ? Spotify.detail.items : []
    // one row per sheet track, read by index: a next page or a refresh adds or drops rows at the end, and the
    // list keeps its scroll and focus (a new array as the model would rebuild every row)
    ListModel { id: sheetRows }
    onSheetTracksChanged: {
        const n = sheetTracks.length;
        if (sheetRows.count > n)
            sheetRows.remove(n, sheetRows.count - n);
        const add = [];
        for (let i = sheetRows.count; i < n; i++)
            add.push({ k: 0 });
        if (add.length > 0)
            sheetRows.append(add);
        if (_focusPlaying)
            Qt.callLater(focusPlaying);
    }
    // a sheet just opened: once its tracks are in, the one playing is focused and scrolled to the middle;
    // played from this playlist and not on the first page, the pages are fetched on until it is. The list stays
    // hidden behind the loading indicator meanwhile, so it doesn't show the top and then jump
    property bool _focusPlaying: false
    property int _focusFrom: -1
    readonly property bool sheetWaiting: sheetOpen && (Spotify.detail.loading || _focusPlaying)
    function focusPlaying() {
        const d = Spotify.detail;
        if (!_focusPlaying || !sheetOpen || d.uri !== sheetItem.uri || d.loading || d.busy)
            return;
        const i = sheetTracks.findIndex(t => t.uri === Soloist.trackUri);
        if (i >= 0 && i < sheetList.count) {
            _focusPlaying = false;
            sheetScroll.stop();
            sheetList.positionViewAtIndex(i, ListView.Center);
            sheetList.currentIndex = i;
        } else if (i < 0 && Soloist.contextUri === sheetItem.uri && d.kind === "playlist" && d.next > 0 && d.next < d.total
                && d.next !== _focusFrom) {
            // a page that failed leaves `next` where it was: give up rather than ask again and again
            _focusFrom = d.next;
            Spotify.loadDetailMore();
        } else {
            _focusPlaying = false;
        }
    }
    // PageUp / PageDown: a page of the sheet (less a row, to keep your place); the focus moves along with it
    function pageSheet(dir) {
        const v = sheetList;
        const rowH = (v.currentItem ? v.currentItem.height : 56) + v.spacing;
        const rows = Math.max(1, Math.floor(v.height / rowH) - 1);
        if (kbActive) {
            v.currentIndex = Math.max(0, Math.min(v.count - 1, v.currentIndex + dir * rows));
            return;
        }
        const to = Math.max(v.originY, Math.min(v.contentY + dir * rows * rowH, v.originY + v.contentHeight - v.height));
        if (Math.abs(to - v.contentY) < 0.5)
            return;
        sheetScroll.stop();
        sheetScroll.from = v.contentY;
        sheetScroll.to = to;
        sheetScroll.start();
    }

    // every cover wears the same calm shape; a cover only changes shape to say something (M3: "shapes without clear
    // meaning behind why they're different add more visual clutter than delight"): only the one that is playing
    // changes, to the now-playing cover's cookie. Hover/focus stay quiet as M3 has them: a small lift and a state layer
    readonly property string coverShape: "squircle"
    readonly property string playingShape: "cookie9"   // the now-playing cover's shape (SpotifyView.coverShape)

    function setSection(i) {
        sectionIndex = (i + sections.length) % sections.length;
    }

    // the pointer really moved (not content scrolling under it): the keyboard focus hides
    HoverHandler {
        property point last: Qt.point(-1, -1)
        onPointChanged: {
            const p = point.position;
            if (Math.abs(p.x - last.x) + Math.abs(p.y - last.y) > 2)
                lib.kbActive = false;
            last = p;
        }
    }

    // ---- data: Spotify's arrays -> one ListModel ----
    ListModel { id: listModel }
    property string _synced: ""
    function _row(o) {
        return _rowOf(section, o);
    }
    function _rowOf(sec, o) {
        if (sec === "playlists")
            return { uri: o.uri, sid: o.id, name: o.name, cover: o.cover || "", readable: o.readable, ms: 0, kind: "playlist",
                sub: (o.owner ? o.owner + " · " : "") + o.total + (o.total === 1 ? " song" : " songs") };
        if (sec === "albums")
            return { uri: o.uri, sid: o.id, name: o.name, cover: o.cover || "", readable: true, ms: 0, kind: "album",
                sub: o.artist + (o.year ? " · " + o.year : "") };
        return { uri: o.uri, sid: o.id, name: o.name, cover: o.cover || "", readable: true, ms: o.ms, kind: "track", sub: o.artist };
    }
    function sync() {
        const src = listing() ? Spotify[section] : [];
        // the same list again (a next page, a refresh): rows change in place, so nothing replays its entrance
        if (_synced !== "" && _synced === section) {
            const n = Math.min(listModel.count, src.length);
            for (let i = 0; i < n; i++) {
                const r = _row(src[i]), o = listModel.get(i);
                if (o.uri !== r.uri || o.name !== r.name || o.sub !== r.sub || o.cover !== r.cover || o.readable !== r.readable)
                    listModel.set(i, r);
            }
            if (listModel.count > src.length)
                listModel.remove(src.length, listModel.count - src.length);
            for (let i = listModel.count; i < src.length; i++)
                listModel.append(_row(src[i]));
            return;
        }
        listModel.clear();
        for (const o of src)
            listModel.append(_row(o));
        _synced = listing() ? section : "";
    }
    function ensureLoaded() {
        if (!listing() || !Spotify.signedIn)
            return;
        // recently played changes all the time: fetch it every visit
        if (section === "recent" || Spotify[section].length === 0)
            Spotify.load(section);
        else if (section === "playlists")
            Spotify.refreshPlaylists(10000);
    }
    onShownChanged: {
        if (!shown) {
            sheetOpen = false;
            kbActive = false;
        }
        sync();
        ensureLoaded();
    }
    onSearchModeChanged: {
        sheetOpen = false;
        kbActive = false;
        sync();
        ensureLoaded();
    }
    onSectionChanged: {
        sheetOpen = false;
        sync();
        ensureLoaded();
    }
    Connections {
        target: Spotify
        function onPlaylistsChanged() {
            if (lib.section === "playlists")
                lib.sync();
            // the open playlist's header follows its new count and cover
            if (lib.sheetItem.kind === "playlist") {
                const p = Spotify.playlists.find(q => q.uri === lib.sheetItem.uri);
                if (p) {
                    const r = lib._rowOf("playlists", p);
                    if (r.sub !== lib.sheetItem.sub || r.cover !== lib.sheetItem.cover)
                        lib.sheetItem = Object.assign({}, lib.sheetItem, { sub: r.sub, cover: r.cover });
                }
            }
        }
        function onAlbumsChanged() { if (lib.section === "albums") lib.sync(); }
        function onLikedChanged() { if (lib.section === "liked") lib.sync(); }
        function onRecentChanged() { if (lib.section === "recent") lib.sync(); }
        function onSignedInChanged() { lib.ensureLoaded(); }
        // a page that came back empty or failed changes no rows: the wait for the playing track ends here too
        function onDetailChanged() { if (lib._focusPlaying) Qt.callLater(lib.focusPlaying); }
    }

    // ---- actions ----
    function openSheet(i) {
        openItem(listModel.get(i), null);
    }
    // an album, playlist or artist ({uri, sid, name, sub, cover, kind, readable}); `back` is where the way back leads
    function openItem(o, back) {
        sheetItem = { uri: o.uri, sid: o.sid, name: o.name, sub: o.sub, cover: o.cover, kind: o.kind, readable: o.readable };
        sheetBack = back;
        if (o.readable)
            Spotify.openDetail(o.kind, o.sid, o.uri);
        sheetList.currentIndex = 0;
        _focusPlaying = o.readable && o.kind !== "artist" && Soloist.trackUri !== "";
        _focusFrom = -1;
        sheetOpen = true;
    }
    // a row of the sheet: a track plays, an artist's album opens (with the artist to go back to)
    function sheetPick(i) {
        const a = sheetTracks[i];
        if (!a)
            return;
        if (sheetArtist)
            openItem({ uri: a.uri, sid: a.id, name: a.name, sub: a.artist + (a.year ? " · " + a.year : ""), cover: a.cover,
                kind: "album", readable: true }, sheetItem);
        else
            playSheet(i);
    }
    function closeSheet() {
        if (sheetBack)
            openItem(sheetBack, null);
        else
            sheetOpen = false;
    }
    // a Liked / Recent row: play from it on, as a plain list of uris (no context for these)
    function playRow(i) {
        const src = Spotify[section];
        Spotify.playUris(src.slice(i, i + 100).map(t => t.uri), 0);
    }
    // start at the track's uri, not a position: Spotify counts positions without the greyed-out tracks the list hides
    function playSheet(i) {
        const t = sheetTracks[i];
        Spotify.playContext(sheetItem.uri, t ? t.uri : i, sheetTracks.slice(i, i + 100).map(x => x.uri));
    }
    function shuffleSheet() {
        view.player.shuffle = true;
        Spotify.playContext(sheetItem.uri);
    }
    function queue(uri, name) {
        view.plMenu.queue(uri, name);
    }
    // the playlist picker for one track, by the row it came from
    function pickFor(uri, name, row) {
        view.plMenu.pickFor([uri], name, row, row ? row.width - 340 : undefined, row ? row.height + 4 : undefined);
    }
    function pickAlbum(from) {
        view.plMenu.pickFor(sheetTracks.map(t => t.uri), sheetItem.name, from, 0, from ? from.height + 8 : undefined);
    }

    // ---- keys ----
    function handleKey(ev) {
        const k = ev.key;
        const enter = k === Qt.Key_Return || k === Qt.Key_Enter;
        const shift = ev.modifiers & Qt.ShiftModifier;
        if (sheetOpen) {
            if (k === Qt.Key_Escape) {
                closeSheet();
                return true;
            }
            if (k === Qt.Key_Up || k === Qt.Key_Down) {
                if (kbActive && sheetList.count > 0)
                    sheetList.currentIndex = Math.max(0, Math.min(sheetList.count - 1, sheetList.currentIndex + (k === Qt.Key_Up ? -1 : 1)));
                kbActive = true;
                return true;
            }
            if (k === Qt.Key_PageUp || k === Qt.Key_PageDown) {
                if (sheetList.count > 0)
                    pageSheet(k === Qt.Key_PageUp ? -1 : 1);
                return true;
            }
            if (k === Qt.Key_A && !sheetArtist) {
                const t = lib.sheetTracks[sheetList.currentIndex];
                if (kbActive && t)
                    pickFor(t.uri, t.name, sheetList.currentItem);
                else if (sheetItem.kind === "album" && sheetTracks.length > 0)
                    pickAlbum(albumAdd);
                else
                    return false;
                return true;
            }
            if (enter) {
                const t = lib.sheetTracks[sheetList.currentIndex];
                if (!kbActive || !t)
                    Spotify.playContext(sheetItem.uri);
                else if (sheetArtist)
                    sheetPick(sheetList.currentIndex);
                else if (shift)
                    queue(t.uri, t.name);
                else
                    playSheet(sheetList.currentIndex);
                return true;
            }
            return false;
        }
        if (searchMode)
            return search.handleKey(ev);
        if (k === Qt.Key_Tab || k === Qt.Key_Backtab) {
            setSection(sectionIndex + (k === Qt.Key_Backtab ? -1 : 1));
            return true;
        }
        if (k >= Qt.Key_1 && k <= Qt.Key_4 && !(ev.modifiers & Qt.ControlModifier)) {
            setSection(k - Qt.Key_1);
            return true;
        }
        const v = gridMode ? grid : rows;
        if (v.count === 0)
            return false;
        let step = 0;
        if (k === Qt.Key_Up)
            step = gridMode ? -grid.cols : -1;
        else if (k === Qt.Key_Down)
            step = gridMode ? grid.cols : 1;
        else if (gridMode && k === Qt.Key_Left)
            step = -1;
        else if (gridMode && k === Qt.Key_Right)
            step = 1;
        if (step !== 0) {
            // the first press only shows where the focus is
            if (kbActive)
                v.currentIndex = Math.max(0, Math.min(v.count - 1, v.currentIndex + step));
            kbActive = true;
            if (gridMode)
                grid.reveal();
            return true;
        }
        if (k === Qt.Key_A && kbActive && !gridMode) {
            const r = listModel.get(rows.currentIndex);
            pickFor(r.uri, r.name, rows.currentItem);
            return true;
        }
        if (enter && kbActive) {
            if (gridMode)
                openSheet(grid.currentIndex);
            else if (shift)
                queue(listModel.get(rows.currentIndex).uri, listModel.get(rows.currentIndex).name);
            else
                playRow(rows.currentIndex);
            return true;
        }
        return false;
    }

    // ================================================================ section pills
    Item {
        id: head
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 48
        opacity: lib.searchMode ? 0 : 1
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }

        Row {
            id: pills
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Appear { shown: lib.shown; delay: 60 }
            Repeater {
                model: lib.sections
                ConnectedButton {
                    id: pill
                    required property var modelData
                    required property int index
                    implicitHeight: 40
                    position: index === 0 ? "first" : index === lib.sections.length - 1 ? "last" : "middle"
                    selected: lib.sectionIndex === index
                    showCheck: false
                    iconFilled: selected
                    icon: modelData.icon
                    text: modelData.label
                    key: String(index + 1)
                    color: selected ? lib.view.accent : Qt.alpha(lib.view.container, 0.85)
                    contentColor: selected ? lib.view.textOnAccent : lib.view.textOnContainer
                    wheelEnabled: true
                    onScrolled: w => {
                        const d = w.angleDelta.y !== 0 ? w.angleDelta.y : -w.angleDelta.x;
                        if (Math.abs(d) >= 60)
                            lib.setSection(lib.sectionIndex + (d < 0 ? 1 : -1));
                    }
                    onClicked: lib.sectionIndex = index
                }
            }
        }

        // how many there are in all
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            opacity: Spotify.signedIn && (Spotify.totals[lib.section] || 0) > 0 ? 1 : 0
            Behavior on opacity { Fade {} }
            RollingDigits {
                anchors.verticalCenter: parent.verticalCenter
                role: "titleMedium"
                color: lib.view.ink
                text: String(Spotify.totals[lib.section] || 0)
            }
            SwapText {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                color: lib.view.inkDim
                value: lib.sections[lib.sectionIndex].label.toLowerCase()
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
        opacity: lib.searchMode ? 0 : 1
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }

        // not signed in to the Web API
        Column {
            anchors.centerIn: parent
            spacing: 16
            visible: !Spotify.signedIn
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "bodyLarge"
                color: lib.view.inkDim
                // the sign-in button is the banner at the top of the overlay
                text: Spotify.authState === "waiting" ? "Finish signing in in the browser…" : "Sign in above to see your library"
            }
        }

        LoadingIndicator {
            anchors.centerIn: parent
            width: 64
            height: 64
            visible: Spotify.signedIn && lib.loading
            running: visible
            color: lib.view.accent
        }
        StyledText {
            anchors.centerIn: parent
            visible: Spotify.signedIn && !Spotify.busy[lib.section] && listModel.count === 0
            role: "bodyLarge"
            color: lib.view.inkDim
            text: Spotify.error !== "" ? Spotify.error : lib.sections[lib.sectionIndex].empty
        }

        // ---- playlists and albums: shaped covers ----
        GridView {
            id: grid
            anchors.fill: parent
            anchors.leftMargin: -12
            anchors.rightMargin: -12
            visible: lib.gridMode
            model: lib.gridMode ? listModel : null
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            highlightFollowsCurrentItem: false
            readonly property int cols: Math.max(3, Math.floor(width / 220))
            cellWidth: Math.floor(width / cols)
            cellHeight: cellWidth + 60
            onAtYEndChanged: if (atYEnd && count > 0) Spotify.loadMore(lib.section)

            // keep the focused cover in view
            function reveal() {
                const top = Math.floor(currentIndex / cols) * cellHeight;
                let to = contentY;
                if (top < contentY)
                    to = top;
                else if (top + cellHeight > contentY + height)
                    to = top + cellHeight - height;
                to = Math.max(originY, Math.min(to, originY + contentHeight - height));
                if (Math.abs(to - contentY) < 0.5)
                    return;
                gridScroll.stop();
                gridScroll.from = contentY;
                gridScroll.to = to;
                gridScroll.start();
            }
            NumberAnimation {
                id: gridScroll
                target: grid
                property: "contentY"
                duration: Motion.medium2
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Motion.emphasizedDecelerate
            }

            delegate: Item {
                id: cell
                required property int index
                required property string uri
                required property string sid
                required property string name
                required property string sub
                required property string cover
                width: grid.cellWidth
                height: grid.cellHeight
                readonly property bool focused: lib.kbActive && grid.currentIndex === index && !lib.sheetOpen
                readonly property bool lit: hit.containsMouse || focused || playHere.hovered
                readonly property bool here: Soloist.contextUri !== "" && Soloist.contextUri === uri

                Item {
                    id: card
                    anchors.fill: parent
                    anchors.margins: 12
                    Appear { shown: lib.shown; delay: Math.min(cell.index, 16) * 20 }

                    Item {
                        id: coverBox
                        width: parent.width
                        height: width
                        scale: hit.pressed ? 0.96 : cell.lit ? 1.03 : 1
                        Behavior on scale { Spring { speed: "fast" } }

                        // no picture: the shape in the container tone with an icon
                        MorphShape {
                            anchors.fill: parent
                            visible: cell.cover === ""
                            // MorphShape does not tween a changed name: this one keeps the rest shape, the scale gives the hover
                            shape: lib.coverShape
                            color: lib.view.container
                            Icon {
                                anchors.centerIn: parent
                                name: lib.section === "albums" ? "album" : "queue_music"
                                size: parent.width * 0.3
                                color: lib.view.textOnContainer
                            }
                        }
                        ShapeMask {
                            anchors.fill: parent
                            visible: cell.cover !== ""
                            source: cell.cover
                            sourceWidth: 320
                            placeholder: lib.view.container
                            shape: cell.here ? lib.playingShape : lib.coverShape
                        }
                        // the state layer, in the cover's own shape: ink at 8 % hovered, 10 % focused or pressed
                        MorphShape {
                            anchors.fill: parent
                            shape: cell.here ? lib.playingShape : lib.coverShape
                            fromShape: shape
                            color: lib.view.ink
                            opacity: hit.pressed ? Motion.statePressed : cell.focused ? Motion.stateFocus
                                : cell.lit ? Motion.stateHover : 0
                            visible: opacity > 0.001
                            Behavior on opacity { Fade {} }
                        }
                    }

                    MouseArea {
                        id: hit
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            grid.currentIndex = cell.index;
                            lib.openSheet(cell.index);
                        }
                    }

                    // play it without opening it; also marks the one that is playing
                    IconButton {
                        id: playHere
                        x: coverBox.width - width - 4
                        y: coverBox.height - height - 4
                        size: "s"
                        icon: cell.here && lib.view.playing ? "graphic_eq" : "play_arrow"
                        color: lib.view.accent
                        contentColor: lib.view.textOnAccent
                        readonly property bool showing: cell.lit || cell.here
                        opacity: showing ? 1 : 0
                        scale: showing ? 1 : 0.5
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                        Behavior on scale { Spring { speed: "fast" } }
                        onClicked: {
                            if (cell.here)
                                lib.view.player.togglePlaying();
                            else
                                Spotify.playContext(cell.uri);
                        }
                    }

                    Column {
                        anchors.top: coverBox.bottom
                        anchors.topMargin: 10
                        width: parent.width
                        StyledText {
                            width: parent.width
                            role: "titleMedium"
                            emphasized: true
                            jp: true
                            elide: Text.ElideRight
                            color: cell.here ? lib.view.accent : lib.view.ink
                            text: cell.name
                        }
                        StyledText {
                            width: parent.width
                            role: "bodyMedium"
                            jp: true
                            elide: Text.ElideRight
                            color: lib.view.inkDim
                            text: cell.sub
                        }
                    }
                }
            }
        }

        // ---- liked and recent: track rows ----
        ListView {
            id: rows
            anchors.fill: parent
            visible: !lib.gridMode
            model: lib.gridMode ? null : listModel
            clip: true
            spacing: 2
            boundsBehavior: Flickable.StopAtBounds
            highlightFollowsCurrentItem: false
            onAtYEndChanged: if (atYEnd && count > 0) Spotify.loadMore(lib.section)
            ScrollIntoView { view: rows }

            delegate: SpotifyTrackRow {
                id: trow
                view: lib.view
                required property string uri
                required property string name
                required property string sub
                required property string cover
                required property int ms
                width: rows.width
                count: rows.count
                art: cover
                title: name
                subtitle: sub
                duration: ms
                trackUri: uri
                focused: lib.kbActive && rows.currentIndex === index
                rowColor: Qt.alpha(lib.view.container, 0.7)
                Appear { shown: lib.shown; delay: Math.min(trow.index, 12) * 22 }
                onPlay: lib.playRow(index)
                onMenu: (x, y) => lib.view.plMenu.menuFor(uri, name, trow, x, y)
            }
        }
    }

    // ================================================================ search
    SpotifySearch {
        id: search
        lib: lib
        anchors.fill: parent
        shown: lib.shown && lib.searchMode
    }

    // ================================================================ side sheet: an album's, playlist's or artist's tracks
    Rectangle {
        id: scrim
        anchors.fill: parent
        anchors.margins: -24
        radius: Motion.shapeExtraLarge
        color: Qt.alpha(lib.view.base, 0.6)
        opacity: lib.sheetOpen ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }
        MouseArea {
            anchors.fill: parent
            onClicked: lib.sheetOpen = false
            onWheel: w => w.accepted = true
        }
    }

    Rectangle {
        id: sheet
        width: Math.min(580, Math.max(420, lib.width * 0.42))
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        x: lib.sheetOpen ? lib.width - width : lib.width + 40
        Behavior on x { Spring { speed: "default" } }
        opacity: lib.sheetOpen ? 1 : 0
        Behavior on opacity { Fade {} }
        visible: opacity > 0.01
        radius: Motion.shapeExtraLarge
        color: lib.view.container

        // nothing below gets the pointer
        MouseArea {
            anchors.fill: parent
            onWheel: w => w.accepted = true
        }

        IconButton {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 16
            size: "s"
            icon: "close"
            color: Qt.alpha(lib.view.ink, 0.08)
            contentColor: lib.view.textOnContainer
            onClicked: lib.sheetOpen = false
        }
        // from an artist's album back to the artist
        IconButton {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.margins: 16
            size: "s"
            icon: "arrow_back"
            color: Qt.alpha(lib.view.ink, 0.08)
            contentColor: lib.view.textOnContainer
            opacity: lib.sheetBack ? 1 : 0
            scale: lib.sheetBack ? 1 : 0.6
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            Behavior on scale { Spring { speed: "fast" } }
            onClicked: lib.closeSheet()
        }

        Item {
            id: sheetHead
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 24
            anchors.rightMargin: 64
            height: 168

            ShapeMask {
                id: sheetArt
                width: 152
                height: 152
                anchors.verticalCenter: parent.verticalCenter
                source: lib.sheetItem.cover
                sourceWidth: 320
                placeholder: Qt.alpha(lib.view.ink, 0.1)
                shape: lib.sheetArtist ? "circle" : Soloist.contextUri !== "" && Soloist.contextUri === lib.sheetItem.uri ? lib.playingShape : lib.coverShape
                scale: lib.sheetOpen ? 1 : 0.7
                Behavior on scale { Spring { speed: "slow" } }
            }
            Column {
                anchors.left: sheetArt.right
                anchors.leftMargin: 20
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                StyledText {
                    role: "labelLarge"
                    color: Qt.alpha(lib.view.textOnContainer, 0.7)
                    text: lib.sheetItem.kind === "album" ? "Album" : lib.sheetArtist ? "Artist" : "Playlist"
                }
                SwapText {
                    width: parent.width
                    role: "headlineSmall"
                    emphasized: true
                    jp: true
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: lib.view.textOnContainer
                    value: lib.sheetItem.name
                }
                StyledText {
                    width: parent.width
                    role: "bodyMedium"
                    jp: true
                    elide: Text.ElideRight
                    color: Qt.alpha(lib.view.textOnContainer, 0.7)
                    text: lib.sheetItem.sub
                }
                Item { width: 1; height: 8 }
                Row {
                    spacing: 8
                    Button {
                        size: "s"
                        icon: "play_arrow"
                        text: "Play"
                        color: lib.view.accent
                        contentColor: lib.view.textOnAccent
                        onClicked: Spotify.playContext(lib.sheetItem.uri)
                    }
                    IconButton {
                        size: "s"
                        widthMode: "wide"
                        icon: "shuffle"
                        color: Qt.alpha(lib.view.ink, 0.1)
                        contentColor: lib.view.textOnContainer
                        onClicked: lib.shuffleSheet()
                    }
                    // the whole album to a playlist
                    IconButton {
                        id: albumAdd
                        readonly property bool can: lib.sheetItem.kind === "album" && lib.sheetTracks.length > 0
                        size: "s"
                        icon: "playlist_add"
                        color: Qt.alpha(lib.view.ink, 0.1)
                        contentColor: lib.view.textOnContainer
                        opacity: can ? 1 : 0
                        scale: can ? 1 : 0.6
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                        Behavior on scale { Spring { speed: "fast" } }
                        onClicked: lib.pickAlbum(albumAdd)
                    }
                }
            }
        }

        Item {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: sheetHead.bottom
            anchors.topMargin: 8
            anchors.bottom: parent.bottom
            anchors.margins: 16

            LoadingIndicator {
                anchors.centerIn: parent
                width: 56
                height: 56
                visible: lib.sheetWaiting
                running: visible
                color: lib.view.accent
            }
            // Development Mode lists the tracks of your own playlists only
            StyledText {
                anchors.centerIn: parent
                width: parent.width - 48
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                visible: !lib.sheetItem.readable
                role: "bodyLarge"
                color: Qt.alpha(lib.view.textOnContainer, 0.7)
                text: "Spotify only shows this app the tracks of your own playlists. Play still works."
            }

            ListView {
                id: sheetList
                anchors.fill: parent
                clip: true
                opacity: lib.sheetWaiting ? 0 : 1
                Behavior on opacity { Fade {} }
                spacing: 2
                boundsBehavior: Flickable.StopAtBounds
                highlightFollowsCurrentItem: false
                model: sheetRows
                ScrollIntoView { id: sheetScroll; view: sheetList }
                onAtYEndChanged: if (atYEnd && count > 0) Spotify.loadDetailMore()

                delegate: SpotifyTrackRow {
                    id: srow
                    view: lib.view
                    readonly property var modelData: lib.sheetTracks[index] || ({})
                    width: sheetList.width
                    count: sheetList.count
                    // album tracks carry no cover: number them instead
                    art: lib.sheetItem.kind === "album" ? "" : modelData.cover
                    numbered: lib.sheetItem.kind === "album"
                    title: modelData.name
                    subtitle: lib.sheetArtist ? (modelData.year ? modelData.year + " · " : "") + modelData.total
                        + (modelData.total === 1 ? " song" : " songs") : modelData.artist
                    duration: modelData.ms || 0
                    trackUri: modelData.uri
                    focused: lib.kbActive && sheetList.currentIndex === index
                    rowColor: Qt.alpha(lib.view.ink, 0.06)
                    Appear { shown: lib.sheetOpen; delay: 120 + Math.min(srow.index, 12) * 22 }
                    onPlay: lib.sheetPick(index)
                    onMenu: (x, y) => {
                        if (!lib.sheetArtist)
                            lib.view.plMenu.menuFor(srow.modelData.uri, srow.modelData.name, srow, x, y);
                    }
                }
            }
        }
    }
}
