pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Pick what to read, laid out like the Spotify player's Library page (Modules/SpotifyLibrary.qml): a head row
// (title, reading time, the page text recognition chip, Continue), section pills (Reading, All, Finished, Recent),
// then one grid of volume covers, each a fat rounded rectangle with the series and the volume under it. A cover
// opens the volume. Every cover wears the same shape; hover only lifts it and lays the state layer on it.
// The backdrop behind it (the reader's) follows the cover under the pointer through focusVol / focusTurn.
//
// Keys (key(), called by the reader): Tab / Shift+Tab or 1-4 switch section, arrows or hjkl move (0 / $ / g / G
// jump), Enter / Space / O opens, C continues, R resets the picked volume's progress (twice: arm, confirm).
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
    // what Continue opens: the volume read last, otherwise the first one of the first series
    readonly property var hero: {
        if (latest)
            return { series: latest.series, vol: latest.vol, resume: true };
        if (series.length > 0 && series[0].volumes.length > 0)
            return { series: series[0], vol: series[0].volumes[0], resume: false };
        return null;
    }
    property int hoverVol: -1
    // the volume picked with the keys (-1 = none) and its place in the grid
    property int selVol: -1
    property int selIndex: -1
    onSelVolChanged: selIndex = indexOf(selVol)
    // the volume whose reset button asks "Reset?" (-1 = none); Esc or 4 s turns it back
    property int armedVol: -1
    // the text recognition card is open under its chip
    property bool ocrOpen: false
    // Esc: undo the smallest thing first
    function disarm() {
        if (ocrOpen) {
            ocrOpen = false;
            return true;
        }
        if (armedVol < 0)
            return false;
        armedVol = -1;
        return true;
    }
    onHoverVolChanged: if (hoverVol >= 0) { focusVol = hoverVol; focusTurn += 1; }
    onHeroChanged: if (hoverVol < 0 && hero) focusVol = hero.vol.id
    onShownChanged: {
        if (shown) {
            hoverVol = -1;
            selVol = -1;
            armedVol = -1;
            ocrOpen = false;
            if (hero)
                focusVol = hero.vol.id;
        }
        sync();
    }

    readonly property var sections: [
        { key: "reading", label: "Reading", icon: "auto_stories", unit: "to read", empty: "Nothing in progress" },
        { key: "all", label: "All", icon: "library_books", unit: "volumes", empty: "No manga found in the library folders" },
        { key: "finished", label: "Finished", icon: "task_alt", unit: "finished", empty: "Nothing finished yet" },
        { key: "recent", label: "Recent", icon: "history", unit: "recent", empty: "Nothing read lately" }
    ]
    property int sectionIndex: 0
    readonly property string section: sections[sectionIndex].key
    function setSection(i) {
        sectionIndex = (i + sections.length) % sections.length;
    }
    onSectionChanged: {
        selVol = -1;
        sync();
        grid.contentY = grid.originY;
    }

    function pct(v) { return v.finished ? 1 : v.started && v.pages > 0 ? Math.min(1, (v.max + 1) / v.pages) : 0; }
    // the first volume not started that comes after the last finished one
    function nextId(s) {
        let last = -1;
        s.volumes.forEach((v, i) => { if (v.finished || v.started) last = i; });
        for (let i = last + 1; i < s.volumes.length; i++)
            if (!s.volumes[i].started)
                return s.volumes[i].id;
        return -1;
    }
    // every volume by id ({v, s}), and the volumes to read next
    readonly property var volMap: {
        const m = {};
        for (const s of series)
            for (const v of s.volumes)
                m[v.id] = { v: v, s: s };
        return m;
    }
    readonly property var nextSet: {
        const m = {};
        for (const s of series) {
            const n = nextId(s);
            if (n >= 0)
                m[n] = true;
        }
        return m;
    }

    // the volume ids a section lists, in order
    function idsFor(sec) {
        const all = [];
        for (const s of series)
            for (const v of s.volumes)
                all.push(v);
        const recent = (a, b) => b.updated - a.updated;
        if (sec === "all")
            return all.map(v => v.id);
        if (sec === "finished")
            return all.filter(v => v.finished).sort(recent).map(v => v.id);
        if (sec === "recent")
            return all.filter(v => (v.started || v.finished) && v.updated > 0).sort(recent).slice(0, 48).map(v => v.id);
        // reading: the volumes in progress, latest first, then the next one of every series you have begun
        const prog = all.filter(v => v.started && !v.finished).sort(recent).map(v => v.id);
        const next = series.filter(s => s.volumes.some(v => v.started || v.finished))
            .map(s => ({ id: nextId(s), t: Math.max(...s.volumes.map(v => v.updated)) }))
            .filter(o => o.id >= 0 && !prog.includes(o.id))
            .sort((a, b) => b.t - a.t)
            .map(o => o.id);
        return prog.concat(next);
    }

    // ---- data: Manga.series -> one ListModel of volume ids ----
    // the cells read their volume from volMap by id, so new progress changes them in place; only a different
    // list (another section, a new order) rebuilds the grid
    ListModel { id: listModel }
    property bool _picked: false
    function sync() {
        if (!_picked && series.length > 0) {
            // the first time: Reading if there is anything to read on, else everything
            _picked = true;
            if (idsFor("reading").length === 0 && sectionIndex === 0) {
                sectionIndex = 1;
                return;     // onSectionChanged syncs
            }
        }
        const ids = idsFor(section);
        let same = ids.length === listModel.count;
        for (let i = 0; same && i < ids.length; i++)
            same = listModel.get(i).vid === ids[i];
        if (same)
            return;
        listModel.clear();
        for (const id of ids)
            listModel.append({ vid: id });
        selIndex = indexOf(selVol);
        if (selIndex < 0)
            selVol = -1;
    }
    onSeriesChanged: sync()
    function indexOf(id) {
        if (id < 0)
            return -1;
        for (let i = 0; i < listModel.count; i++)
            if (listModel.get(i).vid === id)
                return i;
        return -1;
    }

    MouseArea { anchors.fill: parent }

    // the pointer really moved (not the grid scrolling under it): the keyboard pick hides
    HoverHandler {
        property point last: Qt.point(-1, -1)
        onPointChanged: {
            const p = point.position;
            if (Math.abs(p.x - last.x) + Math.abs(p.y - last.y) > 2)
                lib.selVol = -1;
            last = p;
        }
    }

    Item {
        id: page
        anchors.fill: parent
        anchors.leftMargin: Math.max(48, lib.width * 0.07)
        anchors.rightMargin: Math.max(48, lib.width * 0.06)
        anchors.topMargin: 48
        anchors.bottomMargin: 24

        // ================================================================ head row
        RowLayout {
            id: topBar
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 48
            spacing: 12
            Appear { shown: lib.shown; from: 0.97; frameSpring: true }

            StyledText {
                role: "displaySmall"
                emphasized: true
                preset: "hero"
                text: "Manga"
                Layout.fillWidth: true
            }
            Rectangle {
                implicitHeight: 40
                implicitWidth: statsLabel.implicitWidth + 32
                radius: Motion.shapeFull
                color: Colors.secondary_container
                StyledText {
                    id: statsLabel
                    anchors.centerIn: parent
                    role: "labelLarge"
                    emphasized: true
                    preset: "badge"
                    color: Colors.on_secondary_container
                    text: "Today " + Manga.fmtTime(Manga.stats.today.secs) + "   ·   Week " + Manga.fmtTime(Manga.stats.week.secs)
                }
            }
            // where the page text recognition stands; opens its card
            Clickable {
                id: ocrChip
                implicitHeight: 40
                SpringValue {
                    id: ocrChipW
                    stiffness: 800
                    ratio: 0.6
                    target: ocrRow.implicitWidth + 32
                }
                implicitWidth: ocrChipW.value
                clip: true
                restRadius: height / 2
                pressedRadius: Motion.shapeMedium
                color: ocrCard.problem ? Colors.error_container : ocrCard.working || ocrCard.finished ? Colors.tertiary_container
                    : lib.ocrOpen ? Colors.secondary : Colors.secondary_container
                contentColor: ocrCard.problem ? Colors.on_error_container : ocrCard.working || ocrCard.finished ? Colors.on_tertiary_container
                    : lib.ocrOpen ? Colors.on_secondary : Colors.on_secondary_container
                Behavior on color { ColorFade {} }
                onClicked: lib.ocrOpen = !lib.ocrOpen
                Row {
                    id: ocrRow
                    x: 16
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "document_scanner"
                        filled: lib.ocrOpen
                        size: 20
                        color: ocrChip.contentColor
                    }
                    SwapText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        emphasized: true
                        color: ocrChip.contentColor
                        value: ocrCard.working && ocrCard.vol ? ocrCard.stateLabel + "  " + Math.round(ocrCard.frac * 100) + "%" : ocrCard.stateLabel
                    }
                }
            }
            IconButton {
                icon: "refresh"
                onClicked: Manga.request({ op: "rescan" })
                Tooltip { text: "Rescan library"; below: true }
            }
            IconButton {
                icon: "close"
                onClicked: lib.closeRequested()
                Tooltip { text: "Close"; keys: "Esc"; below: true }
            }
            KeyCap { text: "Esc" }
        }

        // ================================================================ continue reading hero banner
        Item {
            id: heroBanner
            visible: lib.hero !== null
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: topBar.bottom
            anchors.topMargin: visible ? 18 : 0
            height: visible ? 176 : 0

            Appear { shown: lib.shown && heroBanner.visible; delay: 30; from: 0.97; frameSpring: true }

            SpringValue {
                id: heroCoverScale
                stiffness: 340
                ratio: 0.80
                epsilon: 0.001
                target: heroMouse.containsMouse || heroContBtn.hovered ? 1.06 : 1.0
            }
            SpringValue {
                id: heroCoverTilt
                stiffness: 340
                ratio: 0.80
                epsilon: 0.05
                target: heroMouse.containsMouse || heroContBtn.hovered ? 0 : -2.2
            }

            Elevation {
                anchors.fill: heroSurface
                radius: heroSurface.radius
                level: heroMouse.containsMouse || heroContBtn.hovered ? 3 : 2
            }

            ClippingRectangle {
                id: heroSurface
                anchors.fill: parent
                radius: Motion.shapeExtraLargeIncreased
                color: Colors.surface_container_high

                // Blurred cover wash + flat surface scrim (zero gradients)
                Image {
                    id: heroBgImg
                    anchors.fill: parent
                    source: lib.hero ? Manga.cover(lib.hero.vol.cover) : ""
                    sourceSize.width: 320
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: false
                }
                MultiEffect {
                    anchors.fill: parent
                    source: heroBgImg
                    visible: heroBgImg.status === Image.Ready
                    blurEnabled: true
                    blur: 0.72
                    blurMax: 48
                    autoPaddingEnabled: false
                }
                Rectangle {
                    anchors.fill: parent
                    color: Qt.alpha(Colors.surface_container, 0.68)
                }

                MouseArea {
                    id: heroMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: lib.continueHero()
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 22

                    // Elevated tilted cover
                    Item {
                        id: heroCoverSlot
                        Layout.preferredWidth: 100
                        Layout.fillHeight: true

                        Item {
                            anchors.fill: parent
                            scale: heroCoverScale.value
                            rotation: heroCoverTilt.value

                            Elevation {
                                anchors.fill: parent
                                radius: Motion.shapeLarge
                                level: 3
                            }
                            ClippingRectangle {
                                anchors.fill: parent
                                radius: Motion.shapeLarge
                                color: Colors.surface_container_highest
                                Image {
                                    anchors.fill: parent
                                    source: lib.hero ? Manga.cover(lib.hero.vol.cover) : ""
                                    sourceSize.width: 240
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                }
                            }
                        }
                    }

                    // Editorial metadata + wavy progress
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 8

                        Row {
                            spacing: 8
                            ShapeBadge {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 28
                                height: 28
                                shapeRest: "cookie9"
                                shapeActive: "sunny"
                                active: heroMouse.containsMouse || heroContBtn.hovered
                                spinning: lib.shown && (heroMouse.containsMouse || heroContBtn.hovered)
                                color: Colors.primary
                                Icon {
                                    anchors.centerIn: parent
                                    name: "auto_stories"
                                    filled: true
                                    size: 15
                                    color: Colors.on_primary
                                }
                            }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                implicitWidth: heroEyebrow.implicitWidth + 20
                                implicitHeight: 26
                                radius: Motion.shapeFull
                                color: Colors.primary_container
                                StyledText {
                                    id: heroEyebrow
                                    anchors.centerIn: parent
                                    role: "labelMedium"
                                    emphasized: true
                                    preset: "eyebrow"
                                    color: Colors.on_primary_container
                                    text: lib.hero && lib.hero.resume ? "CONTINUE" : "UP NEXT"
                                }
                            }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: lib.hero && lib.hero.vol && lib.hero.vol.title !== ""
                                implicitWidth: heroVolPill.implicitWidth + 20
                                implicitHeight: 26
                                radius: Motion.shapeFull
                                color: Colors.secondary_container
                                StyledText {
                                    id: heroVolPill
                                    anchors.centerIn: parent
                                    role: "labelMedium"
                                    emphasized: true
                                    jp: true
                                    color: Colors.on_secondary_container
                                    text: lib.hero ? lib.hero.vol.title : ""
                                }
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            role: "headlineMedium"
                            emphasized: true
                            jp: true
                            elide: Text.ElideRight
                            color: Colors.on_surface
                            text: lib.hero ? lib.hero.series.title : ""
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 14
                            WavyProgress {
                                Layout.fillWidth: true
                                Layout.maximumWidth: 340
                                implicitHeight: 10
                                thickness: 5
                                amplitude: 1.8
                                wavelength: 20
                                value: lib.hero ? lib.pct(lib.hero.vol) : 0
                                activeColor: Colors.primary
                                trackColor: Qt.alpha(Colors.on_surface, 0.18)
                            }
                            StyledText {
                                role: "labelLarge"
                                emphasized: true
                                preset: "badge"
                                color: Colors.on_surface_variant
                                text: !lib.hero ? "" : lib.hero.vol.started
                                    ? "Page " + (lib.hero.vol.page + 1) + " of " + lib.hero.vol.pages + "  ·  " + Math.round(lib.pct(lib.hero.vol) * 100) + "%"
                                    : lib.hero.vol.pages + " pages"
                            }
                        }
                    }

                    // Primary Continue CTA
                    Row {
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 8
                        Button {
                            id: heroContBtn
                            text: lib.hero && lib.hero.resume ? "Continue" : "Start"
                            icon: "play_arrow"
                            onClicked: lib.continueHero()
                        }
                        KeyCap {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "C"
                        }
                    }
                }
            }
        }

        // ================================================================ section pills
        Item {
            id: head
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: heroBanner.visible ? heroBanner.bottom : topBar.bottom
            anchors.topMargin: 18
            height: 48

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Appear { shown: lib.shown; delay: 60; frameSpring: true }
                Repeater {
                    model: lib.sections
                    ConnectedButton {
                        required property var modelData
                        required property int index
                        implicitHeight: 40
                        position: index === 0 ? "first" : index === lib.sections.length - 1 ? "last" : "middle"
                        selected: lib.sectionIndex === index
                        showCheck: false
                        iconFilled: selected
                        icon: modelData.icon
                        text: modelData.label
                        key: String(index + 1)
                        wheelEnabled: true
                        onScrolled: w => {
                            const d = w.angleDelta.y !== 0 ? w.angleDelta.y : -w.angleDelta.x;
                            if (Math.abs(d) >= 60)
                                lib.setSection(lib.sectionIndex + (d < 0 ? 1 : -1));
                        }
                        onClicked: lib.sectionIndex = index
                    }
                }
            }

            // how many there are in the section
            Row {
                anchors.right: parent.right
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                opacity: listModel.count > 0 ? 1 : 0
                Behavior on opacity { Fade {} }
                RollingDigits {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleMedium"
                    preset: "clock"
                    color: Colors.on_surface
                    text: String(listModel.count)
                }
                SwapText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    color: Colors.on_surface_variant
                    value: lib.sections[lib.sectionIndex].unit
                }
            }
        }

        // ================================================================ covers
        Item {
            id: body
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: head.bottom
            anchors.topMargin: 16
            anchors.bottom: parent.bottom

            StyledText {
                anchors.centerIn: parent
                visible: lib.series.length > 0 && listModel.count === 0
                role: "bodyLarge"
                color: Colors.on_surface_variant
                text: lib.sections[lib.sectionIndex].empty
            }

            GridView {
                id: grid
                anchors.fill: parent
                anchors.leftMargin: -12
                anchors.rightMargin: -12
                model: listModel
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                highlightFollowsCurrentItem: false
                currentIndex: lib.selIndex
                readonly property int cols: Math.max(3, Math.floor(width / 200))
                cellWidth: Math.floor(width / cols)
                readonly property real coverW: cellWidth - 24
                readonly property real coverH: Math.round(coverW * 1.42)
                cellHeight: coverH + 24 + 54

                // keep the picked cover in view, on a spring
                SpringValue {
                    id: sy
                    stiffness: 380
                    ratio: 0.9
                    epsilon: 0.3
                    onValueChanged: if (moving) grid.contentY = value
                }
                onMovementStarted: sy.jump(contentY)
                function reveal(i) {
                    const top = Math.floor(i / cols) * cellHeight;
                    let to = sy.moving ? sy.target : contentY;
                    if (top < to)
                        to = top;
                    else if (top + cellHeight > to + height)
                        to = top + cellHeight - height;
                    to = Math.max(originY, Math.min(to, originY + Math.max(0, contentHeight - height)));
                    if (!sy.moving)
                        sy.jump(contentY);
                    sy.target = to;
                }

                delegate: Item {
                    id: cell
                    required property int index
                    required property int vid
                    readonly property var entry: lib.volMap[vid] || null
                    readonly property var vol: entry ? entry.v : null
                    readonly property var ser: entry ? entry.s : null
                    readonly property bool fin: !!vol && vol.finished
                    readonly property bool prog: !!vol && vol.started && !vol.finished
                    readonly property bool isNext: lib.nextSet[vid] === true
                    // the volume Continue opens
                    readonly property bool isCurrent: lib.hero !== null && lib.hero.vol.id === vid
                    readonly property bool focused: lib.selIndex === index
                    readonly property bool lit: hit.containsMouse || resetBtn.hovered || openBtn.hovered
                    width: grid.cellWidth
                    height: grid.cellHeight
                    z: lit || focused ? 2 : 0

                    onLitChanged: {
                        if (lit)
                            lib.hoverVol = vid;
                        else if (lib.hoverVol === vid)
                            lib.hoverVol = -1;
                    }
                    Component.onDestruction: if (lib.hoverVol === vid) lib.hoverVol = -1
                    function activate() {
                        const p = cover.mapToItem(lib, 0, 0);
                        lib.pick(vid, Qt.rect(p.x, p.y, cover.width, cover.height), coverImg.source);
                    }
                    function resetKey() { resetBtn.trigger(); }

                    Item {
                        id: card
                        anchors.fill: parent
                        anchors.margins: 12
                        Appear { shown: lib.shown; delay: Math.min(cell.index, 16) * 20; lift: 10; frameSpring: true }

                        Item {
                            id: cardBody
                            anchors.fill: parent
                            readonly property bool someoneActive: lib.hoverVol >= 0 || lib.selVol >= 0
                            opacity: someoneActive && !cell.lit && !cell.focused ? 0.84 : 1.0
                            Behavior on opacity { Fade {} }

                            Item {
                                id: coverBox
                                width: parent.width
                                height: grid.coverH
                                SpringValue {
                                    id: coverS
                                    stiffness: 700
                                    ratio: 0.72
                                    epsilon: 0.0005
                                    target: hit.pressed ? 0.96 : 1.0
                                }
                                SpringValue {
                                    id: artS
                                    stiffness: 360
                                    ratio: 0.82
                                    epsilon: 0.001
                                    target: cell.lit || cell.focused ? 1.07 : 1.0
                                }
                                SpringValue {
                                    id: coverR
                                    stiffness: 460
                                    ratio: 0.82
                                    epsilon: 0.1
                                    target: hit.pressed ? Motion.shapeMedium
                                        : (cell.lit || cell.focused) ? Motion.shapeExtraLargeIncreased
                                        : Motion.shapeLargeIncreased
                                }
                                scale: coverS.value

                                Elevation {
                                    anchors.fill: cover
                                    radius: coverR.value
                                    level: cell.lit || cell.focused ? 3 : 1
                                }

                                // morphing full-bleed cover container
                                ClippingRectangle {
                                    id: cover
                                    anchors.fill: parent
                                    radius: coverR.value
                                    color: Colors.surface_container_high
                                    Image {
                                        id: coverImg
                                        anchors.fill: parent
                                        source: cell.vol ? Manga.cover(cell.vol.cover) : ""
                                        fillMode: Image.PreserveAspectCrop
                                        asynchronous: true
                                        scale: artS.value
                                        opacity: cell.fin ? 0.65 : 1
                                        Behavior on opacity { Fade {} }
                                    }
                                    // reading progress along the bottom
                                    SpringValue {
                                        id: barW
                                        stiffness: 380
                                        ratio: 0.8
                                        target: cell.vol ? lib.pct(cell.vol) : 0
                                    }
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.bottom: parent.bottom
                                        height: 6
                                        width: parent.width * barW.value
                                        visible: cell.prog
                                        color: Colors.tertiary
                                    }
                                    // the state layer: 8 % hovered, 10 % focused or pressed
                                    Rectangle {
                                        anchors.fill: parent
                                        color: Colors.on_surface
                                        opacity: hit.pressed ? Motion.statePressed : cell.focused ? Motion.stateFocus
                                            : cell.lit ? Motion.stateHover : 0
                                        visible: opacity > 0.001
                                        Behavior on opacity { Fade {} }
                                    }
                                }

                                // finished: solid tertiary clover4 medallion
                                ShapeBadge {
                                    anchors { top: parent.top; right: parent.right; margins: 8 }
                                    width: 34
                                    height: 34
                                    badgeScale: cell.fin ? 1 : 0
                                    visible: badgeScale > 0.02
                                    shapeRest: "clover4"
                                    shapeActive: "sunny"
                                    active: cell.lit || cell.focused
                                    spinning: lib.shown && (cell.lit || cell.focused)
                                    color: Colors.tertiary
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "check"
                                        size: 18
                                        color: Colors.on_tertiary
                                    }
                                }
                                // in progress: the share on a wavy ring, on a paired secondary_container disc
                                Rectangle {
                                    anchors { top: parent.top; right: parent.right; margins: 8 }
                                    width: 42
                                    height: 42
                                    radius: width / 2
                                    color: Colors.secondary_container
                                    opacity: cell.prog ? 1 : 0
                                    visible: opacity > 0.01
                                    Behavior on opacity { Fade {} }
                                    WavyRing {
                                        anchors.centerIn: parent
                                        width: 34
                                        height: 34
                                        thickness: 4
                                        amplitude: 1.2
                                        waves: 8
                                        gap: 20
                                        value: cell.vol ? lib.pct(cell.vol) : 0
                                    }
                                }
                                // the volume to read next: solid primary cookie9 medallion
                                ShapeBadge {
                                    anchors { top: parent.top; left: parent.left; margins: 8 }
                                    width: 42
                                    height: 42
                                    badgeScale: cell.isNext ? 1 : 0
                                    visible: badgeScale > 0.02
                                    shapeRest: "cookie9"
                                    shapeActive: "sunny"
                                    active: cell.lit || cell.focused
                                    spinning: lib.shown && (cell.lit || cell.focused)
                                    color: Colors.primary
                                    StyledText {
                                        anchors.centerIn: parent
                                        role: "labelSmall"
                                        emphasized: true
                                        preset: "badge"
                                        color: Colors.on_primary
                                        text: "NEXT"
                                    }
                                }
                            }

                            MouseArea {
                                id: hit
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: cell.activate()
                            }

                            // reset this volume's page progress: the first click arms it, the second confirms
                            Clickable {
                                id: resetBtn
                                readonly property bool armed: lib.armedVol === cell.vid
                                readonly property bool want: (cell.lit || cell.focused) && (cell.prog || cell.fin)
                                x: 8
                                y: coverBox.height - height - (cell.prog ? 14 : 8)
                                height: 40
                                SpringValue {
                                    id: resetW
                                    stiffness: 800
                                    ratio: 0.6
                                    target: resetBtn.armed ? resetLabel.implicitWidth + resetCap.implicitWidth + 56 : 40
                                }
                                width: resetW.value
                                restRadius: height / 2
                                pressedRadius: Motion.shapeMedium
                                color: armed ? Colors.error_container : Colors.secondary_container
                                contentColor: armed ? Colors.on_error_container : Colors.on_secondary_container
                                opacity: want ? 1 : 0
                                SpringValue {
                                    id: resetS
                                    stiffness: 800
                                    ratio: 0.6
                                    target: resetBtn.want ? 1 : 0.6
                                }
                                scale: resetS.value
                                visible: opacity > 0.01
                                clip: true
                                Behavior on opacity { Fade {} }
                                onWantChanged: if (!want && armed) lib.armedVol = -1
                                function trigger() {
                                    if (!armed) {
                                        lib.armedVol = cell.vid;
                                        disarmT.restart();
                                        return;
                                    }
                                    lib.armedVol = -1;
                                    const id = cell.vid;
                                    const r = Manga.reader;
                                    if (r && r.vol && r.vol.vol === id) {
                                        r.furthest = 0;
                                        r.page = 0;
                                    }
                                    Manga.request({ op: "progress", vol: id, page: 0, reset: true }, () => Manga.refreshLibrary());
                                }
                                onClicked: trigger()
                                Timer { id: disarmT; interval: 4000; running: resetBtn.armed; onTriggered: if (resetBtn.armed) lib.armedVol = -1 }
                                Icon {
                                    x: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "restart_alt"
                                    size: 20
                                    color: resetBtn.contentColor
                                }
                                StyledText {
                                    id: resetLabel
                                    x: 36
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelLarge"
                                    emphasized: true
                                    preset: "badge"
                                    color: resetBtn.contentColor
                                    text: "Reset?"
                                    opacity: resetBtn.armed ? 1 : 0
                                    Behavior on opacity { Fade {} }
                                }
                                KeyCap {
                                    id: resetCap
                                    x: resetLabel.x + resetLabel.implicitWidth + 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "R"
                                    tint: resetBtn.contentColor
                                    opacity: resetBtn.armed ? 1 : 0
                                    Behavior on opacity { Fade {} }
                                }
                            }

                            // open it; stays on the volume Continue opens, as Spotify's play button stays on what plays
                            IconButton {
                                id: openBtn
                                readonly property bool showing: cell.lit || cell.focused || cell.isCurrent
                                x: coverBox.width - width - 8
                                y: coverBox.height - height - (cell.prog ? 14 : 8)
                                size: "s"
                                icon: cell.isCurrent ? "auto_stories" : "play_arrow"
                                color: Colors.primary
                                contentColor: Colors.on_primary
                                opacity: showing ? 1 : 0
                                SpringValue {
                                    id: openS
                                    stiffness: 800
                                    ratio: 0.6
                                    target: openBtn.showing ? 1 : 0.5
                                }
                                scale: openS.value
                                visible: opacity > 0.01
                                Behavior on opacity { Fade {} }
                                onClicked: cell.activate()
                                Tooltip { text: cell.isCurrent ? "Resume reading" : "Read volume" }
                            }

                            Column {
                                anchors.top: coverBox.bottom
                                anchors.topMargin: 10
                                width: parent.width
                                StyledText {
                                    width: parent.width
                                    role: "titleMedium"
                                    emphasized: true
                                    jp: true
                                    elide: Text.ElideRight
                                    color: cell.isCurrent ? Colors.primary : Colors.on_surface
                                    text: cell.ser ? cell.ser.title : ""
                                }
                                StyledText {
                                    width: parent.width
                                    role: "bodyMedium"
                                    jp: true
                                    elide: Text.ElideRight
                                    color: Colors.on_surface_variant
                                    text: !cell.vol ? "" : cell.vol.title + "  ·  " + (cell.fin ? "Read" : cell.prog ? "Page " + (cell.vol.page + 1)
                                        + " of " + cell.vol.pages : cell.vol.pages + " pages")
                                }
                            }
                        }
                    }
                }
            }
        }

        // ================================================================ text recognition card, under its chip
        MouseArea {
            anchors.fill: parent
            anchors.margins: -48
            visible: lib.ocrOpen
            onClicked: lib.ocrOpen = false
            onWheel: w => w.accepted = true
        }
        Item {
            id: ocrPop
            anchors.right: parent.right
            anchors.top: topBar.bottom
            anchors.topMargin: 8
            width: Math.min(480, page.width)
            height: ocrCard.implicitHeight
            z: 10
            opacity: lib.ocrOpen ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            Elevation {
                anchors.fill: ocrCard
                radius: ocrCard.radius
                level: 3
            }
            MangaOcrCard {
                id: ocrCard
                anchors.fill: parent
                shown: lib.ocrOpen
                // nothing below gets the pointer
                MouseArea {
                    anchors.fill: parent
                    z: -1
                    onWheel: w => w.accepted = true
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

    function select(i) {
        if (listModel.count === 0)
            return;
        i = Math.max(0, Math.min(listModel.count - 1, i));
        selVol = listModel.get(i).vid;
        grid.reveal(i);
    }
    // vim-style keys; true when the key was used
    function key(ev) {
        if (ev.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
            return false;
        const k = ev.key;
        if (k === Qt.Key_Tab || k === Qt.Key_Backtab) {
            setSection(sectionIndex + (k === Qt.Key_Backtab ? -1 : 1));
            return true;
        }
        if (k >= Qt.Key_1 && k <= Qt.Key_4) {
            setSection(k - Qt.Key_1);
            return true;
        }
        if (k === Qt.Key_C) {
            continueHero();
            return true;
        }
        const n = listModel.count;
        const cols = grid.cols;
        let to = -2;
        if (k === Qt.Key_H || k === Qt.Key_Left) to = selIndex - 1;
        else if (k === Qt.Key_L || k === Qt.Key_Right) to = selIndex + 1;
        else if (k === Qt.Key_J || k === Qt.Key_Down) to = selIndex + cols;
        else if (k === Qt.Key_K || k === Qt.Key_Up) to = selIndex - cols;
        else if (k === Qt.Key_0 || k === Qt.Key_Home) to = Math.floor(selIndex / cols) * cols;
        else if (k === Qt.Key_Dollar || k === Qt.Key_End) to = Math.min(n - 1, Math.floor(selIndex / cols) * cols + cols - 1);
        else if (k === Qt.Key_G) to = ev.modifiers & Qt.ShiftModifier ? n - 1 : 0;
        if (to !== -2) {
            if (n === 0)
                return true;
            // the first key only picks the starting cover: the hovered one, else the one Continue opens
            if (selIndex < 0) {
                const start = indexOf(hoverVol >= 0 ? hoverVol : hero ? hero.vol.id : -1);
                select(Math.max(0, start));
            } else {
                select(to);
            }
            return true;
        }
        if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space || k === Qt.Key_O) {
            const c = selIndex >= 0 ? grid.itemAtIndex(selIndex) : null;
            if (c)
                c.activate();
            else
                continueHero();
            return true;
        }
        if (k === Qt.Key_R && selIndex >= 0) {
            const c = grid.itemAtIndex(selIndex);
            if (c)
                c.resetKey();
            return true;
        }
        return false;
    }

    // C: the cover flies from the hero banner cover when visible, else from the grid
    function continueHero() {
        if (!hero)
            return;
        const i = indexOf(hero.vol.id);
        const c = i >= 0 ? grid.itemAtIndex(i) : null;
        if (c && c.y + c.height > grid.contentY && c.y < grid.contentY + grid.height) {
            c.activate();
            return;
        }
        const p = heroCoverSlot.mapToItem(lib, 0, 0);
        pick(hero.vol.id, Qt.rect(p.x, p.y, heroCoverSlot.width, heroCoverSlot.height), Manga.cover(hero.vol.cover));
    }
}
