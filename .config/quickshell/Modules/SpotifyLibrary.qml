pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The Library page of the own Spotify player (Modules/SpotifyView.qml): section pills (Playlists, Albums, Liked,
// Recent), playlists and albums as full-bleed cinema cards (1.08× art zoom, corner morph, sibling dimming,
// pop-in spinning cookie9 medallion on hover/playing),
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
    readonly property bool sheetAlbum: sheetItem.kind === "album"
    readonly property var artistData: sheetArtist && Spotify.artist.uri === sheetItem.uri ? Spotify.artist : null
    readonly property bool artistFollowed: sheetArtist && !!Spotify.followedSet[sheetItem.uri]
    readonly property bool albumSaved: sheetAlbum && !!Spotify.savedAlbums[sheetItem.uri]
    readonly property string sheetCover: sheetArtist && artistData && artistData.cover ? artistData.cover : sheetItem.cover
    // the open playlist as Spotify lists it (name, description, owner); its tracks can be removed and moved when it is
    // yours or shared with you, and only yours can be renamed
    readonly property var sheetPlaylist: sheetItem.kind === "playlist" ? Spotify.playlists.find(p => p.uri === sheetItem.uri) || null : null
    readonly property bool sheetEditable: sheetItem.kind === "playlist" && sheetItem.readable
    readonly property string sheetName: sheetArtist && artistData && artistData.name ? artistData.name : (sheetPlaylist ? sheetPlaylist.name : sheetItem.name)
    readonly property string sheetDesc: sheetPlaylist && sheetPlaylist.desc ? sheetPlaylist.desc : ""
    // clean subtitle without duplicating the song count pill
    readonly property string sheetSubClean: {
        if (sheetItem.kind === "playlist") {
            const owner = sheetPlaylist && sheetPlaylist.owner ? sheetPlaylist.owner : "";
            if (owner)
                return "By " + owner;
            const raw = sheetItem.sub || "";
            return raw.replace(/\s*·\s*\d+\s+songs?$/i, "").replace(/^\d+\s+songs?$/i, "");
        }
        return sheetItem.sub || "";
    }
    readonly property var sheetTracks: sheetOpen && !sheetArtist && Spotify.detail.uri === sheetItem.uri ? Spotify.detail.items : []
    // total runtime of loaded tracks, e.g. "1h 42m" or "38 min"
    readonly property string sheetRuntime: {
        let ms = 0;
        for (let i = 0; i < sheetTracks.length; i++)
            ms += (sheetTracks[i].ms || 0);
        if (ms <= 0)
            return "";
        const mins = Math.round(ms / 60000);
        if (mins < 60)
            return mins + " min";
        const h = Math.floor(mins / 60);
        const m = mins % 60;
        return m > 0 ? h + "h " + m + "m" : h + "h";
    }
    // filter & sort inside the open Playlist / Album detail page
    property string sheetFilter: ""
    property string sheetSort: "order"   // "order" | "title" | "artist" | "duration"
    property bool sheetSortAsc: true
    readonly property bool sheetFilteredOrSorted: sheetFilter.trim() !== "" || sheetSort !== "order"
    readonly property bool sheetCanReorder: sheetEditable && !sheetFilteredOrSorted
    readonly property var viewTracks: {
        const src = sheetTracks;
        if (src.length === 0)
            return [];
        const q = sheetFilter.trim().toLowerCase();
        const out = [];
        for (let i = 0; i < src.length; i++) {
            const t = src[i];
            if (q === "" || (t.name && t.name.toLowerCase().indexOf(q) >= 0)
                    || (t.artist && t.artist.toLowerCase().indexOf(q) >= 0)
                    || (t.album && t.album.toLowerCase().indexOf(q) >= 0))
                out.push({ track: t, origIndex: i });
        }
        if (sheetSort !== "order") {
            const dir = sheetSortAsc ? 1 : -1;
            const key = sheetSort;
            out.sort((a, b) => {
                if (key === "duration")
                    return ((a.track.ms || 0) - (b.track.ms || 0)) * dir;
                const va = String(key === "artist" ? (a.track.artist || "") : (a.track.name || "")).toLowerCase();
                const vb = String(key === "artist" ? (b.track.artist || "") : (b.track.name || "")).toLowerCase();
                return va < vb ? -dir : va > vb ? dir : 0;
            });
        }
        return out;
    }
    // one row per visible track, read by index: a next page or a refresh adds or drops rows at the end, and the
    // list keeps its scroll and focus (a new array as the model would rebuild every row)
    ListModel { id: sheetRows }
    onViewTracksChanged: {
        const n = viewTracks.length;
        if (sheetRows.count > n)
            sheetRows.remove(n, sheetRows.count - n);
        const add = [];
        for (let i = sheetRows.count; i < n; i++)
            add.push({ k: 0 });
        if (add.length > 0)
            sheetRows.append(add);
        if (_focusPlaying)
            Qt.callLater(focusPlaying);
        else if (_resetScroll && n > 0)
            Qt.callLater(() => {
                sheetList.positionViewAtBeginning();
                _resetScroll = false;
            });
    }
    property bool _resetScroll: false
    // a sheet just opened: once its tracks are in, the one playing is focused and scrolled to the middle;
    // played from this playlist and not on the first page, the pages are fetched on until it is. The list stays
    // hidden behind the loading indicator meanwhile, so it doesn't show the top and then jump
    property bool _focusPlaying: false
    property int _focusFrom: -1
    readonly property bool sheetWaiting: sheetOpen && (sheetArtist
        ? (artistData && artistData.loading && artistData.popularLoading && artistData.albumsLoading)
        : (Spotify.detail.loading || _focusPlaying))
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
            grid.hoveredIndex = -1;
        }
        sync();
        ensureLoaded();
    }
    onSearchModeChanged: {
        sheetOpen = false;
        kbActive = false;
        grid.hoveredIndex = -1;
        sync();
        ensureLoaded();
    }
    onSectionChanged: {
        sheetOpen = false;
        grid.hoveredIndex = -1;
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
        // an edit of the open playlist: the index rows do the same, so the list animates it (and keeps its scroll)
        function onDetailEdit(kind, from, to) {
            if (kind === "gone") {
                lib.sheetBack = null;
                lib.sheetOpen = false;
            } else if (lib.sheetFilteredOrSorted) {
                return;
            } else if (kind === "remove" && from < sheetRows.count) {
                sheetRows.remove(from, 1);
            } else if (kind === "insert" && from <= sheetRows.count) {
                sheetRows.insert(from, { k: 0 });
            } else if (kind === "move" && from < sheetRows.count && to < sheetRows.count) {
                sheetRows.move(from, to, 1);
            }
        }
    }

    // ---- editing the open playlist ----
    function removeSheetRow(i) {
        const t = sheetTracks[i];
        if (!sheetEditable || !t)
            return;
        const pl = { uri: sheetItem.uri, id: sheetItem.sid };
        const name = sheetName;
        // the row as it was (its old position) is what Undo puts back
        const gone = t;
        Spotify.removeFromPlaylist(pl, i, null, view.plMenu._editFailed);
        view.plMenu.say("delete", "Removed from " + name + " · " + gone.name, "Undo",
            () => Spotify.insertIntoPlaylist(pl, gone, gone.pos, null, view.plMenu._editFailed));
        if (sheetList.currentIndex >= sheetList.count)
            sheetList.currentIndex = sheetList.count - 1;
    }
    function moveSheetRow(dir) {
        const i = sheetList.currentIndex;
        const j = i + dir;
        if (!sheetEditable || i < 0 || j < 0 || j >= sheetList.count)
            return;
        Spotify.moveInPlaylist({ uri: sheetItem.uri, id: sheetItem.sid }, i, j, view.plMenu._editFailed);
        sheetList.currentIndex = j;
    }

    // ---- actions ----
    function openSheet(i) {
        openItem(listModel.get(i), null);
    }
    // an album, playlist or artist ({uri, sid, name, sub, cover, kind, readable}); `back` is where the way back leads
    function openItem(o, back) {
        sheetItem = { uri: o.uri, sid: o.sid, name: o.name, sub: o.sub, cover: o.cover, kind: o.kind, readable: o.readable };
        sheetBack = back;
        sheetFilter = "";
        sheetSort = "order";
        sheetSortAsc = true;
        if (o.kind === "artist") {
            Spotify.openArtist(o.sid, o.uri, o.name, o.cover);
            artistFlick.contentY = 0;
        } else {
            if (o.kind === "album")
                Spotify.checkAlbumSaved([o.uri]);
            if (o.readable)
                Spotify.openDetail(o.kind, o.sid, o.uri);
        }
        sheetList.currentIndex = 0;
        _resetScroll = true;
        Qt.callLater(() => sheetList.positionViewAtBeginning());
        _focusPlaying = o.readable && o.kind !== "artist" && Soloist.trackUri !== "";
        _focusFrom = -1;
        sheetOpen = true;
    }
    function toggleSaveAlbum() {
        if (!sheetAlbum || !sheetItem.uri)
            return;
        const next = !albumSaved;
        const label = sheetName || "album";
        const albumObj = { uri: sheetItem.uri, id: sheetItem.sid, name: sheetName, artist: sheetItem.sub.split(" · ")[0] || "",
                           year: (sheetItem.sub.split(" · ")[1] || ""), cover: sheetItem.cover };
        Spotify.setAlbumSaved(albumObj, next, () => {
            view.plMenu.say("album", (next ? "Saved to library · " : "Removed from library · ") + label);
        }, (m, c) => {
            if (c === 403)
                view.plMenu.say("album", "Sign in again to save albums", "Sign in", () => Spotify.login());
            else
                view.plMenu.say("album", "Couldn't update album");
        });
    }
    function setSheetSort(key) {
        if (sheetSort === key) {
            if (key === "order")
                return;
            sheetSortAsc = !sheetSortAsc;
        } else {
            sheetSort = key;
            sheetSortAsc = true;
        }
    }
    function playArtistPopular(i) {
        const pop = artistData ? artistData.popular : [];
        if (pop.length > 0)
            Spotify.playUris(pop.map(t => t.uri), i || 0);
        else
            Spotify.playContext(sheetItem.uri);
    }
    function toggleFollowArtist() {
        if (!sheetArtist || !sheetItem.uri)
            return;
        const next = !artistFollowed;
        const label = sheetName || "artist";
        Spotify.setFollowed(sheetItem.uri, next, () => {
            view.plMenu.say("follow", (next ? "Following · " : "Unfollowed · ") + label);
        }, (m, c) => {
            if (c === 403)
                view.plMenu.say("follow", "Sign in again to follow artists", "Sign in", () => Spotify.login());
            else
                view.plMenu.say("follow", "Couldn't update follow");
        });
    }
    function openArtistRelease(a) {
        if (!a)
            return;
        openItem({ uri: a.uri, sid: a.id, name: a.name, sub: a.artist + (a.year ? " · " + a.year : ""), cover: a.cover,
            kind: "album", readable: true }, sheetItem);
    }
    // a row of the sheet (index in viewTracks): plays from it on
    function sheetPick(i) {
        const entry = viewTracks[i];
        if (!entry || !entry.track)
            return;
        if (sheetFilteredOrSorted) {
            Spotify.playUris(viewTracks.slice(i, i + 100).map(e => e.track.uri), 0);
        } else {
            playSheet(entry.origIndex);
        }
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
            const ctrl = ev.modifiers & Qt.ControlModifier;
            if (ctrl && k === Qt.Key_F && !sheetArtist) {
                sheet.focusFilter();
                return true;
            }
            if (k === Qt.Key_Escape) {
                if (sheetFilter !== "") {
                    sheetFilter = "";
                    view.takeKeys();
                } else {
                    closeSheet();
                }
                return true;
            }
            if ((k === Qt.Key_Up || k === Qt.Key_Down) && (ev.modifiers & Qt.AltModifier)) {
                if (kbActive && sheetCanReorder)
                    moveSheetRow(k === Qt.Key_Up ? -1 : 1);
                return true;
            }
            if (k === Qt.Key_Delete) {
                const entry = viewTracks[sheetList.currentIndex];
                if (kbActive && sheetEditable && entry)
                    removeSheetRow(entry.origIndex);
                return true;
            }
            if (k === Qt.Key_E && sheetPlaylist && sheetPlaylist.mine) {
                view.plMenu.editDetails(sheetPlaylist, null);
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
            if (k === Qt.Key_L && !sheetArtist) {
                const entry = viewTracks[sheetList.currentIndex];
                if (kbActive && entry && entry.track)
                    view.plMenu.like(entry.track.uri, entry.track.name);
                return true;
            }
            if (k === Qt.Key_A && !sheetArtist) {
                const entry = viewTracks[sheetList.currentIndex];
                if (kbActive && entry && entry.track)
                    pickFor(entry.track.uri, entry.track.name, sheetList.currentItem);
                else if (sheetItem.kind === "album" && sheetTracks.length > 0)
                    pickAlbum(null);
                else
                    return false;
                return true;
            }
            if (enter) {
                const entry = viewTracks[sheetList.currentIndex];
                if (!kbActive || !entry || !entry.track)
                    Spotify.playContext(sheetItem.uri);
                else if (shift)
                    queue(entry.track.uri, entry.track.name);
                else
                    sheetPick(sheetList.currentIndex);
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
        if (k === Qt.Key_L && kbActive && !gridMode) {
            const r = listModel.get(rows.currentIndex);
            view.plMenu.like(r.uri, r.name);
            return true;
        }
        if (section === "playlists" && kbActive && (k === Qt.Key_Delete || k === Qt.Key_E)) {
            const r = listModel.get(grid.currentIndex);
            const p = r ? Spotify.playlists.find(q => q.uri === r.uri) : null;
            if (p && k === Qt.Key_Delete)
                view.plMenu.deletePlaylist(p);
            else if (p && p.mine)
                view.plMenu.editDetails(p, grid.currentItem);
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

    SpringValue {
        id: browseSlide
        target: lib.sheetOpen ? -32 : 0
        stiffness: 380
        ratio: 0.90
        epsilon: 0.2
    }

    // ================================================================ section pills
    Item {
        id: head
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        height: 48
        opacity: lib.searchMode || lib.sheetOpen ? 0 : 1
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "default" } }
        transform: Translate { x: browseSlide.value }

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

        // right cluster: "+ New playlist" button (on Playlists) + total count
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 4
            anchors.verticalCenter: parent.verticalCenter
            spacing: 14

            Button {
                id: newPlBtn
                anchors.verticalCenter: parent.verticalCenter
                visible: lib.section === "playlists" && Spotify.signedIn
                size: "xs"
                icon: "add"
                text: "New playlist"
                color: lib.view.accent
                contentColor: lib.view.textOnAccent
                onClicked: lib.view.plMenu.createNew(newPlBtn)
            }

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                opacity: Spotify.signedIn && (Spotify.totals[lib.section] || 0) > 0 ? 1 : 0
                Behavior on opacity { Fade {} }
                RollingDigits {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleMedium"
                    preset: "clock"
                    color: lib.view.ink
                    text: String(Spotify.totals[lib.section] || 0)
                }
                SwapText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    preset: "eyebrow"
                    color: lib.view.inkDim
                    value: lib.sections[lib.sectionIndex].label.toLowerCase()
                }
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
        opacity: lib.searchMode || lib.sheetOpen ? 0 : 1
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "default" } }
        transform: Translate { x: browseSlide.value }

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

        // ---- playlists and albums: full-bleed cinema cards ----
        GridView {
            id: grid
            anchors.fill: parent
            anchors.leftMargin: -12
            anchors.rightMargin: -12
            topMargin: 8
            bottomMargin: 28
            visible: lib.gridMode
            model: lib.gridMode ? listModel : null
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            highlightFollowsCurrentItem: false
            property int hoveredIndex: -1
            readonly property bool anyLit: (hoveredIndex >= 0 || lib.kbActive) && !lib.sheetOpen
            readonly property int cols: Math.max(3, Math.floor(width / 245))
            cellWidth: Math.floor(width / cols)
            cellHeight: Math.round(cellWidth * 1.12)
            onAtYEndChanged: if (atYEnd && count > 0) Spotify.loadMore(lib.section)

            // keep the focused cover in view
            function reveal() {
                const top = Math.floor(currentIndex / cols) * cellHeight;
                let to = contentY;
                if (top - topMargin < contentY)
                    to = top - topMargin;
                else if (top + cellHeight + bottomMargin > contentY + height)
                    to = top + cellHeight + bottomMargin - height;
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
                readonly property bool _hovered: hit.containsMouse || playHereHit.containsMouse
                readonly property bool lit: _hovered || focused
                readonly property bool here: Soloist.contextUri !== "" && Soloist.contextUri === uri
                readonly property bool playingHere: here && lib.view.playing
                z: lit ? 4 : here ? 2 : 1

                on_HoveredChanged: {
                    if (_hovered)
                        grid.hoveredIndex = index;
                    else if (grid.hoveredIndex === index)
                        grid.hoveredIndex = -1;
                }
                Component.onDestruction: {
                    if (grid.hoveredIndex === index)
                        grid.hoveredIndex = -1;
                }

                // Sibling dimming when another card is hovered or keyboard-focused (never moves layout)
                opacity: grid.anyLit && !lit && !here ? 0.68 : 1.0
                Behavior on opacity { Fade {} }

                SpringValue {
                    id: cardScale
                    target: hit.pressed ? 0.96 : cell.lit ? 1.05 : 1.0
                    stiffness: 740
                    ratio: 0.62
                    epsilon: 0.0005
                }
                SpringValue {
                    id: cardRad
                    target: cell.lit || cell.here ? Motion.shapeExtraLargeIncreased : Motion.shapeLarge
                    stiffness: 720
                    ratio: 0.78
                    epsilon: 0.05
                }
                SpringValue {
                    id: artZoom
                    target: cell.lit || cell.here ? 1.08 : 1.0
                    stiffness: 320
                    ratio: 0.85
                    epsilon: 0.001
                }
                SpringValue {
                    id: medallionPop
                    target: cell.lit || cell.here ? 1.0 : 0.0
                    stiffness: cell.lit || cell.here ? 540 : 680
                    ratio: cell.lit || cell.here ? 0.58 : 1.0
                    epsilon: 0.002
                }

                Item {
                    id: card
                    anchors.fill: parent
                    anchors.margins: 12
                    Appear { shown: lib.shown; delay: Math.min(cell.index, 16) * 20 }

                    Item {
                        anchors.fill: parent
                        scale: cardScale.value

                        Elevation {
                            anchors.fill: parent
                            radius: cardRad.value
                            level: cell.lit ? 3 : cell.here ? 2 : 1
                            shadowColor: lib.view.base
                        }

                        ClippingRectangle {
                            id: cinemaBox
                            anchors.fill: parent
                            radius: cardRad.value
                            color: lib.view.container

                            // Full-bleed cover art with 1.08× spring zoom on focus/playing
                            Image {
                                anchors.fill: parent
                                visible: cell.cover !== ""
                                source: cell.cover
                                fillMode: Image.PreserveAspectCrop
                                sourceSize.width: 480
                                asynchronous: true
                                smooth: true
                                scale: artZoom.value
                            }

                            // Fallback tonal artwork when no cover exists
                            Item {
                                anchors.fill: parent
                                visible: cell.cover === ""
                                Rectangle {
                                    anchors.fill: parent
                                    color: lib.view.container
                                }
                                Icon {
                                    anchors.centerIn: parent
                                    anchors.verticalCenterOffset: -18
                                    name: lib.section === "albums" ? "album" : "queue_music"
                                    size: parent.width * 0.30
                                    color: Qt.alpha(lib.view.textOnContainer, 0.55)
                                    scale: artZoom.value
                                }
                            }

                            // Solid M3E tonal scrim for editorial typography over cover art
                            Rectangle {
                                anchors.fill: parent
                                color: Qt.alpha(lib.view.base, 0.54)
                            }

                            // Soft borderless accent wash when focused or playing
                            Rectangle {
                                anchors.fill: parent
                                color: Qt.alpha(lib.view.accent, cell.here ? 0.16 : cell.lit ? 0.09 : 0)
                                Behavior on color { ColorFade {} }
                            }

                            // M3E state layer (ink tint on hover/focus/press)
                            Rectangle {
                                anchors.fill: parent
                                color: lib.view.ink
                                opacity: hit.pressed ? Motion.statePressed : cell.focused ? Motion.stateFocus
                                    : cell.lit ? Motion.stateHover : 0
                                visible: opacity > 0.001
                                Behavior on opacity { Fade {} }
                            }

                            // Top-left Playing pill when this context is active
                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.margins: 14
                                height: 28
                                width: playingPillRow.implicitWidth + 18
                                radius: height / 2
                                color: Qt.alpha(lib.view.accent, 0.94)
                                opacity: cell.here ? 1 : 0
                                scale: cell.here ? 1 : 0.75
                                visible: opacity > 0.01
                                Behavior on opacity { Fade {} }
                                Behavior on scale { Spring { speed: "fast" } }
                                Row {
                                    id: playingPillRow
                                    anchors.centerIn: parent
                                    spacing: 5
                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: cell.playingHere ? "graphic_eq" : "pause"
                                        size: 15
                                        color: lib.view.textOnAccent
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelMedium"
                                        emphasized: true
                                        preset: cell.playingHere ? "live" : "badge"
                                        active: cell.playingHere
                                        color: lib.view.textOnAccent
                                        text: cell.playingHere ? "Playing" : "Paused"
                                    }
                                }
                            }

                            // Editorial bottom title + subtitle overlay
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
                                    color: cell.here ? lib.view.accent : lib.view.ink
                                    text: cell.name
                                }
                                StyledText {
                                    width: parent.width
                                    role: "bodySmall"
                                    jp: true
                                    elide: Text.ElideRight
                                    color: lib.view.inkDim
                                    text: cell.sub
                                }
                            }
                        }

                        MouseArea {
                            id: hit
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: m => {
                                grid.currentIndex = cell.index;
                                if (m.button === Qt.RightButton) {
                                    if (lib.section === "playlists")
                                        lib.view.plMenu.playlistMenuFor(Spotify.playlists.find(p => p.uri === cell.uri), hit, m.x, m.y);
                                } else {
                                    lib.openSheet(cell.index);
                                }
                            }
                        }

                        // Pop-in / spinning cookie9 ShapeBadge play medallion (CPU-gated)
                        Item {
                            id: playMedallion
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 14
                            width: 46
                            height: 46
                            scale: medallionPop.value
                            opacity: Math.min(1, medallionPop.value * 1.2)
                            visible: medallionPop.value > 0.01

                            ShapeBadge {
                                anchors.fill: parent
                                shapeRest: "cookie9"
                                shapeActive: "cookie9"
                                calmRest: false
                                ownHover: false
                                spinning: cell.playingHere && lib.shown && !lib.searchMode && !lib.sheetOpen
                                spinSpeed: 24
                                color: lib.view.accent
                                badgeScale: playHereHit.pressed ? 0.90 : playHereHit.containsMouse ? 1.12 : 1.0

                                Icon {
                                    anchors.centerIn: parent
                                    name: cell.playingHere ? (playHereHit.containsMouse ? "pause" : "graphic_eq") : "play_arrow"
                                    filled: true
                                    size: 22
                                    color: lib.view.textOnAccent
                                }
                            }

                            MouseArea {
                                id: playHereHit
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (cell.here)
                                        lib.view.player.togglePlaying();
                                    else
                                        Spotify.playContext(cell.uri);
                                }
                            }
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
            spacing: 3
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
                showLiked: lib.section !== "liked"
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

    // ================================================================ full-width detail page: playlist, album, or artist
    Item {
        id: sheet
        readonly property bool sheetHere: Soloist.contextUri !== "" && Soloist.contextUri === lib.sheetItem.uri
        readonly property bool sheetPlaying: sheetHere && lib.view.playing
        readonly property real scrollY: lib.sheetArtist ? artistFlick.contentY : (sheetList.contentY - sheetList.originY)
        readonly property bool stickyShown: scrollY > 190
        // drag-to-reorder state for editable playlists (when not filtered/sorted)
        property int dragFrom: -1
        property int dragTo: -1
        property real dragY: 0
        property real dragPointerY: 0
        function _updateDragTarget(localY) {
            if (sheetList.count <= 0)
                return;
            const cy = sheetList.contentY + localY;
            const cx = sheetList.width / 2;
            let idx = sheetList.indexAt(cx, cy);
            if (idx < 0)
                idx = sheetList.indexAt(cx, cy + 4);
            if (idx < 0)
                idx = sheetList.indexAt(cx, cy - 4);
            if (idx < 0) {
                const firstY = sheetList.headerItem ? (sheetList.headerItem.y + sheetList.headerItem.height) : sheetList.originY;
                idx = cy < firstY ? 0 : sheetList.count - 1;
            }
            dragTo = Math.max(0, Math.min(sheetList.count - 1, idx));
        }
        function startDrag(idx, sceneY) {
            if (!lib.sheetCanReorder)
                return;
            dragFrom = idx;
            dragTo = idx;
            const local = sheetList.mapFromItem(null, 0, sceneY);
            dragPointerY = local.y;
            dragY = Math.max(0, Math.min(sheetList.height - 68, local.y - 34));
        }
        function moveDrag(sceneY) {
            if (dragFrom < 0)
                return;
            const local = sheetList.mapFromItem(null, 0, sceneY);
            dragPointerY = local.y;
            dragY = Math.max(0, Math.min(sheetList.height - 68, local.y - 34));
            _updateDragTarget(local.y);
        }
        function endDrag() {
            const from = dragFrom, to = dragTo;
            dragFrom = -1;
            dragTo = -1;
            if (from >= 0 && to >= 0 && from !== to && lib.sheetCanReorder) {
                Spotify.moveInPlaylist({ uri: lib.sheetItem.uri, id: lib.sheetItem.sid }, from, to, lib.view.plMenu._editFailed);
                sheetList.currentIndex = to;
            }
        }
        FrameAnimation {
            running: sheet.dragFrom >= 0
            onTriggered: {
                const margin = 56;
                let dy = 0;
                if (sheet.dragPointerY < margin)
                    dy = -Math.max(120, (margin - sheet.dragPointerY) * 8) * frameTime;
                else if (sheet.dragPointerY > sheetList.height - margin)
                    dy = Math.max(120, (sheet.dragPointerY - (sheetList.height - margin)) * 8) * frameTime;
                if (dy !== 0) {
                    const maxY = Math.max(sheetList.originY, sheetList.originY + sheetList.contentHeight - sheetList.height);
                    sheetList.contentY = Math.max(sheetList.originY, Math.min(maxY, sheetList.contentY + dy));
                    sheet._updateDragTarget(sheet.dragPointerY);
                }
            }
        }
        function focusFilter() {
            if (sheetList.headerItem && sheetList.headerItem.filterInput)
                sheetList.headerItem.filterInput.forceActiveFocus();
        }

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: lib.width
        x: sheetSlide.value
        opacity: lib.sheetOpen ? 1 : 0
        Behavior on opacity { Fade { speed: "default" } }
        visible: opacity > 0.01

        SpringValue {
            id: sheetSlide
            target: lib.sheetOpen ? 0 : 72
            stiffness: 380
            ratio: 0.90
            epsilon: 0.2
        }
        SpringValue {
            id: stickyY
            target: sheet.stickyShown ? 12 : -76
            stiffness: 520
            ratio: 0.80
            epsilon: 0.2
        }

        Elevation {
            anchors.fill: sheetBody
            radius: sheetBody.radius
            level: 4
        }

        ClippingRectangle {
            id: sheetBody
            anchors.fill: parent
            radius: Motion.shapeExtraLargeIncreased
            color: Qt.alpha(lib.view.container, 0.94)

            // nothing below gets the pointer
            MouseArea {
                anchors.fill: parent
                onWheel: w => w.accepted = true
            }

            // ---- sticky mini-header when scrolled past the hero card ----
            Item {
                id: stickyWrap
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                y: stickyY.value
                height: 60
                z: 10
                opacity: sheet.stickyShown ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade { speed: "fast" } }

                Elevation {
                    anchors.fill: stickyBar
                    radius: stickyBar.radius
                    level: 3
                }
                Rectangle {
                    id: stickyBar
                    anchors.fill: parent
                    radius: height / 2
                    color: Qt.alpha(lib.view.container, 0.96)

                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.AllButtons
                        onWheel: w => w.accepted = true
                    }

                    IconButton {
                        id: stickyBack
                        anchors.left: parent.left
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        size: "s"
                        icon: "arrow_back"
                        color: Qt.alpha(lib.view.ink, 0.10)
                        contentColor: lib.view.ink
                        onClicked: lib.closeSheet()
                        Tooltip { text: lib.sheetBack ? "Back to " + lib.sheetBack.name : "Back"; keys: "Esc"; below: true }
                    }
                    ShapeMask {
                        id: stickyThumb
                        anchors.left: stickyBack.right
                        anchors.leftMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: 40
                        height: 40
                        source: lib.sheetCover
                        sourceWidth: 80
                        placeholder: Qt.alpha(lib.view.ink, 0.12)
                        shape: lib.sheetArtist ? "circle" : sheet.sheetHere ? lib.playingShape : lib.coverShape
                    }
                    Column {
                        anchors.left: stickyThumb.right
                        anchors.leftMargin: 12
                        anchors.right: stickyPlay.left
                        anchors.rightMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 1
                        StyledText {
                            width: parent.width
                            role: "titleMedium"
                            emphasized: true
                            jp: true
                            elide: Text.ElideRight
                            color: lib.view.ink
                            text: lib.sheetName
                        }
                        StyledText {
                            width: parent.width
                            role: "labelSmall"
                            jp: true
                            elide: Text.ElideRight
                            color: lib.view.inkDim
                            text: (lib.sheetSubClean ? lib.sheetSubClean + (lib.sheetRuntime ? " · " + lib.sheetRuntime : "") : lib.sheetRuntime)
                        }
                    }
                    Button {
                        id: stickyPlay
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        size: "s"
                        icon: sheet.sheetPlaying ? "pause" : "play_arrow"
                        text: sheet.sheetPlaying ? "Pause" : "Play"
                        color: lib.view.accent
                        contentColor: lib.view.textOnAccent
                        onClicked: {
                            if (sheet.sheetHere)
                                lib.view.player.togglePlaying();
                            else if (lib.sheetArtist)
                                lib.playArtistPopular(0);
                            else
                                Spotify.playContext(lib.sheetItem.uri);
                        }
                    }
                }
            }

            // ---- loading & Dev Mode non-readable empty state ----
            LoadingIndicator {
                anchors.centerIn: parent
                width: 56
                height: 56
                z: 4
                visible: lib.sheetWaiting
                running: visible
                color: lib.view.accent
            }
            StyledText {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 110
                width: Math.min(480, parent.width - 64)
                z: 4
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                visible: !lib.sheetArtist && !lib.sheetItem.readable
                role: "bodyLarge"
                color: Qt.alpha(lib.view.textOnContainer, 0.72)
                text: "Spotify only shows this app the tracks of your own playlists. Play still works."
            }

            // ---- Playlist / Album full-width scrollable view (Hero Card + Filter/Sort toolbar in header) ----
            ListView {
                id: sheetList
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                topMargin: 20
                bottomMargin: 24
                clip: true
                visible: !lib.sheetArtist
                opacity: lib.sheetWaiting ? 0 : 1
                Behavior on opacity { Fade {} }
                spacing: 3
                boundsBehavior: Flickable.StopAtBounds
                highlightFollowsCurrentItem: false
                model: sheetRows
                ScrollIntoView { id: sheetScroll; view: sheetList }
                onAtYEndChanged: if (atYEnd && count > 0 && !lib.sheetFilteredOrSorted) Spotify.loadDetailMore()
                remove: Transition {
                    NumberAnimation { property: "x"; to: sheetList.width; duration: Motion.short4; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasizedAccelerate }
                }
                displaced: Transition {
                    Spring { properties: "y"; speed: "fast" }
                }
                move: Transition {
                    Spring { properties: "y"; speed: "fast" }
                }

                header: Column {
                    id: listHeader
                    width: sheetList.width
                    spacing: 16
                    property alias filterInput: filterField
                    onHeightChanged: if (lib._resetScroll) sheetList.positionViewAtBeginning()

                    DetailHeroCard {
                        width: parent.width
                    }

                    // ---- Filter & Sort toolbar (shown when tracks are loaded) ----
                    Item {
                        width: parent.width
                        height: 44
                        visible: lib.sheetItem.readable && lib.sheetTracks.length > 0

                        // instant filter pill (Ctrl+F)
                        Rectangle {
                            id: filterPill
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            height: 40
                            width: Math.min(340, Math.max(200, parent.width - sortGroup.width - 20))
                            radius: height / 2
                            color: filterField.activeFocus ? Qt.alpha(lib.view.accent, 0.16) : Qt.alpha(lib.view.ink, 0.08)
                            Behavior on color { ColorFade {} }

                            Icon {
                                id: filterIcon
                                anchors.left: parent.left
                                anchors.leftMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                name: "search"
                                size: 18
                                color: filterField.activeFocus ? lib.view.accent : lib.view.inkDim
                            }
                            TextInput {
                                id: filterField
                                anchors.left: filterIcon.right
                                anchors.leftMargin: 8
                                anchors.right: clearFilterBtn.visible ? clearFilterBtn.left : parent.right
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                font.family: Typography.family
                                font.pixelSize: 14
                                color: lib.view.ink
                                selectionColor: lib.view.accent
                                selectedTextColor: lib.view.textOnAccent
                                clip: true
                                text: lib.sheetFilter
                                onTextEdited: lib.sheetFilter = text
                                Keys.onEscapePressed: {
                                    if (text !== "") {
                                        lib.sheetFilter = "";
                                    } else {
                                        lib.view.takeKeys();
                                    }
                                }
                                Keys.onDownPressed: {
                                    lib.view.takeKeys();
                                    lib.kbActive = true;
                                }
                                Keys.onReturnPressed: {
                                    lib.view.takeKeys();
                                    if (lib.viewTracks.length > 0)
                                        lib.sheetPick(0);
                                }
                            }
                            StyledText {
                                anchors.left: filterField.left
                                anchors.verticalCenter: parent.verticalCenter
                                visible: filterField.text === ""
                                role: "bodyMedium"
                                color: lib.view.inkDim
                                text: "Filter tracks… (Ctrl+F)"
                            }
                            IconButton {
                                id: clearFilterBtn
                                anchors.right: parent.right
                                anchors.rightMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                size: "xs"
                                icon: "close"
                                iconSize: 16
                                visible: lib.sheetFilter !== ""
                                color: "transparent"
                                contentColor: lib.view.inkDim
                                onClicked: {
                                    lib.sheetFilter = "";
                                    lib.view.takeKeys();
                                }
                                Tooltip { text: "Clear filter"; keys: "Esc" }
                            }
                        }

                        // connected sort buttons
                        Row {
                            id: sortGroup
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Repeater {
                                model: [
                                    { key: "order", label: "Order" },
                                    { key: "title", label: "Title" },
                                    { key: "artist", label: "Artist" },
                                    { key: "duration", label: "Time" }
                                ]
                                ConnectedButton {
                                    required property var modelData
                                    required property int index
                                    implicitHeight: 36
                                    position: index === 0 ? "first" : index === 3 ? "last" : "middle"
                                    selected: lib.sheetSort === modelData.key
                                    showCheck: false
                                    text: modelData.label + (selected && modelData.key !== "order" ? (lib.sheetSortAsc ? " ↑" : " ↓") : "")
                                    color: selected ? lib.view.accent : Qt.alpha(lib.view.ink, 0.08)
                                    contentColor: selected ? lib.view.textOnAccent : lib.view.ink
                                    onClicked: lib.setSheetSort(modelData.key)
                                }
                            }
                        }
                    }

                    // empty filter result state
                    Item {
                        width: parent.width
                        height: 84
                        visible: lib.sheetItem.readable && lib.sheetTracks.length > 0 && lib.viewTracks.length === 0
                        StyledText {
                            anchors.centerIn: parent
                            role: "bodyLarge"
                            color: lib.view.inkDim
                            text: "No tracks match \"" + lib.sheetFilter.trim() + "\""
                        }
                    }

                    Item { width: 1; height: 2 }
                }

                delegate: SpotifyTrackRow {
                    id: srow
                    view: lib.view
                    readonly property var entry: lib.viewTracks[index] || ({ track: ({}), origIndex: index })
                    readonly property var modelData: entry.track || ({})
                    width: sheetList.width
                    count: sheetList.count
                    art: lib.sheetItem.kind === "album" ? "" : (modelData.cover || "")
                    numbered: lib.sheetItem.kind === "album"
                    title: modelData.name || ""
                    subtitle: modelData.artist || ""
                    duration: modelData.ms || 0
                    trackUri: modelData.uri || ""
                    reorderable: lib.sheetCanReorder
                    dragging: sheet.dragFrom === index
                    opacity: sheet.dragFrom === index ? 0.30 : 1
                    focused: lib.kbActive && sheetList.currentIndex === index
                    rowColor: Qt.alpha(lib.view.ink, 0.06)
                    Appear { shown: lib.sheetOpen; delay: 90 + Math.min(srow.index, 12) * 18 }
                    onPlay: lib.sheetPick(index)
                    onDragStarted: sy => sheet.startDrag(index, sy)
                    onDragMoved: sy => sheet.moveDrag(sy)
                    onDragEnded: sheet.endDrag()
                    onMenu: (x, y) => {
                        if (!lib.sheetArtist && srow.modelData.uri)
                            lib.view.plMenu.menuFor(srow.modelData.uri, srow.modelData.name, srow, x, y,
                                lib.sheetEditable ? { remove: () => lib.removeSheetRow(srow.entry.origIndex) } : {});
                    }
                    // drop target line indicator during drag-to-reorder
                    Rectangle {
                        visible: sheet.dragFrom >= 0 && sheet.dragTo === srow.index && sheet.dragFrom !== srow.index
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        y: sheet.dragTo > sheet.dragFrom ? parent.height - 2 : -2
                        height: 4
                        radius: 2
                        color: lib.view.accent
                        z: 5
                    }
                }
            }

            // floating lifted ghost pill while dragging a playlist row
            Rectangle {
                id: dragGhost
                visible: sheet.dragFrom >= 0 && !lib.sheetArtist
                readonly property var draggedTrack: sheet.dragFrom >= 0 && lib.viewTracks[sheet.dragFrom] ? lib.viewTracks[sheet.dragFrom].track : null
                x: 24
                y: sheet.dragY
                width: sheetList.width - 8
                height: 68
                z: 12
                radius: Motion.shapeLarge
                color: Qt.tint(Qt.alpha(lib.view.container, 0.96), Qt.alpha(lib.view.accent, 0.16))
                Elevation {
                    anchors.fill: parent
                    radius: parent.radius
                    level: 5
                }
                Row {
                    anchors.fill: parent
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    spacing: 14
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "drag_indicator"
                        size: 20
                        color: lib.view.accent
                    }
                    ShapeMask {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 46
                        height: 46
                        source: dragGhost.draggedTrack ? (dragGhost.draggedTrack.cover || "") : ""
                        sourceWidth: 96
                        placeholder: lib.view.container
                        shape: "squircle"
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 120
                        spacing: 2
                        StyledText {
                            width: parent.width
                            role: "titleMedium"
                            emphasized: true
                            jp: true
                            elide: Text.ElideRight
                            color: lib.view.ink
                            text: dragGhost.draggedTrack ? (dragGhost.draggedTrack.name || "") : ""
                        }
                        StyledText {
                            width: parent.width
                            role: "bodyMedium"
                            jp: true
                            elide: Text.ElideRight
                            color: lib.view.inkDim
                            text: dragGhost.draggedTrack ? (dragGhost.draggedTrack.artist || "") : ""
                        }
                    }
                }
            }

            // ---- Artist full-width scrollable page: Hero Card + Popular tracks + Albums & Singles strips ----
            Flickable {
                id: artistFlick
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                topMargin: 20
                bottomMargin: 24
                clip: true
                visible: lib.sheetArtist
                opacity: lib.sheetWaiting ? 0 : 1
                Behavior on opacity { Fade {} }
                contentWidth: width
                contentHeight: artistCol.implicitHeight + 24
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: artistCol
                    width: artistFlick.width
                    spacing: 24

                    DetailHeroCard {
                        width: parent.width
                    }

                    // 1. Popular tracks (up to 10 from Dev Mode search workaround)
                    Column {
                        width: parent.width
                        spacing: 8
                        visible: lib.artistData && (lib.artistData.popular.length > 0 || lib.artistData.popularLoading)

                        Row {
                            spacing: 8
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "local_fire_department"
                                size: 20
                                color: lib.view.accent
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleLarge"
                                emphasized: true
                                color: lib.view.ink
                                text: "Popular"
                            }
                        }
                        Column {
                            width: parent.width
                            spacing: 3
                            Repeater {
                                model: lib.artistData ? lib.artistData.popular : []
                                delegate: SpotifyTrackRow {
                                    id: prow
                                    required property var modelData
                                    view: lib.view
                                    width: parent ? parent.width : 0
                                    count: lib.artistData ? lib.artistData.popular.length : 0
                                    art: modelData.cover
                                    numbered: true
                                    title: modelData.name
                                    subtitle: modelData.album || modelData.artist
                                    duration: modelData.ms || 0
                                    trackUri: modelData.uri
                                    rowColor: Qt.alpha(lib.view.ink, 0.06)
                                    Appear { shown: lib.sheetOpen && lib.sheetArtist; delay: 90 + Math.min(prow.index, 10) * 20 }
                                    onPlay: lib.playArtistPopular(index)
                                    onMenu: (x, y) => lib.view.plMenu.menuFor(prow.modelData.uri, prow.modelData.name, prow, x, y,
                                        { artistId: prow.modelData.artistId, artistUri: prow.modelData.artistUri, artistName: prow.modelData.artistName })
                                }
                            }
                        }
                    }

                    // 2. Albums strip
                    ArtistReleaseStrip {
                        width: parent.width
                        icon: "album"
                        heading: "Albums"
                        items: lib.artistData ? lib.artistData.albums : []
                        shown: lib.sheetOpen && lib.sheetArtist
                    }

                    // 3. Singles & EPs strip
                    ArtistReleaseStrip {
                        width: parent.width
                        icon: "music_note"
                        heading: "Singles & EPs"
                        items: lib.artistData ? lib.artistData.singles : []
                        shown: lib.sheetOpen && lib.sheetArtist
                    }
                }
            }
        }
    }

    // ---- Shared rounded editorial Hero Card (no abrupt banner seam, flat M3E tonal scrim) ----
    component DetailHeroCard: ClippingRectangle {
        id: hero
        radius: Motion.shapeExtraLarge
        color: Qt.alpha(lib.view.base, 0.45)
        implicitHeight: Math.max(268, heroInfoCol.implicitHeight + 88)
        height: implicitHeight

        SpringValue {
            id: heroArtScale
            target: !lib.sheetOpen ? 0.78 : heroArtHit.pressed ? 0.96 : (heroArtHit.containsMouse || sheet.sheetHere) ? 1.05 : 1.0
            stiffness: 520
            ratio: 0.66
            epsilon: 0.001
        }
        SpringValue {
            id: heroMedPop
            target: lib.sheetOpen && (sheet.sheetHere || heroArtHit.containsMouse) ? 1.0 : 0.0
            stiffness: 680
            ratio: 0.62
            epsilon: 0.002
        }

        // blurred full-bleed cover art clipped cleanly to this Hero Card only (zero seam on tracks below)
        Image {
            id: heroBannerRaw
            anchors.fill: parent
            source: lib.sheetOpen ? lib.sheetCover : ""
            sourceSize: Qt.size(512, 512)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: false
        }
        MultiEffect {
            anchors.fill: parent
            source: heroBannerRaw
            visible: lib.sheetOpen && lib.sheetCover !== ""
            blurEnabled: true
            blur: 0.68
            blurMax: 48
            saturation: 0.55
            autoPaddingEnabled: false
        }
        // flat M3E tonal scrim (zero gradients)
        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(lib.view.container, 0.72)
        }

        // top-left Back pill button
        Clickable {
            id: heroBackBtn
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.margins: 16
            z: 4
            height: 36
            width: backBtnRow.implicitWidth + 24
            restRadius: height / 2
            pressedRadius: Motion.shapeMedium
            color: Qt.alpha(lib.view.base, 0.50)
            contentColor: lib.view.ink
            onClicked: lib.closeSheet()
            Row {
                id: backBtnRow
                anchors.centerIn: parent
                spacing: 6
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "arrow_back"
                    size: 18
                    color: lib.view.ink
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    emphasized: true
                    jp: true
                    color: lib.view.ink
                    text: lib.sheetBack ? lib.sheetBack.name : (lib.searchMode ? "Search" : "Library")
                }
            }
            Tooltip { text: "Go back"; keys: "Esc"; below: true }
        }

        // Hero content: cover medallion + editorial metadata + sculpted action dock
        Item {
            id: heroRow
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.leftMargin: 28
            anchors.rightMargin: 28
            anchors.topMargin: 60
            anchors.bottomMargin: 24

            Item {
                id: heroArtWrap
                width: 176
                height: 176
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                scale: heroArtScale.value

                ShapeMask {
                    anchors.fill: parent
                    source: lib.sheetCover
                    sourceWidth: 360
                    placeholder: Qt.alpha(lib.view.ink, 0.12)
                    shape: lib.sheetArtist ? "circle" : sheet.sheetHere ? lib.playingShape : lib.coverShape
                }
                MouseArea {
                    id: heroArtHit
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (sheet.sheetHere)
                            lib.view.player.togglePlaying();
                        else if (lib.sheetArtist)
                            lib.playArtistPopular(0);
                        else
                            Spotify.playContext(lib.sheetItem.uri);
                    }
                }
                Item {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.rightMargin: -8
                    anchors.bottomMargin: -8
                    width: 52
                    height: 52
                    scale: heroMedPop.value
                    opacity: Math.min(1, heroMedPop.value * 1.2)
                    visible: heroMedPop.value > 0.01
                    ShapeBadge {
                        anchors.fill: parent
                        shapeRest: "cookie9"
                        shapeActive: "cookie9"
                        calmRest: false
                        ownHover: false
                        spinning: sheet.sheetPlaying && lib.shown && lib.sheetOpen
                        spinSpeed: 24
                        color: lib.view.accent
                        badgeScale: heroMedHit.pressed ? 0.90 : heroMedHit.containsMouse ? 1.14 : 1.0
                        Icon {
                            anchors.centerIn: parent
                            name: sheet.sheetPlaying ? (heroMedHit.containsMouse ? "pause" : "graphic_eq") : "play_arrow"
                            filled: true
                            size: 24
                            color: lib.view.textOnAccent
                        }
                    }
                    MouseArea {
                        id: heroMedHit
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (sheet.sheetHere)
                                lib.view.player.togglePlaying();
                            else if (lib.sheetArtist)
                                lib.playArtistPopular(0);
                            else
                                Spotify.playContext(lib.sheetItem.uri);
                        }
                    }
                }
            }

            Column {
                id: heroInfoCol
                anchors.left: heroArtWrap.right
                anchors.leftMargin: 28
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8

                // Eyebrow pills: Kind + Count + Total Runtime
                Flow {
                    width: parent.width
                    spacing: 8
                    Rectangle {
                        height: 28
                        width: kindRow.implicitWidth + 20
                        radius: height / 2
                        color: lib.view.accent
                        Row {
                            id: kindRow
                            anchors.centerIn: parent
                            spacing: 5
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: lib.sheetAlbum ? "album" : lib.sheetArtist ? "person" : "queue_music"
                                size: 15
                                color: lib.view.textOnAccent
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelMedium"
                                emphasized: true
                                preset: "badge"
                                color: lib.view.textOnAccent
                                text: lib.sheetAlbum ? "Album" : lib.sheetArtist ? "Artist" : "Playlist"
                            }
                        }
                    }
                    Rectangle {
                        readonly property int n: lib.sheetArtist
                            ? (lib.artistData ? lib.artistData.albums.length + lib.artistData.singles.length : 0)
                            : (Spotify.detail.uri === lib.sheetItem.uri ? (Spotify.detail.total || lib.sheetTracks.length) : 0)
                        visible: n > 0
                        height: 28
                        width: cntTxt.implicitWidth + 18
                        radius: height / 2
                        color: lib.view.tertiary
                        StyledText {
                            id: cntTxt
                            anchors.centerIn: parent
                            role: "labelMedium"
                            emphasized: true
                            preset: "badge"
                            color: lib.view.textOnTertiary
                            text: parent.n + (lib.sheetArtist ? (parent.n === 1 ? " release" : " releases") : (parent.n === 1 ? " song" : " songs"))
                        }
                    }
                    Rectangle {
                        visible: !lib.sheetArtist && lib.sheetRuntime !== ""
                        height: 28
                        width: rtTxt.implicitWidth + 18
                        radius: height / 2
                        color: Qt.alpha(lib.view.ink, 0.14)
                        StyledText {
                            id: rtTxt
                            anchors.centerIn: parent
                            role: "labelMedium"
                            emphasized: true
                            preset: "badge"
                            color: lib.view.ink
                            text: lib.sheetRuntime
                        }
                    }
                }

                SwapText {
                    width: parent.width
                    role: "headlineMedium"
                    emphasized: true
                    jp: true
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: lib.view.ink
                    value: lib.sheetName
                }

                // Genre chips on artist pages; clean owner / album artist subtitle otherwise
                Flow {
                    visible: lib.sheetArtist && lib.artistData && lib.artistData.genres.length > 0
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: lib.sheetArtist && lib.artistData ? lib.artistData.genres.slice(0, 5) : []
                        delegate: Rectangle {
                            required property string modelData
                            height: 24
                            width: gTxt.implicitWidth + 16
                            radius: height / 2
                            color: Qt.alpha(lib.view.ink, 0.12)
                            StyledText {
                                id: gTxt
                                anchors.centerIn: parent
                                role: "labelSmall"
                                emphasized: true
                                color: Qt.alpha(lib.view.ink, 0.88)
                                text: parent.modelData
                            }
                        }
                    }
                }
                StyledText {
                    visible: !(lib.sheetArtist && lib.artistData && lib.artistData.genres.length > 0) && lib.sheetSubClean !== ""
                    width: parent.width
                    role: "bodyLarge"
                    jp: true
                    elide: Text.ElideRight
                    color: Qt.alpha(lib.view.ink, 0.82)
                    text: lib.sheetSubClean
                }
                // Playlist description when present
                StyledText {
                    visible: lib.sheetDesc !== ""
                    width: parent.width
                    role: "bodyMedium"
                    jp: true
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: lib.view.inkDim
                    text: lib.sheetDesc
                }

                Item { width: 1; height: 4 }

                // Sculpted floating tonal action dock
                Rectangle {
                    height: actionRow.implicitHeight + 10
                    width: actionRow.implicitWidth + 12
                    Behavior on width { Spring { speed: "fast" } }
                    radius: height / 2
                    color: Qt.alpha(lib.view.base, 0.40)
                    Row {
                        id: actionRow
                        anchors.centerIn: parent
                        spacing: 6
                        Button {
                            size: "s"
                            icon: sheet.sheetPlaying ? "pause" : "play_arrow"
                            text: sheet.sheetPlaying ? "Pause" : "Play"
                            color: lib.view.accent
                            contentColor: lib.view.textOnAccent
                            onClicked: {
                                if (sheet.sheetHere)
                                    lib.view.player.togglePlaying();
                                else if (lib.sheetArtist)
                                    lib.playArtistPopular(0);
                                else
                                    Spotify.playContext(lib.sheetItem.uri);
                            }
                        }
                        IconButton {
                            size: "s"
                            widthMode: "wide"
                            icon: "shuffle"
                            color: Qt.alpha(lib.view.ink, 0.14)
                            contentColor: lib.view.ink
                            onClicked: {
                                if (lib.sheetArtist) {
                                    lib.view.player.shuffle = true;
                                    lib.playArtistPopular(0);
                                } else {
                                    lib.shuffleSheet();
                                }
                            }
                            Tooltip { text: "Shuffle play" }
                        }
                        // Save / Saved M3E toggle pill on album pages
                        Clickable {
                            id: saveAlbumBtn
                            visible: lib.sheetAlbum
                            height: 36
                            width: saveAlbRow.implicitWidth + 24
                            Behavior on width { Spring { speed: "fast" } }
                            checkable: true
                            checked: lib.albumSaved
                            restRadius: height / 2
                            checkedRadius: Motion.shapeMedium
                            pressedRadius: Motion.shapeSmall
                            color: lib.albumSaved ? lib.view.tertiary : Qt.alpha(lib.view.ink, 0.14)
                            contentColor: lib.albumSaved ? lib.view.textOnTertiary : lib.view.ink
                            clip: true
                            onClicked: lib.toggleSaveAlbum()
                            Row {
                                id: saveAlbRow
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: lib.albumSaved ? "check" : "bookmark"
                                    size: 16
                                    color: saveAlbumBtn.contentColor
                                }
                                SwapText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelLarge"
                                    emphasized: true
                                    color: saveAlbumBtn.contentColor
                                    value: lib.albumSaved ? "Saved" : "Save album"
                                }
                            }
                        }
                        // Follow / Following M3E toggle pill on artist pages
                        Clickable {
                            id: followBtn
                            visible: lib.sheetArtist
                            height: 36
                            width: followRow.implicitWidth + 24
                            Behavior on width { Spring { speed: "fast" } }
                            checkable: true
                            checked: lib.artistFollowed
                            restRadius: height / 2
                            checkedRadius: Motion.shapeMedium
                            pressedRadius: Motion.shapeSmall
                            color: lib.artistFollowed ? lib.view.tertiary : Qt.alpha(lib.view.ink, 0.14)
                            contentColor: lib.artistFollowed ? lib.view.textOnTertiary : lib.view.ink
                            clip: true
                            onClicked: lib.toggleFollowArtist()
                            Row {
                                id: followRow
                                anchors.left: parent.left
                                anchors.leftMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: lib.artistFollowed ? "check" : "add"
                                    size: 16
                                    color: followBtn.contentColor
                                }
                                SwapText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelLarge"
                                    emphasized: true
                                    color: followBtn.contentColor
                                    value: lib.artistFollowed ? "Following" : "Follow"
                                }
                            }
                        }
                        // whole album to a playlist
                        IconButton {
                            id: albumAdd
                            readonly property bool can: lib.sheetAlbum && lib.sheetTracks.length > 0
                            size: "s"
                            icon: "playlist_add"
                            color: Qt.alpha(lib.view.ink, 0.14)
                            contentColor: lib.view.ink
                            visible: can
                            onClicked: lib.pickAlbum(albumAdd)
                            Tooltip { text: "Add album to playlist"; keys: "A" }
                        }
                        // your own playlist: name & description
                        IconButton {
                            id: editBtn
                            readonly property bool can: !!lib.sheetPlaylist && lib.sheetPlaylist.mine
                            size: "s"
                            icon: "edit"
                            color: Qt.alpha(lib.view.ink, 0.14)
                            contentColor: lib.view.ink
                            visible: can
                            onClicked: lib.view.plMenu.editDetails(lib.sheetPlaylist, editBtn)
                            Tooltip { text: "Edit playlist details"; keys: "E" }
                        }
                    }
                }
            }
        }
    }

    component ArtistReleaseStrip: Column {
        id: strip
        property string icon: "album"
        property string heading: ""
        property var items: []
        property bool shown: false
        visible: items.length > 0
        spacing: 10

        Row {
            spacing: 8
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                name: strip.icon
                size: 18
                color: lib.view.accent
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                role: "titleMedium"
                emphasized: true
                color: lib.view.ink
                text: strip.heading
            }
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                height: 22
                width: stripCnt.implicitWidth + 14
                radius: height / 2
                color: Qt.alpha(lib.view.ink, 0.10)
                StyledText {
                    id: stripCnt
                    anchors.centerIn: parent
                    role: "labelSmall"
                    emphasized: true
                    color: lib.view.inkDim
                    text: String(strip.items.length)
                }
            }
        }

        ListView {
            width: parent.width
            height: 212
            orientation: ListView.Horizontal
            spacing: 12
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: strip.items
            delegate: Item {
                id: rcard
                required property var modelData
                required property int index
                width: 148
                height: 210
                Appear { shown: strip.shown; delay: 110 + Math.min(rcard.index, 6) * 28 }

                SpringValue {
                    id: rScale
                    target: rHit.pressed ? 0.96 : rHit.containsMouse ? 1.04 : 1.0
                    stiffness: 520
                    ratio: 0.68
                    epsilon: 0.001
                }
                SpringValue {
                    id: rMedPop
                    target: rHit.containsMouse ? 1.0 : 0.0
                    stiffness: 660
                    ratio: 0.64
                    epsilon: 0.002
                }

                Item {
                    id: rArtBox
                    x: 6
                    y: 6
                    width: 136
                    height: 136
                    scale: rScale.value

                    Elevation {
                        anchors.fill: parent
                        radius: Motion.shapeLarge
                        level: rHit.containsMouse ? 4 : 2
                    }
                    ShapeMask {
                        anchors.fill: parent
                        source: rcard.modelData.cover
                        sourceWidth: 280
                        placeholder: Qt.alpha(lib.view.ink, 0.10)
                        shape: lib.coverShape
                    }
                    Item {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.rightMargin: -4
                        anchors.bottomMargin: -4
                        width: 38
                        height: 38
                        scale: rMedPop.value
                        opacity: Math.min(1, rMedPop.value * 1.2)
                        visible: rMedPop.value > 0.01
                        ShapeBadge {
                            anchors.fill: parent
                            shapeRest: "cookie9"
                            shapeActive: "cookie9"
                            calmRest: false
                            ownHover: false
                            color: lib.view.accent
                            Icon {
                                anchors.centerIn: parent
                                name: "play_arrow"
                                filled: true
                                size: 19
                                color: lib.view.textOnAccent
                            }
                        }
                    }
                }

                Column {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 6
                    anchors.rightMargin: 6
                    anchors.top: rArtBox.bottom
                    anchors.topMargin: 10
                    spacing: 2
                    StyledText {
                        width: parent.width
                        role: "labelLarge"
                        emphasized: true
                        jp: true
                        elide: Text.ElideRight
                        color: lib.view.ink
                        text: rcard.modelData.name
                    }
                    StyledText {
                        width: parent.width
                        role: "bodySmall"
                        elide: Text.ElideRight
                        color: lib.view.inkDim
                        text: (rcard.modelData.year ? rcard.modelData.year + " · " : "") + rcard.modelData.total
                            + (rcard.modelData.total === 1 ? " song" : " songs")
                    }
                }

                MouseArea {
                    id: rHit
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: lib.openArtistRelease(rcard.modelData)
                }
            }
        }
    }
}
