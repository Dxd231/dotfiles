pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs

// Clipboard history behind the clipboard view. cliphist keeps the history; this turns its list into typed
// entries, adds first-seen times (day sections), pins (copies kept in the state dir, so they outlive a wipe and
// cliphist's 750-item cap), media facts for images and files (scripts/clip_media.py), and copies / pastes
// them back with the right MIME type: a copied file (a recording) goes back as text/uri-list, so it pastes as
// the file and not as its path.
//   entry: { key, id | pid, pinned, kind: text|link|color|image|video|file|binary, preview, ext, w, h, time }
//   (files also: name, count (links in it), picture (one picture file: shown as the picture))
Singleton {
    id: svc

    // set by shell.qml: the "Copied to clipboard" snackbar
    property var toast: null
    // emitted by ClipboardManagerView's switcher pill; Modules/AppLauncher listens and opens itself
    signal switchToLauncher()

    readonly property string cacheDir: Paths.cache + "/clipboard"
    readonly property string pinDir: Paths.state + "/clipboard"

    // ---- history
    property var entries: []
    property bool loaded: false
    property string _lastRawList: ""
    // ids already seen, to tell a fresh copy from a re-list
    property var _known: ({})
    property bool _baseline: false
    // our own copies don't need a "Copied" toast
    property real _selfCopyAt: 0

    // first-seen time per cliphist id (ms; 0 = before this was recorded). `seeded` marks the first run, when
    // the whole old history goes to "Earlier" instead of "Today". Old image times carry over.
    FileView {
        id: timesFile
        path: Quickshell.dataPath("clipboard-timestamps.json")
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onAdapterUpdated: writeAdapter()
        JsonAdapter {
            id: times
            property var timestamps: ({})
            property bool seeded: false
        }
    }

    // ---- pins: { pid, kind, preview, file (content), ext, w, h, time, path, name, count, picture, thumb, dur, size }
    FileView {
        id: pinsFile
        path: svc.pinDir + "/pins.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onAdapterUpdated: writeAdapter()
        JsonAdapter {
            id: pinStore
            property var pins: []
        }
    }
    readonly property var pins: (pinStore.pins || []).map(p => Object.assign({ key: "p:" + p.pid, pinned: true }, p))

    Component.onCompleted: {
        Quickshell.execDetached(["mkdir", "-p", svc.pinDir + "/pins", svc.cacheDir]);
        svc.refresh();
    }

    function parse(line) {
        const tab = line.indexOf("\t");
        if (tab < 0)
            return null;
        const id = line.slice(0, tab);
        const p = line.slice(tab + 1);
        const e = { key: "c:" + id, id: id, raw: line, preview: p, kind: "text", ext: "", w: 0, h: 0, size: "", pinned: false, time: 0 };
        const img = p.match(/^\[\[ binary data (.+?) (\w+) (\d+)x(\d+) \]\]$/);
        if (img) {
            e.kind = "image";
            e.size = img[1];
            e.ext = img[2].toLowerCase();
            e.w = +img[3];
            e.h = +img[4];
            return e;
        }
        if (p.startsWith("[[ binary data")) {
            e.kind = "binary";
            return e;
        }
        const t = p.trim();
        // one file:// link, or several (files copied in a file manager; cliphist's list joins the lines)
        const links = t.split(/\s+/);
        if (/^file:\/\/\S/.test(t) && links.every(l => l.startsWith("file://"))) {
            const one = links.length === 1;
            e.kind = one && /\.(mp4|mkv|webm|mov|avi|m4v|wmv|flv)$/i.test(t) ? "video" : "file";
            e.name = svc.uriDecode(links[0].replace(/\/+$/, "").replace(/^.*\//, "")) + (one ? "" : " and " + (links.length - 1) + " more");
            e.count = links.length;
            e.picture = one && /\.(png|jpe?g|webp|gif|avif|bmp|jxl|tiff?)$/i.test(t);
        } else if (/^(https?|ftp):\/\/\S+$/i.test(t)) {
            e.kind = "link";
        } else if (/^(#[0-9a-f]{3,4}|#[0-9a-f]{6}|#[0-9a-f]{8}|(rgb|hsl)a?\([^)]*\))$/i.test(t)) {
            e.kind = "color";
        }
        return e;
    }
    // ---- words for a clip: its title line and kind · size · time
    function clock(ms) {
        if (!ms)
            return "";
        const d = new Date(ms);
        const now = new Date();
        return d.toDateString() === now.toDateString() ? Qt.formatTime(d, "HH:mm") : Qt.formatDate(d, "MMM d");
    }
    function bytes(n) {
        if (!n)
            return "";
        const u = ["B", "KB", "MB", "GB"];
        let i = 0;
        while (n >= 1024 && i < u.length - 1) {
            n /= 1024;
            i++;
        }
        return (i === 0 ? n : n.toFixed(n < 10 ? 1 : 0)) + " " + u[i];
    }
    function duration(s) {
        if (!s)
            return "";
        s = Math.round(s);
        const m = Math.floor(s / 60);
        return m + ":" + String(s % 60).padStart(2, "0");
    }
    function titleOf(entry, facts) {
        if (!entry)
            return "";
        const kind = entry.kind;
        switch (kind) {
        case "image":
            return entry.w + " × " + entry.h;
        case "video":
        case "file":
            return entry.name || (facts && facts.path ? facts.path.replace(/^.*\//, "") : entry.preview);
        case "link":
            return entry.preview.trim().replace(/^https?:\/\/(www\.)?/i, "");
        case "binary":
            return "Binary data";
        }
        return entry.preview.replace(/\s+/g, " ").trim();
    }
    function metaOf(entry, facts) {
        if (!entry)
            return "";
        const kind = entry.kind;
        const label = ({ text: "Text", link: "Link", color: "Colour", image: "Image", video: "Video", file: "File", binary: "Data" })[kind] ?? "";
        const bits = [label];
        if (kind === "image")
            bits.push(String(entry.ext).toUpperCase(), entry.size);
        if (facts) {
            if (facts.exists === false)
                bits.push("Missing");
            if (facts.dur)
                bits.push(svc.duration(facts.dur));
            if (facts.size)
                bits.push(svc.bytes(facts.size));
        }
        bits.push(svc.clock(entry.time));
        return bits.filter(b => b).join(" · ");
    }

    // a CSS colour as a QML colour (CSS #rrggbbaa is Qt's #aarrggbb)
    function colorOf(s) {
        const t = String(s || "").trim();
        let m = t.match(/^#([0-9a-f]{3,4}|[0-9a-f]{6}|[0-9a-f]{8})$/i);
        if (m) {
            let h = m[1];
            if (h.length <= 4)
                h = h.split("").map(c => c + c).join("");
            return h.length === 8 ? "#" + h.slice(6) + h.slice(0, 6) : "#" + h;
        }
        m = t.match(/^(rgb|hsl)a?\(\s*([\d.]+)(?:deg)?[\s,]+([\d.]+)%?[\s,]+([\d.]+)%?(?:[\s,/]+([\d.]+)(%?))?\s*\)$/i);
        if (!m)
            return "transparent";
        const a = m[5] === undefined ? 1 : m[6] ? +m[5] / 100 : +m[5];
        if (m[1].toLowerCase() === "rgb")
            return Qt.rgba(+m[2] / 255, +m[3] / 255, +m[4] / 255, a);
        return Qt.hsla((+m[2] % 360) / 360, +m[3] / 100, +m[4] / 100, a);
    }
    // formatted representations of a CSS colour string for the cinema swatch preview
    function colorFormats(s) {
        const c = Qt.color(svc.colorOf(s));
        if (!c || Qt.colorEqual(c, "transparent"))
            return { hex: String(s || "").trim(), rgb: "", hsl: "", light: true };
        const r = Math.round(c.r * 255), g = Math.round(c.g * 255), b = Math.round(c.b * 255);
        const h2 = n => n.toString(16).padStart(2, "0").toUpperCase();
        const hex = "#" + h2(r) + h2(g) + h2(b);
        const hue = c.hslHue < 0 ? 0 : Math.round(c.hslHue * 360);
        const sat = Math.round(c.hslSaturation * 100);
        const lig = Math.round(c.hslLightness * 100);
        // relative luminance for crisp contrast on the swatch
        const lum = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
        return {
            hex: hex,
            rgb: "rgb(" + r + ", " + g + ", " + b + ")",
            hsl: "hsl(" + hue + "°, " + sat + "%, " + lig + "%)",
            light: lum > 0.55
        };
    }
    function uriDecode(s) {
        try {
            return decodeURIComponent(s);
        } catch (err) {
            return s;
        }
    }

    // ---- text analysis & shared filtering / per-filter counts
    function textStats(text) {
        const s = String(text || "");
        const trimmed = s.trim();
        const chars = trimmed.length;
        const words = trimmed === "" ? 0 : trimmed.split(/\s+/).length;
        const lines = trimmed === "" ? 0 : s.replace(/\r\n/g, "\n").split("\n").length;
        const isCode = /\n[ \t]{2,}\S|[{};]\s*\n|^\s*(import|def|function|const|let|class|#include|fn|pub|use)\b/m.test(s);
        const isShort = chars > 0 && chars <= 140 && lines <= 3 && !isCode;
        return { chars: chars, words: words, lines: lines, isShort: isShort, isCode: isCode };
    }
    function inFilter(e, filterKey) {
        if (!e)
            return false;
        switch (filterKey) {
        case "text":
            return e.kind === "text" || e.kind === "color" || e.kind === "binary";
        case "link":
            return e.kind === "link";
        case "image":
            return e.kind === "image" || !!e.picture;
        case "video":
            return e.kind === "video" || e.kind === "file";
        }
        return true;
    }
    function matches(e, tokens) {
        if (!e)
            return false;
        if (!tokens || tokens.length === 0)
            return true;
        const hay = [e.preview, e.name || "", e.kind, e.kind === "image" ? "image picture " + e.w + "x" + e.h : ""].join(" ").toLowerCase();
        return tokens.every(t => hay.includes(t));
    }
    function countsFor(query) {
        const tokens = String(query || "").trim().toLowerCase().split(/\s+/).filter(t => t.length > 0);
        const pinned = new Set(svc.pins.map(p => p.kind + "\n" + p.preview));
        const counts = { all: 0, text: 0, link: 0, image: 0, video: 0 };
        const tally = e => {
            if (!svc.matches(e, tokens))
                return;
            counts.all++;
            if (svc.inFilter(e, "text"))
                counts.text++;
            if (svc.inFilter(e, "link"))
                counts.link++;
            if (svc.inFilter(e, "image"))
                counts.image++;
            if (svc.inFilter(e, "video"))
                counts.video++;
        };
        for (const p of svc.pins)
            tally(p);
        for (const e of svc.entries)
            if (!pinned.has(e.kind + "\n" + e.preview))
                tally(e);
        return counts;
    }

    function refresh() {
        listProc.run();
    }
    Process {
        id: listProc
        command: ["cliphist", "list"]
        // only the newest request counts (Components/Job.qml, written out here: a service can't import
        // qs.Components): a replaced run still reports its late output and exit, and `stale` marks them
        property int _asked: 0
        property int _ran: 0
        readonly property bool stale: _asked !== _ran
        function run(cmd) {
            _asked++;
            if (cmd !== undefined)
                command = cmd;
            running = false;
            running = true;
        }
        onStarted: _ran = _asked
        stdout: StdioCollector {
            // a listing stopped for a newer one is cut short: taken as the history, the entries past the
            // cut would leave the first-seen file and come back as just copied
            onStreamFinished: if (!listProc.stale) svc.listed(text)
        }
    }
    function listed(text) {
        const rawText = String(text);
        if (svc.loaded && rawText === svc._lastRawList && svc.pendingDeletes.length === 0 && !deleteProc.running) {
            svc.removing = ({});
            return;
        }
        svc._lastRawList = rawText;
        const parsed = rawText.split("\n").filter(l => l.length > 0).map(svc.parse).filter(e => e !== null);

        // first-seen times; ids that left the history drop out of the file
        const old = times.timestamps || {};
        const next = {};
        const now = Date.now();
        let changed = !times.seeded;
        for (const e of parsed) {
            if (old[e.id] !== undefined) {
                next[e.id] = old[e.id];
            } else {
                next[e.id] = times.seeded ? now : 0;
                changed = true;
            }
            e.time = next[e.id];
        }
        if (Object.keys(old).length !== Object.keys(next).length)
            changed = true;
        if (changed) {
            times.timestamps = next;
            times.seeded = true;
        }

        // a new id on top is a fresh copy (a screenshot's own card and our own copies say so already)
        if (svc._baseline && parsed.length > 0 && !svc._known[parsed[0].id] && svc.toast
                && Date.now() - Capture.lastCopy > 2500 && Date.now() - svc._selfCopyAt > 1500)
            svc.toast.showToast("Copied to clipboard");
        const known = {};
        for (const e of parsed)
            known[e.id] = true;
        svc._known = known;
        svc._baseline = true;

        // facts learned for a video/file link
        for (const e of parsed) {
            const m = svc.media[e.id];
            if (m && m.path !== undefined && (e.kind === "file" || e.kind === "video"))
                e.kind = m.video ? "video" : "file";
        }
        // once a session: decoded pictures of clips that have left the history go
        if (!svc.loaded)
            svc.ask("prune:" + parsed.filter(e => e.kind === "image").map(e => e.id).join(","));
        svc.entries = parsed;
        svc.loaded = true;
        svc.removing = svc.pendingDeletes.length > 0 || deleteProc.running ? svc.removing : ({});
        svc.queueFileFacts();
    }

    // the clipboard changes -> one line from the watcher -> list again once cliphist has stored it
    Process {
        running: true
        // an orphan (quickshell gone) hits a closed pipe on the next change and takes its wl-paste with it
        command: ["sh", "-c", "trap '' PIPE; exec wl-paste --watch sh -c 'echo changed || kill $PPID'"]
        stdout: SplitParser {
            onRead: settle.restart()
        }
    }
    Timer {
        id: settle
        interval: 250
        onTriggered: svc.refresh()
    }

    // ---- media facts: decoded pictures for image rows, path / size / duration / thumbnail for file links.
    // Jobs gather for a moment and run as one batch; answers stream back line by line.
    property var media: ({})
    property var _jobs: []
    property var _asked: ({})
    function imageFor(e) {
        if (!e || e.kind !== "image")
            return "";
        if (e.pinned)
            return "file://" + e.file;
        const m = svc.media[e.id];
        if (m)
            return m.file ? "file://" + m.file : "";
        svc.ask("img:" + e.id + ":" + e.ext);
        return "";
    }
    // a copied picture file: the picture itself (file:// url), once its facts say it is still there
    function pictureOf(e, facts) {
        return e && e.picture && facts && facts.exists !== false && facts.path ? "file://" + facts.path : "";
    }
    function factsFor(e) {
        if (!e)
            return null;
        if (e.pinned)
            return e.path !== undefined ? { path: e.path, exists: e.exists !== false, size: e.bytes || 0, video: e.kind === "video", dur: e.dur || 0, thumb: e.thumb || "" } : null;
        return svc.media[e.id] ?? null;
    }
    function queueFileFacts() {
        for (const e of svc.entries)
            if ((e.kind === "file" || e.kind === "video") && !svc.media[e.id])
                svc.ask("file:" + e.id);
    }
    function ask(job) {
        if (svc._asked[job])
            return;
        svc._asked[job] = true;
        svc._jobs.push(job);
        mediaKick.restart();
    }
    Timer {
        id: mediaKick
        interval: 40
        onTriggered: {
            if (mediaProc.running || svc._jobs.length === 0)
                return;
            const batch = svc._jobs.splice(0, 40);
            mediaProc.command = ["python3", "-I", Quickshell.shellPath("scripts/clip_media.py"), svc.cacheDir].concat(batch);
            mediaProc.running = true;
        }
    }
    Process {
        id: mediaProc
        stdout: SplitParser {
            onRead: line => {
                try {
                    const r = JSON.parse(line);
                    const next = Object.assign({}, svc.media);
                    next[r.id] = r;
                    svc.media = next;
                    if (r.path !== undefined)
                        svc.retype(r);
                } catch (err) {}
            }
        }
        onRunningChanged: if (!running && svc._jobs.length > 0) mediaKick.restart()
    }
    // a link whose preview was cut short learns here whether it is a video
    function retype(r) {
        const i = svc.entries.findIndex(e => e.id === r.id);
        if (i < 0)
            return;
        const kind = r.video ? "video" : "file";
        if (svc.entries[i].kind === kind)
            return;
        const next = svc.entries.slice();
        next[i] = Object.assign({}, next[i], { kind: kind });
        svc.entries = next;
    }

    // ---- the full text of an entry, for the preview (stale answers are dropped)
    property string previewKey: ""
    property string previewText: ""
    property bool previewBusy: false
    function loadPreview(e) {
        if (!e || e.kind === "image") {
            svc.previewKey = e ? e.key : "";
            svc.previewText = "";
            return;
        }
        if (e.key === svc.previewKey && !svc.previewBusy)
            return;
        svc.previewKey = e.key;
        svc.previewBusy = true;
        previewProc.forKey = e.key;
        previewProc.run(e.pinned ? ["head", "-c", "200000", e.file] : ["sh", "-c", 'cliphist decode "$1" | head -c 200000', "sh", e.id]);
    }
    Process {
        id: previewProc
        property string forKey: ""
        // only the newest request counts (Components/Job.qml, written out here: a service can't import
        // qs.Components): a replaced run still reports its late output and exit, and `stale` marks them
        property int _asked: 0
        property int _ran: 0
        readonly property bool stale: _asked !== _ran
        function run(cmd) {
            _asked++;
            if (cmd !== undefined)
                command = cmd;
            running = false;
            running = true;
        }
        onStarted: _ran = _asked
        stdout: StdioCollector {
            onStreamFinished: {
                // the entry before, stopped late: forKey already names the new one
                if (previewProc.stale || previewProc.forKey !== svc.previewKey)
                    return;
                svc.previewText = text;
                svc.previewBusy = false;
            }
        }
    }

    // ---- copy / paste. Paste copies, waits for the view to fold and the app to get its keyboard back, then
    // sends Ctrl+V (Ctrl+Shift+V in a terminal).
    readonly property var terminals: ["kitty", "foot", "alacritty", "org.wezfurlong.wezterm", "com.mitchellh.ghostty", "xterm", "konsole", "org.gnome.console", "org.gnome.ptyxis"]
    function copyScript(e) {
        const src = e.pinned ? 'cat -- "$1"' : 'cliphist decode "$1"';
        if (e.kind === "image")
            return src + " | wl-copy -t image/" + (e.ext === "jpg" ? "jpeg" : e.ext || "png");
        if (e.kind === "video" || e.kind === "file")
            return src + (e.count > 1 ? "" : " | head -n 1") + " | wl-copy -t text/uri-list";
        if (e.kind === "binary")
            return src + " | wl-copy";
        return src + " | wl-copy -t 'text/plain;charset=utf-8'";
    }
    function copy(e, paste) {
        if (!e)
            return;
        let script = svc.copyScript(e);
        if (paste) {
            const ipc = Hyprland.activeToplevel ? Hyprland.activeToplevel.lastIpcObject : null;
            const cls = String(ipc ? ipc.class || "" : "").toLowerCase();
            const shift = svc.terminals.includes(cls);
            script += "; sleep 0.3; wtype -M ctrl " + (shift ? "-M shift -k v -m shift" : "-k v") + " -m ctrl";
        }
        svc._selfCopyAt = Date.now();
        Quickshell.execDetached(["sh", "-c", script, "sh", e.pinned ? e.file : e.id]);
        if (!paste && svc.toast)
            svc.toast.showToast(e.kind === "video" ? "Video copied" : e.kind === "file" ? "File copied" : e.kind === "image" ? "Image copied" : "Copied to clipboard");
    }
    function copyText(text, label) {
        const s = String(text ?? "");
        if (s === "")
            return;
        svc._selfCopyAt = Date.now();
        Quickshell.execDetached(["wl-copy", "-t", "text/plain;charset=utf-8", "--", s]);
        if (svc.toast)
            svc.toast.showToast((label || "Text") + " copied");
    }

    // ---- edit image in Satty (copies the edited result back to the clipboard)
    function canEdit(e) {
        if (!e)
            return false;
        if (e.kind === "image")
            return e.pinned ? !!e.file : !!e.id;
        if (e.kind === "file" && e.picture) {
            const f = svc.factsFor(e);
            return !!f && f.exists !== false && !!f.path;
        }
        return false;
    }
    function edit(e) {
        if (!svc.canEdit(e))
            return;
        const sattyArgs = ["--early-exit", "--copy-command", "wl-copy", "--actions-on-enter", "save-to-clipboard", "--actions-on-enter", "exit"];
        let path = "";
        if (e.kind === "image") {
            if (e.pinned)
                path = e.file;
            else if (svc.media[e.id] && svc.media[e.id].file)
                path = svc.media[e.id].file;
        } else {
            const f = svc.factsFor(e);
            path = f ? f.path : "";
        }
        if (path) {
            Quickshell.execDetached(["satty", "--filename", path].concat(sattyArgs));
        } else {
            Quickshell.execDetached([
                "sh", "-c",
                'cliphist decode "$1" | satty --filename - --early-exit --copy-command wl-copy --actions-on-enter save-to-clipboard --actions-on-enter exit',
                "sh", e.id
            ]);
        }
    }

    // ---- pins
    function isPinned(e) {
        return !!e && (e.pinned || svc.pins.some(p => p.kind === e.kind && p.preview === e.preview));
    }
    function togglePin(e) {
        if (!e)
            return;
        if (e.pinned) {
            svc.unpin(e.pid);
            return;
        }
        const same = svc.pins.find(p => p.kind === e.kind && p.preview === e.preview);
        if (same) {
            svc.unpin(same.pid);
            return;
        }
        const pid = Date.now().toString(36);
        const file = svc.pinDir + "/pins/" + pid + "." + (e.kind === "image" ? e.ext || "png" : "txt");
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$(dirname "$2")" && cliphist decode "$1" > "$2"', "sh", e.id, file]);
        const f = svc.media[e.id] || {};
        const rec = { pid: pid, kind: e.kind, preview: e.preview, file: file, ext: e.ext, w: e.w, h: e.h, size: e.size, name: e.name || "", count: e.count || 0, picture: !!e.picture, time: Date.now() };
        if (f.path !== undefined)
            Object.assign(rec, { path: f.path, exists: f.exists, bytes: f.size, dur: f.dur, thumb: f.thumb });
        pinStore.pins = [rec].concat(pinStore.pins || []);
        if (svc.toast)
            svc.toast.showToast("Pinned");
    }
    function unpin(pid) {
        const p = (pinStore.pins || []).find(x => x.pid === pid);
        if (!p)
            return;
        pinStore.pins = pinStore.pins.filter(x => x.pid !== pid);
        Quickshell.execDetached(["rm", "-f", "--", p.file]);
    }

    // ---- delete: the row folds away first (`removing`), then a batch goes to cliphist
    property var removing: ({})
    property var pendingDeletes: []
    function remove(e) {
        if (!e || svc.removing[e.key])
            return;
        const r = Object.assign({}, svc.removing);
        r[e.key] = true;
        svc.removing = r;
        if (e.pinned) {
            Qt.callLater(() => svc.unpin(e.pid));
            return;
        }
        svc.pendingDeletes = svc.pendingDeletes.concat([e]);
        deleteGo.restart();
    }
    Timer {
        id: deleteGo
        interval: 220
        onTriggered: {
            if (svc.pendingDeletes.length === 0)
                return;
            // never kill a delete in flight: wait for it, then send the whole batch
            if (deleteProc.running) {
                restart();
                return;
            }
            const batch = svc.pendingDeletes;
            svc.pendingDeletes = [];
            // lines go in as argv (no stdin race); the batch's ids follow so their cached pictures go too
            deleteProc.command = ["sh", "-c", "n=$1; d=$2; shift 2; i=0; while [ $i -lt $n ]; do printf '%s\\n' \"$1\"; shift; i=$((i+1)); done | cliphist delete; for id in \"$@\"; do rm -f -- \"$d/$id\".*; done",
                "sh", String(batch.length), svc.cacheDir].concat(batch.map(e => e.raw), batch.map(e => e.id));
            deleteProc.running = true;
        }
    }
    Process {
        id: deleteProc
        onExited: svc.refresh()
    }

    // clears the history; pins stay
    function wipe() {
        wipeProc.running = true;
    }
    Process {
        id: wipeProc
        command: ["sh", "-c", 'cliphist wipe; rm -f -- "$1"/*.*', "sh", svc.cacheDir]
        onExited: {
            svc.media = ({});
            svc._asked = ({});
            svc.refresh();
        }
    }
}
