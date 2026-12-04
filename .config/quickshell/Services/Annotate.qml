pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.Services
import "AnnotateGeom.js" as Geom

// Screen annotate: one drawing engine, two modes.
//   markup  edit a picture (a screenshot): draw, blur, crop, then copy it or save it over the file
//           (the original waits a day in Capture's trash folder; the toast's Undo puts it back)
//   live    draw over the running desktop; a snapshot saves the screen with the drawings into the
//           screenshot folder and shows Capture's result card
// The UI only binds to this and calls it. Coordinates are logical pixels of the document: the monitor
// in live mode, the picture divided by `scale` in markup. Items and their fields: scripts/annotate.py,
// which also flattens a document to a PNG. Geometry (hit tests, bounds, moves): AnnotateGeom.js.
Singleton {
    id: ann

    readonly property string runDir: Quickshell.env("XDG_RUNTIME_DIR") ? Quickshell.env("XDG_RUNTIME_DIR") : "/tmp"
    readonly property string origDir: Capture.trashDir + "/annotate-orig"
    readonly property string renderer: Quickshell.shellDir + "/scripts/annotate.py"
    property var toast: null
    // set by shell.qml once the annotate view is wired in; until then Capture's Edit keeps using satty
    property bool uiReady: false

    // ---- the document ----
    property string mode: ""            // "" | "markup" | "live"
    readonly property bool want: mode !== ""
    property string base: ""            // markup: the picture being edited
    property int baseW: 0               // its size in image px
    property int baseH: 0
    property real scale: 1              // image px per logical px
    readonly property real w: mode === "live" ? monitor.w : baseW / scale
    readonly property real h: mode === "live" ? monitor.h : baseH / scale
    property var monitor: ({ name: "", x: 0, y: 0, w: 0, h: 0, scale: 1 })
    property var items: []
    property var crop: null             // [x, y, w, h] or null
    property int rev: 0                 // bumped on every change of items / crop / sizes
    property string selected: ""
    readonly property var selectedItem: items.find(i => i.id === selected) || null
    // the number the next step badge gets
    readonly property int nextStep: items.reduce((m, i) => i.kind === "step" && typeof i.n === "number" ? Math.max(m, i.n) : m, 0) + 1
    property var _undo: []
    property var _redo: []
    readonly property bool canUndo: _undo.length > 0
    readonly property bool canRedo: _redo.length > 0
    // the state before a run of transient updates (a drag), pushed once on settle()
    property var _pending: null
    // the size the UI measured for each text item: { id: { w, h } }
    property var _sizes: ({})
    // items the eraser is going over: { id: true }; the UI draws them faded, finishErase() removes them
    property var dying: ({})

    // ---- tools (remembered) ----
    readonly property var tools: ["select", "pen", "highlight", "line", "arrow", "rect", "ellipse", "text", "step", "blur", "pixelate", "eraser", "crop"]
    property string tool: "pen"
    property string color: ""           // "" = Colors.primary at the time an item is added
    property real width: 4
    property int fadeSecs: 0            // live: drawings vanish this long after they were made (0 = never; pinned stay)
    property bool clickThrough: false   // live: the pointer goes to the windows below

    // ---- jobs ----
    property bool busy: false           // a flatten / save / snapshot is running
    property bool hiding: false         // live snapshot: the UI must hide itself while grim reads the screen
    property string error: ""
    property string lastOut: ""         // the last file saved (the edited picture, or the snapshot once Capture filed it)
    property bool _awaitSnap: false

    signal opened()
    signal closed()

    function _say(text, action, cb) {
        if (toast)
            toast.showToast(text, action || "", cb || null);
    }
    function _fail(text) {
        error = text;
        busy = false;
        hiding = false;
        _say(text);
    }
    function q(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
    // the screenshot picker or the OCR snip own the screen while they are up
    readonly property bool _othersUp: Capture.phase !== "idle" || Ocr.phase === "capturing" || Ocr.phase === "selecting"

    // ---- opening and closing ----
    function openMarkup(path) {
        const p = path || (Capture.last && Capture.last.kind === "photo" ? Capture.last.path || "" : "");
        if (p === "") {
            _say("Nothing to mark up");
            return;
        }
        if (mode !== "" || _othersUp || probe.running)
            return;
        probe.target = "markup";
        probe.path = p;
        probe.command = ["sh", "-c", '"$1" monitors -j; echo @@@; magick identify -format "%w %h" "$2[0]"', "sh", Capture.hyprctl, p];
        probe.running = true;
    }
    function openLive() {
        if (mode !== "" || _othersUp || probe.running || fsDrop.running)
            return;
        probe.target = "live";
        probe.path = "";
        probe.command = ["sh", "-c", '"$1" monitors -j; echo @@@; "$1" clients -j', "sh", Capture.hyprctl];
        probe.running = true;
    }
    Process {
        id: probe
        property string target: ""
        property string path: ""
        stdout: StdioCollector {
            onStreamFinished: ann._opened(probe.target, probe.path, text)
        }
    }
    // Hyprland 0.57 draws new Overlay layers invisible over a fullscreen window (see Capture._snapshot).
    // Unset fullscreen while live annotate is active, and restore it on close().
    property string _fsRestore: ""
    function _fsCall(addr, action) {
        return 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "' + action + '", window = "address:0x' + addr + '" })';
    }
    Process {
        id: fsDrop
        onExited: ann._finishOpen("live")
    }
    Process {
        id: fsRestore
    }
    function _finishOpen(target) {
        _reset();
        mode = target;
        opened();
    }
    function _opened(target, path, text) {
        const parts = text.split("@@@");
        let mon = null;
        try {
            const ms = JSON.parse(parts[0]);
            mon = ms.find(m => m.focused) || ms[0];
        } catch (e) {}
        if (!mon) {
            _fail("Could not read the monitors");
            return;
        }
        const sc = mon.scale || 1;
        monitor = { name: mon.name, x: mon.x, y: mon.y, w: Math.round(mon.width / sc), h: Math.round(mon.height / sc), scale: sc };
        if (target === "markup") {
            const m = /(\d+) (\d+)/.exec(parts[1] || "");
            if (!m) {
                _fail("That picture could not be opened");
                return;
            }
            base = path;
            baseW = Number(m[1]);
            baseH = Number(m[2]);
            scale = sc;
        } else {
            base = "";
            baseW = Math.round(mon.width);
            baseH = Math.round(mon.height);
            scale = sc;
            let fsw = null;
            try {
                const clients = JSON.parse(parts[1] || "[]");
                const visWs = mon.activeWorkspace ? mon.activeWorkspace.id : -1;
                fsw = clients.find(c => c.mapped && !c.hidden && c.monitor === mon.id && c.workspace && c.workspace.id === visWs && c.fullscreen >= 2);
            } catch (e) {}
            if (fsw && fsw.address) {
                _fsRestore = String(fsw.address).replace(/^0x/, "");
                fsDrop.command = [Capture.hyprctl, "dispatch", _fsCall(_fsRestore, "unset")];
                fsDrop.running = true;
                return;
            }
        }
        _finishOpen(target);
    }
    function _reset() {
        items = [];
        crop = null;
        selected = "";
        dying = ({});
        _undo = [];
        _redo = [];
        _pending = null;
        _sizes = ({});
        error = "";
        clickThrough = false;
        rev++;
    }
    function close() {
        if (mode === "")
            return;
        mode = "";
        base = "";
        hiding = false;
        _reset();
        if (_fsRestore !== "") {
            const addr = _fsRestore;
            _fsRestore = "";
            fsRestore.command = [Capture.hyprctl, "dispatch", _fsCall(addr, "set")];
            fsRestore.running = true;
        }
        closed();
    }

    // ---- editing (every change goes through commit, so undo works) ----
    function uid() { return Date.now().toString(36) + Math.random().toString(36).slice(2, 6); }
    function _state() { return { items: items, crop: crop }; }
    function commit(nextItems, nextCrop) {
        settle();
        _undo = _undo.concat([_state()]).slice(-200);
        _redo = [];
        items = nextItems;
        if (nextCrop !== undefined)
            crop = nextCrop;
        _changed();
    }
    function _changed() {
        if (selected !== "" && !items.some(i => i.id === selected))
            selected = "";
        rev++;
    }
    function undo() {
        settle();
        if (_undo.length === 0)
            return;
        _redo = _redo.concat([_state()]);
        const s = _undo[_undo.length - 1];
        _undo = _undo.slice(0, -1);
        items = s.items;
        crop = s.crop;
        _changed();
    }
    function redo() {
        settle();
        if (_redo.length === 0)
            return;
        _undo = _undo.concat([_state()]);
        const s = _redo[_redo.length - 1];
        _redo = _redo.slice(0, -1);
        items = s.items;
        crop = s.crop;
        _changed();
    }
    // a run of transient updates (a drag, a resize) ends: one undo step for all of it
    function settle() {
        if (_pending === null)
            return;
        _undo = _undo.concat([_pending]).slice(-200);
        _redo = [];
        _pending = null;
    }
    function clear() {
        if (items.length > 0 || crop !== null)
            commit([], null);
    }

    // add an item (fields per scripts/annotate.py; id, at (ms made) and a missing colour / width / step number are filled in).
    // Returns its id, or "" when it is not drawable.
    function add(item) {
        const it = Object.assign({}, item);
        it.id = uid();
        it.at = Date.now();
        if (it.c === undefined && it.kind !== "blur" && it.kind !== "pixelate")
            it.c = color !== "" ? color : Colors.primary.toString();
        if (it.w === undefined && ["pen", "highlight", "line", "arrow", "rect", "ellipse"].indexOf(it.kind) >= 0)
            it.w = it.kind === "highlight" ? Math.max(16, width * 4) : width;
        if (it.kind === "step" && it.n === undefined)
            it.n = nextStep;
        const why = Geom.invalid(it);
        if (why !== "") {
            error = why;
            return "";
        }
        commit(items.concat([it]));
        return it.id;
    }
    // change fields of an item. transient: part of a drag, settle() makes it one undo step
    function update(id, patch, transient) {
        const i = items.findIndex(x => x.id === id);
        if (i < 0)
            return false;
        const next = items.slice();
        next[i] = Object.assign({}, items[i], patch, { id: id });
        if (Geom.invalid(next[i]) !== "")
            return false;
        _apply(next, transient);
        return true;
    }
    function move(id, dx, dy, transient) {
        const i = items.findIndex(x => x.id === id);
        if (i < 0)
            return false;
        const next = items.slice();
        next[i] = Geom.moved(items[i], dx, dy);
        _apply(next, transient);
        return true;
    }
    function _apply(next, transient) {
        if (transient) {
            if (_pending === null)
                _pending = _state();
            items = next;
            _changed();
        } else {
            commit(next);
        }
    }
    function remove(id) {
        if (items.some(i => i.id === id))
            commit(items.filter(i => i.id !== id));
    }
    // bring an item to the top / send it to the bottom
    function raise(id, top) {
        const it = items.find(i => i.id === id);
        if (!it)
            return;
        const rest = items.filter(i => i.id !== id);
        commit(top === false ? [it].concat(rest) : rest.concat([it]));
    }
    function select(id) { selected = items.some(i => i.id === id) ? id : ""; }
    function measured(id, w, h) {
        const s = _sizes[id];
        if (s && s.w === w && s.h === h)
            return;
        const n = Object.assign({}, _sizes);
        n[id] = { w: w, h: h };
        _sizes = n;
        rev++;
    }
    function bounds(id) {
        const it = items.find(i => i.id === id);
        return it ? Geom.bounds(it, _sizes) : null;
    }
    // the topmost item under (x, y), or ""
    function hitTest(x, y, tol) {
        const t = tol === undefined ? 6 : tol;
        for (let i = items.length - 1; i >= 0; i--)
            if (Geom.hits(items[i], x, y, t, _sizes))
                return items[i].id;
        return "";
    }

    // ---- eraser: whole items go ----
    function eraseAt(x, y, r) {
        const rad = r === undefined ? width * 2 + 6 : r;
        let hit = null;
        for (const it of items)
            if (!dying[it.id] && Geom.hits(it, x, y, rad, _sizes)) {
                if (!hit)
                    hit = Object.assign({}, dying);
                hit[it.id] = true;
            }
        if (hit)
            dying = hit;
    }
    // a fast drag skips items between two pointer events: step along the way
    function eraseAlong(ax, ay, bx, by, r) {
        const rad = r === undefined ? width * 2 + 6 : r;
        const n = Math.max(1, Math.ceil(Math.hypot(bx - ax, by - ay) / Math.max(2, rad / 2)));
        for (let i = 1; i <= n; i++)
            eraseAt(ax + (bx - ax) * i / n, ay + (by - ay) * i / n, rad);
    }
    function finishErase() {
        const gone = dying;
        dying = ({});
        if (Object.keys(gone).length > 0)
            commit(items.filter(i => !gone[i.id]));
    }

    // ---- tools ----
    function setTool(t) {
        if (tools.indexOf(t) < 0)
            return;
        tool = t;
        _savePrefs();
    }
    function setColor(c) { color = String(c); _savePrefs(); }
    function setWidth(v) { width = Math.max(1, Math.min(64, Number(v) || width)); _savePrefs(); }
    function setFade(s) { fadeSecs = Math.max(0, Math.round(Number(s) || 0)); _savePrefs(); }
    // crop: [x, y, w, h] in document px, null for none; one undo step
    function setCrop(r) {
        let c = null;
        if (r) {
            const n = Geom.norm(r);
            const x0 = Math.max(0, n[0]), y0 = Math.max(0, n[1]);
            const x1 = Math.min(w, n[0] + n[2]), y1 = Math.min(h, n[1] + n[3]);
            if (x1 - x0 < 4 || y1 - y0 < 4)
                return;
            c = [x0, y0, x1 - x0, y1 - y0];
        }
        commit(items, c);
    }
    function toggleClickThrough() {
        if (mode === "live")
            clickThrough = !clickThrough;
    }
    function pin(id, on) { update(id, { pin: on !== false }); }

    // live: drawings past their time fade out (the UI animates; this removes them, outside undo)
    Timer {
        interval: 250
        repeat: true
        running: ann.mode === "live" && ann.fadeSecs > 0 && ann.items.length > 0
        onTriggered: {
            const limit = Date.now() - ann.fadeSecs * 1000;
            const keep = ann.items.filter(i => i.pin || i.at > limit || i.id === ann.selected);
            if (keep.length !== ann.items.length) {
                ann.items = keep;
                ann._changed();
            }
        }
    }

    // ---- flattening ----
    function doc(baseOverride) {
        return { base: baseOverride !== undefined ? baseOverride : (base || null), w: w, h: h, scale: scale,
                 crop: crop, items: items.map(i => { const o = Object.assign({}, i); delete o.id; delete o.at; delete o.pin; return o; }) };
    }
    // jobs run one at a time: { doc, out, done(ok, info) }
    property var _queue: []
    function _flatten(d, out, done) {
        _queue = _queue.concat([{ doc: d, out: out, done: done }]);
        if (_queue.length === 1)
            _next();
    }
    function _next() {
        if (_queue.length === 0)
            return;
        docFile.path = runDir + "/qs-annotate-" + Date.now() + ".json";
        docFile.setText(JSON.stringify(_queue[0].doc));
    }
    function _jobDone(ok, info) {
        const j = _queue[0];
        _queue = _queue.slice(1);
        Quickshell.execDetached(["rm", "-f", docFile.path]);
        if (j)
            j.done(ok, info);
        _next();
    }
    FileView {
        id: docFile
        printErrors: false
        onSaved: {
            flat.command = ["python3", "-I", ann.renderer, docFile.path, ann._queue[0].out];
            flat.running = true;
        }
        onSaveFailed: ann._jobDone(false, { error: "Could not write the drawing" })
    }
    Process {
        id: flat
        stdout: StdioCollector {
            onStreamFinished: {
                let r = null;
                try {
                    r = JSON.parse(text.trim().split("\n").pop());
                } catch (e) {}
                ann._jobDone(!!(r && r.ok), r || { error: "The picture could not be made" });
            }
        }
    }

    // ---- results ----
    // the picture with the drawings on the clipboard
    function copy() {
        if (mode === "" || busy)
            return;
        if (mode === "live") {
            _snap("copy");
            return;
        }
        busy = true;
        error = "";
        const out = runDir + "/qs-annotate-copy-" + Date.now() + ".png";
        _flatten(doc(), out, (ok, r) => {
            busy = false;
            if (!ok) {
                _fail(r.error || "Could not copy");
                return;
            }
            Capture.lastCopy = Date.now();
            Quickshell.execDetached(["sh", "-c", "wl-copy -t image/png < " + q(out) + "; rm -f " + q(out)]);
            _say("Copied the image");
        });
    }
    // markup: write the picture over the file (keeping the original for Undo), then close unless keepOpen.
    // live: the same as snapshot()
    function save(keepOpen) {
        if (mode === "" || busy)
            return;
        if (mode === "live") {
            _snap("save");
            return;
        }
        busy = true;
        error = "";
        const path = base;
        const tmp = runDir + "/qs-annotate-out-" + Date.now() + ".png";
        _flatten(doc(), tmp, (ok, r) => {
            if (!ok) {
                _fail(r.error || "Could not save");
                return;
            }
            saver.path = path;
            saver.keepOpen = !!keepOpen;
            saver.orig = origDir + "/" + Date.now() + "-" + path.split("/").pop();
            saver.command = ["sh", "-c",
                'mkdir -p "$3" && cp -f "$1" "$4" && mv -f "$2" "$1" && find "$3" -type f -mtime +1 -delete; ' +
                'echo "$(magick identify -format "%w %h" "$1")|$(stat -c %s "$1")"',
                "sh", path, tmp, origDir, saver.orig];
            saver.running = true;
        });
    }
    Process {
        id: saver
        property string path: ""
        property string orig: ""
        property bool keepOpen: false
        stdout: StdioCollector {
            onStreamFinished: {
                const m = /^(\d+) (\d+)\|(\d+)/.exec(text.trim());
                ann.busy = false;
                if (!m) {
                    ann._fail("Could not save");
                    return;
                }
                const path = saver.path, orig = saver.orig;
                ann.lastOut = path;
                ann._touchLast(path, { w: Number(m[1]), h: Number(m[2]), bytes: Number(m[3]) });
                ann._say("Saved", "Undo", () => ann.undoSave(path, orig));
                if (saver.keepOpen) {
                    // the file now holds the drawings: go on editing the new picture
                    ann.baseW = Number(m[1]);
                    ann.baseH = Number(m[2]);
                    ann._reset();
                } else {
                    ann.close();
                }
            }
        }
    }
    // the card shows the edited picture (a new `ts` makes it load the file again)
    function _touchLast(path, patch) {
        const l = Capture.last;
        if (l && l.path === path)
            Capture.last = Object.assign({}, l, patch, { ts: Date.now(), edited: Date.now() });
    }
    function undoSave(path, orig) {
        undoProc.path = path;
        undoProc.command = ["sh", "-c", 'mv -f "$2" "$1" && echo "$(magick identify -format "%w %h" "$1")|$(stat -c %s "$1")"', "sh", path, orig];
        undoProc.running = true;
    }
    Process {
        id: undoProc
        property string path: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const m = /^(\d+) (\d+)\|(\d+)/.exec(text.trim());
                if (m)
                    ann._touchLast(undoProc.path, { w: Number(m[1]), h: Number(m[2]), bytes: Number(m[3]) });
                ann._say(m ? "Put the original back" : "The original is gone");
            }
        }
    }

    // live: the screen with the drawings, into the screenshot folder (Capture's card shows it)
    function snapshot() {
        if (mode === "live")
            _snap("save");
    }
    function _snap(then) {
        if (busy || Capture.phase !== "idle")
            return;
        busy = true;
        error = "";
        hiding = true;
        grabber.then = then;
        grabber.frame = runDir + "/qs-annotate-frame-" + Date.now() + ".png";
        // two frames for the overlay to go away before grim reads the screen
        hideWait.restart();
    }
    Timer {
        id: hideWait
        interval: 120
        onTriggered: {
            grabber.command = ["grim", "-o", ann.monitor.name, grabber.frame];
            grabber.running = true;
        }
    }
    Process {
        id: grabber
        property string then: ""
        property string frame: ""
        onExited: code => {
            ann.hiding = false;
            if (code !== 0) {
                Quickshell.execDetached(["rm", "-f", grabber.frame]);
                ann._fail("Could not read the screen");
                return;
            }
            const frame = grabber.frame, then = grabber.then;
            const out = ann.runDir + "/qs-annotate-snap-" + Date.now() + ".png";
            ann._flatten(ann.doc(frame), out, (ok, r) => {
                Quickshell.execDetached(["rm", "-f", frame]);
                ann.busy = false;
                if (!ok) {
                    Quickshell.execDetached(["rm", "-f", out]);
                    ann._fail(r.error || "Could not make the picture");
                    return;
                }
                if (then === "copy") {
                    Capture.lastCopy = Date.now();
                    Quickshell.execDetached(["sh", "-c", "wl-copy -t image/png < " + ann.q(out) + "; rm -f " + ann.q(out)]);
                    ann._say("Copied the image");
                } else {
                    // Capture names it, files it, copies it and shows its card
                    ann._awaitSnap = true;
                    Capture._savePhoto(out, { label: "Annotated screen" });
                }
            });
        }
    }

    // Capture files the snapshot under its own name: that is the file to report
    Connections {
        target: Capture
        function onLastChanged() {
            if (!ann._awaitSnap || !Capture.last)
                return;
            ann._awaitSnap = false;
            if (Capture.last.path && !Capture.last.error)
                ann.lastOut = Capture.last.path;
        }
    }

    // ---- remembered tool settings ----
    function _savePrefs() {
        prefsAdapter.tool = tool;
        prefsAdapter.color = color;
        prefsAdapter.width = width;
        prefsAdapter.fadeSecs = fadeSecs;
        prefs.writeAdapter();
    }
    FileView {
        id: prefs
        path: Paths.state + "/annotate.json"
        printErrors: false
        blockLoading: true
        atomicWrites: true
        onLoaded: {
            if (ann.tools.indexOf(prefsAdapter.tool) >= 0)
                ann.tool = prefsAdapter.tool;
            ann.color = prefsAdapter.color;
            if (prefsAdapter.width > 0)
                ann.width = prefsAdapter.width;
            ann.fadeSecs = Math.max(0, prefsAdapter.fadeSecs);
        }
        JsonAdapter {
            id: prefsAdapter
            property string tool: "pen"
            property string color: ""
            property real width: 4
            property int fadeSecs: 0
        }
    }

    // ---- IPC (for tests and binds) ----
    IpcHandler {
        target: "annotate"
        function markup(path: string): void { ann.openMarkup(path); }
        function live(): void { ann.openLive(); }
        function toggleLive(): void { if (ann.mode === "live") ann.close(); else ann.openLive(); }
        function close(): void { ann.close(); }
        function add(json: string): string {
            try {
                return ann.add(JSON.parse(json));
            } catch (e) {
                return "";
            }
        }
        function update(id: string, json: string): bool {
            try {
                return ann.update(id, JSON.parse(json));
            } catch (e) {
                return false;
            }
        }
        function move(id: string, dx: real, dy: real): bool { return ann.move(id, dx, dy); }
        function remove(id: string): void { ann.remove(id); }
        function hit(x: real, y: real): string { return ann.hitTest(x, y); }
        function erase(x: real, y: real): void { ann.eraseAt(x, y); ann.finishErase(); }
        function undo(): void { ann.undo(); }
        function redo(): void { ann.redo(); }
        function clear(): void { ann.clear(); }
        function tool(t: string): void { ann.setTool(t); }
        function color(c: string): void { ann.setColor(c); }
        function width(v: real): void { ann.setWidth(v); }
        function crop(x: real, y: real, w: real, h: real): void { ann.setCrop(w > 0 && h > 0 ? [x, y, w, h] : null); }
        function clickThrough(): void { ann.toggleClickThrough(); }
        function fade(s: int): void { ann.setFade(s); }
        function copy(): void { ann.copy(); }
        function save(): void { ann.save(false); }
        function snapshot(): void { ann.snapshot(); }
        function state(): string {
            return JSON.stringify({ mode: ann.mode, base: ann.base, baseW: ann.baseW, baseH: ann.baseH, scale: ann.scale,
                                    w: ann.w, h: ann.h, monitor: ann.monitor, crop: ann.crop, items: ann.items, selected: ann.selected,
                                    canUndo: ann.canUndo, canRedo: ann.canRedo, tool: ann.tool, color: ann.color, width: ann.width,
                                    fadeSecs: ann.fadeSecs, clickThrough: ann.clickThrough, busy: ann.busy, hiding: ann.hiding,
                                    error: ann.error, lastOut: ann.lastOut, nextStep: ann.nextStep });
        }
    }
}
