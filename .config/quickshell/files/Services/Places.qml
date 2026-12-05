pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.Services

// The sidebar's places (from the helper) and the remembered view settings: sort, hidden files and a view
// (grid / list / a media layout, or none = automatic) per folder, in Paths.state/files-prefs.json.
// Favorites = the built-in rows (Recents, Home, the XDG folders, the manga roots; each can be hidden, the list
// is in prefs.hiddenPlaces) and then the user's pins: GTK's bookmarks file, written whole through the helper
// (bookmarks.rs) and followed when another app changes it. A pin of a built-in folder stays in the file but
// isn't shown twice.
Singleton {
    id: places

    property string home: Quickshell.env("HOME")
    property var favorites: []
    property var disks: []
    // every line of the bookmarks file: { uri, label, path (null: not a local folder), name, exists }
    property var pins: []
    // the built-in rows as shown (Recents first, then Vault when gocryptfs is installed), and the pins as shown (local, not a built-in again)
    readonly property bool _vaultAvailable: Vault.state !== "missing"
    readonly property var builtins: {
        const head = [{ name: "Recents", path: recents, icon: "schedule" }];
        if (_vaultAvailable)
            head.push({ name: "Vault", path: Vault.root, icon: "lock", vault: true });
        return head.concat(favorites);
    }
    readonly property var shownBuiltins: builtins.filter(b => (prefs.hiddenPlaces || []).indexOf(b.path) < 0)
    readonly property var shownPins: pins.filter(p => p.path && !builtins.some(b => b.path === p.path))
    property string trash: ""
    // every trash's files/ folder (the home one + each disk's own .Trash-$uid): the Trash place lists them all
    property var trashes: []
    function isTrashDir(dir) {
        return dir === trash || trashes.indexOf(dir) >= 0;
    }
    function inAnyTrash(path) {
        return [trash].concat(trashes).some(t => t !== "" && (path === t || path.startsWith(t + "/")));
    }
    // the pseudo folder of the files opened lately (a tab's path while it shows them)
    readonly property string recents: "recents:"
    // folders that get a media layout on their own: { pictures, videos, music, manga: [roots] }
    property var media: ({ pictures: "", videos: "", music: "", manga: [] })

    // { sort, desc, hidden, foldersFirst, preview (the preview pane is open), views: { "<path>": "grid" | "list" } }
    property var prefs: ({ sort: "name", desc: false, hidden: false, foldersFirst: true, preview: false, views: {} })
    property bool _loaded: false

    // unmount a disc image mounted from Finder (mountimage.sh --eject) and drop it from the sidebar; `done(ok)`
    function eject(path, done) {
        _ejecting = path;
        ejector.command = [Quickshell.shellDir.replace(/\/+$/, "") + "/mountimage.sh", "--eject", path];
        ejector.done = done || null;
        ejector.running = true;
    }
    property string _ejecting: ""
    Process {
        id: ejector
        property var done: null
        onExited: code => {
            places._ejecting = "";
            places.refresh();
            if (done)
                done(code === 0);
        }
    }
    function refresh() {
        Fs.request({ op: "places" }, r => {
            if (r.error)
                return;
            home = r.home;
            // only a real change: each new list re-creates the sidebar's rows
            if (JSON.stringify(r.favorites) !== JSON.stringify(favorites))
                favorites = r.favorites;
            _setPins(r.pins || []);
            if (JSON.stringify(r.disks) !== JSON.stringify(disks))
                disks = r.disks;
            trash = r.trash;
            if (JSON.stringify(r.trashes || []) !== JSON.stringify(trashes))
                trashes = r.trashes || [];
            media = r.media || media;
        });
    }

    // the view chosen for this folder ("" = none: the tab picks one from the folder)
    function viewFor(path) {
        return prefs.views[path] || "";
    }
    function set(key, value) {
        const p = Object.assign({}, prefs);
        p[key] = value;
        prefs = p;
        save.restart();
    }
    // view "" = automatic again
    function setView(path, view) {
        const v = Object.assign({}, prefs.views);
        if (view === "")
            delete v[path];
        else
            v[path] = view;
        set("views", v);
    }

    // ---- Favorites
    function isBuiltin(path) {
        return builtins.some(b => b.path === path);
    }
    // in the sidebar now (a hidden built-in isn't)
    function isPinned(path) {
        return shownBuiltins.some(b => b.path === path) || shownPins.some(p => p.path === path);
    }
    function canPin(path) {
        return !!path && path !== recents && !inAnyTrash(path) && !Nearby.isDevicePath(path);
    }
    // a pin that was just added (its row folds in), for a moment
    property string arrived: ""
    Timer {
        id: arrivedClear
        interval: 1000
        onTriggered: places.arrived = ""
    }
    function _setPins(list) {
        if (JSON.stringify(list) !== JSON.stringify(pins))
            pins = list;
    }
    // the list goes to the helper whole; the sidebar changes when it comes back (a few ms)
    function _write(list) {
        Fs.request({ op: "bookmarks_set", items: list.map(p => p.uri ? { uri: p.uri, label: p.label } : { path: p.path, label: p.label || "" }) }, r => {
            if (r.error)
                Ops.say("Couldn't save the Favorites: " + r.error);
            else
                _setPins(r.pins);
        });
    }
    function _name(p) {
        return p === "/" ? "/" : p.slice(p.lastIndexOf("/") + 1);
    }
    // the full list's index for a place among the shown pins (`at` = shown count or -1: after the last)
    function _fullIndex(list, at) {
        const shown = list.filter(p => p.path && !favorites.some(f => f.path === p.path));
        if (at < 0 || at >= shown.length)
            return shown.length ? list.indexOf(shown[shown.length - 1]) + 1 : list.length;
        return list.indexOf(shown[at]);
    }
    // pin folders at a shown position (-1: the end); a hidden built-in shows again instead, a pin already there moves.
    // Says what it did, with Undo
    function pin(paths, at) {
        paths = paths.filter(p => canPin(p) && paths.indexOf(p) === paths.lastIndexOf(p));
        if (typeof at !== "number" || isNaN(at))
            at = -1;
        if (!paths.length)
            return;
        const before = pins, hiddenBefore = prefs.hiddenPlaces || [];
        const fresh = paths.filter(p => !isPinned(p));
        const unhide = paths.filter(p => isBuiltin(p));
        // from the menu or keys a pin already there stays put; a drop on a seam moves it there
        const add = paths.filter(p => !isBuiltin(p) && (at >= 0 || !before.some(b => b.path === p)));
        if (unhide.length)
            set("hiddenPlaces", hiddenBefore.filter(h => unhide.indexOf(h) < 0));
        if (add.length) {
            // a pin moving down past its own old place lands one higher once it's out of the list
            const shownBefore = shownPins;
            let k = at;
            if (k >= 0)
                k -= shownBefore.slice(0, k).filter(p => add.indexOf(p.path) >= 0).length;
            const list = before.filter(p => add.indexOf(p.path) < 0);
            const i = _fullIndex(list, k);
            const old = p => before.find(b => b.path === p);
            list.splice(i, 0, ...add.map(p => old(p) || { path: p, label: "" }));
            const first = add.find(p => !old(p));
            if (first) {
                arrived = first;
                arrivedClear.restart();
            }
            _write(list);
        }
        if (!fresh.length && at < 0) {
            Ops.say(paths.length === 1 ? "“" + _name(paths[0]) + "” is already in Favorites" : "Already in Favorites");
            return;
        }
        if (fresh.length)
            Ops.say((fresh.length === 1 ? "Added “" + _name(fresh[0]) + "”" : "Added " + fresh.length + " folders") + " to Favorites",
                    Ops._push({ kind: "pins", before: before, hidden: hiddenBefore, undone: "Took it out of Favorites again" }));
    }
    // a pin out of the file, a built-in hidden; Undo puts it back
    function unpin(path) {
        const before = pins, hiddenBefore = prefs.hiddenPlaces || [];
        if (isBuiltin(path))
            set("hiddenPlaces", hiddenBefore.concat([path]));
        else
            _write(before.filter(p => p.path !== path));
        const name = (builtins.find(b => b.path === path) || pins.find(p => p.path === path) || { name: _name(path) }).name;
        Ops.say("Removed “" + name + "” from Favorites", Ops._push({ kind: "pins", before: before, hidden: hiddenBefore, undone: "Put “" + name + "” back in Favorites" }));
    }
    // drop a pin quietly (no snackbar, no undo): the Vault took that folder in and it is gone
    function forgetPin(path) {
        if (pins.some(p => p.path === path))
            _write(pins.filter(p => p.path !== path));
    }
    // reorder: the shown pin `from` to shown slot `to` (counted with it still in the list); false: nothing moved
    function movePin(from, to) {
        const shown = shownPins;
        if (from < 0 || from >= shown.length || to < 0 || to === from || to === from + 1)
            return false;
        const p = shown[from];
        const list = pins.filter(x => x !== p);
        const k = to > from ? to - 1 : to;
        list.splice(_fullIndex(list, k), 0, p);
        _write(list);
        return true;
    }
    // "" = the folder's own name again
    function renamePin(path, label) {
        const p = pins.find(x => x.path === path);
        if (!p || label.trim() === p.label)
            return;
        _write(pins.map(x => x === p ? Object.assign({}, x, { label: label.trim() }) : x));
    }
    function setShown(path, shown) {
        const h = (prefs.hiddenPlaces || []).filter(x => x !== path);
        if (!shown)
            h.push(path);
        set("hiddenPlaces", h);
    }
    // Undo of a pins step (Ops.undo)
    function restorePins(e) {
        _write(e.before);
        set("hiddenPlaces", e.hidden);
    }

    Component.onCompleted: refresh()
    // another app (or a write of ours) changed the bookmarks file
    Connections {
        target: Fs
        function onEvent(o) {
            if (o.event === "bookmarks")
                places.refresh();
        }
    }
    // free space moves and disks come and go; cheap enough to ask again now and then
    Timer {
        interval: 30000
        repeat: true
        running: Fs.ready
        onTriggered: places.refresh()
    }

    FileView {
        id: file
        path: Paths.state + "/files-prefs.json"
        printErrors: false
        onLoaded: {
            try {
                places.prefs = Object.assign({}, places.prefs, JSON.parse(text()));
            } catch (e) {}
            places._loaded = true;
        }
        onLoadFailed: places._loaded = true
    }
    Timer {
        id: save
        interval: 400
        onTriggered: {
            if (!places._loaded)
                return;
            // the Vault's folders keep their views for this run only: their names never reach the disk
            const p = Object.assign({}, places.prefs);
            p.views = {};
            Object.keys(places.prefs.views || {}).forEach(k => {
                if (!Vault.inside(k))
                    p.views[k] = places.prefs.views[k];
            });
            file.setText(JSON.stringify(p, null, 1));
        }
    }
}
