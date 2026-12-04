pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import qs

// Unified Music Client Coordinator (Spotify + YouTube Music).
// Owns overlay state, mixed-source queue, cross-engine playback handoff (Soloist <-> YtMusicPlayer),
// unified Home/Search/Library helpers and queue persistence. Colours come from the shell palette.
Singleton {
    id: music

    // ---- Overlay & Navigation State ----
    property bool open: false
    property string screenName: ""
    // "home" | "explore" | "library" | "search"
    property string page: "home"
    // "all" | "spotify" | "ytmusic"
    property string sourceFilter: "all"
    property bool railExpanded: true
    property bool supportingPaneOpen: true
    // "lyrics" | "queue"
    property string supportingTab: "lyrics"
    property bool nowExpanded: false
    property bool showKeys: false

    // Active detail / artist overlay inside Main Stage (null = root page)
    property var detailItem: null       // normalized playlist or album object
    property var artistItem: null       // normalized artist object

    // ---- Active Playback Source & Player ----
    // "spotify" | "ytmusic" | ""
    property string activeSource: ""
    readonly property var activePlayer: {
        if (activeSource === "ytmusic" && YtMusicPlayer.hasTrack)
            return YtMusicPlayer.player;
        if (activeSource === "spotify" && Soloist.usable)
            return Soloist.player;
        if (YtMusicPlayer.usable)
            return YtMusicPlayer.player;
        if (Soloist.usable)
            return Soloist.player;
        return Soloist.player;
    }
    readonly property bool hasTrack: {
        if (activeSource === "ytmusic")
            return YtMusicPlayer.hasTrack;
        if (activeSource === "spotify")
            return Soloist.connected && Soloist.hasTrack;
        return YtMusicPlayer.hasTrack || (Soloist.connected && Soloist.hasTrack);
    }
    readonly property bool playing: hasTrack && activePlayer && activePlayer.playbackState === MprisPlaybackState.Playing
    readonly property string currentSource: {
        if (activeSource === "ytmusic" && YtMusicPlayer.hasTrack)
            return "ytmusic";
        if (activeSource === "spotify" && Soloist.usable)
            return "spotify";
        if (YtMusicPlayer.usable)
            return "ytmusic";
        if (Soloist.usable)
            return "spotify";
        return "";
    }
    readonly property var currentTrack: {
        if (currentSource === "ytmusic" && YtMusicPlayer.trackObj)
            return YtMusicPlayer.trackObj;
        if (currentSource === "spotify" && Soloist.hasTrack) {
            return {
                source: "spotify",
                kind: "track",
                id: Soloist.trackUri.indexOf("spotify:track:") === 0 ? Soloist.trackUri.slice(14) : Soloist.trackUri,
                uri: Soloist.trackUri,
                videoId: "",
                title: Soloist.player.trackTitle || "",
                artist: Soloist.player.trackArtist || "",
                artists: (Soloist.trackArtists || []).map(a => ({ id: a.id || "", uri: a.uri || "", name: a.name || "", source: "spotify" })),
                album: Soloist.player.trackAlbum || "",
                cover: Spotify.artFile || Soloist.player.trackArtUrl || "",
                duration: Math.round(Soloist.player.length || 0),
                contextUri: Soloist.contextUri || "",
                contextName: Soloist.contextName || ""
            };
        }
        return null;
    }

    // ---- Unified Mixed Queue ----
    // Each entry is a normalized track object: { source: "spotify"|"ytmusic", id, uri, videoId, title, artist, artists, album, cover, duration }
    property var queue: []
    property int queueIndex: -1
    // Shuffle and repeat belong to the queue, whichever engine plays: shuffle reorders the queue
    // (current song first, the rest shuffled) and keeps the order it came in to put back;
    // the engines run with shuffle off, and loop only for repeat one (see _syncEngines).
    property bool shuffle: false
    property var _unshuffled: []
    // 0 = off, 1 = all, 2 = one
    property int repeatMode: 0
    property bool radioLoading: false

    // bumped on every _playQueueIndex: a stream lookup that returns after a newer pick is dropped
    property int _playToken: 0
    // YT Music tracks that failed in a row; skipping stops after 3 so a dead network can't spin
    property int _failRun: 0
    // the Spotify stretch handed to Soloist as one URI list: { start, end (exclusive), uris }.
    // Soloist's track changes move queueIndex inside it; leaving its last track hands over to the
    // next queue entry (a YT Music song), since Spotify can't play that itself.
    property var _spRun: null
    // the Spotify playlist / album the queue was started from ({ uri, more: it has songs past the loaded
    // ones }): Spotify then plays the real context ("Playing from", the whole list, its autoplay after).
    // Any change to the queue's order drops it: Spotify can't follow a reordered context.
    property var _queueCtx: null

    // ---- Autoplay: when the queue's last song starts, similar songs (YouTube Music's radio of it) join the
    // queue, so music goes on after it. Off with repeat, and when a Spotify playlist plays on by itself.
    readonly property bool autoplay: prefs.autoplay
    property bool _autoplayBusy: false
    // the song the last fetch was for (one fetch per song), and whether the queue already ran out waiting
    property string _autoplayFrom: ""
    property bool _autoplayWaiting: false
    FileView {
        id: prefsFile
        path: Paths.state + "/music.json"
        printErrors: false
        blockLoading: true
        JsonAdapter {
            id: prefs
            property bool autoplay: true
            // blocked artists [{ name, ids }]; scripts/music_block.py reads the same file
            property var blocked: []
            // YouTube Brand Account pageId ("" = primary YouTube account); scripts/ytmusic.py reads it too
            property string ytmPageId: ""
        }
    }
    readonly property string ytmPageId: prefs.ytmPageId
    function setYtmPageId(pageId) {
        prefs.ytmPageId = String(pageId || "").trim();
        prefsFile.writeAdapter();
        YtMusic.switchAccount(prefs.ytmPageId);
    }
    function setAutoplay(on) {
        prefs.autoplay = !!on;
        prefsFile.writeAdapter();
        if (on)
            _maybeAutoplay();
    }

    // ---- Blocked music: AI-made music by keyword (same rules as scripts/music_block.py, which filters
    // every list both workers send) plus the artists blocked here; hidden everywhere, skipped if one plays.
    readonly property var blocked: prefs.blocked || []
    readonly property var _aiWords: ["cover", "covers", "generated", "music", "song", "songs", "version", "versions",
        "vocal", "vocals", "voice", "remix", "remake", "made", "art", "singer", "band", "ballad", "rap", "lyrics", "style"]
    function _isAiText(text) {
        // "AI"/"Ai" stays case-sensitive: "ai" (愛) is common in Japanese titles and names
        const re = /(?:^|[^A-Za-z0-9_])(?:AI|Ai)[\s\-_]*([A-Za-z]+)/g;
        let m;
        while ((m = re.exec(text)) !== null)
            if (_aiWords.indexOf(m[1].toLowerCase()) >= 0)
                return true;
        if (/[(\[【「]\s*(?:AI|Ai)\s*[)\]】」]/.test(text) || /(?:AI|Ai)\s*(?:カバー|歌ってみた|生成|ソング|作曲|音楽)/.test(text))
            return true;
        const low = text.toLowerCase();
        return /\b(?:made|generated|created|produced|composed)\s+(?:with|by|using)\s+ai\b/.test(low)
            || /\b(?:suno|udio)(?:\s*ai\b|\.com|\s+v\d)|#(?:suno|udio)\b|#ai(?:music|cover|generated|song)\b/.test(low);
    }
    function _artistsOf(d) {
        const names = [], ids = [];
        for (const key of ["artists", "artistObjs"])
            for (const a of (d[key] || [])) {
                if (typeof a === "string") {
                    names.push(a);
                } else if (a) {
                    names.push(a.name || "");
                    ids.push(a.id || "");
                }
            }
        for (const key of ["artist", "artistName", "author", "channel"])
            if (typeof d[key] === "string" && d[key]) {
                names.push(d[key]);
                for (const part of d[key].split(","))
                    names.push(part.trim());
            }
        for (const key of ["artistId", "channelId"])
            if (d[key])
                ids.push(d[key]);
        if (d.kind === "artist" || String(d.uri || "").indexOf("spotify:artist:") === 0) {
            names.push(d.name || "");
            ids.push(d.id || "");
        }
        return { names: names.filter(n => n), ids: ids.filter(i => i) };
    }
    function isBlocked(d) {
        if (!d || typeof d !== "object" || !(d.uri || d.videoId || d.kind))
            return false;
        const who = _artistsOf(d);
        const low = who.names.map(n => n.toLowerCase());
        for (const e of blocked) {
            if ((e.ids || []).some(i => who.ids.indexOf(i) >= 0))
                return true;
            if (e.name && low.indexOf(String(e.name).toLowerCase()) >= 0)
                return true;
        }
        return _isAiText([d.title || "", d.name || "", d.album || ""].concat(who.names).join(" "));
    }
    // the track's first artist, as a block-list entry
    function _blockEntry(track) {
        const a = (track.artists || []).find(x => x && typeof x === "object" && x.name) || null;
        const name = a ? a.name : String(track.artist || "").split(",")[0].trim();
        return name ? { name: name, ids: a && a.id ? [a.id] : [] } : null;
    }
    function blockArtist(track) {
        const e = track ? _blockEntry(track) : null;
        if (!e)
            return;
        prefs.blocked = blocked.filter(b => String(b.name).toLowerCase() !== e.name.toLowerCase()).concat([e]);
        prefsFile.writeAdapter();
        _pruneBlocked();
        toast("Blocked " + e.name, "Undo", () => music.unblockArtist(e.name), false);
    }
    function unblockArtist(name) {
        const key = String(name).toLowerCase();
        prefs.blocked = blocked.filter(b => String(b.name).toLowerCase() !== key);
        prefsFile.writeAdapter();
        // the workers stopped sending those songs: fetch the lists again
        YtMusic.loadHome(true);
        YtMusic.loadExplore(true);
        YtMusic.loadLibrary(true);
        if (Spotify.signedIn) {
            Spotify.loadHome(true);
            for (const prop of ["playlists", "albums", "liked", "recent"])
                Spotify.load(prop);
        }
    }
    // drop blocked items from every list already loaded, and from the queue ahead
    property int _pruneHits: 0
    function _pruned(v) {
        if (Array.isArray(v)) {
            const out = [];
            for (const x of v) {
                if (isBlocked(x))
                    _pruneHits++;
                else
                    out.push(_pruned(x));
            }
            return out;
        }
        if (v && typeof v === "object") {
            const out = {};
            for (const k in v)
                out[k] = _pruned(v[k]);
            return out;
        }
        return v;
    }
    function _pruneBlocked() {
        const lists = [[YtMusic, ["homeShelves", "forYou", "moodItems", "playlists", "liked", "albums", "subscriptions",
                                  "searchResults", "detail", "artist"]],
                       [Spotify, ["playlists", "albums", "liked", "recent", "queueItems", "searchResults", "detail",
                                  "artist", "home"]]];
        for (const [svc, props] of lists)
            for (const prop of props) {
                _pruneHits = 0;
                const v = _pruned(svc[prop]);
                if (_pruneHits > 0)
                    svc[prop] = v;
            }
        if (YtMusic.searchResults && isBlocked(YtMusic.searchResults.topResult))
            YtMusic.searchResults = Object.assign({}, YtMusic.searchResults, { topResult: null });
        for (let i = queue.length - 1; i > queueIndex; i--)
            if (isBlocked(queue[i]))
                removeFromQueue(i);
        _skipBlocked();
    }
    // a blocked song that starts anyway (inside a Spotify playlist Spotify plays itself, or queued before) is skipped
    property string _skippedKey: ""
    function _skipBlocked() {
        const t = currentTrack;
        if (!t || !isBlocked(t))
            return;
        const key = t.videoId || t.uri || t.id || "";
        if (key === _skippedKey)
            return;
        _skippedKey = key;
        if (queue.length > 0 && queueIndex >= 0 && isBlocked(queue[queueIndex]))
            removeFromQueue(queueIndex);
        else if (currentSource === "spotify")
            Soloist.player.next();
    }
    onCurrentTrackChanged: Qt.callLater(_skipBlocked)

    // ---- YouTube Music history: a song played 10 s goes into the account's history, as on the website
    property string _histVid: ""
    Timer {
        interval: 10000
        running: music._histVid !== "" && music.activeSource === "ytmusic" && music.playing
        onTriggered: {
            YtMusic.addHistory(music._histVid);
            music._histVid = "";
        }
    }

    // ---- Queue kept across shell restarts (YT Music's mpv outlives the shell, see YtMusicPlayer) ----
    FileView {
        id: queueFile
        path: YtMusicPlayer.runtimeDir + "/queue.json"
        printErrors: false
        blockLoading: true
    }
    Timer {
        id: queueSave
        interval: 400
        onTriggered: queueFile.setText(JSON.stringify({
            queue: music.queue, queueIndex: music.queueIndex, activeSource: music.activeSource,
            spRun: music._spRun, shuffle: music.shuffle, repeatMode: music.repeatMode,
            unshuffled: music._unshuffled, ctx: music._queueCtx
        }))
    }
    onQueueChanged: queueSave.restart()
    onQueueIndexChanged: queueSave.restart()
    onActiveSourceChanged: queueSave.restart()
    on_SpRunChanged: queueSave.restart()
    onShuffleChanged: queueSave.restart()
    onRepeatModeChanged: queueSave.restart()
    Component.onCompleted: {
        let st = null;
        try {
            st = JSON.parse(queueFile.text() || "null");
        } catch (e) {}
        if (!st || !Array.isArray(st.queue))
            return;
        queue = st.queue;
        queueIndex = Math.min(st.queueIndex ?? -1, queue.length - 1);
        activeSource = st.activeSource || "";
        _spRun = st.spRun || null;
        shuffle = !!st.shuffle;
        _unshuffled = Array.isArray(st.unshuffled) ? st.unshuffled : [];
        _queueCtx = st.ctx || null;
        repeatMode = st.repeatMode || 0;
    }

    // ---- Toast Signal ----
    signal toast(string text, string actionLabel, var actionFn, bool isError)

    onPageChanged: {
        if (page === "home") {
            if (Spotify.signedIn)
                Spotify.loadHome();
            YtMusic.loadHome();
        } else if (page === "explore") {
            YtMusic.loadExplore(false);
        } else if (page === "library") {
            if (Spotify.signedIn) {
                // the Library shows them whole, not just their first 50
                Spotify.loadWhole("playlists");
                Spotify.loadWhole("albums");
                Spotify.loadWhole("liked");
            }
            YtMusic.loadLibrary(false);
        }
    }

    // Spotify's worker starts asynchronously when the overlay opens; once it reports signed_in,
    // load Home + Quick Jump playlists (and Library if already on it) so pages never stay blank.
    Connections {
        target: Spotify
        function onSignedInChanged() {
            if (!Spotify.signedIn || !music.open)
                return;
            Spotify.loadHome();
            if (!Spotify.playlists || Spotify.playlists.length === 0)
                Spotify.loadPlaylists();
            if (music.page === "library") {
                Spotify.loadWhole("playlists");
                Spotify.loadWhole("albums");
                Spotify.loadWhole("liked");
            }
        }
    }

    // ---- Open / Close / Toggle ----
    function openOn(monitor) {
        screenName = monitor || (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "");
        open = true;
        Spotify.want = true;
        YtMusic.want = true;
        if (Spotify.signedIn) {
            Spotify.loadHome();
            if (!Spotify.playlists || Spotify.playlists.length === 0)
                Spotify.loadPlaylists();
        }
        YtMusic.loadHome();
        YtMusic.loadLibrary(false);
        // the worker dropped its lists while closed: load the YT Music page that's still open again
        if (detailItem && detailItem.source === "ytmusic" && !YtMusic.detail && !YtMusic.detailLoading)
            YtMusic.openDetail(detailItem.kind || "playlist", detailItem.id);
        if (artistItem && artistItem.source === "ytmusic" && !YtMusic.artist && !YtMusic.artistLoading)
            YtMusic.openArtist(artistItem.id);
    }

    function close() {
        open = false;
        showKeys = false;
        Spotify.want = false;
        YtMusic.want = false;
    }

    function toggle(monitor) {
        if (open)
            close();
        else
            openOn(monitor);
    }

    // Keep track of which source started playing externally (e.g., Spotify Connect from phone)
    Connections {
        target: Soloist.player
        function onPlaybackStateChanged() {
            if (Soloist.player.playbackState === MprisPlaybackState.Playing) {
                music.activeSource = "spotify";
                if (YtMusicPlayer.usable && YtMusicPlayer.player.playbackState === MprisPlaybackState.Playing)
                    YtMusicPlayer.player.pause();
                return;
            }
            // the stretch's last track stopped at its end: the queue goes on
            const run = music._spRun;
            if (run && run.seen && music.activeSource === "spotify" && music.queueIndex === run.end - 1 && music._spNearEnd())
                music._spRunEnded(true);
        }
    }

    // Follow Soloist through the Spotify stretch, and hand over when it runs past the stretch's end.
    // Soloist sets trackUri before position and state, so both handlers still see the old position.
    Connections {
        target: Soloist
        function onTrackUriChanged() {
            const run = music._spRun;
            if (!run || music.activeSource !== "spotify")
                return;
            const j = run.uris.indexOf(Soloist.trackUri);
            if (!run.seen) {
                // events from before Spotify switched to the stretch don't count
                if (j >= 0) {
                    run.seen = true;
                    music.queueIndex = run.start + j;
                }
                return;
            }
            if (music.queueIndex !== run.end - 1) {
                if (j >= 0)
                    music.queueIndex = run.start + j;
                else if (Soloist.trackUri !== "")
                    music._spRunEnded(false);     // something else was picked: the queue lets go
                return;
            }
            // on the stretch's last track: running out of it (stop, wrap to the first, autoplay)
            // continues the queue; a jump away before the end lets go of it
            if (j !== run.end - 1 - run.start)
                music._spRunEnded(music._spNearEnd());
        }
    }

    Connections {
        target: YtMusicPlayer
        function onTrackEnded() {
            music._failRun = 0;
            music._advanceQueue(1, true);
        }
        function onTrackFailed() {
            music._skipFailed();
        }
        function onReplayRequested() {
            if (music.queueIndex >= 0)
                music._playQueueIndex(music.queueIndex);
        }
        function onNextRequested() {
            music.next();
        }
        function onPreviousRequested() {
            music.previous();
        }
    }

    // YT Music's own messages (failed like, page that didn't load) show in the Music view's toast
    Connections {
        target: YtMusic
        function onToast(text, isError) {
            music.toast(text, "", null, isError);
        }
    }

    // the media popup's shuffle / repeat buttons on a YT Music song set these: they mean the queue's
    Connections {
        target: YtMusicPlayer.player
        function onShuffleChanged() {
            if (YtMusicPlayer.player.shuffle !== music.shuffle)
                music.setShuffle(YtMusicPlayer.player.shuffle);
        }
        function onLoopStateChanged() {
            const ls = YtMusicPlayer.player.loopState;
            const mode = ls === MprisLoopState.Track ? 2 : ls === MprisLoopState.Playlist ? 1 : 0;
            if (mode !== music.repeatMode)
                music.setRepeat(mode);
        }
    }

    // ---- Normalization Helpers ----
    function normSpotifyTrack(t) {
        if (!t) return null;
        if (t.source === "ytmusic") return t;
        const uri = t.uri || (t.id ? "spotify:track:" + t.id : "");
        const id = t.id || (uri.indexOf("spotify:track:") === 0 ? uri.slice(14) : uri);
        return {
            source: "spotify",
            kind: "track",
            id: id,
            uri: uri,
            videoId: "",
            title: t.name || t.title || "",
            artist: t.artist || t.artistName || "",
            artists: (t.artistObjs || t.artists || []).map(a => ({
                id: a.id || "",
                uri: a.uri || (a.id ? "spotify:artist:" + a.id : ""),
                name: a.name || "",
                source: "spotify"
            })),
            album: t.album || t.albumName || "",
            albumId: t.albumUri || t.albumId || "",
            cover: t.cover || "",
            duration: t.duration !== undefined ? Math.round(t.duration) : Math.round((t.ms || 0) / 1000),
            liked: !!Spotify.likedSet[uri],
            contextUri: t.contextUri || ""
        };
    }

    // ---- Playback & Mixed Queue Engine ----
    // shuffled: turn shuffle on for this list (a "Shuffle" button).
    // context: { uri, more } when list is a whole Spotify playlist / album in its own order
    function playTrack(rawTrack, list, index, shuffled, context) {
        if (shuffled)
            shuffle = true;
        _queueCtx = context && context.uri && !shuffle ? context : null;
        const track = rawTrack && rawTrack.source === "ytmusic" ? rawTrack : normSpotifyTrack(rawTrack);
        if (!track)
            return;

        if (Array.isArray(list) && list.length > 0) {
            const normList = [];
            let foundIdx = typeof index === "number" ? index : -1;
            for (let i = 0; i < list.length; i++) {
                const it = list[i];
                const nt = it && it.source === "ytmusic" ? it : normSpotifyTrack(it);
                if (nt) {
                    if (foundIdx < 0 && nt.uri === track.uri)
                        foundIdx = normList.length;
                    normList.push(nt);
                }
            }
            const at = foundIdx >= 0 ? foundIdx : 0;
            if (shuffle) {
                _unshuffled = normList;
                queue = _shuffledFrom(normList, at);
                queueIndex = 0;
            } else {
                queue = normList;
                queueIndex = at;
            }
        } else {
            queue = [track];
            queueIndex = 0;
            _unshuffled = shuffle ? [track] : [];
        }
        _playQueueIndex(queueIndex);
    }

    function _playQueueIndex(idx) {
        if (idx < 0 || idx >= queue.length)
            return;
        queueIndex = idx;
        const track = queue[idx];
        if (!track)
            return;
        const token = ++_playToken;
        _spRun = null;
        _syncEngines(track.source);
        // cleared first so the 10 s count starts again for this song
        _histVid = "";
        if (track.source === "ytmusic")
            _histVid = track.videoId || track.id || "";
        _maybeAutoplay();

        if (track.source === "ytmusic") {
            activeSource = "ytmusic";
            if (Soloist.usable && Soloist.player.playbackState === MprisPlaybackState.Playing)
                Soloist.player.pause();
            YtMusic.resolveStream(track.videoId || track.id, res => {
                if (token !== music._playToken)
                    return;
                if (res.error || !res.url) {
                    music._skipFailed();
                    return;
                }
                YtMusicPlayer.loadTrack(track, res.url, res.headers);
            });
            // the next songs resolve alongside this one, not after it
            _prefetchNext();
        } else {
            activeSource = "spotify";
            // stop, not pause: a paused mpv would keep the worker and itself alive for nothing
            if (YtMusicPlayer.hasTrack)
                YtMusicPlayer.stop();
            // Gather consecutive Spotify URIs from idx onward so Spotify plays seamlessly
            const uris = [];
            let end = idx;
            for (let i = idx; i < queue.length && uris.length < 50; i++, end++) {
                if (queue[i].source !== "spotify" || !queue[i].uri)
                    break;
                uris.push(queue[i].uri);
            }
            if (uris.length === 0)
                return;
            // the queue is still the context's list in its order: play the context from this song
            const ctx = _queueCtx && end === queue.length ? _queueCtx : null;
            // already on that track: no change will come to confirm it, so count it as seen
            _spRun = { start: idx, end: end, uris: uris, seen: Soloist.trackUri === uris[0], ctx: ctx };
            if (ctx)
                Spotify.playContext(ctx.uri, uris[0], uris);
            else
                Spotify.playUris(uris);
            _prefetchNext();
        }
    }

    // the last track of the Spotify stretch is within 3 s of its end
    function _spNearEnd() {
        const len = Soloist.player.length;
        return len > 0 && Soloist.player.position >= len - 3;
    }

    function _spRunEnded(finished) {
        const run = _spRun;
        _spRun = null;
        if (!finished || !run)
            return;
        // the context goes on past the songs loaded here: Spotify keeps playing it
        if (run.ctx && run.ctx.more && run.end >= queue.length)
            return;
        if (run.end < queue.length) {
            _playQueueIndex(run.end);
        } else if (repeatMode === 1 && queue.length > 0) {
            _playQueueIndex(0);
        }
        else if (_autoplayBusy)
            _autoplayWaiting = true;     // its songs are on the way: they play when they come
        // else: queue done; Spotify's own autoplay (if on) keeps going on its own
    }

    // a YT Music stream couldn't be found or played: say so and move on
    function _skipFailed() {
        _failRun += 1;
        if (_failRun >= 3 || queueIndex + 1 >= queue.length) {
            _failRun = 0;
            toast("Couldn't play this song on YouTube Music", "", null, true);
            if (YtMusicPlayer.hasTrack)
                YtMusicPlayer.finish();
            return;
        }
        toast("Couldn't play this song: skipped", "", null, true);
        _playQueueIndex(queueIndex + 1);
    }

    // the next two YT Music songs (past any Spotify ones before them) get their streams looked up now,
    // so they start at once; the worker keeps a lookup 45 min and joins one already running
    property var _spResolveCache: ({})

    function _tryUpgradeToSpotify(qIdx) {
        if (!Spotify.signedIn || sourceFilter === "ytmusic")
            return false;
        const nxt = queue[qIdx];
        if (!nxt || nxt.source !== "ytmusic" || (!nxt.autoplay && !nxt.radio))
            return false;
        const vid = nxt.videoId || nxt.id || "";
        if (!vid) return false;
        if (vid in _spResolveCache) {
            const cached = _spResolveCache[vid];
            if (cached && cached !== "pending") {
                const updated = Object.assign({}, cached, { autoplay: !!nxt.autoplay, radio: !!nxt.radio });
                const copy = queue.slice();
                copy[qIdx] = updated;
                queue = copy;
                _queueChanged();
                return true;
            }
            return cached === "pending";
        }
        _spResolveCache[vid] = "pending";
        const q = ((nxt.title || "") + " " + (nxt.artist || "").replace(/\s*-\s*Topic$/i, "")).trim();
        if (!q) {
            _spResolveCache[vid] = null;
            return false;
        }
        Spotify.request("search", { q: q }, d => {
            const hits = (d && Array.isArray(d.tracks)) ? d.tracks : [];
            let match = null;
            for (let i = 0; i < hits.length; i++) {
                const nt = music.normSpotifyTrack(hits[i]);
                if (nt && music.sameSong(nxt, nt)) {
                    match = nt;
                    break;
                }
            }
            music._spResolveCache[vid] = match;
            if (match) {
                const idx = music.queue.findIndex((t, k) => k > music.queueIndex && t && t.source === "ytmusic" && (t.videoId || t.id) === vid);
                if (idx >= 0) {
                    const old = music.queue[idx];
                    const copy = music.queue.slice();
                    copy[idx] = Object.assign({}, match, { autoplay: !!old.autoplay, radio: !!old.radio });
                    music.queue = copy;
                    music._queueChanged();
                }
            } else {
                YtMusic.resolveStream(vid, null);
            }
        }, () => {
            music._spResolveCache[vid] = null;
            YtMusic.resolveStream(vid, null);
        });
        return true;
    }

    function _prefetchNext() {
        let found = 0;
        for (let i = Math.max(0, queueIndex + 1); i < queue.length && i <= queueIndex + 60 && found < 2; i++) {
            const nxt = queue[i];
            if (nxt && nxt.source === "ytmusic" && (nxt.videoId || nxt.id)) {
                if (!_tryUpgradeToSpotify(i))
                    YtMusic.resolveStream(nxt.videoId || nxt.id, null);
                found++;
            }
        }
    }

    function _advanceQueue(step, fromEof) {
        if (queue.length === 0) {
            if (currentSource === "spotify") {
                if (step > 0) Soloist.player.next();
                else Soloist.player.previous();
            }
            return;
        }
        if (fromEof && repeatMode === 2) {
            _playQueueIndex(queueIndex);
            return;
        }
        // shuffle already reordered the queue, so the next entry is the next song either way
        let nextIdx = queueIndex + step;
        if (nextIdx >= queue.length) {
            if (repeatMode === 1) {
                nextIdx = 0;
            } else {
                // queue ran out: show the last track paused instead of a frozen "Playing"
                if (fromEof && currentSource === "ytmusic")
                    YtMusicPlayer.finish();
                if (fromEof && _autoplayBusy)
                    _autoplayWaiting = true;
                return;
            }
        } else if (nextIdx < 0) {
            nextIdx = repeatMode === 1 ? queue.length - 1 : 0;
        }
        _playQueueIndex(nextIdx);
    }

    function togglePlaying() {
        if (!hasTrack) return;
        activePlayer.togglePlaying();
    }

    function next() {
        if (queue.length > 0 && queueIndex >= 0 && queueIndex + 1 < queue.length) {
            _advanceQueue(1, false);
        } else if (currentSource === "spotify") {
            Soloist.player.next();
        } else if (repeatMode === 1 && queue.length > 0) {
            _advanceQueue(1, false);
        }
    }

    function previous() {
        if (activePlayer && activePlayer.position > 3) {
            activePlayer.position = 0;
            return;
        }
        if (queue.length > 0 && queueIndex > 0) {
            _advanceQueue(-1, false);
        } else if (currentSource === "spotify") {
            Soloist.player.previous();
        }
    }

    function enqueue(rawTrack) {
        const track = rawTrack && rawTrack.source === "ytmusic" ? rawTrack : normSpotifyTrack(rawTrack);
        if (!track) return;
        const copy = queue.slice();
        copy.push(track);
        queue = copy;
        // appending keeps a playing context going: the song plays when the loaded list runs out
        if (_queueCtx && _queueCtx.more)
            _queueChanged();
        if (queueIndex < 0 && !hasTrack)
            _playQueueIndex(0);
        else
            toast("Added to queue", "", null, false);
        _prefetchNext();
    }

    function playNext(rawTrack) {
        const track = rawTrack && rawTrack.source === "ytmusic" ? rawTrack : normSpotifyTrack(rawTrack);
        if (!track) return;
        const copy = queue.slice();
        const at = queueIndex >= 0 ? queueIndex + 1 : 0;
        copy.splice(at, 0, track);
        queue = copy;
        _queueChanged();
        if (queueIndex < 0 && !hasTrack)
            _playQueueIndex(0);
        else
            toast("Playing next", "", null, false);
        _prefetchNext();
    }

    function removeFromQueue(idx) {
        if (idx < 0 || idx >= queue.length) return;
        const playing = idx === queueIndex;
        const copy = queue.slice();
        copy.splice(idx, 1);
        queue = copy;
        if (idx < queueIndex)
            queueIndex -= 1;
        if (!playing) {
            _queueChanged();
            return;
        }
        // the song playing now was removed: go on with the one that took its place
        _spRun = null;
        _queueCtx = null;
        if (queueIndex < queue.length) {
            _playQueueIndex(queueIndex);
        } else if (repeatMode === 1 && queue.length > 0) {
            _playQueueIndex(0);
        } else {
            queueIndex = queue.length - 1;
            if (activeSource === "ytmusic" && YtMusicPlayer.hasTrack)
                YtMusicPlayer.finish();
            else if (Soloist.player.playbackState === MprisPlaybackState.Playing)
                Soloist.player.pause();
        }
    }

    function moveInQueue(fromIdx, toIdx) {
        if (fromIdx === toIdx || fromIdx < 0 || toIdx < 0 || fromIdx >= queue.length || toIdx >= queue.length)
            return;
        const copy = queue.slice();
        const item = copy.splice(fromIdx, 1)[0];
        copy.splice(toIdx, 0, item);
        queue = copy;
        if (queueIndex === fromIdx)
            queueIndex = toIdx;
        else if (fromIdx < queueIndex && toIdx >= queueIndex)
            queueIndex -= 1;
        else if (fromIdx > queueIndex && toIdx <= queueIndex)
            queueIndex += 1;
        _queueChanged();
    }

    function jumpToQueue(idx) {
        _playQueueIndex(idx);
    }

    function clearQueue() {
        if (queueIndex >= 0 && queueIndex < queue.length) {
            queue = [queue[queueIndex]];
            queueIndex = 0;
        } else {
            queue = [];
            queueIndex = -1;
        }
        _unshuffled = shuffle ? queue.slice() : [];
        _queueChanged();
    }

    // YouTube Music's radio (watch playlist) of a song; a Spotify song is matched on YouTube Music first.
    // cb(tracks, errorText): the song itself comes first
    function _radioFor(track, cb) {
        const vid = track.source === "ytmusic" ? (track.videoId || track.id) : "";
        if (vid) {
            YtMusic.getWatchRadio(vid, "", (tracks, err) => cb(err ? [] : tracks, err ? "Couldn't start radio" : ""));
            return;
        }
        const q = ((track.title || "") + " " + (track.artist || "")).trim();
        YtMusic.request("search", { q: q, filter: "songs", limit: 3 }, res => {
            const hit = res && res.tracks && res.tracks.length > 0 ? res.tracks[0] : null;
            if (!hit || !hit.videoId) {
                cb([], "No radio match found on YouTube Music");
                return;
            }
            YtMusic.getWatchRadio(hit.videoId, "", (tracks, err) => cb(err ? [] : tracks, err ? "Couldn't start radio" : ""));
        });
    }

    // Normalize title / artist (NFKC, lowercased, stripped of feat./[Official Video]/- Remastered/- Topic/punctuation)
    // so Spotify and YT Music copies of the same track deduplicate reliably (Spotify always wins).
    function _stripMeta(x) {
        const punct = /[\s!-\/:-@\[-`{-~、。・！？～〜「」『』]/g;
        const raw = String(x || "").normalize("NFKC").toLowerCase();
        const k = raw.replace(/[(\[（【][^)\]）】]*[)\]）】]/g, "")
                     .replace(/\s(-|–|—)\s.*$/, "")
                     .replace(/\s(feat\.?|ft\.?|featuring)\s.*$/, "")
                     .replace(punct, "");
        return k || raw.replace(punct, "");
    }

    function titleKey(t) {
        return t ? _stripMeta(t.title || t.name || "") : "";
    }

    function songKey(t) {
        if (!t) return "";
        const rawArtist = String(t.artist || "").replace(/\s*-\s*Topic$/i, "");
        const artist = rawArtist.split(/,|&|、|×| x | feat\.? | ft\.? /i)[0];
        return _stripMeta(t.title || t.name || "") + "|" + _stripMeta(artist);
    }

    function sameSong(a, b) {
        if (!a || !b) return false;
        const ka = songKey(a), kb = songKey(b);
        if (ka && ka === kb) return true;
        // Same normalized title + matching duration (±6 s) catches translated artist names (e.g. 上海アリス幻樂団 vs Team Shanghai Alice)
        const ta = titleKey(a), tb = titleKey(b);
        if (ta.length >= 4 && ta === tb) {
            const da = Number(a.duration) || 0;
            const db = Number(b.duration) || 0;
            if (da > 0 && db > 0 && Math.abs(da - db) <= 6)
                return true;
        }
        return false;
    }

    function entityKey(name) {
        const punct = /[\s!-\/:-@\[-`{-~、。・！？～〜「」『』]/g;
        return String(name || "").normalize("NFKC").toLowerCase().replace(/\s*-\s*topic$/i, "").replace(punct, "");
    }

    // Start Radio: a new queue of songs like this one (works for Spotify songs too, through YouTube Music;
    // upcoming radio tracks are lazily upgraded to Spotify in _prefetchNext when Spotify has them)
    function startRadio(rawTrack) {
        const track = rawTrack || currentTrack;
        if (!track) return;
        radioLoading = true;
        _radioFor(track, (tracks, err) => {
            radioLoading = false;
            if (err || tracks.length === 0) {
                toast(err || "Couldn't start radio", "", null, true);
                return;
            }
            const marked = tracks.map(t => Object.assign({}, t, { radio: true }));
            // If seeded from Spotify, keep the higher-quality Spotify track at index 0 instead of YTM's copy
            let queueTracks = marked;
            if (track.source !== "ytmusic") {
                const rest = marked.filter(t => !sameSong(track, t));
                queueTracks = [track].concat(rest);
            }
            playTrack(queueTracks[0], queueTracks, 0);
            toast("Radio started · " + queueTracks.length + " songs", "", null, false);
        });
    }

    // the queue's last song started: fetch songs like it and add them after it (quietly; nothing on failure)
    function _maybeAutoplay() {
        if (!autoplay || repeatMode !== 0 || _autoplayBusy || queue.length === 0 || queueIndex !== queue.length - 1)
            return;
        // a Spotify playlist with more songs than were loaded plays on by itself
        if (_queueCtx && _queueCtx.more)
            return;
        const seed = queue[queueIndex];
        const key = _qKey(seed);
        if (!seed || key === _autoplayFrom)
            return;
        _autoplayFrom = key;
        _autoplayBusy = true;
        _autoplayWaiting = false;
        _radioFor(seed, (tracks, err) => {
            music._autoplayBusy = false;
            const waiting = music._autoplayWaiting;
            music._autoplayWaiting = false;
            // only while that song is still the queue's last
            if (err || tracks.length === 0 || music.queue.length === 0 || music._qKey(music.queue[music.queue.length - 1]) !== key)
                return;
            const have = new Set(music.queue.map(t => music._qKey(t)));
            // a Spotify song's radio starts with its YouTube Music copy: not again
            const seedTitle = (seed.title || "").trim().toLowerCase();
            const add = [];
            for (const t of tracks) {
                const k = music._qKey(t);
                if (!have.has(k) && (t.title || "").trim().toLowerCase() !== seedTitle) {
                    have.add(k);
                    add.push(Object.assign({}, t, { autoplay: true }));
                }
            }
            if (add.length === 0)
                return;
            const end = music.queue.length;
            music.queue = music.queue.concat(add);
            if (music.shuffle)
                music._unshuffled = music._unshuffled.concat(add);
            if (waiting && music.queueIndex === end - 1)
                music._playQueueIndex(end);     // the last song already ended while these came
            else
                music._prefetchNext();
        });
    }

    // ---- Unified Like & Navigation ----
    function isLiked(track) {
        if (!track) return false;
        if (track.source === "ytmusic")
            return YtMusic.isLiked(track.videoId || track.id, track.liked);
        return !!Spotify.likedSet[track.uri];
    }

    function toggleLike(track) {
        const t = track || currentTrack;
        if (!t) return;
        const on = !isLiked(t);
        if (t.source === "ytmusic") {
            // YouTube takes 1-2 s to answer: the heart and the toast don't wait for it
            // (a refusal puts the heart back and says so, see YtMusic.setLiked)
            YtMusic.setLiked(t.videoId || t.id, on);
            toast(on ? "Saved to YT Music Liked" : "Removed from YT Music Liked", "Undo", () => YtMusic.setLiked(t.videoId || t.id, !on), false);
        } else if (t.uri) {
            Spotify.setLiked(t.uri, on);
            toast(on ? "Saved to Liked Songs" : "Removed from Liked Songs", "Undo", () => Spotify.setLiked(t.uri, !on), false);
        }
    }

    function openDetail(item) {
        if (!item) return;
        artistItem = null;
        detailItem = item;
        nowExpanded = false;
        if (item.source === "ytmusic") {
            YtMusic.openDetail(item.kind || "playlist", item.id);
        } else {
            const kind = item.kind || "playlist";
            const rawId = item.id || "";
            const id = rawId.indexOf(":") >= 0 ? rawId.split(":").pop() : rawId;
            const uri = item.uri || ("spotify:" + kind + ":" + id);
            Spotify.openDetail(kind, id, uri);
        }
    }

    function openArtist(artistObj) {
        if (!artistObj || !artistObj.id) return;
        detailItem = null;
        artistItem = artistObj;
        nowExpanded = false;
        if (artistObj.source === "ytmusic") {
            YtMusic.openArtist(artistObj.id);
        } else {
            Spotify.openArtist(artistObj.id, artistObj.uri || ("spotify:artist:" + artistObj.id), artistObj.name || "", artistObj.cover || "");
        }
    }

    function closeDetail() {
        detailItem = null;
        artistItem = null;
    }

    // ---- Unified Search ----
    function searchAll(q) {
        const trimmed = (q || "").trim();
        if (sourceFilter !== "ytmusic" && Spotify.signedIn)
            Spotify.search(trimmed);
        if (sourceFilter !== "spotify")
            YtMusic.search(trimmed);
    }

    function cycleRepeat() {
        setRepeat((repeatMode + 1) % 3);
    }

    function setRepeat(mode) {
        repeatMode = mode;
        _maybeAutoplay();
        if (queue.length === 0) {
            // no queue: a Spotify context started elsewhere, Spotify's own repeat applies
            if (currentSource === "spotify" && Soloist.connected)
                Soloist.player.loopState = mode === 2 ? MprisLoopState.Track : mode === 1 ? MprisLoopState.Playlist : MprisLoopState.None;
            return;
        }
        _syncEngines(activeSource);
    }

    function toggleShuffle() {
        setShuffle(!shuffle);
    }

    function setShuffle(on) {
        if (on === shuffle)
            return;
        shuffle = on;
        if (queue.length === 0) {
            if (currentSource === "spotify" && Soloist.connected)
                Soloist.player.shuffle = on;
            return;
        }
        const cur = queueIndex >= 0 && queueIndex < queue.length ? queue[queueIndex] : null;
        _queueCtx = null;
        if (on) {
            _unshuffled = queue.slice();
            queue = _shuffledFrom(queue, Math.max(0, queueIndex));
            queueIndex = cur ? 0 : -1;
        } else {
            // the order it came in, keeping songs added since (at the end) and dropping removed ones
            const left = queue.slice();
            const out = [];
            for (const t of _unshuffled) {
                const k = left.indexOf(t) >= 0 ? left.indexOf(t) : left.findIndex(x => _qKey(x) === _qKey(t));
                if (k >= 0)
                    out.push(left.splice(k, 1)[0]);
            }
            const restored = out.concat(left);
            queue = restored;
            queueIndex = cur ? restored.indexOf(cur) : -1;
            _unshuffled = [];
        }
        _keepPlayingInNewOrder();
        _syncEngines(activeSource);
        _prefetchNext();
    }

    function _qKey(t) {
        return t ? (t.source || "") + ":" + (t.uri || t.videoId || t.id || "") : "";
    }

    // list with list[first] up front and the rest in random order (Fisher-Yates)
    function _shuffledFrom(list, first) {
        const rest = list.filter((_, i) => i !== first);
        for (let i = rest.length - 1; i > 0; i--) {
            const j = Math.floor(Math.random() * (i + 1));
            const tmp = rest[i];
            rest[i] = rest[j];
            rest[j] = tmp;
        }
        return first >= 0 && first < list.length ? [list[first]].concat(rest) : rest;
    }

    // The queue was reordered under a playing Spotify stretch: Soloist still holds the old URI list,
    // so shrink the stretch to the song playing now; when it ends, the queue hands Spotify the new order.
    function _keepPlayingInNewOrder() {
        if (!_spRun || activeSource !== "spotify" || queueIndex < 0 || queueIndex >= queue.length)
            return;
        const cur = queue[queueIndex];
        _spRun = { start: queueIndex, end: queueIndex + 1, uris: [cur.uri], seen: true, ctx: null };
    }

    // songs added, removed or moved: the context's order is gone, and a playing stretch must not run on
    function _queueChanged() {
        _queueCtx = null;
        _keepPlayingInNewOrder();
        _prefetchNext();
    }

    // The engines never shuffle a queue themselves (its order is already the play order); they loop
    // the song for repeat one, and otherwise stop at the end so the queue can wrap or hand over.
    function _syncEngines(source) {
        const loop = repeatMode === 2 ? MprisLoopState.Track : MprisLoopState.None;
        // YT Music's facade only shows them (mpv loops for Track alone), so it mirrors the queue's
        // state and the media popup reads and sets it there (handled in the Connections below)
        YtMusicPlayer.player.shuffle = shuffle;
        YtMusicPlayer.player.loopState = repeatMode === 2 ? MprisLoopState.Track
                                       : repeatMode === 1 ? MprisLoopState.Playlist : MprisLoopState.None;
        if (source === "spotify" && Soloist.connected) {
            if (Soloist.player.shuffle)
                Soloist.player.shuffle = false;
            if (Soloist.player.loopState !== loop)
                Soloist.player.loopState = loop;
        }
    }
}
