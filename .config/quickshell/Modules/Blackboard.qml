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

// A blackboard (SUPER + B): a dark board over the screen to scribble on and paste pictures into. Strokes and
// pictures share one z-ordered list, so you can draw over a picture. Everything is kept in
// $state/blackboard (board.json + img/) until cleared.
//
// Keys: b pen, e eraser, v move (or hold Space), 1 2 3 size, Ctrl+Z / Ctrl+Shift+Z (Ctrl+Y) undo / redo,
// Ctrl+V pastes a picture, Delete removes the selected picture, Esc deselects and then closes. The right
// button erases with any tool.
Scope {
    id: root

    property bool isOpen: false
    property string screenName: ""

    // ---- tools ----
    property string tool: "pen"             // pen | eraser | move
    property bool spaceHeld: false
    readonly property string mode: spaceHeld ? "move" : tool
    property int colorIdx: 0
    property int sizeIdx: 1
    // colour roles, so strokes follow the matugen palette
    readonly property var colorRoles: ["on_surface", "primary", "tertiary", "error", "secondary"]
    readonly property var penSizes: [3, 6, 12]
    readonly property var eraserSizes: [16, 32, 64]
    readonly property color penColor: Colors[colorRoles[colorIdx]]

    // ---- the board ----
    // { id, kind: "stroke", c: role, w, p: [x, y, …], b: [x, y, w, h] } | { id, kind: "image", file, x, y, w, h }
    property var items: []
    property var undoStack: []
    property var redoStack: []
    property string selected: ""            // id of the selected picture
    property var dying: ({})                // strokes the eraser has touched during this drag
    property var drag: null                 // { id, x, y, w, h } while a picture moves or resizes
    property var livePts: []                // the stroke being drawn
    property bool fadeIn: false             // items that come back by undo / redo fade in
    property string freshId: ""             // a picture that was just pasted springs in
    property bool clearArmed: false
    property string hint: ""
    property bool _loaded: false
    readonly property string dir: Paths.state + "/blackboard"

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
        clearArmed = false;
        if (items.length > 0)
            commit([]);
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

    // ---- pictures ----
    function geomOf(it) {
        return drag && drag.id === it.id ? drag : it;
    }
    function imageAt(x, y) {
        for (let i = items.length - 1; i >= 0; i--) {
            const it = items[i];
            if (it.kind !== "image")
                continue;
            const g = geomOf(it);
            if (x >= g.x && y >= g.y && x <= g.x + g.w && y <= g.y + g.h)
                return it;
        }
        return null;
    }
    // the handle is a 28 px circle on the bottom-right corner; it takes presses a little beyond its edge
    function onHandle(it, x, y) {
        const g = geomOf(it);
        return it.id === selected && Math.hypot(x - (g.x + g.w), y - (g.y + g.h)) <= 22;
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
        const W = board.width, H = board.height;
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
        const W = board.width, H = board.height;
        g.x = Math.max(Math.min(0, W - g.w), Math.min(Math.max(0, W - g.w), g.x));
        g.y = Math.max(Math.min(0, H - g.h), Math.min(Math.max(0, H - g.h), g.y));
        return g;
    }
    function finishDrag() {
        const g = drag;
        if (!g)
            return;
        const it = items.find(i => i.id === g.id);
        if (it && (it.x !== g.x || it.y !== g.y || it.w !== g.w || it.h !== g.h))
            commit(items.map(i => i.id === g.id ? Object.assign({}, i, { x: g.x, y: g.y, w: g.w, h: g.h }) : i));
        drag = null;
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
    Timer {
        id: clearTimer
        interval: 3000
        running: root.clearArmed
        onTriggered: root.clearArmed = false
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
        // an image type on the clipboard is saved as is; anything else exits 3
        command: ["sh", "-c",
            "mkdir -p \"$1/img\" || exit 1; t=$(wl-paste --list-types 2>/dev/null) || exit 3; " +
            "m=$(printf '%s\\n' \"$t\" | grep -m1 -x 'image/png' || printf '%s\\n' \"$t\" | grep -m1 '^image/') || exit 3; " +
            "wl-paste --no-newline --type \"$m\" > \"$1/img/$2\" && [ -s \"$1/img/$2\" ] || { rm -f \"$1/img/$2\"; exit 1; }",
            "sh", root.dir, file]
        onExited: code => {
            if (code === 0) {
                probe.file = file;
                probe.source = "file://" + root.dir + "/img/" + file;
            } else {
                root.say(code === 3 ? "No image on the clipboard" : "Couldn't paste the image");
            }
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
        function dump(): string {
            return JSON.stringify({ open: root.isOpen, items: root.items.length, strokes: root.items.filter(i => i.kind === "stroke").length,
                                    images: root.items.filter(i => i.kind === "image").length, rows: boardModel.count,
                                    undo: root.undoStack.length, redo: root.redoStack.length, tool: root.mode, file: store.path,
                                    selected: root.selected, drag: root.drag,
                                    pictures: root.items.filter(i => i.kind === "image").map(i => [i.id, i.x, i.y, i.w, i.h]) });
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
                root.clearArmed = false;
                root.spaceHeld = false;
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
                        else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_3)
                            root.sizeIdx = event.key - Qt.Key_1;
                        else if (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace)
                            root.removeSelected();
                        else if (event.key === Qt.Key_Space) {
                            if (!event.isAutoRepeat)
                                root.spaceHeld = true;
                        } else if (event.key === Qt.Key_Escape) {
                            if (root.selected !== "")
                                root.selected = "";
                            else if (root.clearArmed)
                                root.clearArmed = false;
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

                    MouseArea {
                        id: ink
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        property string act: ""          // pen | eraser | move | resize while pressed
                        property real lastX: 0
                        property real lastY: 0
                        property var grab: null
                        readonly property var hoverImg: root.mode === "move" && containsMouse ? root.imageAt(mouseX, mouseY) : null
                        readonly property bool overHandle: containsMouse && root.selected !== "" && root.handleAt(mouseX, mouseY) !== null
                        cursorShape: act === "resize" || (act === "" && overHandle) ? Qt.SizeFDiagCursor
                            : act === "move" ? Qt.ClosedHandCursor
                            : root.mode !== "move" ? Qt.BlankCursor
                            : hoverImg ? Qt.OpenHandCursor : Qt.ArrowCursor

                        onPressed: m => {
                            keys.forceActiveFocus();
                            root.clearArmed = false;
                            lastX = m.x;
                            lastY = m.y;
                            const handle = m.button === Qt.LeftButton ? root.handleAt(m.x, m.y) : null;
                            if (handle) {
                                act = "resize";
                                grab = { mx: m.x, my: m.y, x: handle.x, y: handle.y, w: handle.w, h: handle.h };
                                root.drag = { id: handle.id, x: handle.x, y: handle.y, w: handle.w, h: handle.h };
                            } else if (m.button === Qt.RightButton || root.mode === "eraser") {
                                act = "eraser";
                                root.eraseAt(m.x, m.y);
                            } else if (root.mode === "move") {
                                const it = root.imageAt(m.x, m.y);
                                if (!it) {
                                    root.selected = "";
                                    act = "";
                                    return;
                                }
                                act = root.onHandle(it, m.x, m.y) ? "resize" : "move";
                                root.selected = it.id;
                                grab = { mx: m.x, my: m.y, x: it.x, y: it.y, w: it.w, h: it.h };
                                root.drag = { id: it.id, x: it.x, y: it.y, w: it.w, h: it.h };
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
                                root.drag = root.clampGeom({ id: root.drag.id, x: Math.round(grab.x + m.x - grab.mx), y: Math.round(grab.y + m.y - grab.my),
                                                             w: grab.w, h: grab.h });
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
                                root.drag = { id: root.drag.id, x: grab.x, y: grab.y, w: Math.round(w), h: Math.round(h) };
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
                    }

                    // strokes and pictures, bottom to top
                    Repeater {
                        model: boardModel
                        delegate: Item {
                            id: cell
                            required property string iid
                            required property string json
                            readonly property var d: JSON.parse(json)
                            readonly property bool isImage: d.kind === "image"
                            readonly property var g: isImage ? (root.drag && root.drag.id === iid ? root.drag : d)
                                                            : { x: d.b[0], y: d.b[1], w: d.b[2], h: d.b[3] }
                            readonly property bool sel: isImage && root.selected === iid
                            readonly property bool gone: root.dying[iid] === true
                            x: g.x
                            y: g.y
                            width: g.w
                            height: g.h

                            // enter (undo / redo / paste) and exit (the eraser) motion
                            readonly property bool _enter: root.fadeIn || root.freshId === iid
                            property real k: _enter ? 0 : 1
                            Behavior on k { Spring { speed: "default" } }
                            Component.onCompleted: k = 1
                            property real alive: gone ? 0 : 1
                            Behavior on alive { NumberAnimation { duration: Motion.short4; easing.type: Easing.OutCubic } }
                            opacity: Math.max(0, Math.min(1, k)) * alive
                            scale: (0.9 + 0.1 * k) * (0.85 + 0.15 * alive) * (sel ? 1.015 : 1)
                            Behavior on scale { enabled: !cell.gone && cell.k >= 1; Spring {} }

                            Loader {
                                anchors.fill: parent
                                sourceComponent: cell.isImage ? imageC : strokeC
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
                                    Rectangle {
                                        x: parent.width - width / 2
                                        y: parent.height - height / 2
                                        width: 28
                                        height: 28
                                        radius: Motion.shapeFull
                                        color: Colors.primary
                                        opacity: cell.sel ? 1 : 0
                                        scale: cell.sel ? 1 : 0.4
                                        visible: opacity > 0.01
                                        Behavior on opacity { Fade {} }
                                        Behavior on scale { Spring {} }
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
                                        scale: cell.sel ? 1 : 0.4
                                        visible: opacity > 0.01
                                        Behavior on opacity { Fade {} }
                                        Behavior on scale { Spring {} }
                                        onClicked: root.removeSelected()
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

                    // the pointer: a dot of the pen, or the eraser's reach
                    Rectangle {
                        readonly property bool eraser: root.mode === "eraser" || ink.act === "eraser"
                        readonly property real d: eraser ? root.eraserSizes[root.sizeIdx] : Math.max(4, root.penSizes[root.sizeIdx])
                        x: ink.mouseX - width / 2
                        y: ink.mouseY - height / 2
                        width: d
                        height: d
                        radius: width / 2
                        color: eraser ? Qt.alpha(Colors.on_surface, ink.act === "eraser" ? 0.28 : 0.16) : root.penColor
                        opacity: ink.containsMouse && (root.mode !== "move" || ink.act === "eraser") && !(ink.act === "" ? ink.overHandle : ink.act === "resize") ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                        Behavior on width { Spring {} }
                        Behavior on height { Spring {} }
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
                    spacing: 8
                    opacity: root.items.length === 0 && root.livePts.length === 0 ? 0.6 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "headlineSmall"
                        emphasized: true
                        text: "Blackboard"
                        color: Colors.on_surface_variant
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "bodyMedium"
                        text: "Draw anywhere · Ctrl+V pastes a picture"
                        color: Colors.on_surface_variant
                    }
                }

                // ---- hint ----
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.topMargin: 16
                    readonly property bool shown: root.hint !== ""
                    width: hintText.implicitWidth + 32
                    height: 40
                    radius: height / 2
                    color: Colors.inverse_surface
                    opacity: shown ? 1 : 0
                    scale: shown ? 1 : 0.85
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }
                    Behavior on scale { Spring {} }
                    Behavior on width { Spring {} }
                    SwapText {
                        id: hintText
                        anchors.centerIn: parent
                        role: "labelLarge"
                        value: root.hint
                        color: Colors.inverse_on_surface
                    }
                }

                // ---- toolbar ----
                Elevation {
                    anchors.fill: bar
                    radius: bar.radius
                    level: 2
                    opacity: bar.opacity
                    transform: Translate { y: (1 - stage.openT) * 32 }
                }
                Rectangle {
                    id: bar
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 20
                    width: tools.implicitWidth + 16
                    height: 56
                    radius: height / 2
                    color: Colors.surface_container_high
                    opacity: Math.max(0, Math.min(1, stage.openT * 1.4 - 0.2))
                    transform: Translate { y: (1 - stage.openT) * 32 }
                    MouseArea { anchors.fill: parent }

                    Row {
                        id: tools
                        anchors.centerIn: parent
                        spacing: 0

                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Repeater {
                                model: [
                                    { tool: "pen", icon: "draw", text: "Pen", key: "B" },
                                    { tool: "eraser", icon: "ink_eraser", text: "Eraser", key: "E" },
                                    { tool: "move", icon: "drag_pan", text: "Move", key: "V" }
                                ]
                                delegate: ConnectedButton {
                                    required property var modelData
                                    required property int index
                                    implicitHeight: 40
                                    position: index === 0 ? "first" : index === 2 ? "last" : "middle"
                                    icon: modelData.icon
                                    text: modelData.text
                                    key: modelData.key
                                    showCheck: false
                                    iconFilled: selected
                                    selected: root.mode === modelData.tool
                                    onClicked: {
                                        root.tool = modelData.tool;
                                        keys.forceActiveFocus();
                                    }
                                }
                            }
                        }

                        // colours, for the pen only
                        Collapse {
                            anchors.verticalCenter: parent.verticalCenter
                            horizontal: true
                            open: root.mode === "pen"
                            gap: 12
                            Row {
                                spacing: 4
                                Repeater {
                                    model: root.colorRoles
                                    delegate: Item {
                                        id: swatch
                                        required property string modelData
                                        required property int index
                                        readonly property bool on: root.colorIdx === index
                                        width: 36
                                        height: 40
                                        ShapeBadge {
                                            anchors.centerIn: parent
                                            width: 30
                                            height: 30
                                            color: Colors[swatch.modelData]
                                            shapeRest: "cookie9"
                                            shapeActive: "softBurst"
                                            active: swatch.on
                                            badgeScale: swatch.on ? 1.08 : swatch.pressed ? 0.8 : 0.86
                                        }
                                        readonly property bool pressed: tapArea.pressed
                                        MouseArea {
                                            id: tapArea
                                            anchors.fill: parent
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                root.colorIdx = swatch.index;
                                                root.tool = "pen";
                                                keys.forceActiveFocus();
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // sizes: the pen's width, or the eraser's reach
                        Collapse {
                            anchors.verticalCenter: parent.verticalCenter
                            horizontal: true
                            open: root.mode !== "move"
                            gap: 12
                            Row {
                                spacing: 2
                                Repeater {
                                    model: 3
                                    delegate: Clickable {
                                        id: sizeBtn
                                        required property int index
                                        readonly property bool on: root.sizeIdx === index
                                        width: 40
                                        height: 40
                                        restRadius: on ? height / 2 : Motion.shapeMedium
                                        pressedRadius: Motion.shapeSmall
                                        color: on ? Colors.secondary_container : "transparent"
                                        Behavior on color { ColorFade {} }
                                        onClicked: {
                                            root.sizeIdx = index;
                                            keys.forceActiveFocus();
                                        }
                                        Rectangle {
                                            anchors.centerIn: parent
                                            width: [6, 11, 18][sizeBtn.index]
                                            height: width
                                            radius: width / 2
                                            color: root.mode === "eraser" ? Colors.on_surface_variant : root.penColor
                                            Behavior on color { ColorFade {} }
                                        }
                                    }
                                }
                            }
                        }

                        Item { width: 12; height: 1 }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "undo"
                            enabled: root.undoStack.length > 0
                            onClicked: root.undo()
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "redo"
                            enabled: root.redoStack.length > 0
                            onClicked: root.redo()
                        }
                        Item { width: 8; height: 1 }
                        ConnectedButton {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitHeight: 40
                            position: "only"
                            icon: "delete_sweep"
                            text: root.clearArmed ? "Clear board?" : "Clear"
                            tone: root.clearArmed ? "primary" : "tonal"
                            showCheck: false
                            enabled: root.items.length > 0
                            opacity: enabled ? 1 : 0.38
                            Behavior on opacity { Fade {} }
                            onClicked: {
                                if (root.clearArmed)
                                    root.clear();
                                else
                                    root.clearArmed = true;
                                keys.forceActiveFocus();
                            }
                        }
                        Item { width: 8; height: 1 }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "close"
                            onClicked: root.close()
                        }
                    }
                }
            }
        }
    }
}
