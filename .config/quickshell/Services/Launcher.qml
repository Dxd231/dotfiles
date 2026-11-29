pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs
import "../Components/FileKind.js" as FileKind

// Search behind the app launcher. Turns a query into typed results, already grouped into sections:
//   { key, kind, section, title, subtitle, icon (image source), glyph (Icon name), entry, toplevel, action, score }
// kind is app | game | action | window, plus calc | run | web | emoji | file from the prefix modes. Apps rank
// by match quality plus frecency (launch count halved every week since the last launch). Windows come through
// the dock's helpers (`dock`, set by the launcher view), so the window filter, icons and focusing match the
// dock exactly. qalc and fd answer in the background (request()).
Singleton {
    id: svc

    property var dock: null
    // emitted by AppLauncherView's switcher pill; Modules/ClipboardManager listens and opens itself
    signal switchToClipboard()

    // ---- frecency store (the file predates this service; launchCounts is the old all-time tally)
    readonly property real halfLife: 7 * 24 * 3600 * 1000

    FileView {
        id: store
        path: Quickshell.dataPath("app-launcher-pins.json")
        watchChanges: true
        onFileChanged: reload()
        onAdapterUpdated: writeAdapter()
        onLoaded: svc.migrate()

        JsonAdapter {
            id: data
            property var launchCounts: ({})
            // id -> { count, last (ms) }
            property var launches: ({})
            // `>` history, newest first
            property var commands: []
            // lowercased desktop IDs hidden from launcher search & home grid
            property var hidden: []
        }
    }

    function normId(entryOrId) {
        if (!entryOrId)
            return "";
        const raw = typeof entryOrId === "string" ? entryOrId : (entryOrId.id ?? "");
        return String(raw).replace(/\.desktop$/, "").toLowerCase();
    }
    function isHidden(entryOrId) {
        const id = svc.normId(entryOrId);
        return id !== "" && Array.isArray(data.hidden) && data.hidden.includes(id);
    }
    function hideApp(entryOrId) {
        const id = svc.normId(entryOrId);
        if (id === "")
            return;
        const cur = Array.isArray(data.hidden) ? data.hidden : [];
        if (cur.includes(id))
            return;
        data.hidden = cur.concat([id]);
    }
    function unhideApp(entryOrId) {
        const id = svc.normId(entryOrId);
        if (id === "" || !Array.isArray(data.hidden))
            return;
        const next = data.hidden.filter(x => x !== id);
        if (next.length !== data.hidden.length)
            data.hidden = next;
    }
    function forgetLaunch(entryOrId) {
        if (!entryOrId)
            return;
        const raw = typeof entryOrId === "string" ? entryOrId : String(entryOrId.id ?? "");
        const norm = svc.normId(entryOrId);
        const keys = new Set([raw, norm, norm + ".desktop"].filter(k => k !== ""));
        let changed = false;
        const nextL = Object.assign({}, data.launches || {});
        for (const k of keys) {
            if (k in nextL) {
                delete nextL[k];
                changed = true;
            }
        }
        if (changed)
            data.launches = nextL;
        let cChanged = false;
        const nextC = Object.assign({}, data.launchCounts || {});
        for (const k of keys) {
            if (k in nextC) {
                delete nextC[k];
                cChanged = true;
            }
        }
        if (cChanged)
            data.launchCounts = nextC;
    }

    // old counts carry over as if last used two weeks ago, so they still rank but fresh use wins
    function migrate() {
        const old = data.launchCounts || {};
        const cur = data.launches || {};
        const ids = Object.keys(old).filter(id => !cur[id]);
        if (ids.length === 0)
            return;
        const next = Object.assign({}, cur);
        const then = Date.now() - 2 * svc.halfLife;
        for (const id of ids)
            next[id] = { count: old[id], last: then };
        data.launches = next;
    }

    function frecency(id) {
        const l = data.launches[id];
        if (!l)
            return 0;
        return l.count * Math.pow(0.5, Math.max(0, Date.now() - l.last) / svc.halfLife);
    }
    function lastLaunch(id) {
        const l = data.launches[id];
        return l ? l.last : 0;
    }
    function launchCount(id) {
        const l = data.launches[id];
        return l ? (l.count || 0) : 0;
    }
    function recordLaunch(id) {
        if (!id)
            return;
        const next = Object.assign({}, data.launches);
        const l = next[id];
        next[id] = { count: (l ? l.count : 0) + 1, last: Date.now() };
        data.launches = next;
    }

    // ---- sources
    function list(prop) {
        if (!prop)
            return [];
        try {
            return Array.from(prop).filter(x => x !== undefined && x !== null).map(String);
        } catch (e) {
            return [];
        }
    }

    // game launchers and tools carry Categories=Game too, but they are apps
    readonly property var notGames: ["steam", "net.lutris.lutris", "com.usebottles.bottles", "com.vysp3r.protonplus",
        "net.davidotek.pupgui2", "org.prismlauncher.prismlauncher", "com.heroicgameslauncher.hgl"]
    function isGame(e) {
        const exec = String(e.execString || "");
        if (/steam:\/\/rungameid|lutris:rungame|heroic:\/\/launch/.test(exec))
            return true;
        const id = String(e.id || "").replace(/\.desktop$/, "").toLowerCase();
        if (svc.notGames.includes(id))
            return false;
        const cats = svc.list(e.categories);
        return cats.includes("Game") && !cats.some(c => c === "Emulator" || c === "PackageManager" || c === "Utility");
    }

    // icon theme lookups are slow (~1.3 ms each, 240 ms for every app), so rows resolve their own icon
    // when they show and the answer is kept. Mutated in place: reading it adds no binding dependency.
    readonly property var _icons: ({})
    readonly property var _iconsAt: ({ rev: 0 })
    function iconSource(name) {
        if (!name)
            return "";
        // a palette change or a late install: look again
        if (svc._iconsAt.rev !== AppIcons.rev) {
            svc.clearIcons();
            svc._iconsAt.rev = AppIcons.rev;
        }
        const hit = svc._icons[name];
        if (hit !== undefined)
            return hit;
        const p = AppIcons.url(name);
        svc._icons[name] = p;
        return p;
    }
    // an install brings new icons along
    Connections {
        target: DesktopEntries.applications
        function onObjectInsertedPost() { svc.clearIcons(); svc.scanDesktopFiles(); }
        function onObjectRemovedPost() { svc.clearIcons(); svc.scanDesktopFiles(); }
    }
    function clearIcons() {
        for (const k of Object.keys(svc._icons))
            delete svc._icons[k];
    }
    function entryById(id) {
        const s = String(id || "");
        if (!s)
            return null;
        return DesktopEntries.byId(s)
            ?? DesktopEntries.byId(s.replace(/\.desktop$/, ""))
            ?? DesktopEntries.byId(s + ".desktop")
            ?? null;
    }
    function toplevelByAddress(addr) {
        const want = String(addr || "");
        if (!want)
            return null;
        for (const t of Hyprland.toplevels.values)
            if (String(t.address || "") === want)
                return t;
        return null;
    }
    function appResult(e, score) {
        const game = svc.isGame(e);
        return {
            key: "app:" + e.id,
            kind: game ? "game" : "app",
            section: game ? "Games" : "Apps",
            title: String(e.name || ""),
            subtitle: String(e.genericName || e.comment || ""),
            iconName: String(e.icon || ""),
            glyph: game ? "sports_esports" : "apps",
            entryId: String(e.id || ""),
            actions: svc.actionsOf(e).map(a => ({
                id: String(a.id || ""),
                name: String(a.name || ""),
                icon: String(a.icon || "")
            })),
            score: score
        };
    }

    function actionsOf(e) {
        return Array.from(e && e.actions ? e.actions : []);
    }
    function actionResult(e, a, score) {
        const entryId = typeof e === "string" ? e : String(e && (e.id ?? e.entryId) || "");
        const actionId = typeof a === "string" ? a : String(a && a.id || "");
        const title = typeof a === "string" ? a : String(a && a.name || "");
        const subtitle = typeof e === "string" ? "" : String(e && (e.name ?? e.title) || "");
        const iconName = String((a && a.icon) || (e && (e.icon ?? e.iconName)) || "");
        return {
            key: "act:" + entryId + ":" + actionId,
            kind: "action",
            section: "Actions",
            title: title,
            subtitle: subtitle,
            iconName: iconName,
            glyph: "bolt",
            entryId: entryId,
            actionId: actionId,
            score: score
        };
    }

    // image source for a result's icon, resolved when its row is built
    function iconFor(r) {
        if (!r)
            return "";
        return svc.iconSource(r.iconName);
    }

    function windows() {
        const all = Hyprland.toplevels.values;
        return svc.dock ? all.filter(t => svc.dock.isGenuineWindow(t)) : all;
    }
    function windowResult(t, score) {
        const ipc = t.lastIpcObject || {};
        const appId = String(t.wayland?.appId || ipc.class || ipc.initialClass || "");
        const title = String(t.title || ipc.title || appId);
        const ws = String(t.workspace?.name ?? "");
        const where = ws.startsWith("special:") ? (svc.dock && svc.dock.isMinimized(t) ? "Minimized" : "Scratchpad") : "Workspace " + ws;
        return {
            key: "win:" + t.address,
            kind: "window",
            section: "Windows",
            title: title,
            subtitle: where + " · " + appId,
            iconName: String(svc.dock ? svc.dock.iconForApp(appId, t, title) : appId.toLowerCase()),
            glyph: "select_window",
            address: String(t.address || ""),
            workspaceId: t.workspace?.id ?? 0,
            appId: appId,
            score: score
        };
    }

    // ---- scoring (word-start beats substring beats fuzzy; every token has to match)
    function fuzzyScore(pattern, text) {
        const pLen = pattern.length;
        const tLen = text.length;
        if (pLen > tLen || pLen < 3) return 0;
        let pIdx = 0;
        let score = 0;
        let consecutive = 0;
        let firstMatch = -1;
        let lastMatch = -1;
        for (let tIdx = 0; tIdx < tLen; tIdx++) {
            if (pIdx < pLen && text[tIdx] === pattern[pIdx]) {
                if (firstMatch === -1) firstMatch = tIdx;
                lastMatch = tIdx;
                pIdx++;
                consecutive++;
                score += 15 + consecutive * 10;
                if (tIdx === 0 || !/[a-zA-Z0-9]/.test(text[tIdx - 1])) {
                    score += 30;
                }
            } else {
                consecutive = 0;
            }
        }
        if (pIdx === pLen) {
            const span = lastMatch - firstMatch + 1;
            if (span > pLen * 2.2) return 0;
            score -= span * 3;
            score -= firstMatch * 2;
            return Math.max(1, score);
        }
        return 0;
    }

    function words(s) {
        return s.split(/[\s\-_/.]+/).filter(w => w.length > 0);
    }

    function scoreApp(app, tokens) {
        const name = (app.name || "").toLowerCase();
        const appId = (app.id || "").toLowerCase().replace(/\.desktop$/i, "");
        const execBin = (app.execString || "").toLowerCase().split(/\s+/)[0].replace(/^.*\//, "");
        const generic = (app.genericName || "").toLowerCase();
        const comment = (app.comment || "").toLowerCase();
        const keywords = svc.list(app.keywords).map(k => k.toLowerCase());
        const categories = svc.list(app.categories).map(c => c.toLowerCase());

        const nameWords = svc.words(name);
        const genWords = svc.words(generic);
        const comWords = svc.words(comment);

        let totalScore = 0;
        for (const token of tokens) {
            let tokenScore = 0;
            if (name === token) {
                tokenScore = 10000;
            } else if (appId === token || execBin === token) {
                tokenScore = 9000;
            } else if (name.startsWith(token)) {
                tokenScore = 8000 - Math.min(500, (name.length - token.length) * 10);
            } else if (nameWords.some(w => w.startsWith(token))) {
                tokenScore = 7200;
            } else if (appId.startsWith(token) || execBin.startsWith(token)) {
                tokenScore = 6500;
            } else if (nameWords.map(w => w[0]).join("").startsWith(token)) {
                tokenScore = 6000;
            } else if (name.includes(token)) {
                tokenScore = 5200 - name.indexOf(token) * 15;
            } else if (execBin.includes(token) || appId.includes(token)) {
                tokenScore = 4600;
            } else if (generic.startsWith(token) || genWords.some(w => w.startsWith(token))) {
                tokenScore = 4000;
            } else if (keywords.some(kw => kw === token)) {
                tokenScore = 3600;
            } else if (keywords.some(kw => kw.startsWith(token))) {
                tokenScore = 3200;
            } else if (categories.some(cat => cat.startsWith(token))) {
                tokenScore = 2800;
            } else if (comWords.some(w => w.startsWith(token))) {
                tokenScore = 2500;
            } else if (keywords.some(kw => kw.includes(token))) {
                tokenScore = 2200;
            } else if (generic.includes(token)) {
                tokenScore = 1900;
            } else if (comment.includes(token)) {
                tokenScore = 1600;
            } else if (categories.some(cat => cat.includes(token))) {
                tokenScore = 1400;
            } else if (token.length >= 3) {
                const f = svc.fuzzyScore(token, name);
                if (f > 0)
                    tokenScore = 1000 + Math.min(500, f);
            }
            if (tokenScore === 0)
                return 0;
            totalScore += tokenScore;
        }
        return totalScore + svc.frecencyBonus(app.id);
    }

    function frecencyBonus(id) {
        const f = svc.frecency(id);
        return f > 0 ? Math.min(300, Math.round(Math.log1p(f) * 60)) : 0;
    }

    // tokens may match either the app's words or the action's ("fire priv" -> Firefox: New Private Window)
    function scoreAction(e, a, tokens) {
        const act = (a.name || "").toLowerCase();
        const app = (e.name || "").toLowerCase();
        const actWords = svc.words(act);
        const appWords = svc.words(app);
        let total = 0;
        let hitAction = false;
        for (const token of tokens) {
            let s = 0;
            if (actWords.some(w => w.startsWith(token))) {
                s = 3000;
                hitAction = true;
            } else if (act.includes(token)) {
                s = 2000;
                hitAction = true;
            } else if (appWords.some(w => w.startsWith(token))) {
                s = 2400;
            } else if (app.includes(token)) {
                s = 1500;
            }
            if (s === 0)
                return 0;
            total += s;
        }
        // an action only shows once the query reaches into its own name
        return hitAction ? total + svc.frecencyBonus(e.id) : 0;
    }

    function scoreWindow(t, tokens) {
        const ipc = t.lastIpcObject || {};
        const title = String(t.title || ipc.title || "").toLowerCase();
        const appId = String(t.wayland?.appId || ipc.class || "").toLowerCase();
        const titleWords = svc.words(title);
        let total = 0;
        for (const token of tokens) {
            let s = 0;
            if (appId.startsWith(token) || svc.words(appId).some(w => w.startsWith(token)))
                s = 3000;
            else if (titleWords.some(w => w.startsWith(token)))
                s = 2600;
            else if (title.includes(token) || appId.includes(token))
                s = 1800;
            if (s === 0)
                return 0;
            total += s;
        }
        return total;
    }

    // ---- prefix modes: typing the character first turns it into a chip in the search pill. Only `ready`
    // modes are offered (suggestion chips) and recognised.
    readonly property var modes: [
        { key: "run", char: ">", label: "Run", icon: "terminal", hint: "Run a command", empty: "Type a command", ready: true },
        { key: "web", char: "?", label: "Web", icon: "travel_explore", hint: "Search the web", empty: "Type what to search for", ready: true },
        { key: "emoji", char: ":", label: "Emoji", icon: "mood", hint: "Find an emoji", empty: "No emoji", ready: true },
        { key: "files", char: "/", label: "Files", icon: "folder", hint: "Find a file", empty: "No files", ready: true },
        { key: "calc", char: "=", label: "Calculate", icon: "calculate", hint: "Calculate or convert", empty: "Type a sum or a conversion", ready: true },
        { key: "windows", char: "@", label: "Windows", icon: "select_window", hint: "Search open windows", empty: "No windows", ready: true },
        { key: "clipboard", char: ",", label: "Clipboard", icon: "content_paste", hint: "Search clipboard history", empty: "No matching clips", ready: true }
    ]
    readonly property var readyModes: svc.modes.filter(m => m.ready)
    function modeFor(ch) {
        return svc.readyModes.find(m => m.char === ch) ?? null;
    }
    function mode(key) {
        return svc.modes.find(m => m.key === key) ?? null;
    }

    // ---- slow providers (qalc, fd) run in the background. The view hands every query over with request();
    // their answers land in `calc` / `fileHits`, which search() reads, so the results re-rank when they come.
    // The newest query wins: an answer for an older one starts the next run instead of showing.
    property string _calcWant: ""
    property string _filesWant: ""
    property bool _emojiWanted: false
    // { expr, value } for the expression last answered, null when it didn't make sense
    property var calc: null
    readonly property bool calcBusy: calcTimer.running || calcProc.running
    property var fileHits: []
    property string fileHitsFor: ""
    readonly property bool filesBusy: filesTimer.running || filesProc.running

    function request(query, modeKey) {
        const raw = String(query || "").trim();
        svc._calcWant = modeKey === "calc" || (modeKey === "" && svc.looksLikeMath(raw)) ? raw : "";
        if (svc._calcWant === "") {
            calcTimer.stop();
            svc.calc = null;
        } else {
            calcTimer.restart();
        }
        svc._filesWant = modeKey === "files" ? raw : "";
        if (svc._filesWant === "") {
            filesTimer.stop();
            svc.fileHits = [];
            svc.fileHitsFor = "";
        } else {
            filesTimer.restart();
        }
        if (modeKey === "emoji")
            svc._emojiWanted = true;
        if (modeKey === "clipboard" && !Clipboard.loaded)
            Clipboard.refresh();
    }

    // without `=`, only a plain sum ("2^10*3") or a conversion ("5 km to mi") counts, so app names with
    // digits ("7zip") never reach qalc
    function looksLikeMath(s) {
        if (!/\d/.test(s))
            return false;
        if (/^[\d\s.,+\-*/^%×÷()!]+$/.test(s) && /[+\-*/^%×÷!]/.test(s.replace(/^-/, "")))
            return true;
        return /^-?[\d.,]+\s*[^\s\d].*\s(to|in|->)\s+\S+$/i.test(s);
    }
    // "to <unit>" becomes "to -<unit>" so qalc answers in that unit alone, not "3 mi + 188 yd + ..."
    function qalcExpr(e) {
        return e.replace(/\s(to|in|->)\s+([A-Za-z°µ]+)\s*$/, (m, w, u) => /^(hex|bin|oct|dec|duo|roman|bases?|frac|fraction|sci|utc|optimal|partial|factors|time|date|unicode)$/i.test(u) ? m.replace(/\s(in|->)\s/, " to ") : " to -" + u);
    }

    Timer {
        id: calcTimer
        interval: 150
        onTriggered: if (!calcProc.running) svc.startCalc()
    }
    function startCalc() {
        calcProc.expr = svc._calcWant;
        // the leading space keeps "-5+3" from reading as an option; the exit code tells nonsense apart
        calcProc.command = ["sh", "-c", 'qalc -t -m 1500 "$1"; echo "rc=$?"', "sh", " " + svc.qalcExpr(svc._calcWant)];
        calcProc.running = true;
    }
    Process {
        id: calcProc
        property string expr: ""
        stdout: StdioCollector {
            onStreamFinished: svc.calcDone(calcProc.expr, text)
        }
    }
    function calcDone(expr, text) {
        if (expr !== svc._calcWant) {
            if (svc._calcWant !== "")
                Qt.callLater(svc.startCalc);
            return;
        }
        const lines = String(text).trim().split("\n");
        const m = (lines[lines.length - 1] || "").match(/^rc=(\d+)$/);
        const value = lines.slice(0, -1).join(" ").trim().replace(/^"(.*)"$/, "$1").replace(/\bo([CFK])\b/g, "°$1");
        const flat = s => s.replace(/\s+/g, "").toLowerCase();
        if (!m || m[1] !== "0" || value === "" || flat(value) === flat(expr))
            svc.calc = null;
        else
            svc.calc = { expr: expr, value: value };
    }
    function calcRows(raw) {
        const c = svc.calc;
        if (!c || raw === "" || (c.expr !== raw && !svc.calcBusy))
            return [];
        return [{
            key: "calc",
            kind: "calc",
            section: "Calculator",
            title: c.value,
            subtitle: c.expr,
            iconName: "",
            glyph: "calculate",
            value: c.value,
            score: 1e9
        }];
    }

    Timer {
        id: filesTimer
        interval: 160
        onTriggered: {
            // the old search is stopped; its (partial) answer is stale and starts this one
            if (filesProc.running)
                filesProc.running = false;
            else
                svc.startFiles();
        }
    }
    function fileTokens(raw) {
        return raw.toLowerCase().split(/\s+/).filter(t => t.length > 0);
    }
    // fd doesn't follow symlinks, and the user folders are links into another disk (~/Videos ->
    // /mnt/GAME_DISK/Videos), so they're searched as roots of their own; the trailing slash makes fd walk a linked root
    readonly property var fileRoots: ["Documents", "Downloads", "Music", "Pictures", "Videos"].map(d => Paths.home + "/" + d + "/")
    function startFiles() {
        const tokens = svc.fileTokens(svc._filesWant);
        if (tokens.length === 0)
            return;
        // fd looks for the longest word; the rest are checked against the path here
        const longest = tokens.reduce((a, b) => b.length > a.length ? b : a);
        filesProc.forQ = svc._filesWant;
        filesProc.command = ["fd", "-i", "-F", "--max-results", "300", "--exclude", ".git", "--exclude", "node_modules", "--exclude", ".cache", "--exclude", "Trash", "--exclude", "target", "--", longest, Paths.home].concat(svc.fileRoots);
        filesProc.running = true;
    }
    Process {
        id: filesProc
        property string forQ: ""
        stdout: StdioCollector {
            onStreamFinished: svc.filesDone(filesProc.forQ, text)
        }
    }
    function filesDone(q, text) {
        if (q !== svc._filesWant) {
            if (svc._filesWant !== "")
                Qt.callLater(svc.startFiles);
            return;
        }
        // a user folder that isn't a link shows up under both roots
        svc.fileHits = [...new Set(String(text).split("\n").filter(l => l.length > 0).map(l => l.replace(/\/\/+/g, "/")))];
        svc.fileHitsFor = q;
    }
    function searchFiles(raw) {
        const tokens = svc.fileTokens(raw);
        if (tokens.length === 0)
            return [];
        const out = [];
        for (const line of svc.fileHits) {
            const dir = line.endsWith("/");
            const path = dir ? line.slice(0, -1) : line;
            const lower = path.toLowerCase();
            const cut = path.lastIndexOf("/");
            const base = path.slice(cut + 1);
            const b = base.toLowerCase();
            if (!tokens.every(t => lower.includes(t)))
                continue;
            // the name over the path, a word start over the middle, shallow and visible over deep and hidden
            let s = 0;
            for (const t of tokens)
                s += b.startsWith(t) ? 3000 : svc.words(b).some(w => w.startsWith(t)) ? 2200 : b.includes(t) ? 1500 : 400;
            // "notes" finds notes/ and notes.md before add_notes.svg
            if (tokens.length === 1 && b.replace(/\.[^.]+$/, "") === tokens[0])
                s += 1000;
            s -= path.split("/").length * 40;
            if (/\/\./.test(path.slice(Paths.home.length)))
                s -= 900;
            out.push({
                key: "file:" + path,
                kind: "file",
                section: "Files",
                title: base,
                subtitle: path.slice(0, cut).replace(Paths.home, "~") || "/",
                iconName: svc.fileIcon(base, dir),
                glyph: dir ? "folder" : svc.fileGlyph(base),
                path: path,
                isDir: dir,
                score: s
            });
        }
        out.sort((a, b) => b.score - a.score || a.title.localeCompare(b.title));
        return out.slice(0, 40);
    }
    // kind and glyph live in Components/FileKind.js, shared with Quick Look's preview and Files
    function fileKind(name) {
        return FileKind.of(name);
    }
    function fileIcon(name, dir) {
        if (dir)
            return "folder";
        return ({ image: "image-x-generic", video: "video-x-generic", audio: "audio-x-generic", pdf: "application-pdf",
            archive: "package-x-generic", code: "text-x-script", text: "text-x-generic" })[svc.fileKind(name)];
    }
    function fileGlyph(name) {
        return ({ image: "image", video: "movie", audio: "music_note" })[svc.fileKind(name)] ?? "description";
    }

    // `:` searches assets/emoji.json; pick counts live in the state dir (a file in the config dir would hot-reload the shell)
    property var emojiList: []
    property var emojiFreq: ({})
    FileView {
        path: svc._emojiWanted ? Quickshell.shellPath("assets/emoji.json") : ""
        onLoaded: {
            try {
                svc.emojiList = JSON.parse(text()).filter(e => e.emoji && !e.label.startsWith("regional indicator"));
            } catch (e) {
                console.warn("launcher: emoji.json parse failed:", e);
            }
        }
    }
    FileView {
        id: emojiFreqFile
        path: svc._emojiWanted ? Paths.state + "/emoji-frequency.json" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                svc.emojiFreq = JSON.parse(text());
            } catch (e) {
                svc.emojiFreq = {};
            }
        }
    }
    function countEmoji(ch) {
        const key = ch.replace(/️/g, "");
        const updated = Object.assign({}, svc.emojiFreq);
        updated[key] = (updated[key] || 0) + 1;
        svc.emojiFreq = updated;
        emojiFreqFile.setText(JSON.stringify(updated));
    }
    function emojiResult(e, score) {
        return {
            key: "emoji:" + e.hexcode,
            kind: "emoji",
            section: "Emoji",
            title: e.label.charAt(0).toUpperCase() + e.label.slice(1),
            subtitle: "",
            iconName: "",
            glyph: "mood",
            emoji: e.emoji,
            score: score
        };
    }
    function searchEmoji(q) {
        const freq = svc.emojiFreq;
        const uses = e => freq[e.emoji.replace(/️/g, "")] || 0;
        const tokens = q.split(/\s+/).filter(t => t.length > 0);
        const out = [];
        if (tokens.length === 0) {
            const seen = new Set();
            for (const e of svc.emojiList) {
                const n = uses(e);
                if (n > 0) {
                    out.push(svc.emojiResult(e, n));
                    seen.add(e.hexcode);
                }
            }
            out.sort((a, b) => b.score - a.score);
            if (out.length < 49) {
                for (const e of svc.emojiList) {
                    if (out.length >= 49)
                        break;
                    if (!seen.has(e.hexcode)) {
                        seen.add(e.hexcode);
                        out.push(svc.emojiResult(e, 0));
                    }
                }
            }
            return out.slice(0, 63);
        }
        for (const e of svc.emojiList) {
            const n = uses(e);
            const label = e.label.toLowerCase();
            const w = svc.words(label);
            let s = label === q ? 5000 : label.startsWith(q) ? 4000 : tokens.every(t => w.some(x => x.startsWith(t) || (t.length > 3 && x.startsWith(t.replace(/e$/, ""))))) ? 3000 : label.includes(q) ? 2000 : 0;
            if (s > 0)
                out.push(svc.emojiResult(e, s + Math.min(500, n * 20)));
        }
        out.sort((a, b) => b.score - a.score);
        return out.slice(0, 63);
    }

    // `>`: what's typed first, then matching history
    function runResult(cmd, past) {
        return {
            key: "run:" + (past ? "h:" : "") + cmd,
            kind: "run",
            section: "Commands",
            title: cmd,
            subtitle: past ? "From history" : "Shift+Enter runs it in kitty",
            iconName: "",
            glyph: past ? "history" : "terminal",
            command: cmd,
            score: 0
        };
    }
    function searchCommands(raw) {
        const out = raw !== "" ? [svc.runResult(raw, false)] : [];
        const q = raw.toLowerCase();
        for (const c of data.commands || [])
            if (c !== raw && c.toLowerCase().includes(q))
                out.push(svc.runResult(c, true));
        return out;
    }

    // `?` (and the last row of any typed search): DuckDuckGo, so !bangs work too
    function webResult(raw) {
        return {
            key: "web",
            kind: "web",
            section: "Web",
            title: raw,
            subtitle: "Search DuckDuckGo",
            iconName: "",
            glyph: "travel_explore",
            url: "https://duckduckgo.com/?q=" + encodeURIComponent(raw),
            score: -1
        };
    }

    // ---- empty query: the dock's pins, topped up with the most used apps, then the latest launches
    // that aren't in the grid already (1 Hero + 5x2 Bento tiles)
    readonly property int gridSize: 11
    readonly property int recentSize: 5
    function entryForPin(p) {
        const raw = String(p.raw || p.id || "");
        const id = String(p.id || "");
        return DesktopEntries.byId(raw) ?? DesktopEntries.byId(raw + ".desktop") ?? DesktopEntries.byId(id) ?? DesktopEntries.byId(id + ".desktop") ?? DesktopEntries.heuristicLookup(raw);
    }
    readonly property var home: {
        data.launches;
        data.hidden;
        const pins = svc.dock ? svc.dock.pinned : [];
        const seen = new Set();
        const grid = [];
        for (const p of pins) {
            const e = svc.entryForPin(p);
            if (!e || svc.isHidden(e) || seen.has(e.id) || grid.length >= svc.gridSize)
                continue;
            seen.add(e.id);
            grid.push(svc.appResult(e, 0));
        }
        const used = svc.apps.filter(e => !seen.has(e.id) && svc.frecency(e.id) > 0);
        used.sort((a, b) => svc.frecency(b.id) - svc.frecency(a.id));
        for (const e of used) {
            if (grid.length >= svc.gridSize)
                break;
            seen.add(e.id);
            grid.push(svc.appResult(e, 0));
        }
        // nothing pinned or launched yet: the first apps by name
        if (grid.length === 0) {
            for (const e of svc.apps.slice().sort((a, b) => a.name.localeCompare(b.name)).slice(0, svc.gridSize)) {
                seen.add(e.id);
                grid.push(svc.appResult(e, 0));
            }
        }
        const recent = svc.apps.filter(e => !seen.has(e.id) && svc.lastLaunch(e.id) > 0);
        // the migrated counts all share one time stamp: the more used of those first
        recent.sort((a, b) => (svc.lastLaunch(b.id) - svc.lastLaunch(a.id)) || (svc.frecency(b.id) - svc.frecency(a.id)) || a.name.localeCompare(b.name));
        return { grid: grid, recent: recent.slice(0, svc.recentSize).map(e => svc.appResult(e, 0)) };
    }

    // ---- query -> results
    property var allApps: [...DesktopEntries.applications.values].filter(e => e.name && !e.noDisplay)
    readonly property var apps: {
        data.hidden;
        return svc.allApps ? svc.allApps.filter(e => !svc.isHidden(e)) : [];
    }
    readonly property var hiddenEntries: {
        data.hidden;
        return svc.allApps ? svc.allApps.filter(e => svc.isHidden(e)).sort((a, b) => a.name.localeCompare(b.name)).map(e => ({
            id: String(e.id || ""),
            name: String(e.name || ""),
            icon: String(e.icon || "")
        })) : [];
    }
    readonly property int hiddenCount: Array.isArray(svc.hiddenEntries) ? svc.hiddenEntries.length : 0

    readonly property var caps: ({ Apps: 40, Games: 10, Actions: 6, Windows: 8 })

    // `modeKey` is the active prefix mode ("" = everything)
    function search(query, modeKey) {
        data.launches; // re-rank after a launch
        data.hidden; // update when apps are hidden/restored
        const raw = String(query || "").trim();
        const q = raw.toLowerCase();
        switch (modeKey) {
        case "windows":
            return svc.searchWindows(q);
        case "calc":
            return svc.calcRows(raw);
        case "run":
            return svc.searchCommands(raw);
        case "web":
            return raw === "" ? [] : [svc.webResult(raw)];
        case "emoji":
            return svc.searchEmoji(q);
        case "files":
            return svc.searchFiles(raw);
        case "clipboard":
            return svc.searchClipboard(q);
        }
        let out;
        if (q === "") {
            out = svc.apps.slice().sort((a, b) => {
                const d = svc.frecency(b.id) - svc.frecency(a.id);
                return d !== 0 ? d : a.name.localeCompare(b.name);
            }).map(e => svc.appResult(e, 0));
        } else {
            const tokens = q.split(/\s+/).filter(t => t.length > 0);
            const groups = { Apps: [], Games: [], Actions: [], Windows: [] };
            for (const e of svc.apps) {
                const s = svc.scoreApp(e, tokens);
                if (s > 0) {
                    const r = svc.appResult(e, s);
                    groups[r.section].push(r);
                }
                for (const a of svc.actionsOf(e)) {
                    const sa = svc.scoreAction(e, a, tokens);
                    if (sa > 0)
                        groups.Actions.push(svc.actionResult(e, a, sa));
                }
            }
            for (const t of svc.windows()) {
                const s = svc.scoreWindow(t, tokens);
                if (s > 0)
                    groups.Windows.push(svc.windowResult(t, s));
            }
            const sections = Object.keys(groups).filter(k => groups[k].length > 0);
            for (const k of sections) {
                groups[k].sort((a, b) => b.score !== a.score ? b.score - a.score : a.title.localeCompare(b.title));
                groups[k] = groups[k].slice(0, svc.caps[k]);
            }
            // the section holding the best match leads; Apps wins ties
            const order = ["Apps", "Games", "Windows", "Actions"];
            sections.sort((a, b) => {
                const d = groups[b][0].score - groups[a][0].score;
                return d !== 0 ? d : order.indexOf(a) - order.indexOf(b);
            });
            // a sum or conversion answers on top; the web search is always the last way out
            out = [].concat(svc.calcRows(raw), ...sections.map(k => groups[k]), [svc.webResult(raw)]);
        }
        return out;
    }

    // `@`: windows only, every one of them when there's nothing typed yet
    function searchWindows(q) {
        const tokens = q.split(/\s+/).filter(t => t.length > 0);
        const out = [];
        for (const t of svc.windows()) {
            const s = tokens.length === 0 ? 1 : svc.scoreWindow(t, tokens);
            if (s > 0)
                out.push(svc.windowResult(t, s));
        }
        // ties (all of them when nothing is typed) go by workspace, special workspaces last
        const ws = r => {
            const id = r.workspaceId ?? 0;
            return id < 0 ? 1e6 - id : id;
        };
        out.sort((a, b) => b.score !== a.score ? b.score - a.score : ws(a) - ws(b));
        return out;
    }

    // `,`: clipboard history (pins first, then recent clips); Enter pastes, Shift+Enter copies only
    function clipResult(e) {
        const facts = (e.kind === "video" || e.kind === "file") ? Clipboard.factsFor(e) : null;
        const glyph = ({ link: "link", color: "palette", image: "image", video: "movie", file: "description", binary: "description" })[e.kind] ?? "notes";
        const thumb = e.kind === "image" ? Clipboard.imageFor(e)
            : (e.kind === "video" && facts && facts.thumb ? "file://" + facts.thumb : Clipboard.pictureOf(e, facts));
        return {
            key: "clip:" + e.key,
            kind: "clip",
            section: e.pinned ? "Pinned" : "Clipboard",
            title: Clipboard.titleOf(e, facts),
            subtitle: Clipboard.metaOf(e, facts),
            iconName: "",
            glyph: glyph,
            clip: e,
            clipKind: e.kind,
            clipColor: e.kind === "color" ? Clipboard.colorOf(e.preview) : "",
            clipThumb: thumb,
            pinned: !!e.pinned,
            score: 0
        };
    }
    function searchClipboard(q) {
        const tokens = q.split(/\s+/).filter(t => t.length > 0);
        const pinned = new Set(Clipboard.pins.map(p => p.kind + "\n" + p.preview));
        const all = [];
        for (const p of Clipboard.pins)
            all.push(p);
        for (const e of Clipboard.entries)
            if (!pinned.has(e.kind + "\n" + e.preview))
                all.push(e);
        const out = [];
        for (const e of all) {
            if (tokens.length > 0) {
                const hay = [e.preview, e.name || "", e.kind, e.kind === "image" ? "image picture " + e.w + "x" + e.h : ""].join(" ").toLowerCase();
                if (!tokens.every(t => hay.includes(t)))
                    continue;
            }
            out.push(svc.clipResult(e));
            if (out.length >= 40)
                break;
        }
        return out;
    }

    // set by shell.qml: confirms copies
    property var toast: null
    function copy(text, what) {
        Quickshell.execDetached(["wl-copy", "--", text]);
        if (svc.toast)
            svc.toast.showToast(what + " copied");
    }
    function remember(cmd) {
        data.commands = [cmd].concat((data.commands || []).filter(c => c !== cmd)).slice(0, 20);
    }

    // ---- drag out (Components/DragOut): what a result carries when it's dragged out of the launcher. A file or an
    // app (its .desktop file) goes as a file:// URI, a sum's answer, an emoji or a web search as text.
    function dragData(r) {
        if (!r)
            return null;
        switch (r.kind) {
        case "file":
            return { "text/uri-list": svc.fileUri(r.path) + "\r\n", "text/plain": r.path };
        case "app":
        case "game": {
            const p = svc.desktopFile(r.entryId);
            return p ? { "text/uri-list": svc.fileUri(p) + "\r\n", "text/plain": p } : null;
        }
        case "calc":
            return r.value ? { "text/plain": String(r.value) } : null;
        case "emoji":
            return { "text/plain": r.emoji };
        case "web":
            return { "text/uri-list": r.url + "\r\n", "text/plain": r.url };
        case "clip":
            return r.clip && (r.clipKind === "text" || r.clipKind === "link" || r.clipKind === "color") ? { "text/plain": r.clip.preview } : null;
        }
        return null;
    }
    // an image file rides under the cursor as its own thumbnail
    function dragPicture(r) {
        return r && r.kind === "file" && !r.isDir && svc.fileKind(r.title) === "image" ? svc.fileUri(r.path) : "";
    }
    function fileUri(path) {
        return "file://" + path.split("/").map(encodeURIComponent).join("/");
    }
    // DesktopEntry doesn't say where its file is: the application folders are listed once (and after an
    // install), the first folder in XDG order winning, keyed like the entry ids (sub/dir/x.desktop -> sub-dir-x)
    property var _desktopFiles: ({})
    function desktopFile(entryOrId) {
        const raw = typeof entryOrId === "string" ? entryOrId : (entryOrId && entryOrId.id || "");
        return svc._desktopFiles[String(raw).replace(/\.desktop$/, "")] || "";
    }
    function scanDesktopFiles() {
        if (!desktopProc.running)
            desktopProc.running = true;
    }
    Component.onCompleted: svc.scanDesktopFiles()
    Process {
        id: desktopProc
        command: ["sh", "-c", 'IFS=:; for d in ${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do [ -d "$d/applications" ] && find -L "$d/applications" -name "*.desktop" -printf "%P\\t%p\\n"; done']
        stdout: StdioCollector {
            onStreamFinished: {
                const map = {};
                for (const line of String(text).split("\n")) {
                    const tab = line.indexOf("\t");
                    if (tab < 0)
                        continue;
                    const id = line.slice(0, tab).replace(/\.desktop$/, "").replace(/\//g, "-");
                    if (!(id in map))
                        map[id] = line.slice(tab + 1);
                }
                svc._desktopFiles = map;
            }
        }
    }

    // ---- running a result. `alt` is Shift+Enter: pin or unpin an app, copy a whole sum, run a command in
    // kitty, open a file's folder.
    function run(r, alt) {
        if (!r)
            return false;
        switch (r.kind) {
        case "app":
        case "game": {
            if (alt) {
                svc.togglePin(r.entryId);
                return false;
            }
            const e = svc.entryById(r.entryId);
            if (!e)
                return false;
            svc.recordLaunch(e.id);
            e.execute();
            return true;
        }
        case "action": {
            const e = svc.entryById(r.entryId);
            if (!e)
                return false;
            const a = svc.actionsOf(e).find(x => String(x.id || "") === r.actionId);
            if (!a)
                return false;
            svc.recordLaunch(e.id);
            a.execute();
            return true;
        }
        case "window": {
            // a minimized window goes back through the dock; otherwise raised too, like Mission Control, so
            // a floating window left under another one doesn't lose focus again to follow_mouse
            const t = svc.toplevelByAddress(r.address);
            if (t && svc.dock && svc.dock.isMinimized(t)) {
                svc.dock.focusToplevel(t);
            } else if (r.address) {
                const a = String(r.address);
                const addr = a.startsWith("0x") ? a : "0x" + a;
                // one ordered batch (separate dispatches can land out of order)
                Quickshell.execDetached(["/usr/bin/hyprctl", "--batch",
                    'dispatch hl.dsp.window.alter_zorder({ mode = "top", window = "address:' + addr + '" }) ; dispatch hl.dsp.focus({ window = "address:' + addr + '" })']);
            }
            return true;
        }
        case "calc":
            svc.copy(alt ? r.subtitle + " = " + r.value : r.value, "Answer");
            return true;
        case "run":
            svc.remember(r.command);
            // from the home folder, like a new terminal
            Quickshell.execDetached(alt ? ["kitty", "--directory", Paths.home, "--hold", "sh", "-c", r.command]
                : ["sh", "-c", 'cd "$HOME" && exec sh -c "$1"', "sh", r.command]);
            return true;
        case "web":
            Quickshell.execDetached(["xdg-open", r.url]);
            return true;
        case "emoji":
            svc.copy(r.emoji, "Emoji");
            svc.countEmoji(r.emoji);
            return true;
        case "file":
            if (alt)
                Paths.showInFiles(r.path);
            else
                Quickshell.execDetached(["xdg-open", r.path]);
            return true;
        case "clip":
            Clipboard.copy(r.clip, !alt);
            return true;
        }
        return false;
    }

    function dockId(entryOrId) {
        return svc.normId(entryOrId);
    }
    function isPinned(entryOrId) {
        const cleanId = svc.dockId(entryOrId);
        return cleanId !== "" && !!svc.dock && svc.dock.isPinned(cleanId);
    }
    function togglePin(entryOrId) {
        const raw = typeof entryOrId === "string" ? entryOrId : String(entryOrId && entryOrId.id || "");
        if (!raw)
            return;
        const cleanId = svc.dockId(raw);
        if (svc.dock) {
            if (svc.dock.isPinned(cleanId))
                svc.dock.unpin(cleanId);
            else
                svc.dock.pin(cleanId, raw.replace(/\.desktop$/, ""));
        } else {
            Quickshell.execDetached(["qs", "ipc", "call", "dock", "pin", cleanId]);
        }
    }
}
