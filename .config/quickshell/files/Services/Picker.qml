pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.Services

// The file chooser portal's side inside Finder (files/portal.py hands over requests with `files pick`): one
// request is on screen at a time, the next waits in `queue`. A request is the JSON portal.py wrote (mode
// open | save | saveFiles, title, filters as glob lists, choices, the suggested name and folder). The card
// (Ui/PickerCard) browses `set.current`; its answer goes to the result file the portal polls:
// { response: 0 | 1, paths: [...], filter: index, choices: { id: value } }.
Singleton {
    id: pk

    // the request on screen, where its answer goes, and the one folder-browsing TabSet behind the card
    property var req: null
    property string out: ""
    property var set: null
    // the previous request's tabs, kept while its card folds away
    property var old: null
    readonly property bool active: req !== null
    // requests waiting for the card: [{ file, out }]
    property var queue: []
    // a request given up while it was still being read
    property string _dead: ""

    readonly property Component _setMaker: Component { TabSet {} }

    // a request file from the portal: show it, or queue it behind the one on screen
    function open(file, outFile) {
        if (active || out !== "") {
            queue = queue.concat([{ file: file, out: outFile }]);
            return;
        }
        out = outFile;
        reader.command = ["cat", file];
        reader.running = true;
    }
    // the portal gave the request up (Close): drop it, whether on screen or waiting
    function cancel(outFile) {
        if (outFile === out && active)
            end();
        else if (outFile === out)
            _dead = outFile;
        else
            queue = queue.filter(q => q.out !== outFile);
    }
    // the card's answer
    function answer(res) {
        if (!active)
            return;
        Quickshell.execDetached(["sh", "-c", "printf %s \"$1\" > \"$2.tmp\" && mv \"$2.tmp\" \"$2\"", "sh", JSON.stringify(res), out]);
        end();
    }
    // the card goes: its tabs with it; the next request (if any) starts once the card has folded away
    function end() {
        _drop();
        req = null;
        old = set;
        set = null;
        out = "";
        if (old)
            Tabs.unregister(old);
        gone.restart();
        next.restart();
    }
    function _drop() {
        const s = old;
        old = null;
        if (s) {
            s.destroyTabs();
            s.destroy();
        }
    }
    property Timer gone: Timer {
        interval: 450
        onTriggered: pk._drop()
    }
    signal idle()

    property Timer next: Timer {
        interval: 500
        onTriggered: {
            if (pk.queue.length) {
                const q = pk.queue[0];
                pk.queue = pk.queue.slice(1);
                pk.open(q.file, q.out);
            } else {
                pk.idle();
            }
        }
    }

    // a request that can't be read is answered "other" (2) at once
    property Process reader: Process {
        stdout: StdioCollector {
            onStreamFinished: {
                let r = null;
                try {
                    r = JSON.parse(text);
                } catch (e) {
                    r = null;
                }
                if (!r) {
                    Quickshell.execDetached(["sh", "-c", "printf '{\"response\":2}' > \"$1\"", "sh", pk.out]);
                    pk.out = "";
                    pk.next.restart();
                    return;
                }
                pk._begin(r);
            }
        }
    }

    function _begin(r) {
        const home = Places.home;
        const dir = p => p.slice(0, p.lastIndexOf("/")) || "/";
        const start = r.folder || (r.file ? dir(r.file) : "") || (r.mode === "open" ? home : home + "/Downloads");
        // a suggested folder that is gone falls back to home
        Fs.request({ op: "stat", path: start }, st => {
            if (pk.out === pk._dead) {
                pk._dead = "";
                pk.out = "";
                pk.next.restart();
                return;
            }
            _drop();
            set = _setMaker.createObject(pk);
            Tabs.register(set);
            set.add(st.exists && st.dir ? start : home);
            req = r;
        });
    }
}
