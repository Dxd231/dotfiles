pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs

// Spotify Web API side of the in-house client: sign-in, library, search, and telling Spotify what to play.
// scripts/spotify.py is one long-running worker (a JSON line per request and per reply). Playback transport
// (pause, seek, volume, now playing) stays with Soloist; this only browses and starts things on its device.
// The worker runs only while something needs it: signed in and asked (`want`), or mid sign-in. Library lists
// are loaded by `load*()` calls, which the overlay makes on open; `release()` clears them `lingerSec` after it
// closes (the worker stops with them), so a quick reopen finds everything still there.
Singleton {
    id: sp

    readonly property string script: Quickshell.shellDir + "/scripts/spotify.py"
    readonly property string device: "Quickshell"      // the Soloist device name

    // "unknown" until the worker answers, then "signed_out" | "waiting" | "signed_in"
    property string authState: "unknown"
    property string userName: ""
    property string error: ""
    property bool offline: false
    // the sign-in lets this app change playlists; null = not known yet (a sign-in from before it recorded its scopes)
    property var canEdit: null
    // the same for saving to your library (Liked Songs), following artists, and Home's top artists / tracks
    property var canLike: null
    property var canFollow: null
    property var canTop: null
    // raised for one-off calls (sign-in from IPC); the overlay's `open` counts as wanting it too
    property bool want: false
    // the full-screen player (Modules/SpotifyView.qml) is showing
    property bool open: false
    // the monitor it opens on, picked when it opens
    property string screenName: ""
    readonly property bool signedIn: authState === "signed_in"
    // for Health and the panel: "signed_out" | "waiting" | "offline" | "ready"
    readonly property string status: authState === "signed_in" ? (offline ? "offline" : "ready") : authState

    // ---- how long the sign-in lasts ----
    // Spotify ends a sign-in 6 months after it was given (refreshing does not extend it). The worker keeps the
    // date in spotify-login.json, read here without starting the worker; `expired` = Spotify refused it since.
    readonly property real lifetimeDays: 182
    readonly property int warnDays: 12          // the overlay's banner shows the countdown from here
    readonly property int notifyDays: 7         // one notification per sign-in at this point
    property real authorizedAt: 0
    property bool expired: false
    property real now: Date.now()
    // whole days left, -1 when the date isn't known
    readonly property int daysLeft: authorizedAt > 0 ? Math.max(0, Math.ceil(authorizedAt / 86400000 + lifetimeDays - now / 86400000)) : -1
    readonly property bool expiring: authState !== "signed_out" && daysLeft >= 0 && daysLeft <= warnDays
    Timer {
        interval: 3600 * 1000
        repeat: true
        running: sp.authorizedAt > 0
        onTriggered: sp.now = Date.now()
    }
    onDaysLeftChanged: {
        if (daysLeft < 0 || daysLeft > notifyDays || notesData.warnedFor === authorizedAt)
            return;
        notesData.warnedFor = authorizedAt;
        notes.writeAdapter();
        _notify(daysLeft === 0 ? "Spotify sign-in ends today" : "Spotify sign-in ends in " + daysLeft + (daysLeft === 1 ? " day" : " days"),
            "Sign in again to keep the library and search working.");
    }
    onExpiredChanged: {
        // the overlay's banner says it when it is open
        if (expired && !open)
            _notify("Signed out of Spotify", "The sign-in ran out. Sign in again to see the library and search.");
    }
    function _notify(title, body) {
        Quickshell.execDetached(["notify-send", "-a", "Spotify", "-A", "spotify:login=Sign in", title, body]);
    }
    // the notification's action (Notifications.qml); false when it isn't ours
    function handleAction(identifier) {
        if (identifier !== "spotify:login")
            return false;
        want = true;
        login();
        return true;
    }
    FileView {
        id: loginFile
        path: Paths.state + "/spotify-login.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text());
                sp.authorizedAt = d.authorizedAt || 0;
                sp.expired = !!d.expired;
            } catch (e) {}
        }
        onLoadFailed: {
            sp.authorizedAt = 0;
            sp.expired = false;
        }
    }
    // the shell's own note: which sign-in the heads-up went out for
    FileView {
        id: notes
        path: Paths.state + "/spotify-notes.json"
        printErrors: false
        blockLoading: true
        JsonAdapter {
            id: notesData
            property real warnedFor: 0
        }
    }

    property var playlists: []
    property var albums: []
    property var liked: []
    property var recent: []
    property var queueNow: null
    property var queueItems: []
    property var searchResults: ({ tracks: [], albums: [], artists: [] })
    // tracks of the open playlist / album: `next` = where the following page starts (playlists come 100 a page)
    property var detail: ({ uri: "", kind: "", id: "", items: [], loading: false, busy: false, total: 0, next: 0 })
    property bool searching: false

    property int _seq: 0
    property var _pending: ({})
    property var _outbox: []

    // fn(data) on success, errFn(message, code) on failure
    function request(op, args, fn, errFn) {
        // Spotify sometimes loses Soloist's Connect device (it plays on and takes local commands, but the Web API
        // lists no device and won't reach it, even by id): restart it, wait for the device, and send once more
        if (args && args.device && !args.again) {
            const give = errFn;
            errFn = (m, c) => {
                if (c === 404 && /device/i.test(String(m)))
                    sp._revive(() => sp.request(op, Object.assign({}, args, { again: true }), fn, give), () => {
                        if (give) give(m, c);
                    });
                else if (give)
                    give(m, c);
            };
        }
        const id = ++_seq;
        _pending[id] = { fn: fn, errFn: errFn };
        // id and op last: an argument must never stand in for them
        const line = JSON.stringify(Object.assign({}, args || {}, { id: id, op: op })) + "\n";
        if (proc.running && proc.started) {
            proc.write(line);
        } else {
            // the worker is still starting: send once it is up
            _outbox.push(line);
            proc.running = true;
        }
    }

    // the device came back: each waiting request is sent again; or 25 s passed: each fails as it did
    property var _reviveWait: []
    function _revive(again, fail) {
        _reviveWait = _reviveWait.concat([{ again: again, fail: fail }]);
        if (reviveTimer.running)
            return;
        Soloist.restart();
        _reviveTries = 0;
        reviveTimer.start();
    }
    property int _reviveTries: 0
    function _revived(ok) {
        reviveTimer.stop();
        const w = _reviveWait;
        _reviveWait = [];
        for (const r of w)
            ok ? r.again() : r.fail();
    }
    Timer {
        id: reviveTimer
        interval: 1500
        repeat: true
        onTriggered: {
            if (++sp._reviveTries > 16) {
                sp._revived(false);
                return;
            }
            sp.request("devices", {}, d => {
                if (reviveTimer.running && d.items.some(x => x.name === sp.device || x.id === sp.device))
                    sp._revived(true);
            });
        }
    }

    function _fail(msg, code) {
        if (code === 401) {
            authState = "signed_out";
            return;
        }
        error = msg;
        offline = String(msg).indexOf("offline") === 0;
    }
    function _ok() {
        error = "";
        offline = false;
    }

    function login() {
        request("login", {}, d => Qt.openUrlExternally(d.url), (m, c) => sp.error = m);
    }
    function logout() {
        request("logout", {});
        playlists = []; albums = []; liked = []; recent = [];
        queueNow = null; queueItems = [];
        searchResults = { tracks: [], albums: [], artists: [] };
        likedSet = ({});
        followedSet = ({});
        savedAlbums = ({});
        devices = [];
        artist = { uri: "", id: "", name: "", cover: "", genres: [], popular: [], albums: [], singles: [], loading: false, popularLoading: false, albumsLoading: false };
        home = { topArtists: [], topTracks: [], jumpBackIn: [], loading: false, topDenied: false, fetchedAt: 0 };
    }

    // per list ("playlists" | "albums" | "liked" | "recent"): a page is on its way, and how many there are in all
    property var busy: ({})
    property var totals: ({})
    property var nexts: ({})
    function _set(map, k, v) {
        const o = Object.assign({}, sp[map]);
        o[k] = v;
        sp[map] = o;
    }
    // when each list was last fetched from its start (ms)
    property var fetchedAt: ({})
    // offset > 0 appends the next page; `keep` swaps in a fresh first page and keeps the pages loaded after it
    function _list(op, prop, offset, keep) {
        if (busy[prop])
            return;
        _set("busy", prop, true);
        request(op, { limit: 50, offset: offset }, d => {
            sp._ok();
            sp._set("busy", prop, false);
            if (prop === "playlists")
                d.items = sp._counted(d.items);
            if (prop === "liked")
                d.items = sp._likedIn(d.items);
            if (prop === "albums")
                sp._albumsIn(d.items);
            const old = sp[prop];
            let next = d.next !== undefined ? d.next : d.items.length;
            if (offset > 0) {
                // a list that shifted server-side since the last page (a playlist made here) repeats rows: skip those
                const have = new Set(old.map(o => o.uri));
                sp[prop] = old.concat(prop === "recent" ? d.items : d.items.filter(o => !have.has(o.uri)));
            } else if (keep && old.length > d.items.length) {
                const fresh = new Set(d.items.map(o => o.uri));
                const rest = old.slice(d.items.length).filter(o => !fresh.has(o.uri));
                sp[prop] = d.items.concat(rest);
                if (rest.length > 0)
                    next = Math.max(next, sp.nexts[prop] || 0);
            } else {
                sp[prop] = d.items;
            }
            if (offset === 0)
                sp._set("fetchedAt", prop, Date.now());
            sp._set("totals", prop, d.total !== undefined ? d.total : d.items.length);
            // unplayable tracks are dropped by the worker, so the next page starts at its `next`, not at the list's length
            sp._set("nexts", prop, offset > 0 ? (d.next !== undefined ? d.next : sp[prop].length) : next);
            if (prop === "playlists")
                sp._playlistsIn(old);
            // asked for whole: the next page follows on its own (capped, a huge library stays bounded)
            const n = sp.nexts[prop] || 0;
            if (sp._whole[prop] && prop !== "recent" && n > 0 && n < (sp.totals[prop] || 0) && sp[prop].length < sp.wholeCap)
                sp._list(prop, prop, n);
        }, (m, c) => {
            sp._set("busy", prop, false);
            sp._fail(m, c);
        });
    }
    // lists the Music view's Library shows whole: their later pages load one after another in the background
    property var _whole: ({})
    readonly property int wholeCap: 2000
    function loadWhole(prop) {
        _set("_whole", prop, true);
        if (!sp[prop] || sp[prop].length === 0)
            _list(prop, prop, 0);
        else
            loadMore(prop);
    }
    function loadPlaylists() { _list("playlists", "playlists", 0); }
    function loadAlbums() { _list("albums", "albums", 0); }
    function loadLiked() { _list("liked", "liked", 0); }
    function loadRecent() { _list("recent", "recent", 0); }
    // the next page of a list, if it has one (recently played is one page)
    function loadMore(prop) {
        const next = nexts[prop] || 0;
        if (prop === "recent" || next === 0 || next >= (totals[prop] || 0))
            return;
        _list(prop, prop, next);
    }
    function load(prop) {
        _list(prop, prop, 0);
    }
    // your playlists change elsewhere too (the phone, a collaborator): fetch them again, keeping what is shown meanwhile;
    // `minAge` (ms) skips it when the last fetch is that fresh
    function refreshPlaylists(minAge) {
        if (!signedIn || playlists.length === 0 || Date.now() - (fetchedAt.playlists || 0) < (minAge || 0))
            return;
        _list("playlists", "playlists", 0, true);
    }
    // fresh playlists arrived: the open one's track list follows if it changed (its snapshot moved)
    function _playlistsIn(old) {
        if (detail.kind !== "playlist" || detail.loading || _editBusy)
            return;
        const was = old.find(p => p.uri === detail.uri);
        const now = playlists.find(p => p.uri === detail.uri);
        if (now && (!was || was.snap !== now.snap))
            refreshDetail();
    }
    function loadQueue() {
        request("queue", {}, d => {
            sp._ok();
            sp.queueNow = d.now;
            sp.queueItems = d.items;
        }, sp._fail);
    }
    // tracks of a playlist ("playlist") or album ("album"), or an artist's albums ("artist"); `uri` names the one shown
    function openDetail(kind, id, uri) {
        detail = { uri: uri, kind: kind, id: id, items: [], loading: true, busy: true, total: 0, next: 0 };
        _detailPages(++_detailGen, 0, [], 0);
    }
    // the open list again from its start, as far as it was loaded (to its new end if it was all there);
    // the old rows stay until the new ones are in
    function refreshDetail() {
        const d = detail;
        if (!d.uri || d.kind === "artist")
            return;
        _set("detail", "busy", true);
        _detailPages(++_detailGen, 0, [], d.next >= d.total ? Infinity : d.next);
    }
    // the playlist's next page (the sheet scrolled to its end)
    function loadDetailMore() {
        const d = detail;
        if (d.busy || d.kind !== "playlist" || d.next <= 0 || d.next >= d.total)
            return;
        _set("detail", "busy", true);
        _detailPages(_detailGen, d.next, d.items, 0);
    }
    // a newer open or refresh makes an older chain of pages stop
    property int _detailGen: 0
    // pages from `offset` on, after `acc`, until `until` tracks (by playlist position) are in, or just one page
    function _detailPages(gen, offset, acc, until) {
        const d0 = detail;
        const op = d0.kind === "album" ? "album_tracks" : d0.kind === "artist" ? "artist_albums" : "playlist_items";
        request(op, { target: d0.id, offset: offset }, d => {
            if (gen !== sp._detailGen || sp.detail.uri !== d0.uri)
                return;
            const items = acc.concat(d.items);
            const total = d.total !== undefined ? d.total : items.length;
            // only playlists page (albums and an artist's albums come whole)
            const next = d0.kind === "playlist" && d.next !== undefined ? d.next : total;
            if (next < until && next < total && next > offset) {
                sp._detailPages(gen, next, items, until);
                return;
            }
            sp.detail = { uri: d0.uri, kind: d0.kind, id: d0.id, items: items, loading: false, busy: false, total: total, next: next };
            // the track list is read fresh, while the playlists list lags a write by seconds: its count wins
            const e = sp._expect[d0.uri];
            if (d0.kind === "playlist" && !(e && Date.now() < e.until && total !== e.total)
                    && sp.playlists.some(p => p.uri === d0.uri && p.total !== total))
                sp.playlists = sp.playlists.map(p => p.uri === d0.uri ? Object.assign({}, p, { total: total }) : p);
        }, (m, c) => {
            if (gen !== sp._detailGen)
                return;
            sp.detail = Object.assign({}, sp.detail, { loading: false, busy: false });
            sp._fail(m, c);
        });
    }
    // only the newest question may answer (replies can arrive out of order while typing)
    property int _searchSeq: 0
    function search(q) {
        const seq = ++_searchSeq;
        if (!q.trim()) {
            searching = false;
            searchResults = { tracks: [], albums: [], artists: [] };
            return;
        }
        searching = true;
        request("search", { q: q }, d => {
            if (seq !== sp._searchSeq)
                return;
            sp.searching = false;
            sp._ok();
            sp.searchResults = d;
        }, (m, c) => {
            if (seq !== sp._searchSeq)
                return;
            sp.searching = false;
            sp._fail(m, c);
        });
    }

    // a context (album / playlist uri) from a track index or uri, or a plain list of track uris.
    // Soloist often drops a playlist started at an offset: it loads the track, buffers ~0.3 s, then goes idle
    // with no context (tracks it hasn't played before, mostly far down; the API still says 204). A plain uri
    // list always plays, so `fallback` (uris from that track on) is played if it goes idle within a few seconds.
    property var _fallback: null
    function playContext(uri, offset, fallback) {
        sp._fallback = fallback && fallback.length ? { uris: fallback, until: Date.now() + 5000 } : null;
        request("play", { context: uri, offset: offset, device: device }, sp._ok, sp._fail);
    }
    function playUris(uris, offset) {
        sp._fallback = null;
        request("play", { uris: uris, offset: offset, device: device }, sp._ok, sp._fail);
    }
    Connections {
        target: Soloist
        function onTrackUriChanged() {
            const f = sp._fallback;
            if (!f || Soloist.trackUri !== "")
                return;
            if (Date.now() < f.until)
                sp.playUris(f.uris, 0);
            sp._fallback = null;
        }
    }
    function addToQueue(uri) {
        request("queue_add", { uri: uri, device: device }, () => sp.loadQueue(), sp._fail);
    }
    // add tracks to one of your playlists: fn({added, dupes}); tracks already in it are left out unless `force`
    function addToPlaylist(pl, uris, force, fn, errFn) {
        request("playlist_add", { target: pl.id, uris: uris, force: !!force }, d => {
            sp._ok();
            if (d.added > 0)
                sp._grew(pl.uri, d.added);
            if (fn) fn(d);
        }, (m, c) => sp._editFail(m, c, errFn));
    }
    // a new private playlist with these tracks in it: fn(playlist)
    function createPlaylist(name, uris, fn, errFn) {
        request("playlist_create", { name: name, uris: uris }, d => {
            sp._ok();
            sp.playlists = [d].concat(sp.playlists);
            sp._set("totals", "playlists", (sp.totals.playlists || 0) + 1);
            // it sits first on Spotify too, so the next page starts one further on
            if (sp.nexts.playlists)
                sp._set("nexts", "playlists", sp.nexts.playlists + 1);
            // owner and the cover mosaic come with the next fetch; its count is kept over a list that still says 0
            sp._grew(d.uri, 0);
            if (d.total > 0)
                sp._set("_expect", d.uri, { total: d.total, until: Date.now() + 60000 });
            if (fn) fn(d);
        }, (m, c) => sp._editFail(m, c, errFn));
    }
    // ---- editing your playlists ----
    // The open sheet changes at once; the worker answers each request on its own thread, so edits go out one at a
    // time, in order (two quick Alt+↓ must reach Spotify in the order pressed). Once they have all landed the sheet
    // is read again. Positions (`pos`) count the greyed-out tracks the sheet hides, as Spotify's do.
    // Emitted just before `detail` changes, so the sheet's index rows follow the same edit (remove / insert / move);
    // "gone": the open playlist was deleted.
    signal detailEdit(string kind, int from, int to)
    property var _edits: []
    property bool _editing: false
    readonly property bool _editBusy: _editing || _edits.length > 0
    function _edit(op, args, ok, fail) {
        _edits = _edits.concat([{ op: op, args: args, ok: ok, fail: fail }]);
        _nextEdit();
    }
    function _nextEdit() {
        if (_editing || _edits.length === 0)
            return;
        const e = _edits[0];
        _edits = _edits.slice(1);
        _editing = true;
        request(e.op, e.args, d => {
            sp._editing = false;
            sp._ok();
            if (e.ok) e.ok(d);
            sp._nextEdit();
            if (!sp._editBusy)
                editSettleTimer.restart();
        }, (m, c) => {
            sp._editing = false;
            if (e.fail) e.fail(m, c);
            sp._nextEdit();
            if (!sp._editBusy)
                editSettleTimer.restart();
        });
    }
    // after the last edit: the sheet and the counts from Spotify again (an edit that failed is undone this way too)
    Timer {
        id: editSettleTimer
        interval: 1500
        onTriggered: {
            if (sp._editBusy)
                return;
            if (sp.detail.kind === "playlist")
                sp.refreshDetail();
            sp.refreshPlaylists(0);
        }
    }
    function _recount(uri, total) {
        playlists = playlists.map(p => p.uri === uri ? Object.assign({}, p, { total: total }) : p);
        _set("_expect", uri, { total: total, until: Date.now() + 60000 });
    }
    function _editLost(uri, m, c, errFn) {
        _set("_expect", uri, { total: -1, until: 0 });
        _editFail(m, c, errFn);
    }
    // take the track at `index` of the open playlist out (Spotify takes every copy of it): fn(track, copies)
    function removeFromPlaylist(pl, index, fn, errFn) {
        const d = detail;
        const t = d.items[index];
        if (!t || d.uri !== pl.uri || d.kind !== "playlist")
            return;
        const gone = d.items.filter(x => x.uri === t.uri);
        const below = p => gone.filter(g => g.pos < p).length;
        for (let i = d.items.length - 1; i >= 0; i--)
            if (d.items[i].uri === t.uri)
                detailEdit("remove", i, i);
        const items = d.items.filter(x => x.uri !== t.uri).map(x => Object.assign({}, x, { pos: x.pos - below(x.pos) }));
        detail = Object.assign({}, d, { items: items, total: d.total - gone.length, next: d.next - below(d.next) });
        _recount(pl.uri, detail.total);
        _edit("playlist_remove", { target: pl.id, uris: [t.uri] }, () => {
            if (fn) fn(t, gone.length);
        }, (m, c) => sp._editLost(pl.uri, m, c, errFn));
    }
    // put a track back at playlist position `pos` (Undo)
    function insertIntoPlaylist(pl, t, pos, fn, errFn) {
        const d = detail;
        if (d.uri === pl.uri && d.kind === "playlist") {
            let i = d.items.findIndex(x => x.pos >= pos);
            if (i < 0)
                i = d.items.length;
            // past the loaded pages it comes with them
            if (i < d.items.length || d.next >= d.total) {
                detailEdit("insert", i, i);
                const items = d.items.map(x => x.pos >= pos ? Object.assign({}, x, { pos: x.pos + 1 }) : x);
                items.splice(i, 0, Object.assign({}, t, { pos: pos }));
                detail = Object.assign({}, d, { items: items, total: d.total + 1, next: d.next + (pos <= d.next ? 1 : 0) });
            }
        }
        const p = playlists.find(q => q.uri === pl.uri);
        if (p)
            _recount(pl.uri, p.total + 1);
        _edit("playlist_insert", { target: pl.id, uris: [t.uri], position: pos }, () => {
            if (fn) fn();
        }, (m, c) => sp._editLost(pl.uri, m, c, errFn));
    }
    // move the open playlist's track at `from` to `to` (sheet indexes)
    function moveInPlaylist(pl, from, to, errFn) {
        const d = detail;
        const n = d.items.length;
        if (d.uri !== pl.uri || d.kind !== "playlist" || from === to || from < 0 || to < 0 || from >= n || to >= n)
            return;
        const a = d.items[from].pos, b = d.items[to].pos;
        let before;
        let items;
        if (to > from) {
            // lands where `to` was; everything between moves up one
            before = b + 1;
            items = d.items.map(x => x.pos > a && x.pos <= b ? Object.assign({}, x, { pos: x.pos - 1 }) : x);
        } else {
            before = b;
            items = d.items.map(x => x.pos >= b && x.pos < a ? Object.assign({}, x, { pos: x.pos + 1 }) : x);
        }
        const moved = Object.assign({}, items[from], { pos: b });
        items.splice(from, 1);
        items.splice(to, 0, moved);
        detailEdit("move", from, to);
        detail = Object.assign({}, d, { items: items });
        _edit("playlist_move", { target: pl.id, start: a, before: before }, null, (m, c) => sp._editLost(pl.uri, m, c, errFn));
    }
    // rename / describe one of your playlists
    function editPlaylist(pl, name, desc, fn, errFn) {
        const was = playlists.find(p => p.uri === pl.uri);
        playlists = playlists.map(p => p.uri === pl.uri ? Object.assign({}, p, { name: name, desc: desc }) : p);
        _edit("playlist_details", { target: pl.id, name: name, description: desc }, () => {
            if (fn) fn();
        }, (m, c) => {
            if (was)
                sp.playlists = sp.playlists.map(p => p.uri === pl.uri ? was : p);
            sp._editFail(m, c, errFn);
        });
    }
    // delete one of your playlists (or leave someone else's): it goes from your library; `restorePlaylist` brings it back
    function deletePlaylist(pl, fn, errFn) {
        const i = playlists.findIndex(p => p.uri === pl.uri);
        const was = i >= 0 ? playlists[i] : null;
        if (detail.uri === pl.uri)
            detailEdit("gone", 0, 0);
        playlists = playlists.filter(p => p.uri !== pl.uri);
        if (was) {
            _set("totals", "playlists", Math.max(0, (totals.playlists || 0) - 1));
            if (nexts.playlists)
                _set("nexts", "playlists", Math.max(0, nexts.playlists - 1));
        }
        _edit("playlist_delete", { uri: pl.uri }, () => {
            if (fn) fn(was, i);
        }, (m, c) => {
            sp.refreshPlaylists(0);
            sp._editFail(m, c, errFn);
        });
    }
    function restorePlaylist(was, at, fn, errFn) {
        if (!was)
            return;
        const list = playlists.filter(p => p.uri !== was.uri);
        list.splice(Math.max(0, Math.min(at, list.length)), 0, was);
        playlists = list;
        _set("totals", "playlists", (totals.playlists || 0) + 1);
        if (nexts.playlists)
            _set("nexts", "playlists", nexts.playlists + 1);
        _edit("library_save", { uris: [was.uri] }, () => {
            if (fn) fn();
        }, (m, c) => {
            sp.refreshPlaylists(0);
            sp._editFail(m, c, errFn);
        });
    }

    // a 403 on a write is the old sign-in's missing playlist scopes
    function _editFail(m, c, errFn) {
        if (c === 403)
            canEdit = false;
        else
            _fail(m, c);
        if (errFn) errFn(m, c);
    }
    // a playlist got songs: its count goes up now; a moment later (reads lag a write a little) its open track list
    // and the playlists (new count, cover, snapshot) are fetched again
    function _grew(uri, n) {
        playlists = playlists.map(p => p.uri === uri ? Object.assign({}, p, { total: p.total + n }) : p);
        const p = playlists.find(q => q.uri === uri);
        if (p && n > 0)
            _set("_expect", uri, { total: p.total, until: Date.now() + 60000 });
        _grewUri = uri;
        grewTimer.restart();
        grewLateTimer.restart();
    }
    property string _grewUri: ""
    // counts raised here after an add, kept over a playlists list that still has the old one (it lags writes by
    // seconds) until it catches up or a minute passes
    property var _expect: ({})
    function _counted(items) {
        const now = Date.now();
        let left = false;
        const out = items.map(p => {
            const e = _expect[p.uri];
            if (!e || now > e.until || p.total === e.total)
                return p;
            left = true;
            return Object.assign({}, p, { total: e.total });
        });
        if (!left && Object.keys(_expect).length > 0)
            _expect = {};
        return out;
    }
    Timer {
        id: grewTimer
        interval: 1500
        onTriggered: {
            if (sp.detail.uri === sp._grewUri && !sp._editBusy)
                sp.refreshDetail();
            sp.refreshPlaylists(0);
        }
    }
    // the playlists list can still show the old count and cover at 1.5 s: ask once more when it has caught up
    Timer {
        id: grewLateTimer
        interval: 10000
        onTriggered: sp.refreshPlaylists(0)
    }
    // while the player is open, playlists edited elsewhere show up within a minute; opening it refreshes them too
    Timer {
        interval: 60000
        repeat: true
        running: sp.open && sp.signedIn
        onTriggered: sp.refreshPlaylists(30000)
    }
    // ---- Liked Songs ----
    // uri -> true / false, as far as asked (`checkLiked`) or changed here; kept across closes (it's small)
    property var likedSet: ({})
    property var _likeAsk: []
    // ask which of `uris` are liked; calls within a moment go out together
    function checkLiked(uris) {
        if (!signedIn)
            return;
        const fresh = (uris || []).filter(u => u && u.indexOf("spotify:track:") === 0 && likedSet[u] === undefined
            && _likeAsk.indexOf(u) < 0);
        if (fresh.length === 0)
            return;
        _likeAsk = _likeAsk.concat(fresh);
        likeAskTimer.restart();
    }
    Timer {
        id: likeAskTimer
        interval: 250
        onTriggered: {
            const ask = sp._likeAsk.slice(0, 200);
            sp._likeAsk = sp._likeAsk.slice(200);
            if (sp._likeAsk.length > 0)
                restart();
            sp.request("library_contains", { uris: ask }, d => {
                sp.likedSet = Object.assign({}, sp.likedSet, d.saved);
            }, () => {});
        }
    }
    // the playing song is always known
    Connections {
        target: Soloist
        function onTrackUriChanged() {
            if (Soloist.trackUri !== "")
                sp.checkLiked([Soloist.trackUri]);
        }
    }
    onSignedInChanged: if (signedIn && Soloist.trackUri !== "") checkLiked([Soloist.trackUri])
    // save (`on`) or remove a track; `track` is a row object ({uri, name, artist, cover, ms, ...}) or a bare uri.
    // The heart and Liked follow at once; a failure puts them back. fn() / errFn(message, code) as usual.
    function setLiked(track, on, fn, errFn) {
        const uri = typeof track === "string" ? track : track && track.uri;
        if (!uri)
            return;
        const t = _trackOf(uri) || (typeof track === "string" ? { uri: uri } : track);
        const was = likedSet[t.uri];
        _likedLocal(t, on);
        request(on ? "library_save" : "library_remove", { uris: [t.uri] }, () => {
            sp._ok();
            likedLateTimer.restart();
            if (fn) fn();
        }, (m, c) => {
            sp._likedLocal(t, !!was);
            if (c === 403)
                sp.canLike = false;
            else
                sp._fail(m, c);
            if (errFn) errFn(m, c);
        });
    }
    // a full track row (as the worker sends them) for a uri, from whichever list has it
    function _trackOf(uri) {
        const lists = [recent, detail.items || [], searchResults.tracks || [], queueItems, liked,
            artist.popular || [], home.topTracks || []];
        for (const l of lists) {
            const t = l.find(x => x && x.uri === uri && x.artist !== undefined);
            if (t)
                return t;
        }
        return queueNow && queueNow.uri === uri ? queueNow : null;
    }
    // uri -> until (ms): removed here, so a Liked read that still lags the write leaves it out
    property var _unliked: ({})
    function _likedIn(items) {
        const now = Date.now();
        const out = items.filter(x => !(_unliked[x.uri] > now));
        const ls = Object.assign({}, likedSet);
        out.forEach(x => ls[x.uri] = true);
        likedSet = ls;
        return out;
    }
    function _likedLocal(t, on) {
        _set("likedSet", t.uri, on);
        _set("_unliked", t.uri, on ? 0 : Date.now() + 60000);
        const has = liked.some(x => x.uri === t.uri);
        if (on && !has && t.artist !== undefined && fetchedAt.liked) {
            liked = [t].concat(liked);
            _set("totals", "liked", (totals.liked || 0) + 1);
            if (nexts.liked)
                _set("nexts", "liked", nexts.liked + 1);
        } else if (!on && has) {
            liked = liked.filter(x => x.uri !== t.uri);
            _set("totals", "liked", Math.max(0, (totals.liked || 0) - 1));
            if (nexts.liked)
                _set("nexts", "liked", Math.max(0, nexts.liked - 1));
        }
    }
    // a bare-uri like (from the Now page) has no row to show yet: the first page comes again once the write has landed
    Timer {
        id: likedLateTimer
        interval: 1500
        onTriggered: if (sp.fetchedAt.liked) sp._list("liked", "liked", 0, true)
    }

    // ---- Artist page + Follow ----
    // uri -> true / false for saved albums (unified /me/library endpoints)
    property var savedAlbums: ({})
    function _albumsIn(items) {
        if (!items || items.length === 0)
            return;
        const sa = Object.assign({}, savedAlbums);
        for (const a of items)
            if (a && a.uri)
                sa[a.uri] = true;
        savedAlbums = sa;
    }
    function checkAlbumSaved(uris) {
        if (!signedIn)
            return;
        const fresh = (uris || []).filter(u => u && u.indexOf("spotify:album:") === 0 && savedAlbums[u] === undefined);
        if (fresh.length === 0)
            return;
        request("library_contains", { uris: fresh }, d => {
            sp.savedAlbums = Object.assign({}, sp.savedAlbums, d.saved);
        }, () => {});
    }
    function setAlbumSaved(album, on, fn, errFn) {
        const uri = typeof album === "string" ? album : album && album.uri;
        if (!uri || uri.indexOf("spotify:album:") !== 0)
            return;
        const was = savedAlbums[uri];
        _set("savedAlbums", uri, !!on);
        const has = albums.some(a => a.uri === uri);
        if (on && !has && typeof album === "object" && album.name && fetchedAt.albums) {
            albums = [album].concat(albums);
            _set("totals", "albums", (totals.albums || 0) + 1);
            if (nexts.albums)
                _set("nexts", "albums", nexts.albums + 1);
        } else if (!on && has) {
            albums = albums.filter(a => a.uri !== uri);
            _set("totals", "albums", Math.max(0, (totals.albums || 0) - 1));
            if (nexts.albums)
                _set("nexts", "albums", Math.max(0, nexts.albums - 1));
        }
        request(on ? "library_save" : "library_remove", { uris: [uri] }, () => {
            sp._ok();
            if (fn) fn();
        }, (m, c) => {
            sp._set("savedAlbums", uri, !!was);
            if (sp.fetchedAt.albums)
                sp._list("albums", "albums", 0, true);
            if (c === 403)
                sp.canLike = false;
            else
                sp._fail(m, c);
            if (errFn) errFn(m, c);
        });
    }

    // uri -> true / false for followed artists (uses Feb 2026 unified /me/library endpoints)
    property var followedSet: ({})
    function checkFollowed(uris) {
        if (!signedIn)
            return;
        const fresh = (uris || []).filter(u => u && u.indexOf("spotify:artist:") === 0 && followedSet[u] === undefined);
        if (fresh.length === 0)
            return;
        request("library_contains", { uris: fresh }, d => {
            sp.followedSet = Object.assign({}, sp.followedSet, d.saved);
        }, () => {});
    }
    function setFollowed(uri, on, fn, errFn) {
        if (!uri || uri.indexOf("spotify:artist:") !== 0)
            return;
        const was = followedSet[uri];
        _set("followedSet", uri, on);
        request(on ? "library_save" : "library_remove", { uris: [uri] }, () => {
            sp._ok();
            if (fn) fn();
        }, (m, c) => {
            sp._set("followedSet", uri, !!was);
            if (c === 403)
                sp.canFollow = false;
            else
                sp._fail(m, c);
            if (errFn) errFn(m, c);
        });
    }

    property var artist: ({ uri: "", id: "", name: "", cover: "", genres: [], popular: [], albums: [], singles: [],
                            loading: false, popularLoading: false, albumsLoading: false })
    property int _artistGen: 0
    function openArtist(id, uri, name, cover) {
        const aid = id || (uri && uri.indexOf("spotify:artist:") === 0 ? uri.slice(15) : "");
        const auri = uri || (aid ? "spotify:artist:" + aid : "");
        if (!aid)
            return;
        const gen = ++_artistGen;
        artist = { uri: auri, id: aid, name: name || "", cover: cover || "", genres: [], popular: [], albums: [], singles: [],
                   loading: true, popularLoading: true, albumsLoading: true };
        checkFollowed([auri]);

        function fetchPopular(artistName) {
            if (!artistName) {
                if (gen === sp._artistGen)
                    sp.artist = Object.assign({}, sp.artist, { popularLoading: false });
                return;
            }
            sp.request("artist_popular", { target: aid, name: artistName }, d => {
                if (gen !== sp._artistGen)
                    return;
                sp._ok();
                const items = d.items || [];
                sp.artist = Object.assign({}, sp.artist, { popular: items, popularLoading: false });
                sp.checkLiked(items.map(t => t.uri));
            }, (m, c) => {
                if (gen !== sp._artistGen)
                    return;
                sp.artist = Object.assign({}, sp.artist, { popularLoading: false });
                sp._fail(m, c);
            });
        }

        if (name)
            fetchPopular(name);

        request("artist", { target: aid }, d => {
            if (gen !== sp._artistGen)
                return;
            sp._ok();
            const resolvedName = d.name || sp.artist.name;
            sp.artist = Object.assign({}, sp.artist, {
                name: resolvedName,
                cover: d.cover || sp.artist.cover,
                genres: d.genres || [],
                loading: false
            });
            if (!name)
                fetchPopular(resolvedName);
        }, (m, c) => {
            if (gen !== sp._artistGen)
                return;
            sp.artist = Object.assign({}, sp.artist, { loading: false });
            if (!name)
                sp.artist = Object.assign({}, sp.artist, { popularLoading: false });
            sp._fail(m, c);
        });

        request("artist_albums", { target: aid }, d => {
            if (gen !== sp._artistGen)
                return;
            sp._ok();
            const all = d.items || [];
            const albums = all.filter(x => x.group !== "single");
            const singles = all.filter(x => x.group === "single");
            sp.artist = Object.assign({}, sp.artist, { albums: albums, singles: singles, albumsLoading: false });
        }, (m, c) => {
            if (gen !== sp._artistGen)
                return;
            sp.artist = Object.assign({}, sp.artist, { albumsLoading: false });
            sp._fail(m, c);
        });
    }

    // ---- Home page (Jump back in, Top artists, On repeat, Recently played) ----
    property var home: ({ topArtists: [], topTracks: [], jumpBackIn: [], loading: false, topDenied: false, fetchedAt: 0 })
    property int _homeGen: 0
    readonly property int homeRefreshMs: 600000
    function loadHome(force) {
        if (!signedIn)
            return;
        if (!force && home.fetchedAt > 0 && Date.now() - home.fetchedAt < homeRefreshMs)
            return;
        const gen = ++_homeGen;
        home = Object.assign({}, home, { loading: true });
        let left = 3;
        function step() {
            if (gen !== sp._homeGen)
                return;
            if (--left <= 0)
                sp.home = Object.assign({}, sp.home, { loading: false, fetchedAt: Date.now() });
        }

        request("top", { type: "artists", range: "short_term", limit: 12 }, d => {
            if (gen !== sp._homeGen)
                return;
            sp._ok();
            sp.home = Object.assign({}, sp.home, { topArtists: d.items || [], topDenied: false });
            step();
        }, (m, c) => {
            if (gen !== sp._homeGen)
                return;
            if (c === 403) {
                sp.canTop = false;
                sp.home = Object.assign({}, sp.home, { topDenied: true });
            } else {
                sp._fail(m, c);
            }
            step();
        });

        request("top", { type: "tracks", range: "short_term", limit: 10 }, d => {
            if (gen !== sp._homeGen)
                return;
            sp._ok();
            const items = d.items || [];
            sp.home = Object.assign({}, sp.home, { topTracks: items, topDenied: false });
            sp.checkLiked(items.map(t => t.uri));
            step();
        }, (m, c) => {
            if (gen !== sp._homeGen)
                return;
            if (c === 403) {
                sp.canTop = false;
                sp.home = Object.assign({}, sp.home, { topDenied: true });
            } else {
                sp._fail(m, c);
            }
            step();
        });

        request("recent", { limit: 50, offset: 0 }, d => {
            if (gen !== sp._homeGen)
                return;
            sp._ok();
            const items = d.items || [];
            sp.recent = items;
            sp._set("fetchedAt", "recent", Date.now());
            sp._set("totals", "recent", items.length);
            sp._set("nexts", "recent", items.length);
            sp.checkLiked(items.slice(0, 10).map(t => t.uri));

            const ctxUris = (d.contexts || []).filter(u =>
                u && (u.indexOf("spotify:playlist:") === 0 || u.indexOf("spotify:album:") === 0 || u.indexOf("spotify:artist:") === 0)
            ).slice(0, 8);
            const ctxAlbums = d.contextAlbums || {};
            const known = {};
            const missing = [];
            for (const u of ctxUris) {
                if (ctxAlbums[u]) {
                    const al = ctxAlbums[u];
                    known[u] = Object.assign({}, al, { kind: "album", readable: true,
                        sub: al.artist + (al.year ? " · " + al.year : "") });
                    continue;
                }
                const pl = sp.playlists.find(p => p.uri === u);
                if (pl) {
                    known[u] = Object.assign({}, pl, { kind: "playlist", sub: pl.owner });
                    continue;
                }
                const al = sp.albums.find(a => a.uri === u);
                if (al) {
                    known[u] = Object.assign({}, al, { kind: "album", readable: true,
                        sub: al.artist + (al.year ? " · " + al.year : "") });
                    continue;
                }
                missing.push(u);
            }
            const applyJump = extra => {
                if (gen !== sp._homeGen)
                    return;
                const map = Object.assign({}, known, extra || {});
                const cards = ctxUris.map(u => map[u]).filter(x => !!x);
                sp.home = Object.assign({}, sp.home, { jumpBackIn: cards });
            };
            if (missing.length > 0) {
                applyJump(null);
                sp.request("resolve_contexts", { uris: missing }, r => {
                    applyJump(r.items || {});
                    step();
                }, () => step());
            } else {
                applyJump(null);
                step();
            }
        }, (m, c) => {
            if (gen !== sp._homeGen)
                return;
            sp._fail(m, c);
            step();
        });
    }

    // ---- Connect devices + context resolution ----
    property var devices: []
    property bool devicesLoading: false
    function loadDevices() {
        if (!signedIn)
            return;
        devicesLoading = true;
        request("devices", {}, d => {
            sp.devicesLoading = false;
            sp._ok();
            sp.devices = d.items || [];
        }, (m, c) => {
            sp.devicesLoading = false;
            sp._fail(m, c);
        });
    }
    function transferTo(deviceId, play, fn, errFn) {
        if (!deviceId)
            return;
        request("transfer", { device: deviceId, play: play !== false }, () => {
            sp._ok();
            sp.devices = sp.devices.map(d => Object.assign({}, d, { active: d.id === deviceId || d.name === deviceId }));
            if (fn) fn();
        }, (m, c) => {
            sp._fail(m, c);
            if (errFn) errFn(m, c);
        });
    }
    function transferHere() {
        transferTo(device, true);
    }

    // resolve a single playlist/album/artist URI (e.g. clicking the context pill on Now Playing) and pass its card object to fn(item)
    function resolveContext(uri, fallbackName, fn) {
        if (!uri || !fn)
            return;
        const parts = uri.split(":");
        if (parts.length < 3 || parts[0] !== "spotify")
            return;
        const kind = parts[1], sid = parts[2];
        if (kind === "playlist") {
            const p = playlists.find(x => x.uri === uri);
            if (p) {
                fn({ uri: p.uri, sid: p.id, name: p.name, sub: (p.owner ? p.owner + " · " : "") + p.total + (p.total === 1 ? " song" : " songs"),
                     cover: p.cover || "", kind: "playlist", readable: p.readable !== false });
                return;
            }
        } else if (kind === "album") {
            const a = albums.find(x => x.uri === uri);
            if (a) {
                fn({ uri: a.uri, sid: a.id, name: a.name, sub: a.artist + (a.year ? " · " + a.year : ""),
                     cover: a.cover || "", kind: "album", readable: true });
                return;
            }
        }
        if (!signedIn) {
            fn({ uri: uri, sid: sid, name: fallbackName || "", sub: "", cover: "", kind: kind, readable: true });
            return;
        }
        request("resolve_contexts", { uris: [uri] }, d => {
            const r = d && d.items ? d.items[uri] : null;
            if (r) {
                fn({ uri: r.uri || uri, sid: r.id || sid, name: r.name || fallbackName || "",
                     sub: r.sub || r.owner || r.artist || "", cover: r.cover || "",
                     kind: r.kind || kind, readable: r.readable !== false });
            } else {
                fn({ uri: uri, sid: sid, name: fallbackName || "", sub: "", cover: "", kind: kind, readable: true });
            }
        }, () => {
            fn({ uri: uri, sid: sid, name: fallbackName || "", sub: "", cover: "", kind: kind, readable: true });
        });
    }

    function show() {
        const m = Hyprland.focusedMonitor;
        screenName = m ? m.name : "";
        open = true;
    }
    // after a close the lists and the worker stay this long, then go
    property int lingerSec: 120
    property bool _linger: false
    onOpenChanged: {
        if (open) {
            lingerTimer.stop();
            _linger = true;
            refreshPlaylists(10000);
        } else {
            lingerTimer.restart();
        }
    }
    Timer {
        id: lingerTimer
        interval: sp.lingerSec * 1000
        onTriggered: {
            sp._linger = false;
            sp.release();
        }
    }

    // drop the heavy lists once the overlay has been closed a while
    function release() {
        playlists = []; albums = []; liked = []; recent = [];
        totals = ({});
        nexts = ({});
        queueNow = null; queueItems = [];
        searchResults = { tracks: [], albums: [], artists: [] };
        detail = { uri: "", kind: "", id: "", items: [], loading: false, busy: false, total: 0, next: 0 };
        artist = { uri: "", id: "", name: "", cover: "", genres: [], popular: [], albums: [], singles: [], loading: false, popularLoading: false, albumsLoading: false };
        home = { topArtists: [], topTracks: [], jumpBackIn: [], loading: false, topDenied: false, fetchedAt: 0 };
        devices = [];
        fetchedAt = ({});
    }

    Process {
        id: proc
        command: ["python3", "-I", sp.script]
        stdinEnabled: true
        property bool started: false
        onStarted: {
            started = true;
            sp._outbox.forEach(l => write(l));
            sp._outbox = [];
        }
        // keep the worker only while wanted (the overlay open or just closed), or while a sign-in is pending
        running: sp.want || sp.open || sp._linger || sp.authState === "waiting"
        stdout: SplitParser {
            onRead: line => {
                let m;
                try { m = JSON.parse(line); } catch (e) { return; }
                if (m.event === "auth") {
                    sp.authState = m.state;
                    if (m.canEdit !== undefined)
                        sp.canEdit = m.canEdit;
                    if (m.canLike !== undefined)
                        sp.canLike = m.canLike;
                    if (m.canFollow !== undefined)
                        sp.canFollow = m.canFollow;
                    if (m.canTop !== undefined)
                        sp.canTop = m.canTop;
                    loginFile.reload();
                    if (m.name !== undefined && m.name !== "")
                        sp.userName = m.name;
                    if (m.state === "signed_in" && sp.userName === "")
                        sp.request("status", {}, d => sp.userName = d.name, sp._fail);
                    return;
                }
                const p = sp._pending[m.id];
                if (!p)
                    return;
                delete sp._pending[m.id];
                if (m.ok) {
                    if (p.fn) p.fn(m.data);
                } else if (p.errFn) {
                    p.errFn(m.error, m.code);
                } else {
                    sp._fail(m.error, m.code);
                }
            }
        }
        onRunningChanged: {
            if (!running) {
                // requests that were in flight will not be answered
                started = false;
                sp._outbox = [];
                sp._pending = ({});
                sp.busy = ({});
                sp.searching = false;
                if (sp.detail.loading)
                    sp.detail = { uri: sp.detail.uri, items: [], loading: false };
                if (sp.artist.loading || sp.artist.popularLoading || sp.artist.albumsLoading)
                    sp.artist = Object.assign({}, sp.artist, { loading: false, popularLoading: false, albumsLoading: false });
                if (sp.home.loading)
                    sp.home = Object.assign({}, sp.home, { loading: false });
            }
        }
    }

    // ---- the cover's colours (the player's accents) ----
    // Kept here, not in the lazy SpotifyView, so they follow every song switch while the player is closed or
    // freed, and it opens in the right colours. One small curl + a 64 px quantize per song.
    readonly property string artUrl: Soloist.player.trackArtUrl ?? ""
    function artNameOf(url) { return url.split("/").pop().replace(/[^A-Za-z0-9]/g, ""); }
    property string artFile: ""
    onArtUrlChanged: fetchCover()
    Component.onCompleted: fetchCover()
    function fetchCover() {
        const name = artNameOf(artUrl);
        if (name === "")
            return;
        fetchArt.want = name;
        fetchArt.exec({
            command: ["sh", "-c", 'f="$1/$2.jpg"; mkdir -p "$1" || exit 1; '
                + 'if [ ! -s "$f" ]; then curl -sfL --max-time 15 -o "$f.part" "$3" && mv "$f.part" "$f" || { rm -f "$f.part"; exit 1; }; fi; '
                + 'find "$1" -type f ! -name "$2.jpg" ! \\( -name "*.part" -mmin -1 \\) -delete; printf "%s\\n" "$f"',
                "sh", Paths.cache + "/spotify-art", name, artUrl]
        });
    }
    Process {
        id: fetchArt
        property string want: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim();
                // an older fetch that finished late is not this cover
                if (f !== "" && f.endsWith("/" + fetchArt.want + ".jpg"))
                    sp.artFile = f;
            }
        }
    }
    ColorQuantizer {
        id: quant
        source: sp.artFile !== "" ? "file://" + sp.artFile : ""
        depth: 3
        rescaleSize: 64
    }
    // the most colourful of the cover's colours that is not nearly black or white; a grey cover stays grey
    readonly property var coverHs: {
        const cs = quant.colors;
        let best = null, score = -1;
        for (let i = 0; cs && i < cs.length; i++) {
            const c = cs[i], l = c.hslLightness;
            const sc = c.hslSaturation * (1 - Math.abs(l - 0.5));
            if (sc > score) { score = sc; best = c; }
        }
        if (!best)
            return { h: Math.max(0, Colors.primary.hslHue), s: 0.45 };
        if (best.hslSaturation < 0.12)
            return { h: Math.max(0, best.hslHue), s: 0.04 };
        return { h: Math.max(0, best.hslHue), s: Math.min(0.85, best.hslSaturation) };
    }

    IpcHandler {
        target: "spotify"
        function status(): string { return sp.status + (sp.userName ? " (" + sp.userName + ")" : "") + (sp.daysLeft >= 0 ? ", " + sp.daysLeft + " days of sign-in left" : "") + (sp.error ? ": " + sp.error : ""); }
        function login(): void { sp.want = true; sp.login(); }
        function logout(): void { sp.logout(); }
        function open(): void { Music.openOn(""); }
        function close(): void { Music.close(); }
        function toggle(): void { Music.toggle(); }
        // for the TV instance (Soloist stays the one player): a context uri with an offset (index or track uri),
        // or comma-separated track uris starting at `offset`
        function play(target: string, offset: string): void {
            const n = /^\d+$/.test(offset) ? Number(offset) : offset;
            if (target.indexOf(",") >= 0 || target.startsWith("spotify:track:"))
                sp.playUris(target.split(","), Number(n) || 0);
            else
                sp.playContext(target, offset === "" ? 0 : n, null);
        }
    }
}
