pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// Weekly Airing & Live Guide (Arc 4 / G5):
// - 7-day anime airing schedule from scripts/anilist.py guide (cached in anilist-guide.json)
// - the anime suggestions for TvAnimePage: the main shell's own ranking (Services/AnimeRecs.qml,
//   scripts/anime_recs.py), read-only from immersion/anime-recs.json
// - the hearts on anime shows: read-only from immersion/anime-favorites.json; toggled through the main shell's
//   IPC (`recs favorite <showKey>`), which owns the file
// - YouTube Live / Upcoming streams from TvYouTube.loadLive()
Singleton {
    id: gd

    property var airing: []
    // [{id, title, romaji, becauseOf, seedKey, seedId, seedSignal, sharedTag, reason, sources: ["anilist","mal"],
    //   matchScore 0-100, planning, cover, format, episodes, score, genres, year, siteUrl}], best first
    property var recommendations: []
    // your top AniList tags, strongest first
    property var taste: []
    // hearts: [{keys: [show keys], ids: [AniList ids], at}]
    property var favorites: []
    // optimistic local heart toggles (key -> bool), cleared when anime-favorites.json reloads from the main shell
    property var _optFav: ({})
    function isFavorite(keys, ids) {
        const has = (a, b) => (a || []).some(x => (b || []).indexOf(x) >= 0);
        return favorites.some(f => has(f.keys, keys) || has(f.ids, ids));
    }
    // the stable key passed to the main shell's `recs favorite <key>` for a library/franchise/rec item
    function favoriteKeyOf(it) {
        if (!it)
            return "";
        if (it.showKey)
            return String(it.showKey);
        if (it.cont && it.cont.showKey)
            return String(it.cont.showKey);
        if (Array.isArray(it.parts)) {
            for (let i = 0; i < it.parts.length; i++) {
                if (it.parts[i] && it.parts[i].showKey)
                    return String(it.parts[i].showKey);
            }
        }
        const id = Number(it.alId || it.anilistId || 0);
        return id > 0 ? ("al:" + id) : "";
    }
    // a library or franchise item (TvAnime: showKey, alId, parts) is hearted
    function itemFavorite(it) {
        if (!it)
            return false;
        const keys = [];
        const ids = [];
        const add = x => {
            if (!x)
                return;
            if (x.showKey && keys.indexOf(x.showKey) < 0)
                keys.push(x.showKey);
            const id = Number(x.alId || x.anilistId || 0);
            if (id > 0 && ids.indexOf(id) < 0)
                ids.push(id);
        };
        add(it);
        if (it.cont)
            add(it.cont);
        if (Array.isArray(it.parts))
            it.parts.forEach(add);
        if (keys.length === 0 && ids.length === 0)
            return false;
        for (let i = 0; i < keys.length; i++) {
            if (_optFav[keys[i]] !== undefined)
                return !!_optFav[keys[i]];
        }
        for (let i = 0; i < ids.length; i++) {
            const ak = "al:" + ids[i];
            if (_optFav[ak] !== undefined)
                return !!_optFav[ak];
        }
        return isFavorite(keys, ids);
    }
    // heart / un-heart a show (its folder key, or "al:<AniList id>"); optimistic in TV while the main shell writes the file
    function toggleFavorite(showKey) {
        const k = String(showKey || "");
        if (!k)
            return false;
        const cur = _optFav[k] !== undefined ? !!_optFav[k]
            : k.indexOf("al:") === 0 ? isFavorite([], [Number(k.slice(3))])
            : isFavorite([k], []);
        const next = Object.assign({}, _optFav);
        next[k] = !cur;
        _optFav = next;
        _callMain(["recs", "favorite", k]);
        return !cur;
    }
    // skip a suggestion (AniList id): the main shell adds it to Immersion's dismissed list and re-ranks, and
    // anime-recs.json comes back without it a few seconds later
    function dismissRec(id) {
        if (Number(id) > 0)
            _callMain(["recs", "dismiss", String(id)]);
    }
    // optimistic hide + Undo window before flushing `recs dismiss` to the main shell
    property var _hiddenRecIds: []
    property int _pendingDismissId: 0
    Timer {
        id: dismissCommitTimer
        interval: 4500
        onTriggered: gd._commitPendingDismiss()
    }
    function _commitPendingDismiss() {
        const id = _pendingDismissId;
        if (id <= 0)
            return;
        _pendingDismissId = 0;
        dismissRec(id);
    }
    function skipRec(it) {
        const id = Number(it && (it.anilistId || it.id) || 0);
        if (id <= 0)
            return;
        if (_pendingDismissId > 0 && _pendingDismissId !== id) {
            dismissCommitTimer.stop();
            _commitPendingDismiss();
        }
        if (_hiddenRecIds.indexOf(id) < 0)
            _hiddenRecIds = _hiddenRecIds.concat([id]);
        _pendingDismissId = id;
        dismissCommitTimer.restart();
        TvState.sayAction("Suggestion skipped", "visibility_off", "Undo", () => gd.undoSkipRec(), 4500);
    }
    function undoSkipRec() {
        const id = _pendingDismissId;
        if (id <= 0)
            return;
        dismissCommitTimer.stop();
        _pendingDismissId = 0;
        _hiddenRecIds = _hiddenRecIds.filter(x => x !== id);
        TvState.say("Restored", "undo");
    }
    property var _callQueue: []
    function _callMain(args) {
        if (TvState.mainShell === "none")
            return;
        if (mainCall.running) {
            _callQueue = _callQueue.concat([args]);
            return;
        }
        mainCall.command = ["qs", "ipc", "-p", TvState.mainShell, "call"].concat(args);
        mainCall.running = true;
    }
    property var liveStreams: []
    property bool loading: false
    property bool loadingLive: false
    property int selectedDay: 0
    property string filter: "all"
    property real _at: 0
    property real _liveAt: 0

    function setFilter(f) {
        if (f === "all" || f === "mine")
            filter = f;
    }

    // 7-day buckets: [{ key, label, shortLabel, isToday, totalCount, mineCount, items }]
    readonly property var days: {
        const now = new Date();
        const startOfToday = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime() / 1000;
        const dayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
        const out = [];
        for (let d = 0; d < 7; d++) {
            const from = startOfToday + d * 86400;
            const to = from + 86400;
            const dt = new Date(from * 1000);
            const label = d === 0 ? "Today" : d === 1 ? "Tomorrow" : dayNames[dt.getDay()];
            const allItems = airing.filter(a => a.airingAt >= from && a.airingAt < to)
                .sort((a, b) => (b.inLibrary ? 1 : 0) - (a.inLibrary ? 1 : 0) || a.airingAt - b.airingAt);
            const mine = allItems.filter(a => a.inLibrary || a.inPlanning);
            out.push({
                key: "day-" + d,
                label: label,
                shortLabel: d === 0 ? "Today" : dayNames[dt.getDay()],
                isToday: d === 0,
                totalCount: allItems.length,
                mineCount: mine.length,
                items: filter === "mine" ? mine : allItems
            });
        }
        return out;
    }

    // Recommendations formatted as TvCard-compatible poster items for TvAnimePage
    readonly property var recItems: recommendations.filter(r => _hiddenRecIds.indexOf(r.id) < 0).map(r => {
        const title = r.title || r.romaji || "";
        const cov = r.cover ? "file://" + r.cover : "";
        return {
            key: "rec:anime:" + r.id,
            kind: "planning",
            anilistId: r.id,
            siteUrl: "https://anilist.co/anime/" + r.id,
            title: title,
            jp: /[぀-ヿ一-鿿]/.test(title),
            caption: title,
            detail: r.reason || (r.becauseOf ? ("Like " + r.becauseOf) : ((r.format || "TV") + (r.score ? " · " + r.score + "%" : ""))),
            meta: [r.format || "TV", r.year ? String(r.year) : "", r.score ? r.score + "%" : ""].filter(s => s !== ""),
            thumb: cov,
            thumbNarrow: false,
            poster: cov,
            backdrop: cov,
            backdropWide: false,
            glyph: "auto_awesome",
            progress: -1,
            duration: "",
            genres: r.genres || [],
            score: r.score || 0,
            becauseOf: r.becauseOf || "",
            reason: r.reason || "",
            seedKey: r.seedKey || "",
            seedSignal: r.seedSignal || "",
            sharedTag: r.sharedTag || "",
            sources: r.sources || ["anilist"],
            matchScore: r.matchScore || 0,
            planning: !!r.planning,
            format: r.format || "TV",
            year: r.year || 0,
            episodes: r.episodes || 0,
            primary: "Open AniList",
            primaryIcon: "open_in_new",
            secondary: "Details",
            pills: [r.format || "TV"].concat((r.genres || []).slice(0, 2)),
            list: []
        };
    })

    function countdown(airingAt) {
        const diff = Math.floor(airingAt - Date.now() / 1000);
        if (diff <= 0) return "Aired";
        const h = Math.floor(diff / 3600);
        const m = Math.floor((diff % 3600) / 60);
        if (h >= 24) {
            const d = Math.floor(h / 24);
            return "In " + d + "d " + (h % 24) + "h";
        }
        return h > 0 ? ("In " + h + "h " + m + "m") : ("In " + Math.max(1, m) + "m");
    }

    function timeStr(airingAt) {
        const d = new Date(airingAt * 1000);
        return String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0");
    }

    function airingSoon(airingAt) {
        const diff = Math.floor(airingAt - Date.now() / 1000);
        return diff > 0 && diff <= 3 * 3600;
    }

    function dayFraction(airingAt) {
        const d = new Date(airingAt * 1000);
        return Math.max(0, Math.min(1, (d.getHours() * 3600 + d.getMinutes() * 60 + d.getSeconds()) / 86400));
    }

    function refresh(force) {
        const now = Date.now();
        if (!loading && (force || now - _at > 3 * 3600 * 1000 || airing.length === 0)) {
            _at = now;
            loading = true;
            guideProc.command = ["python3", "-I", Quickshell.shellDir + "/../scripts/anilist.py", "guide"].concat(force ? ["--force"] : []);
            guideProc.running = true;
        }
        if (!loadingLive && (force || now - _liveAt > 5 * 60 * 1000)) {
            _liveAt = now;
            loadingLive = true;
            TvYouTube.loadLive(list => {
                gd.loadingLive = false;
                gd.liveStreams = list || [];
            });
        }
    }

    FileView {
        id: guideFile
        path: Paths.state + "/immersion/anilist-guide.json"
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text() || "{}");
                gd.airing = Array.isArray(d.airing) ? d.airing : [];
            } catch (e) {}
        }
    }

    Process {
        id: guideProc
        stdout: StdioCollector {
            onStreamFinished: {
                gd.loading = false;
                try {
                    const d = JSON.parse(text.trim() || "{}");
                    if (Array.isArray(d.airing))
                        gd.airing = d.airing;
                } catch (e) {}
            }
        }
        onExited: gd.loading = false
    }

    FileView {
        id: recsFile
        path: Paths.state + "/immersion/anime-recs.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text() || "{}");
                const items = Array.isArray(d.items) ? d.items : [];
                gd.recommendations = items;
                gd.taste = Array.isArray(d.taste) ? d.taste : [];
                // drop hidden ids once the re-ranked file has removed them
                const liveIds = items.map(x => x.id);
                gd._hiddenRecIds = gd._hiddenRecIds.filter(id => id === gd._pendingDismissId || liveIds.indexOf(id) >= 0);
            } catch (e) {}
        }
    }
    FileView {
        id: favFile
        path: Paths.state + "/immersion/anime-favorites.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const d = JSON.parse(text() || "{}");
                gd.favorites = Array.isArray(d.items) ? d.items : [];
                gd._optFav = ({});
            } catch (e) {}
        }
    }
    Process {
        id: mainCall
        // the main shell rewrites the file; a watch set up before the file existed may miss its creation
        onExited: {
            favFile.reload();
            if (gd._callQueue.length > 0) {
                const next = gd._callQueue[0];
                gd._callQueue = gd._callQueue.slice(1);
                gd._callMain(next);
            }
        }
    }
}
