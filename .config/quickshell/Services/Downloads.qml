pragma Singleton
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs

// The Downloads folder for the dock's stack (macOS-like): the newest files, partial downloads left out, the
// newest one for the dock icon, and whether anything has arrived since the stack was last opened (that time
// is kept in the state dir, so the dot survives a restart). FolderListModel watches the folder itself.
// Downloads still arriving are `active`: browsers write <name>.<random>.<ext>.part (Firefox/LibreWolf) or
// <name>.crdownload (Chromium) beside an empty placeholder, and never say the total, so only the bytes so far
// and the speed are known; they are read once a second while any exist. Mister Download Manager writes
// <name>.mdm.part at its full length (sparse: the blocks in use are the bytes so far) beside <name>.mdm.json,
// whose "size" is the total; a paused one stops growing and drops out after a minute like an abandoned .part.
// When MDM's own list (downloads.json, watched) names downloads that aren't complete, those come from it instead
// (anywhere on disk, torrents and videos too): paused (Stopped) and failed (Error) ones stay until MDM resolves
// them, and moving ones are read live from its automation API (`misterdownloadmanager-cli status`, which needs
// `api on`; without it the .mdm.part files above still count them).
Singleton {
    id: svc

    property string dir: ""
    readonly property int max: 12
    // [{ path, url, name, t, isDir, kind }], newest first
    property var files: []
    readonly property var newest: files.length > 0 ? files[0] : null
    readonly property bool unseen: store.ready && newest !== null && newest.t > adapter.seenAt
    // [{ name, part, bytes, speed, total, state, mdmId, error }]: downloads not done yet; speed in bytes a second,
    // total 0 = unknown; state downloading | queued | paused | failed; mdmId only on MDM's
    property var active: []
    // something is moving
    readonly property bool receiving: active.some(a => a.state === "downloading" || a.state === "queued")
    readonly property bool stalled: active.some(a => a.state === "paused" || a.state === "failed")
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
    // MDM: start a paused or failed download again, or pause one (automation API)
    function resume(a) {
        if (a && a.mdmId !== undefined)
            Quickshell.execDetached(["misterdownloadmanager-cli", "start", String(a.mdmId)]);
    }
    function pause(a) {
        if (a && a.mdmId !== undefined)
            Quickshell.execDetached(["misterdownloadmanager-cli", "pause", String(a.mdmId)]);
    }
    // MDM can't be told to show one download, so bring its window up (or start it / hand off to it)
    readonly property bool hasMdm: active.some(a => a.mdmId !== undefined)
    function openMdm() {
        const t = Hyprland.toplevels.values.find(w => (w.lastIpcObject && w.lastIpcObject.class === "misterdownloadmanager") || (w.wayland && w.wayland.appId === "misterdownloadmanager"));
        if (t)
            Launcher.goToWindow(String(t.address));
        else
            Quickshell.execDetached(["misterdownloadmanager"]);
    }
    // where a click on a download goes: MDM for its own, the folder otherwise
    function openFor(a) {
        if (a && a.mdmId !== undefined)
            openMdm();
        else
            openFolder();
    }
    function openFolder() {
        if (dir !== "")
            Paths.showInFiles(dir);
    }

    // browsers write a partial file and rename it when done; those and hidden files stay out of the stack
    function _partial(name) {
        return /\.(part|crdownload|download|tmp)$/i.test(name) || /\.mdm\.json$/i.test(name) || name.startsWith(".");
    }
    // the name a partial download will have once it is done
    function _finalName(part) {
        if (/\.mdm\.part$/i.test(part))
            return part.slice(0, -9);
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
            // MDM's come from the scan, which leaves out paused ones
            if (/\.(part|crdownload)$/i.test(name) && !/\.mdm\.part$/i.test(name))
                parts.push({ name: _finalName(name), part: String(folder.get(i, "filePath")) });
        }
        for (const path of deep) {
            if (!parts.some(p => p.part === path))
                parts.push({ name: _finalName(path.slice(path.lastIndexOf("/") + 1)), part: path });
        }
        const old = {};
        for (const a of active)
            old[a.part] = a;
        // MDM's own list wins over its part files: all its paused/failed ones, and moving ones while its API answers
        const mdm = [];
        for (const m of mdmItems) {
            const state = m.status === "Stopped" ? "paused" : m.status === "Error" ? "failed" : m.status === "Queued" ? "queued" : "downloading";
            if ((state === "downloading" || state === "queued") && !mdmApi)
                continue;
            const live = mdmLive[m.id];
            const part = m.path + ".mdm.part";
            mdm.push({
                name: m.file,
                part: part,
                bytes: live ? live.downloaded : m.downloaded,
                total: live ? live.size : m.size,
                speed: live && state === "downloading" ? live.speed : 0,
                at: 0,
                state: state,
                mdmId: m.id,
                error: m.error || ""
            });
        }
        const taken = new Set(mdm.map(a => a.part));
        active = parts.filter(p => !taken.has(p.part)).map(p => old[p.part] ? Object.assign({}, old[p.part], { name: p.name }) : { name: p.name, part: p.part, bytes: 0, speed: 0, total: 0, at: 0, state: "downloading" }).concat(mdm);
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
    // so an abandoned .part doesn't keep the strip running. MDM's are looked for in the top folder too, as
    // paused ones sit there unchanged.
    Timer {
        interval: 3000
        repeat: true
        running: svc.dir !== ""
        triggeredOnStart: true
        onTriggered: if (!scanner.running) {
            scanner.command = ["find", "-L", svc.dir, "-mindepth", "1", "-maxdepth", "6", "-type", "f", "-mmin", "-1", "(", "-name", "*.mdm.part", "-o", "(", "-path", svc.dir + "/*/*", "(", "-name", "*.part", "-o", "-name", "*.crdownload", ")", ")", ")"];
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

    // bytes so far for each arriving download, once a second while there are any: "<bytes> <total> <path>";
    // an MDM part is counted by its blocks in use, its total read from the sidecar
    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: svc.active.some(a => a.mdmId === undefined)
        onTriggered: if (!sizer.running) {
            sizer.command = ["sh", "-c", 'for p; do case "$p" in *.mdm.part) t=$(grep -m1 -o \'"size": *[0-9]*\' "${p%.part}.json" 2>/dev/null | grep -o "[0-9]*$"); u=$(stat -L -c "%b %B" -- "$p" 2>/dev/null) || continue; set -- $u; echo "$(($1 * $2)) ${t:-0} $p" ;; *) stat -L -c "%s 0 %n" -- "$p" 2>/dev/null ;; esac; done', "sh"].concat(svc.active.filter(a => a.mdmId === undefined).map(a => a.part));
            sizer.running = true;
        }
    }
    Process {
        id: sizer
        stdout: StdioCollector {
            onStreamFinished: {
                const sizes = {};
                const totals = {};
                for (const line of this.text.split("\n")) {
                    const m = line.match(/^(\d+) (\d+) (.+)$/);
                    if (m) {
                        sizes[m[3]] = Number(m[1]);
                        totals[m[3]] = Number(m[2]);
                    }
                }
                const now = Date.now();
                let grew = false;
                svc.active = svc.active.map(a => {
                    const b = sizes[a.part];
                    if (b === undefined || a.mdmId !== undefined)
                        return a;
                    const dt = a.at > 0 ? (now - a.at) / 1000 : 0;
                    const inst = dt > 0 ? Math.max(0, b - a.bytes) / dt : 0;
                    if (b > a.bytes)
                        grew = true;
                    // smoothed, so the label doesn't jitter
                    return Object.assign({}, a, { bytes: b, total: totals[a.part], at: now, speed: a.at > 0 ? (a.speed > 0 ? a.speed * 0.6 + inst * 0.4 : inst) : 0 });
                });
                if (grew)
                    svc.tick++;
            }
        }
    }
    // ---- Mister Download Manager ----
    // [{ id, file, path, status, size, downloaded, error }]: its list, less the complete ones
    property var mdmItems: []
    // id -> { status, size, downloaded, speed } from the automation API
    property var mdmLive: ({})
    // the API answered last time (off by default in MDM)
    property bool mdmApi: false
    readonly property bool _mdmMoving: mdmItems.some(m => m.status === "Downloading" || m.status === "Queued")
    FileView {
        id: mdmList
        path: Paths.home + "/.local/share/misterdownloadmanager/downloads.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            try {
                const o = JSON.parse(text());
                svc.mdmItems = (o.items || []).filter(i => i.status !== "Complete" && i.dest).map(i => ({
                    id: i.id,
                    file: String(i.file_name || i.dest.slice(i.dest.lastIndexOf("/") + 1)),
                    path: String(i.dest),
                    status: String(i.status),
                    size: Number(i.size) || 0,
                    downloaded: Number(i.downloaded) || 0,
                    error: i.error ? String(i.error) : ""
                }));
            } catch (e) {
                return;
            }
            if (svc._mdmMoving)
                mdmPoll.restart();
            settle.restart();
        }
        onLoadFailed: if (svc.mdmItems.length > 0) {
            svc.mdmItems = [];
            settle.restart();
        }
    }
    // MDM saves its list by replacing the file, which can lose the watch: look again now and then
    Timer {
        interval: 10000
        repeat: true
        running: true
        onTriggered: mdmList.reload()
    }
    // live bytes and speed while MDM has something moving; one call takes about a second
    Timer {
        id: mdmPoll
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: svc._mdmMoving
        onTriggered: if (!mdmStatus.running)
            mdmStatus.running = true
    }
    Process {
        id: mdmStatus
        command: ["misterdownloadmanager-cli", "--json", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                let o = null;
                try {
                    o = JSON.parse(this.text);
                } catch (e) {}
                const api = !!o && Array.isArray(o.downloads);
                const live = {};
                let grew = false;
                if (api) {
                    for (const d of o.downloads) {
                        if (d.status === "Complete")
                            continue;
                        live[d.id] = { status: String(d.status), size: Number(d.size) || 0, downloaded: Number(d.downloaded) || 0, speed: Number(d.speed) || 0 };
                        const was = svc.mdmLive[d.id];
                        if (was && live[d.id].downloaded > was.downloaded)
                            grew = true;
                    }
                }
                svc.mdmLive = live;
                if (api !== svc.mdmApi)
                    svc.mdmApi = api;
                if (grew)
                    svc.tick++;
                svc.rebuild();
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
