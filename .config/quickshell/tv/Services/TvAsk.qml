pragma Singleton
import QtQuick
import Quickshell
import qs

// "Ask Gemini" Couch Concierge service (Arc 5 / G6).
// Talks to tv/scripts/gemini_tv.py via LineWorker. Serializes a compact catalog from
// local Anime, Manga, Games, YouTube, and Music, resolves returned keys back to real
// playable TvData items, and falls back gracefully to TvWatchlist.matchQuery() when offline/no key.
Singleton {
    id: ak

    property bool hasKey: false
    property string model: "gemini-4-hydrogen"
    property string keySource: "none"
    property bool loading: false
    property bool testingKey: false
    property string keyTest: ""       // "" | "ok" | "missing" | error string

    property string lastQuery: ""
    property string reply: ""
    property string mood: ""
    property var picks: []            // [{ item, reason }]
    property string error: ""
    property var history: []          // recent queries (up to 6)

    readonly property var suggestions: [
        "Something short & funny",
        "A game I haven't played yet",
        "Cozy anime to wind down",
        TvWatchlist.vibeMeta.askHypeSuggestion,
        "Deep story to get lost in"
    ]

    LineWorker {
        id: worker
        command: ["python3", "-I", Quickshell.shellDir + "/scripts/gemini_tv.py"]
        waitReady: true
        onEvent: obj => {
            if (obj.ready) {
                ak.hasKey = !!obj.hasKey;
                if (obj.model) ak.model = obj.model;
                ak.keySource = obj.source || "none";
            }
        }
    }

    function refreshStatus() {
        worker.request({ op: "status" }, r => {
            if (r && r.ok && r.data) {
                ak.hasKey = !!r.data.hasKey;
                if (r.data.model) ak.model = r.data.model;
                ak.keySource = r.data.source || "none";
            }
        });
    }

    function setKey(k, done) {
        worker.request({ op: "setKey", key: String(k || "") }, r => {
            if (r && r.ok && r.data) {
                ak.hasKey = !!r.data.hasKey;
                ak.keySource = r.data.source || "none";
                ak.keyTest = "";
            }
            if (done) done(!!(r && r.ok), r ? (r.data || r.error) : "failed");
        });
    }

    function testKey(done) {
        testingKey = true;
        worker.request({ op: "testKey" }, r => {
            ak.testingKey = false;
            ak.keyTest = (r && r.ok && r.data) ? String(r.data.status || "") : (r ? String(r.error || "error") : "error");
            if (done) done(ak.keyTest === "ok", ak.keyTest);
        });
    }

    function _buildCatalog() {
        const map = {};
        const list = [];
        function push(arr) {
            if (!arr) return;
            for (let i = 0; i < arr.length; i++) {
                const it = arr[i];
                if (!it || !it.key || map[it.key]) continue;
                map[it.key] = it;
                const ex = (it.kind === "anime" && it.anilistId) ? TvAnime.extrasOf(it.anilistId) : null;
                list.push({
                    key: it.key,
                    kind: it.kind || "",
                    title: it.title || "",
                    detail: it.detail || "",
                    genres: (it.genres && it.genres.length) ? it.genres : (ex && ex.genres ? ex.genres : []),
                    duration: it.duration || ""
                });
            }
        }
        push(TvAnime.continueItems);
        push(TvAnime.library);
        push(TvGames.items);
        push(TvYouTube.resumeItems);
        push(TvYouTube.later);
        push(TvYouTube.subs);
        push(TvManga.continueItems);
        push(TvManga.library);
        push(TvMusic.recent);
        push(TvMusic.playlists);
        return { map: map, list: list };
    }

    function ask(query) {
        const q = String(query || "").trim();
        if (!q)
            return;
        lastQuery = q;
        error = "";
        history = [q].concat(history.filter(x => x !== q)).slice(0, 6);

        if (!hasKey) {
            const loc = TvWatchlist.matchQuery(q);
            reply = loc.reply;
            mood = loc.mood;
            picks = loc.picks;
            loading = false;
            return;
        }

        const cat = _buildCatalog();
        loading = true;
        worker.request({ op: "ask", query: q, catalog: cat.list }, r => {
            ak.loading = false;
            if (!r || !r.ok || !r.data) {
                const err = r ? String(r.error || "Gemini didn't answer") : "Gemini didn't answer";
                if (err === "no_key") {
                    ak.hasKey = false;
                    const loc = TvWatchlist.matchQuery(q);
                    ak.reply = loc.reply;
                    ak.mood = loc.mood;
                    ak.picks = loc.picks;
                    return;
                }
                ak.error = err;
                const loc = TvWatchlist.matchQuery(q);
                ak.reply = "Offline fallback: " + err;
                ak.mood = loc.mood;
                ak.picks = loc.picks;
                return;
            }
            const d = r.data;
            ak.reply = d.reply || "";
            ak.mood = d.mood || "Picks";
            const resolved = [];
            for (const p of (d.picks || [])) {
                if (cat.map[p.key])
                    resolved.push({ item: cat.map[p.key], reason: p.reason || "" });
            }
            ak.picks = resolved;
        });
    }

    function clear() {
        lastQuery = "";
        reply = "";
        mood = "";
        picks = [];
        error = "";
        loading = false;
    }

    Component.onCompleted: refreshStatus()
}
