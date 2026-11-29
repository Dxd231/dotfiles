import QtQuick
import qs
import qs.Components
import qs.Services

// The icon view: big-preview tiles in even columns that fill the width. The selection fill glides under
// the tiles in the scrolled content, to the focused cell. Dragging on the empty space between tiles draws a
// rubber band that selects what it touches (Ctrl/Shift add to the selection), scrolling at the edges; a
// click there clears the selection. Room at the bottom for the floating toolbar.
GridView {
    id: grid

    required property var tab
    signal pointerUsed()
    // a folder middle-clicked: open it in a new tab
    signal tabRequested(string path)
    // a right press on item `index` (-1: the empty space), at this point in scene coordinates
    signal menuRequested(int index, point at)
    // drag and drop: a left press on an item (the selection is what it would carry), the press moved far
    // enough to drag, and the drop target the window found (its key: "item:<path>" lights that folder)
    signal dragPrepared()
    signal dragRequested()
    property string dropKey: ""
    // a manga volume's "Read" (a folder or archive in the manga layout)
    signal readRequested(string path)

    // the layout: the icon grid, or one of the media layouts on the same tiles — video frames with a length
    // pill, album art, manga covers with a Read button
    readonly property string layout: ({ videos: "videos", music: "music", manga: "manga" })[tab.view] || "files"
    // whether this is the view on show (the grid family: icons and the media tiles)
    readonly property bool shown: ["grid", "videos", "music", "manga"].indexOf(tab.view) >= 0
    readonly property real tileRatio: layout === "videos" ? 9 / 16 : layout === "manga" ? 1.42 : 1
    readonly property bool covers: layout === "music" || layout === "manga"
    readonly property real minCell: layout === "videos" ? 248 : layout === "manga" ? 168 : 168

    readonly property int columns: Math.max(1, Math.floor((width - leftMargin - rightMargin) / minCell))
    cellWidth: Math.floor((width - leftMargin - rightMargin) / columns)
    // the preview (cell - 8 margin - 16 padding, times its ratio) + name (2 lines) + detail line
    cellHeight: Math.round((cellWidth - 24) * tileRatio) + 8 + 16 + 76
    // video and music tiles show a length: ask the helper for the ones in view of this folder
    function _ask() {
        if (shown && (layout === "videos" || layout === "music"))
            Media.wantDurations(tab.entries);
    }
    onLayoutChanged: _ask()
    onShownChanged: _ask()
    // only while on show does the view hold the listing: a hidden view would build its delegates again on
    // every folder change (and one fading out would build the new folder's, never to show them)
    readonly property bool live: shown
    onLiveChanged: _bind()
    Component.onCompleted: {
        _ask();
        _bind();
    }
    Connections {
        target: grid.tab
        function onEntriesChanged() { grid._ask(); }
    }
    // keys: the item one row up or down, a page's worth of items
    function vertical(i, dir) {
        return i + dir * columns;
    }
    function pageItems() {
        return columns * Math.max(1, Math.floor(height / cellHeight));
    }
    // how far the content has scrolled, for the toolbar that hides on scroll
    readonly property real scrollY: contentY + topMargin
    // A tab switch swaps the model. Items pooled by reuseItems while it swaps keep the old model's data, so
    // pooling is off for the swap.
    onTabChanged: _bind()
    function _bind() {
        const m = tab && live ? tab.model : null;
        if (model === m)
            return;
        reuseItems = false;
        model = m;
        _syncIndex();
        // coming on show: open on the focused item
        _revealBound = !!(m && shown);
        afterBind.restart();
    }
    property bool _revealBound: false
    // next tick (a Timer dies with the view: a queued closure fired after a tab closed and threw)
    Timer {
        id: afterBind
        interval: 0
        onTriggered: {
            grid.reuseItems = true;
            if (grid._revealBound)
                grid.reveal(grid.tab.currentIndex);
        }
    }
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    cacheBuffer: 280
    reuseItems: true
    // The view follows the tab's focused item; one a feeding listing hasn't reached yet waits for it. Set by
    // hand, not bound to `count`: the count moved while the view took the index, the binding looped and the
    // view kept the index worked out before (the focus ring lost on a folder opening). Again until it holds.
    property bool _syncing: false
    property bool _resync: false
    function _syncIndex() {
        if (_syncing) {
            _resync = true;
            return;
        }
        _syncing = true;
        for (let k = 0; k < 3; k++) {
            _resync = false;
            const i = tab && tab.currentIndex < count ? tab.currentIndex : -1;
            if (currentIndex !== i)
                currentIndex = i;
            if (!_resync)
                break;
        }
        _syncing = false;
    }
    onCountChanged: _syncIndex()
    Connections {
        target: grid.tab
        function onCurrentIndexChanged() { grid._syncIndex(); }
    }
    highlightFollowsCurrentItem: false
    keyNavigationEnabled: false
    topMargin: 8
    bottomMargin: 96
    leftMargin: 12
    rightMargin: 12


    function cellRect(i) {
        return Qt.rect((i % columns) * cellWidth + 4, Math.floor(i / columns) * cellHeight + 4, cellWidth - 8, cellHeight - 8);
    }
    // where the menu key opens the menu for item i (scene coordinates): its preview's lower middle, or
    // the middle of the view when nothing is focused
    function itemPoint(i) {
        if (i < 0)
            return mapToItem(null, width / 2, height / 3);
        const r = cellRect(i);
        return contentItem.mapToItem(null, r.x + r.width / 2, r.y + r.width * 0.6);
    }
    // scroll so item i shows, with a short eased glide (`now`: at once)
    function reveal(i, now) {
        if (i < 0)
            return;
        const r = cellRect(i);
        let to = contentY;
        if (r.y - 8 < contentY)
            to = r.y - 8;
        else if (r.y + r.height + 8 > contentY + height)
            to = r.y + r.height + 8 - height + 72; // clear of the floating toolbar
        to = Math.max(originY - topMargin, Math.min(to, originY + contentHeight + bottomMargin - height));
        if (Math.abs(to - contentY) < 0.5)
            return;
        scroll.stop();
        if (now) {
            contentY = to;
            return;
        }
        scroll.from = contentY;
        scroll.to = to;
        scroll.start();
    }
    NumberAnimation {
        id: scroll
        target: grid
        property: "contentY"
        duration: Motion.medium2
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.emphasizedDecelerate
    }
    // a pointer pick never scrolls: the item is under the pointer already (a right-click on a tile half under
    // the toolbar scrolled the grid and the menu opened away from it)
    property bool pointerPick: false
    function quietly(f) {
        pointerPick = true;
        f();
        pointerPick = false;
    }
    // (not while a listing feeds in: the window lands on its item once it is all there)
    onCurrentIndexChanged: if (!pointerPick && !tab.feeding) revealSoon.restart()
    // the preview pane opening (or the window resizing) reflows the columns: keep the selection in view
    onColumnsChanged: revealSoon.restart()
    // next tick, once: a Timer dies with the view (a queued closure fired after a tab closed and threw) and a
    // burst of key repeats reveals once
    Timer {
        id: revealSoon
        interval: 0
        onTriggered: grid.reveal(grid.currentIndex)
    }

    // back on a tab: its scroll, and the fill lands on its selection without gliding over from the last tab's
    // the drop target under (x, y) in this view: a folder tile, else the open folder itself
    function dropAt(x, y) {
        const i = indexAt(x + contentX, y + contentY);
        const e = i >= 0 ? tab.entryAt(i) : null;
        if (e && e.dir)
            return { key: "item:" + e.path, path: e.path, label: e.name, spring: true };
        return { key: "here", path: tab.path, label: tab.name, here: true };
    }
    // scroll by dy (a drag resting near the top or bottom edge)
    function nudge(dy) {
        const lo = originY - topMargin, hi = Math.max(lo, originY + contentHeight + bottomMargin - height);
        contentY = Math.max(lo, Math.min(hi, contentY + dy));
    }

    function restore(y) {
        scroll.stop();
        contentY = Math.max(originY - topMargin, Math.min(y, originY + contentHeight + bottomMargin - height));
        fill.settle();
    }

    // ---- the rubber band, under the tiles in content coordinates (cells start at 0, margins are negative)
    MouseArea {
        id: band
        parent: grid.contentItem
        z: -2
        x: -grid.leftMargin
        y: -grid.topMargin
        width: grid.width
        height: Math.max(grid.contentHeight + grid.topMargin + grid.bottomMargin, grid.height)
        preventStealing: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property point from: Qt.point(0, 0)
        property point to: Qt.point(0, 0)
        property bool dragging: false
        property var base: ({})
        // the band in content coordinates
        readonly property rect area: Qt.rect(Math.min(from.x, to.x), Math.min(from.y, to.y), Math.abs(to.x - from.x), Math.abs(to.y - from.y))
        onPressed: m => {
            grid.pointerUsed();
            if (m.button === Qt.RightButton) {
                grid.menuRequested(-1, mapToItem(null, m.x, m.y));
                return;
            }
            from = Qt.point(m.x + x, m.y + y);
            to = from;
            dragging = false;
            base = m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier) ? grid.tab.selection : ({});
        }
        onPositionChanged: m => {
            to = Qt.point(m.x + x, m.y + y);
            if (!dragging && Math.hypot(to.x - from.x, to.y - from.y) > 6)
                dragging = true;
            if (dragging) {
                grid.bandSelect();
                // near the top or bottom edge of the view: scroll on, a little faster the closer it gets
                const vy = m.y + y - grid.contentY;
                edge.speed = vy < 40 ? -(40 - vy) : vy > grid.height - 40 ? vy - (grid.height - 40) : 0;
            }
        }
        onReleased: m => {
            if (m.button === Qt.RightButton)
                return;
            edge.speed = 0;
            if (!dragging && !(Object.keys(base).length))
                grid.tab.clearSelection();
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
            const lo = grid.originY - grid.topMargin, hi = Math.max(lo, grid.originY + grid.contentHeight + grid.bottomMargin - grid.height);
            const y = Math.max(lo, Math.min(hi, grid.contentY + speed * 0.5));
            const d = y - grid.contentY;
            if (Math.abs(d) < 0.01)
                return;
            grid.contentY = y;
            band.to = Qt.point(band.to.x, band.to.y + d);
            grid.bandSelect();
        }
    }
    // select every tile the band touches (on top of what was there when it started, with Ctrl/Shift)
    function bandSelect() {
        const r = band.area, out = [];
        if (r.width <= 0 && r.height <= 0)
            return;
        const r0 = Math.max(0, Math.floor(r.y / cellHeight)), r1 = Math.floor((r.y + r.height) / cellHeight);
        const c0 = Math.max(0, Math.floor(r.x / cellWidth)), c1 = Math.min(columns - 1, Math.floor((r.x + r.width) / cellWidth));
        let last = -1;
        for (let row = r0; row <= r1; row++)
            for (let c = c0; c <= c1; c++) {
                const i = row * columns + c;
                const e = tab.entryAt(i);
                if (!e)
                    continue;
                const cr = cellRect(i);
                if (cr.x < r.x + r.width && cr.x + cr.width > r.x && cr.y < r.y + r.height && cr.y + cr.height > r.y) {
                    out.push(e.path);
                    last = i;
                }
            }
        tab.setSelection(out, band.base);
        // focus follows the band's newest tile, without scrolling the band away
        if (last >= 0 && tab.currentIndex !== last) {
            tab.currentIndex = last;
            tab.current = tab.entryAt(last).path;
        }
    }
    Rectangle {
        parent: grid.contentItem
        z: 10
        x: band.area.x
        y: band.area.y
        width: band.area.width
        height: band.area.height
        radius: Motion.shapeSmall
        color: Qt.alpha(Colors.primary, 0.16)
        opacity: band.dragging ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }
    }

    SelectionFill {
        id: fill
        parent: grid.contentItem
        z: -1
        fadeMode: true
        targetKey: grid.tab.current
        shown: grid.tab.currentIndex >= 0 && grid.tab.selection[grid.tab.current] === true
        target: grid.tab.currentIndex >= 0 ? grid.cellRect(grid.tab.currentIndex) : Qt.rect(0, 0, 0, 0)
        radius: Motion.shapeExtraLargeIncreased
    }

    delegate: FileTile {
        required property var modelData
        entry: modelData
        entering: grid.tab.feeding
        width: grid.cellWidth
        height: grid.cellHeight
        selected: grid.tab.selection[modelData.path] === true
        focused: grid.tab.current === modelData.path
        multi: grid.tab.selCount > 1
        cut: Ops.cutPaths[modelData.path] === true
        // only the shown view edits: the hidden one's field would take the focus and cancel at once
        renaming: grid.shown && grid.tab.renaming === modelData.path
        ratio: grid.tileRatio
        cover: grid.covers
        words: grid.tab.words
        // a video's or track's length, once the helper has it
        badge: (grid.layout === "videos" || grid.layout === "music") && Media.rev >= 0 ? Media.length(modelData) : ""
        action: grid.layout === "manga" && (modelData.dir || /\.(cbz|cbr|cb7|zip|rar|7z)$/i.test(modelData.name)) ? "Read" : ""
        onActionTriggered: grid.readRequested(modelData.path)
        renameError: grid.tab.renameError
        dropping: grid.dropKey === "item:" + modelData.path
        onPressed: mods => {
            grid.pointerUsed();
            grid.quietly(() => grid.tab.pick(index, mods, false));
            grid.dragPrepared();
        }
        onDragRequested: grid.dragRequested()
        onClicked: mods => grid.quietly(() => grid.tab.pick(index, mods, true))
        onMiddlePressed: if (modelData.dir) grid.tabRequested(modelData.path)
        onMenuPressed: at => {
            grid.pointerUsed();
            grid.quietly(() => grid.menuRequested(index, at));
        }
        onActivated: grid.tab.open(index)
        onRenamed: t => grid.tab.finishRename(t)
        onRenameCancelled: grid.tab.renaming = ""
    }

    ScrollBar {
        view: grid
        bottomInset: 16
    }
}
