import QtQuick
import qs.Services

// What the preview pane and the Quick Look sheet show for one path: the helper's `peek` facts (kind, size,
// dates, permissions, owner, picture size, a text head or a folder's first entries) and, for kinds a
// thumbnailer draws, a 512 px thumbnail. Read once the selection rests a beat, so arrowing through a folder
// doesn't ask for every file on the way; `ready` says the facts are for `path`.
QtObject {
    id: peek

    property string path: ""
    // the kind from the listing, until the helper's answer is in (an image shows at once)
    property string kind: "file"
    // nothing is read while nobody shows it
    property bool active: false

    property var facts: null
    property string thumb: ""
    property string _for: ""
    readonly property bool ready: _for !== "" && _for === path

    // pictures load the file itself; these need a thumbnailer
    readonly property var _thumbKinds: ["video", "pdf", "document", "audio", "font"]

    onPathChanged: if (active) _rest.restart()
    onActiveChanged: if (active && !ready) _rest.restart()

    property Timer _rest: Timer {
        interval: 60
        onTriggered: peek._read()
    }
    function _read() {
        const p = path;
        if (!p)
            return;
        Fs.request({ op: "peek", path: p, hidden: Places.prefs.hidden }, r => {
            if (p !== peek.path)
                return;
            const f = r.error ? { path: p, exists: false } : r;
            // a Windows program's thumbnail is its icon (exe-thumbnailer)
            if (!f.exists || (_thumbKinds.indexOf(f.kind) < 0 && !(f.kind === "program" && /\.exe$/i.test(p)))) {
                peek._land(p, f, "");
                return;
            }
            Fs.thumb(p, t => {
                if (p === peek.path)
                    peek._land(p, f, t);
            }, "x-large");
        });
    }
    function _land(p, f, t) {
        facts = f;
        thumb = t;
        _for = p;
    }
    // the file changed on disk (its folder's listing came back): read it again
    function refresh() {
        if (active && path)
            _rest.restart();
    }
}
