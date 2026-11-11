pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Media shelf: a card on the right edge that opens when the pointer rests on the upper half of the
// right screen edge and closes a moment after it leaves. Lists everything the immersion tracker has seen (videos, books, manga).
Scope {
    id: root

    property bool open: false
    // cards built after the opening stagger (by scrolling) appear at rest
    property bool cardsSettled: false
    function _restage() {
        cardsSettled = false;
        settleTimer.restart();
    }
    onFilterChanged: _restage()
    onShowKeyChanged: _restage()
    Timer { id: settleTimer; interval: 600; onTriggered: root.cardsSettled = true }
    property bool pinned: false   // stays open when the pointer leaves
    property string filter: "all" // all | video (shown as Anime) | manga | book
    readonly property bool hovering: edgeHover.hovered || panelHover.hovered

    // overlays inside the panel: "" | "fix" (pick another AniList entry) | "connect"
    property string sheet: ""
    // the sheet that was last up: its contents stay while the card fades out, instead of emptying first
    property string lastSheet: ""
    property var target: null     // the series being fixed or acted on
    property string menu: ""      // "" | "card" | "account"
    // a show with several seasons/movies opens as its own shelf of parts
    property string showKey: ""
    readonly property var show: showKey === "" ? null : (Immersion.shelfList.find(s => s.key === showKey) || null)
    property real menuX: 0
    // the menu's rows in groups; unavailable ones are left out rather than greyed
    readonly property var menuGroups: {
        const g = menuShown === "card" ? [
            [{ id: "pin", text: targetPinned ? "Unpin" : "Pin", icon: "push_pin", on: pinKey !== "" }],
            [
                { id: "open", text: "Open on AniList", icon: "open_in_new", on: !!AniList.entryFor(alKey(target), alSeason(target)) && kindOf(target) !== "book" },
                { id: "fix", text: "Fix match…", icon: "edit", on: kindOf(target) !== "book" },
                { id: "unlink", text: "Unlink", icon: "link_off", on: kindOf(target) !== "book" }
            ],
            [{ id: "remove", text: "Remove from shelf", icon: "delete", on: pinKey !== "" }]
        ] : menuShown === "account" ? [
            [{ id: "sync", text: "Sync now", icon: "sync", on: true }],
            [{ id: "out", text: "Disconnect", icon: "logout", on: true }]
        ] : [];
        let n = 0;
        return g.map(x => x.filter(e => e.on).map(e => Object.assign({}, e, { n: n++ }))).filter(x => x.length > 0);
    }
    property real menuY: 0
    // the menu keeps its entries while the exit animation plays
    property string menuShown: ""
    onMenuChanged: {
        if (menu !== "")
            menuShown = menu;
        else if (open && !hovering)
            _leave();
    }
    onSheetChanged: {
        if (sheet !== "")
            lastSheet = sheet;
        else if (open && !hovering)
            _leave();
    }
    property string pinKey: ""
    property bool targetPinned: false
    // the card the menu was opened on, for "Remove from shelf"
    property var menuItem: null
    onOpenChanged: {
        if (open) {
            _restage();
            Immersion.rescanCovers();
        } else {
            sheet = "";
            menu = "";
            pinned = false;
            // a launch or Esc leaves the pointer near the edge: don't reopen until it has been away
            armed = false;
            if (!hovering)
                rearmTimer.restart();
        }
    }
    Connections {
        target: AniList
        function onConnectedChanged() {
            if (AniList.connected && root.sheet === "connect")
                root.sheet = "";
        }
    }
    // what a card stands for when it is acted on: a show card acts on the part it displays
    function partOf(s) {
        return s.parts ? (s.parts.find(p => p.key === s.matchKey && p.season === s.season) || s) : s;
    }
    function searchTerm(s) {
        return s.showName ? (s.partKind === "season" ? s.showName : s.showName + " " + s.name) : s.name;
    }
    // manga cards are matched by their reader series key, as "manga:<key>"
    function isManga(s) { return !!s && kindOf(s) === "manga"; }
    function alKey(s) { return isManga(s) ? AniList.mangaKey(String(s.key).replace(/^kavitaw:/, "")) : (s ? s.key : ""); }
    function alSeason(s) { return isManga(s) ? 1 : (s ? s.season : 1); }
    function alType(s) { return isManga(s) ? "MANGA" : "ANIME"; }
    function openFix(s) {
        target = s;
        menu = "";
        sheet = "fix";
        AniList.search(searchTerm(s), alType(s));
    }

    readonly property var items: Immersion.shelfList.filter(s => (filter === "all" || kindOf(s) === filter) && Immersion.onShelf(s.key, s.last))
    // inside a show, pinned parts lead (newest pin first); the rest keep their season/volume order
    readonly property var shown: show ? show.parts.filter(p => Immersion.onShelf(Immersion.partId(p), p.last)).map((p, i) => ({ p: p, i: i, r: Immersion.pins.indexOf(Immersion.partId(p)) }))
        .sort((a, b) => (b.r >= 0 ? 1 : 0) - (a.r >= 0 ? 1 : 0) || (a.r >= 0 ? a.r - b.r : a.i - b.i)).map(x => x.p) : items
    readonly property string showTitle: {
        if (!show)
            return "";
        if (show.kind !== "video")
            return show.name;
        const lead = show.parts.find(p => p.partKind === "season") || show.parts[0];
        return lead.title || show.name;
    }
    function partLabel(s) {
        return s.partKind === "season" ? "S" + s.season : s.partKind === "ova" ? "OVA" : s.partKind === "sp" ? "Specials" : "Movie";
    }
    function kindOf(s) { return s.kind === "book" ? "book" : s.kind === "manga" ? "manga" : "video"; }
    function detailOf(s) {
        const k = kindOf(s);
        const t = Immersion.fmt(s.minutes);
        if (k === "video") {
            const bits = [];
            const multi = s.partCount > 1;
            if (multi || (root.show && s.partKind !== "movie"))
                bits.push(partLabel(s));
            if (s.partKind === "movie")
                bits.push(multi ? "" : t, multi ? "" : "movie");
            else if (s.total > 0)
                bits.push("E" + s.watchedEp + " / " + s.total);
            else if (!multi)
                bits.push(s.episodes + (s.episodes === 1 ? " episode" : " episodes"));
            bits.push(multi ? s.partCount + " parts" : t);
            return bits.filter(x => x !== "").join("  ·  ");
        }
        const multi = s.partCount > 1;
        const bits = [multi ? s.partName : (root.show ? s.name : ""), t];
        if (multi)
            bits.push(s.partCount + " volumes");
        else if (k === "manga" && s.pages)
            bits.push(s.pages + (s.pages === 1 ? " page" : " pages"));
        else if (s.chars)
            bits.push(Math.round(s.chars).toLocaleString(Qt.locale(), "f", 0) + " chars");
        return bits.filter(x => x !== "").join("  ·  ");
    }
    function launch(s) {
        const k = kindOf(s);
        if (k === "video")
            Mpv.resume(s.path);
        else if (k === "manga")
            Manga.show(s.mangaVol !== undefined ? s.mangaVol : -1);
        else
            Quickshell.execDetached(["firefoxpwa", "site", "launch", k === "book" ? "01M5F7S7MNGA0WFV86QGD8QGH2" : "01M5F5Z39BPG6NBAW4YSZQFAB8"].concat(s.url ? ["--url", s.url] : []));
        if (!pinned)
            open = false;
    }

    // ---- smart hover ----
    // Open: the pointer has to come to rest on the edge (sliding along it restarts the wait), a button
    // pressed there cancels, and the wait is longer when the window under it reaches the screen edge
    // (its scrollbar lives there). After any close the edge disarms until the pointer has been away a moment.
    // Close: a fast flick out of the card's left side closes almost at once; otherwise the pointer is
    // followed for a while, heading back keeps it open, clearly moving away closes it early.
    readonly property int restMs: 300
    readonly property int edgeAppMs: 750
    property bool armed: true
    property real _anchorY: 0
    property real _lastX: 0
    property real _lastT: 0
    property real _vx: 0          // panel pointer speed along x, px/s, smoothed
    property real _leftAt: 0
    property real _prevD: -1
    // both windows sit on one fixed screen: left unset, Qt assigns it only when the strip maps, and the strip's
    // `ws` (which decides whether it maps) then fed back into itself (binding loop on every fullscreen toggle)
    readonly property var screenFor: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
    readonly property var _mon: edgeWin.screen ? Hyprland.monitorFor(edgeWin.screen) : null

    onHoveringChanged: {
        if (hovering) {
            leaveTimer.stop();
            aimPoll.stop();
            rearmTimer.stop();
            if (!open && edgeHover.hovered)
                _startDwell(edgeHover.point.position.y);
        } else {
            dwellTimer.stop();
            rearmTimer.restart();
            if (open)
                _leave();
        }
    }
    function _startDwell(y) {
        if (!armed)
            return;
        _anchorY = y;
        dwellTimer.interval = restMs;
        dwellTimer.restart();
        if (!edgeApp.running)
            edgeApp.running = true;
    }
    function _edgeMoved(y) {
        if (open || !armed || !edgeHover.hovered)
            return;
        if (Math.abs(y - _anchorY) > 12) {   // still travelling along the edge: wait for it to settle
            _anchorY = y;
            dwellTimer.restart();
        }
    }
    function _panelMoved(x) {
        const t = Date.now();
        const dt = t - _lastT;
        if (dt > 0 && dt < 100)
            _vx = 0.6 * ((x - _lastX) * 1000 / dt) + 0.4 * _vx;
        else
            _vx = 0;
        _lastX = x;
        _lastT = t;
    }
    // the bottom-right hot corner: toggles; opened from there, the pointer is off the card, so the usual
    // aim-aware leave starts at once (heading for the card holds it, moving away closes it)
    function toggleFromCorner() {
        if (open) {
            open = false;
            return;
        }
        if (Manga.open)
            return;
        open = true;
        if (!hovering)
            _leave();
    }
    function _leave() {
        if (pinned || menu !== "" || sheet !== "")
            return;   // these keep it open; the timer still runs so their own close paths work
        _leftAt = Date.now();
        _prevD = -1;
        const flick = _lastX < 40 && _vx < -700 && Date.now() - _lastT < 120;
        leaveTimer.interval = flick ? 160 : 1200;
        leaveTimer.restart();
        if (!flick)
            aimPoll.start();
    }
    // distance from a global point to the open card
    function _cardDistance(x, y) {
        const s = edgeWin.screen;
        if (!s)
            return 0;
        const l = s.x + s.width - panel.width - 8;
        const t = s.y + 64;
        const dx = Math.max(l - x, 0, x - (l + panel.width));
        const dy = Math.max(t - y, 0, y - (t + panel.height));
        return Math.hypot(dx, dy);
    }
    function _aimAt(x, y) {
        if (!open || hovering)
            return aimPoll.stop();
        const d = _cardDistance(x, y);
        const away = Date.now() - _leftAt;
        if (d > 160 && _prevD >= 0 && d >= _prevD) {
            aimPoll.stop();   // well clear and not coming back
            leaveTimer.interval = 1;
            leaveTimer.restart();
        } else if (_prevD >= 0 && d < _prevD - 3 && away < 4000) {
            leaveTimer.interval = 900;   // heading back: hold the card
            leaveTimer.restart();
        }
        _prevD = d;
    }
    onArmedChanged: if (!armed) dwellTimer.stop()

    Timer { id: dwellTimer; interval: root.restMs; onTriggered: if (root.hovering && root.armed && !root.open) root.open = true }
    Timer {
        id: leaveTimer
        interval: 1200
        onTriggered: {
            aimPoll.stop();
            if (!root.hovering && !root.pinned && root.menu === "" && root.sheet === "")
                root.open = false;
        }
    }
    // the edge re-arms only after the pointer has been away from it for a moment
    Timer { id: rearmTimer; interval: 450; onTriggered: if (!root.hovering) root.armed = true }
    Timer {
        id: aimPoll
        interval: 60
        repeat: true
        onTriggered: if (!cursorProc.running) cursorProc.running = true
    }
    Process {
        id: cursorProc
        command: ["/usr/bin/hyprctl", "-j", "cursorpos"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const p = JSON.parse(text);
                    root._aimAt(p.x, p.y);
                } catch (e) {}
            }
        }
    }
    // the focused window reaching the right screen edge means its scrollbar is under the strip
    Process {
        id: edgeApp
        command: ["/usr/bin/hyprctl", "-j", "activewindow"]
        stdout: StdioCollector {
            onStreamFinished: {
                let w = null;
                try { w = JSON.parse(text); } catch (e) {}
                const m = root._mon;
                if (!w || !w.at || !m || w.monitor !== m.id || !dwellTimer.running)
                    return;
                const right = m.x + m.width / (m.scale || 1);
                if (w.at[0] + w.size[0] >= right - 4) {
                    dwellTimer.interval = root.edgeAppMs;
                    dwellTimer.restart();
                }
            }
        }
    }

    IpcHandler {
        target: "shelf"
        function toggle(): void { root.open = !root.open; }
        function show(): void { root.open = true; }
        function hide(): void { root.open = false; }
        function filter(kind: string): void { root.filter = kind; }
        // open the shelf of a show's seasons and movies ("" goes back)
        function parts(key: string): void { root.showKey = key; }
    }

    PanelWindow {
        WlrLayershell.namespace: "quickshell:shelf_edge"
        id: edgeWin
        screen: root.screenFor
        // the right edge belongs to the app while a window is fullscreen on this monitor, and to the manga
        // reader while it is up
        readonly property var ws: (root.screenFor ? Hyprland.monitorFor(root.screenFor) : Hyprland.focusedMonitor)?.activeWorkspace ?? null
        visible: !Manga.open && !(ws && ws.hasFullscreen)
        WlrLayershell.layer: WlrLayer.Overlay
        anchors { top: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: 2
        implicitHeight: screen ? Math.round(screen.height / 2) : 400
        color: "transparent"

        HoverHandler {
            id: edgeHover
            onPointChanged: root._edgeMoved(point.position.y)
        }
        // a click or scroll on the strip was meant for the window behind it: don't open this time
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: root.armed = false
            onWheel: root.armed = false
        }
    }

    PanelWindow {
        WlrLayershell.namespace: "quickshell:shelf"
        WlrLayershell.layer: WlrLayer.Overlay
        screen: root.screenFor
        WlrLayershell.keyboardFocus: root.sheet !== "" ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        // stays mapped while closed (the panel hides instead): remapping the surface cost a ~80 ms frame
        // right as the slide-in started
        anchors { top: true; right: true; bottom: true }
        margins.top: 64
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: panel.width + 40
        color: "transparent"
        mask: Region { item: panel }

        Elevation {
            x: panel.x
            y: panel.y
            width: panel.width
            height: panel.height
            radius: panel.radius
            level: 3
            opacity: panel.opacity
            visible: panel.visible
        }

        Rectangle {
            id: panel
            y: 0
            visible: root.open || opacity > 0
            width: 380
            height: parent.height - 8
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container
            x: root.open ? parent.width - width - 8 : parent.width
            opacity: root.open ? 1 : 0
            Behavior on x { Spring { speed: "default"; expressive: root.open } }
            Behavior on opacity { Fade { speed: "default" } }

            HoverHandler {
                id: panelHover
                onPointChanged: root._panelMoved(point.position.x)
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 0

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    Collapse {
                        id: backCollapse
                        horizontal: true
                        open: root.show !== null
                        IconButton {
                            icon: "arrow_back"
                            style: "tonal"
                            onClicked: root.showKey = ""
                        }
                    }
                    SwapText {
                        // the type style changes with the words, at the hidden point of the swap, not before
                        property bool sub: false
                        Layout.leftMargin: 4 + 5 * backCollapse._r
                        Layout.rightMargin: 0
                        Layout.fillWidth: true
                        jp: sub
                        role: sub ? "titleLarge" : "headlineSmall"
                        emphasized: true
                        value: root.show ? root.showTitle : "Shelf"
                        onTextChanged: sub = root.show !== null
                        elide: Text.ElideRight
                        color: Colors.on_surface
                    }
                    Collapse {
                        horizontal: true
                        gap: 5
                        open: root.show === null
                        Row {
                            spacing: 2
                            ConnectedButton {
                                height: 40
                                icon: "push_pin"
                                position: "first"
                                selected: root.pinned
                                showCheck: false
                                iconFilled: root.pinned
                                onClicked: root.pinned = !root.pinned
                            }
                            ConnectedButton {
                                id: account
                                height: 40
                                icon: "sync"
                                text: AniList.connected ? AniList.viewer.name : "AniList"
                                position: "last"
                                selected: root.menu === "account"
                                showCheck: false
                                onClicked: {
                                    if (!AniList.connected) {
                                        root.sheet = "connect";
                                        return;
                                    }
                                    const p = account.mapToItem(panel, 0, account.height + 4);
                                    root.menuX = Math.min(p.x, panel.width - 208);
                                    root.menuY = p.y;
                                    root.menu = "account";
                                }
                            }
                        }
                    }
                }

                Collapse {
                    open: root.show === null
                    gap: 12
                    Rectangle {
                        implicitHeight: 56
                        radius: Motion.shapeFull
                        color: Colors.surface_container_high
                        RowLayout {
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 2
                            Repeater {
                                model: [
                                    { id: "all", text: "All", icon: "apps" },
                                    { id: "video", text: "Anime", icon: "movie" },
                                    { id: "manga", text: "Manga", icon: "auto_stories" },
                                    { id: "book", text: "Book", icon: "menu_book" }
                                ]
                                ConnectedButton {
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    text: modelData.text
                                    icon: modelData.icon
                                    position: index === 0 ? "first" : index === 3 ? "last" : "middle"
                                    selected: root.filter === modelData.id
                                    onClicked: root.filter = modelData.id
                                }
                            }
                        }
                    }
                }

                GridView {
                    id: grid
                    Layout.fillWidth: true
                    Layout.topMargin: 12
                    Layout.fillHeight: true
                    clip: true
                    cacheBuffer: height
                    cellWidth: width / 2
                    // three full rows always fit the opened shelf; the cover absorbs the height
                    cellHeight: Math.floor(height / 3)
                    model: root.shown
                    boundsBehavior: Flickable.StopAtBounds

                    delegate: Item {
                        id: cell
                        required property var modelData
                        required property int index
                        width: grid.cellWidth
                        height: grid.cellHeight

                        Clickable {
                            id: tile
                            anchors.fill: parent
                            anchors.margins: 4
                            restRadius: Motion.shapeLarge
                            pressedRadius: Motion.shapeMedium
                            color: Colors.surface_container_high
                            contentColor: Colors.on_surface
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                            onClicked: m => {
                                if (m.button === Qt.RightButton) {
                                    const p = tile.mapToItem(panel, m.x, m.y);
                                    root.target = root.partOf(cell.modelData);
                                    root.pinKey = root.show ? Immersion.partId(cell.modelData) : cell.modelData.key;
                                    root.targetPinned = !!cell.modelData.pinned;
                                    root.menuItem = cell.modelData;
                                    root.menuX = Math.min(p.x, panel.width - 208);
                                    root.menuY = p.y;
                                    root.menu = "card";
                                } else if (m.button === Qt.MiddleButton) {
                                    // straight to the part the card shows
                                    root.launch(cell.modelData.face || cell.modelData);
                                } else if (m.button === Qt.LeftButton) {
                                    if (cell.modelData.partCount > 1)
                                        root.showKey = cell.modelData.key;
                                    else
                                        root.launch(cell.modelData);
                                }
                            }

                            Appear {
                                shown: root.open
                                instant: root.cardsSettled
                                delay: Math.min(cell.index, 8) * 30
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 6
                                spacing: 6

                                Item {
                                    id: art
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true

                                    // one step below the card's corners, so they nest
                                    ClippingRectangle {
                                        anchors.fill: parent
                                        radius: tile.pressed ? Motion.shapeSmall : Motion.shapeMedium
                                        Behavior on radius { Spring {} }
                                        color: "transparent"
                                        Image {
                                            id: coverImg
                                            anchors.fill: parent
                                            source: cell.modelData.cover ? "file://" + cell.modelData.cover : ""
                                            sourceSize.width: 240
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                            opacity: status === Image.Ready ? 1 : 0
                                            Behavior on opacity { Fade {} }
                                        }
                                    }
                                    ShapeBadge {
                                        anchors { top: parent.top; right: parent.right; margins: 6 }
                                        width: 28
                                        height: 28
                                        badgeScale: cell.modelData.pinned ? 1 : 0
                                        visible: badgeScale > 0.02
                                        z: 2
                                        shapeRest: "star4"
                                        shapeActive: "sunny"
                                        active: tile.hovered
                                        spinning: tile.hovered
                                        color: Colors.tertiary_container
                                    }
                                    ShapeBadge {
                                        anchors.centerIn: parent
                                        width: 56
                                        height: 56
                                        opacity: !cell.modelData.cover || coverImg.status === Image.Error ? 1 : 0
                                        visible: opacity > 0
                                        Behavior on opacity { Fade {} }
                                        calmRest: false
                                        shapeRest: root.kindOf(cell.modelData) === "video" ? "clover4" : root.kindOf(cell.modelData) === "manga" ? "pentagon" : "cookie4"
                                        spinning: root.open && tile.hovered
                                        color: Colors.primary_container
                                        Icon {
                                            anchors.centerIn: parent
                                            name: root.kindOf(cell.modelData) === "video" ? "movie" : "menu_book"
                                            size: 26
                                            color: Colors.on_primary_container
                                        }
                                    }
                                }

                                Collapse {
                                    open: cell.modelData.progress !== null && cell.modelData.progress !== undefined
                                    Layout.fillWidth: true
                                    WavyProgress {
                                        implicitHeight: 8
                                        value: cell.modelData.progress || 0
                                        thickness: 4
                                        amplitude: 1.5
                                        wavelength: 16
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    jp: true
                                    role: "titleSmall"
                                    emphasized: true
                                    text: cell.modelData.title || cell.modelData.name
                                    color: Colors.on_surface
                                    maximumLineCount: 2
                                    wrapMode: Text.Wrap
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    role: "labelSmall"
                                    text: root.detailOf(cell.modelData)
                                    color: Colors.on_surface_variant
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        anchors.centerIn: parent
                        opacity: root.shown.length === 0 ? 1 : 0
                        scale: root.shown.length === 0 ? 1 : 0.9
                        visible: opacity > 0
                        Behavior on opacity { Fade { speed: "default" } }
                        Behavior on scale { Spring { speed: "default" } }
                        spacing: 6
                        ShapeBadge {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 72
                            Layout.preferredHeight: 72
                            shapeRest: "cookie4"
                            shapeActive: "clover4"
                            active: root.filter !== "all"
                            spinning: root.open && root.shown.length === 0
                            color: Colors.primary_container
                            Icon {
                                anchors.centerIn: parent
                                name: root.filter === "video" ? "movie" : root.filter === "manga" ? "auto_stories" : "menu_book"
                                size: 32
                                color: Colors.on_primary_container
                            }
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.topMargin: 6
                            role: "titleMedium"
                            emphasized: true
                            text: root.filter === "video" ? "No anime yet" : root.filter === "manga" ? "No manga yet" : root.filter === "book" ? "No books yet" : "Nothing on the shelf yet"
                            color: Colors.on_surface
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            role: "bodyMedium"
                            text: "Watch or read something and it lands here"
                            color: Colors.on_surface_variant
                        }
                    }
                }
            }

            // ---- menu (card / account) ----
            MouseArea {
                anchors.fill: parent
                visible: root.menu !== ""
                acceptedButtons: Qt.AllButtons
                onClicked: root.menu = ""
            }
            Elevation {
                anchors.fill: menuCard
                radius: menuCard.radius
                level: 2
                visible: menuCard.visible
                opacity: menuCard.opacity
                scale: menuCard.scale
                transformOrigin: menuCard.transformOrigin
            }
            Rectangle {
                id: menuCard
                visible: root.menu !== "" || opacity > 0
                x: root.menuX
                y: Math.min(root.menuY, panel.height - height - 8)
                Behavior on x { Spring { speed: "fast" } }
                Behavior on y { Spring { speed: "fast" } }
                width: 200
                height: menuCol.implicitHeight + 16
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_highest
                transformOrigin: Item.TopLeft
                opacity: 0
                scale: 0.9

                states: State {
                    name: "open"
                    when: root.menu !== ""
                    PropertyChanges { menuCard.opacity: 1; menuCard.scale: 1 }
                }
                transitions: [
                    Transition {
                        to: "open"
                        Spring { property: "scale"; speed: "default" }
                        Fade { property: "opacity"; speed: "default" }
                    },
                    Transition {
                        from: "open"
                        NumberAnimation { property: "scale"; duration: Motion.short4; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasizedAccelerate }
                        NumberAnimation { property: "opacity"; duration: Motion.short3; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.standardAccelerate }
                    }
                ]

                Column {
                    id: menuCol
                    anchors.fill: parent
                    anchors.margins: 8
                    spacing: 8
                    Repeater {
                        model: root.menuGroups
                        Column {
                            id: grp
                            required property var modelData
                            width: menuCol.width
                            spacing: 2
                            Repeater {
                                model: grp.modelData
                                MenuItem {
                                    id: entry
                                    required property var modelData
                                    required property int index
                                    width: grp.width
                                    text: modelData.text
                                    icon: modelData.icon
                                    tone: modelData.id === "remove" || modelData.id === "out" ? "error" : "normal"
                                    position: grp.modelData.length === 1 ? "only" : index === 0 ? "first" : index === grp.modelData.length - 1 ? "last" : "middle"
                                    Appear {
                                        shown: root.menu !== ""
                                        delay: modelData.n * 18
                                        lift: 6
                                        from: 0.96
                                    }
                                    onClicked: {
                                        const t = root.target;
                                        root.menu = "";
                                        if (modelData.id === "pin")
                                            Immersion.togglePin(root.pinKey);
                                        else if (modelData.id === "open")
                                            AniList.openEntry(root.alKey(t), root.alSeason(t));
                                        else if (modelData.id === "fix")
                                            root.openFix(t);
                                        else if (modelData.id === "unlink")
                                            AniList.pin(root.alKey(t), root.alSeason(t), null, root.searchTerm(t), root.alType(t));
                                        else if (modelData.id === "remove") {
                                            const c = root.menuItem;
                                            const part = root.kindOf(c) === "video" ? root.partLabel(c) : c.name;
                                            Immersion.removeFromShelf(root.pinKey, c.last, root.show ? root.showTitle + " " + part : (c.title || c.name));
                                        }
                                        else if (modelData.id === "sync")
                                            AniList.syncProgress();
                                        else
                                            AniList.logout();
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ---- sheets ----
            Rectangle {
                id: sheetCard
                anchors.fill: parent
                radius: panel.radius
                color: Colors.surface_container
                visible: opacity > 0
                opacity: root.sheet !== "" ? 1 : 0
                Behavior on opacity { Fade { speed: "default" } }
                MouseArea { anchors.fill: parent }   // swallow clicks meant for the grid below

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 12

                    Appear { shown: root.sheet !== ""; lift: 16; from: 0.96 }

                    RowLayout {
                        Layout.fillWidth: true
                        IconButton {
                            icon: "arrow_back"
                            style: "tonal"
                            onClicked: root.sheet = ""
                        }
                        StyledText {
                            Layout.fillWidth: true
                            role: "titleLarge"
                            emphasized: true
                            text: root.lastSheet === "fix" ? (root.isManga(root.target) ? "Pick the right manga" : "Pick the right anime") : "Connect AniList"
                            color: Colors.on_surface
                        }
                    }

                    // fix match
                    TextField {
                        Layout.fillWidth: true
                        visible: root.lastSheet === "fix"
                        compact: true
                        label: "Search AniList"
                        leadingIcon: "search"
                        text: root.target ? root.searchTerm(root.target) : ""
                        onAccepted: t => AniList.search(t, root.alType(root.target))
                    }
                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        visible: root.lastSheet === "fix"
                        clip: true
                        spacing: 6
                        model: AniList.searchResults
                        boundsBehavior: Flickable.StopAtBounds
                        delegate: Clickable {
                            id: hit
                            required property var modelData
                            width: ListView.view.width
                            height: 84
                            // the entry this card is matched to now: colour and shape change
                            readonly property bool current: {
                                const m = AniList.entryFor(root.alKey(root.target), root.alSeason(root.target));
                                return !!m && m.id === modelData.id;
                            }
                            restRadius: current ? Motion.shapeExtraLarge : Motion.shapeLarge
                            pressedRadius: Motion.shapeMedium
                            color: current ? Colors.secondary_container : Colors.surface_container_high
                            contentColor: current ? Colors.on_secondary_container : Colors.on_surface
                            onClicked: {
                                AniList.pin(root.alKey(root.target), root.alSeason(root.target), hit.modelData.id, root.searchTerm(root.target), root.alType(root.target));
                                root.sheet = "";
                            }
                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 8
                                spacing: 10
                                ShapeMask {
                                    Layout.fillHeight: true
                                    Layout.preferredWidth: 46
                                    source: hit.modelData.cover
                                    sourceWidth: 120
                                    shape: "cookie4"
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    StyledText {
                                        Layout.fillWidth: true
                                        jp: true
                                        role: "titleSmall"
                                        emphasized: true
                                        text: hit.modelData.native || hit.modelData.romaji
                                        color: hit.contentColor
                                        elide: Text.ElideRight
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        role: "labelSmall"
                                        text: hit.modelData.romaji
                                        color: Colors.on_surface_variant
                                        elide: Text.ElideRight
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        role: "labelSmall"
                                        text: [hit.modelData.year, hit.modelData.format, hit.modelData.episodes ? hit.modelData.episodes + " eps" : "", hit.modelData.volumes ? hit.modelData.volumes + " vols" : ""].filter(x => x).join("  ·  ")
                                        color: Colors.on_surface_variant
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                        LoadingIndicator {
                            anchors.centerIn: parent
                            contained: true
                            opacity: AniList.searching ? 1 : 0
                            scale: opacity
                            visible: opacity > 0.01
                            Behavior on opacity { Fade {} }
                        }
                        ColumnLayout {
                            anchors.centerIn: parent
                            spacing: 10
                            opacity: parent.count === 0 && !AniList.searching ? 1 : 0
                            scale: 0.9 + 0.1 * opacity
                            visible: opacity > 0.01
                            Behavior on opacity { Fade {} }
                            ShapeBadge {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: 56
                                Layout.preferredHeight: 56
                                shapeRest: "pentagon"
                                color: Colors.secondary_container
                                Icon {
                                    anchors.centerIn: parent
                                    name: "search_off"
                                    size: 26
                                    color: Colors.on_secondary_container
                                }
                            }
                            StyledText {
                                Layout.alignment: Qt.AlignHCenter
                                role: "titleSmall"
                                emphasized: true
                                text: "No results"
                                color: Colors.on_surface
                            }
                        }
                    }

                    // connect
                    Repeater {
                        model: [
                            "Create a client at anilist.co/settings/developer with the redirect URL https://anilist.co/api/v2/oauth/pin",
                            "Paste its ID",
                            "Authorize, then paste the token AniList shows you"
                        ]
                        RowLayout {
                            required property string modelData
                            required property int index
                            Layout.fillWidth: true
                            visible: root.lastSheet === "connect"
                            spacing: 10
                            ShapeBadge {
                                Layout.alignment: Qt.AlignTop
                                Layout.preferredWidth: 28
                                Layout.preferredHeight: 28
                                shapeRest: "cookie4"
                                color: Colors.secondary_container
                                StyledText {
                                    anchors.centerIn: parent
                                    role: "labelMedium"
                                    emphasized: true
                                    text: String(index + 1)
                                    color: Colors.on_secondary_container
                                }
                            }
                            StyledText {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                role: "bodyMedium"
                                wrapMode: Text.Wrap
                                text: modelData
                                color: Colors.on_surface_variant
                            }
                        }
                    }
                    TextField {
                        id: clientField
                        Layout.fillWidth: true
                        visible: root.lastSheet === "connect"
                        label: "Client ID"
                        leadingIcon: "key"
                        text: AniList.clientId
                        onAccepted: t => AniList.saveClient(t)
                    }
                    Button {
                        visible: root.lastSheet === "connect"
                        style: "tonal"
                        icon: "open_in_new"
                        text: "Authorize on AniList"
                        enabled: clientField.text.trim() !== ""
                        onClicked: {
                            AniList.saveClient(clientField.text.trim());
                            Quickshell.execDetached(["librewolf", "--new-window", AniList.authUrl(clientField.text.trim())]);
                        }
                    }
                    TextField {
                        id: tokenField
                        Layout.fillWidth: true
                        visible: root.lastSheet === "connect"
                        label: "Token"
                        leadingIcon: "lock"
                        password: true
                        onAccepted: t => AniList.login(t.trim(), clientField.text.trim())
                    }
                    RowLayout {
                        visible: root.lastSheet === "connect" && AniList.loginFailed
                        spacing: 6
                        Icon { name: "error"; size: 18; color: Colors.error }
                        StyledText {
                            role: "labelMedium"
                            text: "AniList didn't accept that token"
                            color: Colors.error
                        }
                    }
                    Button {
                        visible: root.lastSheet === "connect"
                        icon: "check"
                        text: "Connect"
                        enabled: tokenField.text.trim() !== ""
                        onClicked: AniList.login(tokenField.text.trim(), clientField.text.trim())
                    }
                    Item { Layout.fillHeight: true; visible: root.lastSheet === "connect" }
                }
            }
        }
    }
}
