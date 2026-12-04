pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// Apps the dock can't find through a desktop entry or the icon theme (Wine/Proton .exe files, AppImages,
// scripts, binaries run by hand): scripts/app_rescue.py reads the running process once per app for its own
// icon, a name and the command that started it. The records stay in dock-rescued.json (icons in
// app-icons/), so a pinned one keeps its icon and starts again after the app closes.
// Key: the class, lowercased; for a class many apps share (steam_proton, wine) "<class>:<exe name>", told
// apart by the window's pid until the record exists.
Singleton {
    id: rescue

    // key -> { key, cls, name, icon, cmd, cwd }
    property var records: ({})
    // bumped on every change; read it in a binding to follow
    property int rev: 0
    // pid -> key, for windows of a shared class (mutated in place; rev covers it)
    readonly property var _byPid: ({})
    readonly property var shared: ["steam_proton", "wine", "wine64", "wine-preloader"]
    readonly property string iconDir: Paths.state + "/app-icons"
    readonly property string _file: Paths.state + "/dock-rescued.json"

    // the record for a class (or a key), with the window when the class is shared
    function recordFor(clsOrKey, t) {
        rescue.rev;
        const k = String(clsOrKey || "").toLowerCase();
        if (!k)
            return null;
        if (rescue.shared.includes(k)) {
            const pid = t?.lastIpcObject?.pid;
            const pk = pid ? rescue._byPid[pid] : undefined;
            return pk ? (rescue.records[pk] ?? null) : null;
        }
        return rescue.records[k] ?? null;
    }

    // what the dock groups and pins the window under ("" while a shared class waits for its record)
    function keyFor(cls, t) {
        const r = rescue.recordFor(cls, t);
        return r ? r.key : "";
    }

    // the icon to draw; a record without an icon of its own gets the generic app icon
    function iconFor(r) {
        if (!r)
            return "";
        return r.icon ? AppIcons.url(r.icon) : AppIcons.url("application-x-executable");
    }

    // start it again through Hyprland (opens on this workspace, launch snackbar); false without a command
    function launch(r) {
        if (!r || !Array.isArray(r.cmd) || r.cmd.length === 0)
            return false;
        return Launcher.launch({ id: r.key, name: r.name, icon: r.icon, startupClass: r.cls,
                                 command: r.cmd, workingDirectory: r.cwd || "" });
    }

    function forget(key) {
        const r = rescue.records[key];
        if (!r)
            return;
        const next = Object.assign({}, rescue.records);
        delete next[key];
        for (const pid in rescue._byPid)
            if (rescue._byPid[pid] === key)
                delete rescue._byPid[pid];
        rescue.records = next;
        if (r.icon && r.icon.startsWith(rescue.iconDir + "/"))
            Quickshell.execDetached(["/usr/bin/rm", "-f", "--", r.icon]);
        rescue.rev++;
        rescue._save();
    }

    // look a window up once (per pid for shared classes, per class otherwise); cheap to call from bindings
    readonly property var _asked: ({})
    property var _queue: []
    function request(t) {
        const ipc = t?.lastIpcObject;
        const cls = String(t?.wayland?.appId || ipc?.class || ipc?.initialClass || "").trim();
        const pid = Number(ipc?.pid ?? 0);
        if (!rescue._loaded || !cls || !(pid > 0))
            return;
        const low = cls.toLowerCase();
        const isShared = rescue.shared.includes(low);
        const ask = isShared ? "pid:" + pid : low;
        if (rescue._asked[ask] || (!isShared && rescue.records[low]))
            return;
        rescue._asked[ask] = true;
        rescue._queue.push({ pid: pid, cls: cls, xwayland: !!ipc.xwayland });
        Qt.callLater(rescue._pump);
    }

    function _pump() {
        if (probe.running || rescue._queue.length === 0)
            return;
        const job = rescue._queue.shift();
        probe.job = job;
        probe.command = ["python3", Quickshell.shellDir + "/scripts/app_rescue.py",
                         String(job.pid), job.cls, job.xwayland ? "1" : "0", rescue.iconDir];
        probe.running = true;
    }

    Process {
        id: probe
        property var job: null
        stdout: StdioCollector {
            onStreamFinished: {
                let r = null;
                try {
                    r = JSON.parse(text);
                } catch (e) {}
                if (r && r.key) {
                    const next = Object.assign({}, rescue.records);
                    // a fresh look keeps the icon found before when this run found none (a closed X window)
                    const old = next[r.key];
                    if (!r.icon && old && old.icon)
                        r.icon = old.icon;
                    next[r.key] = r;
                    rescue._byPid[probe.job.pid] = r.key;
                    rescue.records = next;
                    rescue.rev++;
                    rescue._save();
                }
            }
        }
        onExited: Qt.callLater(rescue._pump)
    }

    property bool _loaded: false
    FileView {
        path: rescue._file
        printErrors: false
        onLoaded: {
            try {
                const o = JSON.parse(text());
                if (o && typeof o === "object")
                    rescue.records = o;
            } catch (e) {}
            rescue._loaded = true;
            rescue.rev++;
        }
        onLoadFailed: {
            rescue._loaded = true;
            rescue.rev++;
        }
    }

    function _save() {
        Quickshell.execDetached(["sh", "-c", 'mkdir -p -- "$(dirname -- "$1")" && printf %s "$2" > "$1"',
                                 "sh", rescue._file, JSON.stringify(rescue.records)]);
    }
}
