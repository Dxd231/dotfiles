pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs

// Watches the shell's own memory for a leak. Every minute it reads RssAnon + VmSwap from
// /proc/self/status (the shell's real heap: swapped-out pages count, they are still held) and appends a
// line to memwatch.log with the panels (layer namespaces) that opened, the apps that took focus and the
// shell's own events (notifications, lazy views built / freed, see note()) since the last sample, so a
// jump can be matched to what caused it. The lowest total once warmed up is
// the baseline; each time the total climbs another `step` MB over it, a notification names the panels
// seen most often around the big jumps. The state survives a hot reload (same pid), not a restart.
// `qs ipc call memwatch report` prints the numbers, `check` samples now.
Singleton {
    id: mw

    // minutes between samples
    readonly property int everyMin: 1
    // the baseline is the lowest total seen between warmMin and settleMin minutes after the start: the first
    // panel opens and reloads add ~250 MB in the first minutes, so an earlier floor alerts on a warmed-up shell
    readonly property int warmMin: 20
    readonly property int settleMin: 60
    // MB over the baseline per notification
    readonly property int step: 400
    // a sample this much above the previous one counts as a jump (MB)
    readonly property int jumpMb: 25

    property int anonMb: 0
    property int swapMb: 0
    readonly property int totalMb: anonMb + swapMb
    readonly property int growthMb: adapter.baseline > 0 ? totalMb - adapter.baseline : 0
    property int _pid: 0
    property int _prev: 0
    // what happened since the last sample
    property var _layers: ({})
    property var _apps: ({})
    // shell events -> how many times: "notif:Alarm!" (! = critical), "built:TaskPopupView", "freed:..."
    property var _events: ({})
    readonly property string logPath: Paths.state + "/memwatch.log"

    // the saved state must be in before the first sample, or a reload would look like a fresh start
    property bool _ready: false
    property bool _pending: false

    function sample() {
        if (!mw._ready) {
            mw._pending = true;
            return;
        }
        status.reload();
        const t = status.text();
        const num = k => { const m = t.match(new RegExp("^" + k + ":\\s+(\\d+)", "m")); return m ? Number(m[1]) : 0; };
        const pid = num("Pid");
        if (!pid)
            return;
        mw.anonMb = Math.round(num("RssAnon") / 1024);
        mw.swapMb = Math.round(num("VmSwap") / 1024);
        const now = Date.now();
        let note = "";
        if (pid !== mw._pid) {
            mw._pid = pid;
            if (adapter.pid !== pid) {
                // a fresh process: start over
                adapter.pid = pid;
                adapter.started = now;
                adapter.baseline = 0;
                adapter.nextAlert = 0;
                adapter.jumps = [];
                note = "start";
            } else {
                note = "reload";
            }
            mw._prev = adapter.last || mw.totalMb;
        }
        const settling = now - adapter.started < mw.settleMin * 60000;
        if (now - adapter.started > mw.warmMin * 60000 && (settling || adapter.baseline === 0))
            adapter.baseline = adapter.baseline > 0 ? Math.min(adapter.baseline, mw.totalMb) : mw.totalMb;

        const layers = Object.keys(mw._layers), apps = Object.keys(mw._apps), events = Object.keys(mw._events);
        const delta = mw.totalMb - mw._prev;
        if (delta >= mw.jumpMb && !note) {
            const j = adapter.jumps.slice(-29);
            j.push({ at: now, mb: delta, layers: layers, apps: apps, events: events });
            adapter.jumps = j;
        }
        mw._log([Qt.formatDateTime(new Date(now), "yyyy-MM-dd HH:mm"),"anon=" + mw.anonMb, "swap=" + mw.swapMb, "total=" + mw.totalMb,
                 "delta=" + (delta >= 0 ? "+" : "") + delta, note ? "[" + note + "]" : "",
                 layers.length ? "layers=" + layers.join(",") : "", apps.length ? "apps=" + apps.join(",") : "",
                 events.length ? "events=" + events.map(e => mw._events[e] > 1 ? e + "x" + mw._events[e] : e).join(",") : ""]
                .filter(s => s !== "").join(" "));
        mw._prev = mw.totalMb;
        adapter.last = mw.totalMb;
        mw._layers = {};
        mw._apps = {};
        mw._events = {};

        if (adapter.baseline > 0 && !settling) {
            if (adapter.nextAlert === 0)
                adapter.nextAlert = adapter.baseline + mw.step;
            if (mw.totalMb >= adapter.nextAlert) {
                mw._alert();
                adapter.nextAlert = mw.totalMb + mw.step;
            }
        }
        store.writeAdapter();
    }

    function note(event) {
        const e = Object.assign({}, mw._events);
        e[event] = (e[event] || 0) + 1;
        mw._events = e;
    }

    // the panels and apps seen around the jumps, most often first, weighted by the jump size
    function suspects() {
        const score = {};
        for (const j of adapter.jumps)
            for (const n of j.layers.concat(j.apps, j.events || []))
                score[n] = (score[n] || 0) + j.mb;
        return Object.keys(score).sort((a, b) => score[b] - score[a]).slice(0, 4)
            .map(n => n + " (+" + score[n] + " MB)");
    }

    function _alert() {
        const hours = ((Date.now() - adapter.started) / 3600000).toFixed(1);
        const s = mw.suspects();
        const body = "Up " + mw.growthMb + " MB in " + hours + " h (" + mw.totalMb + " MB now, " + mw.swapMb + " MB in swap)."
            + (s.length ? "\nAround the jumps: " + s.join(", ") + "." : "")
            + "\nLog: " + mw.logPath.replace(Paths.home, "~");
        Quickshell.execDetached(["notify-send", "-a", "Memory watch", "-u", "normal", "-t", "20000", "Shell memory is growing", body]);
    }

    function _settle() {
        if (mw._ready)
            return;
        mw._ready = true;
        if (mw._pending)
            mw.sample();
    }

    function _log(line) {
        Quickshell.execDetached(["sh", "-c", "printf '%s\\n' \"$1\" >> \"$2\"", "sh", line, mw.logPath]);
    }

    function report() {
        const s = mw.suspects();
        return "pid " + mw._pid + ", up " + ((Date.now() - adapter.started) / 3600000).toFixed(1) + " h\n"
            + "now " + mw.totalMb + " MB (" + mw.anonMb + " in RAM, " + mw.swapMb + " in swap)\n"
            + "baseline " + (adapter.baseline || "not set yet") + (adapter.baseline ? " MB, growth " + mw.growthMb + " MB" : "") + "\n"
            + "next notification at " + (adapter.nextAlert || "baseline + " + mw.step) + " MB\n"
            + "jumps: " + adapter.jumps.length + (s.length ? ", around: " + s.join(", ") : "") + "\n"
            + "log: " + mw.logPath;
    }

    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "openlayer") {
                const l = Object.assign({}, mw._layers);
                l[event.data] = true;
                mw._layers = l;
            } else if (event.name === "activewindow") {
                const cls = event.data.split(",")[0];
                if (cls && !mw._apps[cls]) {
                    const a = Object.assign({}, mw._apps);
                    a[cls] = true;
                    mw._apps = a;
                }
            }
        }
    }

    FileView {
        id: status
        path: "/proc/self/status"
        blockLoading: true
        printErrors: false
    }

    Timer {
        interval: mw.everyMin * 60000
        running: true
        repeat: true
        onTriggered: mw.sample()
    }

    FileView {
        id: store
        path: Paths.state + "/memwatch.json"
        printErrors: false
        onLoaded: mw._settle()
        onLoadFailed: mw._settle()

        JsonAdapter {
            id: adapter
            property int pid: 0
            property real started: 0
            property int baseline: 0
            property int nextAlert: 0
            property int last: 0
            property var jumps: []
        }
    }

    IpcHandler {
        target: "memwatch"
        function report(): string { return mw.report(); }
        function check(): string { mw.sample(); return mw.report(); }
    }
}
