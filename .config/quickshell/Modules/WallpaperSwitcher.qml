pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.Components

// Wallpaper picker: a full-screen hero carousel over ~/Pictures/Wallpapers (or online posts),
// with matugen color mode / preference controls. Applying a wallpaper re-themes
// the whole shell (matugen writes colors.json, which Colors.qml watches).
Item {
    id: root


    property string wallpaperDir: "$HOME/Pictures/Wallpapers"
    property int cardWidth: 760          // the hero item; every item has cardHeight and only its mask width changes
    property int cardHeight: 428

    // ---- look & feel knobs ----
    property real scrimOpacity: 0.5      // dimming behind the carousel (0 = none)
    property int carouselGap: 8          // M3 carousel item gap
    property real navRepeatMs: 90        // min time between steps while a key / the wheel is held

    // ---- M3 hero carousel keylines (docs/m3e.md): item widths at 0, ±1, ±2, ±3 and "gone" past the edge ----
    // the hero is cardWidth, the edge sliver is 56 (m3_carousel_small_item_size_max); the medium and small items
    // share what is left of the half screen 72:28
    readonly property int slotStride: 120 // ListView slot pitch; cards draw at their keyline instead of their slot
    readonly property var keyW: {
        const half = Math.max(0, (coverflow.width - root.cardWidth) / 2);
        const rest = Math.max(80, half - 4 * root.carouselGap - 56);
        return [root.cardWidth, Math.round(rest * 0.72), Math.round(rest * 0.28), 56, 1];
    }
    readonly property var keyC: {
        const w = root.keyW, c = [0];
        for (let k = 1; k < w.length; k++)
            c.push(c[k - 1] + w[k - 1] / 2 + root.carouselGap + w[k] / 2);
        return c;
    }
    // width and centre offset of an item `a` items from the middle, interpolated between keylines
    function keyWidth(a) {
        const w = root.keyW, n = w.length - 1;
        if (a >= n)
            return w[n];
        const k = Math.floor(a), f = a - k;
        return w[k] + (w[k + 1] - w[k]) * f;
    }
    function keyCenter(a) {
        const c = root.keyC, n = c.length - 1;
        if (a >= n)
            return c[n] + (a - n) * (root.carouselGap + 1);
        const k = Math.floor(a), f = a - k;
        return c[k] + (c[k + 1] - c[k]) * f;
    }

    // ---- shape and motion state shared by the header, the counter and the backdrop ----
    readonly property var shapeCycle: [1, 5, 4, 2, 0]
    property int selShape: 1
    property int selFrom: 1
    property real selMorph: 1
    property bool selSpring: true
    // the blurred backdrop cross-fades between two layers
    property string ambA: ""
    property string ambB: ""
    property bool ambFront: true         // true: layer A is the visible one
    readonly property string backdropSource: isSelectedOnline ? curEntry.thumb : localSrc(selectedPath)

    // a new selection: next shape, snap the morph to 0 and let it spring (and overshoot) to 1
    onCurrentIndexChanged: {
        root.maybeLoadMore();
        selFrom = selShape;
        selShape = shapeCycle[(shapeCycle.indexOf(selShape) + 1) % shapeCycle.length];
        selSpring = false;
        selMorph = 0;
        selSpring = true;
        selMorph = 1;
    }
    Behavior on selMorph {
        enabled: root.selSpring
        SpringAnimation { spring: Motion.springLanding.spring; damping: Motion.springLanding.damping; epsilon: 0.001 }
    }
    onBackdropSourceChanged: {
        if (backdropSource === "")
            return;
        if (ambFront)
            ambB = backdropSource;
        else
            ambA = backdropSource;
        ambFront = !ambFront;
    }

    property bool isOpen: false
    property string currentWallpaper: ""
    property int currentIndex: 0
    property bool wallpapersLoadedOnce: false
    property string colorMode: "dark"                 // "dark" | "light"
    property string schemeType: "scheme-content"
    property real contrast: 0.2                       // -1 .. 1
    property string colorPreference: "lightness"      // matugen --prefer: "lightness" | "darkness"

    property string _listing: ""                      // last file list, so reopening doesn't rebuild the carousel
    property double _lastNav: 0
    property bool snapNav: false                      // true for a moment when we jump (not slide) to the current wallpaper

    // ---- paths ----
    readonly property string _scripts: Qt.resolvedUrl("../scripts/wallfetch.py").toString().replace(/^file:\/\//, "")
    readonly property string _stateFile: Paths.state + "/wallpapers.json"
    readonly property string _dir: root.wallpaperDir.replace("$HOME", Quickshell.env("HOME"))
    readonly property string _cache: Paths.cache
    readonly property string _cacheDir: root._cache + "/wallpapers"

    // the monitor the panel is on: posts must be at least this big and in its aspect ratio
    readonly property int monW: panelWindow.screen && panelWindow.screen.width > 0 ? panelWindow.screen.width : 1920
    readonly property int monH: panelWindow.screen && panelWindow.screen.height > 0 ? panelWindow.screen.height : 1080

    function sourceName(s) {
        return s === "yandere" ? "yande.re" : s === "wallhaven" ? "Wallhaven" : s === "pixiv" ? "Pixiv" : "Konachan";
    }

    // small fire-and-forget calls into the state file (the script locks it, so they can't trample each other)
    function stateRun(args) {
        Quickshell.execDetached(["python3", "-I", root._scripts, "state", "--file", root._stateFile].concat(args));
    }

    // ---- library: favourites, sort, delete with undo, style ----
    property var favorites: []            // file names
    property string localSort: "name"     // name | newest | starred
    property string armedPath: ""         // a card waiting for the second Delete press
    property string pendingFocusPath: ""  // the file the carousel should land on after the next listing
    property bool _sortSwap: false
    property bool styleOpen: false
    readonly property var schemes: [
        { "id": "scheme-content", "label": "Content" }, { "id": "scheme-expressive", "label": "Expressive" },
        { "id": "scheme-fidelity", "label": "Fidelity" }, { "id": "scheme-fruit-salad", "label": "Fruit salad" },
        { "id": "scheme-monochrome", "label": "Monochrome" }, { "id": "scheme-neutral", "label": "Neutral" },
        { "id": "scheme-rainbow", "label": "Rainbow" }, { "id": "scheme-tonal-spot", "label": "Tonal spot" },
        { "id": "scheme-vibrant", "label": "Vibrant" }, { "id": "scheme-smart", "label": "Smart" }
    ]

    readonly property string _find: "find " + root.wallpaperDir + " -maxdepth 1 -type f \\( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \\)"
    readonly property string listCmd: root.localSort === "newest" ? root._find + " -printf '%T@ %p\\n' | sort -rn | cut -d' ' -f2-" : root._find + " | sort"

    function baseName(p) {
        return p.split("/").pop();
    }
    function isFavorite(path) {
        return path !== "" && root.favorites.indexOf(root.baseName(path)) >= 0;
    }
    function toggleFavorite(path) {
        if (path === "")
            return;
        const n = root.baseName(path);
        root.favorites = root.isFavorite(path) ? root.favorites.filter(x => x !== n) : root.favorites.concat([n]);
        root.stateRun(["--set", "favorites", "--json", JSON.stringify(root.favorites)]);
    }

    // the carousel dips out, the folder is listed again in the new order, and it comes back in
    function setLocalSort(mode) {
        if (mode === root.localSort)
            return;
        root.localSort = mode;
        root.savePrefs();
        root.pendingFocusPath = root.selectedPath;
        root._listing = "";
        root._sortSwap = true;
        dipOut.restart();
    }
    SequentialAnimation {
        id: dipOut
        NumberAnimation { target: root; property: "modeT"; to: 0; duration: Motion.short4; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasizedAccelerate }
        ScriptAction { script: root.refreshWallpapers() }
    }
    NumberAnimation {
        id: dipIn
        target: root
        property: "modeT"
        to: 1
        duration: Motion.expressiveDefaultSpatialDuration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.expressiveDefaultSpatial
    }

    // Delete: the first press arms the card, the second (within 3 s) moves the file to a holding folder
    readonly property string _trashDir: root._cache + "/wallpaper-trash"
    property string _trashedFrom: ""
    property string _trashedTo: ""
    function deleteSelected() {
        if (root.online) {
            root.dismissOnline(root.currentIndex);
            return;
        }
        if (root.selectedIsTrial) {
            root.removeTrial();
            return;
        }
        const p = root.selectedPath;
        if (p === "")
            return;
        if (root.samePath(p, root.currentWallpaper)) {
            if (root.toast)
                root.toast.showToast("That's the current wallpaper");
            return;
        }
        if (root.armedPath !== p) {
            root.armedPath = p;
            armTimer.restart();
            return;
        }
        armTimer.stop();
        root.armedPath = "";
        root._trash(p, false);
    }
    // `trial`: a removed trial, whose undo puts it back on the screen too
    function _trash(p, trial) {
        trashProc.src = p;
        trashProc.trial = trial;
        trashProc.command = ["sh", "-c", 'mkdir -p "$2" && dest="$2/$(date +%s)-$(basename "$1")" && mv -- "$1" "$dest" && touch -- "$dest" && echo "$dest"', "sh", p, root._trashDir];
        trashProc.running = false;
        trashProc.running = true;
    }
    Timer {
        id: armTimer
        interval: Motion.extraLong4 * 3
        onTriggered: root.armedPath = ""
    }
    Process {
        id: trashProc
        property string src: ""
        property bool trial: false
        stdout: StdioCollector {
            onStreamFinished: {
                const dest = text.trim();
                if (dest === "") {
                    if (root.toast)
                        root.toast.showToast(trashProc.trial ? "Couldn't remove it" : "Couldn't delete it");
                    return;
                }
                const from = trashProc.src;
                const trial = trashProc.trial;
                const i = root.indexOfPath(from);
                if (i >= 0)
                    wallpaperModel.remove(i);
                root._listing = root._listing.split("\n").filter(l => l !== from).join("\n");
                if (root.toast)
                    root.toast.showToast((trial ? "Removed " : "Deleted ") + root.baseName(from), "Undo", () => root.undoDelete(from, dest, trial), 8000);
            }
        }
    }
    function undoDelete(from, dest, trial) {
        undoProc.command = ["sh", "-c", 'mv -n -- "$1" "$2"', "sh", dest, from];
        undoProc.src = from;
        undoProc.trial = trial === true;
        undoProc.running = false;
        undoProc.running = true;
    }
    Process {
        id: undoProc
        property string src: ""
        property bool trial: false
        onExited: {
            // a trial comes back as the wallpaper (and so as the first card again)
            if (undoProc.trial) {
                root.applyWallpaper(undoProc.src, 0);
                return;
            }
            root.pendingFocusPath = undoProc.src;
            root._listing = "";
            root.refreshWallpapers();
        }
    }
    // holding-folder files stay for two weeks
    Process {
        id: trashCleanProc
        command: ["sh", "-c", 'find "$1" -type f -mtime +14 -delete 2>/dev/null', "sh", root._trashDir]
    }

    // colour scheme and contrast re-run matugen on the current wallpaper a moment after the last change
    function setScheme(id) {
        if (id === root.schemeType)
            return;
        root.schemeType = id;
        root.savePrefs();
        styleApplyTimer.restart();
    }
    function setContrast(v) {
        v = Math.round(v * 10) / 10;
        if (v === root.contrast)
            return;
        root.contrast = v;
        root.savePrefs();
        styleApplyTimer.restart();
    }
    Timer {
        id: styleApplyTimer
        interval: Motion.medium2
        onTriggered: root.applyColorMode()
    }

    // ---- rotation: a new wallpaper every so often ----
    property var lockScreen: null
    property var rotation: ({ "every": 0, "source": "local", "last": 0 })   // every in ms; source local | starred | online
    property bool rotBusy: false
    readonly property var rotationSteps: [
        { "label": "Off", "ms": 0 }, { "label": "30 min", "ms": 1800000 }, { "label": "1 h", "ms": 3600000 },
        { "label": "3 h", "ms": 10800000 }, { "label": "Daily", "ms": 86400000 }
    ]
    readonly property var rotationSources: [
        { "label": "Shuffle", "id": "local" }, { "label": "Starred", "id": "starred" }, { "label": "Online", "id": "online" }
    ]

    function setRotation(patch) {
        const r = Object.assign({}, root.rotation, patch);
        // turning it on starts the clock now instead of rotating at once
        if (patch.every !== undefined && root.rotation.every === 0 && patch.every > 0)
            r.last = Date.now();
        root.rotation = r;
        root.savePrefs();
    }
    function _rotated() {
        root.rotation = Object.assign({}, root.rotation, { "last": Date.now() });
        root.savePrefs();
    }
    // checks the clock rather than counting down, so it survives restarts and a login after a long time away
    Timer {
        interval: Motion.extraLong4 * 60
        repeat: true
        running: root.rotation.every > 0 && root._stateLoaded
        triggeredOnStart: true
        onTriggered: root.rotationTick()
    }
    function rotationTick() {
        if (root.rotation.every <= 0 || root.rotBusy || root.fetchInProgress)
            return;
        if (root.isOpen || (root.lockScreen && root.lockScreen.locked))
            return;
        if (Date.now() - root.rotation.last < root.rotation.every)
            return;
        root.rotateNow();
    }

    // the next wallpaper from the configured source (`source` overrides it, `mark` false leaves the clock alone)
    function rotateNow(source, mark) {
        if (root.rotBusy || root.fetchInProgress)
            return;
        const src = source || root.rotation.source;
        root.rotBusy = true;
        rotProc.mark = mark !== false;
        rotProc.mode = src;
        if (src === "online") {
            rotProc.posts = [];
            rotProc.command = root.searchArgs(0);
        } else {
            rotProc.command = ["sh", "-c", root.listCmd];
        }
        rotProc.running = false;
        rotProc.running = true;
    }
    Process {
        id: rotProc
        property string mode: "local"
        property bool mark: true
        property var posts: []
        stdout: StdioCollector {
            onStreamFinished: {
                root.rotBusy = false;
                if (rotProc.mode === "online") {
                    const posts = [];
                    for (const line of text.split("\n")) {
                        try {
                            const o = JSON.parse(line);
                            if (o.id)
                                posts.push(o);
                        } catch (e) {}
                    }
                    if (posts.length === 0) {
                        if (root.toast)
                            root.toast.showToast("Nothing found to rotate to");
                        return;
                    }
                    const o = posts[Math.floor(Math.random() * posts.length)];
                    root._startDownload("rot", o.full, { "source": o.source, "id": o.id, "page": o.page, "tags": o.tags || [], "w": o.w, "h": o.h });
                    return;
                }
                let files = text.trim().split("\n").filter(f => f !== "");
                if (rotProc.mode === "starred")
                    files = files.filter(f => root.isFavorite(f));
                files = files.filter(f => !root.samePath(f, root.currentWallpaper));
                if (files.length === 0) {
                    if (root.toast)
                        root.toast.showToast(rotProc.mode === "starred" ? "No starred wallpapers to rotate to" : "No other wallpapers to rotate to");
                    return;
                }
                if (rotProc.mark)
                    root._rotated();
                root.applyWallpaper(files[Math.floor(Math.random() * files.length)], 0);
            }
        }
    }

    // ---- saved state: prefs, history, dismissed posts ----
    property var history: []              // wallpapers applied, oldest first, the last one is the current
    property bool _stateLoaded: false

    function savePrefs() {
        root.stateRun(["--set", "prefs", "--json", JSON.stringify({
            "source": root.onlineSource, "sort": root.onlineSort, "query": root.onlineQuery,
            "blocked": root.blocked, "queries": root.savedQueries, "recent": root.recentQueries, "colorMatch": root.colorMatch,
            "localSort": root.localSort, "scheme": root.schemeType, "contrast": root.contrast,
            "rotation": root.rotation
        })]);
    }

    function _loadState(t) {
        let d;
        try { d = JSON.parse(t); } catch (e) { d = {}; }
        const p = d.prefs || {};
        if (p.source === "konachan" || p.source === "yandere" || p.source === "wallhaven" || p.source === "pixiv")
            root.onlineSource = p.source;
        if (p.sort === "score" || p.sort === "random" || p.sort === "new")
            root.onlineSort = p.sort;
        if (typeof p.query === "string")
            root.onlineQuery = p.query;
        if (Array.isArray(p.blocked))
            root.blocked = p.blocked;
        if (Array.isArray(p.queries))
            root.savedQueries = p.queries;
        if (Array.isArray(p.recent))
            root.recentQueries = p.recent;
        root.colorMatch = p.colorMatch === true;
        if (p.localSort === "name" || p.localSort === "newest" || p.localSort === "starred")
            root.localSort = p.localSort;
        if (root.schemes.some(x => x.id === p.scheme))
            root.schemeType = p.scheme;
        if (typeof p.contrast === "number" && p.contrast >= -1 && p.contrast <= 1)
            root.contrast = p.contrast;
        if (p.rotation && typeof p.rotation.every === "number")
            root.rotation = { "every": p.rotation.every, "last": p.rotation.last || 0,
                "source": ["local", "starred", "online"].indexOf(p.rotation.source) >= 0 ? p.rotation.source : "local" };
        if (Array.isArray(d.favorites))
            root.favorites = d.favorites;
        if (d.files && typeof d.files === "object")
            root.fileMeta = d.files;
        if (Array.isArray(d.history))
            root.history = d.history;
        root._stateLoaded = true;
        root._seedHistory();
    }

    // the first wallpaper we know of starts the history, so there is something to go back to
    function _seedHistory() {
        if (root._stateLoaded && root.history.length === 0 && root.currentWallpaper !== "")
            root._pushHistory(root.currentWallpaper);
    }

    function _pushHistory(path) {
        const h = root.history.slice();
        if (h.length === 0 || h[h.length - 1] !== path)
            h.push(path);
        root.history = h.slice(-20);
        root.stateRun(["--push", "history", "--json", JSON.stringify(path), "--cap", "20"]);
    }

    Process {
        id: stateProc
        command: ["python3", "-I", root._scripts, "state", "--file", root._stateFile]
        stdout: StdioCollector { onStreamFinished: root._loadState(text) }
    }
    Component.onCompleted: {
        stateProc.running = true;
        trashCleanProc.running = true;
    }

    // back to the wallpaper before this one (the newest earlier entry whose file still exists)
    // `removing`: the trial being removed, moved out once the wallpaper before it is back
    function previousWallpaper(removing) {
        if (root.history.length < 2 || prevProc.running)
            return;
        prevProc.removing = removing || "";
        prevProc.command = ["sh", "-c", 'for p in "$@"; do [ -f "$p" ] && { echo "$p"; break; }; done', "sh"].concat(root.history.slice(0, -1).reverse());
        prevProc.running = false;
        prevProc.running = true;
    }
    Process {
        id: prevProc
        property string removing: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim();
                const removing = prevProc.removing;
                prevProc.removing = "";
                if (p === "") {
                    if (removing !== "" && root.toast)
                        root.toast.showToast("No earlier wallpaper to go back to");
                    return;
                }
                const i = root.history.lastIndexOf(p);
                root.history = root.history.slice(0, i + 1);
                root.stateRun(["--set", "history", "--json", JSON.stringify(root.history)]);
                root.applyWallpaper(p, 0, true);
                if (removing !== "")
                    root._trash(removing, true);
            }
        }
    }

    // ---- online mode: a browsable list of posts from a source ----
    property bool online: false
    property real modeT: 1                // dips to 0 and back while the carousel swaps between local and online
    property bool _modeTarget: false
    property string onlineSource: "konachan"   // konachan | yandere | wallhaven | pixiv
    property string onlineSort: "score"        // score | random | new
    property string onlineQuery: ""
    property var blocked: []
    property var savedQueries: ["scenic", "sky", "night", "clouds"]
    property bool colorMatch: false            // Wallhaven only: look for pictures close to the shell's colour
    property bool onlineLoading: false
    property string onlineError: ""
    property int onlinePage: 0
    property int onlineLast: 1
    property string onlineSeed: ""
    property var _onlineSeen: ({})
    property int _onlineGen: 0
    property bool _onlineRestart: false

    function setOnline(v) {
        if (v === root.online && !modeAnim.running)
            return;
        root._modeTarget = v;
        modeAnim.restart();
    }
    SequentialAnimation {
        id: modeAnim
        NumberAnimation {
            target: root
            property: "modeT"
            to: 0
            duration: Motion.short4
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.emphasizedAccelerate
        }
        ScriptAction { script: root._applyMode() }
        NumberAnimation {
            target: root
            property: "modeT"
            to: 1
            duration: Motion.expressiveDefaultSpatialDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Motion.expressiveDefaultSpatial
        }
    }
    // swapped while the carousel is faded out
    function _applyMode() {
        root.online = root._modeTarget;
        root.snapNav = true;
        snapTimer.restart();
        if (root.online) {
            coverflow.currentIndex = 0;
            carouselSpring.jump(0);
            if (onlineModel.count === 0 && !root.onlineLoading)
                root.onlineSearch(true);
        } else {
            Qt.callLater(() => root.focusCurrent(true));
        }
    }

    // the search for the current online settings; page 0 asks for a random one (used by rotation)
    function searchArgs(page) {
        const cmd = ["python3", "-I", root._scripts, "search", "--source", root.onlineSource,
            "--min", root.monW + "x" + root.monH, "--ratio", root.monW + ":" + root.monH,
            "--sort", root.onlineSort, "--page", String(page), "--state", root._stateFile, "--have", root._dir,
            "--query", root.onlineQuery, "--block", root.blocked.join(" "), "--cache", root._cache];
        if (root.onlineSource === "wallhaven" && root.colorMatch)
            cmd.push("--colors", "near:" + String(Colors.primary).slice(-6));
        if (root.onlineSort === "random" && root.onlineSeed !== "" && page > 0)
            cmd.push("--seed", root.onlineSeed);
        return cmd;
    }

    function onlineSearch(reset) {
        if (reset) {
            root._onlineGen++;
            onlineModel.clear();
            carouselSpring.jump(0);   // new results start at the front, no slide back from the old place
            root._onlineSeen = ({});
            root.onlinePage = 0;
            root.onlineLast = 1;
            root.onlineSeed = "";
            root.onlineError = "";
            if (onlineProc.running) {
                // let the running one finish (its output is ignored), then start over
                root._onlineRestart = true;
                root.onlineLoading = true;
                return;
            }
        } else if (root.onlineLoading || root.onlinePage >= root.onlineLast) {
            return;
        }
        root.onlineLoading = true;
        const cmd = root.searchArgs(reset ? 1 : root.onlinePage + 1);
        const page = reset ? 1 : root.onlinePage + 1;
        onlineProc.gen = root._onlineGen;
        onlineProc.page = page;
        onlineProc.err = "";
        onlineProc.command = cmd;
        onlineProc.running = true;
    }

    Process {
        id: onlineProc
        property int gen: 0
        property int page: 1
        property string err: ""
        stdout: SplitParser {
            onRead: line => {
                if (onlineProc.gen !== root._onlineGen)
                    return;
                let o;
                try { o = JSON.parse(line); } catch (e) { return; }
                if (o.error) {
                    onlineProc.err = o.error;
                } else if (o.meta) {
                    root.onlinePage = o.meta.page;
                    root.onlineLast = o.meta.last_page;
                    if (o.meta.seed)
                        root.onlineSeed = o.meta.seed;
                } else if (o.id) {
                    const k = o.source + "-" + o.id;
                    if (root._onlineSeen[k])
                        return;
                    root._onlineSeen[k] = true;
                    onlineModel.append(root.entry({ "isOnline": true, "thumb": o.thumb, "hires": o.hires, "full": o.full,
                        "postId": String(o.id), "source": o.source, "page": o.page, "tagsJson": JSON.stringify(o.tags || []),
                        "w": o.w, "h": o.h }));
                }
            }
        }
        onExited: {
            const stale = onlineProc.gen !== root._onlineGen;
            root.onlineLoading = false;
            if (root._onlineRestart) {
                root._onlineRestart = false;
                root.onlineSearch(true);
                return;
            }
            if (stale)
                return;
            if (onlineProc.err !== "") {
                if (onlineModel.count === 0)
                    root.onlineError = onlineProc.err === "no matches" ? "Nothing matched" : onlineProc.err;
                else if (root.onlineSource === "pixiv" && root.onlinePage < root.onlineLast)
                    root.onlineSearch(false);   // few pictures on a ranking page are landscape: try the next one
                else
                    root.onlineLast = root.onlinePage;   // ran off the end of the results
            }
            // a page that was entirely filtered out still leaves more behind it
            if (onlineProc.err === "" && onlineModel.count - 4 < coverflow.currentIndex)
                root.onlineSearch(false);
        }
    }

    // keep loading as the end of the list gets close
    function maybeLoadMore() {
        if (root.online && onlineModel.count > 0 && root.currentIndex >= onlineModel.count - 4)
            root.onlineSearch(false);
    }

    // ---- tag suggestions under the search field ----
    property var recentQueries: []
    property var suggestions: []          // {text, count, kind, local}
    property var dropSug: []              // the last non-empty list, so the dropdown keeps its rows while it fades
    property int suggestIndex: -1
    property var _tagCache: ({})
    property var _localSug: []
    property var _remoteSug: []
    property int _tagGen: 0
    property string _tagPrefix: ""
    property real sugX: 0
    property real sugY: 0

    function _lastWord(t) {
        if (t.endsWith(" "))
            return "";
        return t.split(" ").pop();
    }
    function clearSuggest() {
        suggestTimer.stop();
        root._tagGen++;
        root._localSug = [];
        root._remoteSug = [];
        root.suggestIndex = -1;
        root._rebuildSuggest();
    }
    function suggestFor(text) {
        const w = root._lastWord(text).replace(/^-/, "").toLowerCase();
        root._tagPrefix = w;
        root._tagGen++;
        if (w.length < 2) {
            root._localSug = [];
            root._remoteSug = [];
            root.suggestIndex = -1;
            root._rebuildSuggest();
            return;
        }
        const t = text.trim().toLowerCase();
        const seen = {};
        root._localSug = root.recentQueries.concat(root.savedQueries).filter(q => {
            const l = q.toLowerCase();
            if (seen[l] || l === t || l.indexOf(w) < 0)
                return false;
            return (seen[l] = true);
        }).slice(0, 3).map(q => ({ "text": q, "count": 0, "kind": root.savedQueries.indexOf(q) >= 0 ? "saved" : "recent", "local": true }));
        const cached = root._tagCache[root.onlineSource + ":" + w];
        if (cached) {
            root._remoteSug = cached;
            suggestTimer.stop();
        } else {
            root._remoteSug = [];
            if (root.onlineSource === "konachan" || root.onlineSource === "yandere")
                suggestTimer.restart();
        }
        root.suggestIndex = -1;
        root._rebuildSuggest();
    }
    function _rebuildSuggest() {
        const names = {};
        const list = root._localSug.concat(root._remoteSug.filter(x => !names[x.text] && (names[x.text] = true)));
        root.suggestions = list;
        if (list.length > 0) {
            root.dropSug = list;
            // below the pill, not the field, so the list doesn't cover the pill
            root.sugX = searchField.mapToItem(stage, 0, 0).x;
            root.sugY = toolPill.mapToItem(stage, 0, toolPill.height + 6).y;
        }
    }
    function pickSuggestion(i) {
        const s = root.suggestions[i];
        if (!s)
            return;
        if (s.local) {
            root.clearSuggest();
            root.setQuery(s.text);
            return;
        }
        const words = searchField.text.split(" ");
        const neg = words[words.length - 1].startsWith("-");
        words[words.length - 1] = (neg ? "-" : "") + s.text;
        searchField.text = words.join(" ") + " ";
        searchField.input.cursorPosition = searchField.text.length;
        root.clearSuggest();
    }
    function compactCount(n) {
        return n >= 10000 ? Math.round(n / 1000) + "k" : n >= 1000 ? (n / 1000).toFixed(1) + "k" : String(n);
    }
    Timer {
        id: suggestTimer
        interval: Motion.medium2
        onTriggered: {
            tagProc.gen = root._tagGen;
            tagProc.prefix = root._tagPrefix;
            tagProc.source = root.onlineSource;
            tagProc.acc = [];
            tagProc.command = ["python3", root._scripts, "tags", "--source", root.onlineSource, "--prefix", root._tagPrefix, "--limit", "8"];
            tagProc.running = false;
            tagProc.running = true;
        }
    }
    Process {
        id: tagProc
        property int gen: 0
        property string prefix: ""
        property string source: ""
        property var acc: []
        stdout: SplitParser {
            onRead: line => {
                try {
                    const o = JSON.parse(line);
                    if (o.tag)
                        tagProc.acc = tagProc.acc.concat([{ "text": o.tag, "count": o.count, "kind": o.kind, "local": false }]);
                } catch (e) {}
            }
        }
        onExited: {
            if (tagProc.acc.length > 0)
                root._tagCache[tagProc.source + ":" + tagProc.prefix] = tagProc.acc;
            if (tagProc.gen !== root._tagGen)
                return;
            root._remoteSug = tagProc.acc;
            root._rebuildSuggest();
        }
    }

    function setQuery(q) {
        root.onlineQuery = q.trim();
        if (root.onlineQuery !== "")
            root.recentQueries = [root.onlineQuery].concat(root.recentQueries.filter(x => x !== root.onlineQuery)).slice(0, 10);
        searchField.text = root.onlineQuery;
        root.savePrefs();
        root.onlineSearch(true);
        coverflow.forceActiveFocus();
    }
    function setSource(s) {
        if (s === root.onlineSource)
            return;
        root.onlineSource = s;
        root.clearSuggest();
        root.savePrefs();
        root.onlineSearch(true);
    }
    function setSort(s) {
        if (s === root.onlineSort)
            return;
        root.onlineSort = s;
        root.savePrefs();
        root.onlineSearch(true);
    }
    function toggleColorMatch() {
        root.colorMatch = !root.colorMatch;
        root.savePrefs();
        root.onlineSearch(true);
    }
    function saveQuery(q) {
        q = q.trim();
        if (q === "" || root.savedQueries.indexOf(q) >= 0)
            return;
        root.savedQueries = root.savedQueries.concat([q]);
        root.savePrefs();
    }
    function removeQuery(q) {
        root.savedQueries = root.savedQueries.filter(x => x !== q);
        root.savePrefs();
    }
    function blockTag(t) {
        if (root.blocked.indexOf(t) >= 0)
            return;
        root.blocked = root.blocked.concat([t]);
        root.savePrefs();
        root.onlineSearch(true);
    }
    function unblockTag(t) {
        root.blocked = root.blocked.filter(x => x !== t);
        root.savePrefs();
        root.onlineSearch(true);
    }

    // hide a post for good: it stays out of every later search
    function dismissOnline(i) {
        if (!root.online || i < 0 || i >= onlineModel.count)
            return;
        const e = onlineModel.get(i);
        root.stateRun(["--push", "dismissed", "--json", JSON.stringify(e.source + "-" + e.postId), "--cap", "5000"]);
        onlineModel.remove(i);
        root.maybeLoadMore();
    }

    // ---- downloading: into the cache, applied at once, kept in the library on request ----
    property real downloadProgress: 0
    property string downloadError: ""
    property bool fetchInProgress: false  // true only during the actual download
    property string dlKey: ""             // the card that shows the progress / error

    function _startDownload(key, url, meta) {
        if (root.fetchInProgress)
            return;
        root.fetchInProgress = true;
        root.downloadProgress = 0;
        root.downloadError = "";
        root.dlKey = key;
        fetchProc.label = root.sourceName(meta.source) + " #" + meta.id;
        fetchProc.meta = meta;
        fetchProc.fromRotation = key === "rot";
        const cmd = ["python3", "-I", root._scripts, "download", "--url", url, "--out", root._cacheDir,
            "--name", meta.source + "-" + meta.id + (meta.source === "pixiv" ? "_p0" : ""),
            "--meta", JSON.stringify(meta), "--state", root._stateFile, "--prune", "10", "--protect", root.currentWallpaper];
        if (meta.source === "pixiv")
            cmd.push("--referer", "https://www.pixiv.net/");
        fetchProc.command = cmd;
        fetchProc.running = false;
        fetchProc.running = true;
    }

    function downloadOnline(i) {
        if (i < 0 || i >= onlineModel.count)
            return;
        const e = onlineModel.get(i);
        root._startDownload(e.source + "-" + e.postId, e.full,
            { "source": e.source, "id": e.postId, "page": e.page, "tags": JSON.parse(e.tagsJson || "[]"), "w": e.w, "h": e.h });
    }

    Process {
        id: fetchProc
        property string label: ""
        property bool fromRotation: false
        property var meta: ({})
        property string savedPath: ""
        stdout: SplitParser {
            onRead: line => {
                let o;
                try { o = JSON.parse(line); } catch (e) { return; }
                if (o.progress !== undefined)
                    root.downloadProgress = o.progress;
                else if (o.done)
                    fetchProc.savedPath = o.done;
                else if (o.error)
                    root.downloadError = o.error;
            }
        }
        onStarted: fetchProc.savedPath = ""
        onExited: {
            root.fetchInProgress = false;
            if (fetchProc.savedPath === "") {
                if (root.downloadError === "")
                    root.downloadError = "Download failed";
                if (!root.isOpen)
                    notifyProc.run("Wallpaper download failed", root.downloadError);
                return;
            }
            if (fetchProc.fromRotation)
                root._rotated();
            root.downloadError = "";
            root.dlKey = "";
            const fm = Object.assign({}, root.fileMeta);
            fm[root.baseName(fetchProc.savedPath)] = fetchProc.meta;
            root.fileMeta = fm;
            root.applyWallpaper(fetchProc.savedPath, 0);
            if (root.toast)
                root.toast.showToast("Trying " + fetchProc.label, "Keep", () => root.keepCurrent(), 10000);
        }
    }

    // a downloaded wallpaper lives in the cache until it is kept
    readonly property bool currentIsTrial: root.currentWallpaper !== "" && root.currentWallpaper.indexOf(root._cacheDir + "/") === 0
    property var toast: null
    // what each download came from (source, id, page), by file name; the trial card shows its credit from it
    property var fileMeta: ({})
    // the trial the picker last opened on: a fresh one pulls the picker back to the Local tab once
    property string _trialSeen: ""
    readonly property bool selectedIsTrial: (!root.online && root.curEntry) ? root.curEntry.isTrial === true : false

    // Remove: back to the wallpaper before the trial, then the trial file goes to the holding folder (undo-able)
    function removeTrial() {
        if (!root.currentIsTrial || root.history.length < 2)
            return;
        root.previousWallpaper(root.currentWallpaper);
    }

    function keepCurrent() {
        if (!root.currentIsTrial || keepProc.running)
            return;
        keepProc.src = root.currentWallpaper;
        keepProc.command = ["python3", "-I", root._scripts, "keep", "--src", keepProc.src, "--dir", root._dir];
        keepProc.running = true;
    }
    Process {
        id: keepProc
        property string src: ""
        stdout: SplitParser {
            onRead: line => {
                let o;
                try { o = JSON.parse(line); } catch (e) { return; }
                if (o.done) {
                    const from = keepProc.src;
                    root.currentWallpaper = o.done;
                    root.saveCurrent(o.done);
                    root.history = root.history.map(p => p === from ? o.done : p);
                    root.stateRun(["--set", "history", "--json", JSON.stringify(root.history)]);
                    root.refreshWallpapers();
                    if (root.toast)
                        root.toast.showToast("Saved to Wallpapers");
                } else if (o.error && root.toast) {
                    root.toast.showToast("Couldn't keep it: " + o.error);
                }
            }
        }
    }

    Process {
        id: notifyProc
        function run(title, body) {
            notifyProc.command = ["notify-send", "-a", "Wallpaper", title, body];
            notifyProc.running = false;
            notifyProc.running = true;
        }
    }

    // ---- palette dots: what the selected picture would make of the shell ----
    readonly property var palRoles: ["primary", "secondary", "tertiary", "primary_container", "surface_container_high"]
    property var palettes: ({})
    function palKey(src) {
        return src + "|" + root.colorMode + "|" + root.schemeType + "|" + root.colorPreference + "|" + root.contrast;
    }
    readonly property string curPalSrc: root.isSelectedOnline ? root.curEntry.thumb : root.selectedPath
    readonly property string curPalKey: root.curPalSrc !== "" ? root.palKey(root.curPalSrc) : ""
    onCurPalKeyChanged: if (root.isOpen) palTimer.restart()
    Timer {
        id: palTimer
        interval: Motion.medium2
        onTriggered: root.requestPalette()
    }
    function requestPalette() {
        const src = root.curPalSrc;
        if (src === "" || root.palettes[root.palKey(src)] !== undefined)
            return;
        paletteProc.key = root.palKey(src);
        paletteProc.command = ["python3", "-I", root._scripts, "palette", src.indexOf("http") === 0 ? "--url" : "--image", src,
            "--mode", root.colorMode, "--scheme", root.schemeType, "--prefer", root.colorPreference,
            "--contrast", String(root.contrast), "--cache", root._cache];
        paletteProc.running = false;
        paletteProc.running = true;
    }
    Process {
        id: paletteProc
        property string key: ""
        stdout: SplitParser {
            onRead: line => {
                let o;
                try { o = JSON.parse(line); } catch (e) { return; }
                if (o.palette) {
                    const p = Object.assign({}, root.palettes);
                    p[paletteProc.key] = o.palette;
                    root.palettes = p;
                }
            }
        }
    }

    // every local wallpaper's palette for the current settings, worked out in the background after the
    // thumbs (and again after a style change). Cached on disk per picture and settings, so after the first
    // time they all arrive at once and the dots never wait.
    readonly property string palSettings: root.colorMode + "|" + root.schemeType + "|" + root.colorPreference + "|" + root.contrast
    onPalSettingsChanged: if (root.isOpen) palBatchTimer.restart()
    Timer {
        id: palBatchTimer
        interval: Motion.long2
        onTriggered: root.requestPalettes()
    }
    function requestPalettes() {
        palettesProc.settings = root.palSettings;
        palettesProc.command = ["python3", "-I", root._scripts, "palettes", "--dir", root._dir,
            "--mode", root.colorMode, "--scheme", root.schemeType, "--prefer", root.colorPreference,
            "--contrast", String(root.contrast), "--cache", root._cache];
        palettesProc.running = false;
        palettesProc.running = true;
    }
    // lines come in bursts (every cached one at once): gather them and publish once per tick
    property var _palPending: ({})
    Process {
        id: palettesProc
        property string settings: ""
        stdout: SplitParser {
            onRead: line => {
                let o;
                try { o = JSON.parse(line); } catch (e) { return; }
                if (o.path && o.palette) {
                    root._palPending[o.path + "|" + palettesProc.settings] = o.palette;
                    palFlush.start();
                }
            }
        }
    }
    Timer {
        id: palFlush
        interval: 100
        onTriggered: {
            root.palettes = Object.assign({}, root.palettes, root._palPending);
            root._palPending = {};
        }
    }

    Timer {
        id: snapTimer
        interval: Motion.short3
        onTriggered: root.snapNav = false
    }


    // the list the carousel shows, and the card in the middle of it
    readonly property var activeModel: root.online ? onlineModel : wallpaperModel
    readonly property var curEntry: (root.activeModel.count > 0 && root.currentIndex >= 0 && root.currentIndex < root.activeModel.count) ? root.activeModel.get(root.currentIndex) : null
    readonly property string selectedPath: (!root.online && root.curEntry) ? root.curEntry.path : ""
    readonly property string selectedName: root.selectedPath.split("/").pop().replace(/\.[^.]+$/, "")
    readonly property bool isSelectedOnline: (root.online && root.curEntry) ? root.curEntry.isOnline === true : false
    readonly property var curTags: root.isSelectedOnline && root.curEntry.source !== "pixiv" ? JSON.parse(root.curEntry.tagsJson || "[]").filter(t => root.blocked.indexOf(t) < 0).slice(0, 8) : []
    readonly property real stageT: stage.openT
    readonly property real carouselPos: carouselSpring.value

    // every list entry has the same fields, so one card component can draw them all
    function entry(o) {
        return Object.assign({ "path": "", "isOnline": false, "isTrial": false, "thumb": "", "hires": "", "full": "",
            "postId": "", "source": "", "page": "", "tagsJson": "[]", "w": 0, "h": 0 }, o);
    }

    // a local file; the trial also carries where it was downloaded from, for its credit chip
    function trialEntry(path, isTrial) {
        if (!isTrial)
            return root.entry({ "path": path });
        const m = root.fileMeta[root.baseName(path)] || {};
        const stem = root.baseName(path).replace(/\.[^.]+$/, "");
        const dash = stem.indexOf("-");
        return root.entry({ "path": path, "isTrial": true, "source": m.source || stem.slice(0, Math.max(0, dash)),
            "postId": String(m.id || stem.slice(dash + 1).replace(/_p0$/, "")), "page": m.page || "" });
    }

    function toggleColorMode() {
        root.setColorMode(root.colorMode === "dark" ? "light" : "dark");
    }

    function setColorMode(mode) {
        if (mode !== "dark" && mode !== "light")
            return;
        root.colorMode = mode;
        root.saveColorMode(mode);
        root.applyColorMode();
    }

    function applyColorMode() {
        const wp = root.currentWallpaper !== "" ? root.currentWallpaper : root.selectedPath;
        if (!wp)
            return;
        var safePath = wp.replace(/'/g, "'\\''");
        var matugenCmd = "(matugen image '" + safePath + "' -m " + root.colorMode + " --type " + root.schemeType + " --contrast " + root.contrast + " --prefer " + root.colorPreference + "; ~/.config/matugen/post-hook-scripts/cursor_matugen.sh) >/dev/null 2>&1 &";
        applyProc.command = ["sh", "-c", matugenCmd];
        applyProc.running = false;
        applyProc.running = true;
    }

    function toggleColorPreference() {
        root.setColorPreference(root.colorPreference === "darkness" ? "lightness" : "darkness");
    }

    function setColorPreference(pref) {
        if (pref !== "darkness" && pref !== "lightness")
            return;
        root.colorPreference = pref;
        root.saveColorPreference(pref);
        root.applyColorMode();
    }



    // awww may report just the file name or the full path, so accept either
    function samePath(p, cur) {
        if (cur === "")
            return false;
        if (p === cur)
            return true;
        return cur.indexOf("/") === -1 && p.split("/").pop() === cur;
    }

    function indexOfPath(path) {
        for (let i = 0; i < wallpaperModel.count; i++) {
            if (root.samePath(wallpaperModel.get(i).path, path))
                return i;
        }
        return -1;
    }

    // jump the carousel to an index without the slide animation (used when opening)
    function focusIndex(i, instant) {
        if (i < 0 || i >= root.activeModel.count)
            return;
        if (instant) {
            root.snapNav = true;
            snapTimer.restart();
        }
        coverflow.currentIndex = i;
        if (instant)
            carouselSpring.jump(i);
        else
            carouselSpring.target = i;
        coverflow.syncContent();
    }

    // online there is no active file in the list: just re-snap to the selected post
    function focusCurrent(instant) {
        root.focusIndex(root.online ? coverflow.currentIndex : root.indexOfPath(root.currentWallpaper), instant);
    }

    // remember the active wallpaper across restarts: $XDG_STATE_HOME/quickshell/current-wallpaper
    function saveCurrent(path) {
        saveCurrentProc.payload = path;
        saveCurrentProc.running = false;
        saveCurrentProc.running = true;
    }

    function step(delta, throttled) {
        if (coverflow.count === 0)
            return;
        const now = Date.now();
        if (throttled && now - root._lastNav < root.navRepeatMs)
            return;
        root._lastNav = now;
        coverflow.currentIndex = Math.max(0, Math.min(coverflow.count - 1, coverflow.currentIndex + delta));
    }

    onIsOpenChanged: {
        if (!root.isOpen)
            root.clearSuggest();
        if (root.isOpen) {
            // a fresh trial: open on the Local tab, where it is the first card (once, so Online stays browsable)
            if (root.currentIsTrial && root._trialSeen !== root.currentWallpaper) {
                root._trialSeen = root.currentWallpaper;
                if (root.online || root._modeTarget) {
                    modeAnim.stop();
                    root.modeT = 1;
                    root._modeTarget = false;
                    root.online = false;
                }
            }
            // cached list: already on the active wallpaper (online: the post that was selected) before anything is visible
            root.focusCurrent(true);
            if (root.online && onlineModel.count === 0 && !root.onlineLoading)
                root.onlineSearch(true);
            palTimer.restart();
            root.refreshWallpapers();
            Qt.callLater(() => coverflow.forceActiveFocus());
        }
    }

    ListModel {
        id: wallpaperModel
    }
    ListModel {
        id: onlineModel
    }

    // One process does both jobs so there's no race: ask awww what's active, then list the folder.
    Process {
        id: listProc
        // $1: the wallpaper being tried, listed only if its file is still there
        command: ["sh", "-c", "awww query 2>/dev/null; echo @@@; " + root.listCmd + "; echo @@@; [ -n \"$1\" ] && [ -f \"$1\" ] && echo \"$1\"", "sh", root.currentIsTrial ? root.currentWallpaper : ""]

        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.split(/^@@@$/m);

                const raw = (parts[1] || "").trim();
                let lines = raw.length > 0 ? raw.split("\n") : [];
                // starred first, otherwise in the order the listing came in
                if (root.localSort === "starred")
                    lines = lines.filter(l => root.isFavorite(l)).concat(lines.filter(l => !root.isFavorite(l)));
                // the downloaded wallpaper being tried goes first, until it is kept or replaced
                const trial = (parts[2] || "").trim();
                if (trial !== "")
                    lines.unshift(trial);
                const listing = lines.join("\n");

                // what awww says is active, but only if it's one of the files in the folder, so a
                // path it reports in some other form can't wipe out the remembered wallpaper
                const m = (parts[0] || "").match(/currently displaying: image: (.+)/);
                if (m) {
                    const reported = m[1].trim();
                    const hit = lines.find(l => root.samePath(l, reported));
                    if (hit && hit !== root.currentWallpaper) {
                        root.currentWallpaper = hit;
                        root.saveCurrent(hit);
                    }
                }

                // land on the file we were asked to keep (after a sort or an undo), else on the active wallpaper
                // if we know it, otherwise stay where we were
                const want = root.pendingFocusPath !== "" ? root.pendingFocusPath : root.currentWallpaper;
                root.pendingFocusPath = "";
                let target = -1;
                for (let i = 0; i < lines.length; i++) {
                    if (root.samePath(lines[i], want)) {
                        target = i;
                        break;
                    }
                }
                if (target < 0)
                    target = Math.max(0, Math.min(root.currentIndex, lines.length - 1));

                // only rebuild the carousel if the folder actually changed
                if (listing !== root._listing) {
                    root._listing = listing;
                    wallpaperModel.clear();
                    for (let j = 0; j < lines.length; j++)
                        wallpaperModel.append(root.trialEntry(lines[j], lines[j] === trial));
                }

                root.wallpapersLoadedOnce = true;
                // the online carousel shows another list: leave it where it is
                if (!root.online)
                    Qt.callLater(function () {
                        root.focusIndex(target, true);
                    });
                // a sort change faded the carousel out: bring the new order in
                if (root._sortSwap) {
                    root._sortSwap = false;
                    dipIn.restart();
                }
            }
        }
    }

    Process {
        id: applyProc
        command: ["true"]
    }

    Process {
        id: loadCurrentProc
        running: true
        command: ["sh", "-c", "cat \"${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/current-wallpaper\" 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim();
                if (p !== "" && root.currentWallpaper === "") {
                    root.currentWallpaper = p;
                    root._seedHistory();
                    root.focusCurrent(true);
                }
            }
        }
    }

    Process {
        id: saveCurrentProc
        property string payload: ""
        command: ["sh", "-c", "d=\"${XDG_STATE_HOME:-$HOME/.local/state}/quickshell\"; mkdir -p \"$d\" && printf %s \"$1\" > \"$d/current-wallpaper\"", "sh", payload]
    }

    Process {
        id: loadColorModeProc
        running: true
        command: ["sh", "-c", "cat \"${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/color-mode\" 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const m = text.trim();
                if (m === "dark" || m === "light") {
                    root.colorMode = m;
                }
            }
        }
    }

    Process {
        id: saveColorModeProc
        property string payload: ""
        command: ["sh", "-c", "d=\"${XDG_STATE_HOME:-$HOME/.local/state}/quickshell\"; mkdir -p \"$d\" && printf %s \"$1\" > \"$d/color-mode\"", "sh", payload]
    }

    function saveColorMode(mode) {
        saveColorModeProc.payload = mode;
        saveColorModeProc.running = false;
        saveColorModeProc.running = true;
    }

    Process {
        id: loadColorPrefProc
        running: true
        command: ["sh", "-c", "cat \"${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/color-preference\" 2>/dev/null"]
        stdout: StdioCollector {
            onStreamFinished: {
                const m = text.trim();
                if (m === "darkness" || m === "lightness") {
                    root.colorPreference = m;
                }
            }
        }
    }

    Process {
        id: saveColorPrefProc
        property string payload: ""
        command: ["sh", "-c", "d=\"${XDG_STATE_HOME:-$HOME/.local/state}/quickshell\"; mkdir -p \"$d\" && printf %s \"$1\" > \"$d/color-preference\"", "sh", payload]
    }

    function saveColorPreference(pref) {
        saveColorPrefProc.payload = pref;
        saveColorPrefProc.running = false;
        saveColorPrefProc.running = true;
    }



    function refreshWallpapers() {
        listProc.running = false;
        listProc.running = true;
        thumbProc.running = false;
        thumbProc.running = true;
    }

    // small cached copies of the local wallpapers: the originals can be 15 MB, and decoding one per card is slow
    property var localThumbs: ({})
    // the centre card has stayed put long enough for full-size pictures to start loading (its neighbours then follow)
    property bool centerSettled: false
    function localSrc(path) {
        if (path === "")
            return "";
        const t = root.localThumbs[path];
        return "file://" + (t !== undefined ? t : path);
    }
    Process {
        id: thumbProc
        command: ["python3", "-I", root._scripts, "thumbs", "--dir", root._dir, "--cache", root._cache + "/wallpaper-thumbs"]
        // palettes after the thumbs, so the two don't fight over the CPU while the picker opens
        onExited: palBatchTimer.restart()
        stdout: SplitParser {
            onRead: line => {
                try {
                    const o = JSON.parse(line);
                    const m = Object.assign({}, root.localThumbs);
                    m[o.path] = o.thumb;
                    root.localThumbs = m;
                } catch (e) {}
            }
        }
    }

    property string pendingApplyPath: ""
    property bool pendingApplyBack: false

    // `back`: going back through the history, so it isn't recorded again
    function executeApply(path, back) {
        root.currentWallpaper = path;
        root.saveCurrent(path);
        if (!back)
            root._pushHistory(path);
        var safePath = path.replace(/'/g, "'\\''");

        var matugenCmd = "(matugen image '" + safePath + "' -m " + root.colorMode + " --type " + root.schemeType + " --contrast " + root.contrast + " --prefer " + root.colorPreference + "; ~/.config/matugen/post-hook-scripts/cursor_matugen.sh) >/dev/null 2>&1 &";

        var cmd = "awww img '" + safePath + "' --transition-type random --transition-fps 100 --transition-duration 2 >/dev/null 2>&1 & " + matugenCmd;

        applyProc.command = ["sh", "-c", cmd];
        applyProc.running = false;
        applyProc.running = true;
    }

    Timer {
        id: applyDelayTimer
        interval: Motion.short4 + 50
        repeat: false
        onTriggered: {
            root.runPendingApply();
        }
    }

    function runPendingApply() {
        if (root.pendingApplyPath === "")
            return;
        const p = root.pendingApplyPath;
        root.pendingApplyPath = "";
        root.executeApply(p, root.pendingApplyBack);
    }

    function applyWallpaper(path, index, back) {
        if (!path) return;
        root.currentWallpaper = path;
        if (root.isOpen || stage.openT > 0.001) {
            root.pendingApplyPath = path;
            root.pendingApplyBack = back === true;
            root.isOpen = false;
            applyDelayTimer.restart();
        } else {
            root.executeApply(path, back === true);
        }
    }

    // Enter / Apply chip: download the online post, or apply the selected file
    function applySelected() {
        if (root.activeModel.count === 0)
            return;
        if (root.isSelectedOnline)
            root.downloadOnline(root.currentIndex);
        else
            root.applyWallpaper(root.selectedPath, root.currentIndex);
    }

    IpcHandler {
        target: "wallpaper"

        function toggle(): void {
            root.isOpen = !root.isOpen;
        }
        function open(): void {
            root.isOpen = true;
        }
        function close(): void {
            root.isOpen = false;
        }
        function toggleMode(): void {
            root.toggleColorMode();
        }
        function setMode(mode: string): void {
            root.setColorMode(mode);
        }
        function togglePreference(): void {
            root.toggleColorPreference();
        }
        function setPreference(pref: string): void {
            root.setColorPreference(pref);
        }
        function next(): void {
            root.rotateNow();
        }
        function rotateNow(): void {
            root.rotateNow();
        }
        function random(): void {
            root.rotateNow("local", false);
        }
        function previous(): void {
            root.previousWallpaper();
        }
        function keep(): void {
            root.keepCurrent();
        }
    }

    PanelWindow {
        id: panelWindow
        WlrLayershell.namespace: "quickshell:wallpaperswitcher"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        visible: root.isOpen || stage.openT > 0.001

        Item {
            id: stage
            anchors.fill: parent

            // 0 = closed, 1 = open; everything below derives from this one value
            property real openT: root.isOpen ? 1 : 0
            Behavior on openT {
                NumberAnimation {
                    duration: root.isOpen ? Motion.expressiveDefaultSpatialDuration : Motion.short4
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.isOpen ? Motion.expressiveDefaultSpatial : Motion.emphasizedAccelerate
                }
            }

            // run a pending apply / download once the close animation has finished
            onOpenTChanged: {
                if (root.isOpen || openT > 0.001)
                    return;
                if (root.pendingApplyPath !== "") {
                    applyDelayTimer.stop();
                    root.runPendingApply();
                }
            }

            // ambient backdrop: the selected wallpaper, very blurred, cross-fading as you browse. The blur
            // runs on a small image that is then scaled up to the screen, which keeps it cheap.
            Item {
                anchors.fill: parent
                opacity: stage.openT
                clip: true

                Repeater {
                    model: 2
                    delegate: Image {
                        id: amb
                        required property int index
                        readonly property bool isA: index === 0
                        anchors.centerIn: parent
                        width: 480
                        height: 270
                        scale: 4.3
                        source: isA ? root.ambA : root.ambB
                        sourceSize: Qt.size(480, 270)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        opacity: (isA === root.ambFront) ? 1 : 0
                        Behavior on opacity { Fade { speed: "slow" } }
                        layer.enabled: true
                        layer.effect: MultiEffect {
                            blurEnabled: true
                            blur: 1.0
                            blurMax: 48
                            saturation: 0.25
                        }
                    }
                }
            }
            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Colors.scrim, root.scrimOpacity)
                opacity: stage.openT
            }
            MouseArea {
                anchors.fill: parent
                onClicked: root.isOpen = false
            }

            // ---- header ----
            RowLayout {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.topMargin: 32 - (1 - stage.openT) * 16
                anchors.leftMargin: 40
                anchors.rightMargin: 40
                spacing: 16
                opacity: stage.openT

                // the panel's icon: one still shape (the counter below is the one that morphs on a new selection)
                Item {
                    implicitWidth: 64
                    implicitHeight: 64
                    MorphShape {
                        anchors.fill: parent
                        shape: "cookie9"
                        fromShape: "cookie9"
                        color: Colors.tertiary_container
                    }
                    Icon { anchors.centerIn: parent; name: "wallpaper"; size: 28; color: Colors.on_tertiary_container }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    // fillWidth on the children lets the column take up the row's spare width,
                    // which keeps the title beside the icon and the close button at the edge
                    StyledText { Layout.fillWidth: true; role: "headlineMedium"; emphasized: true; color: "white"; elide: Text.ElideRight; text: "Wallpaper & style" }
                    StyledText { Layout.fillWidth: true; role: "bodyMedium"; color: Qt.alpha("white", 0.8); elide: Text.ElideRight; text: "Colors follow your wallpaper" }
                }
                IconButton {
                    icon: "close"
                    style: "tonal"
                    size: "m"
                    onClicked: root.isOpen = false
                }
            }

            // ---- toolbar: local / online, and in online mode the source, sort, search and saved queries ----
            ColumnLayout {
                id: toolbar
                anchors.top: parent.top
                anchors.topMargin: 112 - (1 - stage.openT) * 16
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(200, toolPill.width)
                spacing: 0
                opacity: stage.openT

                // the whole row sits in a pill, like the action bar below the carousel; it follows the row
                // frame by frame (the groups already spring as they open and close)
                Rectangle {
                    id: toolPill
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: toolRow.implicitWidth + 16
                    implicitHeight: 56
                    radius: Motion.shapeFull
                    color: Colors.surface_container_high

                    RowLayout {
                        id: toolRow
                        x: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 0

                        Item {
                            implicitWidth: modeButtons.implicitWidth
                            implicitHeight: 40
                            Row {
                                id: modeButtons
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                ConnectedButton {
                                    position: "first"
                                    implicitHeight: 40
                                    icon: "image"
                                    text: "Local"
                                    selected: !root.online && root._modeTarget === false
                                    onClicked: root.setOnline(false)
                                }
                                ConnectedButton {
                                    position: "last"
                                    implicitHeight: 40
                                    icon: "public"
                                    text: "Online"
                                    selected: root.online || root._modeTarget
                                    onClicked: root.setOnline(true)
                                }
                            }
                        }

                        Collapse {
                            horizontal: true
                            gap: 16
                            open: !root.online
                            Item {
                                implicitWidth: sortLocalButtons.implicitWidth
                                implicitHeight: 40
                                Row {
                                    id: sortLocalButtons
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    ConnectedButton { position: "first"; implicitHeight: 40; text: "Name"; selected: root.localSort === "name"; onClicked: root.setLocalSort("name") }
                                    ConnectedButton { position: "middle"; implicitHeight: 40; icon: "schedule"; text: "Newest"; selected: root.localSort === "newest"; onClicked: root.setLocalSort("newest") }
                                    ConnectedButton { position: "last"; implicitHeight: 40; icon: "star"; text: "Starred first"; selected: root.localSort === "starred"; onClicked: root.setLocalSort("starred") }
                                }
                            }
                        }

                        Collapse {
                            horizontal: true
                            gap: 16
                            open: root.online
                            Item {
                                implicitWidth: sourceButtons.implicitWidth
                                implicitHeight: 40
                                Row {
                                    id: sourceButtons
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    ConnectedButton { position: "first"; implicitHeight: 40; text: "Konachan"; selected: root.onlineSource === "konachan"; onClicked: root.setSource("konachan") }
                                    ConnectedButton { position: "middle"; implicitHeight: 40; text: "yande.re"; selected: root.onlineSource === "yandere"; onClicked: root.setSource("yandere") }
                                    ConnectedButton { position: "middle"; implicitHeight: 40; text: "Wallhaven"; selected: root.onlineSource === "wallhaven"; onClicked: root.setSource("wallhaven") }
                                    ConnectedButton { position: "last"; implicitHeight: 40; text: "Pixiv"; selected: root.onlineSource === "pixiv"; onClicked: root.setSource("pixiv") }
                                }
                            }
                        }

                        Collapse {
                            horizontal: true
                            gap: 16
                            open: root.online
                            Item {
                                implicitWidth: sortButtons.implicitWidth
                                implicitHeight: 40
                                Row {
                                    id: sortButtons
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    ConnectedButton { position: "first"; implicitHeight: 40; icon: "trending_up"; text: root.onlineSource === "pixiv" ? "Daily" : "Top"; selected: root.onlineSort === "score"; onClicked: root.setSort("score") }
                                    ConnectedButton { position: "middle"; implicitHeight: 40; icon: "shuffle"; text: root.onlineSource === "pixiv" ? "Weekly" : "Random"; selected: root.onlineSort === "random"; onClicked: root.setSort("random") }
                                    ConnectedButton { position: "last"; implicitHeight: 40; icon: "schedule"; text: root.onlineSource === "pixiv" ? "Rookie" : "New"; selected: root.onlineSort === "new"; onClicked: root.setSort("new") }
                                }
                            }
                        }

                        Collapse {
                            horizontal: true
                            gap: 16
                            open: root.online && root.onlineSource !== "pixiv"
                            TextField {
                                id: searchField
                                compact: true
                                key: "/"
                                implicitWidth: focused ? 360 : 300
                                Behavior on implicitWidth { Spring {} }
                                label: "Search tags"
                                leadingIcon: "search"
                                onCleared: root.setQuery("")
                                Component.onCompleted: text = root.onlineQuery
                                onEdited: t => root.suggestFor(t)
                                onAccepted: t => {
                                    if (root.suggestIndex >= 0)
                                        root.pickSuggestion(root.suggestIndex);
                                    else
                                        root.setQuery(t);
                                }
                                onFocusedChanged: if (!focused) root.clearSuggest()
                                Keys.onPressed: event => {
                                    const n = root.suggestions.length;
                                    if (n === 0)
                                        return;
                                    if (event.key === Qt.Key_Down)
                                        root.suggestIndex = (root.suggestIndex + 1) % n;
                                    else if (event.key === Qt.Key_Up)
                                        root.suggestIndex = root.suggestIndex <= 0 ? n - 1 : root.suggestIndex - 1;
                                    else if (event.key === Qt.Key_Tab)
                                        root.pickSuggestion(Math.max(0, root.suggestIndex));
                                    else
                                        return;
                                    event.accepted = true;
                                }
                                // Esc closes the suggestions first, then leaves the field (and keeps the panel open)
                                Keys.onEscapePressed: event => {
                                    if (root.suggestions.length > 0)
                                        root.clearSuggest();
                                    else
                                        coverflow.forceActiveFocus();
                                    event.accepted = true;
                                }
                            }
                        }

                        Collapse {
                            horizontal: true
                            gap: 16
                            open: root.online && root.onlineSource === "wallhaven"
                            ConnectedButton {
                                position: "only"
                                implicitHeight: 40
                                icon: "palette"
                                text: "Match my theme"
                                selected: root.colorMatch
                                onClicked: root.toggleColorMatch()
                            }
                        }
                    }
                }

                // saved searches, the current one to save, and blocked tags
                Collapse {
                    open: root.online && root.onlineSource !== "pixiv"
                    gap: 4
                    Flow {
                        id: queryFlow
                        spacing: 8
                        move: Transition { NumberAnimation { properties: "x,y"; duration: Motion.expressiveFastSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveFastSpatial } }
                        Repeater {
                            model: root.savedQueries
                            delegate: Chip {
                                id: qChip
                                required property string modelData
                                kind: "filter"
                                text: qChip.modelData
                                selected: root.onlineQuery === qChip.modelData
                                trailingIcon: "close"
                                onClicked: root.setQuery(qChip.modelData)
                                onTrailingClicked: root.removeQuery(qChip.modelData)
                                Appear {}
                            }
                        }
                        Collapse {
                            horizontal: true
                            open: root.onlineQuery !== "" && root.savedQueries.indexOf(root.onlineQuery) < 0
                            Chip {
                                icon: "push_pin"
                                text: "Save \u201c" + root.onlineQuery + "\u201d"
                                onClicked: root.saveQuery(root.onlineQuery)
                            }
                        }
                        Repeater {
                            model: root.blocked
                            delegate: Chip {
                                id: bChip
                                required property string modelData
                                kind: "input"
                                icon: "block"
                                text: bChip.modelData
                                trailingIcon: "close"
                                onTrailingClicked: root.unblockTag(bChip.modelData)
                                Appear {}
                            }
                        }
                    }
                }
            }

            // ---- carousel (M3 hero carousel: one height, extraLarge corners, items masked across keylines) ----
            Item {
                id: carousel
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.verticalCenterOffset: -40 + (1 - stage.openT) * 36
                height: root.cardHeight + 60
                opacity: stage.openT * root.modeT

                // the carousel position in items: keys, wheel and clicks aim it at currentIndex, a drag holds it
                SpringValue {
                    id: carouselSpring
                    stiffness: 420
                    ratio: 0.82
                    epsilon: 0.002
                    onValueChanged: coverflow.syncContent()
                }

                ListView {
                    id: coverflow
                    anchors.fill: parent
                    orientation: ListView.Horizontal
                    reuseItems: false
                    model: root.activeModel
                    spacing: 0
                    focus: root.isOpen
                    interactive: false
                    // slots are a fixed narrow pitch; the view scrolls with the spring so the right cards exist
                    cacheBuffer: root.slotStride * 6
                    highlightFollowsCurrentItem: false
                    highlightRangeMode: ListView.NoHighlightRange

                    function syncContent() {
                        coverflow.contentX = coverflow.originX + carouselSpring.value * root.slotStride - (coverflow.width - root.slotStride) / 2;
                    }
                    // the cards are placed from contentX: if the view moves it itself (a relayout while hidden, a new
                    // origin), put it back on the spring, or the hero opens off to one side
                    onOriginXChanged: syncContent()
                    onContentXChanged: {
                        const want = coverflow.originX + carouselSpring.value * root.slotStride - (coverflow.width - root.slotStride) / 2;
                        if (Math.abs(coverflow.contentX - want) > 0.5)
                            Qt.callLater(coverflow.syncContent);
                    }

                    // a post hidden from the list unmasks to nothing; its neighbours close up
                    remove: Transition {
                        NumberAnimation { property: "gone"; to: 1; duration: Motion.short4; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveFastSpatial }
                    }
                    displaced: Transition {
                        NumberAnimation { properties: "x"; duration: Motion.expressiveFastSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveFastSpatial }
                    }

                    onCurrentIndexChanged: {
                        if (currentIndex < 0)
                            return;
                        root.currentIndex = currentIndex;
                        if (carouselDrag.active)
                            return;
                        if (root.snapNav)
                            carouselSpring.jump(currentIndex);
                        else
                            carouselSpring.target = currentIndex;
                    }
                    onCountChanged: if (carouselSpring.value > count - 1 && count > 0) carouselSpring.target = count - 1
                    // the layer-shell window can get its real width a moment after it opens
                    onWidthChanged: if (root.isOpen && width > 0) root.focusCurrent(true)

                    // drag sideways to scroll; a fling carries on and lands on a whole item (MangaLibrary's pattern:
                    // the handler sits under the cards, so a plain click still reaches their MouseArea)
                    DragHandler {
                        id: carouselDrag
                        target: null
                        yAxis.enabled: false
                        enabled: root.isOpen && coverflow.count > 0
                        property real startPos: 0
                        onActiveChanged: {
                            const pitch = Math.max(1, root.keyC[1]);
                            if (active) {
                                carouselDrag.startPos = carouselSpring.value;
                                carouselSpring.jump(carouselSpring.value);
                                return;
                            }
                            const v = -centroid.velocity.x / pitch;
                            const goal = Math.max(0, Math.min(coverflow.count - 1, Math.round(carouselSpring.value + v * 0.15)));
                            coverflow.currentIndex = goal;
                            carouselSpring.fling(goal, v);
                        }
                        onTranslationChanged: {
                            if (!active)
                                return;
                            const pos = carouselDrag.startPos - translation.x / Math.max(1, root.keyC[1]);
                            carouselSpring.jump(Math.max(-0.35, Math.min(coverflow.count - 0.65, pos)));
                        }
                    }

                    Keys.onPressed: event => {
                        if (!root.isOpen)
                            return;
                        switch (event.key) {
                        case Qt.Key_Left: root.step(-1, event.isAutoRepeat); break;
                        case Qt.Key_Right: root.step(1, event.isAutoRepeat); break;
                        case Qt.Key_Tab: if (!event.isAutoRepeat) root.setOnline(!root._modeTarget); break;
                        case Qt.Key_Slash:
                            if (!root.online)
                                return;
                            searchField.forceActiveFocus();
                            break;
                        case Qt.Key_Delete: if (!event.isAutoRepeat) root.deleteSelected(); break;
                        case Qt.Key_F: if (!event.isAutoRepeat && !root.online && !root.selectedIsTrial) root.toggleFavorite(root.selectedPath); break;
                        case Qt.Key_K: if (!event.isAutoRepeat) root.keepCurrent(); break;
                        case Qt.Key_S: if (!event.isAutoRepeat) root.styleOpen = !root.styleOpen; break;
                        case Qt.Key_Backspace: if (!event.isAutoRepeat) root.previousWallpaper(); break;
                        case Qt.Key_PageUp: root.step(-5, event.isAutoRepeat); break;
                        case Qt.Key_PageDown: root.step(5, event.isAutoRepeat); break;
                        case Qt.Key_Home: root.step(-coverflow.count, false); break;
                        case Qt.Key_End: root.step(coverflow.count, false); break;
                        case Qt.Key_Return:
                        case Qt.Key_Enter:
                            if (!event.isAutoRepeat)
                                root.applySelected();
                            break;
                        case Qt.Key_D:
                        case Qt.Key_M:
                            if (!event.isAutoRepeat) root.toggleColorMode();
                            break;
                        case Qt.Key_X:
                            if (!event.isAutoRepeat) root.toggleColorPreference();
                            break;
                        case Qt.Key_Escape:
                            if (root.styleOpen)
                                root.styleOpen = false;
                            else
                                root.isOpen = false;
                            break;
                        default: return;
                        }
                        event.accepted = true;
                    }

                    Timer {
                        id: wheelResetTimer
                        interval: Motion.short3
                        onTriggered: wheelH.accum = 0
                    }
                    WheelHandler {
                        id: wheelH
                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                        property int accum: 0
                        onWheel: event => {
                            const d = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x;
                            if (d === 0)
                                return;
                            wheelH.accum += d;
                            wheelResetTimer.restart();
                            if (Math.abs(wheelH.accum) >= 60) {
                                root.step(wheelH.accum > 0 ? -1 : 1, false);
                                wheelH.accum = 0;
                            }
                        }
                    }

                    delegate: WallpaperCard {
                        sw: root
                        view: coverflow
                    }
                }

                // nothing to show: no files, or an online search that is running / found nothing
                Column {
                    anchors.centerIn: parent
                    spacing: 16
                    opacity: root.activeModel.count === 0 ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { Fade {} }
                    LoadingIndicator {
                        anchors.horizontalCenter: parent.horizontalCenter
                        contained: true
                        running: visible && root.online && root.onlineLoading
                        opacity: root.online && root.onlineLoading ? 1 : 0
                        Behavior on opacity { Fade {} }
                    }
                    SwapText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "titleMedium"
                        color: "white"
                        value: !root.online ? "No wallpapers found in " + root.wallpaperDir.replace("$HOME", "~")
                            : root.onlineLoading ? "Searching " + root.sourceName(root.onlineSource) + "…"
                            : root.onlineError !== "" ? root.onlineError + " \u00b7 try another search" : ""
                    }
                }
            }

            // ---- controls ----
            Column {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: carousel.bottom
                anchors.topMargin: 8 + (1 - stage.openT) * 20
                spacing: 0
                opacity: stage.openT

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    opacity: root.activeModel.count > 0 ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { Fade {} }
                    spacing: 16

                    // source-color preference (matugen --prefer)
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Item {
                            width: 36
                            height: 40
                            KeyCap { x: parent.width - width - 8; anchors.verticalCenter: parent.verticalCenter; text: "X" }
                        }
                        ConnectedButton {
                            position: "first"
                            implicitHeight: 40
                            icon: "light_mode"
                            text: "Lightness"
                            selected: root.colorPreference === "lightness"
                            onClicked: root.setColorPreference("lightness")
                        }
                        ConnectedButton {
                            position: "last"
                            implicitHeight: 40
                            icon: "contrast"
                            text: "Darkness"
                            selected: root.colorPreference === "darkness"
                            onClicked: root.setColorPreference("darkness")
                        }
                    }

                    // name + position: a counter badge that morphs with the selection
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        height: 64
                        width: nameRow.implicitWidth + 28
                        radius: Motion.shapeFull
                        color: Colors.surface_container_high
                        Behavior on width {
                            enabled: !root.snapNav
                            Spring {}
                        }
                        Row {
                            id: nameRow
                            anchors.centerIn: parent
                            spacing: 14

                            Item {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 52
                                height: 52
                                MorphShape {
                                    anchors.fill: parent
                                    shape: root.selShape
                                    fromShape: root.selFrom
                                    morph: root.selMorph
                                    color: Colors.secondary_container
                                }
                                RollingDigits {
                                    anchors.centerIn: parent
                                    text: String(root.currentIndex + 1)
                                    role: "titleLarge"
                                    color: Colors.on_secondary_container
                                }
                            }
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 0
                                StyledText {
                                    width: Math.min(implicitWidth, 420)
                                    role: "titleMedium"
                                    emphasized: true
                                    elide: Text.ElideRight
                                    text: root.isSelectedOnline ? root.sourceName(root.curEntry.source) + " #" + root.curEntry.postId : root.selectedName
                                    // springs in with the morph
                                    transformOrigin: Item.Left
                                    scale: 0.9 + 0.1 * Math.min(1.15, root.selMorph)
                                    opacity: Math.min(1, 0.3 + root.selMorph)
                                }
                                StyledText {
                                    role: "labelMedium"
                                    color: Colors.on_surface_variant
                                    text: "of " + root.activeModel.count + (root.online && root.onlinePage < root.onlineLast ? "+" : "")
                                }
                            }
                        }
                    }

                    // color mode
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        ConnectedButton {
                            position: "first"
                            implicitHeight: 40
                            icon: "dark_mode"
                            text: "Dark"
                            selected: root.colorMode === "dark"
                            onClicked: root.setColorMode("dark")
                        }
                        ConnectedButton {
                            position: "last"
                            implicitHeight: 40
                            icon: "light_mode"
                            text: "Light"
                            selected: root.colorMode === "light"
                            onClicked: root.setColorMode("light")
                        }
                        Item {
                            width: 36
                            height: 40
                            KeyCap { x: 8; anchors.verticalCenter: parent.verticalCenter; text: "D" }
                        }
                    }
                }

                // tags of the selected post: click to search for one, the block icon to leave it out
                Collapse {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 900
                    gap: 16
                    open: root.isSelectedOnline && root.curTags.length > 0
                    Item {
                        implicitHeight: tagFlow.implicitHeight
                        Flow {
                            id: tagFlow
                            width: Math.min(900, parent.width)
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 8
                            Repeater {
                                model: root.curTags
                                delegate: Chip {
                                    id: tagChip
                                    required property string modelData
                                    required property int index
                                    kind: "suggestion"
                                    text: tagChip.modelData
                                    trailingIcon: "block"
                                    onClicked: root.setQuery(tagChip.modelData)
                                    onTrailingClicked: root.blockTag(tagChip.modelData)
                                    Appear { delay: tagChip.index * 30 }
                                }
                            }
                        }
                    }
                }

                // keyboard actions as a floating toolbar: the main action, the ones for this wallpaper (they slide
                // in and out), then the view controls; each carries its key as a keycap
                Item {
                    id: actionBar
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitWidth: bar.width
                    implicitHeight: 56 + 16

                    readonly property bool hasWall: !root.online && root.selectedPath !== "" && !root.selectedIsTrial
                    readonly property bool canRemove: root.selectedIsTrial && root.currentIsTrial && root.history.length > 1
                    // [Hide, Star, Delete, Keep, Remove, Back]: which of this group's actions are showing
                    readonly property var group: [root.isSelectedOnline, hasWall, hasWall, root.currentIsTrial, canRemove, root.history.length > 1]
                    readonly property bool groupOpen: group.indexOf(true) >= 0
                    function pos(i) {
                        const first = group.indexOf(true), last = group.lastIndexOf(true);
                        if (!group[i] || first < 0)
                            return "middle";
                        return first === last ? "only" : i === first ? "first" : i === last ? "last" : "middle";
                    }

                    Rectangle {
                        id: bar
                        y: 16
                        height: 56
                        width: barRow.implicitWidth + 16
                        radius: Motion.shapeFull
                        color: Colors.surface_container_high
                        // follows the row frame by frame: its buttons already spring, and a spring of its own lags and undershoots them
                        Appear { shown: root.isOpen; lift: 12 }

                        Row {
                            id: barRow
                            x: 8
                            anchors.verticalCenter: parent.verticalCenter

                            ConnectedButton {
                                position: "only"
                                implicitHeight: 40
                                tone: "primary"
                                icon: "check"
                                text: root.isSelectedOnline ? "Try" : "Apply"
                                key: "↵"
                                onClicked: root.applySelected()
                            }

                            Collapse {
                                horizontal: true
                                gap: 16
                                open: actionBar.groupOpen
                                Item {
                                    implicitWidth: Math.max(0, wallRow.implicitWidth - 2)
                                    implicitHeight: 40
                                    Row {
                                        id: wallRow
                                        x: -2
                                        Collapse { horizontal: true; gap: 2; open: root.isSelectedOnline; ConnectedButton { position: actionBar.pos(0); implicitHeight: 40; icon: "visibility_off"; text: "Hide"; key: "Del"; onClicked: root.dismissOnline(root.currentIndex) } }
                                        Collapse { horizontal: true; gap: 2; open: actionBar.hasWall; ConnectedButton { position: actionBar.pos(1); implicitHeight: 40; icon: "star"; iconFilled: root.isFavorite(root.selectedPath); text: root.isFavorite(root.selectedPath) ? "Unstar" : "Star"; key: "F"; onClicked: root.toggleFavorite(root.selectedPath) } }
                                        Collapse { horizontal: true; gap: 2; open: actionBar.hasWall; ConnectedButton { position: actionBar.pos(2); implicitHeight: 40; icon: "delete"; text: "Delete"; key: "Del"; onClicked: root.deleteSelected() } }
                                        Collapse { horizontal: true; gap: 2; open: root.currentIsTrial; ConnectedButton { position: actionBar.pos(3); implicitHeight: 40; icon: "bookmark"; text: "Keep"; key: "K"; onClicked: root.keepCurrent() } }
                                        Collapse { horizontal: true; gap: 2; open: actionBar.canRemove; ConnectedButton { position: actionBar.pos(4); implicitHeight: 40; icon: "close"; text: "Remove"; key: "Del"; onClicked: root.removeTrial() } }
                                        Collapse { horizontal: true; gap: 2; open: root.history.length > 1; ConnectedButton { position: actionBar.pos(5); implicitHeight: 40; icon: "undo"; text: "Back"; key: "⌫"; onClicked: root.previousWallpaper() } }
                                    }
                                }
                            }

                            Item { width: 16; height: 1 }

                            Row {
                                spacing: 2
                                ConnectedButton { position: "first"; implicitHeight: 40; icon: "tune"; text: "Style"; key: "S"; selected: root.styleOpen; showCheck: false; onClicked: root.styleOpen = !root.styleOpen }
                                ConnectedButton { position: "last"; implicitHeight: 40; icon: root.online ? "image" : "public"; text: root.online ? "Local" : "Online"; key: "Tab"; onClicked: root.setOnline(!root._modeTarget) }
                            }
                        }
                    }
                }
            }

            // ---- tag suggestions (above everything, under the search field) ----
            // an M3E menu: one vertical connected group on an extra-large surface_container_highest card
            Rectangle {
                id: sugPanel
                readonly property bool shown: root.suggestions.length > 0 && root.online
                x: root.sugX
                y: root.sugY + (shown ? 0 : -6)
                width: Math.max(300, searchField.width)
                height: sugCol.implicitHeight + 16
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_highest
                transformOrigin: Item.Top
                opacity: shown ? 1 : 0
                scale: shown ? 1 : 0.95
                visible: opacity > 0.01
                Behavior on opacity { Fade {} }
                Behavior on scale { Spring {} }
                Behavior on y { Spring {} }
                Behavior on height { Spring {} }

                Column {
                    id: sugCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 8
                    spacing: 2
                    Repeater {
                        model: root.dropSug
                        delegate: MenuItem {
                            id: sugRow
                            required property var modelData
                            required property int index
                            readonly property bool picked: root.suggestIndex === index
                            width: sugCol.width
                            position: root.dropSug.length === 1 ? "only" : index === 0 ? "first" : index === root.dropSug.length - 1 ? "last" : "middle"
                            // the keyboard-picked row takes the selected colour and rounds off fully
                            _inner: picked ? height / 2 : pressed ? Motion.shapeSmall : hovered ? Motion.shapeMedium : Motion.shapeExtraSmall
                            color: picked ? Colors.secondary_container : Colors.surface_container_high
                            contentColor: picked ? Colors.on_secondary_container : Colors.on_surface
                            icon: sugRow.modelData.local ? (sugRow.modelData.kind === "saved" ? "push_pin" : "history") : ""
                            text: sugRow.modelData.text.replace(/_/g, " ")
                            Appear { delay: Math.min(sugRow.index * Motion.short1 / 2, Motion.short4) }
                            onClicked: root.pickSuggestion(sugRow.index)

                            Row {
                                anchors.right: parent.right
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8
                                StyledText {
                                    visible: !sugRow.modelData.local && sugRow.modelData.kind !== "general"
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelMedium"
                                    emphasized: true
                                    color: sugRow.picked ? Colors.on_secondary_container : Colors.tertiary
                                    text: sugRow.modelData.kind.charAt(0).toUpperCase() + sugRow.modelData.kind.slice(1)
                                }
                                StyledText {
                                    visible: !sugRow.modelData.local
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelMedium"
                                    color: sugRow.picked ? Colors.on_secondary_container : Colors.on_surface_variant
                                    text: root.compactCount(sugRow.modelData.count)
                                }
                            }
                        }
                    }
                }
            }

            // ---- colour scheme and contrast ----
            Rectangle {
                id: stylePanel
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 40
                width: styleCol.implicitWidth + 48
                height: styleCol.implicitHeight + 40
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_high
                property real t: root.styleOpen && root.isOpen ? 1 : 0
                Behavior on t { Spring { speed: "default" } }
                opacity: Math.min(1, t)
                visible: opacity > 0.01
                scale: 0.9 + 0.1 * Math.max(0, t)
                transform: Translate { y: (1 - stylePanel.t) * 24 }

                Column {
                    id: styleCol
                    anchors.centerIn: parent
                    spacing: 16
                    StyledText { role: "titleSmall"; emphasized: true; color: Colors.on_surface; text: "Color scheme" }
                    Flow {
                        width: 880
                        spacing: 8
                        Repeater {
                            model: root.schemes
                            delegate: Chip {
                                id: schemeChip
                                required property var modelData
                                kind: "filter"
                                text: schemeChip.modelData.label
                                selected: root.schemeType === schemeChip.modelData.id
                                onClicked: root.setScheme(schemeChip.modelData.id)
                            }
                        }
                    }
                    Row {
                        spacing: 16
                        StyledText { anchors.verticalCenter: parent.verticalCenter; role: "titleSmall"; emphasized: true; color: Colors.on_surface; text: "Contrast" }
                        Slider {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 420
                            from: -1
                            to: 1
                            stepSize: 0.1
                            size: "m"
                            valueIndicator: true
                            valueText: root.contrast.toFixed(1)
                            value: root.contrast
                            onMoved: v => root.setContrast(v)
                        }
                    }
                    Row {
                        spacing: 16
                        StyledText { anchors.verticalCenter: parent.verticalCenter; role: "titleSmall"; emphasized: true; color: Colors.on_surface; text: "Rotate wallpaper" }
                        Button { anchors.verticalCenter: parent.verticalCenter; style: "tonal"; size: "xs"; icon: "sync"; text: "Rotate now"; onClicked: root.rotateNow() }
                    }
                    Row {
                        spacing: 16
                        StyledText { width: 48; anchors.verticalCenter: parent.verticalCenter; role: "labelLarge"; emphasized: true; color: Colors.on_surface_variant; text: "Every" }
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Repeater {
                                model: root.rotationSteps
                                delegate: ConnectedButton {
                                    id: stepBtn
                                    required property var modelData
                                    required property int index
                                    implicitHeight: 40
                                    position: stepBtn.index === 0 ? "first" : stepBtn.index === root.rotationSteps.length - 1 ? "last" : "middle"
                                    text: stepBtn.modelData.label
                                    selected: root.rotation.every === stepBtn.modelData.ms
                                    onClicked: root.setRotation({ "every": stepBtn.modelData.ms })
                                }
                            }
                        }
                    }
                    Row {
                        spacing: 16
                        StyledText { width: 48; anchors.verticalCenter: parent.verticalCenter; role: "labelLarge"; emphasized: true; color: Colors.on_surface_variant; text: "From" }
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Repeater {
                                model: root.rotationSources
                                delegate: ConnectedButton {
                                    id: srcBtn
                                    required property var modelData
                                    required property int index
                                    implicitHeight: 40
                                    position: srcBtn.index === 0 ? "first" : srcBtn.index === root.rotationSources.length - 1 ? "last" : "middle"
                                    text: srcBtn.modelData.label
                                    selected: root.rotation.source === srcBtn.modelData.id
                                    onClicked: root.setRotation({ "source": srcBtn.modelData.id })
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
