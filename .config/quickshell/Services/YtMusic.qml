pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// YouTube Music Web API + yt-dlp stream resolver singleton (owns scripts/ytmusic.py).
// Starts lazily on `want`, lingers for `lingerSec` after close then releases cached lists to keep
// idle memory low, matching Services/Spotify.qml.
Singleton {
    id: ytm

    readonly property string script: Quickshell.shellDir + "/scripts/ytmusic.py"

    // "unknown" | "signed_out" | "ready" | "offline"
    property string authState: "unknown"
    property string userName: ""
    property string userHandle: ""
    property string pageId: ""
    property var accounts: []
    property string error: ""
    property bool want: false
    readonly property bool signedIn: authState === "ready"
    // what the last sign-in check said: "offline" goes back to it once a reply comes through again
    property bool _hasAuth: false
    readonly property string status: authState

    // ---- Data models ----
    property var homeShelves: []        // [{ title, items: [...] }]
    property var moods: []              // [{ section, items: [{ title, params }] }]
    property var forYou: ({ fresh: [], deepCuts: [], rediscover: [], artists: [] })
    property var moodItems: []          // playlists for active mood
    property string moodTitle: ""

    property var playlists: []
    property var liked: []
    property var albums: []
    property var subscriptions: []

    property var searchResults: ({ topResult: null, tracks: [], albums: [], artists: [], playlists: [] })
    property string searchQuery: ""
    property bool searchLoading: false

    property var detail: null           // open playlist or album
    property bool detailLoading: false
    property var artist: null           // open artist page
    property bool artistLoading: false

    property bool homeLoading: false
    property bool exploreLoading: false
    property bool libraryLoading: false

    // videoId -> true for the liked songs the library listed (replaced on each library load, so songs
    // unliked elsewhere drop out); _likeEdits = this session's own likes/unlikes, which win over it and
    // over a song's own `liked` field from the worker (isLiked's hint)
    property var likedSet: ({})
    property var _likeEdits: ({})

    // Emitted when a background cover download completes: UI/lists can patch in place if desired
    signal coverReady(string key, string path, string url)
    signal toast(string text, bool isError)

    property int _nextId: 1
    property var _cbs: ({})
    property var _queuedReqs: []
    property bool _workerReady: false
    property real _homeAt: 0
    property real _exploreAt: 0
    property real _libAt: 0
    // id of the newest detail / artist / mood request: replies to older ones are dropped
    property int _detailReq: 0
    property int _artistReq: 0
    property int _moodReq: 0

    readonly property int lingerSec: 120

    onWantChanged: {
        if (want) {
            lingerTimer.stop();
            if (!proc.running)
                proc.running = true;
        } else if (proc.running) {
            lingerTimer.restart();
        }
    }

    Timer {
        id: lingerTimer
        interval: ytm.lingerSec * 1000
        // still playing (streams resolve here) or a reply is due: look again later instead of giving up
        onTriggered: {
            if (ytm.want)
                return;
            if (YtMusicPlayer.usable || Object.keys(ytm._cbs).length > 0 || ytm._queuedReqs.length > 0)
                restart();
            else
                ytm.release();
        }
    }

    function release() {
        if (proc.running)
            proc.running = false;
        _workerReady = false;
        _cbs = {};
        _queuedReqs = [];
        homeShelves = [];
        moods = [];
        forYou = { fresh: [], deepCuts: [], rediscover: [], artists: [] };
        moodItems = [];
        playlists = [];
        liked = [];
        albums = [];
        subscriptions = [];
        searchResults = { topResult: null, tracks: [], albums: [], artists: [], playlists: [] };
        detail = null;
        artist = null;
        _homeAt = 0;
        _exploreAt = 0;
        _libAt = 0;
    }

    // Starts the worker if needed. Doesn't set `want`: a request made while the view is closed
    // (stream lookups during playback) arms the linger timer so the worker still goes away later.
    function request(op, payload, cb) {
        if (!want)
            lingerTimer.restart();
        const id = _nextId++;
        const req = Object.assign({}, payload || {}, { reqId: id, op: op });
        if (cb)
            _cbs[id] = cb;
        if (_workerReady && proc.running) {
            proc.write(JSON.stringify(req) + "\n");
        } else {
            _queuedReqs.push(req);
            if (!proc.running)
                proc.running = true;
        }
        return id;
    }

    function _flushQueue() {
        if (!_workerReady || !proc.running)
            return;
        const list = _queuedReqs;
        _queuedReqs = [];
        for (let i = 0; i < list.length; i++)
            proc.write(JSON.stringify(list[i]) + "\n");
    }

    // ---- Loaders ----
    function loadHome(force) {
        if (!force && homeShelves.length > 0 && Date.now() - _homeAt < 600000)
            return;
        homeLoading = true;
        request("home", { limit: 6 }, res => {
            homeLoading = false;
            if (res.error) {
                error = res.error;
                return;
            }
            homeShelves = res.shelves || [];
            _homeAt = Date.now();
        });
    }

    function loadExplore(force) {
        if (!force && moods.length > 0 && Date.now() - _exploreAt < 900000)
            return;
        exploreLoading = true;
        request("explore", {}, res => {
            exploreLoading = false;
            if (res.error)
                return;
            moods = res.moods || [];
            forYou = res.forYou || { fresh: [], deepCuts: [], rediscover: [], artists: [] };
            _exploreAt = Date.now();
        });
    }

    function loadMood(title, params) {
        moodTitle = title || "";
        moodItems = [];
        _moodReq = request("mood_playlists", { params: params }, res => {
            if (res.reqId !== _moodReq)
                return;
            moodItems = res.items || [];
        });
    }

    function loadLibrary(force) {
        if (!force && (playlists.length > 0 || liked.length > 0) && Date.now() - _libAt < 120000)
            return;
        libraryLoading = true;
        request("library", {}, res => {
            libraryLoading = false;
            if (res.error)
                return;
            playlists = res.playlists || [];
            liked = res.liked || [];
            albums = res.albums || [];
            subscriptions = res.subscriptions || [];
            const nextSet = {};
            for (let i = 0; i < liked.length; i++)
                if (liked[i].videoId)
                    nextSet[liked[i].videoId] = true;
            likedSet = nextSet;
            // edits the fresh list agrees with are settled; ones it disagrees with are newer than it
            const keep = {};
            for (const vid in _likeEdits)
                if (_likeEdits[vid] !== !!nextSet[vid])
                    keep[vid] = _likeEdits[vid];
            _likeEdits = keep;
            _libAt = Date.now();
        });
    }

    function search(q, filter) {
        const trimmed = (q || "").trim();
        searchQuery = trimmed;
        if (!trimmed) {
            searchResults = { topResult: null, tracks: [], albums: [], artists: [], playlists: [] };
            searchLoading = false;
            return;
        }
        searchLoading = true;
        const myQ = trimmed;
        request("search", { q: trimmed, filter: filter || "", limit: 20 }, res => {
            if (searchQuery !== myQ)
                return;
            searchLoading = false;
            if (res.error)
                return;
            searchResults = {
                topResult: res.topResult || null,
                tracks: res.tracks || [],
                albums: res.albums || [],
                artists: res.artists || [],
                playlists: res.playlists || []
            };
        });
    }

    function openDetail(kind, id, cb) {
        detail = null;
        detailLoading = true;
        const op = kind === "album" ? "album" : "playlist";
        _detailReq = request(op, { id: id, limit: 100 }, res => {
            if (res.reqId !== _detailReq)
                return;
            detailLoading = false;
            if (!res.error && res.detail) {
                detail = res.detail;
                // a playlist past the first 100: the rest follows (rows only add below)
                if (op === "playlist" && res.detail.total > res.detail.tracks.length)
                    ytm._detailRest(id, res.reqId);
            }
            else if (res.error)
                toast(errorText(res.error, "load this " + (kind === "album" ? "album" : "playlist")), true);
            if (cb)
                cb(res.detail || null, res.error || "");
        });
    }

    function _detailRest(id, firstReq) {
        request("playlist", { id: id, limit: 0 }, res => {
            if (ytm._detailReq !== firstReq || !ytm.detail || ytm.detail.id !== id || res.error || !res.detail)
                return;
            if (res.detail.tracks.length > ytm.detail.tracks.length)
                ytm.detail = res.detail;
        });
    }

    // the song played a while: it goes into the account's YouTube Music history, as on the website
    function addHistory(videoId) {
        if (videoId && authState !== "signed_out")
            request("history", { videoId: videoId }, null);
    }

    function openArtist(channelId, cb) {
        artist = null;
        artistLoading = true;
        _artistReq = request("artist", { id: channelId }, res => {
            if (res.reqId !== _artistReq)
                return;
            artistLoading = false;
            if (!res.error && res.artist)
                artist = res.artist;
            else if (res.error)
                toast(errorText(res.error, "load this artist"), true);
            if (cb)
                cb(res.artist || null, res.error || "");
        });
    }

    function getWatchRadio(videoId, playlistId, cb) {
        request("watch", { videoId: videoId || "", playlistId: playlistId || "", radio: true, limit: 25 }, res => {
            if (cb)
                cb(res.tracks || [], res.error || "");
        });
    }

    function resolveStream(videoId, cb) {
        request("stream", { videoId: videoId }, res => {
            if (cb)
                cb(res);
        });
    }

    // ---- Mutations ----
    // hint: the song's own `liked` field (YouTube's like status when the worker fetched it)
    function isLiked(videoId, hint) {
        if (!videoId)
            return false;
        const edit = _likeEdits[videoId];
        if (edit !== undefined)
            return edit;
        return !!(likedSet[videoId] || hint);
    }

    function setLiked(videoId, on, cb) {
        if (!videoId)
            return;
        const prev = _likeEdits[videoId];
        const edits = Object.assign({}, _likeEdits);
        edits[videoId] = !!on;
        _likeEdits = edits;

        request("like", { videoId: videoId, on: !!on }, res => {
            if (res.error) {
                const rev = Object.assign({}, _likeEdits);
                if (prev === undefined) delete rev[videoId]; else rev[videoId] = prev;
                _likeEdits = rev;
                toast(ytm.errorText(res.error, on ? "like this song" : "unlike this song"), true);
            }
            if (cb)
                cb(!res.error);
        });
    }

    function setSubscribed(channelId, on, cb) {
        if (!channelId) return;
        request("subscribe", { channelId: channelId, on: !!on }, res => {
            if (!res.error && artist && artist.id === channelId) {
                const copy = Object.assign({}, artist, { subscribed: !!on });
                artist = copy;
            }
            if (cb) cb(!res.error);
        });
    }

    function createPlaylist(title, desc, videoIds, cb) {
        request("playlist_create", { title: title, desc: desc || "", videoIds: videoIds || [] }, res => {
            if (res.ok)
                loadLibrary(true);
            if (cb) cb(res.ok ? res.id : "", res.error || "");
        });
    }

    function addToPlaylist(playlistId, videoIds, cb) {
        request("playlist_add", { playlistId: playlistId, videoIds: videoIds || [] }, res => {
            if (res.ok)
                _libAt = 0;
            if (cb) cb(!!res.ok, res.error || "");
        });
    }

    function removeFromPlaylist(playlistId, items, cb) {
        request("playlist_remove", { playlistId: playlistId, items: items || [] }, res => {
            if (res.ok)
                _libAt = 0;
            if (cb) cb(!!res.ok, res.error || "");
        });
    }

    function reauth() {
        request("reauth", {}, res => {
            if (res.error) {
                toast(errorText(res.error, "check the YouTube Music sign-in"), true);
                return;
            }
            _hasAuth = !!res.signedIn;
            authState = res.signedIn ? "ready" : "signed_out";
            toast(res.signedIn ? "Signed in to YouTube Music" + (res.userName ? " as " + res.userName : "")
                               : "Not signed in: sign in to YouTube Music in LibreWolf", !res.signedIn);
            userName = res.userName || "";
            userHandle = res.handle || "";
            pageId = res.pageId || "";
            if (res.signedIn) {
                loadHome(true);
                loadLibrary(true);
            }
        });
    }

    function switchAccount(id) {
        const pid = String(id || "").trim();
        homeShelves = [];
        moods = [];
        forYou = { fresh: [], deepCuts: [], rediscover: [], artists: [] };
        moodItems = [];
        playlists = [];
        liked = [];
        albums = [];
        subscriptions = [];
        detail = null;
        artist = null;
        likedSet = {};
        _likeEdits = {};
        _homeAt = 0;
        _exploreAt = 0;
        _libAt = 0;
        request("reauth", { pageId: pid }, res => {
            if (res.error) {
                toast(errorText(res.error, "switch YouTube Music profile"), true);
                return;
            }
            _hasAuth = !!res.signedIn;
            authState = res.signedIn ? "ready" : "signed_out";
            userName = res.userName || "";
            userHandle = res.handle || "";
            pageId = res.pageId || "";
            toast(res.signedIn ? "YouTube Music profile: " + (res.userName || "Primary")
                               : "Not signed in: sign in to YouTube Music in LibreWolf", !res.signedIn);
            if (res.signedIn) {
                loadHome(true);
                loadLibrary(true);
            }
        });
    }

    function loadAccounts(cb) {
        request("accounts", {}, res => {
            if (!res.error)
                accounts = res.accounts || [];
            if (cb)
                cb(res.accounts || [], res.error || "");
        });
    }

    // a worker error as a short sentence for a toast; action = what failed ("like this song")
    function errorText(err, action) {
        const e = String(err || "");
        if (e === "signed_out")
            return "Sign in to YouTube Music in LibreWolf to " + action;
        if (e === "worker_exited")
            return "YouTube Music stopped: try again";
        if (_isOffline(e))
            return "Can't reach YouTube Music";
        return "Couldn't " + action;
    }

    function _isOffline(e) {
        return /connection|timed? ?out|name resolution|network|unreachable|max retries|temporary failure/i.test(e);
    }

    // every reply passes here: keeps authState and error in step with what the worker last said
    function _noteReply(msg) {
        const e = msg.error ? String(msg.error) : "";
        if (!e) {
            if (authState === "offline")
                authState = _hasAuth ? "ready" : "signed_out";
            error = "";
            return;
        }
        error = e;
        if (e === "signed_out") {
            _hasAuth = false;
            authState = "signed_out";
        } else if (_isOffline(e)) {
            authState = "offline";
        }
    }

    function _onLine(line) {
        let msg;
        try {
            msg = JSON.parse(line);
        } catch (e) {
            return;
        }
        if (msg.ready) {
            _workerReady = true;
            _hasAuth = !!msg.signedIn;
            authState = msg.signedIn ? "ready" : "signed_out";
            userName = msg.userName || "";
            userHandle = msg.handle || "";
            pageId = msg.pageId || "";
            _flushQueue();
            return;
        }
        if (msg.cover) {
            coverReady(msg.cover, msg.path || "", msg.url || "");
            return;
        }
        const rid = msg.reqId !== undefined ? msg.reqId : msg.id;
        if (rid !== undefined && msg.error !== "worker_exited")
            _noteReply(msg);
        if (rid !== undefined) {
            const cb = _cbs[rid];
            delete _cbs[rid];
            if (cb)
                cb(msg);
        }
    }

    Process {
        id: proc
        command: ["python3", "-u", ytm.script]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => ytm._onLine(line)
        }
        onExited: {
            ytm._workerReady = false;
            const pending = ytm._cbs;
            ytm._cbs = {};
            for (const k in pending) {
                if (pending[k])
                    pending[k]({ reqId: Number(k), error: "worker_exited" });
            }
        }
    }
}
