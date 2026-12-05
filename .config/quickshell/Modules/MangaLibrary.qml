pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services
import "Manga"

// Adaptive 2-pane Material 3 Expressive Manga Library (matching MusicView's architecture).
//   Left  : Collapsible Navigation Rail (Home, Series, Reading, Finished + quick-jump series + OCR/Rescan/Close)
//   Right : Clean M3E tonal Editorial Stage hosting Home, Series, Reading, Finished, or Series Detail
//   Top   : Android 16 MenuGroup Context Menu & redesigned MangaOcrCard popover
//
// Keys (key(), called by MangaReader):
//   1-4 / Tab / Shift+Tab switch rail destination, [ toggles rail, C continues hero,
//   Backspace / Esc leaves Series Detail (or closes popovers), hjkl/arrows navigate volumes, Enter opens.
Item {
    id: lib

    property bool shown: false
    // Compatibility properties for MangaReader (locked to active hero/selection, never swapped on hover)
    property int focusVol: -1
    property int focusTurn: 0
    property int selVol: -1
    property int hoverVol: -1

    signal pick(int vol, rect from, string source)
    signal closeRequested()

    // ---- Navigation State ----
    property string currentPage: "home"      // home | series | reading | finished
    property bool railExpanded: false
    property int activeSeriesId: -1
    property bool ocrOpen: false

    // Optional overrides for offscreen verification
    property var seriesOverride: null
    readonly property var series: seriesOverride !== null ? seriesOverride : Manga.series
    readonly property var latest: {
        if (seriesOverride === null) return Manga.latest;
        let best = null;
        for (const s of series)
            for (const v of s.volumes)
                if (v.started && (!best || v.updated > best.vol.updated))
                    best = { series: s, vol: v };
        return best;
    }

    readonly property var activeSeries: {
        if (activeSeriesId < 0) return null;
        for (const s of series)
            if (s.id === activeSeriesId)
                return s;
        return null;
    }

    readonly property var hero: {
        if (latest)
            return { series: latest.series, vol: latest.vol, resume: true };
        if (series.length > 0 && series[0].volumes.length > 0)
            return { series: series[0], vol: series[0].volumes[0], resume: false };
        return null;
    }

    // ---- Derived Library Lists ----
    function nextId(s) {
        let last = -1;
        s.volumes.forEach((v, i) => { if (v.finished || v.started) last = i; });
        for (let i = last + 1; i < s.volumes.length; i++)
            if (!s.volumes[i].started)
                return s.volumes[i].id;
        return -1;
    }

    readonly property var nextSet: {
        const m = {};
        for (const s of series) {
            const n = nextId(s);
            if (n >= 0) m[n] = true;
        }
        return m;
    }

    readonly property var allEntries: {
        const out = [];
        for (const s of series)
            for (const v of s.volumes)
                out.push({ v: v, s: s });
        return out;
    }

    readonly property var readingEntries: {
        return allEntries
            .filter(e => e.v.started && !e.v.finished)
            .sort((a, b) => b.v.updated - a.v.updated);
    }

    readonly property var upNextEntries: {
        const progIds = {};
        for (const e of readingEntries) progIds[e.v.id] = true;
        const out = [];
        for (const s of series) {
            if (!s.volumes.some(v => v.started || v.finished))
                continue;
            const nid = nextId(s);
            if (nid >= 0 && !progIds[nid]) {
                const v = s.volumes.find(x => x.id === nid);
                const t = Math.max(...s.volumes.map(x => x.updated || 0));
                if (v) out.push({ v: v, s: s, t: t });
            }
        }
        out.sort((a, b) => b.t - a.t);
        return out;
    }

    readonly property var readingAndNextEntries: readingEntries.concat(upNextEntries)

    readonly property var finishedEntries: {
        return allEntries
            .filter(e => e.v.finished)
            .sort((a, b) => b.v.updated - a.v.updated);
    }

    // Quick-jump series for expanded rail (top 6 by recent activity, then alphabetical)
    readonly property var quickSeries: {
        const list = series.map(s => {
            let best = null;
            let lastUp = 0;
            for (const v of s.volumes) {
                if (v.updated > lastUp) lastUp = v.updated;
                if (v.started && !v.finished && (!best || v.updated > best.updated)) best = v;
            }
            const cover = best ? best.cover : (s.volumes.length > 0 ? s.volumes[0].cover : "");
            return { id: s.id, title: s.title, cover: cover, t: lastUp, raw: s };
        });
        list.sort((a, b) => b.t - a.t || a.title.localeCompare(b.title));
        return list.slice(0, 6);
    }

    // ---- Lifecycle & Dismissal ----
    function disarm() {
        if (ctxMenu.open) {
            ctxMenu.close();
            return true;
        }
        if (ocrOpen) {
            ocrOpen = false;
            return true;
        }
        if (activeSeriesId >= 0) {
            activeSeriesId = -1;
            selVol = -1;
            return true;
        }
        return false;
    }

    onHeroChanged: if (hero) focusVol = hero.vol.id
    onShownChanged: {
        if (shown) {
            hoverVol = -1;
            selVol = -1;
            ocrOpen = false;
            ctxMenu.close();
            if (hero) focusVol = hero.vol.id;
        }
    }

    function openPage(pageId) {
        activeSeriesId = -1;
        currentPage = pageId;
        selVol = -1;
        hoverVol = -1;
        ctxMenu.close();
        if (pageId === "home") homePage.resetScroll();
        else if (pageId === "series") seriesFlick.contentY = 0;
        else if (pageId === "reading") readingFlick.contentY = 0;
        else if (pageId === "finished") finishedFlick.contentY = 0;
    }

    function openSeriesView(ser) {
        if (!ser) return;
        activeSeriesId = ser.id;
        selVol = -1;
        hoverVol = -1;
        ctxMenu.close();
    }

    function continueHero() {
        if (!hero) return;
        const r = (currentPage === "home" && activeSeries === null)
                ? homePage.heroCoverRectIn(lib)
                : Qt.rect(width * 0.42, height * 0.35, 160, 228);
        lib.pick(hero.vol.id, r, Manga.cover(hero.vol.cover));
    }

    function _handleHover(vid, h) {
        if (h) hoverVol = vid;
        else if (hoverVol === vid) hoverVol = -1;
    }

    // Swallow all pointer events below the library overlay
    MouseArea { anchors.fill: parent }

    // Clear keyboard selection on real pointer movement
    HoverHandler {
        property point last: Qt.point(-1, -1)
        onPointChanged: {
            const p = point.position;
            if (Math.abs(p.x - last.x) + Math.abs(p.y - last.y) > 2)
                lib.selVol = -1;
            last = p;
        }
    }

    // =========================================================================
    // Clean M3E Tonal Canvas (surface_container_lowest)
    // =========================================================================
    Rectangle {
        anchors.fill: parent
        color: Colors.surface_container_lowest
    }

    // =========================================================================
    // Adaptive 2-Pane Layout (NavRail + Editorial Stage)
    // =========================================================================
    RowLayout {
        anchors { fill: parent; margins: 14 }
        spacing: 14

        // ---- Left: Collapsible Navigation Rail ----
        MangaNavRail {
            id: navRail
            Layout.fillHeight: true
            Layout.preferredWidth: implicitWidth
            expanded: lib.railExpanded
            currentPage: lib.currentPage
            activeSeries: lib.activeSeries
            quickSeries: lib.quickSeries
            onToggleExpanded: lib.railExpanded = !lib.railExpanded
            onSelectPage: pageId => lib.openPage(pageId)
            onOpenSeries: item => lib.openSeriesView(item.raw || item)
            onRescanRequested: Manga.request({ op: "rescan" })
            onCloseRequested: lib.closeRequested()
        }

        // ---- Right: Clean Editorial Stage ----
        Rectangle {
            id: stageCard
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_low
            clip: true

            // ---- Stage Header Bar ----
            RowLayout {
                id: stageHeader
                anchors {
                    top: parent.top
                    left: parent.left
                    right: parent.right
                    topMargin: 22
                    leftMargin: 32
                    rightMargin: 32
                }
                height: 48
                spacing: 12

                // Back button (only visible in Series Detail)
                IconButton {
                    visible: lib.activeSeries !== null
                    icon: "arrow_back"
                    style: "tonal"
                    onClicked: { lib.activeSeriesId = -1; lib.selVol = -1; }
                    Tooltip { text: "Back"; keys: "Esc"; below: true }
                }

                // Editorial page title
                SwapText {
                    Layout.fillWidth: true
                    role: lib.activeSeries !== null ? "titleLarge" : "headlineMedium"
                    emphasized: true
                    preset: "editorial"
                    elide: Text.ElideRight
                    color: lib.activeSeries !== null ? Colors.on_surface_variant : Colors.on_surface
                    value: {
                        if (lib.activeSeries !== null) return "Series";
                        switch (lib.currentPage) {
                        case "series":   return "Series";
                        case "reading":  return "Reading";
                        case "finished": return "Finished";
                        default:         return "Home";
                        }
                    }
                }

                // Quiet reading time metadata (max 2 short parts, zero clutter)
                StyledText {
                    visible: Manga.stats.today.secs > 0 || Manga.stats.week.secs > 0
                    role: "labelLarge"
                    color: Colors.on_surface_variant
                    text: "Today " + Manga.fmtTime(Manga.stats.today.secs) + " · Week " + Manga.fmtTime(Manga.stats.week.secs)
                }

                // Compact OCR trigger pill in header for quick status glance
                Clickable {
                    id: headerOcrPill
                    implicitHeight: 38
                    SpringValue {
                        id: ocrPillW
                        stiffness: 800
                        ratio: 0.65
                        target: ocrPillRow.implicitWidth + 28
                        Component.onCompleted: value = target
                    }
                    implicitWidth: ocrPillW.value
                    clip: true
                    restRadius: Motion.shapeFull
                    pressedRadius: Motion.shapeMedium
                    color: ocrCard.problem ? Colors.error_container
                         : (ocrCard.working || ocrCard.finished) ? Colors.tertiary_container
                         : lib.ocrOpen ? Colors.secondary
                         : Colors.surface_container_high
                    contentColor: ocrCard.problem ? Colors.on_error_container
                                : (ocrCard.working || ocrCard.finished) ? Colors.on_tertiary_container
                                : lib.ocrOpen ? Colors.on_secondary
                                : Colors.on_surface_variant
                    Behavior on color { ColorFade { speed: "fast" } }
                    onClicked: lib.ocrOpen = !lib.ocrOpen

                    Row {
                        id: ocrPillRow
                        x: 14
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "document_scanner"
                            filled: lib.ocrOpen || ocrCard.working
                            size: 18
                            color: headerOcrPill.contentColor
                        }
                        SwapText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelLarge"
                            emphasized: true
                            color: headerOcrPill.contentColor
                            value: ocrCard.working && ocrCard.vol
                                 ? (ocrCard.stateLabel + " " + Math.round(ocrCard.frac * 100) + "%")
                                 : ocrCard.stateLabel
                        }
                    }
                }
            }

            // ---- Stage Body Host ----
            Item {
                id: stageBody
                anchors {
                    top: stageHeader.bottom
                    topMargin: 18
                    left: parent.left
                    right: parent.right
                    bottom: parent.bottom
                    leftMargin: 32
                    rightMargin: 32
                }

                // 1. HOME PAGE
                MangaHome {
                    id: homePage
                    anchors.fill: parent
                    visible: lib.series.length > 0 && lib.activeSeries === null && lib.currentPage === "home"
                    shown: lib.shown && visible
                    hero: lib.hero
                    readingList: lib.readingEntries
                    upNextList: lib.upNextEntries
                    selVol: lib.selVol
                    hoverVol: lib.hoverVol
                    onPickVolume: (vid, r, src) => lib.pick(vid, r, src)
                    onOpenSeries: ser => lib.openSeriesView(ser)
                    onContextMenuRequested: (v, s, a, pt) => ctxMenu.openAt(v, s, a, pt, false)
                    onVolumeHoverChanged: (vid, h) => lib._handleHover(vid, h)
                }

                // 2. SERIES LIBRARY GRID
                Flickable {
                    id: seriesFlick
                    anchors.fill: parent
                    visible: lib.series.length > 0 && lib.activeSeries === null && lib.currentPage === "series"
                    contentWidth: width
                    contentHeight: seriesFlow.implicitHeight + 48
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    property int hoverSeriesId: -1

                    Flow {
                        id: seriesFlow
                        width: seriesFlick.width
                        spacing: 22
                        readonly property int cols: Math.max(3, Math.floor((width + spacing) / 220))
                        readonly property real cardW: Math.floor((width - spacing * (cols - 1)) / cols)

                        Repeater {
                            model: lib.series
                            MangaSeriesCard {
                                required property var modelData
                                required property int index
                                width: seriesFlow.cardW
                                series: modelData
                                dimSibling: seriesFlick.hoverSeriesId >= 0
                                staggerIndex: index
                                shown: lib.shown && seriesFlick.visible
                                onClicked: ser => lib.openSeriesView(ser)
                                onHoverChanged: (sid, h) => {
                                    if (h) seriesFlick.hoverSeriesId = sid;
                                    else if (seriesFlick.hoverSeriesId === sid) seriesFlick.hoverSeriesId = -1;
                                }
                            }
                        }
                    }
                }

                // 3. READING TAB (In progress + Up next)
                Flickable {
                    id: readingFlick
                    anchors.fill: parent
                    visible: lib.series.length > 0 && lib.activeSeries === null && lib.currentPage === "reading"
                    contentWidth: width
                    contentHeight: readingGrid.implicitHeight + 48
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    StyledText {
                        anchors.centerIn: parent
                        visible: lib.readingAndNextEntries.length === 0
                        role: "bodyLarge"
                        color: Colors.on_surface_variant
                        text: "Nothing in progress"
                    }

                    Flow {
                        id: readingGrid
                        width: readingFlick.width
                        spacing: 20
                        readonly property int cols: Math.max(3, Math.floor((width + spacing) / 210))
                        readonly property real cardW: Math.floor((width - spacing * (cols - 1)) / cols)

                        Repeater {
                            model: lib.readingAndNextEntries
                            MangaCoverCard {
                                required property var modelData
                                required property int index
                                width: readingGrid.cardW
                                vol: modelData.v
                                series: modelData.s
                                showSeriesTitle: true
                                isNext: lib.nextSet[modelData.v.id] === true
                                isCurrent: lib.hero !== null && lib.hero.vol.id === modelData.v.id
                                focused: lib.selVol === modelData.v.id
                                dimSibling: lib.hoverVol >= 0 || lib.selVol >= 0
                                staggerIndex: index
                                shown: lib.shown && readingFlick.visible
                                onActivated: (vid, r, src) => lib.pick(vid, r, src)
                                onContextMenuRequested: (v, s, a, pt) => ctxMenu.openAt(v, s, a, pt, false)
                                onHoverChanged: (vid, h) => lib._handleHover(vid, h)
                            }
                        }
                    }
                }

                // 4. FINISHED TAB
                Flickable {
                    id: finishedFlick
                    anchors.fill: parent
                    visible: lib.series.length > 0 && lib.activeSeries === null && lib.currentPage === "finished"
                    contentWidth: width
                    contentHeight: finishedGrid.implicitHeight + 48
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    StyledText {
                        anchors.centerIn: parent
                        visible: lib.finishedEntries.length === 0
                        role: "bodyLarge"
                        color: Colors.on_surface_variant
                        text: "Nothing finished yet"
                    }

                    Flow {
                        id: finishedGrid
                        width: finishedFlick.width
                        spacing: 20
                        readonly property int cols: Math.max(3, Math.floor((width + spacing) / 210))
                        readonly property real cardW: Math.floor((width - spacing * (cols - 1)) / cols)

                        Repeater {
                            model: lib.finishedEntries
                            MangaCoverCard {
                                required property var modelData
                                required property int index
                                width: finishedGrid.cardW
                                vol: modelData.v
                                series: modelData.s
                                showSeriesTitle: true
                                isNext: false
                                isCurrent: false
                                focused: lib.selVol === modelData.v.id
                                dimSibling: lib.hoverVol >= 0 || lib.selVol >= 0
                                staggerIndex: index
                                shown: lib.shown && finishedFlick.visible
                                onActivated: (vid, r, src) => lib.pick(vid, r, src)
                                onContextMenuRequested: (v, s, a, pt) => ctxMenu.openAt(v, s, a, pt, false)
                                onHoverChanged: (vid, h) => lib._handleHover(vid, h)
                            }
                        }
                    }
                }

                // 5. SERIES DETAIL PAGE
                MangaSeriesDetail {
                    id: detailPage
                    anchors.fill: parent
                    visible: lib.activeSeries !== null
                    shown: lib.shown && visible
                    series: lib.activeSeries
                    currentHeroVolId: lib.hero ? lib.hero.vol.id : -1
                    selVol: lib.selVol
                    hoverVol: lib.hoverVol
                    onBackRequested: { lib.activeSeriesId = -1; lib.selVol = -1; }
                    onPickVolume: (vid, r, src) => lib.pick(vid, r, src)
                    onContextMenuRequested: (v, s, a, pt) => ctxMenu.openAt(v, s, a, pt, true)
                    onVolumeHoverChanged: (vid, h) => lib._handleHover(vid, h)
                }

                // EMPTY / LOADING STATE
                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 14
                    visible: lib.series.length === 0

                    LoadingIndicator {
                        Layout.alignment: Qt.AlignHCenter
                        visible: Manga.ready && !Manga.libraryLoaded
                    }
                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        role: "titleMedium"
                        color: Colors.on_surface_variant
                        text: Manga.missing ? "The manga helper is not installed: run reader/install.sh"
                            : Manga.libraryLoaded ? "No manga found in the library folders"
                            : "Loading library"
                    }
                }
            }
        }
    }

    // =========================================================================
    // OCR Popover (anchored top-right under header pill)
    // =========================================================================
    MouseArea {
        anchors.fill: parent
        visible: lib.ocrOpen
        z: 30
        onClicked: lib.ocrOpen = false
        onWheel: w => w.accepted = true
    }
    Item {
        id: ocrPop
        anchors {
            right: parent.right
            top: parent.top
            rightMargin: 46
            topMargin: 92
        }
        width: Math.min(460, lib.width - 64)
        height: ocrCard.implicitHeight
        z: 35

        SpringValue {
            id: ocrPopT
            target: lib.ocrOpen ? 1.0 : 0.0
            stiffness: 520
            ratio: 0.78
            epsilon: 0.004
            Component.onCompleted: value = 0
        }
        opacity: ocrPopT.value
        scale: 0.94 + ocrPopT.value * 0.06
        visible: ocrPopT.value > 0.01
        transformOrigin: Item.TopRight

        Elevation {
            anchors.fill: ocrCard
            radius: ocrCard.radius
            level: 3
        }
        MangaOcrCard {
            id: ocrCard
            anchors.fill: parent
            shown: lib.ocrOpen
            MouseArea {
                anchors.fill: parent
                z: -1
                onWheel: w => w.accepted = true
            }
        }
    }

    // =========================================================================
    // Android 16 Grouped Context Menu (z: 40)
    // =========================================================================
    MangaContextMenu {
        id: ctxMenu
        anchors.fill: parent
        z: 40
        onReadRequested: v => {
            if (!v) return;
            lib.pick(v.id, Qt.rect(lib.width * 0.42, lib.height * 0.35, 160, 228), Manga.cover(v.cover));
        }
        onViewSeriesRequested: s => lib.openSeriesView(s)
    }

    // =========================================================================
    // Keyboard Navigation (called by MangaReader)
    // =========================================================================
    readonly property var _pageOrder: ["home", "series", "reading", "finished"]

    function _activeVolumeList() {
        if (activeSeries !== null)
            return activeSeries.volumes.map(v => ({ v: v, s: activeSeries }));
        if (currentPage === "home")
            return readingEntries.concat(upNextEntries);
        if (currentPage === "reading")
            return readingAndNextEntries;
        if (currentPage === "finished")
            return finishedEntries;
        return [];
    }

    function key(ev) {
        if (ev.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return false;
        const k = ev.key;

        if (k === Qt.Key_BracketLeft) {
            railExpanded = !railExpanded;
            return true;
        }
        if (k === Qt.Key_Backspace && activeSeriesId >= 0) {
            activeSeriesId = -1;
            selVol = -1;
            return true;
        }
        if (k === Qt.Key_Tab || k === Qt.Key_Backtab) {
            const idx = Math.max(0, _pageOrder.indexOf(currentPage));
            const next = (idx + (k === Qt.Key_Backtab ? -1 : 1) + _pageOrder.length) % _pageOrder.length;
            openPage(_pageOrder[next]);
            return true;
        }
        if (k >= Qt.Key_1 && k <= Qt.Key_4) {
            openPage(_pageOrder[k - Qt.Key_1]);
            return true;
        }
        if (k === Qt.Key_C) {
            continueHero();
            return true;
        }

        // Volume list keyboard stepping on Home / Reading / Finished / Series Detail
        const list = _activeVolumeList();
        if (list.length > 0) {
            const cur = list.findIndex(e => e.v.id === selVol);
            let step = 0;
            if (k === Qt.Key_H || k === Qt.Key_Left) step = -1;
            else if (k === Qt.Key_L || k === Qt.Key_Right) step = 1;
            else if (k === Qt.Key_K || k === Qt.Key_Up) step = -4;
            else if (k === Qt.Key_J || k === Qt.Key_Down) step = 4;

            if (step !== 0) {
                if (cur < 0)
                    selVol = list[0].v.id;
                else
                    selVol = list[Math.max(0, Math.min(list.length - 1, cur + step))].v.id;
                focusVol = selVol;
                return true;
            }
            if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space || k === Qt.Key_O) {
                const pickEntry = cur >= 0 ? list[cur] : null;
                if (pickEntry)
                    lib.pick(pickEntry.v.id, Qt.rect(lib.width * 0.42, lib.height * 0.35, 160, 228), Manga.cover(pickEntry.v.cover));
                else
                    continueHero();
                return true;
            }
        }
        return false;
    }
}
