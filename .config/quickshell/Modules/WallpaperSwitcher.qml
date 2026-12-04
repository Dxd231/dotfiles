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
import qs.Services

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

    // ---- M3 hero carousel keylines (docs/m3e/README.md): item widths at 0, ±1, ±2, ±3 and "gone" past the edge ----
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
    readonly property var shapeCycle: ["cookie9", "clover4", "sunny", "flower", "cookie4"]
    property string selShape: "cookie9"
    property string selFrom: "cookie9"
    readonly property real selMorph: selSpring.value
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
        selSpring.jump(0);
        selSpring.target = 1;
    }
    SpringValue {
        id: selSpring
        target: 1
        stiffness: Motion.landingStiffness
        ratio: Motion.landingRatio
        epsilon: 0.001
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
    property string schemeType: "scheme-tonal-spot"
    property real contrast: 0.0                       // -1 .. 1
    property string colorPreference: "score"          // "score" (Android default) | "lightness" | "darkness"
    property string colorSpec: "2025"                 // Quickshell M3E spec: "2025" | "2021"

    property string _listing: ""                      // last file list, so reopening doesn't rebuild the carousel
    property double _lastNav: 0
    property bool snapNav: false                      // true for a moment when we jump (not slide) to the current wallpaper

    // ---- paths ----
    readonly property string _scripts: Qt.resolvedUrl("../scripts/wallfetch.py").toString().replace(/^file:\/\//, "")
    readonly property string _m3eGen: Qt.resolvedUrl("../scripts/m3e_colors/generate.mjs").toString().replace(/^file:\/\//, "")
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
    property string dnPickingSlot: ""     // "" | "day" | "night" (inline picker inside Style drawer)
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
    function setColorSpec(spec) {
        if ((spec !== "2025" && spec !== "2021") || spec === root.colorSpec)
            return;
        root.colorSpec = spec;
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
        if (root.dayNight.enabled)
            return;
        if (root.rotation.every <= 0 || root.rotBusy || root.fetchInProgress)
            return;
        if (root.isOpen || (root.lockScreen && root.lockScreen.locked))
            return;
        if (Date.now() - root.rotation.last < root.rotation.every)
            return;
        root.rotateNow(undefined, undefined, "auto");
    }

    // ---- day-night mode: pair a day + night wallpaper (and optional light/dark theme sync) ----
    property var dayNight: ({
        "enabled": false,
        "dayPath": "",
        "nightPath": "",
        "syncTheme": true,
        "schedule": "sun",     // "sun" (Weather sunrise/sunset, fallback 06:00-18:00) | "custom"
        "dayHour": 6,
        "dayMin": 0,
        "nightHour": 18,
        "nightMin": 0
    })
    property double _dnNowMs: Date.now()
    property string _dnLastPeriod: ""
    property bool _dnPendingSync: false
    readonly property bool dayNightHasSun: !!(Weather.today && Weather.today.sunrise && Weather.today.sunset)
    readonly property bool isDayPeriod: {
        if (root.dayNight.schedule === "sun" && root.dayNightHasSun) {
            const t = root._dnNowMs / 1000;
            return t >= Weather.today.sunrise && t < Weather.today.sunset;
        }
        const d = new Date(root._dnNowMs);
        const cur = d.getHours() * 60 + d.getMinutes();
        const ds = root.dayNight.schedule === "custom" ? ((root.dayNight.dayHour || 0) * 60 + (root.dayNight.dayMin || 0)) : 360;
        const ns = root.dayNight.schedule === "custom" ? ((root.dayNight.nightHour || 0) * 60 + (root.dayNight.nightMin || 0)) : 1080;
        return ds < ns ? (cur >= ds && cur < ns) : (cur >= ds || cur < ns);
    }
    readonly property string dayNightPeriod: root.isDayPeriod ? "day" : "night"
    function _fmtHm(h, m) {
        return (h < 10 ? "0" : "") + h + ":" + (m < 10 ? "0" : "") + m;
    }
    readonly property string dayNightScheduleHint: {
        if (root.dayNight.schedule === "sun") {
            if (root.dayNightHasSun)
                return "Sunrise " + Weather.timeLabel(Weather.today.sunrise) + " · Sunset " + Weather.timeLabel(Weather.today.sunset);
            return "06:00 – 18:00 (sun unavailable)";
        }
        return root._fmtHm(root.dayNight.dayHour, root.dayNight.dayMin) + " – " + root._fmtHm(root.dayNight.nightHour, root.dayNight.nightMin);
    }
    function setDayNight(patch, applyNow) {
        const next = Object.assign({}, root.dayNight, patch);
        next.enabled = next.enabled === true;
        next.syncTheme = next.syncTheme !== false;
        next.schedule = next.schedule === "custom" ? "custom" : "sun";
        next.dayHour = Math.max(0, Math.min(23, Math.floor(Number(next.dayHour) || 0)));
        next.dayMin = Math.max(0, Math.min(59, Math.floor(Number(next.dayMin) || 0)));
        next.nightHour = Math.max(0, Math.min(23, Math.floor(Number(next.nightHour) || 0)));
        next.nightMin = Math.max(0, Math.min(59, Math.floor(Number(next.nightMin) || 0)));
        if (typeof next.dayPath !== "string") next.dayPath = "";
        if (typeof next.nightPath !== "string") next.nightPath = "";
        root.dayNight = next;
        root.savePrefs();
        if (applyNow !== false && next.enabled)
            root.syncDayNight(true);
    }
    function setDayWallpaper(path) {
        root.setDayNight({ "dayPath": path || "" }, root.dayNight.enabled && root.isDayPeriod);
    }
    function setNightWallpaper(path) {
        root.setDayNight({ "nightPath": path || "" }, root.dayNight.enabled && !root.isDayPeriod);
    }
    function stepDayNightTime(which, deltaMin) {
        const curH = which === "day" ? root.dayNight.dayHour : root.dayNight.nightHour;
        const curM = which === "day" ? root.dayNight.dayMin : root.dayNight.nightMin;
        const total = ((curH * 60 + curM + deltaMin) % 1440 + 1440) % 1440;
        const h = Math.floor(total / 60), m = total % 60;
        const patch = { "schedule": "custom" };
        if (which === "day") { patch.dayHour = h; patch.dayMin = m; }
        else { patch.nightHour = h; patch.nightMin = m; }
        root.setDayNight(patch, true);
    }
    function syncDayNight(force) {
        root._dnNowMs = Date.now();
        if (!root.dayNight.enabled)
            return;
        if (!force && (root.isOpen || (root.lockScreen && root.lockScreen.locked))) {
            root._dnPendingSync = true;
            return;
        }
        const period = root.dayNightPeriod;
        if (!force && root._dnLastPeriod === period)
            return;
        root._dnPendingSync = false;
        root._dnLastPeriod = period;
        const targetPath = period === "day" ? root.dayNight.dayPath : root.dayNight.nightPath;
        const targetMode = period === "day" ? "light" : "dark";
        const needWp = targetPath !== "" && !root.samePath(targetPath, root.currentWallpaper);
        const needMode = root.dayNight.syncTheme && targetMode !== root.colorMode;
        if (needWp) {
            if (needMode) {
                root.colorMode = targetMode;
                root.saveColorMode(targetMode);
            }
            root.executeApply(targetPath, false, force ? "manual" : "auto");
        } else if (needMode) {
            root.setColorMode(targetMode);
        }
    }
    Timer {
        id: dayNightTimer
        interval: 60000
        repeat: true
        running: root.dayNight.enabled && root._stateLoaded
        triggeredOnStart: true
        onTriggered: root.syncDayNight(false)
    }
    Connections {
        target: Weather
        function onTodayChanged() {
            if (root.dayNight.enabled && root._stateLoaded)
                root.syncDayNight(false);
        }
    }
    Connections {
        target: root.lockScreen
        function onLockedChanged() {
            if (root.lockScreen && !root.lockScreen.locked && root._dnPendingSync)
                root.syncDayNight(false);
        }
    }

    // the next wallpaper from the configured source (`source` overrides it, `mark` false leaves the clock alone,
    // `trigger` "auto" = the rotation timer, for the wallpaper daemon's transition)
    function rotateNow(source, mark, trigger) {
        if (root.rotBusy || root.fetchInProgress)
            return;
        const src = source || root.rotation.source;
        root.rotBusy = true;
        rotProc.mark = mark !== false;
        rotProc.trigger = trigger || "manual";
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
        property string trigger: "manual"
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
                root.applyWallpaper(files[Math.floor(Math.random() * files.length)], 0, false, rotProc.trigger);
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
            "localSort": root.localSort, "scheme": root.schemeType, "contrast": root.contrast, "colorSpec": root.colorSpec,
            "rotation": root.rotation, "dayNight": root.dayNight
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
        if (p.colorSpec === "2025" || p.colorSpec === "2021")
            root.colorSpec = p.colorSpec;
        if (p.rotation && typeof p.rotation.every === "number")
            root.rotation = { "every": p.rotation.every, "last": p.rotation.last || 0,
                "source": ["local", "starred", "online"].indexOf(p.rotation.source) >= 0 ? p.rotation.source : "local" };
        if (p.dayNight && typeof p.dayNight === "object") {
            const dn = p.dayNight;
            const numOr = (v, fb) => (typeof v === "number" && isFinite(v)) ? v : fb;
            root.dayNight = {
                "enabled": dn.enabled === true,
                "dayPath": typeof dn.dayPath === "string" ? dn.dayPath : "",
                "nightPath": typeof dn.nightPath === "string" ? dn.nightPath : "",
                "syncTheme": dn.syncTheme !== false,
                "schedule": dn.schedule === "custom" ? "custom" : "sun",
                "dayHour": Math.max(0, Math.min(23, Math.floor(numOr(dn.dayHour, 6)))),
                "dayMin": Math.max(0, Math.min(59, Math.floor(numOr(dn.dayMin, 0)))),
                "nightHour": Math.max(0, Math.min(23, Math.floor(numOr(dn.nightHour, 18)))),
                "nightMin": Math.max(0, Math.min(59, Math.floor(numOr(dn.nightMin, 0))))
            };
        }
        if (Array.isArray(d.favorites))
            root.favorites = d.favorites;
        if (d.files && typeof d.files === "object")
            root.fileMeta = d.files;
        if (Array.isArray(d.history))
            root.history = d.history;
        root._stateLoaded = true;
        root._seedHistory();
        if (root.dayNight.enabled)
            Qt.callLater(() => root.syncDayNight(false));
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
    // the toolbar's sort menu (online: source and sort), opened under the sort button
    property bool sortMenuOpen: false
    property point sortMenuAt: Qt.point(0, 0)
    function openSortMenu(btn) {
        if (root.sortMenuOpen) {
            root.sortMenuOpen = false;
            return;
        }
        root.sortMenuAt = btn.mapToItem(sortMenu.parent, btn.width / 2, btn.height + 12);
        root.sortMenuOpen = true;
    }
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
    property bool aiMode: false
    property bool aiFromCurrent: false
    property string aiPrompt: ""
    property string aiStatus: ""
    property string aiVibe: ""
    property int aiCandidates: 0
    property int _aiRerollPage: 1
    property var _aiShownIds: []
    readonly property var aiStarters: ["Cozy rainy night city", "Minimal dark abstract", "Golden hour anime sky", "Calm misty forest"]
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

    function setAiMode(on) {
        if (on === root.aiMode)
            return;
        root.aiMode = on;
        root.clearSuggest();
        root.onlineError = "";
        root.aiStatus = "";
        if (on) {
            searchField.text = root.aiPrompt;
            Qt.callLater(() => searchField.forceActiveFocus());
            if (root.aiPrompt !== "")
                root.aiSearch(root.aiPrompt);
        } else {
            searchField.text = root.onlineQuery;
            root.onlineSearch(true);
            coverflow.forceActiveFocus();
        }
    }

    function aiLikeCurrent() {
        if (root.currentWallpaper === "")
            return;
        root._aiRerollPage = 1;
        root.aiSearch("", true);
    }

    function aiReroll() {
        if (root.aiPrompt === "" && !root.aiFromCurrent)
            return;
        root._aiRerollPage = (root._aiRerollPage % 6) + 1;
        root.aiSearch(root.aiPrompt, root.aiFromCurrent, true);
    }

    function aiSearch(prompt, fromCurrent, isReroll) {
        const q = (prompt !== undefined ? prompt : root.aiPrompt).trim();
        const useCur = fromCurrent === true || (q === "" && root.aiFromCurrent);
        if (q === "" && (!useCur || root.currentWallpaper === ""))
            return;
        if (isReroll !== true)
            root._aiRerollPage = 1;
        root.aiMode = true;
        root.aiFromCurrent = useCur && q === "";
        root.aiPrompt = q;
        searchField.text = q;
        root.clearSuggest();
        root._onlineGen++;
        onlineModel.clear();
        carouselSpring.jump(0);
        root._onlineSeen = ({});
        root.onlinePage = 0;
        root.onlineLast = 1;
        root.onlineSeed = "";
        root.onlineError = "";
        root.aiStatus = root.aiFromCurrent ? "Reading your wallpaper…" : "Planning searches…";
        root.aiVibe = "";
        root.aiCandidates = 0;
        if (onlineProc.running) {
            root._onlineRestart = true;
            root.onlineLoading = true;
            return;
        }
        root.onlineLoading = true;
        onlineProc.gen = root._onlineGen;
        onlineProc.page = 1;
        onlineProc.err = "";
        const cmd = [
            "python3", "-I", root._scripts, "ai",
            "--prompt", q,
            "--count", "8",
            "--page", String(root._aiRerollPage),
            "--min", root.monW + "x" + root.monH,
            "--ratio", root.monW + ":" + root.monH,
            "--state", root._stateFile,
            "--have", root._dir,
            "--block", root.blocked.join(" "),
            "--cache", root._cache
        ];
        if (root.currentWallpaper !== "")
            cmd.push("--current", root.currentWallpaper);
        if (root._aiShownIds.length > 0)
            cmd.push("--exclude", root._aiShownIds.join(","));
        onlineProc.command = cmd;
        onlineProc.running = true;
        coverflow.forceActiveFocus();
    }

    function onlineSearch(reset) {
        if (root.aiMode) {
            if (reset && (root.aiPrompt !== "" || root.aiFromCurrent))
                root.aiSearch(root.aiPrompt, root.aiFromCurrent);
            return;
        }
        if (reset) {
            root._onlineGen++;
            onlineModel.clear();
            carouselSpring.jump(0);   // new results start at the front, no slide back from the old place
            root._onlineSeen = ({});
            root.onlinePage = 0;
            root.onlineLast = 1;
            root.onlineSeed = "";
            root.onlineError = "";
            root.aiStatus = "";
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
                } else if (o.status) {
                    root.aiStatus = o.message || o.status;
                    if (o.vibe)
                        root.aiVibe = o.vibe;
                    if (o.candidates)
                        root.aiCandidates = o.candidates;
                } else if (o.meta) {
                    root.onlinePage = o.meta.page;
                    root.onlineLast = o.meta.last_page;
                    if (o.meta.seed)
                        root.onlineSeed = o.meta.seed;
                    if (o.meta.vibe)
                        root.aiVibe = o.meta.vibe;
                    if (o.meta.candidates)
                        root.aiCandidates = o.meta.candidates;
                } else if (o.id) {
                    const k = o.source + "-" + o.id;
                    if (root._onlineSeen[k])
                        return;
                    root._onlineSeen[k] = true;
                    if (o.aiPick === true && root._aiShownIds.indexOf(k) < 0)
                        root._aiShownIds = root._aiShownIds.concat([k]).slice(-150);
                    onlineModel.append(root.entry({ "isOnline": true, "thumb": o.thumb, "hires": o.hires, "full": o.full,
                        "postId": String(o.id), "source": o.source, "page": o.page, "tagsJson": JSON.stringify(o.tags || []),
                        "w": o.w, "h": o.h, "aiPick": o.aiPick === true, "reason": o.reason || "" }));
                }
            }
        }
        onExited: {
            const stale = onlineProc.gen !== root._onlineGen;
            root.onlineLoading = false;
            root.aiStatus = "";
            if (root._onlineRestart) {
                root._onlineRestart = false;
                if (root.aiMode)
                    root.aiSearch(root.aiPrompt, root.aiFromCurrent);
                else
                    root.onlineSearch(true);
                return;
            }
            if (stale)
                return;
            if (onlineProc.err !== "") {
                if (onlineModel.count === 0)
                    root.onlineError = onlineProc.err === "no matches" ? "Nothing matched" : onlineProc.err;
                else if (!root.aiMode && root.onlineSource === "pixiv" && root.onlinePage < root.onlineLast)
                    root.onlineSearch(false);   // few pictures on a ranking page are landscape: try the next one
                else
                    root.onlineLast = root.onlinePage;   // ran off the end of the results
            }
            // a page that was entirely filtered out still leaves more behind it
            if (!root.aiMode && onlineProc.err === "" && onlineModel.count - 4 < coverflow.currentIndex)
                root.onlineSearch(false);
        }
    }

    // keep loading as the end of the list gets close
    function maybeLoadMore() {
        if (root.online && !root.aiMode && onlineModel.count > 0 && root.currentIndex >= onlineModel.count - 4)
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
            tagProc.run(["python3", root._scripts, "tags", "--source", root.onlineSource, "--prefix", root._tagPrefix, "--limit", "8"]);
        }
    }
    Job {
        id: tagProc
        property int gen: 0
        property string prefix: ""
        property string source: ""
        property var acc: []
        stdout: SplitParser {
            onRead: line => {
                // a run stopped for a newer prefix: its tags would land in the new list and its cache entry
                if (tagProc.stale)
                    return;
                try {
                    const o = JSON.parse(line);
                    if (o.tag)
                        tagProc.acc = tagProc.acc.concat([{ "text": o.tag, "count": o.count, "kind": o.kind, "local": false }]);
                } catch (e) {}
            }
        }
        onExited: {
            if (tagProc.stale)
                return;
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
        fetchProc.trigger = key === "rot" ? rotProc.trigger : "manual";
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
        property string trigger: "manual"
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
            root.applyWallpaper(fetchProc.savedPath, 0, false, fetchProc.trigger);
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
    // on the trial that is on screen, applying it again does nothing: the FAB (and Enter) keep it instead
    readonly property bool keepFab: root.selectedIsTrial && root.currentIsTrial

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
        return src + "|" + root.colorMode + "|" + root.schemeType + "|" + root.colorPreference + "|" + root.contrast + "|" + root.colorSpec;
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
        paletteProc.run(["python3", "-I", root._scripts, "palette", src.indexOf("http") === 0 ? "--url" : "--image", src,
            "--mode", root.colorMode, "--scheme", root.schemeType, "--prefer", root.colorPreference,
            "--contrast", String(root.contrast), "--spec", root.colorSpec, "--cache", root._cache]);
    }
    Job {
        id: paletteProc
        property string key: ""
        stdout: SplitParser {
            onRead: line => {
                // the picture before this one, stopped late: its palette must not be cached under this key
                if (paletteProc.stale)
                    return;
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

    // ---- style panel swatches: the selected picture under every colour scheme (one call, cached per scheme) ----
    property var schemePals: ({})
    readonly property string schemePalKey: root.curPalSrc !== "" ? root.curPalSrc + "|" + root.colorMode + "|" + root.colorPreference + "|" + root.contrast + "|" + root.colorSpec : ""
    onSchemePalKeyChanged: if (root.styleOpen && root.isOpen) schemePalTimer.restart()
    onStyleOpenChanged: {
        if (!root.styleOpen)
            root.dnPickingSlot = "";
        else if (root.isOpen) {
            schemePalTimer.restart();
            root.refreshWallPrefs();
        }
    }

    // ---- wallpaper daemon motion prefs (synced over IPC `wallpaper state` / `pref`) ----
    property var wallPrefs: ({ "manual": "shape", "auto": "fade", "parallax": true, "shape": "cookie9" })
    readonly property var wallKinds: [
        { "id": "shape", "label": "Shape" },
        { "id": "fade", "label": "Fade" },
        { "id": "cut", "label": "Cut" }
    ]
    readonly property var wallShapes: [
        { "id": "cookie9", "label": "Cookie" },
        { "id": "clover4", "label": "Clover" },
        { "id": "softBurst", "label": "Burst" },
        { "id": "sunny", "label": "Sunny" },
        { "id": "flower", "label": "Flower" }
    ]
    function refreshWallPrefs() {
        if (wallPrefsProc.running)
            return;
        wallPrefsProc.running = true;
    }
    function setWallPref(key, value) {
        const p = Object.assign({}, root.wallPrefs);
        p[key] = value;
        root.wallPrefs = p;
        Quickshell.execDetached(["qs", "ipc", "-p", root._wallCfg, "call", "wallpaper", "pref", String(key), String(value)]);
    }
    Process {
        id: wallPrefsProc
        command: ["qs", "ipc", "-p", root._wallCfg, "call", "wallpaper", "state"]
        stdout: StdioCollector {
            id: wallPrefsOut
        }
        onExited: (code) => {
            if (code !== 0)
                return;
            try {
                const st = JSON.parse(wallPrefsOut.text);
                if (st && st.prefs) {
                    const p = Object.assign({}, root.wallPrefs);
                    if (typeof st.prefs.manual === "string") p.manual = st.prefs.manual;
                    if (typeof st.prefs.auto === "string") p.auto = st.prefs.auto;
                    if (typeof st.prefs.parallax === "boolean") p.parallax = st.prefs.parallax;
                    if (typeof st.prefs.shape === "string") p.shape = st.prefs.shape;
                    root.wallPrefs = p;
                }
            } catch (e) {}
        }
    }
    Timer {
        id: schemePalTimer
        interval: Motion.medium2
        onTriggered: {
            const src = root.curPalSrc;
            if (src === "")
                return;
            schemePalProc.key = root.schemePalKey;
            schemePalProc.run(["python3", "-I", root._scripts, "palette", src.indexOf("http") === 0 ? "--url" : "--image", src,
                "--mode", root.colorMode, "--scheme", root.schemes.map(s => s.id).join(","), "--prefer", root.colorPreference,
                "--contrast", String(root.contrast), "--spec", root.colorSpec, "--cache", root._cache]);
        }
    }
    Job {
        id: schemePalProc
        property string key: ""
        stdout: SplitParser {
            onRead: line => {
                if (schemePalProc.stale)
                    return;
                let o;
                try { o = JSON.parse(line); } catch (e) { return; }
                if (!o.scheme || !o.palette || schemePalProc.key !== root.schemePalKey)
                    return;
                const p = Object.assign({}, root.schemePals);
                p[o.scheme] = o.palette;
                root.schemePals = p;
            }
        }
    }
    // Android's contrast levels: standard, medium, high (an older in-between value shows as the nearest)
    readonly property var contrastLevels: [{ "label": "Standard", "v": 0 }, { "label": "Medium", "v": 0.5 }, { "label": "High", "v": 1 }]
    readonly property real contrastLevel: Math.max(0, Math.min(1, Math.round(root.contrast * 2) / 2))

    // one row of the style panel's settings lists (a segmented list: surface rows, 2 px apart, large outer corners)
    component StyleRow: Rectangle {
        id: srow
        property string title
        property string hint
        property bool first: false
        property bool last: false
        default property alias trailing: trail.data
        width: parent ? parent.width : 0
        height: 64
        color: Colors.surface
        topLeftRadius: first ? Motion.shapeLarge : Motion.shapeExtraSmall
        topRightRadius: topLeftRadius
        bottomLeftRadius: last ? Motion.shapeLarge : Motion.shapeExtraSmall
        bottomRightRadius: bottomLeftRadius
        Column {
            anchors.left: parent.left
            anchors.leftMargin: 20
            anchors.right: trail.left
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            StyledText { width: parent.width; role: "bodyLarge"; color: Colors.on_surface; elide: Text.ElideRight; text: srow.title }
            StyledText { width: parent.width; visible: srow.hint !== ""; role: "bodySmall"; color: Colors.on_surface_variant; elide: Text.ElideRight; text: srow.hint }
        }
        Row {
            id: trail
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
        }
    }

    // every local wallpaper's palette for the current settings, worked out in the background after the
    // thumbs (and again after a style change). Cached on disk per picture and settings, so after the first
    // time they all arrive at once and the dots never wait.
    readonly property string palSettings: root.colorMode + "|" + root.schemeType + "|" + root.colorPreference + "|" + root.contrast + "|" + root.colorSpec
    onPalSettingsChanged: if (root.isOpen) palBatchTimer.restart()
    Timer {
        id: palBatchTimer
        interval: Motion.long2
        onTriggered: root.requestPalettes()
    }
    function requestPalettes() {
        palettesProc.settings = root.palSettings;
        palettesProc.run(["python3", "-I", root._scripts, "palettes", "--dir", root._dir,
            "--mode", root.colorMode, "--scheme", root.schemeType, "--prefer", root.colorPreference,
            "--contrast", String(root.contrast), "--spec", root.colorSpec, "--cache", root._cache]);
    }
    // lines come in bursts (every cached one at once): gather them and publish once per tick
    property var _palPending: ({})
    Job {
        id: palettesProc
        property string settings: ""
        stdout: SplitParser {
            onRead: line => {
                // lines of a run under the old settings would be filed under the new ones
                if (palettesProc.stale)
                    return;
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
            "postId": "", "source": "", "page": "", "tagsJson": "[]", "w": 0, "h": 0, "aiPick": false, "reason": "" }, o);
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

    function _m3eApplyCmd(safePath) {
        var safeGen = root._m3eGen.replace(/'/g, "'\\''");
        return "node '" + safeGen + "' '" + safePath + "' --apply --mode " + root.colorMode + " --scheme " + root.schemeType + " --contrast " + root.contrast + " --prefer " + root.colorPreference + " --spec " + root.colorSpec + " >/dev/null 2>&1 & ";
    }

    function _matugenCmd(safePath) {
        var prefFlag = root.colorPreference === "score" ? "--source-color-index 0" : ("--prefer " + root.colorPreference);
        return "(matugen image '" + safePath + "' -m " + root.colorMode + " --type " + root.schemeType + " --contrast " + root.contrast + " " + prefFlag + "; ~/.config/matugen/post-hook-scripts/cursor_matugen.sh) >/dev/null 2>&1 &";
    }

    function applyColorMode() {
        const wp = root.currentWallpaper !== "" ? root.currentWallpaper : root.selectedPath;
        if (!wp)
            return;
        var safePath = wp.replace(/'/g, "'\\''");
        applyProc.command = ["sh", "-c", root._m3eApplyCmd(safePath) + root._matugenCmd(safePath)];
        applyProc.running = false;
        applyProc.running = true;
    }

    function toggleColorPreference() {
        const next = root.colorPreference === "score" ? "lightness" : root.colorPreference === "lightness" ? "darkness" : "score";
        root.setColorPreference(next);
    }

    function setColorPreference(pref) {
        if (pref !== "score" && pref !== "darkness" && pref !== "lightness")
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
        if (!isOpen) {
            root.sortMenuOpen = false;
            root.dnPickingSlot = "";
            if (root._dnPendingSync)
                Qt.callLater(() => root.syncDayNight(false));
        }
        if (!root.isOpen)
            root.clearSuggest();
        if (root.isOpen) {
            root._dnNowMs = Date.now();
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

    // One process does both jobs so there's no race: ask what's on screen (the wallpaper daemon's shown file, or awww
    // when the daemon has handed over to it), then list the folder.
    Job {
        id: listProc
        // $1: the wallpaper being tried, listed only if its file is still there
        command: ["sh", "-c", "cat \"${XDG_RUNTIME_DIR:-/tmp}/qs-wallpaper/shown\" 2>/dev/null || awww query 2>/dev/null; echo @@@; " + root.listCmd + "; echo @@@; [ -n \"$1\" ] && [ -f \"$1\" ] && echo \"$1\"", "sh", root.currentIsTrial ? root.currentWallpaper : ""]

        stdout: StdioCollector {
            onStreamFinished: {
                // a listing stopped for a newer one: its partial list would empty the carousel for a moment,
                // and it would use up pendingFocusPath and the sort fade meant for the new one
                if (listProc.stale)
                    return;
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

                // what is on screen ("<monitor>\t<path>" from the daemon, "… currently displaying: image: <path>" from
                // awww), but only if it's one of the files in the folder, so a path reported in some other form
                // can't wipe out the remembered wallpaper
                const m = (parts[0] || "").match(/(?:currently displaying: image: |\t)(.+)/);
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
                if (m === "score" || m === "darkness" || m === "lightness") {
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
        listProc.run();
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
    property string pendingApplyTrigger: "manual"
    property string pendingApplyAt: ""

    // the shell's wallpaper daemon (its own instance, wallpaper/run.sh); awww only when it isn't running
    readonly property string _wallCfg: Quickshell.shellDir + "/wallpaper/shell.qml"

    // `back`: going back through the history, so it isn't recorded again
    // `trigger`: "manual" (picker, keys, IPC) or "auto" (rotation timer, Day/Night schedule); the daemon picks the
    // transition for it. `at`: where a shape reveal grows from: "cursor", "centre" or "X,Y" (global px)
    function executeApply(path, back, trigger, at) {
        root.currentWallpaper = path;
        root.saveCurrent(path);
        if (!back)
            root._pushHistory(path);
        var safePath = path.replace(/'/g, "'\\''");
        const t = trigger === "auto" ? "auto" : "manual";
        const spot = (at || (t === "auto" ? "centre" : "cursor")).replace(/'/g, "");

        var cmd = "qs ipc -p '" + root._wallCfg.replace(/'/g, "'\\''") + "' call wallpaper set '" + safePath + "' " + t + " '" + spot + "' >/dev/null 2>&1 || awww img '" + safePath + "' --transition-type fade --transition-fps 100 --transition-duration 2 >/dev/null 2>&1 & " + root._m3eApplyCmd(safePath) + root._matugenCmd(safePath);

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
        root.executeApply(p, root.pendingApplyBack, root.pendingApplyTrigger, root.pendingApplyAt);
    }

    // `trigger` / `at`: see executeApply (default: a manual change, revealed from the cursor)
    function applyWallpaper(path, index, back, trigger, at) {
        if (!path) return;
        root.currentWallpaper = path;
        if (root.isOpen || stage.openT > 0.001) {
            root.pendingApplyPath = path;
            root.pendingApplyBack = back === true;
            root.pendingApplyTrigger = trigger || "manual";
            root.pendingApplyAt = at || "";
            root.isOpen = false;
            applyDelayTimer.restart();
        } else {
            root.executeApply(path, back === true, trigger, at);
        }
    }

    // the hero card's centre in global px, where an Apply from the picker reveals from
    function _heroAt() {
        const p = coverflow.mapToItem(null, coverflow.width / 2, coverflow.height / 2);
        const s = panelWindow.screen;
        return Math.round(p.x + (s ? s.x : 0)) + "," + Math.round(p.y + (s ? s.y : 0));
    }

    // Enter / Apply chip: download the online post, or apply the selected file
    function applySelected() {
        if (root.activeModel.count === 0)
            return;
        if (root.isSelectedOnline)
            root.downloadOnline(root.currentIndex);
        else if (root.keepFab)
            root.keepCurrent();
        else
            root.applyWallpaper(root.selectedPath, root.currentIndex, false, "manual", root._heroAt());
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
        function dayNightState(): string {
            return JSON.stringify({
                dayNight: root.dayNight,
                period: root.dayNightPeriod,
                isDay: root.isDayPeriod,
                hasSun: root.dayNightHasSun,
                scheduleHint: root.dayNightScheduleHint,
                currentWallpaper: root.currentWallpaper,
                colorMode: root.colorMode
            });
        }
        function setDayNight(enabled: bool): void {
            root.setDayNight({ "enabled": enabled }, true);
        }
        function setDayWallpaper(path: string): void {
            root.setDayWallpaper(path);
        }
        function setNightWallpaper(path: string): void {
            root.setNightWallpaper(path);
        }
        function syncDayNight(): void {
            root.syncDayNight(true);
        }
        function ai(prompt: string): void {
            root.isOpen = true;
            if (!root.online)
                root.setOnline(true);
            if ((prompt || "").trim() === "")
                root.aiLikeCurrent();
            else
                root.aiSearch(prompt);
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
            Item {
                id: headerWrap
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.topMargin: 28 - (1 - stage.openT) * 16
                anchors.leftMargin: 36
                implicitWidth: Math.min(headerRow.implicitWidth + 28, parent.width - 72)
                implicitHeight: 68
                width: implicitWidth
                height: implicitHeight
                opacity: stage.openT

                Elevation { anchors.fill: headerPill; radius: headerPill.radius; level: 3 }
                Rectangle {
                    id: headerPill
                    anchors.fill: parent
                    radius: Motion.shapeFull
                    color: Colors.surface_container_high
                    MouseArea { anchors.fill: parent }

                    Row {
                        id: headerRow
                        anchors.verticalCenter: parent.verticalCenter
                        x: 10
                        spacing: 12

                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "close"
                            style: "tonal"
                            size: "s"
                            onClicked: root.isOpen = false
                            Tooltip { text: "Close"; keys: "Esc"; below: true }
                        }
                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 44
                            height: 44
                            MorphShape {
                                anchors.fill: parent
                                shape: root.selShape
                                fromShape: root.selFrom
                                morph: root.selMorph
                                color: Colors.primary_container
                            }
                            Icon {
                                anchors.centerIn: parent
                                name: "wallpaper"
                                size: 20
                                color: Colors.on_primary_container
                            }
                        }
                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 0
                            StyledText {
                                role: "titleLarge"
                                emphasized: true
                                preset: "editorial"
                                color: Colors.on_surface
                                text: "Wallpaper & style"
                            }
                            StyledText {
                                role: "labelMedium"
                                color: Colors.on_surface_variant
                                text: "Colors follow your wallpaper"
                            }
                        }
                        InfoPill {
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.colorMode === "dark" ? "Dark" : "Light"
                            container: Colors.secondary_container
                            content: Colors.on_secondary_container
                        }
                    }
                }
            }

            // ---- toolbar: local / online, and in online mode the source, sort, search and saved queries ----
            ColumnLayout {
                id: toolbar
                anchors.top: parent.top
                anchors.topMargin: 112 - (1 - stage.openT) * 16
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.max(200, toolPill.implicitWidth)
                spacing: 0
                opacity: stage.openT

                // two floating toolbars (docs/m3e/layout.md): the Local · Online mode switch on its own, then the
                // search (online) and the sort button, which opens the sort menu (online: source and sort)
                Row {
                    id: toolPill
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 8

                    Toolbar {
                        anchors.verticalCenter: parent.verticalCenter
                        elevation: 3
                        shown: root.isOpen
                        ToolbarModes {
                            anchors.verticalCenter: parent.verticalCenter
                            current: root._modeTarget ? "online" : "local"
                            modes: [{ key: "local", text: "Local", icon: "image" }, { key: "online", text: "Online", icon: "public" }]
                            onPicked: k => root.setOnline(k === "online")
                        }
                    }

                    Toolbar {
                        anchors.verticalCenter: parent.verticalCenter
                        elevation: 3
                        shown: root.isOpen
                        spacing: 0
                        Collapse {
                            horizontal: true
                            frameSpring: true
                            open: root.online
                            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                            Item {
                                implicitWidth: aiBtn.implicitWidth + 6
                                implicitHeight: 40
                                Button {
                                    id: aiBtn
                                    anchors.verticalCenter: parent.verticalCenter
                                    icon: "auto_awesome"
                                    text: "Ask AI"
                                    size: "s"
                                    style: "tonal"
                                    checkable: true
                                    checked: root.aiMode
                                    onClicked: root.setAiMode(!root.aiMode)
                                    Tooltip { text: root.aiMode ? "Exit AI curation" : "AI curation"; keys: "A"; below: true }
                                }
                            }
                        }
                        Collapse {
                            horizontal: true
                            frameSpring: true
                            open: root.online && (root.aiMode || root.onlineSource !== "pixiv")
                            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                            Item {
                                implicitWidth: searchField.implicitWidth + 4
                                implicitHeight: 40
                                SpringValue {
                                    id: searchW
                                    target: root.aiMode ? (searchField.focused ? 440 : 380) : (searchField.focused ? 360 : 300)
                                    stiffness: 500
                                    ratio: 0.85
                                    epsilon: 0.5
                                    Component.onCompleted: value = target
                                }
                                TextField {
                                    id: searchField
                                    compact: true
                                    key: "/"
                                    implicitWidth: searchW.value
                                    label: root.aiMode ? "Describe the vibe you want…" : "Search tags"
                                    leadingIcon: root.aiMode ? "auto_awesome" : "search"
                                    onCleared: {
                                        if (root.aiMode) {
                                            root.aiPrompt = "";
                                            root.aiFromCurrent = false;
                                            root.onlineError = "";
                                        } else {
                                            root.setQuery("");
                                        }
                                    }
                                    Component.onCompleted: text = root.onlineQuery
                                    onEdited: t => {
                                        if (!root.aiMode)
                                            root.suggestFor(t);
                                    }
                                    onAccepted: t => {
                                        if (root.aiMode) {
                                            root.aiSearch(t);
                                        } else if (root.suggestIndex >= 0) {
                                            root.pickSuggestion(root.suggestIndex);
                                        } else {
                                            root.setQuery(t);
                                        }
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
                        }
                        Collapse {
                            horizontal: true
                            frameSpring: true
                            open: root.online && root.aiMode && root.currentWallpaper !== ""
                            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                            IconButton {
                                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                icon: "wallpaper"
                                checkable: true
                                checked: root.aiFromCurrent
                                style: checked ? "tonal" : "standard"
                                checkedRadius: height / 2
                                onClicked: root.aiLikeCurrent()
                                Tooltip { text: "Recommend similar"; below: true }
                            }
                        }
                        Collapse {
                            horizontal: true
                            frameSpring: true
                            open: root.online && root.aiMode && (root.aiPrompt !== "" || root.aiFromCurrent) && !root.onlineLoading
                            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                            IconButton {
                                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                icon: "refresh"
                                style: "standard"
                                onClicked: root.aiReroll()
                                Tooltip { text: "Pick a fresh batch"; below: true }
                            }
                        }
                        Collapse {
                            horizontal: true
                            frameSpring: true
                            open: !root.online || !root.aiMode
                            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                            IconButton {
                                id: sortButton
                                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                icon: "sort"
                                checkable: true
                                checked: root.sortMenuOpen
                                style: checked ? "tonal" : "standard"
                                checkedRadius: height / 2
                                onClicked: root.openSortMenu(sortButton)
                                Tooltip { text: root.online ? "Source and sort" : "Sort"; below: true }
                            }
                        }
                    }
                }

                // AI mood starter chips when Ask AI is open without a prompt yet
                Collapse {
                    frameSpring: true
                    open: root.online && root.aiMode && root.aiPrompt === "" && !root.aiFromCurrent
                    gap: 4
                    Flow {
                        spacing: 8
                        Chip {
                            visible: root.currentWallpaper !== ""
                            kind: "suggestion"
                            icon: "wallpaper"
                            text: "Like current wallpaper"
                            onClicked: root.aiLikeCurrent()
                            Appear { frameSpring: true }
                        }
                        Repeater {
                            model: root.aiStarters
                            delegate: Chip {
                                id: aiChip
                                required property string modelData
                                kind: "suggestion"
                                icon: "auto_awesome"
                                text: aiChip.modelData
                                onClicked: root.aiSearch(aiChip.modelData)
                                Appear { frameSpring: true }
                            }
                        }
                    }
                }

                // saved searches, the current one to save, and blocked tags
                Collapse {
                    frameSpring: true
                    open: root.online && !root.aiMode && root.onlineSource !== "pixiv"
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
                                Appear { frameSpring: true }
                            }
                        }
                        Collapse {
                            horizontal: true
                            frameSpring: true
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
                                Appear { frameSpring: true }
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
                        enabled: root.isOpen && !root.styleOpen && coverflow.count > 0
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
                        case Qt.Key_A:
                            if (!event.isAutoRepeat && root.online)
                                root.setAiMode(!root.aiMode);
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
                            if (root.sortMenuOpen)
                                root.sortMenuOpen = false;
                            else if (root.dnPickingSlot !== "")
                                root.dnPickingSlot = "";
                            else if (root.styleOpen)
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
                        enabled: root.isOpen && !root.styleOpen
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
                Item {
                    anchors.centerIn: parent
                    implicitWidth: emptyCol.implicitWidth + 48
                    implicitHeight: emptyCol.implicitHeight + 36
                    width: implicitWidth
                    height: implicitHeight
                    opacity: root.activeModel.count === 0 ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { Fade {} }

                    Elevation { anchors.fill: emptyCard; radius: emptyCard.radius; level: 2 }
                    Rectangle {
                        id: emptyCard
                        anchors.fill: parent
                        radius: Motion.shapeExtraLarge
                        color: Colors.surface_container_high
                    }
                    Column {
                        id: emptyCol
                        anchors.centerIn: parent
                        spacing: 14
                        // M3E: > 5 s AI query uses indeterminate WavyRing; fast < 5 s online search uses LoadingIndicator
                        Item {
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 56
                            height: 56
                            opacity: root.online && root.onlineLoading ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { Fade {} }

                            WavyRing {
                                anchors.fill: parent
                                thickness: 5
                                amplitude: 2.2
                                waves: 0
                                indeterminate: true
                                waving: visible && root.online && root.onlineLoading
                                visible: root.aiMode
                            }
                            LoadingIndicator {
                                anchors.centerIn: parent
                                contained: true
                                visible: !root.aiMode
                                running: visible && root.online && root.onlineLoading
                            }
                        }
                        SwapText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            role: "titleMedium"
                            emphasized: true
                            color: Colors.on_surface
                            value: !root.online ? "No wallpapers found in " + root.wallpaperDir.replace("$HOME", "~")
                                : root.onlineLoading ? (root.aiMode ? (root.aiStatus !== "" ? root.aiStatus : "Asking Gemini…") : "Searching " + root.sourceName(root.onlineSource) + "…")
                                : root.onlineError !== "" ? root.onlineError + " \u00b7 try another search"
                                : root.aiMode ? "Describe the vibe you want above" : ""
                        }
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

                    // name + position: a counter badge that morphs with the selection
                    Item {
                        anchors.verticalCenter: parent.verticalCenter
                        height: 64
                        SpringValue {
                            id: nameW
                            target: nameRow.implicitWidth + 28
                            stiffness: 500
                            ratio: 0.85
                            epsilon: 0.5
                            instant: root.snapNav
                            Component.onCompleted: value = target
                        }
                        width: nameW.value

                        Elevation { anchors.fill: namePill; radius: namePill.radius; level: 3 }
                        Rectangle {
                            id: namePill
                            anchors.fill: parent
                            radius: Motion.shapeFull
                            color: Colors.surface_container_high
                            // the width springs after the name: content pinned to the left pad and clipped, so a
                            // longer name is revealed instead of spilling over both ends (docs/m3e/README.md)
                            clip: true
                            MouseArea { anchors.fill: parent }

                            Row {
                                id: nameRow
                                anchors.verticalCenter: parent.verticalCenter
                                x: 10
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
                                        color: Colors.primary
                                    }
                                    RollingDigits {
                                        anchors.centerIn: parent
                                        text: String(root.currentIndex + 1)
                                        role: "titleLarge"
                                        preset: "clock"
                                        color: Colors.on_primary
                                    }
                                }
                                Column {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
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
                                    Row {
                                        spacing: 8
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "labelMedium"
                                            color: Colors.on_surface_variant
                                            text: "of " + root.activeModel.count + (root.online && root.onlinePage < root.onlineLast ? "+" : "")
                                        }
                                        InfoPill {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: root.curEntry !== null && root.curEntry.aiPick === true
                                            text: "Gemini pick"
                                            container: Colors.tertiary_container
                                            content: Colors.on_tertiary_container
                                        }
                                        InfoPill {
                                            anchors.verticalCenter: parent.verticalCenter
                                            visible: root.curEntry !== null && ((root.curEntry.w > 0 && root.curEntry.h > 0) || root.selectedIsTrial || root.isSelectedOnline)
                                            text: root.curEntry && root.curEntry.w > 0 && root.curEntry.h > 0
                                                ? root.curEntry.w + "×" + root.curEntry.h
                                                : root.selectedIsTrial ? "Trial"
                                                : (root.curEntry && root.isSelectedOnline) ? root.sourceName(root.curEntry.source) : ""
                                            container: root.selectedIsTrial ? Colors.tertiary_container : Colors.secondary_container
                                            content: root.selectedIsTrial ? Colors.on_tertiary_container : Colors.on_secondary_container
                                        }
                                    }
                                }
                            }
                        }
                    }

                }

                // tags of the selected post: click to search for one, the block icon to leave it out
                Collapse {
                    anchors.horizontalCenter: parent.horizontalCenter
                    frameSpring: true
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
                                    Appear { frameSpring: true; delay: tagChip.index * 30 }
                                }
                            }
                        }
                    }
                }

                // the actions as an M3E floating toolbar (docs/m3e/layout.md "Toolbar + FAB"): icon buttons for this
                // wallpaper (they open and close as they apply), then Style; Apply leaves the toolbar as the FAB
                // beside it. Every button names itself and its key in a tooltip.
                Item {
                    id: actionBar
                    anchors.horizontalCenter: parent.horizontalCenter
                    implicitWidth: barRow.implicitWidth
                    implicitHeight: 80 + 16

                    readonly property bool hasWall: !root.online && root.selectedPath !== "" && !root.selectedIsTrial
                    readonly property bool canRemove: root.selectedIsTrial && root.currentIsTrial && root.history.length > 1
                    // Keep lives in the FAB while the trial is selected
                    readonly property bool showKeep: root.currentIsTrial && !root.keepFab

                    Row {
                        id: barRow
                        y: 16
                        height: 80
                        spacing: 8

                        Toolbar {
                            id: bar
                            anchors.verticalCenter: parent.verticalCenter
                            withFab: true
                            elevation: 3
                            shown: root.isOpen
                            // the contextual buttons open and close with their own gap, so the row's spacing can't snap
                            spacing: 0

                            Collapse {
                                horizontal: true
                                frameSpring: true
                                open: root.isSelectedOnline
                                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                IconButton {
                                    icon: "visibility_off"
                                    onClicked: root.dismissOnline(root.currentIndex)
                                    Tooltip { text: "Hide this post"; keys: "Del" }
                                }
                            }
                            Collapse {
                                horizontal: true
                                frameSpring: true
                                open: actionBar.hasWall
                                gap: root.isSelectedOnline ? 4 : 0
                                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                IconButton {
                                    icon: "star"
                                    checkable: true
                                    checked: root.isFavorite(root.selectedPath)
                                    style: checked ? "tonal" : "standard"
                                    checkedRadius: height / 2
                                    onClicked: root.toggleFavorite(root.selectedPath)
                                    Tooltip { text: parent.checked ? "Unstar" : "Star"; keys: "F" }
                                }
                            }
                            Collapse {
                                horizontal: true
                                frameSpring: true
                                open: actionBar.hasWall
                                gap: 4
                                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                IconButton {
                                    icon: "delete"
                                    onClicked: root.deleteSelected()
                                    Tooltip { text: "Delete"; keys: "Del" }
                                }
                            }
                            Collapse {
                                horizontal: true
                                frameSpring: true
                                open: actionBar.showKeep
                                gap: actionBar.hasWall || root.isSelectedOnline ? 4 : 0
                                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                IconButton {
                                    icon: "bookmark"
                                    onClicked: root.keepCurrent()
                                    Tooltip { text: "Keep in library"; keys: "K" }
                                }
                            }
                            Collapse {
                                horizontal: true
                                frameSpring: true
                                open: actionBar.canRemove
                                gap: actionBar.hasWall || root.isSelectedOnline || actionBar.showKeep ? 4 : 0
                                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                IconButton {
                                    icon: "close"
                                    onClicked: root.removeTrial()
                                    Tooltip { text: "Remove trial"; keys: "Del" }
                                }
                            }
                            Collapse {
                                horizontal: true
                                frameSpring: true
                                open: root.history.length > 1
                                gap: actionBar.hasWall || root.isSelectedOnline || actionBar.showKeep || actionBar.canRemove ? 4 : 0
                                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                IconButton {
                                    icon: "undo"
                                    onClicked: root.previousWallpaper()
                                    Tooltip { text: "Previous wallpaper"; keys: "⌫" }
                                }
                            }
                            // the group and Style are split by space, never a divider; the space goes with the group
                            Collapse {
                                horizontal: true
                                frameSpring: true
                                open: actionBar.hasWall || root.isSelectedOnline || actionBar.showKeep || actionBar.canRemove || root.history.length > 1
                                Item { implicitWidth: 12; implicitHeight: 1 }
                            }
                            IconButton {
                                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                icon: root.colorMode === "dark" ? "dark_mode" : "light_mode"
                                checkable: true
                                checked: root.colorMode === "light"
                                style: checked ? "tonal" : "standard"
                                checkedRadius: height / 2
                                onClicked: root.toggleColorMode()
                                Tooltip { text: root.colorMode === "dark" ? "Light theme" : "Dark theme"; keys: "M" }
                            }
                            Item { implicitWidth: 4; implicitHeight: 1 }
                            IconButton {
                                anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                icon: "palette"
                                checkable: true
                                checked: root.styleOpen
                                style: checked ? "tonal" : "standard"
                                checkedRadius: height / 2
                                onClicked: root.styleOpen = !root.styleOpen
                                Tooltip { text: "Style"; keys: "S" }
                            }
                        }

                        Fab {
                            anchors.verticalCenter: parent.verticalCenter
                            shown: root.isOpen
                            icon: root.isSelectedOnline ? "download" : root.keepFab ? "bookmark" : "check"
                            // tertiary, like the trial's own badge and "Trying" pill
                            role: root.keepFab ? "tertiary" : "primary"
                            onClicked: root.applySelected()
                            Tooltip { text: root.isSelectedOnline ? "Try this one" : root.keepFab ? "Keep in library" : "Apply"; keys: "↵" }
                        }
                    }
                }
            }

            // ---- tag suggestions (above everything, under the search field) ----
            // an M3E menu: one vertical connected group on an extra-large surface_container_high card
            Item {
                id: sugPanel
                readonly property bool shown: root.suggestions.length > 0 && root.online
                SpringValue {
                    id: sugYSpring
                    target: root.sugY + (sugPanel.shown ? 0 : -6)
                    stiffness: 600
                    ratio: 0.85
                    epsilon: 0.5
                    Component.onCompleted: value = target
                }
                SpringValue {
                    id: sugScaleSpring
                    target: sugPanel.shown ? 1 : 0.95
                    stiffness: 700
                    ratio: 0.8
                    epsilon: 0.002
                    Component.onCompleted: value = target
                }
                SpringValue {
                    id: sugHSpring
                    target: sugCol.implicitHeight + 16
                    stiffness: 550
                    ratio: 0.85
                    epsilon: 0.5
                    Component.onCompleted: value = target
                }
                x: root.sugX
                y: sugYSpring.value
                width: Math.max(300, searchField.width)
                height: sugHSpring.value
                transformOrigin: Item.Top
                opacity: shown ? 1 : 0
                scale: sugScaleSpring.value
                visible: opacity > 0.01
                Behavior on opacity { Fade {} }

                Elevation { anchors.fill: sugBg; radius: sugBg.radius; level: 3 }
                Rectangle {
                    id: sugBg
                    anchors.fill: parent
                    radius: Motion.shapeExtraLarge
                    color: Colors.surface_container_high
                    clip: true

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
                                innerRadius: picked ? height / 2 : pressed ? Motion.shapeSmall : hovered ? Motion.shapeMedium : Motion.shapeExtraSmall
                                color: picked ? Colors.secondary_container : "transparent"
                                contentColor: picked ? Colors.on_secondary_container : Colors.on_surface
                                icon: sugRow.modelData.local ? (sugRow.modelData.kind === "saved" ? "push_pin" : "history") : ""
                                text: sugRow.modelData.text.replace(/_/g, " ")
                                Appear { frameSpring: true; delay: Math.min(sugRow.index * Motion.short1 / 2, Motion.short4) }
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
            }

            // a press anywhere outside the open Style panel only closes it (the sort menu's pattern)
            MouseArea {
                anchors.fill: parent
                enabled: root.styleOpen && root.isOpen
                acceptedButtons: Qt.AllButtons
                onPressed: root.styleOpen = false
            }

            // ---- style: colour scheme swatches, then the theme and rotation settings as segmented lists ----
            // (Android 16's Wallpaper & style colours page and Settings rows; docs/m3e/foundations.md shell rules:
            // a popup is surface_container, its list rows surface)
            Item {
                id: stylePanel
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 40
                width: Math.min(parent.width - 80, 1232)
                height: styleCol.implicitHeight + 32
                SpringValue {
                    id: styleT
                    target: root.styleOpen && root.isOpen ? 1 : 0
                    stiffness: root.styleOpen ? 420 : 800
                    ratio: root.styleOpen ? 0.8 : 0.95
                    epsilon: 0.002
                    Component.onCompleted: value = target
                }
                readonly property real t: styleT.value
                opacity: Math.max(0, Math.min(1, t))
                visible: opacity > 0.01
                scale: 0.9 + 0.1 * Math.max(0, t)
                transform: Translate { y: (1 - stylePanel.t) * 24 }

                Elevation { anchors.fill: styleBg; radius: styleBg.radius; level: 3 }
                Rectangle {
                    id: styleBg
                    anchors.fill: parent
                    radius: Motion.shapeExtraLarge
                    color: Colors.surface_container
                    // clicks and wheel events inside the panel stay in the panel
                    MouseArea {
                        anchors.fill: parent
                        onWheel: wheel => wheel.accepted = true
                    }
                }

                Column {
                    id: styleCol
                    x: 16
                    y: 16
                    width: parent.width - 32
                    spacing: 0

                    // the app bar: leading close, title, live Day & Night pill when active
                    Row {
                        height: 56
                        spacing: 10
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "close"
                            onClicked: root.styleOpen = false
                            Tooltip { text: "Close"; keys: "S" }
                        }
                        StyledText { anchors.verticalCenter: parent.verticalCenter; role: "titleLarge"; emphasized: true; preset: "editorial"; color: Colors.on_surface; text: "Style" }
                        InfoPill {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: root.dayNight.enabled
                            text: root.isDayPeriod ? "Day active" : "Night active"
                            container: root.isDayPeriod ? Colors.tertiary_container : Colors.primary_container
                            content: root.isDayPeriod ? Colors.on_tertiary_container : Colors.on_primary_container
                        }
                    }

                    StyledText { x: 20; topPadding: 8; bottomPadding: 12; role: "titleSmall"; emphasized: true; color: Colors.primary; text: "Colors" }

                    // one swatch per scheme: the picture's primary on top, secondary and tertiary below; the
                    // picked one sits on a scalloped secondary_container shape that springs in
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 0
                        Repeater {
                            model: root.schemes
                            delegate: Item {
                                id: sw
                                required property var modelData
                                required property int index
                                readonly property bool picked: root.schemeType === sw.modelData.id
                                readonly property var pal: root.schemePals[sw.modelData.id]
                                width: 78
                                height: 104

                                SpringValue {
                                    id: pick
                                    target: sw.picked ? 1 : 0
                                    stiffness: 800
                                    ratio: 0.6
                                    epsilon: 0.002
                                    Component.onCompleted: value = target
                                }
                                MorphShape {
                                    x: (sw.width - 68) / 2
                                    y: 2
                                    width: 68
                                    height: 68
                                    shape: "cookie9"
                                    fromShape: "cookie9"
                                    color: Colors.secondary_container
                                    opacity: Math.min(1, pick.value)
                                    scale: 0.7 + 0.3 * pick.value
                                    spin: (1 - pick.value) * -30
                                }
                                Clickable {
                                    id: swBtn
                                    x: (sw.width - 56) / 2
                                    y: 8
                                    width: 56
                                    height: 56
                                    restRadius: width / 2
                                    scale: 1 - 0.14 * pick.value
                                    onClicked: root.setScheme(sw.modelData.id)
                                    Tooltip { text: sw.modelData.label }
                                    Canvas {
                                        id: swCanvas
                                        anchors.fill: parent
                                        opacity: sw.pal ? 1 : 0
                                        Behavior on opacity { Fade {} }
                                        readonly property var pal: sw.pal
                                        onPalChanged: requestPaint()
                                        onPaint: {
                                            const c = getContext("2d");
                                            c.reset();
                                            if (!pal)
                                                return;
                                            const r = width / 2;
                                            const seg = (a0, a1, col) => {
                                                c.beginPath();
                                                c.moveTo(r, r);
                                                c.arc(r, r, r, a0, a1, false);
                                                c.closePath();
                                                c.fillStyle = col;
                                                c.fill();
                                            };
                                            seg(Math.PI, 2 * Math.PI, pal.primary);
                                            seg(Math.PI / 2, Math.PI, pal.secondary);
                                            seg(0, Math.PI / 2, pal.tertiary);
                                        }
                                    }
                                    // still working it out: a quiet disc in its place
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: width / 2
                                        color: Colors.surface_container_highest
                                        opacity: sw.pal ? 0 : 1
                                        Behavior on opacity { Fade {} }
                                    }
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "check"
                                        size: 24
                                        color: sw.pal && sw.pal.on_primary ? sw.pal.on_primary : Colors.on_primary
                                        opacity: pick.value
                                        scale: 0.5 + 0.5 * pick.value
                                        visible: opacity > 0.01
                                        Rectangle {
                                            z: -1
                                            anchors.centerIn: parent
                                            width: 28
                                            height: 28
                                            radius: Motion.shapeFull
                                            color: sw.pal ? sw.pal.primary : Colors.primary
                                        }
                                    }
                                }
                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    y: 78
                                    width: parent.width - 4
                                    horizontalAlignment: Text.AlignHCenter
                                    role: "labelMedium"
                                    elide: Text.ElideRight
                                    color: sw.picked ? Colors.on_surface : Colors.on_surface_variant
                                    Behavior on color { ColorFade {} }
                                    text: sw.modelData.label
                                }
                            }
                        }
                    }

                    // the theme and rotation lists side by side, so the panel stays low over the carousel
                    Row {
                        id: styleLists
                        width: parent.width
                        spacing: 16
                        Column {
                            width: (styleLists.width - 16) / 2
                            StyledText { x: 20; topPadding: 16; bottomPadding: 12; role: "titleSmall"; emphasized: true; color: Colors.primary; text: "Theme" }
                            Column {
                                width: parent.width
                                spacing: 2
                                StyleRow {
                                    first: true
                                    title: "Dark theme"
                                    hint: "Press D to switch"
                                    Switch {
                                        anchors.verticalCenter: parent.verticalCenter
                                        checked: root.colorMode === "dark"
                                        onToggled: root.toggleColorMode()
                                    }
                                }
                                StyleRow {
                                    title: "Colors from"
                                    hint: "Auto matches Android · X"
                                    ConnectedButton { anchors.verticalCenter: parent.verticalCenter; position: "first"; implicitHeight: 40; icon: "auto_awesome"; text: "Auto"; selected: root.colorPreference === "score"; onClicked: root.setColorPreference("score") }
                                    ConnectedButton { anchors.verticalCenter: parent.verticalCenter; position: "middle"; implicitHeight: 40; icon: "light_mode"; text: "Light"; selected: root.colorPreference === "lightness"; onClicked: root.setColorPreference("lightness") }
                                    ConnectedButton { anchors.verticalCenter: parent.verticalCenter; position: "last"; implicitHeight: 40; icon: "dark_mode"; text: "Dark"; selected: root.colorPreference === "darkness"; onClicked: root.setColorPreference("darkness") }
                                }
                                StyleRow {
                                    title: "Contrast"
                                    Repeater {
                                        model: root.contrastLevels
                                        delegate: ConnectedButton {
                                            required property var modelData
                                            required property int index
                                            anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                            implicitHeight: 40
                                            position: index === 0 ? "first" : index === root.contrastLevels.length - 1 ? "last" : "middle"
                                            text: modelData.label
                                            selected: root.contrastLevel === modelData.v
                                            onClicked: root.setContrast(modelData.v)
                                        }
                                    }
                                }
                                StyleRow {
                                    last: true
                                    title: "Color spec"
                                    hint: "Quickshell palette · 2025 is Android 16 M3E"
                                    ConnectedButton { anchors.verticalCenter: parent.verticalCenter; position: "first"; implicitHeight: 40; text: "2025"; selected: root.colorSpec === "2025"; onClicked: root.setColorSpec("2025") }
                                    ConnectedButton { anchors.verticalCenter: parent.verticalCenter; position: "last"; implicitHeight: 40; text: "2021"; selected: root.colorSpec === "2021"; onClicked: root.setColorSpec("2021") }
                                }
                            }
                        }
                        Column {
                            width: (styleLists.width - 16) / 2
                            StyledText { x: 20; topPadding: 16; bottomPadding: 12; role: "titleSmall"; emphasized: true; color: Colors.primary; text: root.dayNight.enabled ? "Rotation · paused by Day & Night" : "Rotation" }
                            Column {
                            width: parent.width
                            spacing: 2
                            opacity: root.dayNight.enabled ? 0.55 : 1
                            Behavior on opacity { Fade {} }
                            StyleRow {
                                first: true
                                title: "Change wallpaper"
                                Repeater {
                                    model: root.rotationSteps
                                    delegate: ConnectedButton {
                                        required property var modelData
                                        required property int index
                                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                        implicitHeight: 40
                                        position: index === 0 ? "first" : index === root.rotationSteps.length - 1 ? "last" : "middle"
                                        text: modelData.label
                                        selected: root.rotation.every === modelData.ms
                                        onClicked: root.setRotation({ "every": modelData.ms })
                                    }
                                }
                            }
                            StyleRow {
                                title: "From"
                                Repeater {
                                    model: root.rotationSources
                                    delegate: ConnectedButton {
                                        required property var modelData
                                        required property int index
                                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                        implicitHeight: 40
                                        position: index === 0 ? "first" : index === root.rotationSources.length - 1 ? "last" : "middle"
                                        text: modelData.label
                                        selected: root.rotation.source === modelData.id
                                        onClicked: root.setRotation({ "source": modelData.id })
                                    }
                                }
                            }
                            StyleRow {
                                last: true
                                title: "Rotate now"
                                hint: "The next wallpaper from that source"
                                IconButton {
                                    anchors.verticalCenter: parent.verticalCenter
                                    icon: "sync"
                                    style: "tonal"
                                    onClicked: root.rotateNow()
                                    Tooltip { text: "Rotate now" }
                                }
                            }
                            }
                        }
                    }

                    // ---- Day & Night wallpaper pair + schedule ----
                    Row {
                        width: parent.width
                        topPadding: 16
                        bottomPadding: 12
                        leftPadding: 20
                        spacing: 10
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleSmall"
                            emphasized: true
                            color: Colors.primary
                            text: "Day & Night"
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "bodySmall"
                            color: Colors.on_surface_variant
                            text: root.dayNightScheduleHint
                        }
                    }

                    Row {
                        id: dnCols
                        width: parent.width
                        spacing: 16

                        // Left half: Day & Night full-bleed preview slot cards
                        Row {
                            id: dnPairRow
                            width: (dnCols.width - 16) / 2
                            spacing: 10
                            Repeater {
                                model: [
                                    { "id": "day", "label": "Day", "icon": "sunny", "shape": "sunny", "activeShape": "sunny" },
                                    { "id": "night", "label": "Night", "icon": "bedtime", "shape": "circle", "activeShape": "cookie9" }
                                ]
                                delegate: ClippingRectangle {
                                    id: dnSlot
                                    required property var modelData
                                    readonly property bool isDaySlot: modelData.id === "day"
                                    readonly property string slotPath: isDaySlot ? root.dayNight.dayPath : root.dayNight.nightPath
                                    readonly property bool hasWp: slotPath !== ""
                                    readonly property bool isActivePeriod: root.dayNight.enabled && (isDaySlot === root.isDayPeriod)
                                    readonly property bool isPicking: root.dnPickingSlot === modelData.id
                                    readonly property color slotAccent: isDaySlot ? Colors.tertiary : Colors.primary
                                    readonly property color slotOnAccent: isDaySlot ? Colors.on_tertiary : Colors.on_primary

                                    width: (dnPairRow.width - 10) / 2
                                    height: 196
                                    radius: isActivePeriod || isPicking ? Motion.shapeExtraLarge : Motion.shapeLarge
                                    Behavior on radius { NumberAnimation { duration: Motion.short4; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveFastSpatial } }
                                    color: Colors.surface

                                    SpringValue {
                                        id: slotHoverSv
                                        target: slotMouse.containsMouse || dnSlot.isPicking ? 1 : 0
                                        stiffness: 600
                                        ratio: 0.78
                                        epsilon: 0.002
                                    }

                                    // Full-bleed thumbnail with subtle zoom on hover/pick
                                    Image {
                                        anchors.fill: parent
                                        source: dnSlot.hasWp ? root.localSrc(dnSlot.slotPath) : ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        smooth: true
                                        sourceSize: Qt.size(480, 320)
                                        visible: dnSlot.hasWp
                                        scale: 1 + 0.05 * slotHoverSv.value
                                    }

                                    // Flat tinted scrim over artwork for readable white text
                                    Rectangle {
                                        anchors.fill: parent
                                        visible: dnSlot.hasWp
                                        color: dnSlot.isPicking
                                            ? Qt.tint(Qt.alpha(Colors.scrim, 0.52), Qt.alpha(dnSlot.slotAccent, 0.24))
                                            : Qt.alpha(Colors.scrim, 0.44)
                                        Behavior on color { ColorFade {} }
                                    }

                                    // Empty state glyph
                                    Icon {
                                        anchors.centerIn: parent
                                        visible: !dnSlot.hasWp
                                        name: dnSlot.modelData.icon
                                        size: 40
                                        filled: true
                                        color: Qt.alpha(Colors.on_surface_variant, 0.32)
                                    }

                                    StateLayer {
                                        hovered: slotMouse.containsMouse
                                        pressed: slotMouse.pressed
                                        color: dnSlot.hasWp ? "#FFFFFF" : Colors.on_surface
                                    }

                                    MouseArea {
                                        id: slotMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.dnPickingSlot = dnSlot.isPicking ? "" : dnSlot.modelData.id
                                    }

                                    // Top row: shape medallion + title + live/picking status pill
                                    Row {
                                        anchors.top: parent.top
                                        anchors.left: parent.left
                                        anchors.margins: 12
                                        spacing: 8

                                        ShapeBadge {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 30
                                            height: 30
                                            shapeRest: dnSlot.modelData.shape
                                            shapeActive: dnSlot.modelData.activeShape
                                            active: dnSlot.isActivePeriod || dnSlot.isPicking
                                            ownHover: false
                                            calmRest: false
                                            color: dnSlot.slotAccent
                                            Icon {
                                                anchors.centerIn: parent
                                                name: dnSlot.modelData.icon
                                                size: 16
                                                filled: true
                                                color: dnSlot.slotOnAccent
                                            }
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "titleMedium"
                                            emphasized: true
                                            color: dnSlot.hasWp ? "#FFFFFF" : Colors.on_surface
                                            text: dnSlot.modelData.label
                                        }
                                    }

                                    InfoPill {
                                        anchors.top: parent.top
                                        anchors.right: parent.right
                                        anchors.margins: 12
                                        visible: dnSlot.isPicking || dnSlot.isActivePeriod
                                        text: dnSlot.isPicking ? "Picking" : "Now"
                                        container: dnSlot.slotAccent
                                        content: dnSlot.slotOnAccent
                                    }

                                    // Bottom bar: filename + quick "Use selected" icon button
                                    Row {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        anchors.margins: 12
                                        spacing: 6

                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - (useSelBtn.visible ? 38 : 0) - (clearSlotBtn.visible ? 38 : 0)
                                            role: "labelMedium"
                                            elide: Text.ElideRight
                                            color: dnSlot.hasWp ? Qt.alpha("#FFFFFF", 0.92) : Colors.on_surface_variant
                                            text: dnSlot.hasWp ? root.baseName(dnSlot.slotPath) : "Tap to choose"
                                        }
                                        IconButton {
                                            id: clearSlotBtn
                                            anchors.verticalCenter: parent.verticalCenter
                                            size: "xs"
                                            visible: dnSlot.hasWp
                                            icon: "delete"
                                            color: Qt.alpha(Colors.scrim, 0.48)
                                            contentColor: "#FFFFFF"
                                            onClicked: {
                                                if (dnSlot.isDaySlot)
                                                    root.setDayWallpaper("");
                                                else
                                                    root.setNightWallpaper("");
                                            }
                                            Tooltip { text: "Clear " + dnSlot.modelData.label }
                                        }
                                        IconButton {
                                            id: useSelBtn
                                            anchors.verticalCenter: parent.verticalCenter
                                            size: "xs"
                                            visible: !root.online && root.selectedPath !== ""
                                            icon: "wallpaper"
                                            color: dnSlot.hasWp ? Qt.alpha(Colors.scrim, 0.48) : Colors.surface_container_high
                                            contentColor: dnSlot.hasWp ? "#FFFFFF" : Colors.on_surface
                                            onClicked: {
                                                if (dnSlot.isDaySlot)
                                                    root.setDayWallpaper(root.selectedPath);
                                                else
                                                    root.setNightWallpaper(root.selectedPath);
                                            }
                                            Tooltip { text: "Use selected for " + dnSlot.modelData.label }
                                        }
                                    }
                                }
                            }
                        }

                        // Right half: Auto Day & Night switch, Theme sync switch, Schedule selector + Custom hours
                        Column {
                            width: (dnCols.width - 16) / 2
                            spacing: 2

                            StyleRow {
                                first: true
                                title: "Auto Day & Night"
                                hint: root.dayNight.enabled
                                    ? (root.isDayPeriod ? "Currently in Day mode" : "Currently in Night mode")
                                    : "Switch wallpapers on schedule"
                                Switch {
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: root.dayNight.enabled
                                    onToggled: root.setDayNight({ "enabled": !root.dayNight.enabled }, true)
                                }
                            }
                            StyleRow {
                                title: "Sync light & dark"
                                hint: "Light theme by day, dark at night"
                                Switch {
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: root.dayNight.syncTheme
                                    onToggled: root.setDayNight({ "syncTheme": !root.dayNight.syncTheme }, true)
                                }
                            }
                            StyleRow {
                                last: root.dayNight.schedule !== "custom"
                                title: "Schedule"
                                hint: root.dayNight.schedule === "sun" ? "Weather sunrise & sunset" : "Custom clock hours"
                                ConnectedButton {
                                    anchors.verticalCenter: parent.verticalCenter
                                    position: "first"
                                    implicitHeight: 40
                                    icon: "wb_twilight"
                                    text: "Sun"
                                    selected: root.dayNight.schedule === "sun"
                                    onClicked: root.setDayNight({ "schedule": "sun" }, true)
                                }
                                ConnectedButton {
                                    anchors.verticalCenter: parent.verticalCenter
                                    position: "last"
                                    implicitHeight: 40
                                    icon: "schedule"
                                    text: "Custom"
                                    selected: root.dayNight.schedule === "custom"
                                    onClicked: root.setDayNight({ "schedule": "custom" }, true)
                                }
                            }
                            Collapse {
                                width: parent.width
                                open: root.dayNight.schedule === "custom"
                                gap: 0
                                Rectangle {
                                    implicitHeight: 56
                                    color: Colors.surface
                                    topLeftRadius: Motion.shapeExtraSmall
                                    topRightRadius: Motion.shapeExtraSmall
                                    bottomLeftRadius: Motion.shapeLarge
                                    bottomRightRadius: Motion.shapeLarge

                                    Row {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.leftMargin: 20
                                        anchors.rightMargin: 16
                                        spacing: 16

                                        // Day start stepper
                                        Row {
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 6
                                            Icon { anchors.verticalCenter: parent.verticalCenter; name: "sunny"; size: 16; filled: true; color: Colors.tertiary }
                                            StyledText { anchors.verticalCenter: parent.verticalCenter; role: "labelMedium"; color: Colors.on_surface_variant; text: "Day" }
                                            IconButton {
                                                anchors.verticalCenter: parent.verticalCenter
                                                size: "xs"
                                                icon: "remove"
                                                style: "tonal"
                                                onClicked: root.stepDayNightTime("day", -30)
                                                Tooltip { text: "30 min earlier" }
                                            }
                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                role: "labelLarge"
                                                emphasized: true
                                                color: Colors.on_surface
                                                text: root._fmtHm(root.dayNight.dayHour, root.dayNight.dayMin)
                                            }
                                            IconButton {
                                                anchors.verticalCenter: parent.verticalCenter
                                                size: "xs"
                                                icon: "add"
                                                style: "tonal"
                                                onClicked: root.stepDayNightTime("day", 30)
                                                Tooltip { text: "30 min later" }
                                            }
                                        }

                                        // Night start stepper
                                        Row {
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 6
                                            Icon { anchors.verticalCenter: parent.verticalCenter; name: "bedtime"; size: 16; filled: true; color: Colors.primary }
                                            StyledText { anchors.verticalCenter: parent.verticalCenter; role: "labelMedium"; color: Colors.on_surface_variant; text: "Night" }
                                            IconButton {
                                                anchors.verticalCenter: parent.verticalCenter
                                                size: "xs"
                                                icon: "remove"
                                                style: "tonal"
                                                onClicked: root.stepDayNightTime("night", -30)
                                                Tooltip { text: "30 min earlier" }
                                            }
                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                role: "labelLarge"
                                                emphasized: true
                                                color: Colors.on_surface
                                                text: root._fmtHm(root.dayNight.nightHour, root.dayNight.nightMin)
                                            }
                                            IconButton {
                                                anchors.verticalCenter: parent.verticalCenter
                                                size: "xs"
                                                icon: "add"
                                                style: "tonal"
                                                onClicked: root.stepDayNightTime("night", 30)
                                                Tooltip { text: "30 min later" }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Inline M3E keyline carousel (opens when clicking the Day or Night card)
                    // Mask-don't-scale keylines: hero 208 -> 160 -> 116 -> 76 -> 48 px edge sliver -> 1 px gone, 8 px gap,
                    // uniform Motion.shapeExtraLarge (28 px) corners on every item, full-size artwork centered inside each mask.
                    Collapse {
                        width: parent.width
                        open: root.dnPickingSlot !== ""
                        gap: 10
                        Rectangle {
                            id: dnPickerCard
                            implicitHeight: 164
                            radius: Motion.shapeLarge
                            color: Colors.surface

                            Column {
                                anchors.fill: parent
                                anchors.margins: 12
                                spacing: 10

                                Item {
                                    width: parent.width
                                    height: 32
                                    Row {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 8
                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            name: root.dnPickingSlot === "day" ? "sunny" : "bedtime"
                                            size: 18
                                            filled: true
                                            color: root.dnPickingSlot === "day" ? Colors.tertiary : Colors.primary
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "labelLarge"
                                            emphasized: true
                                            color: Colors.on_surface
                                            text: root.dnPickingSlot === "day" ? "Choose Day wallpaper" : "Choose Night wallpaper"
                                        }
                                    }
                                    Row {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 6
                                        IconButton {
                                            anchors.verticalCenter: parent.verticalCenter
                                            size: "xs"
                                            visible: (root.dnPickingSlot === "day" ? root.dayNight.dayPath : root.dayNight.nightPath) !== ""
                                            icon: "delete"
                                            onClicked: {
                                                if (root.dnPickingSlot === "day")
                                                    root.setDayWallpaper("");
                                                else
                                                    root.setNightWallpaper("");
                                                root.dnPickingSlot = "";
                                            }
                                            Tooltip { text: "Clear slot" }
                                        }
                                        IconButton {
                                            anchors.verticalCenter: parent.verticalCenter
                                            size: "xs"
                                            icon: "close"
                                            onClicked: root.dnPickingSlot = ""
                                            Tooltip { text: "Close picker"; keys: "Esc" }
                                        }
                                    }
                                }

                                // M3E Keyline Carousel (mask, don't scale; 100 Hz SpringValue; wheel + drag)
                                Item {
                                    id: dnCarousel
                                    width: parent.width
                                    height: 100
                                    clip: true

                                    readonly property int heroW: 200
                                    readonly property int gap: 8
                                    readonly property var keyW: [200, 156, 114, 74, 48, 1]
                                    readonly property var keyC: {
                                        const w = keyW, c = [0];
                                        for (let k = 1; k < w.length; k++)
                                            c.push(c[k - 1] + w[k - 1] / 2 + gap + w[k] / 2);
                                        return c;
                                    }
                                    function kWidth(a) {
                                        const w = keyW, n = w.length - 1;
                                        if (a >= n) return w[n];
                                        const k = Math.floor(a), f = a - k;
                                        return w[k] + (w[k + 1] - w[k]) * f;
                                    }
                                    function kCenter(a) {
                                        const c = keyC, n = c.length - 1;
                                        if (a >= n) return c[n] + (a - n) * (gap + 1);
                                        const k = Math.floor(a), f = a - k;
                                        return c[k] + (c[k + 1] - c[k]) * f;
                                    }

                                    property int targetIndex: 0
                                    property bool dragging: false
                                    property real dragStartPos: 0
                                    property real dragPos: 0
                                    readonly property real pos: dnCarSv.value

                                    SpringValue {
                                        id: dnCarSv
                                        target: dnCarousel.dragging ? dnCarousel.dragPos : dnCarousel.targetIndex
                                        instant: dnCarousel.dragging
                                        stiffness: 420
                                        ratio: 0.84
                                        epsilon: 0.002
                                    }

                                    function clampIdx(i) {
                                        return Math.max(0, Math.min(Math.max(0, wallpaperModel.count - 1), i));
                                    }

                                    // When opening for Day or Night, snap to that slot's current wallpaper if set
                                    Connections {
                                        target: root
                                        function onDnPickingSlotChanged() {
                                            if (root.dnPickingSlot === "")
                                                return;
                                            const p = root.dnPickingSlot === "day" ? root.dayNight.dayPath : root.dayNight.nightPath;
                                            const idx = p !== "" ? root.indexOfPath(p) : root.currentIndex;
                                            const clamped = dnCarousel.clampIdx(idx >= 0 ? idx : 0);
                                            dnCarousel.targetIndex = clamped;
                                            dnCarSv.snap();
                                        }
                                    }

                                    Repeater {
                                        model: wallpaperModel
                                        delegate: ClippingRectangle {
                                            id: dnItem
                                            required property int index
                                            required property string path
                                            readonly property real dist: index - dnCarousel.pos
                                            readonly property real adist: Math.abs(dist)
                                            readonly property real maskW: dnCarousel.kWidth(adist)
                                            readonly property real cx: dnCarousel.width / 2 + Math.sign(dist) * dnCarousel.kCenter(adist)
                                            readonly property bool picked: root.samePath(path, root.dnPickingSlot === "day" ? root.dayNight.dayPath : root.dayNight.nightPath)
                                            readonly property real overlayAlpha: Math.max(0, Math.min(1, (maskW - 64) / 48))

                                            x: cx - maskW / 2
                                            y: 0
                                            width: maskW
                                            height: dnCarousel.height
                                            visible: maskW > 4 && adist < 5.6 && x + width > -4 && x < dnCarousel.width + 4
                                            radius: Motion.shapeExtraLarge
                                            color: Colors.surface_container_high

                                            // Artwork stays fixed at heroW and is masked/unmasked as the item crosses keylines
                                            Image {
                                                anchors.centerIn: parent
                                                width: dnCarousel.heroW
                                                height: dnCarousel.height
                                                source: dnItem.visible ? root.localSrc(dnItem.path) : ""
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                smooth: true
                                                sourceSize: Qt.size(400, 200)
                                            }

                                            StateLayer {
                                                hovered: dnItemMouse.containsMouse
                                                pressed: dnItemMouse.pressed
                                                color: "#FFFFFF"
                                            }

                                            // Selected check medallion (fades with mask width per M3 Carousel spec)
                                            ShapeBadge {
                                                anchors.top: parent.top
                                                anchors.right: parent.right
                                                anchors.margins: 8
                                                width: 26
                                                height: 26
                                                visible: dnItem.picked && dnItem.overlayAlpha > 0.05
                                                opacity: dnItem.overlayAlpha
                                                shapeRest: "cookie9"
                                                shapeActive: "cookie9"
                                                active: true
                                                ownHover: false
                                                color: root.dnPickingSlot === "day" ? Colors.tertiary : Colors.primary
                                                Icon {
                                                    anchors.centerIn: parent
                                                    name: "check"
                                                    size: 14
                                                    color: root.dnPickingSlot === "day" ? Colors.on_tertiary : Colors.on_primary
                                                }
                                            }

                                            MouseArea {
                                                id: dnItemMouse
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (dnItem.adist > 1.3) {
                                                        dnCarousel.targetIndex = dnItem.index;
                                                        return;
                                                    }
                                                    if (root.dnPickingSlot === "day")
                                                        root.setDayWallpaper(dnItem.path);
                                                    else
                                                        root.setNightWallpaper(dnItem.path);
                                                    root.dnPickingSlot = "";
                                                }
                                            }
                                        }
                                    }

                                    // Smooth horizontal drag + fling + wheel stepping across keylines
                                    DragHandler {
                                        id: dnDrag
                                        target: null
                                        yAxis.enabled: false
                                        enabled: root.dnPickingSlot !== "" && wallpaperModel.count > 0
                                        onActiveChanged: {
                                            const pitch = Math.max(1, dnCarousel.keyC[1]);
                                            if (active) {
                                                dnCarousel.dragStartPos = dnCarousel.pos;
                                                dnCarousel.dragPos = dnCarousel.pos;
                                                dnCarousel.dragging = true;
                                            } else {
                                                const v = -centroid.velocity.x / pitch;
                                                const goal = dnCarousel.clampIdx(Math.round(dnCarousel.dragPos + v * 0.14));
                                                dnCarousel.targetIndex = goal;
                                                dnCarousel.dragging = false;
                                            }
                                        }
                                        onTranslationChanged: {
                                            if (active) {
                                                const pitch = Math.max(1, dnCarousel.keyC[1]);
                                                dnCarousel.dragPos = Math.max(-0.35, Math.min(Math.max(0, wallpaperModel.count - 1) + 0.35, dnCarousel.dragStartPos - translation.x / pitch));
                                            }
                                        }
                                    }
                                    WheelHandler {
                                        onWheel: event => {
                                            const d = event.angleDelta.y !== 0 ? event.angleDelta.y : event.angleDelta.x;
                                            if (d === 0) return;
                                            dnCarousel.targetIndex = dnCarousel.clampIdx(dnCarousel.targetIndex + (d < 0 ? 1 : -1));
                                            event.accepted = true;
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---- Motion (wallpaper daemon transitions & parallax) ----
                    StyledText { x: 20; topPadding: 16; bottomPadding: 12; role: "titleSmall"; emphasized: true; color: Colors.primary; text: "Motion" }
                    Row {
                        id: motionCols
                        width: parent.width
                        spacing: 16

                        Column {
                            width: (motionCols.width - 16) / 2
                            spacing: 2
                            StyleRow {
                                first: true
                                title: "Manual change"
                                hint: "Picker, keys & IPC"
                                Repeater {
                                    model: root.wallKinds
                                    delegate: ConnectedButton {
                                        required property var modelData
                                        required property int index
                                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                        implicitHeight: 40
                                        position: index === 0 ? "first" : index === root.wallKinds.length - 1 ? "last" : "middle"
                                        text: modelData.label
                                        selected: root.wallPrefs.manual === modelData.id
                                        onClicked: root.setWallPref("manual", modelData.id)
                                    }
                                }
                            }
                            StyleRow {
                                last: true
                                title: "Auto change"
                                hint: "Rotation & Day & Night"
                                Repeater {
                                    model: root.wallKinds
                                    delegate: ConnectedButton {
                                        required property var modelData
                                        required property int index
                                        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                        implicitHeight: 40
                                        position: index === 0 ? "first" : index === root.wallKinds.length - 1 ? "last" : "middle"
                                        text: modelData.label
                                        selected: root.wallPrefs.auto === modelData.id
                                        onClicked: root.setWallPref("auto", modelData.id)
                                    }
                                }
                            }
                        }

                        Column {
                            width: (motionCols.width - 16) / 2
                            spacing: 2
                            StyleRow {
                                first: true
                                title: "Workspace parallax"
                                hint: "Pans vertically across workspaces"
                                Switch {
                                    anchors.verticalCenter: parent.verticalCenter
                                    checked: root.wallPrefs.parallax
                                    onToggled: root.setWallPref("parallax", !root.wallPrefs.parallax)
                                }
                            }
                            StyleRow {
                                last: true
                                title: "Reveal shape"
                                hint: "Morphs into a circle"
                                Row {
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 6
                                    Repeater {
                                        model: root.wallShapes
                                        delegate: Clickable {
                                            id: shapeBtn
                                            required property var modelData
                                            readonly property bool selected: root.wallPrefs.shape === modelData.id
                                            checked: selected
                                            width: 36
                                            height: 36
                                            restRadius: Motion.shapeFull
                                            pressedRadius: Motion.shapeSmall
                                            checkedRadius: Motion.shapeMedium
                                            color: selected ? Colors.primary_container : Colors.surface_container_high
                                            contentColor: selected ? Colors.on_primary_container : Colors.on_surface
                                            Behavior on color { ColorFade {} }
                                            onClicked: root.setWallPref("shape", modelData.id)
                                            MaterialShape {
                                                anchors.centerIn: parent
                                                width: 20
                                                height: 20
                                                shape: shapeBtn.modelData.id
                                                color: shapeBtn.selected ? Colors.on_primary_container : Colors.on_surface_variant
                                            }
                                            Tooltip { text: shapeBtn.modelData.label }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ---- the sort menu: an androidx expressive menu (groups 2 px apart, no card), growing from the sort button ----
            Item {
                id: sortMenu
                anchors.fill: parent
                visible: sortCard.opacity > 0.01
                readonly property bool open: root.sortMenuOpen && root.isOpen

                MouseArea {
                    anchors.fill: parent
                    enabled: sortMenu.open
                    acceptedButtons: Qt.AllButtons
                    onPressed: root.sortMenuOpen = false
                }

                Item {
                    id: sortCard
                    x: Math.max(8, Math.min(sortMenu.width - width - 8, root.sortMenuAt.x - width / 2))
                    y: root.sortMenuAt.y
                    width: 240
                    height: sortCol.implicitHeight
                    transformOrigin: Item.Top
                    opacity: sortMenu.open ? 1 : 0
                    scale: sortScale.value
                    Behavior on opacity { Fade {} }
                    SpringValue {
                        id: sortScale
                        target: sortMenu.open ? 1 : 0.9
                        stiffness: 800
                        ratio: 0.75
                        epsilon: 0.001
                    }
                    MouseArea { anchors.fill: parent }

                    Column {
                        id: sortCol
                        width: parent.width
                        spacing: 2

                        // local: the library's order
                        MenuGroup {
                            visible: !root.online
                            width: sortCol.width
                            position: "only"
                            Repeater {
                                model: [{ key: "name", label: "Name", icon: "sort_by_alpha" }, { key: "newest", label: "Newest", icon: "schedule" }, { key: "starred", label: "Starred first", icon: "star" }]
                                delegate: MenuItem {
                                    required property var modelData
                                    required property int index
                                    x: 4
                                    width: parent.width - 8
                                    grouped: true
                                    position: index === 0 ? "first" : index === 2 ? "last" : "middle"
                                    text: modelData.label
                                    icon: modelData.icon
                                    selected: root.localSort === modelData.key
                                    onClicked: {
                                        root.setLocalSort(modelData.key);
                                        root.sortMenuOpen = false;
                                    }
                                }
                            }
                        }
                        // online: where the posts come from
                        MenuGroup {
                            visible: root.online
                            width: sortCol.width
                            position: "first"
                            Repeater {
                                model: [{ key: "konachan", label: "Konachan" }, { key: "yandere", label: "yande.re" }, { key: "wallhaven", label: "Wallhaven" }, { key: "pixiv", label: "Pixiv" }]
                                delegate: MenuItem {
                                    required property var modelData
                                    required property int index
                                    x: 4
                                    width: parent.width - 8
                                    grouped: true
                                    position: index === 0 ? "first" : index === 3 ? "last" : "middle"
                                    text: modelData.label
                                    icon: "public"
                                    selected: root.onlineSource === modelData.key
                                    onClicked: root.setSource(modelData.key)
                                }
                            }
                        }
                        // online: their order (Pixiv's rankings take the same three slots)
                        MenuGroup {
                            visible: root.online
                            width: sortCol.width
                            position: root.onlineSource === "wallhaven" ? "middle" : "last"
                            Repeater {
                                model: [{ key: "score", label: root.onlineSource === "pixiv" ? "Daily" : "Top", icon: "trending_up" }, { key: "random", label: root.onlineSource === "pixiv" ? "Weekly" : "Random", icon: "shuffle" }, { key: "new", label: root.onlineSource === "pixiv" ? "Rookie" : "New", icon: "schedule" }]
                                delegate: MenuItem {
                                    required property var modelData
                                    required property int index
                                    x: 4
                                    width: parent.width - 8
                                    grouped: true
                                    position: index === 0 ? "first" : index === 2 ? "last" : "middle"
                                    text: modelData.label
                                    icon: modelData.icon
                                    selected: root.onlineSort === modelData.key
                                    onClicked: root.setSort(modelData.key)
                                }
                            }
                        }
                        // Wallhaven can match the posts to the current theme's colours
                        MenuGroup {
                            visible: root.online && root.onlineSource === "wallhaven"
                            width: sortCol.width
                            position: "last"
                            MenuItem {
                                x: 4
                                width: parent.width - 8
                                grouped: true
                                position: "only"
                                text: "Match my theme"
                                icon: "colorize"
                                selected: root.colorMatch
                                onClicked: root.toggleColorMatch()
                            }
                        }
                    }
                }
            }
        }
    }
}
