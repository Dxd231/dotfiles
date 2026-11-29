import QtQuick
import Quickshell.Io

// A helper process that talks one JSON object per line: request(obj, done) sends {id, ...obj} and calls done with
// the reply that carries the same id. It starts on the first request and stops `lingerMs` after the last reply,
// so TV holds no worker while it sits idle. `ready` (a line without an id, e.g. qs-manga's {"ready": true}) is
// awaited when `waitReady` is set; requests made before then are queued.
Item {
    id: w

    property var command: []
    property bool waitReady: false
    property int lingerMs: 60000
    // a reply's payload: the whole object (qs-manga), or `data` when `ok` (spotify.py)
    property bool unwrap: false
    signal event(var obj)

    property bool _up: false
    property bool _ready: false
    property int _seq: 0
    property var _cb: ({})
    property var _queue: []
    // the linger stopped the helper and it hasn't gone yet: a request now waits for the next run
    property bool _stopping: false

    function request(obj, done) {
        const req = Object.assign({}, obj, { id: ++w._seq });
        if (done)
            w._cb[req.id] = done;
        linger.restart();
        if (!proc.running || w._stopping) {
            w._queue.push(req);
            proc.running = true;
        } else if (!w._ready) {
            w._queue.push(req);
        } else {
            proc.write(JSON.stringify(req) + "\n");
        }
    }
    function _flush() {
        w._ready = true;
        const q = w._queue;
        w._queue = [];
        q.forEach(r => proc.write(JSON.stringify(r) + "\n"));
    }

    Timer {
        id: linger
        interval: w.lingerMs
        onTriggered: {
            if (Object.keys(w._cb).length !== 0) {
                restart();
                return;
            }
            w._stopping = true;
            proc.running = false;
        }
    }
    Process {
        id: proc
        command: w.command
        stdinEnabled: true
        onStarted: {
            w._stopping = false;
            if (!w.waitReady)
                w._flush();
        }
        onExited: {
            w._ready = false;
            // the callers waiting for a reply hear nothing; they keep what they had. A request asked while this
            // run was stopping waits in the queue for the next one and keeps its callback (wiping it lost the reply)
            const keep = {};
            w._queue.forEach(r => {
                if (w._cb[r.id])
                    keep[r.id] = w._cb[r.id];
            });
            w._cb = keep;
        }
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                let o;
                try {
                    o = JSON.parse(line);
                } catch (e) {
                    return;
                }
                if (o.id === undefined) {
                    // the ready line is an event too (it can carry the helper's settings)
                    if (o.ready !== undefined && !w._ready)
                        w._flush();
                    w.event(o);
                    return;
                }
                const done = w._cb[o.id];
                delete w._cb[o.id];
                // (the whole reply rides along, so a caller can tell an error, e.g. spotify.py's 429, from no data)
                if (done)
                    done(w.unwrap ? (o.ok ? o.data : null) : o, o);
                linger.restart();
            }
        }
    }
}
