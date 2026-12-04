pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// The wallpaper daemon's state (wallpaper/shell.qml: its own Quickshell instance, kept up by wallpaper/run.sh;
// it replaced awww). The main shell's picker asks for a change over IPC `wallpaper set`; each screen's
// Ui/WallLayer decodes the picture, runs the transition and reports back here.
// - At start it shows the picker's <state>/quickshell/current-wallpaper (fading in from the surface colour).
// - What is on screen goes to $XDG_RUNTIME_DIR/qs-wallpaper/shown, one "<monitor>\t<path>" line per screen that
//   has reported (empty file = nothing up yet). Capture, the welcome screen and the picker read it in place of
//   `awww query`.
// - Prefs live in <state>/quickshell/wallpaper-daemon.json: the transition kind for `manual` changes (picker,
//   keys) and `auto` ones (rotation, Day/Night), workspace parallax (fixed 1..span mapping, vertical like
//   Hyprland's slidevert), the zoom that leaves room to pan, and the shape a shape reveal uses.
// IPC `wallpaper`: set <path> <trigger> <at> | get | ready | state | pref <key> <value>
//   trigger: manual | auto (mapped through prefs) or a kind: shape | fade | cut
//   at: cursor | centre | "X,Y" (global logical px), where a shape reveal grows from
Singleton {
    id: wall

    // QS_WALL_RUNDIR: scratch runs keep their shown file apart from the real one
    readonly property string runDir: Quickshell.env("QS_WALL_RUNDIR") || (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/qs-wallpaper"
    readonly property var kinds: ["shape", "fade", "cut"]

    // the picture on every screen once the last change finished; `target` = the one asked for
    property string current: ""
    property string target: ""
    property string error: ""
    // the change in flight; layers act when `id` changes. x/y: global logical px, null = the screen's centre
    property var request: ({ "id": 0, "path": "", "kind": "cut", "x": null, "y": null, "shape": "", "trigger": "" })
    // screen name -> the path it shows ("" = nothing, e.g. the picture failed to load)
    property var shownOn: ({})
    // screen name -> { ws, pan } as the layer last applied it
    property var panOf: ({})

    property var prefs: ({ "manual": "shape", "auto": "fade", "parallax": true, "zoom": 1.08, "span": 10, "shape": "cookie9" })
    // the picture is drawn this much larger than the screen so parallax has room to pan; 1 when it is off
    readonly property real zoom: prefs.parallax ? prefs.zoom : 1
    readonly property bool ready: Quickshell.screens.length > 0 && Quickshell.screens.every(s => wall.shownOn[s.name] !== undefined)

    property int _seq: 0
    property var _waiting: null     // a set() waiting for the cursor position

    function kindFor(trigger) {
        if (kinds.indexOf(trigger) >= 0)
            return trigger;
        return trigger === "auto" ? prefs.auto : prefs.manual;
    }

    // 0 = the top of the picture (workspace 1), 1 = the bottom (workspace `span`); -1 = keep the last pan
    // (special and named workspaces, ids outside 1..span)
    function parallaxFor(wsId) {
        if (!prefs.parallax)
            return 0.5;
        if (!(wsId >= 1 && wsId <= prefs.span))
            return -1;
        return (wsId - 1) / (prefs.span - 1);
    }

    function set(path, trigger, at) {
        path = (path || "").trim();
        if (path.indexOf("file://") === 0)
            path = decodeURIComponent(path.slice(7));
        if (path === "")
            return "error: no path";
        const kind = kindFor(trigger || "manual");
        const spot = (at || "centre").trim();
        if (spot === "cursor") {
            wall._waiting = { "path": path, "kind": kind, "trigger": trigger || "manual" };
            if (!cursorProc.running)
                cursorProc.running = true;
            return "ok";
        }
        const m = /^(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)$/.exec(spot);
        wall._emit(path, kind, m ? Number(m[1]) : null, m ? Number(m[2]) : null, trigger || "manual");
        return "ok";
    }

    function _emit(path, kind, x, y, trigger) {
        wall._seq++;
        wall.target = path;
        wall.error = "";
        wall.request = { "id": wall._seq, "path": path, "kind": kind, "x": x, "y": y, "shape": wall.prefs.shape, "trigger": trigger };
    }

    // ---- reports from the layers ----

    function reportShown(name, id, path) {
        const m = Object.assign({}, wall.shownOn);
        m[name] = path;
        wall.shownOn = m;
        if (id === wall.request.id && Quickshell.screens.every(s => wall.shownOn[s.name] === wall.request.path))
            wall.current = wall.request.path;
        wall._writeShown();
    }
    function reportFailed(name, id, path) {
        if (id === wall.request.id)
            wall.error = "could not load " + path;
        console.warn("wallpaper: could not load", path, "on", name);
        // a screen with nothing up yet counts as ready, so the welcome screen doesn't wait for a missing file
        if (wall.shownOn[name] === undefined)
            wall.reportShown(name, id, "");
    }
    function reportPan(name, ws, pan) {
        const m = Object.assign({}, wall.panOf);
        m[name] = { "ws": ws, "pan": pan };
        wall.panOf = m;
    }

    // ---- prefs ----

    function setPref(key, value) {
        const v = String(value).trim();
        const p = Object.assign({}, wall.prefs);
        if (key === "manual" || key === "auto") {
            if (kinds.indexOf(v) < 0)
                return "error: " + key + " must be one of " + kinds.join(", ");
            p[key] = v;
        } else if (key === "parallax") {
            if (["true", "1", "on"].indexOf(v) >= 0)
                p.parallax = true;
            else if (["false", "0", "off"].indexOf(v) >= 0)
                p.parallax = false;
            else
                return "error: parallax must be true or false";
        } else if (key === "zoom") {
            const z = Number(v);
            if (!(z >= 1 && z <= 1.3))
                return "error: zoom must be 1..1.3";
            p.zoom = z;
        } else if (key === "span") {
            const n = Math.round(Number(v));
            if (!(n >= 2 && n <= 20))
                return "error: span must be 2..20";
            p.span = n;
        } else if (key === "shape") {
            if (!Shapes.hasPoly(v))
                return "error: unknown shape " + v;
            p.shape = v;
        } else {
            return "error: unknown pref " + key;
        }
        wall.prefs = p;
        prefsView.setText(JSON.stringify(p, null, 1) + "\n");
        return "ok";
    }

    function _loadPrefs() {
        let saved = {};
        try {
            saved = JSON.parse(prefsView.text());
        } catch (e) {}
        const p = Object.assign({}, wall.prefs);
        if (kinds.indexOf(saved.manual) >= 0)
            p.manual = saved.manual;
        if (kinds.indexOf(saved.auto) >= 0)
            p.auto = saved.auto;
        if (typeof saved.parallax === "boolean")
            p.parallax = saved.parallax;
        if (saved.zoom >= 1 && saved.zoom <= 1.3)
            p.zoom = saved.zoom;
        if (saved.span >= 2 && saved.span <= 20)
            p.span = Math.round(saved.span);
        if (typeof saved.shape === "string" && Shapes.hasPoly(saved.shape))
            p.shape = saved.shape;
        wall.prefs = p;
    }

    // ---- the shown file ----

    property string _shownText: ""
    property bool _shownAgain: false
    function _writeShown() {
        wall._shownText = Quickshell.screens.filter(s => wall.shownOn[s.name] !== undefined).map(s => s.name + "\t" + wall.shownOn[s.name] + "\n").join("");
        if (shownProc.running)
            wall._shownAgain = true;
        else
            shownProc.running = true;
    }
    // write beside, then rename, so a reader never sees half a file
    Process {
        id: shownProc
        command: ["sh", "-c", "mkdir -p \"$1\" && printf '%s' \"$2\" > \"$1/shown.tmp\" && mv -f \"$1/shown.tmp\" \"$1/shown\"", "sh", wall.runDir, wall._shownText]
        onExited: {
            if (wall._shownAgain) {
                wall._shownAgain = false;
                running = true;
            }
        }
    }

    Process {
        id: cursorProc
        command: ["hyprctl", "-j", "cursorpos"]
        stdout: StdioCollector {
            id: cursorOut
        }
        onExited: {
            const w = wall._waiting;
            wall._waiting = null;
            if (!w)
                return;
            let x = null, y = null;
            try {
                const o = JSON.parse(cursorOut.text);
                if (typeof o.x === "number" && typeof o.y === "number") {
                    x = o.x;
                    y = o.y;
                }
            } catch (e) {}
            wall._emit(w.path, w.kind, x, y, w.trigger);
        }
    }

    FileView {
        id: prefsView
        path: Paths.state + "/wallpaper-daemon.json"
        blockLoading: true
        printErrors: false
    }
    FileView {
        id: currentView
        path: Paths.state + "/current-wallpaper"
        blockLoading: true
        printErrors: false
    }

    Component.onCompleted: {
        wall._loadPrefs();
        wall._writeShown();     // empty until the first picture is up
        const p = (currentView.text() || "").trim();
        if (p !== "") {
            wall._emit(p, "fade", null, null, "start");
        } else {
            // nothing chosen yet: every screen is "ready" with no picture
            const m = {};
            for (const s of Quickshell.screens)
                m[s.name] = "";
            wall.shownOn = m;
            wall._writeShown();
        }
    }

    IpcHandler {
        target: "wallpaper"
        function set(path: string, trigger: string, at: string): string {
            return wall.set(path, trigger, at);
        }
        function get(): string {
            return wall.current;
        }
        function ready(): bool {
            return wall.ready;
        }
        function state(): string {
            return JSON.stringify({ "current": wall.current, "target": wall.target, "ready": wall.ready, "error": wall.error, "request": wall.request, "shown": wall.shownOn, "parallax": wall.panOf, "zoom": wall.zoom, "prefs": wall.prefs });
        }
        function pref(key: string, value: string): string {
            return wall.setPref(key, value);
        }
    }
}
