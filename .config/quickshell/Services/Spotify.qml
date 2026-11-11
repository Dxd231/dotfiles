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
        }, (m, c) => {
            sp._set("busy", prop, false);
            sp._fail(m, c);
        });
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
        if (detail.kind !== "playlist" || detail.loading)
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
            if (d0.kind === "playlist" && !(e && Date.now() < e.until && total < e.total)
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
            if (!e || now > e.until || p.total >= e.total)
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
            if (sp.detail.uri === sp._grewUri)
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
    function transferHere() {
        request("transfer", { device: device, play: true }, sp._ok, sp._fail);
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
        function open(): void { sp.show(); }
        function close(): void { sp.open = false; }
        function toggle(): void { if (sp.open) sp.open = false; else sp.show(); }
    }
}
