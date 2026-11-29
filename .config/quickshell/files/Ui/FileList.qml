import QtQuick
import qs
import qs.Components
import qs.Services
import "Format.js" as Format

// The list view: sortable column headers over expressive connected rows (rest 4/16, hover 12, selected 16
// all round, docs/m3e/components.md "Lists"). Ctrl/Shift+click select several; then each selected row's well turns
// into a check badge. A click below the rows clears the selection. A folder row has a chevron: it opens the
// folder in place, its contents indented under it, rows growing in and folding away on a spring (Right / Left
// do the same from the keyboard).
Item {
    id: root

    required property var tab
    // only while on show (or still fading out) do the rows hold the listing (see FileGrid)
    readonly property bool live: tab.view === "list"
    signal pointerUsed()
    signal sortBy(string key)
    // a folder middle-clicked: open it in a new tab
    signal tabRequested(string path)
    // a right press on item `index` (-1: the empty space), at this point in scene coordinates
    signal menuRequested(int index, point at)
    // drag and drop, as in FileGrid
    signal dragPrepared()
    signal dragRequested()
    property string dropKey: ""
    // keys: the row above or below, a page of rows
    function vertical(i, dir) {
        return i + dir;
    }
    function pageItems() {
        return Math.max(1, Math.floor(list.height / (rowH + gap)));
    }
    function dropAt(x, y) {
        const p = mapToItem(list, x, y);
        const i = p.y >= 0 ? list.indexAt(p.x + list.contentX, p.y + list.contentY) : -1;
        const e = i >= 0 ? tab.entryAt(i) : null;
        if (e && e.dir)
            return { key: "item:" + e.path, path: e.path, label: e.name, spring: true };
        // search results are from many folders: the open one is no place to drop
        if (tab.scattered)
            return null;
        return { key: "here", path: tab.path, label: tab.name, here: true };
    }
    function nudge(dy) {
        const lo = list.originY - list.topMargin, hi = Math.max(lo, list.originY + list.contentHeight + list.bottomMargin - list.height);
        list.contentY = Math.max(lo, Math.min(hi, list.contentY + dy));
    }
    // how far the rows have scrolled, for the toolbar that hides on scroll
    readonly property real scrollY: list.contentY + list.topMargin
    // the raw scroll, saved per tab
    property alias contentY: list.contentY
    function restore(y) {
        list.contentY = Math.max(list.originY - list.topMargin, Math.min(y, list.originY + list.contentHeight + list.bottomMargin - list.height));
    }

    // where the menu key opens the menu for row i (scene coordinates): under its name, or the middle of
    // the view when nothing is focused
    function itemPoint(i) {
        if (i < 0)
            return list.mapToItem(null, list.width / 2, list.height / 3);
        return list.contentItem.mapToItem(null, 48, i * (rowH + gap) + rowH);
    }

    // the columns give way when the pane is narrow (the preview pane open in a small window): Kind goes first,
    // then the date shortens and Size goes, so the name keeps room
    readonly property real kindW: width >= 720 ? 112 : 0
    readonly property real dateW: width >= 560 ? 168 : 128
    readonly property real sizeW: width >= 420 ? 96 : 0
    // search results carry their folder under the name
    readonly property real rowH: tab.scattered ? 56 : 40
    readonly property real gap: 2

    // headers: click to sort by the column, again to flip the order
    Row {
        id: head
        x: 12
        width: parent.width - 24
        height: 36
        // nothing to sort: the empty note stands alone
        opacity: root.tab.count > 0 || root.tab.loading || root.tab.filtering ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "default" } }
        Repeater {
            model: [
                { key: "name", label: "Name", w: head.width - root.sizeW - root.dateW - root.kindW, right: false },
                { key: "size", label: "Size", w: root.sizeW, right: true },
                { key: "mtime", label: root.tab.isRecents ? "Opened" : root.tab.isDevice ? "Received" : "Modified", w: root.dateW, right: false },
                { key: "kind", label: "Kind", w: root.kindW, right: false }
            ]
            delegate: Clickable {
                id: col
                required property var modelData
                visible: modelData.w > 0
                // Recents has its own order: newest opened first
                readonly property bool active: root.tab.ownOrder ? modelData.key === "mtime" : Places.prefs.sort === modelData.key
                width: modelData.w
                height: 32
                anchors.verticalCenter: parent.verticalCenter
                contentColor: active ? Colors.primary : Colors.on_surface_variant
                onClicked: if (!root.tab.ownOrder) root.sortBy(modelData.key)
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    x: col.modelData.right ? parent.width - width - 12 : 12
                    spacing: 4
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        preset: "eyebrow"
                        emphasized: col.active
                        active: col.active
                        text: col.modelData.label
                        color: col.contentColor
                    }
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: root.tab.ownOrder || Places.prefs.desc ? "arrow_downward" : "arrow_upward"
                        size: 16
                        color: col.contentColor
                        opacity: col.active ? 1 : 0
                        scale: opacity
                        Behavior on opacity { Fade {} }
                    }
                }
            }
        }
    }


    ListView {
        id: list
        anchors.top: head.bottom
        anchors.topMargin: 4
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        leftMargin: 12
        rightMargin: 12
        bottomMargin: 96
        topMargin: 6
        spacing: root.gap
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        cacheBuffer: 400
        reuseItems: true
        // follows the tab's focused item, set by hand: a binding on `count` looped (see FileGrid)
        property bool _syncing: false
        property bool _resync: false
        function syncIndex() {
            if (_syncing) {
                _resync = true;
                return;
            }
            _syncing = true;
            for (let k = 0; k < 3; k++) {
                _resync = false;
                const i = root.tab && root.tab.currentIndex < count ? root.tab.currentIndex : -1;
                if (currentIndex !== i)
                    currentIndex = i;
                if (!_resync)
                    break;
            }
            _syncing = false;
        }
        onCountChanged: syncIndex()
        Connections {
            target: root.tab
            function onCurrentIndexChanged() { list.syncIndex(); }
        }
        highlightFollowsCurrentItem: false
        keyNavigationEnabled: false

        // A tab switch swaps the model. Items pooled by reuseItems while it swaps keep the old model's data,
        // so pooling is off for the swap.
        Connections {
            target: root
            function onTabChanged() {
                list.bind();
            }
            function onLiveChanged() {
                list.bind();
            }
        }
        function bind() {
            const m = root.tab && root.live ? root.tab.model : null;
            if (model === m)
                return;
            reuseItems = false;
            model = m;
            syncIndex();
            pool.restart();
        }
        // pooling back on next tick (a Timer dies with the view; a queued closure could outlive it)
        Timer {
            id: pool
            interval: 0
            onTriggered: list.reuseItems = true
        }
        Component.onCompleted: bind()

        ScrollIntoView { view: list; margin: 8 }

        // empty space below the rows: a click there clears the selection
        MouseArea {
            parent: list.contentItem
            z: -2
            x: -list.leftMargin
            y: -list.topMargin
            width: list.width
            height: Math.max(list.contentHeight + list.topMargin + list.bottomMargin, list.height)
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onPressed: m => {
                root.pointerUsed();
                if (m.button === Qt.RightButton) {
                    root.menuRequested(-1, mapToItem(null, m.x, m.y));
                    return;
                }
                if (!(m.modifiers & (Qt.ControlModifier | Qt.ShiftModifier)))
                    root.tab.clearSelection();
            }
        }

        delegate: Item {
            id: row
            required property var modelData
            required property int index
            readonly property var entry: modelData
            readonly property bool selected: root.tab.selection[modelData.path] === true
            readonly property bool multi: root.tab.selCount > 1
            readonly property bool renaming: root.tab.view === "list" && root.tab.renaming === modelData.path
            readonly property bool first: index === 0
            readonly property bool last: index === root.tab.count - 1
            readonly property bool dropping: root.dropKey === "item:" + modelData.path
            readonly property real depth: modelData.depth || 0
            // the room the chevron takes, and the indent of a row inside open folders
            readonly property real indent: root.tab.treeOn ? 20 + depth * 20 : 0
            readonly property bool opened: root.tab.expanded[modelData.path] === true
            readonly property bool born: root.tab.born[modelData.path] === true
            readonly property bool folding: root.tab.foldRows[modelData.path] === true
            width: list.width - 24
            // a row that appears or goes grows or folds its height on a spring (a pooled row starts settled)
            height: root.rowH * Math.max(0, rv.value)
            clip: rv.value < 0.999
            // cut to the clipboard: dimmed until it is pasted somewhere
            opacity: Ops.cutPaths[modelData.path] === true ? 0.5 : 1
            Behavior on opacity { Fade {} }

            property bool _grown: !born
            SpringValue {
                id: rv
                target: row.folding ? 0 : (row._grown ? 1 : 0)
                stiffness: 600
                ratio: 1
                epsilon: 0.002
            }
            function settle() {
                _grown = !born;
                rv.instant = true;
                rv.instant = false;
                if (born)
                    Qt.callLater(() => { if (row) row._grown = true; });
                // a fresh listing feeding in (Tab.feeding): the row fades and rises into place
                if (root.tab.feeding)
                    arrive.restart();
            }
            property real _in: 1
            NumberAnimation {
                id: arrive
                target: row
                property: "_in"
                from: 0
                to: 1
                duration: Motion.medium2
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Motion.emphasizedDecelerate
            }
            Component.onCompleted: settle()
            ListView.onReused: settle()
            onModelDataChanged: if (root.tab.feeding) arrive.restart()

            Rectangle {
                id: body
                width: parent.width
                height: root.rowH
                opacity: Math.min(1, Math.max(0, rv.value) * 1.6) * row._in
                transform: Translate { y: (1 - row._in) * 12 }
                // pressed > selected > hovered > rest, the shape on the fast spatial spring
                readonly property real inner: hit.pressed ? Motion.shapeSmall : row.selected ? Motion.shapeLarge : hit.containsMouse ? Motion.shapeMedium : Motion.shapeExtraSmall
                property real rTop: row.first || row.selected || row.dropping ? Motion.shapeLarge : inner
                property real rBottom: row.last || row.selected || row.dropping ? Motion.shapeLarge : inner
                Behavior on rTop { Spring { speed: "fast" } }
                Behavior on rBottom { Spring { speed: "fast" } }
                topLeftRadius: rTop
                topRightRadius: rTop
                bottomLeftRadius: rBottom
                bottomRightRadius: rBottom
                color: row.dropping ? Colors.primary_container : row.selected ? Colors.secondary_container : hit.containsMouse ? Colors.surface_container_high : Colors.surface_container
                Behavior on color { ColorFade { speed: "default" } }
                // a drag over this folder swells it a little
                SpringValue {
                    id: swell
                    target: row.dropping ? 1.02 : 1
                    stiffness: 800
                    ratio: 0.6
                    epsilon: 0.001
                }
                scale: swell.value

                StateLayer {
                    hovered: hit.containsMouse
                    pressed: hit.pressed
                    tint: row.selected ? Colors.on_secondary_container : Colors.on_surface
                }

                readonly property color ink: row.dropping ? Colors.on_primary_container : row.selected ? Colors.on_secondary_container : Colors.on_surface
                readonly property color dim: row.dropping ? Colors.on_primary_container : row.selected ? Colors.on_secondary_container : Colors.on_surface_variant

                Item {
                    id: nameCell
                    x: 0
                    width: parent.width - root.sizeW - root.dateW - root.kindW
                    height: parent.height
                    opacity: row.entry.hidden ? 0.6 : 1
                    // the disclosure chevron of a folder row
                    Item {
                        id: chev
                        visible: root.tab.treeOn && row.entry.dir
                        x: 2 + row.depth * 20
                        width: 24
                        height: parent.height
                        Icon {
                            anchors.centerIn: parent
                            name: "chevron_right"
                            size: 20
                            color: body.dim
                            rotation: 90 * turn.value
                            SpringValue {
                                id: turn
                                target: row.opened ? 1 : 0
                                stiffness: 700
                                ratio: 0.7
                                epsilon: 0.002
                            }
                        }
                    }
                    Thumb {
                        id: well
                        x: 8 + row.indent
                        anchors.verticalCenter: parent.verticalCenter
                        width: 28
                        height: 28
                        radius: Motion.shapeSmall
                        glyphSize: 18
                        entry: row.entry
                        opacity: Math.max(0, 1 - pop.value * 1.4)
                    }
                    // selected among several: the well wears a check badge
                    ShapeBadge {
                        id: check
                        anchors.fill: well
                        shapeRest: "cookie9"
                        shapeActive: "cookie9"
                        calmRest: false
                        ownHover: false
                        color: Colors.primary
                        SpringValue {
                            id: pop
                            target: row.selected && row.multi ? 1 : 0
                            stiffness: 900
                            ratio: 0.6
                            epsilon: 0.002
                        }
                        scale: pop.value
                        opacity: Math.min(1, pop.value * 2)
                        visible: pop.value > 0.01
                        Icon {
                            anchors.centerIn: parent
                            name: "check"
                            size: 16
                            color: Colors.on_primary
                        }
                    }
                    Column {
                        visible: !row.renaming
                        anchors.left: well.right
                        anchors.leftMargin: 12
                        anchors.right: parent.right
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        // the name, an optional symlink badge, then its tag dots
                        Row {
                            width: parent.width
                            spacing: 6
                            readonly property real extraW: (linkBadge.visible ? linkBadge.width + spacing : 0) + (rowDots.width > 0 ? rowDots.width + spacing : 0)
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, Math.max(0, parent.width - parent.extraW))
                                role: "bodyMedium"
                                emphasized: row.selected
                                elide: Text.ElideMiddle
                                textFormat: root.tab.words.length ? Text.StyledText : Text.PlainText
                                text: root.tab.words.length ? Format.mark(row.entry.name, root.tab.words, String(row.selected ? Colors.on_secondary_container : Colors.primary))
                                                             : row.entry.name
                                color: body.ink
                            }
                            Rectangle {
                                id: linkBadge
                                visible: row.entry.link === true
                                anchors.verticalCenter: parent.verticalCenter
                                width: 22
                                height: 20
                                radius: height / 2
                                color: row.selected ? Colors.primary : Colors.surface_container_highest
                                Icon {
                                    anchors.centerIn: parent
                                    name: "link"
                                    size: 14
                                    color: row.selected ? Colors.on_primary : Colors.on_surface_variant
                                }
                            }
                            TagDots {
                                id: rowDots
                                anchors.verticalCenter: parent.verticalCenter
                                tags: row.entry.tags || []
                                gap: body.color
                                ringColor: body.dim
                            }
                        }
                        // a search result: the folder it is in
                        StyledText {
                            visible: root.tab.scattered
                            width: parent.width
                            role: "labelSmall"
                            elide: Text.ElideMiddle
                            text: Format.shortPath(row.entry.parent || "", Places.home)
                            color: body.dim
                        }
                    }
                    Loader {
                        active: row.renaming
                        anchors.left: well.right
                        anchors.leftMargin: 4
                        anchors.right: parent.right
                        anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        z: 2
                        sourceComponent: RenameField {
                            name: row.entry.name
                            dir: row.entry.dir
                            error: root.tab.renameError
                            onDone: t => root.tab.finishRename(t)
                            onCancelled: root.tab.renaming = ""
                        }
                    }
                }
                StyledText {
                    visible: root.sizeW > 0
                    x: nameCell.width
                    width: root.sizeW - 12
                    height: parent.height
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                    role: "bodyMedium"
                    preset: "clock"
                    color: body.dim
                    text: row.entry.dir ? "—" : Format.size(row.entry.size)
                }
                StyledText {
                    x: nameCell.width + root.sizeW + 12
                    width: root.dateW - 12
                    height: parent.height
                    verticalAlignment: Text.AlignVCenter
                    role: "bodyMedium"
                    elide: Text.ElideRight
                    color: body.dim
                    text: Format.date(row.entry.mtime)
                }
                Rectangle {
                    visible: root.kindW > 0
                    x: nameCell.width + root.sizeW + root.dateW + 12
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property var kindTone: Format.tone(row.entry.kind)
                    readonly property bool kindNeutral: row.entry.kind === "folder" || (row.selected && kindTone[0] === "secondary_container")
                    width: Math.min(root.kindW - 20, kindLabel.implicitWidth + 20)
                    height: 24
                    radius: height / 2
                    clip: true
                    color: kindNeutral ? Colors.surface_container_highest : Colors[kindTone[0]]
                    StyledText {
                        id: kindLabel
                        anchors.verticalCenter: parent.verticalCenter
                        x: 10
                        width: parent.width - 20
                        role: "labelMedium"
                        preset: "badge"
                        emphasized: true
                        elide: Text.ElideRight
                        color: parent.kindNeutral ? Colors.on_surface_variant : Colors[parent.kindTone[1]]
                        text: Format.kindName(row.entry.kind)
                    }
                }
            }

            MouseArea {
                id: hit
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                property point from
                property bool dragged: false
                onPositionChanged: m => {
                    if (dragged || !(pressedButtons & Qt.LeftButton) || row.renaming)
                        return;
                    if (Math.hypot(m.x - from.x, m.y - from.y) < Qt.styleHints.startDragDistance)
                        return;
                    dragged = true;
                    root.dragRequested();
                }
                onPressed: m => {
                    from = Qt.point(m.x, m.y);
                    dragged = false;
                    if (m.button === Qt.RightButton) {
                        root.pointerUsed();
                        root.menuRequested(row.index, mapToItem(null, m.x, m.y));
                        return;
                    }
                    if (m.button === Qt.MiddleButton) {
                        if (row.entry.dir)
                            root.tabRequested(row.entry.path);
                        return;
                    }
                    root.pointerUsed();
                    root.tab.pick(row.index, m.modifiers, false);
                    root.dragPrepared();
                }
                onClicked: m => {
                    if (m.button === Qt.LeftButton && !dragged)
                        root.tab.pick(row.index, m.modifiers, true);
                }
                onDoubleClicked: m => {
                    if (m.button === Qt.LeftButton)
                        root.tab.open(row.index);
                }
            }

            // the chevron takes its own clicks (above the row's)
            MouseArea {
                enabled: chev.visible && !row.folding
                x: chev.x
                width: chev.width
                height: root.rowH
                cursorShape: Qt.PointingHandCursor
                onPressed: root.pointerUsed()
                onClicked: root.tab.toggleOpen(row.entry.path)
            }
        }
    }

    ScrollBar {
        view: list
        bottomInset: 16
    }
}
