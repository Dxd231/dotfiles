pragma Singleton
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import qs

// The Downloads folder for the dock's stack (macOS-like): the newest files, partial downloads left out, the
// newest one for the dock icon, and whether anything has arrived since the stack was last opened (that time
// is kept in the state dir, so the dot survives a restart). FolderListModel watches the folder itself.
// Downloads still arriving are `active`: browsers write <name>.<random>.<ext>.part (Firefox/LibreWolf) or
// <name>.crdownload (Chromium) beside an empty placeholder, and never say the total, so only the bytes so far
// and the speed are known; they are read once a second while any exist.
Singleton {
    id: svc

    property string dir: ""
    readonly property int max: 12
    // [{ path, url, name, t, isDir, kind }], newest first
    property var files: []
    readonly property var newest: files.length > 0 ? files[0] : null
    readonly property bool unseen: store.ready && newest !== null && newest.t > adapter.seenAt
    // [{ name, part, bytes, speed }]: downloads still arriving; speed in bytes a second
    property var active: []
    readonly property bool receiving: active.length > 0
    // counts up each second the bytes grew (the stack's strip steps on it)
    property int tick: 0

    function markSeen() {
        if (!newest || newest.t <= adapter.seenAt)
            return;
        adapter.seenAt = newest.t;
        store.writeAdapter();
    }
    function open(f) {
        if (f)
            Quickshell.execDetached(["xdg-open", f.path]);
    }
    function openFolder() {
        if (dir !== "")
            Paths.showInFiles(dir);
    }

    // browsers write a partial file and rename it when done; those and hidden files stay out of the stack
    function _partial(name) {
        return /\.(part|crdownload|download|tmp)$/i.test(name) || name.startsWith(".");
    }
    // the name a partial download will have once it is done
    function _finalName(part) {
        const ff = part.match(/^(.*)\.[A-Za-z0-9]{8}(\.[^.]+)?\.part$/);
        if (ff)
            return ff[1] + (ff[2] || "");
        return part.replace(/\.(part|crdownload)$/i, "");
    }
    // partial downloads found below the top folder by the scan (paths)
    property var deep: []
    function rebuild() {
        const parts = [];
        for (let i = 0; i < folder.count; i++) {
            const name = String(folder.get(i, "fileName"));
            if (/\.(part|crdownload)$/i.test(name))
                parts.push({ name: _finalName(name), part: String(folder.get(i, "filePath")) });
        }
        for (const path of deep) {
            if (!parts.some(p => p.part === path))
                parts.push({ name: _finalName(path.slice(path.lastIndexOf("/") + 1)), part: path });
        }
        const old = {};
        for (const a of active)
            old[a.part] = a;
        active = parts.map(p => old[p.part] ? Object.assign({}, old[p.part], { name: p.name }) : { name: p.name, part: p.part, bytes: 0, speed: 0, at: 0 });
        const waiting = new Set(parts.map(p => p.name));
        const out = [];
        for (let i = 0; i < folder.count && out.length < max; i++) {
            const name = String(folder.get(i, "fileName"));
            if (_partial(name))
                continue;
            // the empty placeholder of a download still arriving
            if (waiting.has(name) && Number(folder.get(i, "fileSize")) === 0)
                continue;
            const isDir = !!folder.get(i, "fileIsDir");
            out.push({
                path: String(folder.get(i, "filePath")),
                url: String(folder.get(i, "fileUrl")),
                name: name,
                t: new Date(folder.get(i, "fileModified")).getTime(),
                isDir: isDir,
                kind: isDir ? "folder" : Launcher.fileKind(name)
            });
        }
        files = out;
    }

    // downloads into sub-folders (a browser told to save per site, a torrent client...): FolderListModel only
    // sees the top folder, so look below it every few seconds. Only files written in the last minute count,
    // so an abandoned .part doesn't keep the strip running.
    Timer {
        interval: 3000
        repeat: true
        running: svc.dir !== ""
        triggeredOnStart: true
        onTriggered: if (!scanner.running) {
            scanner.command = ["find", "-L", svc.dir, "-mindepth", "2", "-maxdepth", "6", "-type", "f", "-mmin", "-1", "(", "-name", "*.part", "-o", "-name", "*.crdownload", ")"];
            scanner.running = true;
        }
    }
    Process {
        id: scanner
        stdout: StdioCollector {
            onStreamFinished: {
                const found = this.text.split("\n").filter(l => l !== "").sort();
                if (found.join("\n") === svc.deep.join("\n"))
                    return;
                svc.deep = found;
                settle.restart();
            }
        }
    }

    // bytes so far for each arriving download, once a second while there are any
    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: svc.receiving
        onTriggered: if (!sizer.running) {
            sizer.command = ["stat", "-L", "-c", "%s %n", "--"].concat(svc.active.map(a => a.part));
            sizer.running = true;
        }
    }
    Process {
        id: sizer
        stdout: StdioCollector {
            onStreamFinished: {
                const sizes = {};
                for (const line of this.text.split("\n")) {
                    const cut = line.indexOf(" ");
                    if (cut > 0)
                        sizes[line.slice(cut + 1)] = Number(line.slice(0, cut));
                }
                const now = Date.now();
                let grew = false;
                svc.active = svc.active.map(a => {
                    const b = sizes[a.part];
                    if (b === undefined)
                        return a;
                    const dt = a.at > 0 ? (now - a.at) / 1000 : 0;
                    const inst = dt > 0 ? Math.max(0, b - a.bytes) / dt : 0;
                    if (b > a.bytes)
                        grew = true;
                    // smoothed, so the label doesn't jitter
                    return Object.assign({}, a, { bytes: b, at: now, speed: a.at > 0 ? (a.speed > 0 ? a.speed * 0.6 + inst * 0.4 : inst) : 0 });
                });
                if (grew)
                    svc.tick++;
            }
        }
    }
    function bytesText(n) {
        const u = ["B", "KB", "MB", "GB"];
        let i = 0;
        while (n >= 1000 && i < u.length - 1) {
            n /= 1000;
            i++;
        }
        return (i === 0 ? n : n.toFixed(n < 10 ? 1 : 0)) + " " + u[i];
    }

    Process {
        running: true
        command: ["xdg-user-dir", "DOWNLOAD"]
        stdout: StdioCollector {
            onStreamFinished: {
                const d = this.text.trim();
                svc.dir = d !== "" && d !== Quickshell.env("HOME") ? d : Paths.home + "/Downloads";
            }
        }
    }

    FolderListModel {
        id: folder
        folder: svc.dir !== "" ? "file://" + svc.dir : ""
        sortField: FolderListModel.Time // newest first
        showDirs: true
        showDirsFirst: false
        showDotAndDotDot: false
        showHidden: false
        onStatusChanged: if (status === FolderListModel.Ready) settle.restart()
        onCountChanged: settle.restart()
        onRowsInserted: settle.restart()
        onRowsRemoved: settle.restart()
        onModelReset: settle.restart()
        onDataChanged: settle.restart()
    }
    // a finishing download renames and touches in a burst; read once it settles
    Timer {
        id: settle
        interval: 300
        onTriggered: svc.rebuild()
    }

    FileView {
        id: store
        property bool ready: false
        path: Paths.state + "/downloads-stack.json"
        printErrors: false
        blockLoading: true
        onLoaded: ready = true
        // first run: what is already there counts as seen
        onLoadFailed: {
            adapter.seenAt = Date.now();
            writeAdapter();
            ready = true;
        }
        JsonAdapter {
            id: adapter
            property real seenAt: 0
        }
    }
}
