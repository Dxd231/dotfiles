pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs
import qs.Services

// Screenshots and screen recordings for the shell, aware of the windows and workspaces on the
// focused monitor. `open()` freezes the monitor (grim), reads the windows and workspaces from
// hyprctl and lets CaptureOverlay pick a target; the quick actions skip the overlay.
//
//   photo  region / screen   crop of the frozen frame (exact; with the pointer, of a second frame grabbed with
//                            the cursor at the same moment), or a live grim after a delay
//          window            the window itself through screencopy (works for windows that are scrolled
//                            off-screen or on another workspace), grabbed by CaptureGrabber
//          workspace         a panorama of every window of the workspace at its layout position
//   video  gpu-screen-recorder: monitor, region, or a single window through the screencast portal
//          (Picker/run.sh answers the picker from the note this file writes), run detached so a shell
//          reload keeps recording; the state file lets the next shell pick it up again
Singleton {
    id: cap

    readonly property string home: Quickshell.env("HOME")
    readonly property string stateDir: Paths.state
    readonly property string runDir: Quickshell.env("XDG_RUNTIME_DIR") ? Quickshell.env("XDG_RUNTIME_DIR") : "/tmp"
    readonly property string picturesDir: home + "/Pictures/screenshots"
    readonly property string videosDir: home + "/Videos"
    readonly property string thumbDir: stateDir + "/capture-thumbs"
    readonly property string trashDir: stateDir + "/capture-trash"
    readonly property string recState: runDir + "/qs-recording.json"
    readonly property string recLog: runDir + "/qs-recording.log"
    // the shell's PATH has a stale copy of hyprctl in /usr/local/bin ahead of this one, and it cannot start
    readonly property string hyprctl: "/usr/bin/hyprctl"

    property var toast: null
    // when Capture last put something on the clipboard, so the clipboard history does not toast it again
    property real lastCopy: 0

    // ---- options (kept between sessions) ----
    property string mode: "photo"       // photo | video
    property string target: "region"    // region | window | workspace | screen
    property bool pointer: false
    property int delay: 0               // seconds: 0 | 3 | 5 | 10
    property string audio: "system"     // off | system | both  (system sound, or system sound plus the microphone)
    // recording quality (the settings card of the picker)
    property string res: "native"       // native | 1080 | 720 | 480 | custom: the biggest size a video may have
    property int customW: 1280
    property int customH: 720
    property int fps: 60
    property string codec: "h264"       // h264 | hevc (this graphics card cannot encode AV1)
    property string quality: "very_high" // medium | high | very_high
    property int autoStop: 0            // minutes, 0 for never
    property int replaySecs: 60         // how far back the replay buffer reaches
    property string compress: "off"     // what happens to a finished recording: off | smaller | fit
    property int fitMB: 25              // the size "fit" aims under
    readonly property var resolutions: ["native", "1080", "720", "480", "custom"]
    readonly property var fpsList: [30, 60, 100]
    readonly property var codecs: ["h264", "hevc"]
    readonly property var qualities: ["medium", "high", "very_high"]
    readonly property var autoStops: [0, 15, 30, 60]
    readonly property var replayLengths: [30, 60, 120]
    readonly property var compresses: ["off", "smaller", "fit"]
    readonly property var fitSizes: [10, 25, 50, 100]
    function setCompress(v) { compress = v; _saveStore(); }
    function setFitMB(v) { fitMB = v; _saveStore(); }
    function setRes(v) { res = v; _saveStore(); }
    function setCustom(w, h) {
        customW = Math.max(160, Math.min(7680, Math.round(w) || customW));
        customH = Math.max(90, Math.min(4320, Math.round(h) || customH));
        _saveStore();
    }
    function setFps(v) { fps = v; _saveStore(); }
    function setCodec(v) { codec = v; _saveStore(); }
    function setQuality(v) { quality = v; _saveStore(); }
    function setAutoStop(v) { autoStop = v; _saveStore(); }
    function setAudio(v) { audio = v; _saveStore(); }
    // the size a video of `w` x `h` pixels gets: inside the chosen box, same shape, even numbers, never bigger than
    // the source. null means the source's own size
    function outSize(w, h) {
        let bw = 0, bh = 0;
        if (res === "1080") { bw = 1920; bh = 1080; }
        else if (res === "720") { bw = 1280; bh = 720; }
        else if (res === "480") { bw = 854; bh = 480; }
        else if (res === "custom") { bw = customW; bh = customH; }
        else return null;
        const k = Math.min(1, bw / w, bh / h);
        if (k >= 1) return null;
        const ev = n => Math.max(2, Math.floor(n * k / 2) * 2);
        return { w: ev(w), h: ev(h) };
    }
    readonly property var delays: [0, 3, 5, 10]
    readonly property var audios: ["off", "system", "both"]
    function cycleDelay() { delay = delays[(delays.indexOf(delay) + 1) % delays.length]; _saveStore(); }
    readonly property var audioLabels: ({ off: "Recording without sound", system: "Recording the system sound", both: "Recording the system sound and the microphone" })
    function cycleAudio() {
        audio = audios[(audios.indexOf(audio) + 1) % audios.length];
        _saveStore();
        _say(audioLabels[audio]);
    }
    function setMode(m) { mode = m; _saveStore(); }
    function setTarget(t) { target = t; _saveStore(); }
    function setPointer(v) { pointer = v; _saveStore(); }

    // ---- the flow ----
    // idle | capturing | selecting | counting | shooting | saving
    property string phase: "idle"
    readonly property bool busy: phase !== "idle"
    property string frozen: ""
    // the same moment with the cursor drawn in (only while `pointer` is on): shots are cut from it, so panels
    // that close when the picker is clicked (focus grabs) are still in the picture
    property string frozenPointer: ""
    // ws: the monitor's workspace, special: the special workspace shown over it (0 for none),
    // visible: what is actually on screen
    property var mon: ({ name: "", x: 0, y: 0, w: 1920, h: 1080, scale: 1, ws: 1, special: 0, specialName: "", visible: 1 })
    // windows of the focused monitor, in monitor-local logical pixels:
    // { addr, cls, title, ws, wsName, x, y, w, h, onScreen, focused, floating }
    property var windows: []
    // { id, name, label, active, windows: [...] }
    property var workspaces: []
    property string wallpaper: ""
    property string usedMonitor: ""
    property int rounding: 18           // Hyprland's window corner radius, which the saved pictures of windows get too
    property int count: 0               // countdown, seconds left
    property var _spec: null
    property string shotMode: "photo"   // what the running capture is: quick actions leave `mode` (the picker's) alone
    property var _quick: null
    property string _action: "overlay"  // overlay | quick | share
    // a photo wanted by someone else (Clawd's /screen): the picture goes to it instead of Pictures and the card
    property var _hook: null
    property var _hookCancel: null
    // a screen-share request from the portal picker (Picker/run.sh): where the choice is written
    property string _shareOut: ""
    readonly property bool shareMode: _action === "share"
    readonly property bool photoOnly: _hook !== null

    // ---- what happened last (for the card) ----
    property var last: null             // { kind, path, thumb, w, h, bytes, seconds, label, ts, error }
    property bool cardShown: false

    // ---- the recording ----
    property bool recording: false
    // a fresh recording / replay buffer has its first bytes (not one picked up again after a restart): the start toast
    signal recordingBegan()
    signal replayBegan()
    property bool starting: false       // launched, not yet adopted
    property bool recStopping: false
    property bool recPaused: false
    // the file has bytes in it: until then the recorder is only starting (a hung screen-share portal never gets here)
    property bool recReady: false
    property real _recAdopted: 0
    property bool _recStuck: false
    property int recPid: 0
    property string recFile: ""
    property string recLabel: ""
    property string recTarget: ""       // region | window | workspace | screen
    property var recRegion: null        // monitor-local logical rect, for the frame around a region recording
    property var _recData: null
    property real recStart: 0
    property real recPausedAt: 0
    property real recPausedTotal: 0
    property int elapsed: 0             // seconds
    readonly property bool hasRegionFrame: recording && recTarget === "region" && !!recRegion

    function q(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
    function stamp() {
        const d = new Date();
        const p = n => (n < 10 ? "0" : "") + n;
        return d.getFullYear() + "-" + p(d.getMonth() + 1) + "-" + p(d.getDate()) + "_" + p(d.getHours()) + "-" + p(d.getMinutes()) + "-" + p(d.getSeconds());
    }
    // the picture of a workspace covers the monitor and every window of it, wherever the layout put them
    function wsBounds(ws) {
        let x0 = 0, y0 = 0, x1 = mon.w, y1 = mon.h;
        (ws ? ws.windows : []).forEach(c => {
            x0 = Math.min(x0, c.x);
            y0 = Math.min(y0, c.y);
            x1 = Math.max(x1, c.x + c.w);
            y1 = Math.max(y1, c.y + c.h);
        });
        return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 };
    }
    function windowByAddr(a) { return windows.find(w => w.addr === a) || null; }
    function workspaceById(id) { return workspaces.find(w => w.id === id) || null; }
    // one wording for a workspace everywhere: "Workspace 3", "music (special)"
    function wsLabel(ws) {
        if (!ws)
            return "Workspace";
        return ws.id < 0 ? ws.label + " (special)" : "Workspace " + ws.label;
    }
    function labelOf(spec) {
        if (spec.target === "window") {
            const w = windowByAddr(spec.addr);
            return w ? w.cls : "Window";
        }
        if (spec.target === "workspace")
            return wsLabel(workspaceById(spec.id));
        return spec.target === "region" ? "Region" : "Screen";
    }
    function _ocrBusy() { return Ocr.phase === "selecting" || Ocr.phase === "capturing"; }

    // ---- entry points ----
    // the overlay, in the remembered mode and target (or the ones given)
    function open(m, t) {
        if (busy || snap.running || _ocrBusy())
            return;
        const em = m === "photo" || m === "video" ? m : mode;
        if (em === "video" && (recording || starting)) {
            _say("Already recording");
            return;
        }
        if (m === "photo" || m === "video")
            mode = m;
        if (t === "region" || t === "window" || t === "workspace" || t === "screen")
            target = t;
        _action = "overlay";
        _begin();
    }
    // the portal's screen-share picker: the same overlay, choosing what to share instead of what to shoot.
    // The choice is written to `out` as JSON for Picker/run.sh: { kind: screen | window | region | cancel | busy, ... }
    function share(out) {
        if (busy || snap.running || _ocrBusy()) {
            _shareWrite(out, { kind: "busy" });
            return;
        }
        _shareOut = out;
        _hook = null;
        _action = "share";
        if (target === "workspace")
            target = "screen";
        _begin();
    }
    function _shareWrite(out, obj) {
        Quickshell.execDetached(["sh", "-c", 'printf %s "$1" > "$2.tmp" && mv -f "$2.tmp" "$2"', "sh", JSON.stringify(obj), out]);
    }
    function _shareDone(spec) {
        let r;
        if (spec.target === "window") {
            r = { kind: "window", addr: spec.addr };
        } else if (spec.target === "region") {
            const x = Math.max(0, Math.min(mon.w - 1, Math.round(spec.x))), y = Math.max(0, Math.min(mon.h - 1, Math.round(spec.y)));
            r = { kind: "region", name: mon.name, x: x, y: y, w: Math.max(1, Math.min(mon.w - x, Math.round(spec.w))), h: Math.max(1, Math.min(mon.h - y, Math.round(spec.h))) };
        } else {
            r = { kind: "screen", name: mon.name };
        }
        _shareWrite(_shareOut, r);
        _shareOut = "";
        _action = "overlay";
        phase = "idle";
        _dropFrozen();
    }
    // a photo for `done(path)` (a temporary file the caller owns), or `cancelled()`; false when busy
    function pickPhoto(done, cancelled) {
        if (busy || snap.running || _ocrBusy())
            return false;
        _hook = done;
        _hookCancel = cancelled || null;
        _action = "overlay";
        _begin();
        return true;
    }
    // whoever asked for a pick that ended without a result hears about it
    onPhaseChanged: {
        if (phase !== "idle")
            return;
        // a picker that closes without shooting gives the fullscreen window back
        if (_fsRestore !== "")
            _restoreFs(null);
        if (_hook) {
            const c = _hookCancel;
            _hook = null;
            _hookCancel = null;
            if (c)
                c();
        }
        if (_action === "share") {
            _shareWrite(_shareOut, { kind: "cancel" });
            _shareOut = "";
            _action = "overlay";
        }
    }
    function cancel() {
        if (phase === "selecting" || phase === "capturing" || phase === "counting") {
            countTimer.stop();
            // a capture still in flight deletes its own frame when it finds nobody wants it
            const wasCapturing = phase === "capturing";
            phase = "idle";
            if (!wasCapturing)
                _dropFrozen();
        }
    }
    // no overlay: shoot the screen, the focused window, or the current workspace right away
    // `arg` picks a particular workspace (its id) or window (its address) instead of the current one
    function quick(kind, t, arg) {
        if (busy || snap.running || _ocrBusy())
            return;
        if (kind === "video" && (recording || starting)) {
            _say("Already recording");
            return;
        }
        _quick = { mode: kind === "video" ? "video" : "photo", target: t, arg: arg || "" };
        _action = "quick";
        _begin();
    }
    function toggleRecording() {
        if (recording || starting)
            stopRecording();
        else
            open("video", null);
    }

    function _begin() {
        _dropFrozen();
        const m = Hyprland.focusedMonitor;
        const name = m ? m.name : "";
        const stamp = Date.now();
        frozen = runDir + "/qs-capture-frozen-" + stamp + ".png";
        frozenPointer = pointer ? runDir + "/qs-capture-frozen-pointer-" + stamp + ".png" : "";
        Hyprland.refreshToplevels();
        phase = "capturing";
        // the monitor is the focused one; before Hyprland has reported any focus (a fresh shell) ask hyprctl
        snap.command = ["sh", "-c",
            'h="$3"; m="$1"; [ -n "$m" ] || m=$("$h" monitors -j | python3 -c "import json,sys; ms=json.load(sys.stdin); print(next((x[\'name\'] for x in ms if x[\'focused\']), ms[0][\'name\']))"); ' +
            'grim -o "$m" "$2" || { echo FAIL; exit 1; }; [ -z "$4" ] || grim -c -o "$m" "$4"; "$h" clients -j; echo @@@; "$h" workspaces -j; echo @@@; "$h" monitors -j; echo @@@; awww query 2>/dev/null; echo @@@; "$h" getoption decoration:rounding -j; echo "@@@$m"',
            "sh", name, frozen, hyprctl, frozenPointer];
        snap.running = true;
    }
    function _dropFrozen() {
        if (frozen !== "")
            Quickshell.execDetached(["rm", "-f", frozen]);
        if (frozenPointer !== "")
            Quickshell.execDetached(["rm", "-f", frozenPointer]);
        frozen = "";
        frozenPointer = "";
    }
    Process {
        id: snap
        stdout: StdioCollector {
            onStreamFinished: cap._snapshot(text)
        }
    }
    function _snapshot(text) {
        if (phase !== "capturing") {
            // cancelled while it ran: the frame it made is nobody's
            if (frozen !== "")
                _dropFrozen();
            return;
        }
        if (text.indexOf("FAIL") === 0 || text.indexOf("@@@") < 0) {
            phase = "idle";
            _dropFrozen();
            _say("Could not capture the screen");
            return;
        }
        let clients = [], wss = [], mons = [];
        try {
            const parts = text.split("@@@");
            clients = JSON.parse(parts[0]);
            wss = JSON.parse(parts[1]);
            mons = JSON.parse(parts[2]);
            usedMonitor = (parts[5] || "").trim();
            try {
                rounding = Math.max(0, Number(JSON.parse(parts[4]).int) || 0);
            } catch (e) {
                rounding = 18;
            }
            // the wallpaper of this monitor, else the first one listed
            const lines = (parts[3] || "").split("\n");
            const mine = lines.find(l => l.indexOf(": " + usedMonitor + ":") >= 0) || lines[0] || "";
            const m = /image:\s*(\S.*)$/.exec(mine);
            wallpaper = m ? m[1].trim() : "";
        } catch (e) {
            phase = "idle";
            _dropFrozen();
            _say("Could not read the window list");
            return;
        }
        const mm = mons.find(x => x.name === usedMonitor) || mons.find(x => x.focused) || mons[0];
        if (!mm) {
            phase = "idle";
            _dropFrozen();
            return;
        }
        const sc = mm.scale || 1;
        // newer Hyprland lists no special workspace as { name: "", type: "" } without an id
        const sp = mm.specialWorkspace && Number(mm.specialWorkspace.id) ? mm.specialWorkspace : null;
        const info = { name: mm.name, x: mm.x, y: mm.y, w: Math.round(mm.width / sc), h: Math.round(mm.height / sc), scale: sc,
                       ws: mm.activeWorkspace ? mm.activeWorkspace.id : 1, special: sp ? sp.id : 0, specialName: sp ? String(sp.name).replace(/^special:/, "") : "" };
        info.visible = info.special !== 0 ? info.special : info.ws;
        mon = info;
        const list = [];
        clients.forEach(c => {
            if (!c.mapped || c.hidden || c.monitor !== mm.id || c.size[0] < 2 || c.size[1] < 2)
                return;
            const x = c.at[0] - mm.x, y = c.at[1] - mm.y, w = c.size[0], h = c.size[1];
            const ix = Math.min(x + w, info.w) - Math.max(x, 0), iy = Math.min(y + h, info.h) - Math.max(y, 0);
            list.push({ addr: String(c.address).replace(/^0x/, ""), cls: c.class || c.initialClass || "window", title: c.title || "",
                        ws: c.workspace.id, wsName: c.workspace.name, x: x, y: y, w: w, h: h, floating: !!c.floating, fs: c.fullscreen > 0,
                        onScreen: c.workspace.id === info.visible && ix > 8 && iy > 8, focused: c.focusHistoryID === 0 });
        });
        list.sort((a, b) => (b.onScreen - a.onScreen) || ((a.ws === info.visible ? 0 : 1) - (b.ws === info.visible ? 0 : 1)) || (a.ws - b.ws) || (a.x - b.x));
        windows = list;
        const wl = [];
        wss.filter(w => w.monitor === mm.name || w.monitorID === mm.id || w.id === info.visible).forEach(w => {
            const mine = list.filter(c => c.ws === w.id);
            if (mine.length === 0 && w.id !== info.visible && w.id !== info.ws)
                return;
            wl.push({ id: w.id, name: w.name, label: w.id < 0 ? String(w.name).replace(/^special:/, "") : String(w.name), active: w.id === info.visible, windows: mine });
        });
        wl.sort((a, b) => (b.active - a.active) || ((a.id < 0) - (b.id < 0)) || (a.id - b.id));
        workspaces = wl;

        if (_action === "quick") {
            const k = _quick;
            _quick = null;
            shotMode = k.mode;
            const spec = _specFor(k.target, k.arg);
            if (!spec) {
                phase = "idle";
                _dropFrozen();
                _say("Nothing to capture here");
                return;
            }
            _spec = spec;
            _fire();
            return;
        }
        // Hyprland (0.57) leaves an overlay that maps over a fullscreen window at alpha 0: it takes the pointer and
        // draws nothing. Take the window out of fullscreen while the picker is up (the frozen frame hides the change)
        // and put it back before anything is shot or recorded.
        const fsw = clients.find(c => c.mapped && !c.hidden && c.monitor === mm.id && c.workspace.id === info.visible && c.fullscreen >= 2);
        if (fsw) {
            _fsRestore = String(fsw.address).replace(/^0x/, "");
            fsDrop.command = [hyprctl, "dispatch", _fsCall(_fsRestore, "unset")];
            fsDrop.running = true;
            return;
        }
        phase = "selecting";
    }

    // ---- a fullscreen window set aside while the picker is up ----
    property string _fsRestore: ""
    property var _afterFs: null
    function _fsCall(addr, action) {
        return 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "' + action + '", window = "address:0x' + addr + '" })';
    }
    Process {
        id: fsDrop
        onExited: {
            if (cap.phase === "capturing")
                cap.phase = "selecting";
            else
                cap._restoreFs(null);
        }
    }
    // puts the window back into fullscreen; `then` runs once it has settled (right away when there is nothing to restore)
    function _restoreFs(then) {
        if (_fsRestore === "") {
            if (then)
                then();
            return;
        }
        fsSet.command = [hyprctl, "dispatch", _fsCall(_fsRestore, "set")];
        _fsRestore = "";
        _afterFs = then;
        fsSet.running = true;
    }
    Process {
        id: fsSet
        onExited: fsSettle.restart()
    }
    // the app redraws at its fullscreen size before the shot or the recording starts
    Timer {
        id: fsSettle
        interval: 300
        onTriggered: {
            const f = cap._afterFs;
            cap._afterFs = null;
            if (f)
                f();
        }
    }
    function _specFor(t, arg) {
        if (t === "window") {
            const w = arg !== "" ? windowByAddr(String(arg).replace(/^0x/, "")) : windows.find(x => x.focused && x.onScreen) || windows.find(x => x.onScreen);
            return w ? { target: "window", addr: w.addr } : null;
        }
        if (t === "workspace") {
            const id = arg !== "" ? Number(arg) : mon.visible;
            return workspaceById(id) ? { target: "workspace", id: id } : null;
        }
        return { target: "screen", x: 0, y: 0, w: mon.w, h: mon.h };
    }

    // ---- shooting ----
    // the overlay's confirm; `spec` = { target, x, y, w, h } | { target, addr } | { target, id }
    function shoot(spec) {
        if (phase !== "selecting")
            return;
        if (_action === "share") {
            _shareDone(spec);
            return;
        }
        if (mode === "video" && !photoOnly && (recording || starting)) {
            _say("Already recording");
            return;
        }
        _saveStore();
        _spec = spec;
        shotMode = photoOnly ? "photo" : mode;
        if (_fsRestore !== "") {
            _restoreFs(() => cap._go());
            return;
        }
        _go();
    }
    function _go() {
        if (phase !== "selecting")
            return;
        if (delay > 0) {
            count = delay;
            phase = "counting";
            Sound.play("tick");
            countTimer.restart();
        } else {
            _fire();
        }
    }
    Timer {
        id: countTimer
        interval: 1000
        repeat: true
        onTriggered: {
            cap.count -= 1;
            if (cap.count > 0) {
                Sound.play("tick");
            } else {
                stop();
                cap._fire();
            }
        }
    }
    // what is read from the screen again (after the overlay and countdown are gone) rather than cut from the frozen
    // frame: only a delayed shot. The pointer comes from `frozenPointer`, else (a frame made before it was turned on)
    // from a live read
    readonly property bool _live: (_action === "overlay" && delay > 0) || (pointer && frozenPointer === "")
    function _fire() {
        phase = "shooting";
        const s = _spec;
        if (shotMode === "video") {
            _record(s);
            return;
        }
        if (s.target === "window" || s.target === "workspace") {
            _grabWindows(s);
            return;
        }
        const tmp = runDir + "/qs-capture-" + Date.now() + ".png";
        if (_live) {
            // let the overlay and the countdown finish fading before the screen is read again
            settle.pending = { s: s, tmp: tmp };
            settle.restart();
        } else {
            _cropFrozen(s, tmp);
        }
    }
    Timer {
        id: settle
        interval: 420
        property var pending: null
        onTriggered: {
            const p = pending;
            pending = null;
            if (p)
                cap._grimLive(p.s, p.tmp);
        }
    }
    function _geometry(s) {
        return (mon.x + Math.round(s.x)) + "," + (mon.y + Math.round(s.y)) + " " + Math.max(1, Math.round(s.w)) + "x" + Math.max(1, Math.round(s.h));
    }
    function _grimLive(s, tmp) {
        shotProc.meta = { label: labelOf(s) };
        shotProc.tmp = tmp;
        shotProc.command = ["grim"].concat(pointer ? ["-c"] : []).concat(["-g", _geometry(s), tmp]);
        shotProc.running = true;
    }
    function _cropFrozen(s, tmp) {
        const k = mon.scale;
        shotProc.meta = { label: labelOf(s) };
        shotProc.tmp = tmp;
        shotProc.command = ["magick", pointer && frozenPointer !== "" ? frozenPointer : frozen, "-crop", Math.round(s.w * k) + "x" + Math.round(s.h * k) + "+" + Math.round(s.x * k) + "+" + Math.round(s.y * k), "+repage", tmp];
        shotProc.running = true;
    }
    Process {
        id: shotProc
        property var meta: ({})
        property string tmp: ""
        onExited: code => {
            if (phase !== "shooting")
                return;
            if (code !== 0)
                cap._fail("The screenshot could not be taken");
            else
                cap._savePhoto(tmp, meta);
        }
    }

    // windows and workspaces go through CaptureGrabber (screencopy of the toplevels): first one picture per
    // window, then, for a workspace, the pictures laid out as the layout has them
    property var grab: null             // a job for the grabber, see CaptureGrabber
    property int _grabSeq: 0
    property var grabMeta: ({})
    property var _pano: null            // { target, items, w, h, out, files, bg, queue, cur, orig, origWs }
    function _grabWindows(s) {
        const stampId = Date.now();
        const out = runDir + "/qs-capture-" + stampId + ".png";
        let items = [], w = 0, h = 0, label = labelOf(s);
        if (s.target === "window") {
            const win = windowByAddr(s.addr);
            if (!win) {
                _fail("That window is gone");
                return;
            }
            items = [{ addr: win.addr, x: 0, y: 0, w: win.w, h: win.h, radius: win.fs ? 0 : rounding }];
            w = win.w;
            h = win.h;
        } else {
            const ws = workspaceById(s.id);
            const list = ws ? ws.windows : [];
            const b = wsBounds(ws);
            w = b.w;
            h = b.h;
            items = list.map(c => ({ addr: c.addr, x: c.x - b.x, y: c.y - b.y, w: c.w, h: c.h, radius: c.fs ? 0 : rounding }));
            label = wsLabel(ws) + " · " + list.length + (list.length === 1 ? " window" : " windows");
        }
        grabMeta = { label: label, target: s.target, addr: s.addr };
        items.forEach((i, n) => { i.out = runDir + "/qs-capture-part-" + stampId + "-" + n + ".png"; });
        const orig = windows.find(x => x.focused);
        _pano = { target: s.target, items: items, w: w, h: h, out: out, files: ({}), bg: s.target === "workspace" ? wallpaper : "", queue: [],
                  cur: "", orig: orig ? orig.addr : "" };
        grab = { id: ++_grabSeq, compose: false, items: items, cursor: pointer };
    }
    function grabDone(id, ok, missing) {
        if (!grab || grab.id !== id || !_pano)
            return;
        const job = grab;
        grab = null;
        const p = _pano;
        if (job.compose) {
            const parts = Object.keys(p.files).map(a => p.files[a]);
            _pano = null;
            Quickshell.execDetached(["rm", "-f"].concat(parts));
            if (ok)
                _savePhoto(p.out, grabMeta);
            else
                _fail("The workspace could not be captured");
            return;
        }
        job.items.forEach(i => {
            if (!missing || missing.indexOf(i.addr) < 0)
                p.files[i.addr] = i.out;
        });
        if (job.rescue) {
            _rescueNext();
            return;
        }
        if (missing && missing.length > 0) {
            // windows scrolled out of the layout give no picture: bring each into view in turn
            p.queue = missing.slice();
            _rescueNext();
            return;
        }
        _composePano();
    }
    // Hyprland's scrolling layout does not draw a window that sits wholly outside the viewport, so it has
    // no picture to copy. Focusing it scrolls it in; it is grabbed, and focus goes back to where it was.
    function _focusWindow(addr) {
        Hyprland.dispatch('hl.dsp.focus({ window = "address:0x' + addr + '" })');
    }
    function _restoreFocus(orig) {
        if (orig !== "")
            _focusWindow(orig);
        else
            Hyprland.dispatch("hl.dsp.focus({ workspace = " + mon.ws + " })");
    }
    function _rescueNext() {
        const p = _pano;
        if (p.queue.length === 0) {
            _restoreFocus(p.orig);
            _composePano();
            return;
        }
        p.cur = p.queue.shift();
        p.polls = 0;
        p.lastX = null;
        _focusWindow(p.cur);
        rescueTick.restart();
    }
    // wait until the window has stopped moving inside the monitor, not for a fixed time
    Timer {
        id: rescueTick
        interval: 170
        onTriggered: {
            rescuePoll.command = [cap.hyprctl, "clients", "-j"];
            rescuePoll.running = true;
        }
    }
    Process {
        id: rescuePoll
        stdout: StdioCollector {
            onStreamFinished: cap._rescuePolled(text)
        }
    }
    function _rescuePolled(text) {
        const p = _pano;
        if (!p || !p.cur)
            return;
        let c = null;
        try {
            c = JSON.parse(text).find(x => String(x.address).replace(/^0x/, "") === p.cur) || null;
        } catch (e) {}
        const item = p.items.find(i => i.addr === p.cur);
        if (!item || !c) {
            _rescueNext();
            return;
        }
        p.polls += 1;
        const x = c.at[0] - mon.x;
        const inView = x + c.size[0] > 8 && x < mon.w - 8;
        const still = p.lastX !== null && Math.abs(p.lastX - x) < 1;
        p.lastX = x;
        if ((inView && still) || p.polls >= 22) {
            rescueGo.restart();
        } else {
            rescueTick.restart();
        }
    }
    // one more beat for the window to draw itself where it came to rest
    Timer {
        id: rescueGo
        interval: 220
        onTriggered: {
            const p = cap._pano;
            const item = p ? p.items.find(i => i.addr === p.cur) : null;
            if (!item) {
                if (p)
                    cap._rescueNext();
                return;
            }
            cap.grab = { id: ++cap._grabSeq, compose: false, rescue: true, items: [item], cursor: false };
        }
    }
    function _composePano() {
        const p = _pano;
        const have = p.items.filter(i => p.files[i.addr]);
        if (p.items.length > 0 && have.length === 0) {
            _fail(p.target === "window" ? "That window could not be captured" : "No window of the workspace could be captured");
            return;
        }
        // a window alone is composed too, on nothing, so its corners come out rounded like on screen
        grab = { id: ++_grabSeq, compose: true, plain: p.target === "window", w: p.w, h: p.h, out: p.out, bg: p.bg,
                 items: have.map(i => ({ addr: i.addr, x: i.x, y: i.y, w: i.w, h: i.h, radius: i.radius, file: p.files[i.addr] })) };
    }

    // ---- saving a photo ----
    function _savePhoto(tmp, meta) {
        if (_hook) {
            const h = _hook;
            _hook = null;
            _hookCancel = null;
            _clearJobs();
            phase = "idle";
            _dropFrozen();
            h(tmp);
            return;
        }
        phase = "saving";
        const dest = picturesDir + "/Screenshot_" + stamp() + ".png";
        saver.meta = meta;
        // two shots in the same second must not replace each other
        saver.command = ["sh", "-c",
            'd="$2"; base="${d%.png}"; n=1; while [ -e "$d" ]; do n=$((n+1)); d="${base}_$n.png"; done; ' +
            'mkdir -p "$3" && mv -f "$1" "$d" && echo "$d|$(magick identify -format "%w %h" "$d")|$(stat -c %s "$d")"',
            "sh", tmp, dest, picturesDir];
        saver.running = true;
    }
    Process {
        id: saver
        property var meta: ({})
        stdout: StdioCollector {
            onStreamFinished: {
                const m = /^(.+)\|(\d+) (\d+)\|(\d+)/.exec(text.trim());
                if (!m) {
                    cap._fail("The screenshot could not be saved");
                    return;
                }
                cap._shown({ kind: "photo", path: m[1], thumb: m[1], w: Number(m[2]), h: Number(m[3]), bytes: Number(m[4]), seconds: 0,
                             label: saver.meta.label || "", ts: Date.now() });
                cap._copyResult(cap.last);
                Sound.play("shutter");
            }
        }
    }
    // the card: a result, or a failure. A recording that ends only shows its card; the picker and the
    // screenshot flow are none of its business
    function _present(r) {
        last = r;
        cardShown = true;
    }
    function _shown(r) {
        _clearJobs();
        phase = "idle";
        _dropFrozen();
        _present(r);
    }
    function _fail(message) {
        _clearJobs();
        phase = "idle";
        _dropFrozen();
        _present({ kind: shotMode === "video" ? "video" : "photo", error: message, ts: Date.now() });
    }
    // whatever a capture left behind: the grabber's job, rescue steps, and the pictures of single windows
    function _clearJobs() {
        grab = null;
        rescueTick.stop();
        rescueGo.stop();
        settle.stop();
        launchLater.stop();
        if (_pano) {
            Quickshell.execDetached(["rm", "-f"].concat(_pano.items.map(i => i.out)));
            _pano = null;
        }
    }
    function _say(text) {
        if (toast)
            toast.showToast(text);
    }
    function dismissCard() { cardShown = false; }

    // a capture that never finishes (the grabber gone, a process lost) must not block the next one
    Timer {
        interval: 60000
        running: cap.phase === "shooting" || cap.phase === "saving"
        onTriggered: {
            if (cap._pano)
                cap._restoreFocus(cap._pano.orig);
            cap._fail("The capture timed out");
        }
    }

    // ---- recording ----
    function _record(s) {
        if (recording || starting) {
            phase = "idle";
            _dropFrozen();
            _say("Already recording");
            return;
        }
        const info = { label: labelOf(s), target: s.target, start: Date.now(), region: s.target === "region" ? { x: s.x, y: s.y, w: s.w, h: s.h } : null, autoStop: autoStop };
        let capture = ["-w", mon.name];
        let pre = "";
        let audioPart = "";
        let switching = false;
        const win = s.target === "window" ? windowByAddr(s.addr) : null;
        if (s.target === "region") {
            // pixels, and even sizes for the encoder
            const k = mon.scale;
            const rw = Math.max(2, Math.floor(s.w * k / 2) * 2), rh = Math.max(2, Math.floor(s.h * k / 2) * 2);
            capture = ["-w", "region", "-region", rw + "x" + rh + "+" + (mon.x + Math.round(s.x * k)) + "+" + (mon.y + Math.round(s.y * k))];
        } else if (win) {
            capture = ["-w", "portal", "-restore-portal-session", "no"];
            if (!win.onScreen) {
                // a window outside the layout's viewport is not drawn, so there would be nothing to record
                _focusWindow(win.addr);
                switching = true;
            }
            pre = "printf 'window:%s\\n' " + q(win.addr) + " > " + q(runDir + "/qs-share-preselect") + "; ";
        } else if (s.target === "workspace") {
            // the recording is of the monitor: show the workspace on it first
            const ws = workspaceById(s.id);
            if (s.id < 0) {
                if (s.id !== mon.special) {
                    Hyprland.dispatch('hl.dsp.workspace.toggle_special("' + (ws ? ws.label : "") + '")');
                    switching = true;
                }
            } else {
                if (mon.special !== 0) {
                    Hyprland.dispatch('hl.dsp.workspace.toggle_special("' + mon.specialName + '")');
                    switching = true;
                }
                if (s.id !== mon.ws) {
                    Hyprland.dispatch("hl.dsp.focus({ workspace = " + s.id + " })");
                    switching = true;
                }
            }
        }
        if (audio !== "off") {
            if (win) {
                // that program's own sound, when it has a stream; the whole output otherwise
                pre += "app=$(gpu-screen-recorder --list-application-audio 2>/dev/null | grep -ix -m1 -- " + q(win.cls) + "); " +
                       'if [ -n "$app" ]; then src="app:$app"; else src=default_output; fi; ';
            } else {
                pre += "src=default_output; ";
            }
            audioPart = audio === "both" ? '-a "$src|default_input" ' : '-a "$src" ';
        }
        // the picture the recorder reads, in pixels, so a smaller size can be asked for
        const kp = mon.scale;
        let src = { w: mon.w * kp, h: mon.h * kp };
        if (s.target === "region")
            src = { w: Math.floor(s.w * kp / 2) * 2, h: Math.floor(s.h * kp / 2) * 2 };
        else if (win)
            src = { w: win.w * kp, h: win.h * kp };
        const out = outSize(src.w, src.h);
        const sizePart = out ? "-s " + out.w + "x" + out.h + " " : "";
        const base = videosDir + "/Video_" + stamp();
        const py = 'import json,sys; d=json.loads(sys.argv[1]); d["file"]=sys.argv[2]; print(json.dumps({"pid": int(sys.argv[3]), "data": d}))';
        // the file name is the first free one; the state file carries it and the pid (the shell becomes the recorder)
        const script = "mkdir -p " + q(videosDir) + "; " + pre +
            "base=" + q(base) + '; out="$base.mp4"; n=1; while [ -e "$out" ]; do n=$((n+1)); out="${base}_$n.mp4"; done; ' +
            "python3 -c " + q(py) + " " + q(JSON.stringify(info)) + ' "$out" "$$" > ' + q(recState + ".tmp") + " && mv -f " + q(recState + ".tmp") + " " + q(recState) + "; " +
            "exec gpu-screen-recorder " + capture.map(q).join(" ") + " " + sizePart + "-f " + fps + " -k " + codec + " -q " + quality + " -c mp4 -cursor " + (pointer ? "yes" : "no") + " " + audioPart +
            '-o "$out" 2>' + q(recLog);
        launchLater.interval = switching ? 800 : 450;
        launchLater.fn = () => {
            starting = true;
            startingTimer.restart();
            Quickshell.execDetached(["setsid", "-f", "sh", "-c", script]);
            phase = "idle";
            _dropFrozen();
        };
        // the overlay has to be gone (and a switch done), or it ends up in the first frames
        launchLater.restart();
    }
    Timer {
        id: launchLater
        interval: 450
        property var fn: null
        onTriggered: if (fn) fn()
    }
    // a launch that never shows up as a recording stops counting as starting
    Timer {
        id: startingTimer
        interval: 8000
        onTriggered: cap.starting = false
    }

    function stopRecording() {
        if (recPid > 0 && !recStopping) {
            recStopping = true;
            // a recorder that ignores the stop (hung on the portal) is ended after a while
            Quickshell.execDetached(["sh", "-c",
                'kill -INT "$1"; sleep 10; kill -0 "$1" 2>/dev/null && { kill -TERM "$1"; sleep 5; kill -KILL "$1" 2>/dev/null; }; true',
                "sh", String(recPid)]);
        }
    }
    // no bytes in the file after 12 s: end the recorder and let the card say what happened
    function _killStuck() {
        if (recPid <= 0 || recStopping)
            return;
        _recStuck = true;
        recStopping = true;
        Quickshell.execDetached(["sh", "-c", 'kill -TERM "$1"; sleep 2; kill -KILL "$1" 2>/dev/null; true', "sh", String(recPid)]);
    }
    Timer {
        interval: 1000
        repeat: true
        running: cap.recording && !cap.recReady && !cap.recStopping
        onTriggered: fileCheck.running = true
    }
    Process {
        id: fileCheck
        command: ["stat", "-c", "%s", cap.recFile]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!cap.recording || cap.recReady)
                    return;
                if ((Number(text.trim()) || 0) > 0) {
                    cap.recReady = true;
                    // the clock starts with the first bytes, not with the launch (unless this is a recording picked up again)
                    if (Date.now() - cap.recStart < 60000) {
                        cap.recStart = Date.now();
                        cap.recordingBegan();
                    }
                    cap._tick();
                } else if (Date.now() - cap._recAdopted > 12000) {
                    cap._killStuck();
                }
            }
        }
    }
    function pauseRecording() {
        if (!recording || recPid <= 0 || recStopping)
            return;
        Quickshell.execDetached(["kill", "-USR2", String(recPid)]);
        if (recPaused) {
            recPausedTotal += Date.now() - recPausedAt;
            recPaused = false;
        } else {
            recPausedAt = Date.now();
            recPaused = true;
        }
        _tick();
        // so a shell that restarts mid-recording knows it is paused
        recWatch.setText(JSON.stringify({ pid: recPid, data: _recData, paused: recPaused, pausedAt: recPausedAt, pausedTotal: recPausedTotal }) + "\n");
    }
    function _tick() {
        if (!recReady) {
            elapsed = 0;
            return;
        }
        const now = recPaused ? recPausedAt : Date.now();
        elapsed = Math.max(0, Math.floor((now - recStart - recPausedTotal) / 1000));
        const limit = _recData && _recData.autoStop ? _recData.autoStop * 60 : 0;
        if (limit > 0 && elapsed >= limit && !recStopping) {
            _say("Recording stopped after " + _recData.autoStop + " min");
            stopRecording();
        }
    }
    Timer {
        interval: 500
        repeat: true
        running: cap.recording
        onTriggered: cap._tick()
    }
    // the recorder is not our child, so look for it by pid
    Timer {
        interval: cap.recStopping ? 250 : 1000
        repeat: true
        running: cap.recording && cap.recPid > 0
        onTriggered: alive.running = true
    }
    Process {
        id: alive
        command: ["kill", "-0", String(cap.recPid)]
        onExited: code => {
            if (code !== 0 && cap.recording)
                cap._recordingEnded();
        }
    }
    // a state file only counts when its pid is still our recorder (or the shell about to become it), so a
    // crash or a reused pid never brings back a recording that is not there
    property var _adoptObj: null
    function _adopt(obj) {
        if (recording || adoptCheck.running || !obj || !obj.pid || !obj.data)
            return;
        _adoptObj = obj;
        adoptCheck.command = ["sh", "-c", 'grep -qE "^(sh|gpu-screen)" /proc/$1/comm 2>/dev/null', "sh", String(obj.pid)];
        adoptCheck.running = true;
    }
    Process {
        id: adoptCheck
        onExited: code => {
            const obj = cap._adoptObj;
            cap._adoptObj = null;
            if (code === 0 && obj && !cap.recording)
                cap._adoptNow(obj);
            else if (code !== 0 && !cap.recording && !cap.starting)
                Quickshell.execDetached(["rm", "-f", cap.recState]);
        }
    }
    function _adoptNow(obj) {
        recPid = obj.pid;
        _recData = obj.data;
        recFile = obj.data.file;
        recLabel = obj.data.label;
        recTarget = obj.data.target;
        recRegion = obj.data.region || null;
        recStart = obj.data.start;
        recPausedTotal = obj.pausedTotal || 0;
        recPausedAt = obj.pausedAt || 0;
        recPaused = !!obj.paused;
        recStopping = false;
        _recStuck = false;
        recReady = false;
        _recAdopted = Date.now();
        starting = false;
        recording = true;
        _tick();
    }
    function _recordingEnded() {
        const file = recFile, label = recLabel;
        const stuck = _recStuck;
        _recStuck = false;
        recReady = false;
        recording = false;
        recStopping = false;
        recPaused = false;
        recPid = 0;
        recRegion = null;
        _recData = null;
        Quickshell.execDetached(["rm", "-f", recState]);
        _inspect(file, label, stuck);
    }
    function _inspect(file, label, stuck) {
        finishing.file = file;
        finishing.label = label;
        finishing.stuck = stuck;
        // the first frame, the size, the length, and, if the recorder complained, what it said
        finishing.command = ["sh", "-c",
            'mkdir -p "$3"; t="$3/$(basename "$1" .mp4).png"; ffmpeg -v error -y -ss 0.3 -i "$1" -frames:v 1 -vf scale=480:-2 "$t" 2>/dev/null; ' +
            'echo "$t|$(stat -c %s "$1" 2>/dev/null)|$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$1" 2>/dev/null)|$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=s=x:p=0 "$1" 2>/dev/null)|$(grep -iE "error|fail|cannot|unable" "$4" 2>/dev/null | tail -n 2 | tr "\\n|" "  ")"',
            "sh", file, "", thumbDir, recLog];
        finishing.running = true;
    }
    Process {
        id: finishing
        property string file: ""
        property string label: ""
        property bool stuck: false
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim().split("|");
                const bytes = Number(p[1]) || 0;
                if (bytes < 1024) {
                    const why = (p[4] || "").trim();
                    const msg = finishing.stuck
                        ? "The screen-share portal did not answer, so nothing was recorded. Restart it: systemctl --user restart xdg-desktop-portal-hyprland"
                        : "The recording could not be started" + (why !== "" ? ": " + why : "");
                    cap._present({ kind: "video", error: msg, ts: Date.now() });
                    return;
                }
                const dim = (p[3] || "").split("x");
                cap._present({ kind: "video", path: finishing.file, thumb: p[0], w: Number(dim[0]) || 0, h: Number(dim[1]) || 0, bytes: bytes,
                             seconds: Math.round(Number(p[2]) || 0), label: finishing.label, ts: Date.now() });
                cap._copyResult(cap.last);
                Sound.play("recStop");
                if (cap.compress !== "off" && !finishing.stuck && !cap.job)
                    cap.compress_(finishing.file, cap.compress, cap.fitMB, 0, 0);
            }
        }
    }
    FileView {
        id: recWatch
        path: cap.recState
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                cap._adopt(JSON.parse(text()));
            } catch (e) {}
        }
    }

    // ---- the replay buffer ----
    // A second recorder that keeps the last `replaySecs` seconds of the screen in memory all the time; saving it
    // (SIGUSR1) writes them to a Replay_*.mp4, which then goes through the same card as a recording. Run detached,
    // with its own state file, so a shell reload leaves it be.
    property bool replaying: false
    property int replayPid: 0
    property bool replaySaving: false
    property bool replayStarting: false
    readonly property string replayState: runDir + "/qs-replay.json"
    function setReplaySecs(v) {
        replaySecs = v;
        _saveStore();
        // the length is fixed when the buffer starts
        if (replaying) {
            stopReplay();
            replayRestart.restart();
        }
    }
    Timer {
        id: replayRestart
        interval: 1500
        onTriggered: cap.startReplay()
    }
    function toggleReplay() {
        if (replaying)
            stopReplay();
        else
            startReplay();
    }
    function startReplay() {
        if (replaying || replayStarting)
            return;
        replayStarting = true;
        replayStartTimer.restart();
        const fm = Hyprland.focusedMonitor;
        const name = mon.name !== "" ? mon.name : fm ? fm.name : "";
        const out = outSize(mon.w * mon.scale, mon.h * mon.scale);
        const sizePart = out ? "-s " + out.w + "x" + out.h + " " : "";
        const audioPart = audio === "off" ? "" : audio === "both" ? "-a 'default_output|default_input' " : "-a default_output ";
        const script = "mkdir -p " + q(videosDir) + "; m=" + q(name) + '; ' +
            '[ -n "$m" ] || m=$(' + hyprctl + ' monitors -j | python3 -c "import json,sys; ms=json.load(sys.stdin); print(next((x[\'name\'] for x in ms if x[\'focused\']), ms[0][\'name\']))"); ' +
            "printf '{\"pid\": %s, \"secs\": " + replaySecs + "}\\n' \"$$\" > " + q(replayState + ".tmp") + " && mv -f " + q(replayState + ".tmp") + " " + q(replayState) + "; " +
            'exec gpu-screen-recorder -w "$m" -r ' + replaySecs + " -replay-storage ram -c mp4 " + sizePart + "-f " + fps + " -k " + codec + " -q " + quality + " -cursor " + (pointer ? "yes" : "no") + " " + audioPart +
            "-v no -o " + q(videosDir) + " 2>" + q(recLog + ".replay");
        Quickshell.execDetached(["setsid", "-f", "sh", "-c", script]);
    }
    Timer {
        id: replayStartTimer
        interval: 8000
        onTriggered: cap.replayStarting = false
    }
    function stopReplay() {
        if (replayPid > 0)
            Quickshell.execDetached(["sh", "-c", 'kill -INT "$1"; sleep 8; kill -0 "$1" 2>/dev/null && kill -KILL "$1"; true', "sh", String(replayPid)]);
        replaying = false;
        replayPid = 0;
        Quickshell.execDetached(["rm", "-f", replayState]);
    }
    // the buffer is written out as a Replay_*.mp4 and shown on the card
    function saveReplay() {
        if (!replaying) {
            _say("The replay buffer is off");
            return;
        }
        if (replaySaving)
            return;
        replaySaving = true;
        _say("Saving the last " + (replaySecs >= 60 ? replaySecs / 60 + " min" : replaySecs + " s"));
        replaySaver.command = ["sh", "-c",
            't0=$(date +%s); kill -USR1 "$1" || exit 1; ' +
            'for i in $(seq 1 60); do f=$(find -H "$2" -maxdepth 1 -name "Replay_*.mp4" -newermt "@$t0" 2>/dev/null | head -n 1); ' +
            'if [ -n "$f" ]; then a=$(stat -c %s "$f"); sleep 1; b=$(stat -c %s "$f"); [ "$a" = "$b" ] && { echo "$f"; exit 0; }; fi; sleep 0.5; done; exit 1',
            "sh", String(replayPid), videosDir];
        replaySaver.running = true;
    }
    Process {
        id: replaySaver
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim();
                if (f !== "")
                    cap._inspect(f, "Replay", false);
            }
        }
        onExited: code => {
            cap.replaySaving = false;
            if (code !== 0)
                cap._say("Could not save the replay");
        }
    }
    // pick the buffer up again after a shell restart, and notice when it ends
    FileView {
        id: replayWatch
        path: cap.replayState
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const o = JSON.parse(text());
                if (o.pid && !cap.replaying) {
                    replayCheck.pid = o.pid;
                    replayCheck.command = ["sh", "-c", 'grep -qE "^(sh|gpu-screen)" /proc/$1/comm 2>/dev/null', "sh", String(o.pid)];
                    replayCheck.running = true;
                }
            } catch (e) {}
        }
    }
    Process {
        id: replayCheck
        property int pid: 0
        onExited: code => {
            if (code === 0 && !cap.replaying) {
                const fresh = cap.replayStarting;
                cap.replayPid = pid;
                cap.replaying = true;
                cap.replayStarting = false;
                if (fresh)
                    cap.replayBegan();
            } else if (code !== 0 && !cap.replaying && !cap.replayStarting) {
                Quickshell.execDetached(["rm", "-f", cap.replayState]);
            }
        }
    }
    Timer {
        interval: 2000
        repeat: true
        running: cap.replaying
        onTriggered: replayAlive.running = true
    }
    Process {
        id: replayAlive
        command: ["kill", "-0", String(cap.replayPid)]
        onExited: code => {
            if (code !== 0 && cap.replaying) {
                cap.replaying = false;
                cap.replayPid = 0;
                Quickshell.execDetached(["rm", "-f", cap.replayState]);
            }
        }
    }

    // ---- compressing and trimming ----
    // One job at a time, run detached (a shell reload keeps it going) by a script that reports in files: a
    // progress file written by ffmpeg, a result file at the end and a meta file with the script's pid.
    // The result replaces the original file; the original waits a day in the trash folder (Undo).
    property var job: null              // { path, mode: smaller | fit | copy, mb, from, to, eff, pid, pct }
    readonly property string jobProg: runDir + "/qs-compress.progress"
    readonly property string jobRes: runDir + "/qs-compress.result"
    readonly property string jobMeta: runDir + "/qs-compress.json"
    // `mode` smaller: HEVC at a fixed quality; fit: a bitrate that lands under `mb` MB; copy: a lossless cut
    // (`from`/`to` in seconds, 0 for the start or the end; a cut with a re-encode is exact, a copy snaps to keyframes)
    function compress_(path, mode, mb, from, to) {
        if (job) {
            _say("Already working on a video");
            return;
        }
        const total = last && last.path === path ? last.seconds : 0;
        const eff = Math.max(1, (to > 0 ? to : total) - from);
        const meta = { path: path, mode: mode, mb: mb, from: from, to: to, eff: eff, pct: 0, pid: 0 };
        job = meta;
        const out = path.replace(/\.mp4$/, "") + ".work.mp4";
        const script = [
            'in="$1"; out="$2"; mode="$3"; mb="$4"; from="$5"; to="$6"; prog="$7"; res="$8"; trash="$9"; thumbs="${10}"; meta="${11}"; metafile="${12}"',
            'rm -f "$prog" "$res"',
            'printf \'{"pid": %s, "job": %s}\\n\' "$$" "$meta" > "$metafile.tmp" && mv -f "$metafile.tmp" "$metafile"',
            'fail() { printf \'fail|%s\\n\' "$1" > "$res.tmp"; mv -f "$res.tmp" "$res"; rm -f "$out"; exit 1; }',
            'ss=(); [ -n "$from" ] && ss+=(-ss "$from"); [ -n "$to" ] && ss+=(-to "$to")',
            'dur=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$in" 2>/dev/null) || fail "cannot read the video"',
            'eff=$(awk -v d="$dur" -v f="${from:-0}" -v t="${to:-0}" \'BEGIN{e=(t>0?t:d)-f; if(e<1)e=1; print e}\')',
            'run() { ffmpeg -v error -y -nostdin -stats_period 0.5 "${ss[@]}" -i "$in" -map 0:v:0 -map \'0:a?\' "$@" -movflags +faststart -progress "$prog" "$out" 2>"$res.err"; }',
            'enc=(-c:v hevc_nvenc -preset p6 -tag:v hvc1 -multipass fullres)',
            'aud=(-c:a aac -b:a 128k)',
            'case "$mode" in',
            '  copy) run -c copy || fail "the cut failed";;',
            '  smaller) run "${enc[@]}" -rc vbr -cq 30 -b:v 0 "${aud[@]}" || fail "$(tail -n 1 "$res.err")";;',
            '  fit)',
            '    v=$(awk -v m="$mb" -v e="$eff" \'BEGIN{v=(m*8*1024*1024*0.95-128000*e)/e; if(v<80000)v=80000; printf "%d", v}\')',
            '    for try in 1 2; do',
            '      run "${enc[@]}" -rc vbr -b:v "$v" -maxrate "$((v*115/100))" -bufsize "$((v*2))" "${aud[@]}" || fail "$(tail -n 1 "$res.err")"',
            '      [ "$(stat -c %s "$out")" -le "$((mb*1048576))" ] && break',
            '      v=$((v*80/100))',
            '    done;;',
            'esac',
            '[ -s "$out" ] || fail "nothing was written"',
            'mkdir -p "$trash" "$thumbs"; mv -f "$in" "$trash/" && mv -f "$out" "$in" || fail "could not replace the file"',
            't="$thumbs/$(basename "$in" .mp4)-$(date +%s).png"; ffmpeg -v error -y -ss 0.3 -i "$in" -frames:v 1 -vf scale=480:-2 "$t" 2>/dev/null',
            'rm -f "$res.err"',
            'printf \'ok|%s|%s|%s\\n\' "$(stat -c %s "$in")" "$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$in")" "$t" > "$res.tmp"; mv -f "$res.tmp" "$res"'
        ].join("\n");
        Quickshell.execDetached(["setsid", "-f", "bash", "-c", script, "bash", path, out, mode, String(mb), from > 0 ? String(from) : "", to > 0 ? String(to) : "",
                                 jobProg, jobRes, trashDir, thumbDir, JSON.stringify(meta), jobMeta]);
    }
    function compressLast(mode, mb) {
        if (last && last.kind === "video" && last.path)
            compress_(last.path, mode, mb || fitMB, 0, 0);
    }
    function trimLast(from, to, exact) {
        if (last && last.kind === "video" && last.path)
            compress_(last.path, exact && compress !== "off" ? compress : "copy", fitMB, from, to);
    }
    function _jobEnded(text) {
        const p = text.trim().split("|");
        const j = job;
        job = null;
        Quickshell.execDetached(["rm", "-f", jobProg, jobRes, jobMeta]);
        if (!j)
            return;
        if (p[0] !== "ok") {
            _say("Could not process the video" + (p[1] ? ": " + p[1] : ""));
            if (last && last.path === j.path)
                last = Object.assign({}, last, { jobError: p[1] || "It failed" });
            return;
        }
        if (last && last.path === j.path) {
            last = Object.assign({}, last, { was: last.was || last.bytes, bytes: Number(p[1]) || 0, seconds: Math.round(Number(p[2]) || 0), thumb: p[3] || last.thumb, jobError: "" });
            cardShown = true;
        }
        Sound.play("recStop");
    }
    // Undo for a compression or a trim: the original comes back from the trash
    function restoreOriginal() {
        if (!last || !last.path || !(last.was > 0))
            return;
        const r = last;
        restore.file = r.path;
        restore.label = r.label || "";
        restore.command = ["sh", "-c", 'mv -f "$2/$(basename "$1")" "$1"', "sh", r.path, trashDir];
        restore.running = true;
    }
    Process {
        id: restore
        property string file: ""
        property string label: ""
        onExited: code => {
            if (code === 0)
                cap._inspect(file, label, false);
        }
    }
    FileView {
        id: jobResWatch
        path: cap.jobRes
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: cap._jobEnded(text())
    }
    FileView {
        id: jobProgWatch
        path: cap.jobProg
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const m = text().match(/out_time_us=(\d+)/g);
            if (!m || !cap.job)
                return;
            const us = Number(m[m.length - 1].split("=")[1]) || 0;
            cap.job = Object.assign({}, cap.job, { pct: Math.max(0, Math.min(0.99, us / 1e6 / cap.job.eff)) });
        }
    }
    // a shell that restarts mid-job picks it up again from the meta file
    FileView {
        id: jobMetaWatch
        path: cap.jobMeta
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const o = JSON.parse(text());
                if (!cap.job)
                    cap.job = Object.assign({}, o.job, { pid: o.pid });
                else if (cap.job.path === o.job.path && !cap.job.pid)
                    cap.job = Object.assign({}, cap.job, { pid: o.pid });
            } catch (e) {}
        }
    }
    // the script is gone and left no result
    Timer {
        interval: 3000
        repeat: true
        running: cap.job !== null && cap.job.pid > 0
        onTriggered: jobAlive.running = true
    }
    Process {
        id: jobAlive
        command: ["kill", "-0", String(cap.job ? cap.job.pid : 0)]
        onExited: code => {
            if (code !== 0 && cap.job) {
                jobResWatch.reload();
                jobGone.restart();
            }
        }
    }
    Timer {
        id: jobGone
        interval: 1000
        onTriggered: if (cap.job) cap._jobEnded("fail|The job stopped unexpectedly")
    }

    // ---- the card's actions ----
    function _copyResult(r) {
        if (!r || !r.path)
            return;
        lastCopy = Date.now();
        if (r.kind === "video")
            Quickshell.execDetached(["sh", "-c", "printf 'file://%s\\n' " + q(r.path) + " | wl-copy -t text/uri-list"]);
        else
            Quickshell.execDetached(["sh", "-c", "wl-copy -t image/png < " + q(r.path)]);
    }
    function copyLast() {
        if (!last || !last.path)
            return;
        _copyResult(last);
        _say(last.kind === "video" ? "Copied the file" : "Copied the image");
    }
    function openLast() { if (last && last.path) Quickshell.execDetached(["xdg-open", last.path]); }
    function folderLast() {
        if (last && last.path)
            Paths.showInFiles(last.path);
    }
    function editLast() {
        if (last && last.kind === "photo")
            Quickshell.execDetached(["satty", "--filename", last.path, "--output-filename", last.path, "--early-exit", "--copy-command", "wl-copy"]);
    }
    // the file goes to a holding folder for a day; Undo puts that very one back, whatever was captured since
    function deleteLast() {
        if (!last || !last.path)
            return;
        const r = last;
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$2" && mv -f "$1" "$2/" ; find "$2" -type f -mtime +1 -delete', "sh", r.path, trashDir]);
        cardShown = false;
        if (toast)
            toast.showToast(r.kind === "video" ? "Recording deleted" : "Screenshot deleted", "Undo", () => cap.undoDelete(r));
    }
    function undoDelete(r) {
        Quickshell.execDetached(["sh", "-c", 'mv -f "$2/$(basename "$1")" "$1"', "sh", r.path, trashDir]);
        if (!cardShown) {
            last = r;
            cardShown = true;
        }
    }

    // ---- housekeeping ----
    // leftovers of a shell that went away mid-capture, and old video thumbnails
    Component.onCompleted: Quickshell.execDetached(["sh", "-c",
        'find "$1" -maxdepth 1 -name "qs-capture-*" -mmin +60 -delete 2>/dev/null; find "$2" -type f -mtime +30 -delete 2>/dev/null', "sh", runDir, thumbDir])

    // ---- persistence ----
    function _saveStore() {
        adapter.mode = mode;
        adapter.target = target;
        adapter.pointer = pointer;
        adapter.delay = delay;
        adapter.audio = audio;
        adapter.res = res;
        adapter.customW = customW;
        adapter.customH = customH;
        adapter.fps = fps;
        adapter.codec = codec;
        adapter.quality = quality;
        adapter.autoStop = autoStop;
        adapter.compress = compress;
        adapter.replaySecs = replaySecs;
        adapter.fitMB = fitMB;
        store.writeAdapter();
    }
    FileView {
        id: store
        path: cap.stateDir + "/capture.json"
        printErrors: false
        blockLoading: true
        onLoaded: {
            cap.mode = adapter.mode === "video" ? "video" : "photo";
            cap.target = ["region", "window", "workspace", "screen"].indexOf(adapter.target) >= 0 ? adapter.target : "region";
            cap.pointer = !!adapter.pointer;
            cap.delay = cap.delays.indexOf(adapter.delay) >= 0 ? adapter.delay : 0;
            // "mic" was the first name for "both"
            cap.audio = adapter.audio === "mic" ? "both" : cap.audios.indexOf(adapter.audio) >= 0 ? adapter.audio : "system";
            cap.res = cap.resolutions.indexOf(adapter.res) >= 0 ? adapter.res : "native";
            cap.customW = adapter.customW >= 160 ? adapter.customW : 1280;
            cap.customH = adapter.customH >= 90 ? adapter.customH : 720;
            cap.fps = cap.fpsList.indexOf(adapter.fps) >= 0 ? adapter.fps : 60;
            cap.codec = cap.codecs.indexOf(adapter.codec) >= 0 ? adapter.codec : "h264";
            cap.quality = cap.qualities.indexOf(adapter.quality) >= 0 ? adapter.quality : "very_high";
            cap.autoStop = cap.autoStops.indexOf(adapter.autoStop) >= 0 ? adapter.autoStop : 0;
            cap.replaySecs = cap.replayLengths.indexOf(adapter.replaySecs) >= 0 ? adapter.replaySecs : 60;
            cap.compress = cap.compresses.indexOf(adapter.compress) >= 0 ? adapter.compress : "off";
            cap.fitMB = cap.fitSizes.indexOf(adapter.fitMB) >= 0 ? adapter.fitMB : 25;
        }
        JsonAdapter {
            id: adapter
            property string mode: "photo"
            property string target: "region"
            property bool pointer: false
            property int delay: 0
            property string audio: "system"
            property string res: "native"
            property int customW: 1280
            property int customH: 720
            property int fps: 60
            property string codec: "h264"
            property string quality: "very_high"
            property int autoStop: 0
            property string compress: "off"
            property int replaySecs: 60
            property int fitMB: 25
        }
    }
}
