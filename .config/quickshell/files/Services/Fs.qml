pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// The disk side of Files: the Rust helper `qs-files` (files/helper) lists, stats, watches, renames, trashes
// and copies (Ops drives those);
// this is its JSON-lines client (the Services/Manga.qml pattern). It runs as long as the window does
// and exits when its stdin closes. Requests made before its "ready" line wait in _pending.
Singleton {
    id: fs

    readonly property string binary: Quickshell.env("QS_FILES_BIN") || Quickshell.env("HOME") + "/.local/bin/qs-files"
    property bool ready: false
    property bool missing: false
    property string version: ""

    // a watched folder changed on disk (exists: false when the folder itself went away)
    signal changed(string path, bool exists)
    // any other push from the helper (a copy job's progress or conflict): the whole object
    signal event(var o)

    property int _seq: 0
    property var _cb: ({})
    property var _pending: []
    property var _watched: []

    function request(req, done) {
        req.id = ++_seq;
        if (done)
            _cb[req.id] = done;
        if (!ready) {
            _pending.push(req);
            return;
        }
        proc.write(JSON.stringify(req) + "\n");
    }

    // the folders open anywhere; the helper follows exactly these
    function watch(paths) {
        const p = paths.filter((x, i) => x && paths.indexOf(x) === i).sort();
        if (JSON.stringify(p) === JSON.stringify(_watched))
            return;
        _watched = p;
        request({ op: "watch", paths: p });
    }

    // thumbnails: a path to the cached PNG (freedesktop cache, shared with Nautilus), "" when there is none.
    // `size` "x-large" (512 px) for the preview, else large (256 px) for tiles. A new folder bumps the
    // generation so the helper drops what is still queued for the old one.
    // `cover`: a folder's or archive's cover picture (first page, album art, ...) for the media layouts
    // `done(path, cancelled)`: cancelled when a newer folder dropped it from the queue (another window may have
    // opened one while this tile was still waiting, so a tile that is still on show asks again)
    property int thumbGen: 0
    function thumb(path, done, size, cover) {
        request({ op: "thumb", path: path, gen: thumbGen, size: size || "large", cover: cover === true }, r => done(r.thumb || "", r.cancelled === true));
    }
    function newThumbGen() {
        thumbGen++;
        request({ op: "thumb_gen", gen: thumbGen });
    }

    // a file opens in its default app; folders are browsed here, never handed out. gio, not xdg-open: GLib
    // skips a handler whose program is gone, where xdg-open falls back to a web browser. Windows programs run
    // through qs-winrun (the newest Proton, from their own folder) whatever the system default says.
    function open(path) {
        if (isWindows(path))
            runWindows(path);
        else
            Quickshell.execDetached(["gio", "open", path]);
        // the Recents list remembers what was opened from here (many openers never tell the xbel)
        request({ op: "recent_add", state: Paths.state, path: path });
    }

    // ---- Windows programs (helper win.rs + files/winrun.sh)
    function isWindows(path) {
        return /\.(exe|msi|bat|cmd|lnk)$/i.test(path);
    }
    // `runner`: a runners id ("" = the default), `tool`: "winecfg"/"winetricks" on that program's prefix
    // Ops shows the snackbars: `launching` now, the helper's winrun_failed event if it dies at once
    signal launching(string name)
    function runWindows(path, runner, tool) {
        launching(tool ? (tool === "winetricks" ? "Winetricks" : "Wine settings") : path.slice(path.lastIndexOf("/") + 1));
        request({ op: "winrun", path: path || "", runner: runner || "", tool: tool || "" }, r => {
            if (r.error)
                event({ event: "winrun_failed", path: path || "", error: r.error });
        });
    }

    // plain text to the clipboard (Copy path); files go through Ops.clip (the helper offers them as files)
    function copyText(text) {
        Quickshell.execDetached(["wl-copy", "--", text]);
    }

    // search ids are global so two tabs' walks never mix their events
    property int searchSeq: 0
    // the tab whose walk the helper is running (one at a time)
    property var searchOwner: null

    function _onLine(line) {
        let o;
        try {
            o = JSON.parse(line);
        } catch (e) {
            return;
        }
        if (o.ready !== undefined) {
            ready = o.ready === true;
            version = o.version || "";
            const q = _pending;
            _pending = [];
            q.forEach(r => proc.write(JSON.stringify(r) + "\n"));
            if (_watched.length)
                proc.write(JSON.stringify({ id: ++_seq, op: "watch", paths: _watched }) + "\n");
            return;
        }
        if (o.event !== undefined) {
            if (o.event === "changed")
                changed(o.path, o.exists !== false);
            else
                event(o);
            return;
        }
        const cb = _cb[o.id];
        if (cb) {
            delete _cb[o.id];
            cb(o);
        }
    }

    Process {
        id: proc
        command: [fs.binary]
        running: !fs.missing
        stdinEnabled: true
        stdout: SplitParser { onRead: line => fs._onLine(line) }
        onExited: code => {
            fs.ready = false;
            const cbs = fs._cb;
            fs._cb = ({});
            // a crash answers every open request with an error rather than leaving it hanging
            Object.keys(cbs).forEach(k => cbs[k]({ error: "The file helper stopped" }));
            // 127 = not installed (files/install.sh); anything else restarts it once the binding re-runs
            if (code === 127)
                fs.missing = true;
            else
                restart.start();
        }
    }
    Timer {
        id: restart
        interval: 1000
        onTriggered: proc.running = true
    }
}
