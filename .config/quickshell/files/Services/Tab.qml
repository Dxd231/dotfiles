import QtQuick
import Quickshell
import qs
import qs.Services

// One tab's view state: the folder, its history, the listing, the view mode and the keyboard current item.
// The window binds to the active one (Tabs.current); the listing comes from Fs.
QtObject {
    id: tab

    property string path: ""
    property var back: []
    property var forward: []
    // -1 = came back (slides in from the left), 1 = went in or forward, 0 = the same folder again
    property int travel: 0

    property bool loading: false
    property string error: ""
    property int count: 0
    property real free: 0
    property real total: 0
    // the item under keyboard focus, by path so a refresh keeps it
    property string current: ""
    property int currentIndex: -1
    // the selection: { "<path>": true }, replaced as a whole so bindings on it re-run; `anchor` is where a
    // Shift range starts
    property var selection: ({})
    readonly property int selCount: Object.keys(selection).length
    property string anchor: ""
    // after the next listing: select these paths if they are there (an op's results), and rename `renameNext`
    property var selectNext: []
    property string renameNext: ""
    // the files opened lately instead of a folder (path "recents:")
    readonly property bool isRecents: path === Places.recents
    // every file with one tag (path "tags:<name>", Services/Tags)
    readonly property bool isTag: Tags.isTagPath(path)
    readonly property string tagName: isTag ? Tags.nameOfPath(path) : ""
    // what one LocalSend device sent us, newest first (path "device:<fingerprint>", Services/Nearby)
    readonly property bool isDevice: Nearby.isDevicePath(path)
    readonly property string deviceFp: Nearby.fingerprintOf(path)
    readonly property string deviceName: isDevice ? (Nearby.aliasOf(deviceFp) || "Device") : ""
    // listed in an order of their own (opened / received, newest first), not the folder sort
    readonly property bool ownOrder: isRecents || isDevice
    // not a folder on disk: nothing to drop or paste into, no parent
    readonly property bool isVirtual: isRecents || isTag || isDevice
    readonly property bool inTrash: Places.trash !== "" && path === Places.trash
    // a tab that starts in the Trash (a restored session) listed it as a plain folder before Places knew it
    onInTrashChanged: if (inTrash) reload(false)
    // a file chooser's card (Ui/PickerCard) shows this tab: it narrows the listing (`narrow(list)`) and takes
    // the item that was opened (`activate(entry)`)
    property var picker: null
    // the path of the item being renamed
    property string renaming: ""
    property string renameError: ""
    // folding away (Tabs drops it a beat later)
    property bool closing: false
    // where the view was scrolled to when the tab went to the back
    property real scroll: 0
    // engagement tracking for Smart Session Restore (anti-mess pruning)
    property double openedAt: Date.now()
    property double dwellMs: 0
    property bool acted: false
    function markActed() {
        acted = true;
    }
    function currentDwell() {
        return dwellMs + Math.max(0, Date.now() - openedAt);
    }
    function snapshot() {
        const chipKeys = Object.keys(chips).filter(k => chips[k]);
        const chipObj = {};
        for (const k of chipKeys)
            chipObj[k] = true;
        return {
            path: path,
            name: name,
            isVirtual: isVirtual,
            back: (back || []).slice(-6),
            forward: (forward || []).slice(0, 4),
            scroll: Math.round(scroll || 0),
            current: current || "",
            query: query || "",
            chips: chipObj,
            scope: scope || "folder",
            deep: !!deep,
            dwellMs: Math.round(currentDwell()),
            acted: !!acted
        };
    }
    function applySnapshot(snap) {
        if (!snap || !snap.path)
            return;
        back = Array.isArray(snap.back) ? snap.back.slice(-6) : [];
        forward = Array.isArray(snap.forward) ? snap.forward.slice(0, 4) : [];
        scroll = Number(snap.scroll) || 0;
        dwellMs = Number(snap.dwellMs) || 0;
        openedAt = Date.now();
        acted = !!snap.acted;
        path = "";
        go(snap.path, "in");
        if (snap.current)
            current = snap.current;
        const hasChips = snap.chips && Object.keys(snap.chips).length > 0;
        if (snap.query || hasChips) {
            searchOpen = true;
            query = snap.query || "";
            chips = hasChips ? Object.assign({}, snap.chips) : ({});
            scope = snap.scope || "folder";
            deep = !!snap.deep;
            _searchChanged();
        }
    }
    // raised after each fresh listing has landed, so the view can play its entrance
    signal listed(int travel)

    // ---- search. Typing filters the open folder at once (names holding every word; the kind chips narrow it
    // too). Enter, or the Home scope, walks the folders below (the helper streams matches in) and the rows
    // become results with their folder under the name. All of it is per tab.
    property bool searchOpen: false
    property string query: ""
    // kind chips on: { image, video, doc, audio, folder: true }; tag chips as "tag:<name>": true
    property var chips: ({})
    property string scope: "folder"
    property bool deep: false
    property bool searching: false
    property bool capped: false
    readonly property var words: query.toLowerCase().split(/\s+/).filter(w => w !== "")
    readonly property var kindList: {
        const map = { image: ["image"], video: ["video"], audio: ["audio"], doc: ["pdf", "document", "text"], folder: ["folder"] };
        let out = [];
        Object.keys(chips).forEach(k => {
            if (chips[k] && map[k])
                out = out.concat(map[k]);
        });
        return out;
    }
    readonly property var tagList: Object.keys(chips).filter(k => chips[k] && k.startsWith("tag:")).map(k => k.slice(4))
    readonly property bool filtering: words.length > 0 || kindList.length > 0 || tagList.length > 0
    readonly property bool deepActive: filtering && (deep || scope === "home")
    readonly property string searchRoot: scope === "home" ? Places.home : path
    // the open folder's own listing, whatever is shown of it
    property var listing: []
    property int _sid: 0
    property bool _quiet: false
    property var _acc: []
    property var results: []

    // the layout: "grid" | "list" | "gallery" or a media layout ("pictures" | "videos" | "music" | "manga"). The
    // folder's own choice wins; else what the folder is (autoView, read when its listing lands). Search results
    // are always rows with their folder under the name. The file chooser's card has no gallery: tiles instead.
    readonly property string chosenView: Places.viewFor(path)
    property string autoView: "grid"
    // items from many folders (search results, Recents): rows with their folder under the name, and no place
    // to drop or paste
    readonly property bool scattered: deepActive || isVirtual
    readonly property string _folderView: chosenView !== "" ? chosenView : autoView
    readonly property string view: deepActive ? "list" : picker && _folderView === "gallery" ? "grid" : _folderView
    readonly property string name: isRecents ? "Recents" : isTag ? tagName : isDevice ? deviceName : path === "/" ? "/" : path === Places.home ? "Home" : path.slice(path.lastIndexOf("/") + 1)
    readonly property string parentPath: isVirtual || path === "/" ? "" : (path.slice(0, path.lastIndexOf("/")) || "/")

    // Clear-then-set on a new folder or order: ScriptModel's reorder diff is quadratic (10k items took 72 s).
    // A watcher refresh keeps the order and only diffs the few rows that changed.
    property ScriptModel model: ScriptModel {
        objectProp: "path"
    }
    property var entries: []
    property int _req: 0

    // A fresh listing reaches the views a slice a frame, each slice held to a few ms: the first screen of
    // tiles built at once took 35-115 ms, and every glide on screen (the sidebar pill) froze for it. Rows off
    // screen cost nothing, so the slices grow quickly once the screen is full. `feeding` while it runs (the
    // tiles arriving then fade and rise in, so the folder fills from the top).
    property bool feeding: false
    property var _feed: []
    property int _fedN: 0
    property int _step: 4
    property FrameAnimation _feeder: FrameAnimation {
        running: tab.feeding
        onTriggered: tab._feedMore(frameTime)
    }
    function _feedMore(frame) {
        const t0 = Date.now();
        const n = Math.min(_feed.length, _fedN + _step);
        model.values = _feed.slice(0, n);
        _fedN = n;
        // a long slice or a long last frame: smaller slices; quick ones: bigger
        const dt = Date.now() - t0;
        _step = dt > 6 || frame > 0.014 ? Math.max(2, _step >> 1) : dt < 3 ? _step * 2 : _step;
        if (n >= _feed.length)
            _stopFeed();
    }
    function _stopFeed() {
        feeding = false;
        _feed = [];
    }

    // ---- list-view disclosure: a folder row opens in place, its contents indented under it. `expanded` is
    // the folders that are open, `kids` what the helper last listed in each; the shown `entries` are the
    // listing with the open folders' contents spliced in (each with a `depth`). `born` rows grow in and
    // `foldRows` fold away (the delegates spring their height); `holding` keeps a folder's rows in the
    // list while they fold.
    property var expanded: ({})
    property var kids: ({})
    property var born: ({})
    property var foldRows: ({})
    property var holding: ({})
    readonly property bool treeOn: view === "list" && !scattered && !filtering
    onTreeOnChanged: {
        if (path && !scattered && Object.keys(expanded).length)
            _setEntries(_filtered(), false);
    }
    function _kidAsk(p) {
        return { op: "list", path: p, hidden: Places.prefs.hidden, sort: Places.prefs.sort, desc: Places.prefs.desc, foldersFirst: Places.prefs.foldersFirst };
    }
    // the listing with the open folders' contents under them
    function _expand(list) {
        if (!treeOn || !Object.keys(expanded).length && !Object.keys(holding).length)
            return list;
        const out = [];
        const walk = (items, depth) => items.forEach(e => {
            out.push(depth === 0 ? e : Object.assign({}, e, { depth: depth }));
            if (e.dir && (expanded[e.path] || holding[e.path]) && kids[e.path])
                walk(kids[e.path], depth + 1);
        });
        walk(list, 0);
        return out;
    }
    // list every open folder again (the order or the hidden files may have changed, things may have come or
    // gone), then `done()`; a folder that is gone closes
    function _withKids(done) {
        const open = Object.keys(expanded);
        if (!treeOn || !open.length) {
            done();
            return;
        }
        const k = {}, gone = [];
        let left = open.length;
        open.forEach(p => Fs.request(_kidAsk(p), r => {
            if (r.error)
                gone.push(p);
            else
                k[p] = r.entries;
            if (--left > 0)
                return;
            if (gone.length) {
                const ex = Object.assign({}, expanded);
                gone.forEach(g => delete ex[g]);
                expanded = ex;
            }
            kids = k;
            done();
        }));
    }
    function isOpen(p) {
        return expanded[p] === true;
    }
    function toggleOpen(p) {
        if (!treeOn)
            return;
        if (isOpen(p))
            _fold(p);
        else
            _unfold(p);
    }
    function _unfold(p) {
        Fs.request(_kidAsk(p), r => {
            if (r.error) {
                Ops.say(r.error.replace(/ \(os error \d+\)$/, ""));
                return;
            }
            if (!treeOn || isOpen(p))
                return;
            const k = Object.assign({}, kids);
            k[p] = r.entries;
            kids = k;
            const ex = Object.assign({}, expanded);
            ex[p] = true;
            expanded = ex;
            const b = {};
            r.entries.forEach(e => b[e.path] = true);
            born = b;
            _bornClear.restart();
            _setEntries(_filtered(), false);
        });
    }
    function _fold(p) {
        const c = {};
        const mark = q => (kids[q] || []).forEach(e => {
            c[e.path] = true;
            if (e.dir && isOpen(e.path))
                mark(e.path);
        });
        mark(p);
        const ex = Object.assign({}, expanded);
        delete ex[p];
        expanded = ex;
        const h = {};
        h[p] = true;
        holding = h;
        foldRows = c;
        // the focus was inside what folds away: it goes to the folder
        if (current.startsWith(p + "/")) {
            const i = entries.findIndex(e => e.path === p);
            if (i >= 0)
                select(i);
        }
        _foldTimer.restart();
    }
    // Right opens a folder (again: steps into it), Left closes it (again: steps out to the folder it is in)
    function discloseKey(right) {
        const e = entryAt(currentIndex);
        if (!e || !treeOn)
            return;
        if (right) {
            if (e.dir && !isOpen(e.path))
                _unfold(e.path);
            else if (e.dir && currentIndex + 1 < count && entries[currentIndex + 1].path.startsWith(e.path + "/"))
                select(currentIndex + 1);
        } else if (e.dir && isOpen(e.path)) {
            _fold(e.path);
        } else if ((e.depth || 0) > 0) {
            const up = e.path.slice(0, e.path.lastIndexOf("/"));
            const i = entries.findIndex(x => x.path === up);
            if (i >= 0)
                select(i);
        }
    }
    property Timer _bornClear: Timer {
        interval: 400
        onTriggered: tab.born = ({})
    }
    property Timer _foldTimer: Timer {
        interval: 280
        onTriggered: {
            tab.holding = ({});
            tab.foldRows = ({});
            tab._setEntries(tab._filtered(), false);
        }
    }

    function go(p, how) {
        if (!p || p === path) {
            reload(false);
            return;
        }
        if (filtering || searchOpen || deep)
            clearSearch(false);
        if (how !== "back" && how !== "forward" && path !== "") {
            back = back.concat([path]);
            forward = [];
            acted = true;
        } else if (path !== "") {
            acted = true;
        }
        travel = how === "back" ? -1 : path === "" ? 0 : 1;
        // going up lands on the folder we came out of
        const from = path;
        const prefix = p === "/" ? "/" : p + "/";
        path = p;
        renaming = "";
        selection = {};
        selectNext = [];
        expanded = ({});
        kids = ({});
        born = ({});
        foldRows = ({});
        holding = ({});
        Fs.newThumbGen();
        _load(true, from.startsWith(prefix) ? prefix + from.slice(prefix.length).split("/")[0] : "");
    }
    function goBack() {
        if (!back.length)
            return;
        const p = back[back.length - 1];
        back = back.slice(0, -1);
        forward = [path].concat(forward);
        go(p, "back");
    }
    function goForward() {
        if (!forward.length)
            return;
        const p = forward[0];
        forward = forward.slice(1);
        back = back.concat([path]);
        go(p, "forward");
    }
    function goUp() {
        if (parentPath)
            go(parentPath, "up");
    }
    // fresh: a new order (clear then set); otherwise a quiet refresh of the same folder
    function reload(fresh) {
        if (fresh)
            travel = 0;
        _load(fresh, current);
        // results go stale when things change under them: walk again, keeping what is shown until it ends
        if (deepActive && !searching)
            _startWalk(true);
    }

    function _load(fresh, select) {
        const id = ++_req;
        const p = path;
        loading = true;
        // Recents comes already in the order it wants (newest opened first), whatever the folder sort is
        const ask = isRecents ? { op: "recents", state: Paths.state, hidden: Places.prefs.hidden, limit: 200 }
                  : inTrash ? { op: "trash_list", hidden: Places.prefs.hidden, sort: Places.prefs.sort, desc: Places.prefs.desc,
                               foldersFirst: Places.prefs.foldersFirst }
                  : isDevice ? { op: "received", state: Paths.state, fingerprint: deviceFp, hidden: Places.prefs.hidden }
                  : isTag ? { op: "tags_files", tag: tagName, hidden: Places.prefs.hidden, sort: Places.prefs.sort, desc: Places.prefs.desc,
                              foldersFirst: Places.prefs.foldersFirst }
                              : { op: "list", path: p, hidden: Places.prefs.hidden, sort: Places.prefs.sort, desc: Places.prefs.desc,
                                  foldersFirst: Places.prefs.foldersFirst };
        Fs.request(ask, r => {
            if (id !== _req)
                return;
            loading = false;
            if (r.error) {
                // a file's path (the command line, a launcher): its folder, with the file selected
                if (!isVirtual && /os error 20\b/.test(r.error) && p.charAt(0) === "/" && p !== "/") {
                    path = parentPathOf(p);
                    _load(fresh, p);
                    return;
                }
                error = r.error;
                listing = [];
                entries = [];
                _stopFeed();
                model.values = [];
                count = 0;
                current = "";
                currentIndex = -1;
                selection = {};
                listed(travel);
                return;
            }
            error = "";
            // the Trash lists every disk's trash: watch the ones that came up since (a first trash on a disk)
            if (r.dirs && JSON.stringify(r.dirs) !== JSON.stringify(Places.trashes))
                Places.trashes = r.dirs;
            free = r.free || 0;
            total = r.total || 0;
            listing = r.entries;
            const auto = isVirtual ? "list" : _detectView(r.entries);
            // while a walk shows results the folder's own listing waits behind them
            if (deepActive) {
                autoView = auto;
                return;
            }
            _withKids(() => {
                if (id !== _req)
                    return;
                if (deepActive) {
                    autoView = auto;
                    return;
                }
                // the listing first, then the layout: a view coming on show binds the new folder's first
                // slice, not the old folder's whole listing (it built tiles for those, never shown)
                _setEntries(_filtered(), fresh, select || current);
                autoView = auto;
                if (fresh)
                    listed(travel);
            });
        });
    }

    // the shown list: the listing narrowed by the words and kind chips (the open folder's own filter)
    function _filtered() {
        const base = picker ? picker.narrow(listing) : listing;
        if (!filtering)
            return base;
        const w = words, k = kindList, tg = tagList;
        return base.filter(e => {
            if (k.length && k.indexOf(e.kind) < 0)
                return false;
            if (tg.length && !tg.every(t => (e.tags || []).indexOf(t) >= 0))
                return false;
            if (!w.length)
                return true;
            const n = e.name.toLowerCase();
            return w.every(x => n.indexOf(x) >= 0);
        });
    }
    // show `list`: clear-then-set when fresh (ScriptModel's reorder diff is quadratic), keep what is still
    // there of the focus and the selection, honour selectNext
    function _setEntries(base, fresh, select) {
        const list = _expand(base);
        entries = list;
        count = list.length;
        const want = select || current;
        const i = want ? list.findIndex(e => e.path === want) : -1;
        _stopFeed();
        if (fresh) {
            model.values = [];
            const first = 4;
            if (list.length > first) {
                _feed = list;
                _fedN = first;
                _step = 4;
                feeding = true;
                model.values = list.slice(0, first);
            } else {
                model.values = list;
            }
        } else {
            model.values = list;
        }
        current = i >= 0 ? want : "";
        currentIndex = i;
        // keep what is still there; a new folder starts with just the item it came back to
        const at = {};
        list.forEach(e => at[e.path] = true);
        const sel = {};
        if (fresh && i >= 0)
            sel[current] = true;
        else if (!fresh)
            Object.keys(selection).forEach(p => {
                if (at[p])
                    sel[p] = true;
            });
        selection = sel;
        _applyNext(at);
    }

    // what a folder is, for its automatic layout: the Pictures / Videos / Music / manga folders by place, any
    // other by what is in it (mostly pictures, videos, tracks or comic archives)
    function _detectView(list) {
        const m = Places.media, p = path;
        const under = r => !!r && (p === r || p.startsWith(r + "/"));
        if ((m.manga || []).some(under))
            return "manga";
        if (under(m.pictures))
            return "pictures";
        if (under(m.videos))
            return "videos";
        if (under(m.music))
            return "music";
        let files = 0, img = 0, vid = 0, aud = 0, comic = 0;
        list.forEach(e => {
            if (e.dir)
                return;
            files++;
            if (e.kind === "image")
                img++;
            else if (e.kind === "video")
                vid++;
            else if (e.kind === "audio")
                aud++;
            else if (/\.(cbz|cbr|cb7)$/i.test(e.name))
                comic++;
        });
        if (files < 6)
            return "grid";
        if (img >= files * 0.7)
            return "pictures";
        if (vid >= files * 0.6)
            return "videos";
        if (aud >= files * 0.6)
            return "music";
        if (comic >= files * 0.7)
            return "manga";
        return "grid";
    }

    // ---- search control
    function setQuery(q) {
        if (q === query)
            return;
        query = q;
        if (q)
            acted = true;
        _searchChanged();
    }
    function toggleChip(id) {
        const c = Object.assign({}, chips);
        if (c[id])
            delete c[id];
        else
            c[id] = true;
        chips = c;
        acted = true;
        _searchChanged();
    }
    function setScope(sc) {
        if (sc === scope)
            return;
        scope = sc;
        _searchChanged();
    }
    // Enter: walk the folders below too
    function startDeep() {
        if (!filtering || deepActive || isVirtual)
            return;
        deep = true;
        _searchChanged();
    }
    function _searchChanged() {
        if (!filtering) {
            deep = false;
            _stopWalk();
            _setEntries(listing, false);
        } else if (deepActive) {
            _walkSoon.restart();
        } else {
            _stopWalk();
            _setEntries(_filtered(), false);
        }
    }
    // everything back to the plain folder (`apply` false when a navigation is about to replace the list)
    function clearSearch(apply) {
        const was = filtering || deep;
        query = "";
        chips = ({});
        scope = "folder";
        deep = false;
        searchOpen = false;
        _stopWalk();
        if (was && apply !== false)
            _setEntries(listing, false);
    }

    function _startWalk(quiet) {
        const sid = ++Fs.searchSeq;
        // one walk at a time in the helper: a tab that was still walking keeps what it has
        if (Fs.searchOwner && Fs.searchOwner !== tab)
            Fs.searchOwner._walkLost();
        Fs.searchOwner = tab;
        _sid = sid;
        searching = true;
        capped = false;
        _quiet = quiet === true;
        _acc = [];
        if (!_quiet) {
            results = [];
            _setEntries([], true);
        }
        Fs.request({ op: "search", sid: sid, path: searchRoot, query: query, hidden: Places.prefs.hidden, kinds: kindList, tags: tagList, limit: 3000 }, r => {
            if (r.error && sid === _sid) {
                searching = false;
                error = r.error;
            }
        });
    }
    function _walkLost() {
        _sid = 0;
        searching = false;
    }
    function _stopWalk() {
        _walkSoon.stop();
        if (Fs.searchOwner === tab) {
            Fs.searchOwner = null;
            if (_sid !== 0)
                Fs.request({ op: "search_cancel" });
        }
        _sid = 0;
        searching = false;
        capped = false;
        _acc = [];
        results = [];
    }
    // the user's sort over a list of entries (the helper sorted the folder; results come in walk order)
    function sorted(list) {
        const key = Places.prefs.sort, desc = Places.prefs.desc, ff = Places.prefs.foldersFirst;
        const byName = (a, b) => a.name.localeCompare(b.name, undefined, { numeric: true, sensitivity: "base" }) || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
        const out = list.slice();
        out.sort((a, b) => {
            if (ff && a.dir !== b.dir)
                return a.dir ? -1 : 1;
            let o = key === "size" ? a.size - b.size : key === "mtime" ? a.mtime - b.mtime : key === "kind" ? (a.kind < b.kind ? -1 : a.kind > b.kind ? 1 : 0) : 0;
            if (o === 0)
                o = byName(a, b);
            return desc ? -o : o;
        });
        return out;
    }
    function _onWalk(o) {
        if (o.entries && o.entries.length) {
            _acc = _acc.concat(o.entries);
            if (!_quiet) {
                results = _acc;
                _setEntries(_acc, false);
            }
        }
        if (o.done) {
            searching = false;
            capped = o.capped === true;
            if (Fs.searchOwner === tab)
                Fs.searchOwner = null;
            // in order, once it is all in; the selection and focus stay
            const sel = selection, cur = current;
            results = sorted(_acc);
            _setEntries(results, true, cur);
            const at = {};
            results.forEach(e => at[e.path] = true);
            const keep = {};
            Object.keys(sel).forEach(p => {
                if (at[p])
                    keep[p] = true;
            });
            if (Object.keys(keep).length)
                selection = keep;
            _quiet = false;
        }
    }
    // results re-sorted after a sort change, without walking again
    function _resortResults() {
        if (!deepActive || searching)
            return;
        const sel = selection, cur = current;
        results = sorted(results);
        _setEntries(results, true, cur);
        selection = Object.assign({}, sel);
    }
    // a result's folder, with the result selected
    function reveal(i) {
        const e = entryAt(i);
        if (!e)
            return;
        const where = e.parent || parentPathOf(e.path);
        clearSearch(false);
        go(where, "in");
        selectNext = [e.path];
    }
    function parentPathOf(p) {
        return p.slice(0, p.lastIndexOf("/")) || "/";
    }
    // typing waits a beat before a walk starts
    property Timer _walkSoon: Timer {
        interval: 180
        onTriggered: tab._startWalk(false)
    }

    // a press (`release` false) or a click on item i. A plain press on an item that is already part of a
    // larger selection keeps it (so it can be dragged as a group), and the click then narrows to that item.
    function pick(i, mods, release) {
        const ctrl = mods & Qt.ControlModifier, shift = mods & Qt.ShiftModifier;
        const e = entryAt(i);
        if (!e)
            return;
        if (!release) {
            if (shift)
                extend(i, ctrl);
            else if (ctrl)
                toggle(i);
            else if (!selection[e.path] || selCount <= 1)
                select(i);
            else {
                currentIndex = i;
                current = e.path;
            }
        } else if (!ctrl && !shift && selCount > 1) {
            select(i);
        }
    }
    // a plain click or arrow: just this one
    function select(i) {
        if (i < 0 || i >= entries.length)
            return;
        currentIndex = i;
        current = entries[i].path;
        anchor = current;
        const s = {};
        s[current] = true;
        selection = s;
    }
    // Ctrl+click: add or take out this one
    function toggle(i) {
        if (i < 0 || i >= entries.length)
            return;
        const p = entries[i].path;
        const s = Object.assign({}, selection);
        if (s[p])
            delete s[p];
        else
            s[p] = true;
        currentIndex = i;
        current = p;
        anchor = p;
        selection = s;
    }
    // Shift+click / Shift+arrow: everything from the anchor to here (`add` keeps what was selected before)
    function extend(i, add) {
        if (i < 0 || i >= entries.length)
            return;
        let a = entries.findIndex(e => e.path === anchor);
        if (a < 0)
            a = currentIndex >= 0 ? currentIndex : i;
        const s = add ? Object.assign({}, selection) : {};
        for (let k = Math.min(a, i); k <= Math.max(a, i); k++)
            s[entries[k].path] = true;
        if (!anchor)
            anchor = entries[a].path;
        currentIndex = i;
        current = entries[i].path;
        selection = s;
    }
    function selectAll() {
        if (!entries.length)
            return;
        if (currentIndex < 0)
            select(0);
        const s = {};
        entries.forEach(e => s[e.path] = true);
        selection = s;
    }
    // the rubber band: `paths` on top of `base` (what was selected when the band started)
    function setSelection(paths, base) {
        const s = Object.assign({}, base || {});
        paths.forEach(p => s[p] = true);
        selection = s;
    }
    function clearSelection() {
        selection = {};
        current = "";
        currentIndex = -1;
        anchor = "";
    }
    // back to just the focused item (Esc)
    function collapse() {
        if (currentIndex >= 0)
            select(currentIndex);
        else
            clearSelection();
    }
    function isSelected(p) {
        return selection[p] === true;
    }
    // the selection in listing order (the focused item alone when nothing else is)
    function selectedPaths() {
        const out = [];
        entries.forEach(e => {
            if (selection[e.path])
                out.push(e.path);
        });
        return out;
    }
    // where focus goes when the selection leaves the folder: the first item after it, else the one before
    function focusAfterRemoval() {
        let last = -1, first = -1;
        entries.forEach((e, k) => {
            if (selection[e.path]) {
                last = k;
                if (first < 0)
                    first = k;
            }
        });
        for (let k = last + 1; k < entries.length; k++)
            if (!selection[entries[k].path])
                return entries[k].path;
        for (let k = first - 1; k >= 0; k--)
            if (!selection[entries[k].path])
                return entries[k].path;
        return "";
    }
    function _applyNext(at) {
        const want = selectNext.filter(p => at[p]);
        if (!want.length)
            return;
        selectNext = [];
        const s = {};
        want.forEach(p => s[p] = true);
        current = want[want.length - 1];
        currentIndex = entries.findIndex(e => e.path === current);
        anchor = want[0];
        selection = s;
        if (renameNext && at[renameNext]) {
            renameError = "";
            renaming = renameNext;
        }
        renameNext = "";
    }

    // ---- file operations on the selection (Ops keeps the undo journal and the snackbar)
    function trashSelected() {
        const paths = selectedPaths();
        if (!paths.length)
            return;
        // in the Trash itself the only way on is gone for good, after asking
        if (inTrash) {
            Ops.askDelete(paths);
            return;
        }
        const next = focusAfterRemoval();
        if (next)
            selectNext = [next];
        Ops.trash(paths, tab);
    }
    function deleteSelected() {
        Ops.askDelete(selectedPaths());
    }
    function duplicateSelected() {
        const paths = selectedPaths();
        if (!paths.length || inTrash)
            return;
        Ops.duplicate(paths, r => {
            selectNext = (r.done || []).map(d => d.to);
            reload(false);
        });
    }
    // the clipboard: copy or cut the selection, paste into this folder (the pasted items come up selected)
    function copySelected(cut) {
        const paths = selectedPaths();
        if (paths.length && !(cut && inTrash))
            Ops.clip(paths, cut);
    }
    function paste() {
        if (inTrash || scattered)
            return;
        Ops.paste(path, r => {
            selectNext = (r.done || []).map(d => d.to);
            reload(false);
        });
    }
    function copyPath() {
        const paths = selectedPaths();
        if (!paths.length && isVirtual)
            return;
        Fs.copyText((paths.length ? paths : [path]).join("\n"));
        Ops.say(paths.length > 1 ? "Copied " + paths.length + " paths" : "Copied the path");
    }
    function newFolder() {
        if (inTrash || scattered)
            return;
        Ops.mkdir(path, p => {
            selectNext = [p];
            renameNext = p;
            reload(false);
        });
    }
    function newFile() {
        if (inTrash || scattered)
            return;
        Ops.mkfile(path, p => {
            selectNext = [p];
            renameNext = p;
            reload(false);
        });
    }
    function restoreSelected() {
        if (!inTrash)
            return;
        const ps = selectedPaths();
        if (ps.length)
            Ops.restore(ps, tab);
    }
    function emptyTrash() {
        if (!inTrash || !entries.length)
            return;
        Ops.askEmptyTrash(entries.map(e => e.path));
    }
    function entryAt(i) {
        return i >= 0 && i < entries.length ? entries[i] : null;
    }
    // the chooser's filter changed: show the listing again through it
    function refilter() {
        if (!deepActive && !isVirtual)
            _setEntries(_filtered(), false, current);
    }
    function open(i) {
        const e = entryAt(i);
        if (!e)
            return;
        if (picker && !e.dir)
            picker.activate(e);
        else if (e.dir)
            go(e.path, "in");
        else if (extractable(e) && !mountable(e))
            extract([e.path]);
        else
            Fs.open(e.path);
    }
    // ---- zip and archives (helper archive.rs, run as a job with the progress pill)
    // disk images open by mounting (Fs.open → the default handler, run.sh --mount); Extract stays in the menu
    function mountable(e) {
        return !!e && !e.dir && /\.iso$/i.test(e.name);
    }
    function extractable(e) {
        return !!e && !e.dir && /\.(zip|7z|rar|tar|tgz|tbz2?|txz|tzst|iso|tar\.(gz|bz2|xz|zst|lz4|lz)|gz|z|xz|lzma|bz2|zst|lz4)$/i.test(e.name);
    }
    // the selection can be zipped: it is not in the Trash, and sits in one folder
    function canCompress() {
        const ps = selectedPaths();
        if (!ps.length || inTrash)
            return false;
        const dir = p => p.slice(0, p.lastIndexOf("/"));
        return ps.every(p => dir(p) === dir(ps[0]));
    }
    function canExtract() {
        const sel = entries.filter(e => selection[e.path]);
        return sel.length > 0 && !inTrash && sel.every(extractable);
    }
    function _made(r) {
        const to = (r.done || []).map(d => d.to);
        if (to.length)
            selectNext = to;
        reload(false);
    }
    function compressSelected() {
        if (canCompress())
            Ops.archive("compress", selectedPaths(), _made);
    }
    function extract(paths) {
        Ops.archive("extract", paths, _made);
    }
    function extractSelected() {
        if (canExtract())
            extract(selectedPaths());
    }
    // the terminal, in this folder (or in the folder that is selected)
    function openTerminal(dir) {
        const d = dir || (isVirtual ? Places.home : path);
        Quickshell.execDetached(["kitty", "--directory", d]);
    }

    function startRename() {
        renameError = "";
        if (current && !inTrash)
            renaming = current;
    }
    function finishRename(name) {
        const from = renaming;
        if (!from)
            return;
        const old = from.slice(from.lastIndexOf("/") + 1);
        if (!name || name === old) {
            renaming = "";
            return;
        }
        Fs.request({ op: "rename", path: from, name: name }, r => {
            if (r.error) {
                renameError = r.error;
                return;
            }
            renaming = "";
            Ops.renamed(from, r.path);
            selectNext = [r.path];
            current = r.path;
            reload(false);
        });
    }

    function setView(v) {
        Places.setView(path, v);
    }

    // a watched folder changed: refresh quietly; if this one is gone, step up to the nearest one left
    property Connections _fs: Connections {
        target: Fs
        function onChanged(p, exists) {
            // the Trash shows every disk's trash; one going away (an unmount) only lists again
            if (tab.inTrash && Places.isTrashDir(p)) {
                tab.reload(false);
                return;
            }
            if (p !== tab.path)
                return;
            if (exists)
                tab.reload(false);
            else
                tab.goUp();
        }
        // a walk's matches (search events carry the id of the walk that sent them)
        function onEvent(o) {
            if (o.event === "search" && o.sid === tab._sid && tab._sid !== 0)
                tab._onWalk(o);
        }
    }
    // tags changed: a tag view lists again, and so do Recents and results (folders hear it from their watcher)
    property Connections _tags: Connections {
        target: Tags
        function onEdited() {
            if (tab.isVirtual)
                tab.reload(false);
            else if (tab.deepActive && !tab.searching)
                tab._startWalk(true);
        }
    }
    // a device's view lists again when it sends something
    property Connections _nearby: Connections {
        target: Nearby
        function onReceived(fingerprint) {
            if (tab.isDevice && fingerprint === tab.deviceFp)
                tab.reload(false);
        }
    }
    property Connections _prefs: Connections {
        target: Places
        // the places arrive after the first listing: the folder may be a Pictures / Videos / Music / manga one
        function onMediaChanged() {
            if (tab.path && !tab.isVirtual)
                tab.autoView = tab._detectView(tab.listing);
        }
        function onPrefsChanged() {
            const k = [Places.prefs.sort, Places.prefs.desc, Places.prefs.hidden, Places.prefs.foldersFirst].join();
            if (k !== tab._order && tab.path) {
                const hiddenChanged = Places.prefs.hidden !== tab._hid;
                tab._order = k;
                tab._hid = Places.prefs.hidden;
                // results only need sorting again (a walk, when hidden files came or went); the folder is listed again
                if (tab.deepActive && !hiddenChanged)
                    tab._resortResults();
                else
                    tab.reload(true);
            }
        }
    }
    // the order the listing was last fetched in (a stored value, not a binding, so a change is seen)
    property string _order: ""
    property bool _hid: false
    Component.onCompleted: {
        _order = [Places.prefs.sort, Places.prefs.desc, Places.prefs.hidden, Places.prefs.foldersFirst].join();
        _hid = Places.prefs.hidden;
    }
}
