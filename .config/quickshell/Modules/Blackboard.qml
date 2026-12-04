pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components

// A blackboard (SUPER + B): a dark board over the screen to scribble on, type on and paste pictures and
// text into. Strokes, pictures and text boxes share one z-ordered list, so you can draw over a picture.
// Everything is kept in $state/blackboard (board.json + img/) until cleared.
//
// Keys: b pen, e eraser, t text, v move (or hold Space), 1 2 3 size, Ctrl+Z / Ctrl+Shift+Z (Ctrl+Y) undo /
// redo, Ctrl+V pastes a picture or text, Enter types into the selected text box, Delete removes the
// selection, Esc deselects and then closes. The right button erases with any tool (strokes only).
Scope {
    id: root

    property bool isOpen: false
    property string screenName: ""

    // ---- tools ----
    property string tool: "pen"             // pen | eraser | text | move
    property bool spaceHeld: false
    readonly property string mode: spaceHeld ? "move" : tool
    property int colorIdx: 0
    property int sizeIdx: 1
    property bool chip: true                // new text boxes sit on a tonal chip
    // colour roles, so strokes follow the matugen palette
    readonly property var colorRoles: ["on_surface", "primary", "tertiary", "error", "secondary"]
    readonly property var penSizes: [3, 6, 12]
    readonly property var eraserSizes: [16, 32, 64]
    readonly property var textSizes: [22, 34, 54]
    readonly property color penColor: Colors[colorRoles[colorIdx]]
    // a text box on its chip: the role's container, with the matching on-container colour for the text
    function chipColor(role) {
        return role === "on_surface" ? Colors.surface_container_highest : (Colors[role + "_container"] ?? Colors.surface_container_highest);
    }
    function chipText(role) {
        return role === "on_surface" ? Colors.on_surface : (Colors["on_" + role + "_container"] ?? Colors.on_surface);
    }
    function padH(bg) { return bg ? 16 : 4; }
    function padV(bg) { return bg ? 8 : 2; }
    // how wide a box that fits its text may get: 60 % of the board, and never past its right edge
    function textCap(x, bg) {
        return Math.max(120, Math.min(boardW * 0.6, boardW - x - 2 * padH(bg) - 16));
    }

    // ---- the board ----
    // { id, kind: "stroke", c: role, w, p: [x, y, …], b: [x, y, w, h] } | { id, kind: "image", file, x, y, w, h }
    // | { id, kind: "text", t, x, y, w (box width, 0 = fits the text), c: role, s: size index, bg: on a chip }
    property var items: []
    readonly property var selItem: selected !== "" ? items.find(i => i.id === selected) ?? null : null
    readonly property bool selText: !!selItem && selItem.kind === "text"
    property var textSize: ({})             // id → { w, h } of each text box as laid out (for hit tests)
    property string editing: ""             // the text box being typed into ("" = none)
    property var editAt: null               // its { id, x, y, w, c, s, bg, t, fresh } while editing
    // the board's size, also while it is closed (a paste or an OCR result can land then): the screen less the inset
    readonly property real boardW: board.width > 100 ? board.width : (win.screen ? win.screen.width : 1920) - 48
    readonly property real boardH: board.height > 100 ? board.height : (win.screen ? win.screen.height : 1080) - 48
    property var undoStack: []
    property var redoStack: []
    property string selected: ""            // id of the selected picture
    property var dying: ({})                // strokes the eraser has touched during this drag
    property var drag: null                 // { id, x, y, w, h } while a picture moves or resizes
    property var livePts: []                // the stroke being drawn
    property bool fadeIn: false             // items that come back by undo / redo fade in
    property string freshId: ""             // a picture that was just pasted springs in
    property bool styleOpen: false
    property bool fabMenuOpen: false
    property bool exporting: false
    property string hint: ""
    property bool _loaded: false
    readonly property string dir: Paths.state + "/blackboard"
    readonly property bool hasStyle: mode !== "move" || selText

    // leaving the Text tool finishes the box being typed; Move without a text selection closes Style
    onModeChanged: {
        if (mode !== "text")
            commitEdit();
        if (!hasStyle)
            styleOpen = false;
    }
    onHasStyleChanged: if (!hasStyle) styleOpen = false

    function uid() {
        return Date.now().toString(36) + Math.random().toString(36).slice(2, 7);
    }
    function open() {
        const m = Hyprland.focusedMonitor;
        screenName = m ? m.name : "";
        isOpen = true;
    }
    function close() {
        isOpen = false;
    }
    function commit(next) {
        const u = undoStack.slice();
        u.push(items);
        if (u.length > 100)
            u.shift();
        undoStack = u;
        redoStack = [];
        items = next;
        changed();
    }
    function changed() {
        sync();
        if (selected !== "" && !items.some(i => i.id === selected))
            selected = "";
        saveTimer.restart();
    }
    function undo() {
        if (undoStack.length === 0)
            return;
        const u = undoStack.slice();
        const prev = u.pop();
        redoStack = redoStack.concat([items]);
        undoStack = u;
        fadeIn = true;
        items = prev;
        changed();
        fadeIn = false;
    }
    function redo() {
        if (redoStack.length === 0)
            return;
        const r = redoStack.slice();
        const next = r.pop();
        undoStack = undoStack.concat([items]);
        redoStack = r;
        fadeIn = true;
        items = next;
        changed();
        fadeIn = false;
    }
    function clear() {
        fabMenuOpen = false;
        if (items.length > 0) {
            commit([]);
            say("Cleared — Ctrl+Z to undo");
        }
    }
    function exportBoard(copyOnly) {
        fabMenuOpen = false;
        styleOpen = false;
        if (items.length === 0) {
            say("Board is empty");
            return;
        }
        commitEdit();
        selected = "";
        exporting = true;
        Qt.callLater(() => {
            board.grabToImage(result => {
                exporting = false;
                const tmp = Paths.cache + "/blackboard-export-" + Date.now() + ".png";
                if (!result.saveToFile(tmp)) {
                    say("Couldn't export board");
                    return;
                }
                if (copyOnly) {
                    Quickshell.execDetached(["sh", "-c", "wl-copy --type image/png < \"$1\" && rm -f \"$1\"", "sh", tmp]);
                    say("Copied to clipboard");
                } else {
                    const stamp = Qt.formatDateTime(new Date(), "yyyy-MM-dd_hh-mm-ss");
                    const destDir = Quickshell.env("HOME") + "/Pictures/screenshots";
                    const dest = destDir + "/blackboard-" + stamp + ".png";
                    Quickshell.execDetached(["sh", "-c", "mkdir -p \"$1\" && mv \"$2\" \"$3\"", "sh", destDir, tmp, dest]);
                    say("Saved to Pictures/screenshots");
                }
            });
        });
    }
    function removeSelected() {
        if (selected === "")
            return;
        const id = selected;
        selected = "";
        commit(items.filter(i => i.id !== id));
    }
    function say(text) {
        hint = text;
        hintTimer.restart();
    }

    // the delegates follow `items` through a ListModel, so a change touches only the rows that changed
    ListModel { id: boardModel }
    property var _shown: []
    function sync() {
        const want = items, ids = {};
        for (const it of want)
            ids[it.id] = true;
        for (let i = _shown.length - 1; i >= 0; i--)
            if (!ids[_shown[i].id]) {
                boardModel.remove(i);
                _shown.splice(i, 1);
            }
        for (let i = 0; i < want.length; i++) {
            const it = want[i];
            if (i < _shown.length && _shown[i].id === it.id) {
                if (_shown[i] !== it) {
                    boardModel.setProperty(i, "json", JSON.stringify(it));
                    _shown[i] = it;
                }
                continue;
            }
            const j = _shown.findIndex(s => s.id === it.id);
            if (j > i) {
                boardModel.remove(j);
                _shown.splice(j, 1);
            }
            boardModel.insert(i, { iid: it.id, json: JSON.stringify(it) });
            _shown.splice(i, 0, it);
        }
    }

    // ---- pen ----
    function finishStroke() {
        const pts = livePts;
        livePts = [];
        if (pts.length === 0)
            return;
        const w = penSizes[sizeIdx];
        const flat = [];
        let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
        for (const p of pts) {
            flat.push(Math.round(p.x * 10) / 10, Math.round(p.y * 10) / 10);
            x0 = Math.min(x0, p.x); y0 = Math.min(y0, p.y);
            x1 = Math.max(x1, p.x); y1 = Math.max(y1, p.y);
        }
        // a tap leaves a dot
        if (pts.length === 1)
            flat.push(flat[0] + 0.1, flat[1]);
        const h = w / 2 + 1;
        commit(items.concat([{ id: uid(), kind: "stroke", c: colorRoles[colorIdx], w: w, p: flat,
                               b: [x0 - h, y0 - h, x1 - x0 + 2 * h, y1 - y0 + 2 * h] }]));
    }

    // ---- eraser: whole strokes go ----
    function segDist(px, py, ax, ay, bx, by) {
        const dx = bx - ax, dy = by - ay;
        const l = dx * dx + dy * dy;
        const t = l > 0 ? Math.max(0, Math.min(1, ((px - ax) * dx + (py - ay) * dy) / l)) : 0;
        const cx = ax + t * dx - px, cy = ay + t * dy - py;
        return Math.sqrt(cx * cx + cy * cy);
    }
    function eraseAt(x, y) {
        const r = eraserSizes[sizeIdx] / 2;
        let hit = null;
        for (const it of items) {
            if (it.kind !== "stroke" || dying[it.id])
                continue;
            const b = it.b;
            if (x < b[0] - r || y < b[1] - r || x > b[0] + b[2] + r || y > b[1] + b[3] + r)
                continue;
            const p = it.p, reach = r + it.w / 2;
            for (let k = 0; k + 3 < p.length; k += 2) {
                if (segDist(x, y, p[k], p[k + 1], p[k + 2], p[k + 3]) <= reach) {
                    if (!hit)
                        hit = Object.assign({}, dying);
                    hit[it.id] = true;
                    break;
                }
            }
        }
        if (hit)
            dying = hit;
    }
    // a fast drag would skip strokes between two pointer events: step along the way
    function eraseAlong(ax, ay, bx, by) {
        const step = eraserSizes[sizeIdx] / 4;
        const n = Math.max(1, Math.ceil(Math.hypot(bx - ax, by - ay) / step));
        for (let i = 1; i <= n; i++)
            eraseAt(ax + (bx - ax) * i / n, ay + (by - ay) * i / n);
    }
    function finishErase() {
        const gone = dying;
        if (Object.keys(gone).length > 0)
            commit(items.filter(i => !gone[i.id]));
        dying = ({});
    }

    // ---- pictures and text boxes ----
    function geomOf(it) {
        if (drag && drag.id === it.id)
            return drag;
        if (it.kind === "text") {
            const s = textSize[it.id] ?? { w: 120, h: 48 };
            return { x: it.x, y: it.y, w: s.w, h: s.h };
        }
        return it;
    }
    // the topmost picture or text box under (x, y)
    function objectAt(x, y) {
        for (let i = items.length - 1; i >= 0; i--) {
            const it = items[i];
            if (it.kind === "stroke" || it.id === editing)
                continue;
            const g = geomOf(it);
            if (x >= g.x && y >= g.y && x <= g.x + g.w && y <= g.y + g.h)
                return it;
        }
        return null;
    }
    // a picture's handle is a 28 px circle on the bottom-right corner, a text box's a pill on the middle of
    // its right edge; both take presses a little beyond their edge
    function onHandle(it, x, y) {
        const g = geomOf(it);
        if (it.id !== selected)
            return false;
        return it.kind === "text" ? Math.abs(x - (g.x + g.w)) <= 14 && Math.abs(y - (g.y + g.h / 2)) <= 24
                                  : Math.hypot(x - (g.x + g.w), y - (g.y + g.h)) <= 22;
    }
    // the selected picture when (x, y) is on its resize handle; the handle works with every tool
    function handleAt(x, y) {
        const it = selected !== "" ? items.find(i => i.id === selected) : null;
        return it && onHandle(it, x, y) ? it : null;
    }
    function paste() {
        if (pasteProc.running)
            return;
        pasteProc.file = "img-" + Date.now() + ".png";
        pasteProc.running = true;
    }
    function place(file, iw, ih) {
        const W = root.boardW, H = root.boardH;
        const s = Math.min(1, W * 0.6 / iw, H * 0.6 / ih);
        const w = Math.round(iw * s), h = Math.round(ih * s);
        // pastes in a row step down and right instead of landing on one another
        const n = items.filter(i => i.kind === "image" && Math.abs(i.x - (W - i.w) / 2) < 2 && Math.abs(i.y - (H - i.h) / 2) < 2).length;
        const id = uid();
        freshId = id;
        commit(items.concat([{ id: id, kind: "image", file: file, x: Math.round((W - w) / 2) + 24 * n,
                               y: Math.round((H - h) / 2) + 24 * n, w: w, h: h }]));
        freshId = "";
        selected = id;
    }
    function clampGeom(g) {
        const W = root.boardW, H = root.boardH;
        g.x = Math.max(Math.min(0, W - g.w), Math.min(Math.max(0, W - g.w), g.x));
        g.y = Math.max(Math.min(0, H - g.h), Math.min(Math.max(0, H - g.h), g.y));
        return g;
    }
    function finishDrag() {
        const g = drag;
        if (!g)
            return;
        const it = items.find(i => i.id === g.id);
        if (it && it.kind === "text") {
            // a move keeps the box's own width (0 = fits its text); a resize sets it
            const p = g.act === "resize" ? { w: g.w } : { x: g.x, y: g.y };
            if (Object.keys(p).some(k => it[k] !== p[k]))
                commit(items.map(i => i.id === g.id ? Object.assign({}, i, p) : i));
        } else if (it && (it.x !== g.x || it.y !== g.y || it.w !== g.w || it.h !== g.h)) {
            commit(items.map(i => i.id === g.id ? Object.assign({}, i, { x: g.x, y: g.y, w: g.w, h: g.h }) : i));
        }
        drag = null;
    }
    function select(id) {
        selected = id;
        // a selected text box shows its style in the toolbar, so the next pick restyles it
        const it = selItem;
        if (it && it.kind === "text") {
            colorIdx = Math.max(0, colorRoles.indexOf(it.c));
            sizeIdx = it.s;
            chip = it.bg;
        }
    }

    // ---- text boxes ----
    function measured(id, w, h) {
        textSize[id] = { w: w, h: h };
    }
    // a new box at (px, py) puts its first line's middle on the point; an existing one is edited in place
    function beginEdit(it, px, py) {
        if (editing !== "")
            commitEdit();
        selected = "";
        if (it) {
            editAt = { id: it.id, x: it.x, y: it.y, w: it.w, c: it.c, s: it.s, bg: it.bg, t: it.t, fresh: false };
        } else {
            const bg = chip;
            editAt = { id: uid(), x: Math.round(px - padH(bg)), y: Math.round(py - padV(bg) - textSizes[sizeIdx] * 0.7),
                       w: 0, c: colorRoles[colorIdx], s: sizeIdx, bg: bg, t: "", fresh: true };
        }
        editing = editAt.id;
        editor.startAt(it ? Qt.point(px - it.x, py - it.y) : null);
    }
    function commitEdit() {
        const e = editAt;
        if (!e)
            return;
        const t = editor.text.replace(/\s+$/, "");
        editing = "";
        editAt = null;
        keys.forceActiveFocus();
        const old = items.find(i => i.id === e.id);
        const box = { id: e.id, kind: "text", t: t, x: e.x, y: e.y, w: e.w, c: e.c, s: e.s, bg: e.bg };
        if (t === "") {
            if (old)
                commit(items.filter(i => i.id !== e.id));
            return;
        }
        if (!old)
            commit(items.concat([box]));
        else if (["t", "w", "c", "s", "bg"].some(k => old[k] !== box[k]))
            commit(items.map(i => i.id === e.id ? Object.assign({}, i, box) : i));
        select(e.id);
    }
    // a colour, size or chip pick restyles the box being typed or the selected one; false when there is none
    function restyle(patch) {
        if (editing !== "") {
            editAt = Object.assign({}, editAt, patch);
            return true;
        }
        const it = selItem;
        if (!it || it.kind !== "text" || (mode !== "text" && mode !== "move"))
            return false;
        if (Object.keys(patch).some(k => it[k] !== patch[k]))
            commit(items.map(i => i.id === it.id ? Object.assign({}, i, patch) : i));
        return true;
    }
    function addText(t, x, y, w, sel) {
        const W = root.boardW, H = root.boardH;
        const id = uid();
        freshId = id;
        commit(items.concat([{ id: id, kind: "text", t: t, x: Math.round(Math.max(0, Math.min(W - Math.max(w, 160), x))),
                               y: Math.round(Math.max(0, Math.min(H - 60, y))), w: Math.round(w),
                               c: colorRoles[colorIdx], s: sizeIdx, bg: chip }]));
        freshId = "";
        if (sel)
            select(id);
        return id;
    }
    // pasted text lands at the pointer (or the middle); long text gets a wrapping width
    function placeText(raw) {
        const t = String(raw).slice(0, 10000).replace(/\s+$/, "");
        if (t.trim() === "") {
            say("Nothing to paste");
            return;
        }
        const W = root.boardW, H = root.boardH;
        const w = t.length > 40 ? Math.min(640, W * 0.5) : 0;
        const on = ink.containsMouse;
        // pastes in a row in the middle step down and right instead of landing on one another
        const x0 = Math.round(W / 2 - (w > 0 ? w : 240) / 2), y0 = Math.round(H / 2 - 40);
        let n = 0;
        while (!on && items.some(i => i.kind === "text" && i.x === x0 + 24 * n && i.y === y0 + 24 * n))
            n++;
        addText(t, on ? ink.mouseX : x0 + 24 * n, on ? ink.mouseY : y0 + 24 * n, w, true);
    }

    // ---- storage ----
    Timer {
        id: saveTimer
        interval: 500
        onTriggered: store.setText(JSON.stringify({ v: 1, items: root.items }))
    }
    Timer {
        id: hintTimer
        interval: 2200
        onTriggered: root.hint = ""
    }
    FileView {
        id: store
        path: root.dir + "/board.json"
        printErrors: false
        blockLoading: true
        onLoaded: {
            if (root._loaded)
                return;
            root._loaded = true;
            try {
                const d = JSON.parse(text());
                if (d && Array.isArray(d.items)) {
                    root.items = d.items;
                    root.sync();
                }
            } catch (e) {
                console.warn("blackboard: unreadable board.json: " + e);
            }
        }
        onLoadFailed: root._loaded = true
    }
    // pictures nothing points at any more (the undo history is gone after a restart) are deleted on start
    Process {
        id: gcProc
        running: true
        command: ["sh", "-c", "mkdir -p \"$1/img\" && ls -1 \"$1/img\"", "sh", root.dir]
        stdout: StdioCollector {
            onStreamFinished: {
                const used = {};
                for (const it of root.items)
                    if (it.kind === "image")
                        used[it.file] = true;
                const stale = text.split("\n").filter(f => f !== "" && !used[f]).map(f => root.dir + "/img/" + f);
                if (stale.length > 0)
                    Quickshell.execDetached(["rm", "-f"].concat(stale));
            }
        }
    }
    Process {
        id: pasteProc
        property string file: ""
        // an image type on the clipboard is saved as is and prints "I"; otherwise plain text prints "T" and the
        // text; with neither it exits 3
        command: ["sh", "-c",
            "mkdir -p \"$1/img\" || exit 1; t=$(wl-paste --list-types 2>/dev/null) || exit 3; " +
            "if m=$(printf '%s\\n' \"$t\" | grep -m1 -x 'image/png' || printf '%s\\n' \"$t\" | grep -m1 '^image/'); then " +
            "wl-paste --no-newline --type \"$m\" > \"$1/img/$2\" && [ -s \"$1/img/$2\" ] || { rm -f \"$1/img/$2\"; exit 1; }; echo I; exit 0; fi; " +
            "m=$(printf '%s\\n' \"$t\" | grep -m1 -x 'text/plain;charset=utf-8' || printf '%s\\n' \"$t\" | grep -m1 -x 'UTF8_STRING' " +
            "|| printf '%s\\n' \"$t\" | grep -m1 '^text/plain') || exit 3; " +
            "echo T; wl-paste --no-newline --type \"$m\" | head -c 60000",
            "sh", root.dir, file]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.startsWith("I\n")) {
                    probe.file = pasteProc.file;
                    probe.source = "file://" + root.dir + "/img/" + pasteProc.file;
                } else if (text.startsWith("T\n")) {
                    root.placeText(text.slice(2));
                }
            }
        }
        onExited: code => {
            if (code !== 0)
                root.say(code === 3 ? "Nothing to paste" : "Couldn't paste that");
        }
    }
    IpcHandler {
        target: "blackboard"

        function toggle(): void {
            if (root.isOpen)
                root.close();
            else
                root.open();
        }
        function open(): void {
            root.open();
        }
        function close(): void {
            root.close();
        }
        function clear(): void {
            root.clear();
        }
        function paste(): void {
            root.paste();
        }
        function undo(): void {
            root.undo();
        }
        // a text box at the middle of the board, for testing
        function text(t: string): void {
            root.addText(t, root.boardW / 2 - 120, root.boardH / 2 - 40, 0, true);
        }
        function select(id: string): void {
            root.select(id);
        }
        function copyBoard(): void {
            root.exportBoard(true);
        }
        function saveBoard(): void {
            root.exportBoard(false);
        }
        function setStyleOpen(v: bool): void {
            root.styleOpen = v;
            if (v)
                root.fabMenuOpen = false;
        }
        function setFabMenuOpen(v: bool): void {
            root.fabMenuOpen = v;
            if (v)
                root.styleOpen = false;
        }
        function dump(): string {
            return JSON.stringify({ open: root.isOpen, items: root.items.length, strokes: root.items.filter(i => i.kind === "stroke").length,
                                    images: root.items.filter(i => i.kind === "image").length, rows: boardModel.count,
                                    undo: root.undoStack.length, redo: root.redoStack.length, tool: root.mode, file: store.path,
                                    selected: root.selected, drag: root.drag, editing: root.editing,
                                    pictures: root.items.filter(i => i.kind === "image").map(i => [i.id, i.x, i.y, i.w, i.h]),
                                    texts: root.items.filter(i => i.kind === "text").map(i => [i.id, i.t, i.x, i.y, i.w, i.c, i.s, i.bg,
                                                                                               root.textSize[i.id] ?? null]) });
        }
    }

    PanelWindow {
        id: win
        screen: Quickshell.screens.find(s => s.name === root.screenName) ?? Quickshell.screens[0]
        WlrLayershell.namespace: "quickshell:blackboard"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        visible: root.isOpen || stage.openT > 0.001

        Connections {
            target: root
            function onIsOpenChanged() {
                root.styleOpen = false;
                root.fabMenuOpen = false;
                root.spaceHeld = false;
                root.commitEdit();
                if (root.isOpen) {
                    Qt.callLater(() => keys.forceActiveFocus());
                } else if (saveTimer.running) {
                    // closing writes what is pending at once
                    saveTimer.stop();
                    store.setText(JSON.stringify({ v: 1, items: root.items }));
                }
            }
        }

        // reads a pasted picture's size before it is placed
        Image {
            id: probe
            property string file: ""
            visible: false
            asynchronous: true
            onStatusChanged: {
                if (status === Image.Ready && file !== "") {
                    root.place(file, Math.max(1, implicitWidth), Math.max(1, implicitHeight));
                    file = "";
                    source = "";
                } else if (status === Image.Error) {
                    root.say("Couldn't read the image");
                    Quickshell.execDetached(["rm", "-f", root.dir + "/img/" + file]);
                    file = "";
                }
            }
        }

        Item {
            id: stage
            anchors.fill: parent

            // 0 = closed, 1 = open; the scrim, the board and the toolbar derive from this one value
            property real openT: root.isOpen ? 1 : 0
            Behavior on openT {
                NumberAnimation {
                    duration: root.isOpen ? Motion.expressiveDefaultSpatialDuration : Motion.short4
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: root.isOpen ? Motion.expressiveDefaultSpatial : Motion.emphasizedAccelerate
                }
            }

            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Colors.scrim, 0.55)
                opacity: Math.max(0, Math.min(1, stage.openT))
            }
            // the margin around the board swallows the pointer (closing is Esc or the close button)
            MouseArea { anchors.fill: parent }

            Elevation {
                anchors.fill: card
                radius: card.radius
                level: 3
                opacity: card.opacity
                scale: card.scale
            }
            Rectangle {
                id: card
                anchors.fill: parent
                anchors.margins: 24
                radius: Motion.shapeExtraLarge
                color: Qt.darker(Colors.surface_container_lowest, 1.6)
                opacity: Math.max(0, Math.min(1, stage.openT * 1.5))
                scale: 0.94 + 0.06 * stage.openT

                // ---- keys ----
                Item {
                    id: keys
                    focus: root.isOpen
                    Keys.onPressed: event => {
                        const ctrl = event.modifiers & Qt.ControlModifier;
                        const shift = event.modifiers & Qt.ShiftModifier;
                        if (ctrl && event.key === Qt.Key_Z)
                            shift ? root.redo() : root.undo();
                        else if (ctrl && event.key === Qt.Key_Y)
                            root.redo();
                        else if (ctrl && event.key === Qt.Key_V)
                            root.paste();
                        else if (ctrl)
                            return;
                        else if (event.key === Qt.Key_B || event.key === Qt.Key_P)
                            root.tool = "pen";
                        else if (event.key === Qt.Key_E)
                            root.tool = "eraser";
                        else if (event.key === Qt.Key_V)
                            root.tool = "move";
                        else if (event.key === Qt.Key_T)
                            root.tool = "text";
                        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            // Enter types into the selected text box
                            if (root.selText)
                                root.beginEdit(root.selItem, root.selItem.x + 1e6, root.selItem.y + 1e6);
                            else
                                return;
                        } else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_3) {
                            root.sizeIdx = event.key - Qt.Key_1;
                            root.restyle({ s: root.sizeIdx });
                        } else if (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace)
                            root.removeSelected();
                        else if (event.key === Qt.Key_Space) {
                            if (!event.isAutoRepeat)
                                root.spaceHeld = true;
                        } else if (event.key === Qt.Key_Escape) {
                            if (root.fabMenuOpen)
                                root.fabMenuOpen = false;
                            else if (root.styleOpen)
                                root.styleOpen = false;
                            else if (root.selected !== "")
                                root.selected = "";
                            else
                                root.close();
                        } else
                            return;
                        event.accepted = true;
                    }
                    Keys.onReleased: event => {
                        if (event.key === Qt.Key_Space && !event.isAutoRepeat) {
                            root.spaceHeld = false;
                            event.accepted = true;
                        }
                    }
                }

                // ---- the drawing surface, rounded like the card ----
                Item {
                    id: board
                    anchors.fill: parent
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: boardMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }

                    // opaque board backing so grabToImage exports with the blackboard surface
                    Rectangle {
                        anchors.fill: parent
                        color: card.color
                    }

                    MouseArea {
                        id: ink
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        property string act: ""          // pen | eraser | move | resize while pressed
                        property real lastX: 0
                        property real lastY: 0
                        property var grab: null
                        readonly property var hoverObj: (root.mode === "move" || root.mode === "text") && containsMouse ? root.objectAt(mouseX, mouseY) : null
                        readonly property var handleObj: containsMouse && root.selected !== "" ? root.handleAt(mouseX, mouseY) : null
                        readonly property bool overHandle: handleObj !== null
                        readonly property bool textResize: act === "resize" ? (root.drag && root.selText) : (act === "" && overHandle && handleObj.kind === "text")
                        cursorShape: textResize ? Qt.SizeHorCursor
                            : act === "resize" || (act === "" && overHandle) ? Qt.SizeFDiagCursor
                            : act === "move" ? Qt.ClosedHandCursor
                            : root.mode === "text" ? Qt.IBeamCursor
                            : root.mode !== "move" ? Qt.BlankCursor
                            : hoverObj ? Qt.OpenHandCursor : Qt.ArrowCursor

                        function startDrag(it, a, m) {
                            const g = root.geomOf(it);
                            act = a;
                            grab = { mx: m.x, my: m.y, x: g.x, y: g.y, w: g.w, h: g.h };
                            root.drag = { id: it.id, act: a, x: g.x, y: g.y, w: g.w, h: g.h };
                        }
                        onPressed: m => {
                            root.styleOpen = false;
                            root.fabMenuOpen = false;
                            lastX = m.x;
                            lastY = m.y;
                            // a press outside the box being typed only finishes it
                            if (root.editing !== "") {
                                act = "";
                                root.commitEdit();
                                return;
                            }
                            keys.forceActiveFocus();
                            const handle = m.button === Qt.LeftButton ? root.handleAt(m.x, m.y) : null;
                            if (handle) {
                                startDrag(handle, "resize", m);
                            } else if (m.button === Qt.RightButton || root.mode === "eraser") {
                                act = "eraser";
                                root.eraseAt(m.x, m.y);
                            } else if (root.mode === "text") {
                                // a text box is edited where it was clicked; anywhere else starts a new one
                                act = "";
                                const it = root.objectAt(m.x, m.y);
                                root.beginEdit(it && it.kind === "text" ? it : null, m.x, m.y);
                            } else if (root.mode === "move") {
                                const it = root.objectAt(m.x, m.y);
                                if (!it) {
                                    root.selected = "";
                                    act = "";
                                    return;
                                }
                                root.select(it.id);
                                startDrag(it, "move", m);
                            } else {
                                act = "pen";
                                root.selected = "";
                                root.livePts = [Qt.point(m.x, m.y)];
                            }
                        }
                        onPositionChanged: m => {
                            if (act === "pen") {
                                if (Math.hypot(m.x - lastX, m.y - lastY) < 1.5)
                                    return;
                                root.livePts = root.livePts.concat([Qt.point(m.x, m.y)]);
                            } else if (act === "eraser") {
                                root.eraseAlong(lastX, lastY, m.x, m.y);
                            } else if (act === "move") {
                                root.drag = root.clampGeom({ id: root.drag.id, act: "move", x: Math.round(grab.x + m.x - grab.mx), y: Math.round(grab.y + m.y - grab.my),
                                                             w: grab.w, h: grab.h });
                            } else if (act === "resize" && root.selText) {
                                // a text box's handle sets its width; the text rewraps and the height follows
                                const w = Math.max(80, Math.min(Math.max(grab.w, board.width - grab.x), grab.w + m.x - grab.mx));
                                root.drag = { id: root.drag.id, act: "resize", x: grab.x, y: grab.y, w: Math.round(w), h: grab.h };
                            } else if (act === "resize") {
                                // where the corner should be, relative to the top-left: under the pointer, keeping the
                                // offset from where the handle was grabbed so nothing jumps on press
                                const vx = grab.w + m.x - grab.mx;
                                const vy = grab.h + m.y - grab.my;
                                // never past the board's right and bottom edges, never below 24 px a side
                                const maxW = Math.max(grab.w, board.width - grab.x), maxH = Math.max(grab.h, board.height - grab.y);
                                let w, h;
                                if (m.modifiers & Qt.ShiftModifier) {
                                    // Shift: free, the corner sits exactly on the pointer
                                    w = Math.max(24, Math.min(maxW, vx));
                                    h = Math.max(24, Math.min(maxH, vy));
                                } else {
                                    // proportional: the point on the picture's diagonal closest to the pointer
                                    const k0 = (vx * grab.w + vy * grab.h) / (grab.w * grab.w + grab.h * grab.h);
                                    const k = Math.max(24 / grab.w, 24 / grab.h, Math.min(maxW / grab.w, maxH / grab.h, k0));
                                    w = grab.w * k;
                                    h = grab.h * k;
                                }
                                root.drag = { id: root.drag.id, act: "resize", x: grab.x, y: grab.y, w: Math.round(w), h: Math.round(h) };
                            } else {
                                return;
                            }
                            lastX = m.x;
                            lastY = m.y;
                        }
                        function finish() {
                            if (act === "pen")
                                root.finishStroke();
                            else if (act === "eraser")
                                root.finishErase();
                            else if (act === "move" || act === "resize")
                                root.finishDrag();
                            act = "";
                        }
                        onReleased: finish()
                        onCanceled: finish()
                        // a double click on a text box types into it with the Move tool too
                        onDoubleClicked: m => {
                            if (root.mode !== "move" || m.button !== Qt.LeftButton)
                                return;
                            const it = root.objectAt(m.x, m.y);
                            if (it && it.kind === "text") {
                                root.drag = null;
                                act = "";
                                root.beginEdit(it, m.x, m.y);
                            }
                        }
                    }

                    // strokes, pictures and text boxes, bottom to top
                    Repeater {
                        model: boardModel
                        delegate: Item {
                            id: cell
                            required property string iid
                            required property string json
                            readonly property var d: JSON.parse(json)
                            readonly property bool isImage: d.kind === "image"
                            readonly property bool isText: d.kind === "text"
                            readonly property var dragG: root.drag && root.drag.id === iid ? root.drag : null
                            readonly property var g: isImage ? (dragG ?? d) : isText ? (dragG ?? d)
                                                            : { x: d.b[0], y: d.b[1], w: d.b[2], h: d.b[3] }
                            // a text box's width while its handle is dragged, else its own (0 = fits the text)
                            readonly property real boxW: isText ? (dragG && dragG.act === "resize" ? dragG.w : d.w) : 0
                            // the laid-out size of a text box, set by its component
                            property real tw: 0
                            property real th: 0
                            onTwChanged: if (isText) root.measured(iid, tw, th)
                            onThChanged: if (isText) root.measured(iid, tw, th)
                            readonly property bool sel: !isText && !isImage ? false : root.selected === iid
                            readonly property bool gone: root.dying[iid] === true
                            x: g.x
                            y: g.y
                            width: isText ? tw : g.w
                            height: isText ? th : g.h

                            // enter (undo / redo / paste) and exit (the eraser) motion
                            readonly property bool _enter: root.fadeIn || root.freshId === iid
                            SpringValue {
                                id: kS
                                target: 1
                                stiffness: 380
                                ratio: 0.8
                                epsilon: 0.002
                            }
                            Component.onCompleted: if (cell._enter) { kS.jump(0); kS.target = 1; }
                            readonly property real k: kS.value
                            property real alive: gone ? 0 : 1
                            Behavior on alive { NumberAnimation { duration: Motion.short4; easing.type: Easing.OutCubic } }
                            // the box being typed into hides behind its editor
                            property real shownT: root.editing === iid ? 0 : 1
                            Behavior on shownT { Fade {} }
                            SpringValue {
                                id: selScaleS
                                target: cell.sel ? 1.015 : 1
                                stiffness: 380
                                ratio: 0.8
                                epsilon: 0.001
                            }
                            opacity: Math.max(0, Math.min(1, k)) * alive * shownT
                            scale: (0.9 + 0.1 * k) * (0.85 + 0.15 * alive) * selScaleS.value

                            Loader {
                                anchors.fill: parent
                                sourceComponent: cell.isImage ? imageC : cell.isText ? textC : strokeC
                            }

                            Component {
                                id: textC
                                Item {
                                    id: tbox
                                    readonly property real ph: root.padH(cell.d.bg)
                                    readonly property real pv: root.padV(cell.d.bg)
                                    // auto width: the text's own, up to 60 % of the board
                                    readonly property real autoW: Math.min(root.textCap(cell.g.x, cell.d.bg), Math.ceil(measure.implicitWidth) + 4)
                                    readonly property real textW: cell.boxW > 0 ? Math.max(20, cell.boxW - 2 * ph) : autoW
                                    Binding { target: cell; property: "tw"; value: tbox.textW + 2 * tbox.ph }
                                    Binding { target: cell; property: "th"; value: Math.ceil(txt.contentHeight) + 2 * tbox.pv }

                                    Elevation {
                                        anchors.fill: parent
                                        radius: Motion.shapeLarge
                                        level: cell.sel ? 3 : 1
                                        opacity: cell.d.bg ? 1 : 0
                                        visible: opacity > 0.01
                                        Behavior on opacity { Fade {} }
                                    }
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: Motion.shapeLarge
                                        color: cell.d.bg ? root.chipColor(cell.d.c) : (cell.sel ? Qt.alpha(Colors.on_surface, 0.06) : "transparent")
                                        Behavior on color { ColorFade {} }
                                    }
                                    Text {
                                        id: measure
                                        visible: false
                                        text: cell.d.t
                                        font: txt.font
                                        textFormat: Text.PlainText
                                    }
                                    Text {
                                        id: txt
                                        x: tbox.ph
                                        y: tbox.pv
                                        width: tbox.textW
                                        text: cell.d.t
                                        textFormat: Text.PlainText
                                        wrapMode: Text.Wrap
                                        color: cell.d.bg ? root.chipText(cell.d.c) : (Colors[cell.d.c] ?? Colors.on_surface)
                                        font.family: Typography.familyJp
                                        font.pixelSize: root.textSizes[cell.d.s] ?? root.textSizes[1]
                                        font.weight: Font.Bold
                                        Behavior on color { ColorFade {} }
                                    }

                                    // width handle, on the middle of the right edge
                                    SpringValue {
                                        id: tSelS
                                        target: cell.sel ? 1 : 0.4
                                        stiffness: 380
                                        ratio: 0.8
                                        epsilon: 0.002
                                    }
                                    Rectangle {
                                        x: parent.width - width / 2
                                        y: (parent.height - height) / 2
                                        width: 12
                                        height: Math.min(32, Math.max(18, parent.height - 16))
                                        radius: Motion.shapeFull
                                        color: Colors.primary
                                        opacity: cell.sel ? 1 : 0
                                        scale: tSelS.value
                                        visible: opacity > 0.01
                                        Behavior on opacity { Fade {} }
                                    }
                                    IconButton {
                                        x: -width / 2
                                        y: -height / 2
                                        icon: "close"
                                        size: "xs"
                                        style: "filled"
                                        opacity: cell.sel ? 1 : 0
                                        scale: tSelS.value
                                        visible: opacity > 0.01
                                        Behavior on opacity { Fade {} }
                                        onClicked: root.removeSelected()
                                        Tooltip { text: "Delete"; keys: "Del" }
                                    }
                                }
                            }

                            Component {
                                id: strokeC
                                Item {
                                    Shape {
                                        x: -cell.d.b[0]
                                        y: -cell.d.b[1]
                                        preferredRendererType: Shape.CurveRenderer
                                        ShapePath {
                                            strokeColor: Colors[cell.d.c] ?? Colors.on_surface
                                            strokeWidth: cell.d.w
                                            fillColor: "transparent"
                                            capStyle: ShapePath.RoundCap
                                            joinStyle: ShapePath.RoundJoin
                                            PathPolyline {
                                                path: {
                                                    const p = cell.d.p, out = [];
                                                    for (let i = 0; i + 1 < p.length; i += 2)
                                                        out.push(Qt.point(p[i], p[i + 1]));
                                                    return out;
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            Component {
                                id: imageC
                                Item {
                                    Elevation {
                                        anchors.fill: parent
                                        radius: Motion.shapeLarge
                                        level: cell.sel ? 3 : 1
                                    }
                                    Item {
                                        anchors.fill: parent
                                        layer.enabled: true
                                        layer.effect: MultiEffect {
                                            maskEnabled: true
                                            maskSource: imgMask
                                            maskThresholdMin: 0.5
                                            maskSpreadAtMin: 1.0
                                        }
                                        Image {
                                            anchors.fill: parent
                                            source: "file://" + root.dir + "/img/" + cell.d.file
                                            asynchronous: true
                                            smooth: true
                                            mipmap: true
                                            fillMode: Image.Stretch
                                        }
                                    }
                                    Item {
                                        id: imgMask
                                        anchors.fill: parent
                                        visible: false
                                        layer.enabled: true
                                        Rectangle {
                                            anchors.fill: parent
                                            radius: Motion.shapeLarge
                                        }
                                    }
                                    // resize handle, centred on the bottom-right corner so even a thin strip has one
                                    SpringValue {
                                        id: iSelS
                                        target: cell.sel ? 1 : 0.4
                                        stiffness: 380
                                        ratio: 0.8
                                        epsilon: 0.002
                                    }
                                    Rectangle {
                                        x: parent.width - width / 2
                                        y: parent.height - height / 2
                                        width: 28
                                        height: 28
                                        radius: Motion.shapeFull
                                        color: Colors.primary
                                        opacity: cell.sel ? 1 : 0
                                        scale: iSelS.value
                                        visible: opacity > 0.01
                                        Behavior on opacity { Fade {} }
                                        Icon {
                                            anchors.centerIn: parent
                                            name: "open_in_full"
                                            size: 16
                                            color: Colors.on_primary
                                            rotation: 90
                                        }
                                    }
                                    // delete, on the opposite (top-left) corner so it never covers the handle
                                    IconButton {
                                        x: -width / 2
                                        y: -height / 2
                                        icon: "close"
                                        size: "xs"
                                        style: "filled"
                                        opacity: cell.sel ? 1 : 0
                                        scale: iSelS.value
                                        visible: opacity > 0.01
                                        Behavior on opacity { Fade {} }
                                        onClicked: root.removeSelected()
                                        Tooltip { text: "Delete"; keys: "Del" }
                                    }
                                }
                            }
                        }
                    }

                    // the stroke being drawn
                    Shape {
                        preferredRendererType: Shape.CurveRenderer
                        visible: root.livePts.length > 0
                        ShapePath {
                            strokeColor: root.penColor
                            strokeWidth: root.penSizes[root.sizeIdx]
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            PathPolyline {
                                path: root.livePts.length === 1 ? [root.livePts[0], Qt.point(root.livePts[0].x + 0.1, root.livePts[0].y)] : root.livePts
                            }
                        }
                    }

                    // ---- the box being typed into: the same look as a text box, with a caret ----
                    Item {
                        id: editBox
                        readonly property var e: root.editAt
                        readonly property bool on: root.editing !== "" && e !== null
                        readonly property bool bg: e ? e.bg : root.chip
                        readonly property string role: e ? e.c : "on_surface"
                        readonly property real ph: root.padH(bg)
                        readonly property real pv: root.padV(bg)
                        // the same measure as a finished box, so finishing doesn't change its width
                        readonly property real autoW: Math.min(root.textCap(x, bg), Math.max(24, Math.ceil(editMeasure.implicitWidth) + 4))
                        x: e ? e.x : 0
                        y: e ? e.y : 0
                        // the text lays out at the final width at once (a springing width would wrap it for a moment).
                        // The chip behind it covers the text at once as it grows (key repeat outruns a spring) and
                        // springs only when it shrinks
                        width: (e && e.w > 0 ? Math.max(20 + 2 * ph, e.w) : autoW + 2 * ph)
                        height: Math.ceil(editor.contentHeight) + 2 * pv
                        SpringValue {
                            id: chipWS
                            target: editBox.width
                            stiffness: 800
                            ratio: 0.6
                            epsilon: 0.5
                        }
                        onOnChanged: if (on) chipWS.snap()
                        readonly property real chipW: editBox.on && editBox.popT >= 1 ? chipWS.value : editBox.width
                        visible: on || popT > 0.01
                        property real popT: on ? 1 : 0
                        Behavior on popT { Fade {} }
                        opacity: popT
                        scale: 0.96 + 0.04 * popT

                        Elevation {
                            width: Math.max(editBox.width, editBox.chipW)
                            height: parent.height
                            radius: Motion.shapeLarge
                            level: 2
                            opacity: editBox.bg ? 1 : 0
                            Behavior on opacity { Fade {} }
                        }
                        Rectangle {
                            width: Math.max(editBox.width, editBox.chipW)
                            height: parent.height
                            radius: Motion.shapeLarge
                            color: editBox.bg ? root.chipColor(editBox.role) : Qt.alpha(Colors.on_surface, 0.06)
                            Behavior on color { ColorFade {} }
                        }
                        Text {
                            id: editMeasure
                            visible: false
                            text: editor.text + editor.preeditText
                            font: editor.font
                            textFormat: Text.PlainText
                        }
                        TextEdit {
                            id: editor
                            x: editBox.ph
                            y: editBox.pv
                            width: editBox.width - 2 * editBox.ph
                            wrapMode: TextEdit.Wrap
                            textFormat: TextEdit.PlainText
                            selectByMouse: true
                            persistentSelection: false
                            color: editBox.bg ? root.chipText(editBox.role) : (Colors[editBox.role] ?? Colors.on_surface)
                            selectionColor: Colors.primary
                            selectedTextColor: Colors.on_primary
                            font.family: Typography.familyJp
                            font.pixelSize: root.textSizes[editBox.e ? editBox.e.s : root.sizeIdx] ?? root.textSizes[1]
                            font.weight: Font.Bold
                            Behavior on color { ColorFade {} }
                            enabled: editBox.on
                            // a box opened by a click puts the caret there; a new one starts empty
                            function startAt(p) {
                                text = root.editAt ? root.editAt.t : "";
                                Qt.callLater(() => {
                                    editor.forceActiveFocus();
                                    editor.cursorPosition = p ? editor.positionAt(p.x - editBox.ph, p.y - editBox.pv) : editor.length;
                                });
                            }
                            Keys.onPressed: event => {
                                if (event.key === Qt.Key_Escape) {
                                    root.commitEdit();
                                    event.accepted = true;
                                }
                            }
                        }
                    }

                    // the pointer: a dot of the pen, or the eraser's reach
                    Rectangle {
                        id: ptrDot
                        readonly property bool eraser: root.mode === "eraser" || ink.act === "eraser"
                        readonly property real d: eraser ? root.eraserSizes[root.sizeIdx] : Math.max(4, root.penSizes[root.sizeIdx])
                        SpringValue {
                            id: ptrSizeS
                            target: ptrDot.d
                            stiffness: 380
                            ratio: 0.8
                            epsilon: 0.25
                        }
                        x: ink.mouseX - width / 2
                        y: ink.mouseY - height / 2
                        width: ptrSizeS.value
                        height: ptrSizeS.value
                        radius: width / 2
                        color: eraser ? Qt.alpha(Colors.on_surface, ink.act === "eraser" ? 0.28 : 0.16) : root.penColor
                        opacity: !root.exporting && ink.containsMouse && ((root.mode !== "move" && root.mode !== "text") || ink.act === "eraser") && !(ink.act === "" ? ink.overHandle : ink.act === "resize") ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                        Behavior on color { ColorFade {} }
                    }
                }
                Item {
                    id: boardMask
                    anchors.fill: board
                    visible: false
                    layer.enabled: true
                    Rectangle {
                        anchors.fill: parent
                        radius: card.radius
                    }
                }

                // ---- empty board ----
                Column {
                    anchors.centerIn: parent
                    spacing: 12
                    opacity: root.items.length === 0 && root.livePts.length === 0 && root.editing === "" ? 0.78 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }
                    ShapeBadge {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 56
                        height: 56
                        calmRest: false
                        shapeRest: "cookie9"
                        shapeActive: "cookie9"
                        color: Colors.primary_container
                        Icon {
                            anchors.centerIn: parent
                            name: "draw"
                            filled: true
                            size: 26
                            color: Colors.on_primary_container
                        }
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "headlineSmall"
                        emphasized: true
                        text: "Blackboard"
                        color: Colors.on_surface
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 8
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "bodyMedium"
                            text: "Draw anywhere"
                            color: Colors.on_surface_variant
                        }
                        KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "T" }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "bodyMedium"
                            text: "types"
                            color: Colors.on_surface_variant
                        }
                        KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "Ctrl+V" }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "bodyMedium"
                            text: "pastes"
                            color: Colors.on_surface_variant
                        }
                    }
                }

                // ---- hint ----
                Elevation {
                    anchors.fill: hintPill
                    radius: hintPill.radius
                    level: 2
                    opacity: hintPill.opacity
                    scale: hintPill.scale
                }
                Rectangle {
                    id: hintPill
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: 16
                    readonly property bool shown: root.hint !== ""
                    SpringValue {
                        id: hintScaleS
                        target: hintPill.shown ? 1 : 0.85
                        stiffness: 380
                        ratio: 0.8
                        epsilon: 0.002
                    }
                    SpringValue {
                        id: hintWS
                        target: hintText.implicitWidth + 32
                        stiffness: 380
                        ratio: 0.8
                        epsilon: 0.5
                    }
                    width: Math.max(40, hintWS.value)
                    height: 40
                    radius: height / 2
                    clip: true
                    color: Colors.primary_container
                    opacity: shown ? 1 : 0
                    scale: hintScaleS.value
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }
                    SwapText {
                        id: hintText
                        anchors.left: parent.left
                        anchors.leftMargin: 16
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        emphasized: true
                        value: root.hint
                        color: Colors.on_primary_container
                    }
                }

                // ---- floating style popover (color swatches + connected size + text chip) ----
                Item {
                    id: stylePopover
                    anchors.horizontalCenter: dockRow.horizontalCenter
                    anchors.bottom: dockRow.top
                    anchors.bottomMargin: 10
                    width: styleRow.implicitWidth + 24
                    height: 60
                    SpringValue {
                        id: stylePopS
                        target: root.styleOpen && root.hasStyle ? 1 : 0
                        stiffness: root.styleOpen ? 620 : 960
                        ratio: root.styleOpen ? 0.72 : 0.96
                        epsilon: 0.002
                        Component.onCompleted: value = target
                    }
                    visible: stylePopS.value > 0.01
                    opacity: Math.max(0, Math.min(1, stylePopS.value * 1.15))
                    scale: 0.86 + 0.14 * stylePopS.value
                    transformOrigin: Item.Bottom
                    transform: Translate { y: (1 - stylePopS.value) * 14 }

                    Elevation {
                        anchors.fill: styleCard
                        radius: styleCard.radius
                        level: 3
                    }
                    Rectangle {
                        id: styleCard
                        anchors.fill: parent
                        radius: Motion.shapeExtraLarge
                        color: Colors.surface_container_high
                        MouseArea { anchors.fill: parent }

                        Row {
                            id: styleRow
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 0

                            // colours, for pen and text (and a selected text box): circle -> cookie9 morph
                            Collapse {
                                anchors.verticalCenter: parent.verticalCenter
                                horizontal: true
                                frameSpring: true
                                open: root.mode === "pen" || root.mode === "text" || root.selText
                                gap: 0
                                Row {
                                    spacing: 2
                                    Repeater {
                                        model: [
                                            { role: "on_surface", onRole: "surface", label: "Ink" },
                                            { role: "primary", onRole: "on_primary", label: "Primary" },
                                            { role: "tertiary", onRole: "on_tertiary", label: "Tertiary" },
                                            { role: "error", onRole: "on_error", label: "Error" },
                                            { role: "secondary", onRole: "on_secondary", label: "Secondary" }
                                        ]
                                        delegate: Item {
                                            id: swatch
                                            required property var modelData
                                            required property int index
                                            readonly property bool on: root.colorIdx === index
                                            readonly property bool hovered: tapArea.containsMouse
                                            readonly property bool pressed: tapArea.pressed
                                            width: 36
                                            height: 44
                                            SpringValue {
                                                id: swScaleS
                                                target: swatch.pressed ? 0.84 : swatch.on ? 1.12 : swatch.hovered ? 1.0 : 0.86
                                                stiffness: 800
                                                ratio: 0.6
                                                epsilon: 0.002
                                            }
                                            ShapeBadge {
                                                anchors.centerIn: parent
                                                width: 28
                                                height: 28
                                                color: Colors[swatch.modelData.role]
                                                calmRest: true
                                                shapeRest: "cookie9"
                                                shapeActive: "cookie9"
                                                active: swatch.on
                                                hovered: swatch.hovered
                                                scale: swScaleS.value
                                                Icon {
                                                    anchors.centerIn: parent
                                                    name: "check"
                                                    size: 16
                                                    color: Colors[swatch.modelData.onRole]
                                                    opacity: swatch.on ? 1 : 0
                                                    Behavior on opacity { Fade {} }
                                                }
                                            }
                                            MouseArea {
                                                id: tapArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    root.colorIdx = swatch.index;
                                                    if (!root.restyle({ c: swatch.modelData.role }) && root.mode !== "text")
                                                        root.tool = "pen";
                                                    if (root.editing === "")
                                                        keys.forceActiveFocus();
                                                }
                                            }
                                            Tooltip { text: swatch.modelData.label }
                                        }
                                    }
                                }
                            }

                            // sizes: connected M3E stroke-size buttons (2 px seams, full round when selected)
                            Item {
                                width: root.mode === "pen" || root.mode === "text" || root.selText ? 10 : 0
                                height: 1
                            }
                            Row {
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                Repeater {
                                    model: 3
                                    delegate: Clickable {
                                        id: sizeBtn
                                        required property int index
                                        readonly property bool on: root.sizeIdx === index
                                        readonly property bool isFirst: index === 0
                                        readonly property bool isLast: index === 2
                                        width: 40
                                        height: 40
                                        restRadius: on ? height / 2 : Motion.shapeExtraSmall
                                        pressedRadius: Motion.shapeSmall
                                        topLeftRadius: on ? height / 2 : (isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall)
                                        bottomLeftRadius: on ? height / 2 : (isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall)
                                        topRightRadius: on ? height / 2 : (isLast ? Motion.shapeLarge : Motion.shapeExtraSmall)
                                        bottomRightRadius: on ? height / 2 : (isLast ? Motion.shapeLarge : Motion.shapeExtraSmall)
                                        color: on ? Colors.primary_container : Colors.surface_container_highest
                                        Behavior on color { ColorFade {} }
                                        onClicked: {
                                            root.sizeIdx = index;
                                            root.restyle({ s: index });
                                            if (root.editing === "")
                                                keys.forceActiveFocus();
                                        }
                                        readonly property bool letters: root.mode === "text" || root.editing !== "" || (root.mode === "move" && root.selText)
                                        SpringValue {
                                            id: dotScaleS
                                            target: sizeBtn.letters ? 0.5 : 1
                                            stiffness: 800
                                            ratio: 0.6
                                            epsilon: 0.002
                                        }
                                        SpringValue {
                                            id: letterScaleS
                                            target: sizeBtn.letters ? 1 : 0.5
                                            stiffness: 800
                                            ratio: 0.6
                                            epsilon: 0.002
                                        }
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: [6, 12, 18][sizeBtn.index]
                                            height: width
                                            radius: width / 2
                                            color: root.mode === "eraser"
                                                ? (sizeBtn.on ? Colors.on_primary_container : Colors.on_surface_variant)
                                                : (sizeBtn.on ? Colors.on_primary_container : root.penColor)
                                            opacity: sizeBtn.letters ? 0 : 1
                                            scale: dotScaleS.value
                                            Behavior on color { ColorFade {} }
                                            Behavior on opacity { Fade {} }
                                        }
                                        Text {
                                            anchors.centerIn: parent
                                            text: "A"
                                            font.family: Typography.family
                                            font.weight: Font.Bold
                                            font.pixelSize: [13, 18, 22][sizeBtn.index]
                                            color: sizeBtn.on ? Colors.on_primary_container : root.penColor
                                            opacity: sizeBtn.letters ? 1 : 0
                                            scale: letterScaleS.value
                                            Behavior on color { ColorFade {} }
                                            Behavior on opacity { Fade {} }
                                        }
                                        Tooltip {
                                            text: ["Fine", "Medium", "Bold"][sizeBtn.index]
                                            keys: String(sizeBtn.index + 1)
                                        }
                                    }
                                }
                            }

                            // text on a tonal chip or bare
                            Collapse {
                                anchors.verticalCenter: parent.verticalCenter
                                horizontal: true
                                frameSpring: true
                                open: root.mode === "text" || root.editing !== "" || (root.mode === "move" && root.selText)
                                gap: 8
                                IconButton {
                                    icon: "format_color_fill"
                                    checkable: true
                                    checked: root.chip
                                    style: "tonal"
                                    onClicked: {
                                        root.chip = !root.chip;
                                        root.restyle({ bg: root.chip });
                                        if (root.editing === "")
                                            keys.forceActiveFocus();
                                    }
                                    Tooltip { text: root.chip ? "Tonal chip on" : "Tonal chip off" }
                                }
                            }
                        }
                    }
                }

                // ---- M3E FAB menu (pops up above the detached FAB) ----
                FabMenu {
                    id: boardFabMenu
                    anchors.right: dockRow.right
                    anchors.bottom: dockRow.top
                    anchors.bottomMargin: 10
                    direction: "up"
                    alignment: "right"
                    expanded: root.fabMenuOpen
                    items: [
                        {
                            key: "clear",
                            icon: "delete_sweep",
                            label: "Clear board",
                            containerColor: Colors.error_container,
                            contentColor: Colors.on_error_container,
                            enabled: root.items.length > 0
                        },
                        {
                            key: "save",
                            icon: "download",
                            label: "Save PNG",
                            enabled: root.items.length > 0
                        },
                        {
                            key: "copy",
                            icon: "content_copy",
                            label: "Copy board",
                            enabled: root.items.length > 0
                        },
                        {
                            key: "paste",
                            icon: "content_paste",
                            label: "Paste",
                            enabled: true
                        }
                    ]
                    onTriggered: key => {
                        if (key === "paste") {
                            root.fabMenuOpen = false;
                            root.paste();
                        } else if (key === "copy") {
                            root.exportBoard(true);
                        } else if (key === "save") {
                            root.exportBoard(false);
                        } else if (key === "clear") {
                            root.clear();
                        }
                        keys.forceActiveFocus();
                    }
                }

                // ---- trimmed toolbar (androidx HorizontalFloatingToolbarWithFabLayout: 64 px Toolbar + Toggle FAB) ----
                Row {
                    id: dockRow
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 20
                    spacing: 8
                    opacity: Math.max(0, Math.min(1, stage.openT * 1.4 - 0.2))
                    transform: Translate { y: (1 - stage.openT) * 32 }

                    Toolbar {
                        id: bar
                        anchors.verticalCenter: parent.verticalCenter
                        withFab: true
                        elevation: 3
                        spacing: 0

                        // icon-only gliding tool dock (Pen · Eraser · Text · Move)
                        Rectangle {
                            id: toolTrack
                            anchors.verticalCenter: parent.verticalCenter
                            width: toolRow.implicitWidth + 8
                            height: 48
                            radius: height / 2
                            color: Colors.surface_container_highest

                            readonly property int activeIdx: Math.max(0, ["pen", "eraser", "text", "move"].indexOf(root.mode))
                            readonly property Item activeItem: toolRep.count > activeIdx ? toolRep.itemAt(activeIdx) : null
                            SpringValue {
                                id: indXS
                                target: toolTrack.activeItem ? toolTrack.activeItem.x + 4 : 4
                                instant: !root.isOpen
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.5
                            }
                            SpringValue {
                                id: indWS
                                target: toolTrack.activeItem ? toolTrack.activeItem.width : 0
                                instant: !root.isOpen || value === 0
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.5
                            }
                            Rectangle {
                                x: indXS.value
                                anchors.verticalCenter: parent.verticalCenter
                                width: indWS.value
                                height: 40
                                radius: height / 2
                                color: Colors.primary
                            }

                            Row {
                                id: toolRow
                                x: 4
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                Repeater {
                                    id: toolRep
                                    model: [
                                        { tool: "pen", icon: "draw", text: "Pen", key: "B" },
                                        { tool: "eraser", icon: "ink_eraser", text: "Eraser", key: "E" },
                                        { tool: "text", icon: "text_fields", text: "Text", key: "T" },
                                        { tool: "move", icon: "drag_pan", text: "Move", key: "V" }
                                    ]
                                    delegate: Clickable {
                                        id: toolBtn
                                        required property var modelData
                                        required property int index
                                        readonly property bool on: root.mode === modelData.tool
                                        implicitWidth: 40
                                        implicitHeight: 40
                                        restRadius: height / 2
                                        pressedRadius: Motion.shapeMedium
                                        color: "transparent"
                                        contentColor: on ? Colors.on_primary : Colors.on_surface_variant
                                        onClicked: {
                                            root.tool = modelData.tool;
                                            keys.forceActiveFocus();
                                        }
                                        Icon {
                                            anchors.centerIn: parent
                                            name: toolBtn.modelData.icon
                                            filled: toolBtn.on
                                            size: 20
                                            color: toolBtn.contentColor
                                            fadeColor: false
                                        }
                                        Tooltip { text: toolBtn.modelData.text; keys: toolBtn.modelData.key }
                                    }
                                }
                            }
                        }

                        // live Style button (color/size/chip preview → toggles Style popover)
                        Collapse {
                            anchors.verticalCenter: parent.verticalCenter
                            horizontal: true
                            frameSpring: true
                            open: root.hasStyle
                            gap: 8
                            Clickable {
                                id: styleBtn
                                implicitWidth: 40
                                implicitHeight: 40
                                restRadius: root.styleOpen ? Motion.shapeMedium : height / 2
                                pressedRadius: Motion.shapeSmall
                                color: root.styleOpen ? Colors.primary_container : Colors.surface_container_highest
                                Behavior on color { ColorFade {} }
                                onClicked: {
                                    root.styleOpen = !root.styleOpen;
                                    if (root.styleOpen)
                                        root.fabMenuOpen = false;
                                    if (root.editing === "")
                                        keys.forceActiveFocus();
                                }
                                readonly property bool letters: root.mode === "text" || root.editing !== "" || (root.mode === "move" && root.selText)
                                SpringValue {
                                    id: previewDotS
                                    target: [8, 13, 18][root.sizeIdx]
                                    stiffness: 800
                                    ratio: 0.6
                                    epsilon: 0.1
                                }
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: previewDotS.value
                                    height: width
                                    radius: width / 2
                                    color: root.mode === "eraser"
                                        ? (root.styleOpen ? Colors.on_primary_container : Colors.on_surface_variant)
                                        : root.penColor
                                    opacity: styleBtn.letters ? 0 : 1
                                    Behavior on color { ColorFade {} }
                                    Behavior on opacity { Fade {} }
                                }
                                Text {
                                    anchors.centerIn: parent
                                    text: "A"
                                    font.family: Typography.family
                                    font.weight: Font.Bold
                                    font.pixelSize: [14, 18, 22][root.sizeIdx]
                                    color: root.styleOpen ? Colors.on_primary_container : root.penColor
                                    opacity: styleBtn.letters ? 1 : 0
                                    Behavior on color { ColorFade {} }
                                    Behavior on opacity { Fade {} }
                                }
                                Tooltip { text: "Style & size"; keys: "1–3" }
                            }
                        }

                        Item { width: 8; height: 1 }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "undo"
                            enabled: root.undoStack.length > 0
                            onClicked: root.undo()
                            Tooltip { text: "Undo"; keys: "Ctrl+Z" }
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "redo"
                            enabled: root.redoStack.length > 0
                            onClicked: root.redo()
                            Tooltip { text: "Redo"; keys: "Ctrl+Y" }
                        }
                    }

                    // Detached 56x56 M3E Toggle FAB (+ -> × circle when menu expanded)
                    Fab {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "add"
                        checkedIcon: "close"
                        checked: root.fabMenuOpen
                        checkedRole: "primary"
                        onClicked: {
                            root.fabMenuOpen = !root.fabMenuOpen;
                            if (root.fabMenuOpen)
                                root.styleOpen = false;
                            keys.forceActiveFocus();
                        }
                        Tooltip { text: root.fabMenuOpen ? "Close menu" : "Board actions" }
                    }
                }
            }
        }
    }
}
