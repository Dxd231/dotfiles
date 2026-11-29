pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// Weekly Airing & Live Guide (Arc 4 / G5):
// - 7-day anime airing schedule from scripts/anilist.py guide (cached in anilist-guide.json)
// - "Because you finished..." anime recommendations for TvAnimePage
// - YouTube Live / Upcoming streams from TvYouTube.loadLive()
Singleton {
    id: gd

    property var airing: []
    property var recommendations: []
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
    readonly property var recItems: recommendations.map(r => {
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
            detail: r.becauseOf ? ("Like " + r.becauseOf) : ((r.format || "TV") + (r.score ? " · " + r.score + "%" : "")),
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
                gd.recommendations = Array.isArray(d.recommendations) ? d.recommendations : [];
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
                    if (Array.isArray(d.recommendations))
                        gd.recommendations = d.recommendations;
                } catch (e) {}
            }
        }
        onExited: gd.loading = false
    }
}
