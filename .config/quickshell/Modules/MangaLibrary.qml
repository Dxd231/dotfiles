pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Pick what to read: a hero that continues where you were, then one row of covers per series. The
// backdrop behind it (the reader's) follows the cover under the pointer through focusVol / focusTurn.
Item {
    id: lib

    property bool shown: false
    // the volume whose cover the backdrop should show, and a counter that moves when it changes
    property int focusVol: -1
    property int focusTurn: 0
    signal pick(int vol, rect from, string source)
    signal closeRequested()

    readonly property var series: Manga.series
    readonly property var latest: Manga.latest
    // the hero: the volume read last, otherwise the first one of the first series
    readonly property var hero: {
        if (latest)
            return { series: latest.series, vol: latest.vol, resume: true };
        if (series.length > 0 && series[0].volumes.length > 0)
            return { series: series[0], vol: series[0].volumes[0], resume: false };
        return null;
    }
    property int hoverVol: -1
    // the card picked with the keys (-1 = none) and when a key last moved it
    property int selVol: -1
    property real lastKey: 0
    onHoverVolChanged: if (hoverVol >= 0) { focusVol = hoverVol; focusTurn += 1; }
    onHeroChanged: if (hoverVol < 0 && hero) focusVol = hero.vol.id
    onShownChanged: if (shown && hero) { hoverVol = -1; selVol = -1; focusVol = hero.vol.id; }

    function pct(v) { return v.finished ? 1 : v.started && v.pages > 0 ? Math.min(1, (v.max + 1) / v.pages) : 0; }
    function seriesPct(s) {
        let total = 0, read = 0;
        for (const v of s.volumes) {
            total += v.pages;
            read += v.finished ? v.pages : v.started ? v.max + 1 : 0;
        }
        return total > 0 ? read / total : 0;
    }
    // the first volume not started that comes after the last finished one
    function nextId(s) {
        let last = -1;
        s.volumes.forEach((v, i) => { if (v.finished || v.started) last = i; });
        for (let i = last + 1; i < s.volumes.length; i++)
            if (!s.volumes[i].started)
                return s.volumes[i].id;
        return -1;
    }
    function startIndex(s) {
        const i = s.volumes.findIndex(v => v.started && !v.finished);
        if (i >= 0)
            return i;
        const n = nextId(s);
        return Math.max(0, s.volumes.findIndex(v => v.id === n));
    }

    MouseArea { anchors.fill: parent }

    ColumnLayout {
        id: col
        anchors.fill: parent
        anchors.margins: 40
        anchors.topMargin: 56
        spacing: 20

        // ---- top bar ----
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            StyledText {
                role: "displaySmall"
                emphasized: true
                jp: true
                text: "Manga"
                Layout.fillWidth: true
            }
            InfoPill {
                implicitHeight: 32
                implicitWidth: statsLabel.implicitWidth + 28
                text: ""
                container: Colors.secondary_container
                StyledText {
                    id: statsLabel
                    anchors.centerIn: parent
                    role: "labelLarge"
                    emphasized: true
                    color: Colors.on_secondary_container
                    text: "Today " + Manga.fmtTime(Manga.stats.today.secs) + "   ·   Week " + Manga.fmtTime(Manga.stats.week.secs)
                }
            }
            IconButton {
                icon: "refresh"
                onClicked: Manga.request({ op: "rescan" })
            }
            IconButton {
                icon: "close"
                onClicked: lib.closeRequested()
            }
        }

        // ---- hero, and beside it how the page text reading is going ----
        RowLayout {
            id: heroLine
            Layout.fillWidth: true
            // one height for the hero and the card (the hero's cover is sized from it, so it must not come from the layout)
            readonly property real lineH: Math.max(140, Math.min(200, col.height * 0.17), ocrCard.implicitHeight)
            Layout.preferredHeight: lineH
            spacing: 16

        Rectangle {
            id: heroBox
            Layout.preferredHeight: heroLine.lineH
            Layout.preferredWidth: Math.min(col.width, heroRow.implicitWidth + 40)
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container
            visible: lib.hero !== null
            Appear { shown: lib.shown; from: 0.97 }

            RowLayout {
                id: heroRow
                anchors.fill: parent
                anchors.leftMargin: 20
                anchors.rightMargin: 20
                spacing: 24
                // square, so the cookie is round
                ShapeMask {
                    id: heroCover
                    Layout.preferredWidth: heroBox.height - 28
                    Layout.preferredHeight: heroBox.height - 28
                    Layout.alignment: Qt.AlignVCenter
                    rotation: heroHover.hovered ? 0 : -3
                    Behavior on rotation { Spring { speed: "default" } }
                    source: lib.hero ? Manga.cover(lib.hero.vol.cover) : ""
                    shape: "cookie9"
                    activeShape: "sunny"
                    active: heroHover.hovered
                    HoverHandler { id: heroHover }
                    TapHandler { onTapped: lib.continueHero() }
                }
                ColumnLayout {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.maximumWidth: 520
                    spacing: 8
                    StyledText {
                        role: "headlineMedium"
                        emphasized: true
                        jp: true
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: lib.hero ? lib.hero.series.title : ""
                    }
                    StyledText {
                        role: "titleMedium"
                        color: Colors.on_surface_variant
                        text: !lib.hero ? "" : lib.hero.vol.finished ? lib.hero.vol.title + "  ·  Read" : lib.hero.vol.started ? lib.hero.vol.title + "  ·  Page " + (lib.hero.vol.page + 1) + " of " + lib.hero.vol.pages : lib.hero.vol.title + "  ·  " + lib.hero.vol.pages + " pages"
                    }
                    WavyProgress {
                        Layout.preferredWidth: 240
                        Layout.preferredHeight: 14
                        value: lib.hero ? lib.pct(lib.hero.vol) : 0
                        waving: lib.shown
                        visible: lib.hero ? lib.hero.vol.started : false
                    }
                    RowLayout {
                        spacing: 12
                        Button {
                            text: lib.hero && lib.hero.resume ? "Continue" : "Start"
                            icon: "play_arrow"
                            onClicked: lib.continueHero()
                        }
                        InfoPill {
                            visible: lib.hero ? Manga.seriesWeek(lib.hero.series.id) > 0 : false
                            text: lib.hero ? Manga.fmtTime(Manga.seriesWeek(lib.hero.series.id)) + " this week" : ""
                        }
                    }
                }
            }
        }

        MangaOcrCard {
            id: ocrCard
            Layout.preferredHeight: heroLine.lineH
            Layout.preferredWidth: Math.max(300, Math.min(560, col.width - (heroBox.visible ? heroBox.Layout.preferredWidth : 0) - 16))
            shown: lib.shown
            delay: 80
        }
        }

        // ---- series rows ----
        Item {
            id: rowsArea
            Layout.fillWidth: true
            Layout.fillHeight: true

        Flickable {
            id: rowsView
            width: parent.width
            // whole rows only: the strip left under them holds the "more below" pill
            readonly property int fitRows: Math.max(1, Math.floor((rowsArea.height - 44 + 8) / rowPitch))
            height: Math.min(contentHeight, fitRows * rowPitch - 8)
            clip: true
            contentHeight: rowsCol.height
            boundsBehavior: Flickable.StopAtBounds
            interactive: false
            function maxY() { return Math.max(0, contentHeight - height); }
            SpringValue {
                id: sy
                stiffness: 300
                epsilon: 0.3
                onValueChanged: rowsView.contentY = value
            }
            // the wheel scrolls the page; sideways (or shift) scrolls a row
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: ev => {
                    if (!sy.moving)
                        sy.jump(rowsView.contentY);
                    const d = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y;
                    if (d === 0)
                        return;
                    sy.target = rowsView.snapY((sy.moving ? sy.target : rowsView.contentY) - Math.sign(d) * rowsView.rowPitch);
                }
            }
            // one drag handler for both directions: it locks to the first axis that moves, so a wobbly sideways swipe
            // can't turn into a vertical one. Sideways drives the row under the press, vertical the column.
            property int dragAxis: 0        // 0 undecided, 1 sideways, 2 vertical
            readonly property bool dragging: dragAxis !== 0
            property var dragRow: null
            property real dragStartY: 0
            // where a drag settles: past a fifth of a stop it goes on to the next one, a flick adds a few more
            function dragStops(disp, v, stop) {
                const frac = Math.abs(disp) / stop;
                let n = frac >= 1 ? Math.round(frac) : frac > 0.2 ? 1 : 0;
                let dir = Math.sign(disp);
                if (Math.abs(v) > 600) {
                    dir = Math.sign(v);
                    n = Math.max(n, 1) + Math.min(3, Math.round(Math.abs(v) / 1500));
                }
                return dir * n;
            }
            DragHandler {
                id: drag
                target: null
                onActiveChanged: {
                    if (active) {
                        rowsView.dragAxis = 0;
                        const p = rowsView.mapToItem(rowsCol, centroid.pressPosition);
                        rowsView.dragRow = rowsCol.childAt(p.x, p.y);
                        rowsView.dragStartY = rowsView.contentY;
                        sy.jump(rowsView.contentY);
                        if (rowsView.dragRow && rowsView.dragRow.stripItem)
                            rowsView.dragRow.stripItem.dragStart();
                        return;
                    }
                    const axis = rowsView.dragAxis;
                    rowsView.dragAxis = 0;
                    if (axis === 1 && rowsView.dragRow) {
                        rowsView.dragRow.stripItem.dragEnd(-centroid.velocity.x);
                    } else if (axis === 2) {
                        const n = rowsView.dragStops(rowsView.contentY - rowsView.dragStartY, -centroid.velocity.y, rowsView.rowPitch);
                        const goal = rowsView.snapY(rowsView.snapY(rowsView.dragStartY) + n * rowsView.rowPitch);
                        sy.fling(goal, -centroid.velocity.y);
                    } else if (rowsView.dragRow && rowsView.dragRow.stripItem) {
                        rowsView.dragRow.stripItem.dragEnd(0);
                    }
                }
                onTranslationChanged: {
                    if (!active)
                        return;
                    if (rowsView.dragAxis === 0) {
                        const ax = Math.abs(translation.x), ay = Math.abs(translation.y);
                        if (Math.max(ax, ay) < 8)
                            return;
                        rowsView.dragAxis = ax > ay * 0.8 && rowsView.dragRow ? 1 : 2;
                    }
                    if (rowsView.dragAxis === 1)
                        rowsView.dragRow.stripItem.dragTo(-translation.x);
                    else
                        sy.jump(Math.max(0, Math.min(rowsView.maxY(), rowsView.dragStartY - translation.y)));
                }
            }
            HoverHandler { cursorShape: rowsView.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor }

            readonly property int headerH: 36
            readonly property int rowPad: 46   // the volume title under a cover, and the gaps
            // the cover height that lets every row fit the space (an in-progress card is 10% bigger)
            // medium big covers; when the rows don't fit the column scrolls
            // whole cards only: perRow of them fill the row exactly, and scrolling snaps to a card
            readonly property int gap: 14
            readonly property int perRow: Math.max(6, Math.min(12, Math.round(width / 215)))
            // room at both ends of a row, so the first and last card can widen under the pointer without being clipped
            readonly property int edge: 10
            readonly property real cardW: (width - 2 * edge - (perRow - 1) * gap) / perRow
            readonly property real pitch: cardW + gap
            readonly property real coverW: cardW - 16
            readonly property real coverH: coverW * 1.42
            // every row is the same height, so the column rests on a row top (or on the very end)
            readonly property real rowPitch: headerH + coverH + rowPad + 8
            function snapY(y) {
                const k = Math.round(y / rowPitch) * rowPitch;
                return Math.max(0, Math.min(maxY(), Math.abs(y - maxY()) < Math.abs(y - k) ? maxY() : k));
            }

            Column {
                id: rowsCol
                width: rowsView.width
                spacing: 8
                Repeater {
                    id: rowsRep
                    model: lib.series
                    delegate: Item {
                        id: row
                        readonly property var stripItem: strip
                        required property var modelData
                        required property int index
                        width: rowsCol.width
                        height: rowsView.headerH + rowsView.coverH + rowsView.rowPad
                        readonly property int nextVol: lib.nextId(modelData)
                        Appear { shown: lib.shown; delay: 120 + Math.min(row.index, 6) * 60; lift: 14 }

                        RowLayout {
                            id: rowHead
                            x: rowsView.edge
                            width: parent.width - rowsView.edge
                            height: rowsView.headerH
                            spacing: 12
                            StyledText {
                                role: "titleLarge"
                                emphasized: true
                                jp: true
                                text: row.modelData.title
                                elide: Text.ElideRight
                                Layout.maximumWidth: parent.width * 0.6
                            }
                            StyledText {
                                role: "labelLarge"
                                emphasized: true
                                color: Colors.on_surface_variant
                                text: Math.round(lib.seriesPct(row.modelData) * 100) + "% read"
                            }
                            InfoPill {
                                visible: Manga.seriesWeek(row.modelData.id) > 0
                                text: Manga.fmtTime(Manga.seriesWeek(row.modelData.id)) + " this week"
                            }
                            Collapse {
                                horizontal: true
                                open: !!AniList.entryFor(AniList.mangaKey(row.modelData.key), 1)
                                IconButton {
                                    icon: "open_in_new"
                                    size: "xs"
                                    onClicked: AniList.openEntry(AniList.mangaKey(row.modelData.key), 1)
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }

                        ListView {
                            id: strip
                            anchors.top: rowHead.bottom
                            anchors.left: parent.left
                            anchors.bottom: parent.bottom
                            width: Math.min(parent.width, rowsView.perRow * rowsView.pitch - rowsView.gap + 2 * rowsView.edge)
                            leftMargin: rowsView.edge
                            rightMargin: rowsView.edge
                            orientation: ListView.Horizontal
                            spacing: rowsView.gap
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: row.modelData.volumes
                            interactive: false
                            // sideways (or shift) wheel scrolls it, on a spring
                            SpringValue {
                                id: sx
                                stiffness: 300
                                epsilon: 0.3
                                onValueChanged: strip.contentX = value
                            }
                            // a horizontal ListView's content can start left of 0 (originX, and its leftMargin), so every stop is measured from there
                            function minX() { return originX - leftMargin; }
                            function maxX() { return minX() + Math.max(0, contentWidth + leftMargin + rightMargin - width); }
                            function snap(x) { return Math.max(minX(), Math.min(maxX(), minX() + Math.round((x - minX()) / rowsView.pitch) * rowsView.pitch)); }
                            WheelHandler {
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                acceptedModifiers: Qt.NoModifier | Qt.ShiftModifier
                                onWheel: ev => {
                                    const sideways = ev.angleDelta.x !== 0 || ev.pixelDelta.x !== 0 || (ev.modifiers & Qt.ShiftModifier);
                                    if (!sideways) {
                                        ev.accepted = false;
                                        return;
                                    }
                                    if (!sx.moving)
                                        sx.jump(strip.contentX);
                                    const raw = ev.angleDelta.x !== 0 ? ev.angleDelta.x : ev.angleDelta.y;
                                    sx.target = strip.snap((sx.moving ? sx.target : strip.contentX) - Math.sign(raw) * rowsView.pitch * 3);
                                }
                            }
                            // the column's drag handler drives this row through these
                            property real dragFrom: 0
                            function dragStart() { dragFrom = contentX; sx.jump(contentX); }
                            function dragTo(dx) { sx.jump(Math.max(minX(), Math.min(maxX(), dragFrom + dx))); }
                            function dragEnd(v) {
                                const n = rowsView.dragStops(contentX - dragFrom, v, rowsView.pitch);
                                sx.fling(snap(snap(dragFrom) + n * rowsView.pitch), v);
                            }
                            // bring card v into the visible stretch, by whole cards
                            function reveal(v) {
                                if (!sx.moving)
                                    sx.jump(contentX);
                                const first = Math.round(((sx.moving ? sx.target : contentX) - minX()) / rowsView.pitch);
                                if (v < first)
                                    sx.target = snap(minX() + v * rowsView.pitch);
                                else if (v > first + rowsView.perRow - 1)
                                    sx.target = snap(minX() + (v - rowsView.perRow + 1) * rowsView.pitch);
                            }
                            Component.onCompleted: {
                                const x = Math.max(minX(), Math.min(maxX(), minX() + lib.startIndex(row.modelData) * rowsView.pitch));
                                sx.jump(x);
                                contentX = x;
                            }
                            // card size or count changed under us (first layout, a rescan): land on a whole card again
                            onContentWidthChanged: if (!sx.moving && !rowsView.dragging) sx.jump(snap(contentX))
                            Connections {
                                target: rowsView
                                function onPitchChanged() { if (!sx.moving && !rowsView.dragging) sx.jump(strip.snap(strip.contentX)); }
                            }

                            delegate: Item {
                                id: cell

                                readonly property var cardItem: vc
                                required property var modelData
                                required property int index
                                width: rowsView.cardW
                                height: strip.height
                                z: vc.hot ? 2 : 0

                                Clickable {
                                    id: vc

                                    readonly property var modelData: cell.modelData
                                    readonly property int index: cell.index
                                    readonly property bool fin: modelData.finished
                                    readonly property bool prog: modelData.started && !modelData.finished
                                    readonly property bool isNext: modelData.id === row.nextVol
                                    // under the pointer (the card or its reset button) or picked with the keys
                                    readonly property bool hot: (hovered || resetBtn.hovered || lib.selVol === modelData.id) && !rowsView.dragging
                                    // the one volume Continue opens wears the strong container; NEXT a quieter one; every other card stays plain
                                    readonly property bool isCurrent: lib.hero !== null && lib.hero.vol.id === modelData.id
                                    // the card grows into the gap and the strip's end room; its cell keeps its size, so nothing else moves
                                    property real grow: hot ? 16 : 0
                                    Behavior on grow { Spring { speed: "fast" } }
                                    // the state layer's strength, followed by the notches behind the badges so they match the card
                                    property real layerOpacity: pressed ? Motion.statePressed : hot ? Motion.stateHover : 0
                                    Behavior on layerOpacity { Fade {} }
                                    readonly property color surfaceNow: Qt.tint(color, Qt.alpha(contentColor, layerOpacity))
                                    x: -grow / 2
                                    width: rowsView.cardW + Math.max(0, grow)
                                    height: cell.height
                                    restRadius: hot ? Motion.shapeLarge : Motion.shapeExtraLarge
                                    pressedRadius: Motion.shapeMedium
                                    contentColor: isCurrent ? Colors.on_primary_container : isNext ? Colors.on_secondary_container : Colors.on_surface
                                    color: isCurrent ? Colors.primary_container : isNext ? Colors.secondary_container : Colors.surface_container
                                    onHotChanged: {
                                        if (hot)
                                            lib.hoverVol = modelData.id;
                                        else if (lib.hoverVol === modelData.id)
                                            lib.hoverVol = -1;
                                    }
                                    // the pointer takes over from the keys, unless it is only the strip sliding under it
                                    onHoveredChanged: if (hovered && Date.now() - lib.lastKey > 700) lib.selVol = -1
                                    function activate() {
                                        const p = cover.mapToItem(lib, 0, 0);
                                        lib.pick(modelData.id, Qt.rect(p.x, p.y, cover.width, cover.height), coverImg.source);
                                    }
                                    function resetKey() { resetBtn.trigger(); }
                                    onClicked: activate()
                                    Appear { shown: lib.shown; delay: 160 + Math.min(row.index, 6) * 60 + Math.min(vc.index, 10) * 25; lift: 10 }

                                    // soft sleeve above, crisp edge toward the footer; both ease softer under the pointer
                                    ClippingRectangle {
                                        id: cover
                                        x: 8
                                        y: 8
                                        width: vc.width - 16
                                        height: rowsView.coverH
                                        topLeftRadius: vc.hot ? Motion.shapeMedium : Motion.shapeLargeIncreased
                                        topRightRadius: topLeftRadius
                                        bottomLeftRadius: vc.hot ? Motion.shapeMedium : Motion.shapeSmall
                                        bottomRightRadius: bottomLeftRadius
                                        Behavior on topLeftRadius { Spring { speed: "fast" } }
                                        Behavior on bottomLeftRadius { Spring { speed: "fast" } }
                                        color: Colors.surface_container_high
                                        opacity: vc.fin ? 0.55 : 1
                                        Behavior on opacity { Fade {} }
                                        Image {
                                            id: coverImg
                                            anchors.fill: parent
                                            source: Manga.cover(vc.modelData.cover)
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                        }
                                        // reading progress along the bottom of the cover
                                        Rectangle {
                                            anchors.left: parent.left
                                            anchors.bottom: parent.bottom
                                            height: 6
                                            width: parent.width * lib.pct(vc.modelData)
                                            visible: vc.prog
                                            color: Colors.tertiary
                                            Behavior on width { Spring { speed: "default" } }
                                        }
                                    }
                                    // the footer: the volume, and its share once it is started
                                    RowLayout {
                                        anchors.left: cover.left
                                        anchors.right: cover.right
                                        anchors.top: cover.bottom
                                        anchors.topMargin: 6
                                        spacing: 6
                                        StyledText {
                                            Layout.fillWidth: true
                                            role: "titleMedium"
                                            emphasized: true
                                            jp: true
                                            elide: Text.ElideRight
                                            color: vc.contentColor
                                            text: vc.modelData.title
                                        }
                                        Rectangle {
                                            id: pill
                                            property real w: vc.prog ? pctText.implicitWidth + 18 : 0
                                            Behavior on w { Spring { speed: "fast" } }
                                            Layout.preferredWidth: Math.max(0, w)
                                            Layout.preferredHeight: 24
                                            radius: Motion.shapeFull
                                            // legible against the card it sits on: dark on the strong container, tertiary container on the rest
                                            color: vc.isCurrent ? Colors.surface_container : Colors.tertiary_container
                                            Behavior on color { ColorFade {} }
                                            opacity: vc.prog ? 1 : 0
                                            Behavior on opacity { Fade {} }
                                            visible: opacity > 0.01 || w > 0.5
                                            SwapText {
                                                id: pctText
                                                anchors.centerIn: parent
                                                role: "labelLarge"
                                                emphasized: true
                                                color: vc.isCurrent ? Colors.on_surface : Colors.on_tertiary_container
                                                value: Math.round(lib.pct(vc.modelData) * 100) + "%"
                                            }
                                        }
                                    }
                                    // a notch of the card's own colour cut into the cover behind each top-right badge
                                    Rectangle {
                                        anchors.centerIn: checkBadge
                                        width: checkBadge.width + 8
                                        height: width
                                        radius: width / 2
                                        z: 1
                                        color: vc.surfaceNow
                                        scale: checkBadge.badgeScale
                                        visible: checkBadge.visible
                                    }
                                    Rectangle {
                                        anchors.centerIn: progRing
                                        width: progRing.width + 8
                                        height: width
                                        radius: width / 2
                                        z: 1
                                        color: vc.surfaceNow
                                        opacity: progRing.opacity
                                        visible: progRing.visible
                                    }
                                    // finished
                                    ShapeBadge {
                                        id: checkBadge
                                        anchors { top: cover.top; right: cover.right; margins: 6 }
                                        width: 28
                                        height: 28
                                        z: 2
                                        badgeScale: vc.fin ? 1 : 0
                                        visible: badgeScale > 0.02
                                        shapeRest: "cookie9"
                                        shapeActive: "sunny"
                                        color: Colors.tertiary_container
                                        Icon {
                                            anchors.centerIn: parent
                                            name: "check"
                                            size: 18
                                            color: Colors.on_tertiary_container
                                        }
                                    }
                                    // in progress
                                    WavyRing {
                                        id: progRing
                                        anchors { top: cover.top; right: cover.right; margins: 6 }
                                        width: 34
                                        height: 34
                                        z: 2
                                        thickness: 4
                                        amplitude: 1.2
                                        waves: 8
                                        gap: 20
                                        value: lib.pct(vc.modelData)
                                        waving: lib.shown && vc.prog
                                        opacity: vc.prog ? 1 : 0
                                        visible: opacity > 0.01
                                        Behavior on opacity { Fade {} }
                                    }
                                    // reset this volume's page progress: the first click arms it, the second confirms
                                    Clickable {
                                        id: resetBtn
                                        property bool armed: false
                                        readonly property bool want: vc.hot && (vc.prog || vc.fin)
                                        anchors { left: cover.left; bottom: cover.bottom; margins: 8; bottomMargin: vc.prog ? 14 : 8 }
                                        height: 32
                                        width: armed ? resetLabel.implicitWidth + 44 : 32
                                        Behavior on width { Spring { speed: "fast" } }
                                        z: 3
                                        restRadius: Motion.shapeFull
                                        pressedRadius: Motion.shapeMedium
                                        color: armed ? Colors.error_container : Colors.secondary_container
                                        contentColor: armed ? Colors.on_error_container : Colors.on_secondary_container
                                        opacity: want ? 1 : 0
                                        scale: want ? 1 : 0.6
                                        visible: opacity > 0.01
                                        Behavior on opacity { Fade {} }
                                        Behavior on scale { Spring { speed: "fast" } }
                                        onWantChanged: if (!want) armed = false
                                        function trigger() {
                                            if (!armed) {
                                                armed = true;
                                                disarm.restart();
                                                return;
                                            }
                                            armed = false;
                                            const id = vc.modelData.id;
                                            const r = Manga.reader;
                                            if (r && r.vol && r.vol.vol === id) {
                                                r.furthest = 0;
                                                r.page = 0;
                                            }
                                            Manga.request({ op: "progress", vol: id, page: 0, reset: true }, () => Manga.refreshLibrary());
                                        }
                                        onClicked: trigger()
                                        Timer { id: disarm; interval: 3000; onTriggered: resetBtn.armed = false }
                                        Icon {
                                            x: 6
                                            anchors.verticalCenter: parent.verticalCenter
                                            name: "restart_alt"
                                            size: 20
                                            color: resetBtn.contentColor
                                        }
                                        StyledText {
                                            id: resetLabel
                                            x: 30
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "labelLarge"
                                            emphasized: true
                                            color: resetBtn.contentColor
                                            text: "Reset?"
                                            opacity: resetBtn.armed ? 1 : 0
                                            Behavior on opacity { Fade {} }
                                        }
                                    }
                                    // the volume to read next
                                    ShapeBadge {
                                        anchors { top: cover.top; left: cover.left; margins: 6 }
                                        width: 40
                                        height: 40
                                        z: 2
                                        badgeScale: vc.isNext ? 1 : 0
                                        visible: badgeScale > 0.02
                                        spinning: vc.isNext && lib.shown
                                        shapeRest: "softBurst"
                                        shapeActive: "sunny"
                                        color: Colors.primary
                                        StyledText {
                                            anchors.centerIn: parent
                                            role: "labelSmall"
                                            emphasized: true
                                            color: Colors.on_primary
                                            text: "NEXT"
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // "more below": the rows are whole, so say there are more
        Clickable {
            id: more
            readonly property int rowCount: lib.series.length
            readonly property bool atEnd: rowsView.contentY >= rowsView.maxY() - 1
            readonly property int below: Math.max(0, rowCount - rowsView.fitRows - Math.round(rowsView.contentY / rowsView.rowPitch))
            readonly property bool wanted: rowsView.contentHeight > rowsView.height + 1
            anchors.horizontalCenter: parent.horizontalCenter
            y: rowsView.height + (rowsArea.height - rowsView.height - height) / 2
            implicitWidth: moreRow.implicitWidth + 36
            implicitHeight: 36
            restRadius: Motion.shapeLarge
            color: Colors.surface_container_high
            contentColor: Colors.on_surface
            opacity: wanted ? 1 : 0
            scale: wanted ? 1 : 0.8
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            Behavior on scale { Spring {} }
            onClicked: sy.target = rowsView.snapY(atEnd ? 0 : (sy.moving ? sy.target : rowsView.contentY) + rowsView.rowPitch)
            Row {
                id: moreRow
                anchors.centerIn: parent
                spacing: 8
                Icon {
                    id: moreIcon
                    anchors.verticalCenter: parent.verticalCenter
                    name: "expand_more"
                    size: 20
                    color: more.contentColor
                    kick: false
                    rotation: more.atEnd ? 180 : 0
                    Behavior on rotation { Spring {} }
                    transform: Translate { id: bob; y: 0 }
                    SequentialAnimation {
                        running: more.visible && !more.atEnd
                        loops: Animation.Infinite
                        NumberAnimation { target: bob; property: "y"; to: 3; duration: 800; easing.type: Easing.InOutSine }
                        NumberAnimation { target: bob; property: "y"; to: 0; duration: 800; easing.type: Easing.InOutSine }
                    }
                }
                SwapText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    emphasized: true
                    color: more.contentColor
                    value: more.atEnd ? "Back to top" : more.below + " more"
                }
            }
        }
        }
    }

    // nothing to show yet
    ColumnLayout {
        anchors.centerIn: parent
        spacing: 12
        visible: lib.series.length === 0
        LoadingIndicator {
            Layout.alignment: Qt.AlignHCenter
            visible: Manga.ready && !Manga.libraryLoaded
        }
        StyledText {
            Layout.alignment: Qt.AlignHCenter
            role: "titleMedium"
            color: Colors.on_surface_variant
            text: Manga.missing ? "The manga helper is not installed: run reader/install.sh" : Manga.libraryLoaded ? "No manga found in the library folders" : "Reading the library"
        }
    }


    // where a volume sits: its series and its place in the row
    function locate(id) {
        for (let s = 0; s < series.length; s++) {
            const v = series[s].volumes.findIndex(x => x.id === id);
            if (v >= 0)
                return { s: s, v: v };
        }
        return null;
    }
    function select(s, v) {
        s = Math.max(0, Math.min(series.length - 1, s));
        const vols = series[s].volumes;
        if (vols.length === 0)
            return;
        v = Math.max(0, Math.min(vols.length - 1, v));
        selVol = vols[v].id;
        lastKey = Date.now();
        // scroll the row into view, then the card inside it
        if (!sy.moving)
            sy.jump(rowsView.contentY);
        const top = sy.moving ? sy.target : rowsView.contentY;
        if (s * rowsView.rowPitch < top - 1)
            sy.target = rowsView.snapY(s * rowsView.rowPitch);
        else if ((s + 1) * rowsView.rowPitch - 8 > top + rowsView.height + 1)
            sy.target = rowsView.snapY((s - rowsView.fitRows + 1) * rowsView.rowPitch);
        const item = rowsRep.itemAt(s);
        if (item)
            item.stripItem.reveal(v);
    }
    // vim-style keys; true when the key was used
    function key(ev) {
        if (ev.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier) || series.length === 0)
            return false;
        const k = ev.key;
        const move = k === Qt.Key_H || k === Qt.Key_L || k === Qt.Key_J || k === Qt.Key_K || k === Qt.Key_Left || k === Qt.Key_Right
            || k === Qt.Key_Up || k === Qt.Key_Down || k === Qt.Key_0 || k === Qt.Key_Home || k === Qt.Key_Dollar || k === Qt.Key_End || k === Qt.Key_G;
        const at = locate(selVol >= 0 ? selVol : hoverVol >= 0 ? hoverVol : hero ? hero.vol.id : -1);
        if (move) {
            // the first key only picks the starting card
            if (selVol < 0) {
                const s = at ? at.s : 0;
                select(s, at ? at.v : series[s].volumes.length > 0 ? startIndex(series[s]) : 0);
                return true;
            }
            const col = at.v;
            if (k === Qt.Key_H || k === Qt.Key_Left) select(at.s, at.v - 1);
            else if (k === Qt.Key_L || k === Qt.Key_Right) select(at.s, at.v + 1);
            else if (k === Qt.Key_J || k === Qt.Key_Down) select(at.s + 1, col);
            else if (k === Qt.Key_K || k === Qt.Key_Up) select(at.s - 1, col);
            else if (k === Qt.Key_0 || k === Qt.Key_Home) select(at.s, 0);
            else if (k === Qt.Key_Dollar || k === Qt.Key_End) select(at.s, 1e9);
            else if (k === Qt.Key_G && (ev.modifiers & Qt.ShiftModifier)) select(series.length - 1, col);
            else select(0, col);
            return true;
        }
        const card = () => {
            const loc = locate(selVol);
            const item = loc ? rowsRep.itemAt(loc.s) : null;
            const cell = item ? item.stripItem.itemAtIndex(loc.v) : null;
            return cell ? cell.cardItem : null;
        };
        if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space || k === Qt.Key_O) {
            const c = selVol >= 0 ? card() : null;
            if (c)
                c.activate();
            else
                continueHero();
            return true;
        }
        if (k === Qt.Key_C) {
            continueHero();
            return true;
        }
        if (k === Qt.Key_R && selVol >= 0) {
            const c = card();
            if (c)
                c.resetKey();
            return true;
        }
        return false;
    }

    // Enter continues
    function continueHero() {
        if (hero)
            pick(hero.vol.id, Qt.rect(heroCover.mapToItem(lib, 0, 0).x, heroCover.mapToItem(lib, 0, 0).y, heroCover.width, heroCover.height), heroCover.source);
    }
}
