pragma Singleton
import QtQuick
import Quickshell
import qs.Services

// What the media layouts need to know about files, asked of the helper in batches and remembered while the
// window runs: a picture's size (the justified picture grid keeps aspect ratios) and a video's or track's
// length (the duration pill). `rev` counts arrivals, coalesced, so a layout binds to it and redoes itself once.
Singleton {
    id: media

    // path -> [width, height, mtime]
    property var dims: ({})
    // path -> [seconds, mtime]
    property var dur: ({})
    // path -> [first lines, mtime] (text tiles' pages; "" when the file doesn't read as text)
    property var heads: ({})
    property var _headQueue: ({})
    property int rev: 0
    property int _gen: 0
    property var _durQueue: []
    property bool _durBusy: false

    // pictures among `entries` whose size isn't known yet
    function wantDims(entries) {
        const need = entries.filter(e => e.kind === "image" && (!dims[e.path] || dims[e.path][2] !== e.mtime));
        for (let i = 0; i < need.length; i += 300) {
            const chunk = need.slice(i, i + 300);
            const mt = {};
            chunk.forEach(e => mt[e.path] = e.mtime);
            Fs.request({ op: "dims", paths: chunk.map(e => e.path) }, r => {
                const d = r.dims || {};
                Object.keys(d).forEach(p => dims[p] = [d[p][0], d[p][1], mt[p]]);
                // pictures the header reader can't size are marked, so they aren't asked for again
                chunk.forEach(e => {
                    if (!dims[e.path])
                        dims[e.path] = [0, 0, e.mtime];
                });
                _bump.restart();
            });
        }
    }
    // the aspect ratio (width / height) of a picture, 0 until known or when it can't be read
    function aspect(e) {
        const d = dims[e.path];
        return d && d[1] > 0 ? d[0] / d[1] : 0;
    }

    // lengths of the videos or tracks among `entries`; a few at a time, the newest folder first
    function wantDurations(entries) {
        const need = entries.filter(e => (e.kind === "video" || e.kind === "audio") && (!dur[e.path] || dur[e.path][1] !== e.mtime));
        if (!need.length)
            return;
        _durQueue = need.slice();
        _next();
    }
    function _next() {
        if (_durBusy || !_durQueue.length)
            return;
        const chunk = _durQueue.slice(0, 16);
        _durQueue = _durQueue.slice(16);
        _durBusy = true;
        Fs.request({ op: "durations", paths: chunk.map(e => e.path) }, r => {
            _durBusy = false;
            const d = r.durations || {};
            chunk.forEach(e => dur[e.path] = [d[e.path] !== undefined ? d[e.path] : -1, e.mtime]);
            _bump.restart();
            _next();
        });
    }
    // "3:07" / "1:02:09" for a path, "" until known
    function length(e) {
        const d = dur[e.path];
        if (!d || d[0] < 0)
            return "";
        const t = Math.round(d[0]), h = Math.floor(t / 3600), m = Math.floor(t % 3600 / 60), s = t % 60;
        const two = n => String(n).padStart(2, "0");
        return h > 0 ? h + ":" + two(m) + ":" + two(s) : m + ":" + two(s);
    }

    // a text tile's first lines, asked for in batches as tiles show up; "" until known (then `rev` bumps)
    function head(e) {
        const h = heads[e.path];
        if (h && h[1] === e.mtime)
            return h[0];
        _headQueue[e.path] = e.mtime;
        _headSoon.restart();
        return "";
    }
    Timer {
        id: _headSoon
        interval: 30
        onTriggered: {
            const q = media._headQueue;
            media._headQueue = ({});
            const paths = Object.keys(q);
            for (let i = 0; i < paths.length; i += 64) {
                const chunk = paths.slice(i, i + 64);
                // marked at once so a tile asking again meanwhile doesn't queue it twice
                chunk.forEach(p => media.heads[p] = ["", q[p]]);
                Fs.request({ op: "heads", paths: chunk }, r => {
                    const h = r.heads || {};
                    chunk.forEach(p => {
                        if (h[p] !== undefined)
                            media.heads[p] = [h[p], q[p]];
                    });
                    _bump.restart();
                });
            }
        }
    }

    Timer {
        id: _bump
        interval: 70
        onTriggered: media.rev++
    }
}
