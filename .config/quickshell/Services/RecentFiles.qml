pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Recently used files per app, for the dock menu's "Recent" group. GTK and most toolkits log every file an
// app opens in ~/.local/share/recently-used.xbel; scripts/recent_files.py groups it by the program that
// opened each file (the Exec's first word, since the logged app name is often the file manager) and drops
// files that are gone. Re-read when the file changes, and when a menu asks after it has gone quiet a while
// (an atomic rewrite can slip past the watch).
Singleton {
    id: svc

    readonly property string xbel: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/recently-used.xbel"
    // program -> [{ path, name, t, dir }], newest first
    property var byProgram: ({})
    property real readAt: 0
    property string _last: ""

    function prog(word) {
        const w = String(word || "").trim();
        return w.substring(w.lastIndexOf("/") + 1).toLowerCase();
    }
    // the program a desktop entry runs: the first word of its command that isn't `env` or VAR=value
    function entryProgram(entry) {
        const cmd = Array.from(entry?.command ?? []);
        while (cmd.length > 0 && (cmd[0] === "env" || /^[A-Za-z_][A-Za-z0-9_]*=/.test(cmd[0])))
            cmd.shift();
        return cmd.length > 0 ? prog(cmd[0]) : "";
    }

    // apps that don't log their own files but open another's: m3e-mpv plays what mpv played
    readonly property var borrows: ({ "m3e-mpv": ["mpv"] })

    // the newest `n` files the app opened; also matched by its desktop id, so a flatpak finds its own
    function forEntry(entry, n) {
        if (!entry)
            return [];
        const own = entryProgram(entry);
        const keys = [own, String(entry.id || "").replace(/\.desktop$/, "").toLowerCase()].concat(borrows[own] ?? []);
        const seen = {};
        let all = [];
        for (const k of keys)
            for (const r of (k !== "" ? byProgram[k] ?? [] : []))
                if (!seen[r.path]) {
                    seen[r.path] = true;
                    all.push(r);
                }
        all.sort((a, b) => b.t - a.t);
        return all.slice(0, n ?? 5);
    }

    // opens a recent file in the app it came from; gtk-launch fills the entry's %f/%u codes itself
    function open(entry, path) {
        if (!entry || !path)
            return;
        Quickshell.execDetached(["gtk-launch", String(entry.id).replace(/\.desktop$/, ""), path]);
    }

    function refresh() {
        if (!reader.running)
            reader.running = true;
        else
            again.restart();
    }
    // a menu opening calls this; a fresh read is skipped
    function touch() {
        if (Date.now() - readAt > 10000)
            refresh();
    }

    Process {
        id: reader
        command: ["python3", "-I", Quickshell.shellPath("scripts/recent_files.py"), svc.xbel]
        stdout: StdioCollector {
            onStreamFinished: {
                svc.readAt = Date.now();
                const t = this.text.trim();
                if (t === "" || t === svc._last)
                    return;
                try {
                    svc.byProgram = JSON.parse(t);
                    svc._last = t;
                } catch (e) {
                    console.warn("recent files: bad output:", e);
                }
            }
        }
    }
    // the xbel is rewritten in bursts; read once it settles
    Timer {
        id: again
        interval: 1500
        onTriggered: svc.refresh()
    }
    FileView {
        path: svc.xbel
        preload: false
        watchChanges: true
        printErrors: false
        onFileChanged: again.restart()
    }
    Component.onCompleted: refresh()
}
