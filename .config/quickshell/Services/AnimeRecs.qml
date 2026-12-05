pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.Services

// The shell's own anime suggestions (scripts/anime_recs.py has the algorithm; plan
// ~/.claude/plans/improve-anime-suggestion-based-transient-garden-of-376142f7-980f-4c66-a4d7-62b63d5ad298.md).
// This service owns two things TV only reads: the hearts (immersion/anime-favorites.json, never sent to AniList)
// and the seeds: every anime show with its AniList ids and behaviour signals from Immersion (minutes, days you
// came back, rewatched episodes, progress), sent to the script on stdin, which keeps them in anime-seeds.json.
// The ranked list lands in immersion/anime-recs.json; `items` mirrors it (TV reads the same file).
// `rank` (no API calls) runs whenever the seeds change; `refresh` asks the network for what is stale (AniList recs
// a day, MyAnimeList recs a week, your AniList list 3 h) and runs every 3 h.
Singleton {
    id: ar

    readonly property string script: Quickshell.shellDir + "/scripts/anime_recs.py"
    readonly property string dir: Paths.state + "/immersion"

    // [{id, title, romaji, becauseOf, seedKey, seedId, seedSignal, sharedTag, reason, sources: ["anilist","mal"],
    //   matchScore 0-100, planning, cover (file path or ""), coverUrl, format, episodes, score, genres, year, siteUrl}]
    property var items: []
    // strongest seeds [{key, name, id, w, minutes, days, heart, alfav, note ("" | "stalled" | "dropped")}]
    property var seeds: []
    // your top AniList tags, strongest first
    property var taste: []
    // {anilist: ok|limited|error, mal: ok|off|limited|error}
    property var sources: ({ anilist: "ok", mal: "off" })
    property real at: 0
    readonly property bool loading: fetchProc.running
    property string error: ""
    readonly property bool malSaving: malProc.running
    property string malError: ""
    property bool malSaved: false
    // hearts: [{keys: [show keys], ids: [AniList ids], at}]
    property var favorites: []
    property string _seedSig: ""
    property bool _favLoaded: false

    function _overlap(a, b) {
        return (a || []).some(x => (b || []).indexOf(x) >= 0);
    }
    // a show is hearted when one of its folder keys or AniList ids is
    function isFavorite(keys, ids) {
        return favorites.some(f => _overlap(f.keys, keys) || _overlap(f.ids, ids));
    }
    function _alIds(show) {
        const ids = [];
        (show.parts || []).forEach(p => {
            const id = Number(p.alId);
            if (Number.isInteger(id) && id > 0 && ids.indexOf(id) < 0)
                ids.push(id);
        });
        return ids;
    }
    function _show(key) {
        return Immersion.seriesList.find(s => s && s.kind === undefined && s.parts
                                         && (s.key === key || (s.memberKeys || []).indexOf(key) >= 0)) || null;
    }
    // what a key names: a show's folder key (any member of a merged card), or "al:<AniList id>"
    function _target(key) {
        const k = String(key || "");
        if (k.indexOf("al:") === 0) {
            const id = Number(k.slice(3));
            return Number.isInteger(id) && id > 0 ? { keys: [], ids: [id] } : null;
        }
        const s = _show(k);
        return s ? { keys: s.memberKeys || [s.key], ids: _alIds(s) } : (k ? { keys: [k], ids: [] } : null);
    }
    function favoriteOf(key) {
        const t = _target(key);
        return !!t && isFavorite(t.keys, t.ids);
    }
    // heart or un-heart a show; returns the new state
    function toggleFavorite(key) {
        const t = _target(key);
        if (!t)
            return false;
        const hit = favorites.findIndex(f => _overlap(f.keys, t.keys) || _overlap(f.ids, t.ids));
        if (hit >= 0)
            favorites = favorites.filter((f, i) => i !== hit);
        else
            favorites = favorites.concat([{ keys: t.keys, ids: t.ids, at: Math.floor(Date.now() / 1000) }]);
        favFile.setText(JSON.stringify({ items: favorites }));
        seedSoon.restart();
        return hit < 0;
    }

    // the seeds object (anime_recs.py's anime-seeds.json)
    function _seeds() {
        const shows = [];
        Immersion.seriesList.forEach(s => {
            if (!s || s.kind !== undefined || !s.parts)
                return;
            const ids = _alIds(s);
            if (ids.length === 0)
                return;
            const parts = s.parts.filter(p => Number.isInteger(Number(p.alId)) && Number(p.alId) > 0).map(p => ({
                id: Number(p.alId), watched: p.watchedEp || 0, total: p.total || 0, minutes: Math.round((p.minutes || 0) * 10) / 10
            }));
            shows.push({ key: s.key, name: s.name, ids: ids, favorite: isFavorite(s.memberKeys || [s.key], ids),
                         minutes: Math.round((s.minutes || 0) * 10) / 10, days: s.days || 0, rewatched: s.rewatched || 0,
                         last: s.last || 0, firstAt: s.firstAt || 0, parts: parts });
        });
        // roots: the anime folders, so nothing already on disk is suggested even when it was never matched
        return { shows: shows, dismissed: (Immersion.dismissedRecs || []).map(Number),
                 watched: (Immersion.watchedRecs || []).map(Number), roots: Immersion.animeRoots };
    }
    // re-rank from the caches (no network); skipped when the seeds didn't change
    function rank(force) {
        if (!_favLoaded)
            return;
        const seeds = _seeds();
        const sig = JSON.stringify(seeds);
        if (!force && sig === _seedSig)
            return;
        _seedSig = sig;
        seeds.at = Math.floor(Date.now() / 1000);
        rankProc.run(seeds);
    }
    // ask the network for what is stale (force: everything), then rank
    function refresh(force) {
        if (!_favLoaded)
            return;
        const seeds = _seeds();
        _seedSig = JSON.stringify(seeds);
        seeds.at = Math.floor(Date.now() / 1000);
        fetchProc.extra = force ? ["--force"] : [];
        fetchProc.run(seeds);
    }

    // a network pass when the list is over 3 h old (opening the immersion popup, "next suggestion")
    function refreshIfStale() {
        if (!loading && Date.now() / 1000 - at > 3 * 3600)
            refresh(false);
    }

    // one run of the script at a time per command; a request that arrives meanwhile runs afterwards
    component Runner: Process {
        id: r
        property string sub
        property var extra: []
        property var queued: null
        property string payload: ""
        command: ["python3", "-I", ar.script, sub].concat(extra)
        stdinEnabled: true
        stdout: StdioCollector {
            onStreamFinished: {
                const line = text.trim().split("\n").pop() || "";
                try {
                    const o = JSON.parse(line);
                    ar.error = o.ok ? "" : (o.error || "anime_recs.py failed");
                } catch (e) {
                    ar.error = line ? "anime_recs.py: bad output" : "anime_recs.py gave no answer";
                }
                ar._reread();
            }
        }
        onStarted: {
            write(payload);
            stdinEnabled = false;
        }
        onRunningChanged: {
            if (!running) {
                stdinEnabled = true;
                if (queued !== null) {
                    const q = queued;
                    queued = null;
                    run(q);
                }
            }
        }
        function run(obj) {
            if (running) {
                queued = obj;
                return;
            }
            payload = JSON.stringify(obj);
            running = true;
        }
    }
    // store a MyAnimeList client ID via scripts/anime_recs.py malclient (validates + writes mal-auth.json 600),
    // then force-refresh recs so MAL joins the pool immediately
    function clearMalState() {
        malError = "";
        malSaved = false;
    }
    function saveMalClient(clientId) {
        const cid = String(clientId || "").trim();
        malError = "";
        malSaved = false;
        if (cid === "") {
            malError = "Paste a MyAnimeList client ID";
            return;
        }
        if (malProc.running)
            return;
        malProc.payload = JSON.stringify({ clientId: cid });
        malProc.running = true;
    }
    Process {
        id: malProc
        property string payload: ""
        command: ["python3", "-I", ar.script, "malclient"]
        stdinEnabled: true
        stdout: StdioCollector {
            onStreamFinished: {
                const line = text.trim().split("\n").pop() || "";
                try {
                    const o = JSON.parse(line);
                    if (o.ok) {
                        ar.malSaved = true;
                        ar.malError = "";
                        ar.refresh(true);
                    } else {
                        ar.malError = o.error || "MyAnimeList didn't accept that client ID";
                    }
                } catch (e) {
                    ar.malError = line ? "anime_recs.py: bad output" : "anime_recs.py gave no answer";
                }
            }
        }
        onStarted: {
            write(payload);
            stdinEnabled = false;
        }
        onRunningChanged: {
            if (!running)
                stdinEnabled = true;
        }
    }

    // a watch can miss the file's first creation
    function _reread() { recsFile.reload(); }
    Runner { id: rankProc; sub: "rank" }
    Runner { id: fetchProc; sub: "fetch" }

    Timer {
        id: seedSoon
        interval: 5000
        onTriggered: ar.rank(false)
    }
    // the first network pass a little after start (Immersion and AniList have read their files by then), then every 3 h
    Timer {
        interval: 45000
        running: ar._favLoaded
        onTriggered: ar.refresh(false)
    }
    Timer {
        interval: 3 * 3600 * 1000
        running: true
        repeat: true
        onTriggered: ar.refresh(false)
    }
    Connections {
        target: Immersion
        function onSeriesListChanged() { seedSoon.restart(); }
        function onDismissedRecsChanged() { seedSoon.restart(); }
        function onWatchedRecsChanged() { seedSoon.restart(); }
    }

    FileView {
        id: favFile
        path: ar.dir + "/anime-favorites.json"
        printErrors: false
        atomicWrites: true
        onLoaded: {
            try {
                const o = JSON.parse(text() || "{}");
                ar.favorites = Array.isArray(o.items) ? o.items.filter(f => f && (Array.isArray(f.keys) || Array.isArray(f.ids))) : [];
            } catch (e) {
                ar.favorites = [];
            }
            ar._favLoaded = true;
            seedSoon.restart();
        }
        onLoadFailed: {
            ar._favLoaded = true;
            seedSoon.restart();
        }
    }
    FileView {
        id: recsFile
        path: ar.dir + "/anime-recs.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const o = JSON.parse(text() || "{}");
                ar.items = Array.isArray(o.items) ? o.items : [];
                ar.seeds = Array.isArray(o.seeds) ? o.seeds : [];
                ar.taste = Array.isArray(o.taste) ? o.taste : [];
                ar.sources = o.sources || ({ anilist: "ok", mal: "off" });
                ar.at = Number(o.at) || 0;
            } catch (e) {}
        }
    }

    IpcHandler {
        target: "recs"
        // heart / un-heart a show by folder key (or "al:<AniList id>"); prints on|off
        function favorite(key: string): string { return ar.toggleFavorite(key) ? "on" : "off"; }
        function isFavorite(key: string): string { return ar.favoriteOf(key) ? "on" : "off"; }
        // skip a suggestion by AniList id (Immersion's dismissed list, with its Undo toast); TV calls this
        function dismiss(id: string): string {
            const n = Number(id);
            if (!Number.isInteger(n) || n <= 0)
                return "bad id";
            Immersion.dismissRec(n);
            return "ok";
        }
        // mark a suggestion watched by AniList id (hidden with its franchise, COMPLETED on AniList; Undo toast)
        function watched(id: string): string {
            const n = Number(id);
            if (!Number.isInteger(n) || n <= 0)
                return "bad id";
            Immersion.markRecWatched(n);
            return "ok";
        }
        function favorites(): string { return JSON.stringify(ar.favorites); }
        function refresh(): void { ar.refresh(true); }
        function rank(): void { ar.rank(true); }
        function dump(): string {
            return JSON.stringify({
                at: ar.at, loading: ar.loading, error: ar.error, sources: ar.sources, taste: ar.taste, seeds: ar.seeds,
                items: ar.items.map(it => ({ id: it.id, title: it.title, reason: it.reason, matchScore: it.matchScore,
                                             sources: it.sources, planning: it.planning }))
            });
        }
    }
}
