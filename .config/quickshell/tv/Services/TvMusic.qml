pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs

// TV's Spotify: its own spotify.py for the lists (recently played, playlists, saved albums, liked songs; the worker
// stops a minute after the last reply) and for plays, and its own watch on the Soloist daemon (Services/Soloist.qml,
// shared with the main shell by a symlink) for now playing, transport and the queue. Nothing goes through the main
// shell. A playlist's or album's tracks load when its details open.
Singleton {
    id: mu

    property var recent: []
    property var playlists: []
    property var albums: []
    property var liked: []
    // your top artists (the last ~4 weeks): round cards, OK opens their popular songs
    property var artists: []
    property bool loaded: false
    // "signed_out" until the main shell's Spotify has been signed in
    property string auth: ""
    property real _at: 0

    LineWorker {
        id: worker
        command: ["python3", "-I", Quickshell.shellDir + "/../scripts/spotify.py"]
        unwrap: true
        onEvent: o => { if (o.event === "auth") mu.auth = o.state; }
    }

    // "quota" while Spotify refuses the Web API (429: the app's request quota is used up), else ""
    property string error: ""
    property real _blockedUntil: 0
    // a fetch at most every 15 min (the lists change slowly and each show costs five API calls); after a 429, none
    // for 30 min. The lists are kept on disk (<cache>/tv/spotify-lists.json) and shown at once on a cold start.
    function refresh() {
        const now = Date.now();
        if (now < _blockedUntil || loaded && now - _at < 15 * 60000)
            return;
        _at = now;
        const got = (op, d, raw) => {
            if (raw && raw.code === 429) {
                mu.error = "quota";
                mu._blockedUntil = Date.now() + 30 * 60000;
            } else if (d) {
                mu.error = "";
                mu._apply(op, d.items || []);
                const next = Object.assign({}, mu._raw);
                next[op] = d.items || [];
                mu._raw = next;
                listSave.restart();
            }
            mu.loaded = true;
        };
        worker.request({ op: "recent" }, (d, raw) => got("recent", d, raw));
        worker.request({ op: "playlists", offset: 0, limit: 30 }, (d, raw) => got("playlists", d, raw));
        worker.request({ op: "albums", offset: 0, limit: 30 }, (d, raw) => got("albums", d, raw));
        worker.request({ op: "liked", offset: 0, limit: 40 }, (d, raw) => got("liked", d, raw));
        worker.request({ op: "top", type: "artists", range: "short_term", limit: 20 }, (d, raw) => got("artists", d, raw));
    }
    function _apply(op, items) {
        if (op === "recent") {
            recent = _dedupe(items).slice(0, 24).map(t => _track(t, "recent"));
        } else if (op === "playlists") {
            playlists = items.map(p => _list(p, "playlist"));
        } else if (op === "albums") {
            albums = items.map(a => _list(a, "album"));
        } else if (op === "liked") {
            const uris = items.map(t => t.uri);
            liked = items.map((t, i) => Object.assign(_track(t, "liked"), { play: uris.slice(i).join(","), at: "0" }));
        } else if (op === "artists") {
            artists = items.map(_artist);
        }
    }
    property var _raw: ({})
    Timer {
        id: listSave
        interval: 2000
        onTriggered: listFile.setText(JSON.stringify(mu._raw))
    }
    FileView {
        id: listFile
        path: Paths.cache + "/tv/spotify-lists.json"
        printErrors: false
        onLoaded: {
            try {
                const o = JSON.parse(text());
                const next = Object.assign({}, mu._raw);
                for (const op of ["recent", "playlists", "albums", "liked", "artists"]) {
                    // a live answer that came first wins
                    if (!Array.isArray(o[op]) || mu._raw[op])
                        continue;
                    next[op] = o[op];
                    mu._apply(op, o[op]);
                }
                mu._raw = next;
            } catch (e) {}
        }
    }

    function _dedupe(items) {
        const seen = {};
        return items.filter(t => seen[t.uri] ? false : (seen[t.uri] = true));
    }
    function _isJp(s) { return /[぀-ヿ一-鿿]/.test(s); }
    function _art(c) { return !c ? "" : c.charAt(0) === "/" ? "file://" + c : c; }
    function _len(ms) { const s = Math.round(ms / 1000); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0"); }

    function _track(t, from) {
        return {
            key: "music:" + from + ":" + t.uri, kind: "music", title: t.name, jp: _isJp(t.name),
            meta: [t.artist, t.album, _len(t.ms)].filter(s => s !== ""),
            caption: t.name, detail: t.artist,
            thumb: _art(t.cover), glyph: "music_note",
            backdrop: _art(t.cover), backdropWide: false, posterAspect: 1,
            progress: -1, duration: "",
            primary: "Play", primaryIcon: "play_arrow", secondary: "Album", alt: "Like", altIcon: "favorite",
            pills: [t.artist, t.album].filter(s => s !== ""), list: [], uri: t.uri,
            // what to play: the track inside its album, else the track alone
            play: t.albumUri || t.uri, at: t.albumUri ? t.uri : "0",
            // its details list the album around it
            listTitle: t.album ? "From " + t.album : "", lazy: t.albumUri ? { op: "album_tracks", target: t.albumUri.split(":").pop() } : null
        };
    }
    function _list(p, kind) {
        const n = p.total || 0;
        return {
            key: "music:" + kind + ":" + p.uri, kind: "music", title: p.name, jp: _isJp(p.name),
            meta: [kind === "album" ? p.artist : "Playlist" + (p.owner ? " · " + p.owner : ""), n + " songs", p.year || ""].filter(s => s !== ""),
            caption: p.name, detail: kind === "album" ? p.artist : n + " songs",
            thumb: _art(p.cover), glyph: kind === "album" ? "album" : "queue_music",
            backdrop: _art(p.cover), backdropWide: false, posterAspect: 1,
            progress: -1, duration: "",
            primary: "Play", primaryIcon: "play_arrow", secondary: "Tracks", alt: "Shuffle", altIcon: "shuffle",
            pills: [kind === "album" ? "Album" : "Playlist", n + " songs"].concat(kind === "album" && p.year ? [p.year] : []),
            list: [], play: p.uri, at: "0",

            // the tracks come when the details open (expand)
            lazy: kind === "album" || p.readable ? { op: kind === "album" ? "album_tracks" : "playlist_items", target: p.id } : null
        };
    }

    function _artist(a) {
        return {
            key: "music:artist:" + a.uri, kind: "music", artist: true, title: a.name, jp: _isJp(a.name),
            meta: ["Artist"], caption: a.name, detail: "Artist",
            thumb: _art(a.cover), glyph: "person", backdrop: _art(a.cover), backdropWide: false, posterAspect: 1,
            // a person: round, as everywhere in TV (channel avatars); shapes without a meaning stay off the covers
            progress: -1, duration: "", artShape: "circle", artFocus: "cookie9",
            primary: "Play", primaryIcon: "play_arrow", secondary: "Songs", alt: "", altIcon: "",
            pills: ["Artist"], list: [], play: a.uri, at: "0", listTitle: "Popular",
            lazy: { op: "artist_popular", target: a.id, name: a.name }
        };
    }

    // the tracks of a playlist or album, as a details list; done(item with list) once they are in
    function expand(item, done) {
        if (!item.lazy)
            return;
        worker.request(Object.assign({ offset: 0, limit: 50 }, item.lazy), d => {
            if (!d)
                return;
            const items = d.items || [], uris = items.map(t => t.uri);
            // an artist's popular songs play as a list from the picked one (an artist context won't start at a track)
            const list = items.map((t, i) => ({
                n: (t.pos ?? i) + 1, title: t.name, len: _len(t.ms), done: false, progress: 0,
                thumb: _art(t.cover),
                current: t.uri === (item.uri || Soloist.trackUri),
                play: item.artist ? uris.slice(i).join(",") : item.play, at: item.artist ? "0" : t.uri, sub: t.artist
            }));
            done(Object.assign({}, item, { list: list, lazy: null }));
        });
    }

    // ---- the player: TV drives Soloist itself (soloistd, Connect device "Quickshell"), the main shell isn't asked.
    // Both shells watch the one daemon (Spotify plays one stream per account), so a song started here shows in the
    // bar too. Plays go through TV's own worker; the daemon's `ctl` does the transport.
    readonly property string device: "Quickshell"
    readonly property var player: Soloist.player
    readonly property bool hasTrack: Soloist.usable
    readonly property bool playing: hasTrack && player.playbackState === MprisPlaybackState.Playing

    // a context (album / playlist uri) at `at` (a track uri or an index), or comma-separated track uris from `at`.
    // Soloist often drops a playlist started at an offset (loads the track, then goes idle with no context; see
    // Services/Spotify.qml playContext): when the track list is known, it is played as plain uris if that happens.
    function play(target, at, fallback) {
        if (!target)
            return false;
        const n = /^\d+$/.test(String(at)) ? Number(at) : at;
        if (target.indexOf(",") >= 0 || target.startsWith("spotify:track:")) {
            _fallback = null;
            _send("play", { uris: target.split(","), offset: Number(n) || 0 });
        } else {
            _fallback = fallback && fallback.length ? { uris: fallback, until: Date.now() + 5000 } : null;
            // an artist context takes no offset (the API refuses one)
            _send("play", { context: target, offset: target.startsWith("spotify:artist:") ? undefined : n === "" || n === undefined ? 0 : n });
        }
        return true;
    }
    property var _fallback: null
    Connections {
        target: Soloist
        function onTrackUriChanged() {
            const f = mu._fallback;
            if (!f || Soloist.trackUri !== "")
                return;
            mu._fallback = null;
            if (Date.now() < f.until)
                mu._send("play", { uris: f.uris, offset: 0 });
        }
    }
    // the uris from track `at` on, out of a details list (rows carry `at` = their track uri): the fallback above
    function tailOf(list, at) {
        const uris = (list || []).map(e => e.at).filter(u => typeof u === "string" && u.startsWith("spotify:track:"));
        const i = uris.indexOf(at);
        return i < 0 ? [] : uris.slice(i, i + 100);
    }
    function addToQueue(uri) { _send("queue_add", { uri: uri }, () => queueTimer.restart()); }

    // a play-type request to the device. Spotify sometimes loses Soloist's Connect device (it plays on, but the Web
    // API lists none and won't reach it): restart the daemon, wait for the device, and send once more (as the main
    // shell's Spotify does; a restart cuts the music, so it is the last resort)
    signal failed(string message)
    function _send(op, args, ok, again) {
        worker.request(Object.assign({}, args, { op: op, device: device }), (d, raw) => {
            if (d) {
                if (ok) ok(d);
                return;
            }
            const m = raw && raw.error || "";
            if (raw && raw.code === 404 && /device/i.test(m) && !again)
                _revive(() => _send(op, args, ok, true), () => mu.failed(m));
            else if (raw && raw.code === 429)
                mu.failed("Spotify is busy, try again in a bit");
            else
                mu.failed(m || "Spotify didn't answer");
        });
    }
    property var _reviveWait: []
    property int _reviveTries: 0
    function _revive(again, fail) {
        _reviveWait = _reviveWait.concat([{ again: again, fail: fail }]);
        if (reviveTimer.running)
            return;
        Soloist.restart();
        _reviveTries = 0;
        reviveTimer.start();
    }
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
            if (++mu._reviveTries > 16) {
                mu._revived(false);
                return;
            }
            worker.request({ op: "devices" }, d => {
                if (reviveTimer.running && d && d.items.some(x => x.name === mu.device || x.id === mu.device))
                    mu._revived(true);
            });
        }
    }

    // transport (straight to the daemon, no Web API quota)
    function toggle() { if (hasTrack) player.togglePlaying(); else if (recent.length) play(recent[0].play, recent[0].at); }
    function next() { player.next(); }
    function prev() { player.previous(); }
    // seconds; Soloist's player seeks when its position is written
    function seek(sec) { player.position = Math.max(0, Math.min(player.length || 0, sec)); }
    function seekBy(d) { seek((player.position || 0) + d); }
    function setShuffle(on) { player.shuffle = on; }
    // off → context → track → off
    function cycleRepeat() { player.loopState = player.loopState === MprisLoopState.None ? MprisLoopState.Playlist
        : player.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None; }
    function skipTo(n) { Soloist.skip(n); }

    // ---- the queue, from the daemon (`ctl queue --json`): read when the track changes while someone shows it
    // (`queueWanted`), never polled. Rows: {uri, title, artist, art, from: "context" | "queue"}
    property var queue: []
    property var history: []
    property int queueWanted: 0
    onQueueWantedChanged: if (queueWanted > 0) queueTimer.restart()
    Connections {
        target: Soloist
        function onTrackUriChanged() { if (mu.queueWanted > 0) queueTimer.restart(); }
    }
    Timer {
        id: queueTimer
        interval: 400
        onTriggered: { queueProc.running = false; queueProc.running = true; }
    }
    Process {
        id: queueProc
        command: [Soloist.bin, "ctl", "queue", "--json", "40"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const o = JSON.parse(text);
                    mu.queue = (o.upcoming || []).map(mu._qrow).filter(r => r);
                    mu.history = (o.previous || []).map(mu._qrow).filter(r => r);
                } catch (e) {}
            }
        }
    }
    function _qrow(e) {
        const it = e && e.item;
        if (!it || !it.uri)
            return null;
        const d = it.decorations || {};
        return {
            uri: it.uri, from: e.source || "", title: d.identity ? d.identity.name : "",
            artist: (d.creators || []).map(c => c.entity.decorations.identity.name).join(", "),
            art: d.visual_identity ? Soloist.pickCover(d.visual_identity.cover) : "",
            ms: d.playback ? d.playback.duration_ms : 0
        };
    }

    // ---- liked songs: {uri: true/false}, asked in 250 ms batches; a change shows at once (optimistic)
    property var likedSet: ({})
    property var _likeAsk: []
    function checkLiked(uris) {
        const ask = (uris || []).filter(u => u && likedSet[u] === undefined && _likeAsk.indexOf(u) < 0);
        if (ask.length === 0)
            return;
        _likeAsk = _likeAsk.concat(ask);
        likeBatch.restart();
    }
    Timer {
        id: likeBatch
        interval: 250
        onTriggered: {
            const ask = mu._likeAsk.slice(0, 40);
            mu._likeAsk = mu._likeAsk.slice(40);
            if (mu._likeAsk.length)
                likeBatch.restart();
            worker.request({ op: "library_contains", uris: ask }, d => {
                if (!d)
                    return;
                const next = Object.assign({}, mu.likedSet);
                for (const u in d)
                    next[u] = !!d[u];
                mu.likedSet = next;
            });
        }
    }
    function setLiked(uri, on, done) {
        const was = likedSet[uri];
        const next = Object.assign({}, likedSet);
        next[uri] = on;
        likedSet = next;
        worker.request({ op: on ? "library_save" : "library_remove", uris: [uri] }, d => {
            if (!d) {
                const back = Object.assign({}, mu.likedSet);
                back[uri] = was;
                mu.likedSet = back;
            }
            if (done) done(!!d);
        });
    }
    Connections {
        target: Soloist
        function onTrackUriChanged() { if (Soloist.trackUri) mu.checkLiked([Soloist.trackUri]); }
    }

    // ---- the tint: Music's colours come from the art behind it (TvState.tintUrl: the hero's or the song's cover),
    // as the desktop player's do (Services/Spotify.qml coverHs): a remote cover is fetched once into <cache>/tv/
    // spotify-art (its own folder: the main shell prunes its own), then quantized at 64 px. tintHs = {h, s} or null.
    property string tintUrl: ""
    onTintUrlChanged: _tint()
    property string _tintFile: ""
    function _tint() {
        const u = tintUrl;
        if (!u)
            return;
        if (u.startsWith("file://") || u.startsWith("/")) {
            _tintFile = u.startsWith("/") ? "file://" + u : u;
            return;
        }
        const name = u.split("/").pop().replace(/[^A-Za-z0-9]/g, "");
        if (!name)
            return;
        tintFetch.want = name;
        tintFetch.exec({
            command: ["sh", "-c", 'f="$1/$2.jpg"; mkdir -p "$1" || exit 1; '
                + 'if [ ! -s "$f" ]; then curl -sfL --max-time 15 -o "$f.part" "$3" && mv "$f.part" "$f" || { rm -f "$f.part"; exit 1; }; fi; '
                + 'find "$1" -type f -mtime +7 -delete; printf "%s\\n" "$f"',
                "sh", Paths.cache + "/tv/spotify-art", name, u]
        });
    }
    Process {
        id: tintFetch
        property string want: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim();
                // a fetch that finished after the next one started is not this cover
                if (f !== "" && f.endsWith("/" + tintFetch.want + ".jpg"))
                    mu._tintFile = "file://" + f;
            }
        }
    }
    ColorQuantizer {
        id: quant
        source: mu._tintFile
        depth: 3
        rescaleSize: 64
    }
    // the most colourful of the cover's colours that is not nearly black or white; a grey cover stays grey
    readonly property var tintHs: {
        const cs = quant.colors;
        let best = null, score = -1;
        for (let i = 0; cs && i < cs.length; i++) {
            const c = cs[i], l = c.hslLightness;
            const sc = c.hslSaturation * (1 - Math.abs(l - 0.5));
            if (sc > score) {
                score = sc;
                best = c;
            }
        }
        if (!best)
            return null;
        return { h: Math.max(0, best.hslHue), s: best.hslSaturation < 0.12 ? 0.04 : Math.min(0.85, best.hslSaturation) };
    }

    // ---- search (TV's search page, Spotify scope): typed buckets (artists, songs, albums) + persisted recents ----
    property var results: []
    property var artistResults: []
    property var trackResults: []
    property var albumResults: []
    property var searchRecent: []
    property string query: ""
    property bool searching: false
    property string searchError: ""
    FileView {
        id: searchFile
        path: Paths.state + "/tv-spotify-searches.json"
        printErrors: false
        onLoaded: {
            try {
                const a = JSON.parse(text());
                if (Array.isArray(a))
                    mu.searchRecent = a.filter(x => typeof x === "string");
            } catch (e) {}
        }
    }
    function search(q) {
        q = (q || "").trim();
        if (q === "")
            return;
        if (auth === "signed_out") {
            query = q;
            searching = false;
            searchError = "Sign in to Spotify in the desktop app first";
            artistResults = [];
            trackResults = [];
            albumResults = [];
            results = [];
            return;
        }
        query = q;
        searching = true;
        searchError = "";
        searchRecent = [q].concat(searchRecent.filter(x => x !== q)).slice(0, 12);
        searchFile.setText(JSON.stringify(searchRecent));
        worker.request({ op: "search", q: q }, (d, raw) => {
            if (q !== mu.query)
                return;
            mu.searching = false;
            if (!d) {
                mu.artistResults = [];
                mu.trackResults = [];
                mu.albumResults = [];
                mu.results = [];
                mu.searchError = raw && raw.code === 429 ? "Spotify is busy, try again in a bit"
                    : (raw && raw.error) ? raw.error : "Spotify didn't answer";
                return;
            }
            const keySearch = it => Object.assign(it, { key: it.key.replace("music:", "music:search:") });
            const artists = (d.artists || []).slice(0, 6).map(a => keySearch(mu._artist(a)));
            const tracks = (d.tracks || []).slice(0, 10).map(t => Object.assign(keySearch(mu._track(t, "search")), {
                duration: mu._len(t.ms || 0),
                albumName: t.album || ""
            }));
            const albums = (d.albums || []).slice(0, 8).map(a => keySearch(mu._list(a, "album")));
            mu.artistResults = artists;
            mu.trackResults = tracks;
            mu.albumResults = albums;
            mu.results = artists.concat(tracks).concat(albums);
        });
    }

    // ---- the song for Home's tile: { title, artist, album, art, length, position, at, playing, from }, or null.
    // Spotify comes from TV's own Soloist; another player (browser, mpv) is pushed by the main shell over IPC
    // `tv song` (Services/Tv.qml), whose Spotify pushes are ignored here (this side knows it first-hand).
    property var _pushed: null
    function setSong(json) {
        let o = null;
        try {
            o = JSON.parse(json);
        } catch (e) {}
        _pushed = o && o.title && o.from !== "Spotify" ? o : null;
    }
    readonly property var song: hasTrack ? {
        title: player.trackTitle, artist: player.trackArtist, album: player.trackAlbum, art: player.trackArtUrl,
        length: player.length, position: player.anchorPos, at: player.anchorAt, playing: playing, from: "Spotify"
    } : _pushed
    // seconds into the song now (call it from a 1 s tick while it plays; it isn't a binding on the clock)
    function songPos() {
        const s = song;
        if (!s)
            return 0;
        const p = s.position + (s.playing ? (Date.now() - s.at) / 1000 : 0);
        return s.length > 0 ? Math.min(s.length, p) : p;
    }
    // play / pause it: Spotify here, another player through the main shell's `tv songToggle`
    readonly property string mainShell: Quickshell.env("QS_TV_MAIN") || (Quickshell.env("HOME") + "/.config/quickshell/shell.qml")
    function toggleSong() {
        if (hasTrack || !_pushed) {
            toggle();
            return true;
        }
        if (mainShell === "none")
            return false;
        toggler.command = ["qs", "ipc", "-p", mainShell, "call", "tv", "songToggle"];
        toggler.running = true;
        return true;
    }
    Process { id: toggler }

    // the second pill: Like a song (saved to the library), Shuffle a list (its loaded tracks, shuffled here and
    // played as a queue, so no player setting changes)
    function like(uri, done) { setLiked(uri, true, done); }
    function shuffle(item) {
        const uris = (item.list || []).map(e => e.at).filter(u => typeof u === "string" && u.startsWith("spotify:track:"));
        if (uris.length === 0)
            return play(item.play, "0");
        for (let i = uris.length - 1; i > 0; i--) {
            const j = Math.floor(Math.random() * (i + 1));
            [uris[i], uris[j]] = [uris[j], uris[i]];
        }
        return play(uris.join(","), "0");
    }
}
