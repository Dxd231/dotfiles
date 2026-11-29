pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import "Library.js" as Lib

// The anime rows, read-only: tv/scripts/tv_anime.py gives the local shows (the shell's folder scan) with each
// episode's watch position from the immersion log and a frame to continue from; anilist.json (the main shell's)
// gives the AniList title, cover, year and format per show and part. One item per part (a season, the OVAs, a
// movie). Before the scan, `anilist.py banners` fills in the wide banner art it doesn't have yet (its own file).
// Refreshed each time TV is shown, at most once a minute. The details page's extras (synopsis, genres, score, studio,
// relations) come from `anilist.py details` (its own file, asked once per TV start, refreshed after 30 days).
Singleton {
    id: an

    readonly property var roots: ["/mnt/GAME_DISK/Animes"]
    readonly property real done: 0.92

    // [item] newest first, and every part with a local file
    property var continueItems: []
    property var library: []
    property bool loaded: false

    property var _shows: []
    property var _banners: ({})
    // the AniList ids whose banner is widescreen enough for a 16:9 card (tv_anime.py)
    property var _bannerWide: []
    property var _frames: ({})
    property real _at: 0

    FileView {
        id: alFile
        path: Paths.state + "/immersion/anilist.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: an._build()
    }
    readonly property var _matches: {
        try {
            return JSON.parse(alFile.text() || "{}").matches || {};
        } catch (e) {
            return {};
        }
    }

    // "Mark watched": TV's own marks file (tv_anime.py counts a marked episode as watched to the end), then a
    // rescan so the next episode becomes the one to continue
    FileView {
        id: marksFile
        path: Paths.state + "/tv-anime-marks.json"
        printErrors: false
    }
    function markWatched(path) {
        if (!path)
            return false;
        let marks = {};
        try {
            marks = JSON.parse(marksFile.text() || "{}") || {};
        } catch (e) {}
        marks[path] = Date.now() / 1000;
        marksFile.setText(JSON.stringify(marks));
        refresh(true);
        return true;
    }

    // ---- the details page's extras (anilist-details.json): {"<AniList id>": {desc, genres, score, studio, related, at}} ----
    FileView {
        id: extrasFile
        path: Paths.state + "/immersion/anilist-details.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }
    readonly property var _extras: {
        try {
            return JSON.parse(extrasFile.text() || "{}");
        } catch (e) {
            return {};
        }
    }
    function extrasOf(alId) { return alId ? _extras[String(alId)] || null : null; }
    Process {
        id: extrasFetch
        command: ["python3", "-I", Quickshell.shellDir + "/../scripts/anilist.py", "details"]
        stdinEnabled: false
    }
    property bool _extrasAsked: false

    function refresh(force) {
        if (!_extrasAsked) {
            _extrasAsked = true;
            extrasFetch.running = true;
        }
        if (scan.running) {
            if (force)
                _again = true;
            return;
        }
        if (!force && loaded && Date.now() - _at < 60000)
            return;
        _at = Date.now();
        scan.running = true;
    }
    Process {
        id: scan
        command: ["sh", "-c", "python3 -I \"$1\" banners </dev/null >/dev/null 2>&1; shift; exec python3 -I \"$@\"", "tv",
            Quickshell.shellDir + "/../scripts/anilist.py", Quickshell.shellDir + "/scripts/tv_anime.py"].concat(an.roots)
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                let o;
                try {
                    o = JSON.parse(line);
                } catch (e) {
                    return;
                }
                if (o.shows) {
                    an._shows = o.shows;
                    an._banners = o.banners || {};
                    an._bannerWide = o.bannerWide || [];
                } else if (o.frames) {
                    an._frames = o.frames;
                }
                an._build();
            }
        }
        onExited: {
            an.loaded = true;
            if (an._again) {
                an._again = false;
                an.refresh(true);
            }
        }
    }
    property bool _again: false

    readonly property string _home: (Quickshell.env("HOME") || "").split("/").pop()
    function _isJp(s) { return /[぀-ヿ一-鿿]/.test(s); }
    // an episode's own name when its file carries one after the number ("[WBDP] S3 - 06 - A Fluffle of Rabbits is
    // Also Most Welcome [BD][1080p-FLAC].mkv"); "" for the usual "Show - 06 [tags].mkv"
    function _epTitle(path) {
        const base = String(path).replace(/^.*\//, "").replace(/\.[^.]+$/, "").replace(/\[[^\]]*\]|\([^)]*\)/g, " ");
        const segs = base.split(/\s+[-–]\s+/).map(x => x.trim()).filter(x => x !== "");
        const at = segs.findIndex(x => /^(S\d+\s*)?(E|EP)?\d{1,4}(\s*v\d)?$/i.test(x));
        const name = at >= 0 ? segs.slice(at + 1).join(" - ").replace(/\s{2,}/g, " ").trim() : "";
        return /[A-Za-z぀-ヿ一-鿿]{2}/.test(name) ? name : "";
    }
    function _clock(sec) {
        const s = Math.round(sec), m = Math.floor(s / 60);
        return Math.floor(m / 60) > 0 ? Math.floor(m / 60) + ":" + String(m % 60).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0")
            : m + ":" + String(s % 60).padStart(2, "0");
    }

    function _item(show, part, info) {
        const key = info.key + "|" + part.id;
        const m0 = _matches[key];
        const m = m0 && !m0.miss ? m0 : null;
        const files = part.files || [];
        const many = (show.parts || []).length > 1;
        const local = Lib.showName(info.name) + (many && !m ? " · " + part.label : "");
        const title = m ? (m.native || m.romaji) : local;
        // the episode to continue: the newest watched, or the one after it once that is done
        let cur = -1, last = 0;
        files.forEach((f, i) => { if (f[4] > last) { last = f[4]; cur = i; } });
        let next = cur, pos = cur >= 0 ? files[cur][2] : 0;
        const frac = f => f[3] > 0 ? Math.min(1, f[2] / f[3]) : 0;
        if (cur >= 0 && frac(files[cur]) >= done) {
            next = cur + 1 < files.length ? cur + 1 : -1;
            pos = 0;
        }
        const ep = next >= 0 ? files[next] : null;
        const movie = part.kind === "movie" || files.length === 1;
        const epName = f => movie ? (m && m.format === "MOVIE" ? "Movie" : part.label) : "Episode " + f[1];
        const banner = m ? (_banners[String(m.id)] || "") : "";
        const cover = m && m.cover ? "file://" + m.cover : "";
        const frame = ep ? (_frames[ep[0]] || "") : "";
        // a never-watched part without AniList art: a frame from its first file (tv_anime.py)
        const firstFrame = !ep && banner === "" && cover === "" && files[0] ? (_frames[files[0][0]] || "") : "";
        const total = m && m.episodes ? m.episodes : files.length;
        const progress = ep && pos > 0 && ep[3] > 0 ? pos / ep[3] : -1;
        const mins = part.minutes ? Math.round(part.minutes) + " min" : "";
        return {
            key: "anime:" + key, kind: "anime", title: title, jp: _isJp(title),
            meta: [m ? m.format.replace("_", " ") : "", m && m.year ? String(m.year) : "",
                ep && !movie ? "Episode " + ep[1] + " of " + total : "", mins].filter(s => s !== ""),
            caption: title,
            detail: ep ? (cur >= 0 && next !== cur ? "Next · " : "") + epName(ep) + (cur >= 0 ? " · " + Lib.ago(last, Date.now() / 1000) : "")
                : (cur >= 0 ? "Watched" : files.length + (files.length === 1 ? " episode" : " episodes")),
            thumb: frame !== "" ? "file://" + frame : banner !== "" ? "file://" + banner : cover !== "" ? cover
                : firstFrame !== "" ? "file://" + firstFrame : "",
            thumbNarrow: frame === "" && banner === "" && cover !== "",
            poster: cover, glyph: "movie",
            // the AniList banner is blurred behind the hero like narrow art, with the crisp cover on the right
            backdrop: banner !== "" ? "file://" + banner : cover !== "" ? cover : firstFrame !== "" ? "file://" + firstFrame : "",
            backdropWide: banner !== "" || cover === "",
            backdropBlur: banner !== "" && cover !== "", backdropPoster: cover,
            progress: progress, duration: ep && ep[3] > 0 ? _clock(ep[3]) : "",
            primary: progress > 0 ? "Resume" : "Play", primaryIcon: "play_arrow", secondary: movie ? "Details" : "Episodes",
            alt: "Mark watched", altIcon: "check",
            pills: [m && m.year ? String(m.year) : "", m ? m.format.replace("_", " ") : "", movie ? "" : files.length + (files.length === 1 ? " episode" : " episodes"), m ? "" : "Not on AniList"].filter(s => s !== ""),
            list: movie ? [] : files.map((f, i) => ({
                n: f[1], name: _epTitle(f[0]), title: _epTitle(f[0]) || "Episode " + f[1], len: f[3] > 0 ? Math.round(f[3] / 60) + " min" : mins,
                done: frac(f) >= done, current: i === next, progress: i === next ? Math.max(0, progress) : frac(f) < done ? frac(f) : 0,
                path: f[0]
            })),
            path: ep ? ep[0] : (files[0] ? files[0][0] : ""), pos: pos,
            last: last, watching: ep !== null && cur >= 0,
            // for the Anime page: franchise links, the library splits and the hero's still
            alId: m ? m.id : 0, related: m ? (m.related || []) : [], showKey: info.key, partId: part.id,
            partKind: part.kind, partLabel: part.label, romaji: m && m.romaji && m.romaji !== title ? m.romaji : "",
            year: m && m.year ? m.year : (show.year || 0), movie: movie, banner: banner !== "" ? "file://" + banner : "",
            bannerFits: banner !== "" && _bannerWide.indexOf(String(m.id)) >= 0,
            started: cur >= 0, finished: files.length > 0 && files.every(f => frac(f) >= done),
            episodes: files.length, total: total,
            // the hero's still: where you left off, else 5 min into the episode to play
            stillPath: ep ? ep[0] : (files[0] ? files[0][0] : ""), stillAt: ep && pos > 30 ? pos : 300
        };
    }

    function _build() {
        const lib = [];
        for (const s of _shows) {
            const info = Lib.parsePath(s.path, "", _home);
            for (const p of s.parts || [])
                if ((p.files || []).length > 0 && p.id !== "sp")
                    lib.push(_item(s, p, info));
        }
        continueItems = lib.filter(i => i.watching).sort((a, b) => b.last - a.last).slice(0, 14);
        // watched most recently first, then the rest by title
        library = lib.slice().sort((a, b) => (b.last - a.last) || a.title.localeCompare(b.title));
        franchises = _franchises(lib);
        movies = library.filter(i => i.partKind === "movie");
    }

    // ---- franchises (the Anime page's Library) ----
    // parts of one show folder, or linked on AniList as prequel/sequel (also through a season that isn't on disk),
    // are one franchise: [{key, kind "franchise", title, parts (seasons, then OVAs, then movies), cont (the part to
    // go on with), started, finished, last, poster card fields (a stack of covers when it holds more than one)}],
    // watched most recently first, then by title
    property var franchises: []
    property var movies: []
    function _franchises(lib) {
        const up = {};
        const find = x => {
            while (up[x] !== undefined && up[x] !== x) {
                up[x] = up[up[x]] ?? up[x];
                x = up[x];
            }
            return x;
        };
        const join = (a, b) => {
            const ra = find(a), rb = find(b);
            if (ra !== rb)
                up[ra] = rb;
        };
        for (const p of lib) {
            join(p.key, "show:" + p.showKey);
            if (p.alId)
                join(p.key, "al:" + p.alId);
            for (const r of p.related)
                join(p.key, "al:" + r);
        }
        const groups = {};
        for (const p of lib)
            (groups[find(p.key)] = groups[find(p.key)] || []).push(p);
        const rank = p => p.partKind === "movie" ? 2 : p.partKind === "season" ? 0 : 1;
        const out = Object.keys(groups).map(g => {
            const parts = groups[g].sort((a, b) => rank(a) - rank(b) || (rank(a) === 0 ? Number(a.partId) - Number(b.partId) : 0)
                || (a.year || 9999) - (b.year || 9999) || a.partLabel.localeCompare(b.partLabel));
            // parts from different folders can share a label (two "Season 1"s): those go by their own titles
            const seen = {};
            parts.forEach(p => seen[p.partLabel] = (seen[p.partLabel] || 0) + 1);
            parts.forEach((p, i) => {
                if (seen[p.partLabel] > 1 && p.title !== "")
                    parts[i] = Object.assign({}, p, { partLabel: p.title });
            });
            const first = parts[0];
            if (parts.length === 1)
                return Object.assign({}, first, { franchise: false, parts: parts, cont: first });
            const watching = parts.filter(p => p.watching).sort((a, b) => b.last - a.last)[0];
            const cont = watching || parts.find(p => !p.finished) || first;
            const n = k => parts.filter(p => k(p)).length;
            const seasons = n(p => p.partKind === "season"), films = n(p => p.partKind === "movie"), other = parts.length - seasons - films;
            const plural = (c, one, many) => c + " " + (c === 1 ? one : many);
            const counts = [seasons ? plural(seasons, "season", "seasons") : "", other ? plural(other, "special", "specials") : "",
                films ? plural(films, "movie", "movies") : ""].filter(x => x !== "");
            const years = parts.map(p => p.year).filter(y => y > 0);
            const covers = parts.map(p => p.poster).filter((c, i, a) => c && a.indexOf(c) === i);
            const last = Math.max(...parts.map(p => p.last));
            return {
                key: "fr:" + first.key, kind: "franchise", franchise: true, title: first.title, jp: first.jp, romaji: first.romaji,
                parts: parts, cont: cont, last: last, started: parts.some(p => p.started), finished: parts.every(p => p.finished),
                meta: [counts.join(" · "), years.length ? (Math.min(...years) === Math.max(...years) ? String(years[0]) : Math.min(...years) + "–" + Math.max(...years)) : ""].filter(x => x !== ""),
                caption: first.title, detail: counts.join(" · "),
                thumb: covers[0] || first.thumb, poster: covers[0] || "", stackArt: covers.slice(1, 3), stack: parts.length, glyph: "movie"
            };
        });
        return out.sort((a, b) => (b.last - a.last) || a.title.localeCompare(b.title));
    }

    // ---- pictures for the Anime page (tv_anime.py serve): episode frames and the hero's full-HD stills ----
    // frames: {path: "file://…jpg"}; stills: {"path@slot": "file://…jpg"} (slot = 30 s of position)
    property var frames: ({})
    property var stills: ({})
    function stillKey(path, at) { return path + "@" + Math.floor(at / 30); }
    // a part's episodes as 16:9 cards (the page's strip): the frame (the episode to continue keeps the frame of where
    // you left off), the episode number standing in until it is made, progress, a check once watched
    function episodeCards(part) {
        return (part && part.list || []).map(e => {
            const f = frameOf(e.path);
            return {
                key: "ep:" + e.path, kind: "anime", title: e.name ? "Episode " + e.n + " · " + e.name : e.title, numeral: String(e.n || ""), thumb: f, glyph: "movie",
                progress: e.progress > 0 ? e.progress : -1, duration: e.len || "", watched: e.done,
                caption: e.title, detail: e.current ? (e.progress > 0 ? "Resume" : "Up next") : e.done ? "Watched" : e.len || "",
                path: e.path, current: e.current
            };
        });
    }
    function stillOf(part) { return part && part.stillPath ? stills[stillKey(part.stillPath, part.stillAt)] || "" : ""; }
    function frameOf(path) { return frames[path] || (_frames[path] ? "file://" + _frames[path] : ""); }

    // ---- the player's end screen (A2) ----
    // the franchise a part belongs to (a lone part is its own), and the part after it there (null at the end)
    function franchiseOf(part) {
        if (!part)
            return null;
        return franchises.find(f => (f.parts || []).some(p => p.key === part.key)) || null;
    }
    function byAlId(id) {
        if (!id)
            return null;
        const part = library.find(p => p.alId === id) || null;
        return part ? (franchiseOf(part) || part) : null;
    }
    function partAfter(part) {
        const f = franchiseOf(part), parts = f ? f.parts : [];
        const i = parts.findIndex(p => p.key === part.key);
        return i >= 0 && i + 1 < parts.length ? parts[i + 1] : null;
    }
    // the end screen counts down to the next episode and plays it; kept (apart from YouTube's switch)
    property bool autoplay: true
    function setAutoplay(on) {
        autoplay = on;
        savePrefs();
    }
    // the subtitle style (A4), one look for all of TV: size factor, where the line rests with the controls away
    // (mpv sub-pos), the box behind it (alpha; 0 = an outline instead)
    readonly property var subSizes: [{ label: "Small", v: 0.85 }, { label: "Medium", v: 1 }, { label: "Large", v: 1.2 }, { label: "Couch", v: 1.45 }]
    readonly property var subPlaces: [{ label: "Low", v: 100 }, { label: "Mid", v: 95 }, { label: "High", v: 89 }]
    readonly property var subBacks: [{ label: "Off", v: 0 }, { label: "Soft", v: 0.5 }, { label: "Solid", v: 0.78 }]
    property int subSize: 1
    property int subPlace: 0
    property int subBack: 2
    function setSubStyle(k, i) {
        const n = { subSize: subSizes, subPlace: subPlaces, subBack: subBacks }[k].length;
        an[k] = Math.max(0, Math.min(n - 1, i));
        savePrefs();
    }
    // the subtitle track picked per part (its key): { off } or { lang, title, ext }; a release keeps its track layout
    property var subTracks: ({})
    function subTrackFor(key) { return subTracks[key] || null; }
    function setSubTrack(key, t) {
        if (!key)
            return;
        const o = Object.assign({}, subTracks);
        o[key] = t;
        subTracks = o;
        savePrefs();
    }
    function savePrefs() {
        prefsFile.setText(JSON.stringify({ autoplay: autoplay, subSize: subSize, subPlace: subPlace, subBack: subBack, subTracks: subTracks }));
    }
    FileView {
        id: prefsFile
        path: Paths.state + "/tv-anime-prefs.json"
        printErrors: false
        onLoaded: {
            try {
                const o = JSON.parse(text());
                if (typeof o.autoplay === "boolean")
                    an.autoplay = o.autoplay;
                for (const k of ["subSize", "subPlace", "subBack"])
                    if (typeof o[k] === "number")
                        an[k] = o[k];
                if (o.subTracks && typeof o.subTracks === "object")
                    an.subTracks = o.subTracks;
            } catch (e) {}
        }
    }
    // the 640 px frames of a part's episodes (the strip); a new strip stops the one being made
    function wantFrames(part) {
        const paths = (part && part.list || []).map(e => e.path).filter(p => p && !frames[p] && !_frames[p]);
        if (paths.length > 0)
            pics.request({ op: "frames", paths: paths }, null);
    }
    function wantStill(part) {
        if (!part || !part.stillPath || stills[stillKey(part.stillPath, part.stillAt)] !== undefined)
            return;
        pics.request({ op: "still", path: part.stillPath, at: part.stillAt }, r => {
            if (r && r.key)
                an._setStill(r.key, r.file);
        });
    }
    // stills made ahead for these parts (the page asks once its rows are in)
    function warmStills(parts) {
        const todo = parts.filter(p => p && p.stillPath && stills[stillKey(p.stillPath, p.stillAt)] === undefined)
            .map(p => [p.stillPath, p.stillAt]);
        if (todo.length > 0)
            pics.request({ op: "warm", stills: todo }, null);
    }
    function _setStill(key, file) {
        const next = Object.assign({}, stills);
        next[key] = file ? "file://" + file : "";
        stills = next;
    }
    LineWorker {
        id: pics
        command: ["python3", "-I", Quickshell.shellDir + "/scripts/tv_anime.py", "serve"]
        lingerMs: 30000
        onEvent: o => {
            if (o.frame && o.file) {
                const next = Object.assign({}, an.frames);
                next[o.frame] = "file://" + o.file;
                an.frames = next;
            } else if (o.still) {
                an._setStill(o.still, o.file);
            }
        }
    }
}
