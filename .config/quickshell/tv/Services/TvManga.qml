pragma Singleton
import QtQuick
import Quickshell
import qs
import "../Components/MangaLayout.js" as ML

// The manga rows: TV's own qs-manga (one library request when TV is shown, at most once a minute; the helper stops
// a minute later). Only reads: no OCR, no progress writes; the main shell's reader stays the one that reads
// (TvState.read hands a volume over to it).
// Continue reading = every volume started and not finished, newest first; Library = one card per series, showing
// the volume to read next; shelves = one row per series holding all its volumes (the Manga tab's library), the
// series read last first. A started volume's 16:9 card shows the spread you're on behind its cover
// (`spread`: page thumbs left to right, with their aspects, paired the way the reader's spread mode pairs them);
// until those thumbs exist the fill is the blurred cover.
Singleton {
    id: mg

    property var continueItems: []
    property var library: []
    // [{ key, series, title, jp, shape: "shelf", items: [volume items], at: the volume to read next }]
    property var shelves: []
    property bool loaded: false
    property real _at: 0

    LineWorker {
        id: worker
        command: ["sh", "-c", "exec \"$HOME/.local/bin/qs-manga\""]
        waitReady: true
    }

    // force: right after a read in the main shell's reader (the progress moved)
    function refresh(force) {
        if (!force && loaded && Date.now() - _at < 60000)
            return;
        _at = Date.now();
        worker.request({ op: "library" }, r => {
            if (r && r.series)
                mg._build(r.series);
            mg.loaded = true;
            mg._spreads();
        });
    }

    // ---- the open spread of each started volume ----
    readonly property int _thumbW: 240

    // "Mark read": the volume finished (the same progress write the reader and the library make), then reload
    function markRead(vol, done) {
        worker.request({ op: "progress", vol: vol, page: 1000000, finished: true }, r => {
            done(!!(r && r.ok));
            mg.refresh(true);
        });
    }

    function _spreads() {
        const vols = {};
        for (const it of continueItems.concat(library))
            if (it.progress > 0 && !it.spread)
                vols[it.volume] = it.page;
        const ids = Object.keys(vols);
        if (ids.length === 0)
            return;
        // the reader's global direction (a series can override it)
        worker.request({ op: "prefs_get", vol: 0 }, g => {
            const gp = (g && g.prefs) || {};
            for (const id of ids)
                mg._spread(Number(id), vols[id], gp, mg._thumbW, s => mg._setSpread(Number(id), s));
        });
    }

    // the Manga tab's hero: the same spread at screen size (<vol>:<page> → spread), asked for the volume it shows
    readonly property int _bigW: 720
    property var big: ({})
    property var _bigAsked: ({})
    function bigSpread(it) {
        if (!it || it.kind !== "manga" || !(it.progress > 0))
            return null;
        const k = it.volume + ":" + it.page;
        if (big[k])
            return big[k];
        if (!_bigAsked[k]) {
            _bigAsked[k] = true;
            // asked from bindings: the request (which touches the worker's properties) runs after them
            Qt.callLater(() => worker.request({ op: "prefs_get", vol: 0 }, g => {
                mg._spread(it.volume, it.page, (g && g.prefs) || {}, mg._bigW, s => {
                    mg.big = Object.assign({}, mg.big, { [k]: s });
                });
            }));
        }
        return null;
    }

    function _spread(vol, page, gp, w, put) {
        worker.request({ op: "volume", vol: vol }, r => {
            if (!r || !r.pages || r.pages.length === 0)
                return;
            const pages = r.pages;
            // always paired as an open book, whatever mode the reader is in (scroll shows one page at a time)
            const views = ML.views(pages, "spread", r.prefs && r.prefs.offset ? r.prefs.offset : 0);
            const view = views[ML.viewOf(views, Math.min(page, pages.length - 1))] || [0];
            const rtl = r.seriesPrefs && r.seriesPrefs.rtl !== undefined ? r.seriesPrefs.rtl : (gp.rtl ?? true);
            const shown = rtl ? view.slice().reverse() : view;
            const paths = [];
            let left = shown.length;
            for (let k = 0; k < shown.length; k++) {
                const at = k;
                worker.request({ op: "thumb", vol: vol, i: shown[k], w: w }, t => {
                    paths[at] = t && t.path ? "file://" + t.path : "";
                    if (--left === 0 && paths.every(x => x))
                        put({ pages: paths, aspects: shown.map(i => ML.ratio(pages[i])), page: page, total: pages.length });
                });
            }
        });
    }

    function _setSpread(vol, spread) {
        const put = list => list.map(it => it.volume === vol ? Object.assign({}, it, { spread: spread }) : it);
        continueItems = put(continueItems);
        library = put(library);
    }

    function _isJp(s) { return /[぀-ヿ一-鿿]/.test(s); }
    function _frac(v) { return v.pages > 0 ? Math.min(1, v.page / v.pages) : 0; }

    // book: a volume on its series' shelf (the caption names the volume, not the series)
    function _item(s, v, cont, book) {
        const vols = s.volumes || [];
        const title = s.title || s.key;
        const started = v.started && !v.finished;
        return {
            key: "manga:" + s.id + ":" + v.id, kind: "manga", title: title, jp: _isJp(title),
            meta: [v.title, started ? "page " + (v.page + 1) + " of " + v.pages : v.pages + " pages", vols.length + " volumes"],
            caption: book ? v.title : title,
            detail: book ? (started ? Math.round(_frac(v) * 100) + "% read" : v.finished ? "Read" : v.pages + " pages")
                : v.title + (started ? " · " + Math.round(_frac(v) * 100) + "%" : ""),
            thumb: v.cover ? "file://" + v.cover : "", thumbNarrow: true, poster: v.cover ? "file://" + v.cover : "",
            glyph: "menu_book",
            backdrop: v.cover ? "file://" + v.cover : "", backdropWide: false,
            progress: started ? Math.max(0.02, _frac(v)) : -1, duration: "",
            primary: started ? "Continue" : "Read", primaryIcon: "menu_book", secondary: "Volumes",
            alt: "Mark read", altIcon: "check",
            pills: ["Manga", vols.length + " volumes", vols.filter(x => x.finished).length + " read"],
            list: vols.map(x => ({
                n: x.number || "", title: x.title, len: x.pages + " p",
                done: !!x.finished, current: x.id === v.id, progress: x.started && !x.finished ? _frac(x) : 0,
                volume: x.id
            })),
            series: s.id, volume: v.id, page: v.page, last: v.updated || 0, cont: cont,
            volTitle: v.title, pages: v.pages, started: started, finished: !!v.finished,
            seriesDone: vols.every(x => x.finished)
        };
    }

    function _build(series) {
        const cont = [], lib = [], rows = [];
        for (const s of series) {
            const vols = (s.volumes || []).slice().sort((a, b) => (a.number || 0) - (b.number || 0));
            if (vols.length === 0)
                continue;
            const sv = Object.assign({}, s, { volumes: vols });
            // the volume to show: the newest one being read, else the first unread, else the last
            const reading = vols.filter(v => v.started && !v.finished).sort((a, b) => b.updated - a.updated);
            const v = reading[0] || vols.find(x => !x.finished) || vols[vols.length - 1];
            lib.push(_item(sv, v, false));
            for (const r of reading)
                cont.push(_item(sv, r, true));
            const title = s.title || s.key;
            rows.push({ key: "s" + s.id, series: s.id, title: title, jp: _isJp(title), shape: "shelf",
                items: vols.map(x => _item(sv, x, false, true)), at: vols.indexOf(v),
                last: Math.max(0, ...vols.map(x => x.updated || 0)) });
        }
        // keep the spreads already made for volumes still on the same page (no flash back to the cover)
        const had = {};
        for (const it of continueItems.concat(library))
            if (it.spread)
                had[it.volume] = it;
        const keep = it => had[it.volume] && had[it.volume].page === it.page ? Object.assign(it, { spread: had[it.volume].spread }) : it;
        cont.forEach(keep);
        lib.forEach(keep);
        continueItems = cont.sort((a, b) => b.last - a.last).slice(0, 20);
        shelves = rows.sort((a, b) => b.last - a.last || a.title.localeCompare(b.title));
        library = lib.sort((a, b) => b.last - a.last || a.title.localeCompare(b.title));
    }
}
