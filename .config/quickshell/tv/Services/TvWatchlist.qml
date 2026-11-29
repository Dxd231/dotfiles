pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// Unified Watchlist Hub (G3) + Offline Time-Aware Vibe Mood Scorer (S2).
// Merges YouTube Watch Later, AniList Planning (read-only cache + anilist.py planning),
// unstarted Manga, and unplayed Games. Also provides offline 5-mood scoring and fuzzy query matching.
Singleton {
    id: wl

    // "all" | "anime" | "youtube" | "manga" | "games"
    property string filter: "all"
    property var anilistPlanning: []
    property bool signedIn: false
    property bool loading: false
    property real _at: 0
    property date _now: new Date()

    Timer {
        id: periodClock
        interval: 60000
        repeat: true
        running: TvState.shown
        onTriggered: wl._now = new Date()
    }

    function refreshPeriod() {
        _now = new Date();
    }

    readonly property var moods: [
        { id: "quick",    label: "Quick Bite",  sub: "Under 15 min",     icon: "bolt",           shape: "pill" },
        { id: "cozy",     label: "Cozy & Chill", sub: "Warm & easy",     icon: "coffee",         shape: "clover4" },
        { id: "hype",     label: "Hype",         sub: "Action & energy", icon: "local_fire_department", shape: "sunny" },
        { id: "deep",     label: "Deep Dive",    sub: "Long & rich",     icon: "auto_stories",   shape: "cookie9" },
        { id: "surprise", label: "Surprise Me",  sub: "Hidden gems",     icon: "casino",         shape: "softBurst" }
    ]

    function moodIndexFor(id) {
        for (let i = 0; i < moods.length; i++) {
            if (moods[i].id === id)
                return i;
        }
        return 0;
    }

    function kindMeta(it) {
        const k = it ? (it.mediaKind || it.kind || "") : "";
        if (k === "anime" || k === "planning") return { label: "Anime", icon: "movie" };
        if (k === "game" || k === "games") return { label: "Game", icon: "sports_esports" };
        if (k === "manga") return { label: "Manga", icon: "menu_book" };
        if (k === "youtube") return { label: "YouTube", icon: "smart_display" };
        return { label: "Pick", icon: "auto_awesome" };
    }

    // "morning" (05-11) | "afternoon" (12-17) | "evening" (18-21) | "late" (22-04)
    readonly property string timePeriod: {
        const h = _now.getHours();
        if (h >= 5 && h < 12) return "morning";
        if (h >= 12 && h < 18) return "afternoon";
        if (h >= 18 && h < 22) return "evening";
        return "late";
    }

    readonly property var vibeMeta: {
        switch (timePeriod) {
        case "morning":
            return {
                period: "morning",
                title: "Morning Vibe",
                fallbackReason: "Picked for this morning",
                icon: "wb_sunny",
                defaultMoodId: "quick",
                defaultMoodIndex: moodIndexFor("quick"),
                couchPrefix: "This morning on the couch",
                askPlaceholder: "What are you in the mood for this morning?",
                askHypeSuggestion: "Hype action for this morning"
            };
        case "afternoon":
            return {
                period: "afternoon",
                title: "Afternoon Vibe",
                fallbackReason: "Picked for this afternoon",
                icon: "sunny",
                defaultMoodId: "surprise",
                defaultMoodIndex: moodIndexFor("surprise"),
                couchPrefix: "This afternoon on the couch",
                askPlaceholder: "What are you in the mood for this afternoon?",
                askHypeSuggestion: "Hype action for this afternoon"
            };
        case "evening":
            return {
                period: "evening",
                title: "Tonight's Vibe",
                fallbackReason: "Picked for tonight",
                icon: "wb_twilight",
                defaultMoodId: "deep",
                defaultMoodIndex: moodIndexFor("deep"),
                couchPrefix: "Tonight on the couch",
                askPlaceholder: "What are you in the mood for tonight?",
                askHypeSuggestion: "Hype action for tonight"
            };
        default:
            return {
                period: "late",
                title: "Late-Night Vibe",
                fallbackReason: "Picked for late night",
                icon: "bedtime",
                defaultMoodId: "cozy",
                defaultMoodIndex: moodIndexFor("cozy"),
                couchPrefix: "Late night on the couch",
                askPlaceholder: "What are you in the mood for late tonight?",
                askHypeSuggestion: "Hype action for late tonight"
            };
        }
    }

    function _planItem(p) {
        const title = p.title || p.romaji || "";
        const cov = p.cover ? "file://" + p.cover : "";
        return {
            key: "plan:anime:" + p.id,
            kind: "planning",
            mediaKind: "anime",
            anilistId: p.id,
            siteUrl: p.siteUrl || ("https://anilist.co/anime/" + p.id),
            title: title,
            jp: /[぀-ヿ一-鿿]/.test(title),
            caption: title,
            detail: (p.format || "TV") + (p.episodes ? " · " + p.episodes + " ep" : "") + (p.score ? " · " + p.score + "%" : ""),
            meta: [p.format || "TV", p.year ? String(p.year) : "", p.score ? p.score + "%" : ""].filter(s => s !== ""),
            thumb: cov,
            thumbNarrow: true,
            poster: cov,
            backdrop: cov,
            backdropWide: false,
            glyph: "movie",
            progress: -1,
            duration: p.duration ? (p.duration + " min") : "",
            genres: p.genres || [],
            score: p.score || 0,
            primary: "Open AniList",
            primaryIcon: "open_in_new",
            secondary: "Details",
            pills: [p.format || "TV"].concat((p.genres || []).slice(0, 2)),
            list: []
        };
    }

    // Unified watchlist across all media sources
    readonly property var items: {
        const ytLater = (TvYouTube.later || []).map(x => Object.assign({}, x, { mediaKind: "youtube", wlTag: "Watch Later" }));
        const animePlan = anilistPlanning.map(p => Object.assign(_planItem(p), { wlTag: "Planning" }));
        const mangaNew = (TvManga.library || []).filter(m => !(m.progress > 0)).slice(0, 12)
            .map(x => Object.assign({}, x, { mediaKind: "manga", wlTag: "Unread" }));
        const gamesNew = (TvGames.items || []).filter(g => !(g.seconds > 0)).slice(0, 12)
            .map(x => Object.assign({}, x, { mediaKind: "games", wlTag: "Unplayed" }));
        // Interleave lightly so "All" feels balanced rather than 30 YouTube items first
        const out = [];
        const buckets = [ytLater, animePlan, gamesNew, mangaNew];
        const maxLen = Math.max(ytLater.length, animePlan.length, gamesNew.length, mangaNew.length);
        for (let i = 0; i < maxLen && out.length < 36; i++) {
            for (const b of buckets) {
                if (i < b.length && out.length < 36)
                    out.push(b[i]);
            }
        }
        return out;
    }

    readonly property var filtered: filter === "all" ? items : items.filter(x => x.mediaKind === filter)

    readonly property var counts: ({
        all: items.length,
        anime: anilistPlanning.length,
        youtube: (TvYouTube.later || []).length,
        manga: (TvManga.library || []).filter(m => !(m.progress > 0)).length,
        games: (TvGames.items || []).filter(g => !(g.seconds > 0)).length
    })

    function setFilter(f) {
        if (["all", "anime", "youtube", "manga", "games"].indexOf(f) >= 0)
            filter = f;
    }

    function refresh(force) {
        if (loading || (!force && Date.now() - _at < 3 * 3600 * 1000 && anilistPlanning.length > 0))
            return;
        _at = Date.now();
        loading = true;
        planProc.command = ["python3", "-I", Quickshell.shellDir + "/../scripts/anilist.py", "planning"].concat(force ? ["--force"] : []);
        planProc.running = true;
    }

    FileView {
        id: planFile
        path: Paths.state + "/immersion/anilist-planning.json"
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text() || "{}");
                wl.anilistPlanning = Array.isArray(d.items) ? d.items : [];
                wl.signedIn = !!d.signedIn;
            } catch (e) {}
        }
    }

    Process {
        id: planProc
        stdout: StdioCollector {
            onStreamFinished: {
                wl.loading = false;
                try {
                    const d = JSON.parse(text.trim() || "{}");
                    if (Array.isArray(d.items))
                        wl.anilistPlanning = d.items;
                    wl.signedIn = !!d.signedIn;
                } catch (e) {}
            }
        }
        onExited: wl.loading = false
    }

    // ---- Offline 5-Mood Scorer (S2) ----
    function _parseMinutes(durStr) {
        if (!durStr) return 0;
        const s = String(durStr);
        const m1 = s.match(/^(\d+):(\d+):(\d+)$/);
        if (m1) return Number(m1[1]) * 60 + Number(m1[2]);
        const m2 = s.match(/^(\d+):(\d+)$/);
        if (m2) return Number(m2[1]) + Number(m2[2]) / 60;
        const m3 = s.match(/(\d+)\s*min/i);
        if (m3) return Number(m3[1]);
        return 0;
    }

    function _allPlayablePool() {
        const seen = {};
        const pool = [];
        function add(arr, sourceKind) {
            if (!arr) return;
            for (let i = 0; i < arr.length; i++) {
                const it = arr[i];
                if (!it || !it.key || seen[it.key]) continue;
                seen[it.key] = true;
                const copy = Object.assign({}, it);
                if (!copy.genres) {
                    const ex = (it.kind === "anime" && it.anilistId) ? TvAnime.extrasOf(it.anilistId) : null;
                    copy.genres = (ex && ex.genres) ? ex.genres : [];
                }
                pool.push(copy);
            }
        }
        add(TvAnime.continueItems, "anime");
        add(TvAnime.library, "anime");
        if (TvAnime.library.length === 0) {
            const demoAnime = TvData.rows("anime");
            for (const r of demoAnime) add(r.items, "anime");
        }
        add(TvGames.items, "game");
        add(TvYouTube.resumeItems, "youtube");
        add(TvYouTube.later, "youtube");
        add(TvYouTube.subs, "youtube");
        add(TvYouTube.rec, "youtube");
        add(TvManga.continueItems, "manga");
        add(TvManga.library, "manga");
        return pool;
    }

    function _scoreItem(it, mood) {
        const genres = (it.genres || []).map(g => String(g).toLowerCase());
        const text = ((it.title || "") + " " + (it.detail || "") + " " + (it.summary || "") + " " + genres.join(" ")).toLowerCase();
        const mins = _parseMinutes(it.duration);
        let sc = 10 + Math.random() * 8;
        let why = "";

        const has = words => words.some(w => new RegExp("\\b" + w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "\\b", "i").test(text));

        if (mood === "quick") {
            if (it.kind === "youtube" && mins > 0 && mins <= 15) { sc += 45; why = Math.max(1, Math.round(mins)) + " min video"; }
            else if (it.kind === "youtube" && mins > 0 && mins <= 22) { sc += 25; why = Math.max(1, Math.round(mins)) + " min watch"; }
            else if (it.kind === "game" && has(["touhou", "arcade", "shmup", "bullet", "rhythm", "puzzle"])) { sc += 40; why = "Quick arcade run"; }
            else if (it.kind === "manga") { sc += 28; why = "Quick chapter"; }
            else if (it.kind === "anime" && mins > 0 && mins <= 15) { sc += 38; why = "Short episode"; }
            else if (it.kind === "anime") { sc += 16; why = "24 min episode"; }
            if (!why) why = "Quick pick";
        } else if (mood === "cozy") {
            if (has(["slice of life", "iyashikei", "comedy", "cgcdt", "healing", "cozy", "chill", "lo-fi", "cafe", "tea", "romance", "asmr"])) {
                sc += 52; why = genres.length > 0 ? genres[0] : "Cozy & chill";
            }
            if (it.kind === "manga") { sc += 20; if (!why) why = "Relaxed reading"; }
            if (it.kind === "anime" && !has(["horror", "thriller", "gore"])) { sc += 24; if (!why) why = "Chill anime"; }
            if (it.kind === "game" && has(["visual novel", "adventure", "simulation", "casual"])) { sc += 26; why = "Chill story game"; }
            if (!why) why = "Cozy watch";
        } else if (mood === "hype") {
            if (has(["action", "adventure", "sci-fi", "mecha", "sports", "shounen", "touhou", "shmup", "shooter", "fighting", "roguelike", "boss"])) {
                sc += 52; why = genres.length > 0 ? genres[0] : "High-energy pick";
            }
            if (it.kind === "game") { sc += 24; if (!why) why = "Jump into action"; }
            if (it.progress > 0 && it.progress < 0.9) { sc += 12; }
            if (!why) why = "High energy";
        } else if (mood === "deep") {
            if (it.kind === "game" && (has(["visual novel", "rpg", "jrpg", "mystery", "drama"]) || (it.seconds || 0) > 3600)) {
                sc += 45; why = "Immersive session";
            }
            if (it.kind === "anime" && (has(["drama", "mystery", "psychological", "fantasy", "sci-fi"]) || (it.list && it.list.length >= 12))) {
                sc += 40; why = "Rich story arc";
            }
            if (it.kind === "youtube" && mins >= 25) { sc += 36; why = Math.round(mins) + " min deep dive"; }
            if (it.kind === "manga") { sc += 20; if (!why) why = "Deep reading"; }
            if (!why) why = "Deep session";
        } else {
            if (it.kind === "game" && !(it.seconds > 0)) { sc += 38; why = "Unplayed in library"; }
            else if (it.progress <= 0) { sc += 30; why = "Fresh discovery"; }
            else { sc += 15; why = "Wildcard pick"; }
            sc += Math.random() * 25;
            if (!why) why = "Fresh pick";
        }
        return { item: it, score: sc, reason: why };
    }

    // Returns { pick, reason, runnersUp: [{item, reason}] }
    function pickForMood(mood, excludeKeys) {
        const excl = {};
        if (excludeKeys)
            for (let i = 0; i < excludeKeys.length; i++) excl[excludeKeys[i]] = true;
        const pool = _allPlayablePool().filter(it => !excl[it.key]);
        if (pool.length === 0)
            return { pick: null, reason: "", runnersUp: [] };
        const scored = pool.map(it => _scoreItem(it, mood)).sort((a, b) => b.score - a.score);
        return {
            pick: scored[0].item,
            reason: scored[0].reason,
            runnersUp: scored.slice(1, 4).map(x => ({ item: x.item, reason: x.reason }))
        };
    }

    // Local fuzzy fallback for Ask Gemini when no API key is set or offline
    readonly property var _stopWords: ({
        "to": 1, "a": 1, "an": 1, "the": 1, "for": 1, "of": 1, "in": 1, "on": 1,
        "is": 1, "my": 1, "me": 1, "i": 1, "and": 1, "or": 1, "with": 1, "that": 1,
        "this": 1, "some": 1, "something": 1, "tonight": 1, "watch": 1, "play": 1,
        "wind": 1, "down": 1, "get": 1, "lost": 1, "yet": 1, "haven't": 1
    })

    function matchQuery(query) {
        const q = (query || "").toLowerCase().trim();
        if (!q) return { reply: "Tell me what you're in the mood for!", mood: "Local", picks: [] };
        const tokens = q.split(/[^a-z0-9\u3040-\u30ff\u4e00-\u9fff]+/).filter(t => t.length >= 3 && !_stopWords[t]);
        const pool = _allPlayablePool();
        let moodHint = "surprise";
        if (/short|quick|10\s*m|15\s*m|brief|bite/.test(q)) moodHint = "quick";
        else if (/cozy|chill|relax|calm|warm|funny|slice|comfort|wind down/.test(q)) moodHint = "cozy";
        else if (/hype|action|fast|intense|exciting|touhou|shoot/.test(q)) moodHint = "hype";
        else if (/deep|long|story|movie|vn|novel|serious|lost/.test(q)) moodHint = "deep";

        const wantKind = /game/.test(q) ? "game" : /anime|ep|show/.test(q) ? "anime"
            : /manga|read|book/.test(q) ? "manga" : /youtube|video|yt/.test(q) ? "youtube" : "";

        const scored = pool.map(it => {
            const base = _scoreItem(it, moodHint);
            let sc = base.score * 0.5;
            const hay = ((it.title || "") + " " + (it.detail || "") + " " + (it.summary || "") + " " + (it.genres || []).join(" ")).toLowerCase();
            let hitWord = "";
            for (const tok of tokens) {
                if (tok === wantKind) continue;
                if (hay.indexOf(tok) >= 0) { sc += 36; if (!hitWord) hitWord = tok; }
            }
            if (wantKind) {
                if (it.kind === wantKind) sc += 55;
                else sc -= 20;
            }
            if (/unplayed|new|fresh|haven't/.test(q) && (it.progress <= 0 || it.seconds === 0)) sc += 35;
            const kindLabel = it.kind === "anime" ? "Anime" : it.kind === "game" ? "Game" : it.kind === "manga" ? "Manga" : "Video";
            const reason = hitWord ? (kindLabel + " · " + hitWord) : (base.reason || kindLabel + " pick");
            return { item: it, score: sc, reason: reason };
        }).sort((a, b) => b.score - a.score);

        const top = scored.slice(0, 4);
        const moodName = moodHint === "quick" ? "Quick Bite" : moodHint === "cozy" ? "Cozy" : moodHint === "hype" ? "Hype" : moodHint === "deep" ? "Deep Dive" : "Picks";
        return {
            reply: wantKind
                ? ("Top " + moodName.toLowerCase() + " " + wantKind + " picks from your library.")
                : ("Curated " + moodName.toLowerCase() + " picks straight from your library."),
            mood: moodName,
            picks: top.map(x => ({ item: x.item, reason: x.reason }))
        };
    }
}
