import QtQuick
import Quickshell
import qs
import qs.Components
import qs.Services

// The picture layout: justified rows that keep every picture's aspect ratio (the Google Photos / Finder
// "Gallery of thumbnails" look). A row takes pictures until they fill the width at the target height, then
// the row's height is set so they fit exactly; the last row keeps the target height. Sizes come from the
// helper (Media); a picture still unknown counts as 3:2 and the rows settle as sizes arrive. Folders and
// other files sit in as squares. Selection, rubber band, drag and menu work as in FileGrid.
Item {
    id: root

    required property var tab
    // true while this is the layout on show (only then are picture sizes asked for)
    property bool shown: false
    signal pointerUsed()
    signal tabRequested(string path)
    signal menuRequested(int index, point at)
    signal dragPrepared()
    signal dragRequested()
    property string dropKey: ""

    readonly property real gap: 6
    readonly property real pad: 12
    // [{ x, y, w, h, row }] per entry, and [{ y, h, from, to }] per row
    property var rects: []
    property var rows: []
    property real contentH: 0

    // how far the rows have scrolled, for the toolbar that hides on scroll
    readonly property real scrollY: list.contentY + list.topMargin
    property alias contentY: list.contentY
    function restore(y) {
        scroll.stop();
        list.contentY = Math.max(list.originY - list.topMargin, Math.min(y, list.originY + list.contentHeight + list.bottomMargin - list.height));
    }
    function nudge(dy) {
        const lo = list.originY - list.topMargin, hi = Math.max(lo, list.originY + list.contentHeight + list.bottomMargin - list.height);
        list.contentY = Math.max(lo, Math.min(hi, list.contentY + dy));
    }

    // ---- the layout
    function aspectOf(e) {
        if (e.kind === "image") {
            const a = Media.aspect(e);
            return a > 0 ? Math.max(0.35, Math.min(3.5, a)) : 1.5;
        }
        return 1;
    }
    readonly property bool live: shown

    // A new listing's rows come in a few a frame, fading and rising into place (the views on Tab's model get
    // the same through its feed): every row built at once took over 100 ms. The rows are indices in a
    // ScriptModel, so a relayout that keeps the count changes nothing and a longer one only appends.
    property int _rowsIn: 0
    property bool rowsFeeding: false
    ScriptModel {
        id: rowModel
        values: {
            const n = root.rowsFeeding ? Math.min(root.rows.length, root._rowsIn) : root.rows.length;
            const out = new Array(n);
            for (let i = 0; i < n; i++)
                out[i] = i;
            return out;
        }
    }
    FrameAnimation {
        running: root.rowsFeeding
        // a long frame: one row next, else two
        onTriggered: {
            root._rowsIn += frameTime > 0.014 ? 1 : 2;
            if (root._rowsIn >= root.rows.length)
                root.rowsFeeding = false;
        }
    }
    Connections {
        target: root.tab
        function onListed(travel) {
            if (!root.live || root.rows.length <= 1)
                return;
            root._rowsIn = 1;
            root.rowsFeeding = true;
        }
    }
    onLiveChanged: relayout()
    function relayout() {
        // hidden: no rows, so no tiles get built on every folder change
        if (!live) {
            if (rows.length) {
                rects = [];
                rows = [];
                contentH = 0;
            }
            return;
        }
        const es = tab.entries, W = Math.max(120, list.width - 2 * pad);
        const target = Math.max(150, Math.min(250, W / 4));
        const rs = new Array(es.length), rw = [];
        let from = 0, sum = 0, y = 0;
        const close = (to, last) => {
            const n = to - from + 1;
            let h = (W - gap * (n - 1)) / sum;
            if (last && h > target * 1.3)
                h = target;
            let x = 0;
            for (let k = from; k <= to; k++) {
                const w = aspectOf(es[k]) * h;
                rs[k] = { x: x, y: y, w: w, h: h, row: rw.length };
                x += w + gap;
            }
            rw.push({ y: y, h: h, from: from, to: to });
            y += h + gap;
            from = to + 1;
            sum = 0;
        };
        for (let i = 0; i < es.length; i++) {
            sum += aspectOf(es[i]);
            const n = i - from + 1;
            if (sum * target + gap * (n - 1) >= W)
                close(i, false);
        }
        if (from < es.length)
            close(es.length - 1, true);
        rects = rs;
        rows = rw;
        contentH = rw.length ? y - gap : 0;
    }
    onWidthChanged: _soon.restart()
    Connections {
        target: root.tab
        // at the end of the change: a new folder's listing lands before its layout is picked, and leaving the
        // pictures for another layout used to build rows of the new folder's files here, never shown
        function onEntriesChanged() {
            Qt.callLater(root._entriesChanged);
        }
    }
    Connections {
        target: Media
        function onRevChanged() { _soon.restart(); }
    }
    Timer {
        id: _soon
        interval: 40
        onTriggered: root.relayout()
    }
    onShownChanged: if (shown) _ask()
    function _entriesChanged() {
        relayout();
        _ask();
    }
    function _ask() {
        if (shown)
            Media.wantDims(tab.entries);
    }
    Component.onCompleted: {
        relayout();
        _ask();
    }

    // ---- positions
    // the entry under (x, y) in the rows' content coordinates, -1 in the gaps
    function indexAtContent(cx, cy) {
        for (let r = 0; r < rows.length; r++) {
            const row = rows[r];
            if (cy < row.y)
                break;
            if (cy > row.y + row.h)
                continue;
            for (let k = row.from; k <= row.to; k++) {
                const q = rects[k];
                if (cx >= pad + q.x && cx <= pad + q.x + q.w)
                    return k;
            }
        }
        return -1;
    }
    // the drop target under (x, y) in this view: a folder tile, else the open folder itself
    function dropAt(x, y) {
        const p = mapToItem(list.contentItem, x, y);
        const i = indexAtContent(p.x, p.y);
        const e = i >= 0 ? tab.entryAt(i) : null;
        if (e && e.dir)
            return { key: "item:" + e.path, path: e.path, label: e.name, spring: true };
        if (tab.scattered)
            return null;
        return { key: "here", path: tab.path, label: tab.name, here: true };
    }
    function itemPoint(i) {
        const q = i >= 0 ? rects[i] : null;
        if (!q)
            return mapToItem(null, width / 2, height / 3);
        return list.contentItem.mapToItem(null, pad + q.x + q.w / 2, q.y + q.h * 0.6);
    }
    // keys: the picture one row up or down, nearest across; a page's worth
    function vertical(i, dir) {
        const q = rects[i];
        if (!q)
            return i + dir;
        const r = q.row + dir;
        if (r < 0 || r >= rows.length)
            return i;
        const row = rows[r], cx = q.x + q.w / 2;
        let best = row.from, bd = 1e9;
        for (let k = row.from; k <= row.to; k++) {
            const d = Math.abs(rects[k].x + rects[k].w / 2 - cx);
            if (d < bd) {
                bd = d;
                best = k;
            }
        }
        return best;
    }
    function pageItems() {
        const n = tab.entries.length;
        return Math.max(1, Math.round(n * list.height / Math.max(1, contentH)));
    }
    // a pointer pick never scrolls (see FileGrid)
    property bool pointerPick: false
    function quietly(f) {
        pointerPick = true;
        f();
        pointerPick = false;
    }
    function reveal(i) {
        const q = i >= 0 ? rects[i] : null;
        if (!q)
            return;
        let to = list.contentY;
        if (q.y - 8 < list.contentY)
            to = q.y - 8;
        else if (q.y + q.h + 8 > list.contentY + list.height)
            to = q.y + q.h + 8 - list.height + 72; // clear of the floating toolbar
        to = Math.max(list.originY - list.topMargin, Math.min(to, list.originY + list.contentHeight + list.bottomMargin - list.height));
        if (Math.abs(to - list.contentY) < 0.5)
            return;
        scroll.stop();
        scroll.from = list.contentY;
        scroll.to = to;
        scroll.start();
    }
    NumberAnimation {
        id: scroll
        target: list
        property: "contentY"
        duration: Motion.medium2
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.emphasizedDecelerate
    }

    ListView {
        id: list
        anchors.fill: parent
        model: rowModel
        spacing: root.gap
        topMargin: 4
        bottomMargin: 96
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 600
        reuseItems: false
        currentIndex: -1
        keyNavigationEnabled: false

        Connections {
            target: root.tab
            function onCurrentIndexChanged() {
                if (!root.pointerPick)
                    revealSoon.restart();
            }
        }
        // next tick, once (a Timer dies with the view; a queued closure could fire after it went)
        Timer {
            id: revealSoon
            interval: 0
            onTriggered: root.reveal(root.tab.currentIndex)
        }

        // ---- the rubber band, under the tiles in content coordinates
        MouseArea {
            id: band
            parent: list.contentItem
            z: -2
            x: 0
            y: -list.topMargin
            width: list.width
            height: Math.max(list.contentHeight + list.topMargin + list.bottomMargin, list.height)
            preventStealing: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            property point from: Qt.point(0, 0)
            property point to: Qt.point(0, 0)
            property bool dragging: false
            property var base: ({})
            readonly property rect area: Qt.rect(Math.min(from.x, to.x), Math.min(from.y, to.y), Math.abs(to.x - from.x), Math.abs(to.y - from.y))
            onPressed: m => {
                root.pointerUsed();
                if (m.button === Qt.RightButton) {
                    root.menuRequested(-1, mapToItem(null, m.x, m.y));
                    return;
                }
                from = Qt.point(m.x + x, m.y + y);
                to = from;
                dragging = false;
                base = m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier) ? root.tab.selection : ({});
            }
            onPositionChanged: m => {
                to = Qt.point(m.x + x, m.y + y);
                if (!dragging && Math.hypot(to.x - from.x, to.y - from.y) > 6)
                    dragging = true;
                if (dragging) {
                    root.bandSelect();
                    const vy = m.y + y - list.contentY;
                    edge.speed = vy < 40 ? -(40 - vy) : vy > list.height - 40 ? vy - (list.height - 40) : 0;
                }
            }
            onReleased: m => {
                if (m.button === Qt.RightButton)
                    return;
                edge.speed = 0;
                if (!dragging && !(Object.keys(base).length))
                    root.tab.clearSelection();
                dragging = false;
            }
            onCanceled: {
                edge.speed = 0;
                dragging = false;
            }
        }
        Timer {
            id: edge
            property real speed: 0
            interval: 16
            repeat: true
            running: speed !== 0
            onTriggered: {
                const lo = list.originY - list.topMargin, hi = Math.max(lo, list.originY + list.contentHeight + list.bottomMargin - list.height);
                const y = Math.max(lo, Math.min(hi, list.contentY + speed * 0.5));
                const d = y - list.contentY;
                if (Math.abs(d) < 0.01)
                    return;
                list.contentY = y;
                band.to = Qt.point(band.to.x, band.to.y + d);
                root.bandSelect();
            }
        }
        Rectangle {
            parent: list.contentItem
            z: 10
            x: band.area.x
            y: band.area.y
            width: band.area.width
            height: band.area.height
            radius: Motion.shapeMedium
            color: Qt.alpha(Colors.primary, 0.22)
            opacity: band.dragging ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
        }

        delegate: Item {
            id: rowItem
            required property int index
            readonly property var row: root.rows[index] || { y: 0, h: 0, from: 0, to: -1 }
            width: list.width
            height: row.h
            property real _in: 1
            opacity: _in
            transform: Translate { y: (1 - rowItem._in) * 16 }
            NumberAnimation {
                id: arrive
                target: rowItem
                property: "_in"
                from: 0
                to: 1
                duration: Motion.medium2
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Motion.emphasizedDecelerate
            }
            Component.onCompleted: if (root.rowsFeeding) arrive.restart()
            Repeater {
                model: Math.max(0, rowItem.row.to - rowItem.row.from + 1)
                delegate: PicTile {
                    id: pt
                    readonly property int at: rowItem.row.from + index
                    readonly property var q: root.rects[at]
                    visible: !!q && !!entry
                    x: q ? root.pad + q.x : 0
                    width: q ? q.w : 0
                    height: q ? q.h : 0
                    entry: root.tab.entryAt(at) || ({ name: "", path: "", kind: "file", mtime: 0, size: 0, dir: false, link: false, hidden: false })
                    selected: !!root.tab.entryAt(at) && root.tab.selection[entry.path] === true
                    focused: !!root.tab.entryAt(at) && root.tab.current === entry.path
                    multi: root.tab.selCount > 1
                    cut: Ops.cutPaths[entry.path] === true
                    renaming: root.shown && root.tab.renaming === entry.path && entry.path !== ""
                    renameError: root.tab.renameError
                    dropping: root.dropKey === "item:" + entry.path
                    words: root.tab.words
                    onPressed: mods => {
                        root.pointerUsed();
                        root.quietly(() => root.tab.pick(at, mods, false));
                        root.dragPrepared();
                    }
                    onDragRequested: root.dragRequested()
                    onClicked: mods => root.quietly(() => root.tab.pick(at, mods, true))
                    onMiddlePressed: if (entry.dir) root.tabRequested(entry.path)
                    onMenuPressed: pos => {
                        root.pointerUsed();
                        root.quietly(() => root.menuRequested(at, pos));
                    }
                    onActivated: root.tab.open(at)
                    onRenamed: t => root.tab.finishRename(t)
                    onRenameCancelled: root.tab.renaming = ""
                }
            }
        }
    }

    ScrollBar {
        view: list
        bottomInset: 16
    }

    // select every tile the band touches (on top of what was there when it started, with Ctrl/Shift)
    function bandSelect() {
        const r = band.area, out = [];
        if (r.width <= 0 && r.height <= 0)
            return;
        let last = -1;
        for (const row of rows) {
            if (row.y > r.y + r.height)
                break;
            if (row.y + row.h < r.y)
                continue;
            for (let k = row.from; k <= row.to; k++) {
                const q = rects[k], x0 = pad + q.x;
                if (x0 < r.x + r.width && x0 + q.w > r.x && q.y < r.y + r.height && q.y + q.h > r.y) {
                    out.push(tab.entries[k].path);
                    last = k;
                }
            }
        }
        tab.setSelection(out, band.base);
        if (last >= 0 && tab.currentIndex !== last) {
            tab.currentIndex = last;
            tab.current = tab.entryAt(last).path;
        }
    }
}
