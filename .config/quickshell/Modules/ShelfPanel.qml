pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Media shelf: a card on the right edge that opens from the top-right hot corner (or IPC `shelf`)
// and closes a moment after the pointer leaves it. Lists everything the immersion tracker has seen (videos, books, manga).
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
    readonly property bool hovering: panelHover.hovered

    // overlays inside the panel: "" | "fix" (pick another AniList entry) | "connect" | "mal"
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
            [
                { id: "heart", text: targetHearted ? "Remove favorite" : "Favorite", icon: "favorite", on: favKeyOf(menuItem) !== "" },
                { id: "pin", text: targetPinned ? "Unpin" : "Pin", icon: "push_pin", on: pinKey !== "" }
            ],
            [
                { id: "open", text: (AniList.entryFor(alKey(target), alSeason(target)) || {}).source === "kitsu" ? "Open on Kitsu" : "Open on AniList", icon: "open_in_new", on: !!AniList.entryFor(alKey(target), alSeason(target)) && kindOf(target) !== "book" },
                { id: "fix", text: "Fix match…", icon: "edit", on: kindOf(target) !== "book" },
                { id: "unlink", text: "Unlink", icon: "link_off", on: kindOf(target) !== "book" }
            ],
            [{ id: "remove", text: "Remove from shelf", icon: "delete", on: pinKey !== "" }]
        ] : menuShown === "account" ? [
            [
                { id: "connect", text: "Connect AniList", icon: "sync", on: !AniList.connected },
                { id: "sync", text: "Sync now", icon: "sync", on: AniList.connected }
            ],
            [
                { id: "mal", text: (AnimeRecs.sources || {}).mal === "off" ? "Connect MyAnimeList" : "MyAnimeList", icon: "key", on: true }
            ],
            [
                { id: "out", text: "Disconnect", icon: "logout", on: AniList.connected }
            ]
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
    // the card the menu was opened on, for "Remove from shelf" & "Favorite"
    property var menuItem: null
    readonly property bool targetHearted: isHearted(menuItem)
    function favKeyOf(s) {
        if (!s || kindOf(s) !== "video")
            return "";
        if (s.key)
            return String(s.key);
        if (root.show && root.show.key)
            return String(root.show.key);
        return Number(s.alId) > 0 ? ("al:" + Number(s.alId)) : "";
    }
    function isHearted(s) {
        AnimeRecs.favorites;
        const k = favKeyOf(s);
        return k !== "" && AnimeRecs.favoriteOf(k);
    }
    onOpenChanged: {
        if (open) {
            _restage();
            Immersion.rescanCovers();
        } else {
            sheet = "";
            menu = "";
            pinned = false;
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
        if (kindOf(show) !== "video")
            return show.name;
        const lead = show.parts.find(p => p.partKind === "season") || show.parts[0];
        return lead.title || show.name;
    }
    function partLabel(s) {
        return s.partKind === "season" ? "S" + s.season : s.partKind === "ova" ? "OVA" : s.partKind === "sp" ? "Specials" : "Movie";
    }
    function kindOf(s) { return !s ? "" : s.kind === "book" ? "book" : s.kind === "manga" ? "manga" : "video"; }
    function detailOf(s) {
        const k = kindOf(s);
        const t = Immersion.fmt(s.minutes);
        if (k === "video") {
            const bits = [];
            const multi = s.partCount > 1;
            if (multi || (root.show && s.partKind !== "movie"))
                bits.push(partLabel(s));
            if (s.partKind === "movie")
                bits.push(multi ? (s.minutes > 0 ? t : "") : "Movie");
            else if (s.total > 0)
                bits.push("E" + s.watchedEp + " / " + s.total);
            else if (!multi)
                bits.push(s.episodes + (s.episodes === 1 ? " episode" : " episodes"));
            if (!multi)
                bits.push(t);
            return bits.filter(x => x !== "").join(" · ");
        }
        const multi = s.partCount > 1;
        const bits = [multi ? s.partName : (root.show ? s.name : ""), t];
        if (!multi && k === "manga" && s.pages)
            bits.push(s.pages + (s.pages === 1 ? " page" : " pages"));
        else if (!multi && s.chars)
            bits.push(Math.round(s.chars).toLocaleString(Qt.locale(), "f", 0) + " chars");
        return bits.filter(x => x !== "").join(" · ");
    }
    function tagOf(s) {
        if ((s.partCount || 0) > 1)
            return s.partCount + (kindOf(s) === "video" ? " parts" : " vols");
        if (root.show !== null && kindOf(s) === "video")
            return partLabel(s);
        if (root.filter === "all") {
            const k = kindOf(s);
            if (k !== "video")
                return k === "manga" ? "Manga" : "Book";
        }
        return "";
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
    // Close: a fast flick out of the card's left side closes almost at once; otherwise the pointer is
    // followed for a while, heading back keeps it open, clearly moving away closes it early.
    property real _lastX: 0
    property real _lastT: 0
    property real _vx: 0          // panel pointer speed along x, px/s, smoothed
    property real _leftAt: 0
    property real _prevD: -1
    // the panel sits on one fixed screen: left unset, Qt assigns it only when the window maps
    readonly property var screenFor: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null

    onHoveringChanged: {
        if (hovering) {
            leaveTimer.stop();
            aimPoll.stop();
        } else if (open) {
            _leave();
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
    // the top-right hot corner: toggles; opened from there, the pointer is off the card, so the usual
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
        const s = root.screenFor;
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
    Timer {
        id: leaveTimer
        interval: 1200
        onTriggered: {
            aimPoll.stop();
            if (!root.hovering && !root.pinned && root.menu === "" && root.sheet === "")
                root.open = false;
        }
    }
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
            SpringValue {
                id: panelX
                target: root.open ? panel.parent.width - panel.width - 8 : panel.parent.width
                stiffness: root.open ? 380 : 700
                ratio: root.open ? 0.80 : 0.95
                epsilon: 0.5
            }
            x: panelX.value
            opacity: root.open ? 1 : 0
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
                        frameSpring: true
                        open: root.show !== null
                        IconButton {
                            icon: "arrow_back"
                            style: "tonal"
                            onClicked: root.showKey = ""
                            Tooltip { text: "Back"; below: true }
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
                        frameSpring: true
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
                    frameSpring: true
                    gap: 12
                    Rectangle {
                        id: filterDock
                        implicitHeight: 52
                        radius: Motion.shapeFull
                        color: Colors.surface_container_high

                        readonly property var tabs: [
                            { id: "all", text: "All", icon: "apps" },
                            { id: "video", text: "Anime", icon: "movie" },
                            { id: "manga", text: "Manga", icon: "auto_stories" },
                            { id: "book", text: "Book", icon: "menu_book" }
                        ]
                        readonly property int activeIdx: Math.max(0, tabs.findIndex(t => t.id === root.filter))

                        Item {
                            id: dockTrack
                            anchors.fill: parent
                            anchors.margins: 5
                            readonly property real tabW: width / filterDock.tabs.length

                            SpringValue {
                                id: fillX
                                target: filterDock.activeIdx * dockTrack.tabW
                                stiffness: 460
                                ratio: 0.80
                                epsilon: 0.2
                            }
                            Rectangle {
                                id: selectionFill
                                x: fillX.value
                                y: 0
                                width: dockTrack.tabW
                                height: dockTrack.height
                                radius: Motion.shapeFull
                                color: Colors.primary_container
                            }

                            Row {
                                anchors.fill: parent
                                Repeater {
                                    model: filterDock.tabs
                                    Clickable {
                                        id: tabBtn
                                        required property var modelData
                                        required property int index
                                        readonly property bool active: root.filter === modelData.id
                                        width: dockTrack.tabW
                                        height: dockTrack.height
                                        color: "transparent"
                                        animate: false
                                        restRadius: height / 2
                                        pressedRadius: height / 2
                                        contentColor: active ? Colors.on_primary_container : Colors.on_surface_variant
                                        onClicked: root.filter = modelData.id

                                        Row {
                                            anchors.centerIn: parent
                                            spacing: 4
                                            Icon {
                                                anchors.verticalCenter: parent.verticalCenter
                                                name: tabBtn.modelData.icon
                                                size: 16
                                                filled: tabBtn.active
                                                color: tabBtn.contentColor
                                            }
                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                role: "labelMedium"
                                                emphasized: true
                                                preset: tabBtn.active ? "badge" : ""
                                                active: tabBtn.active
                                                text: tabBtn.modelData.text
                                                color: tabBtn.contentColor
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                GridView {
                    id: grid
                    property int hoveredIndex: -1
                    Connections {
                        target: root
                        function onOpenChanged() { if (!root.open) grid.hoveredIndex = -1; }
                        function onFilterChanged() { grid.hoveredIndex = -1; }
                        function onShowKeyChanged() { grid.hoveredIndex = -1; }
                    }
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

                        Item {
                            id: appearWrap
                            anchors.fill: parent
                            anchors.margins: 5

                            Appear {
                                shown: root.open
                                instant: root.cardsSettled
                                delay: Math.min(cell.index, 8) * 30
                                frameSpring: true
                            }

                            Item {
                                id: cardWrap
                                anchors.fill: parent
                                readonly property bool hasProgress: cell.modelData.progress !== null && cell.modelData.progress !== undefined
                                readonly property string tagText: root.tagOf(cell.modelData)
                                readonly property bool multiPart: (cell.modelData.partCount || 0) > 1
                                opacity: grid.hoveredIndex >= 0 && grid.hoveredIndex !== cell.index ? 0.82 : 1.0
                                Behavior on opacity { Fade {} }

                                SpringValue {
                                    id: cardRadius
                                    target: tile.pressed ? Motion.shapeMedium : tile.hovered ? Motion.shapeExtraLarge : Motion.shapeLarge
                                    stiffness: 460
                                    ratio: 0.82
                                    epsilon: 0.1
                                }
                                SpringValue {
                                    id: posterRadius
                                    target: tile.pressed ? Motion.shapeSmall : tile.hovered ? Motion.shapeLargeIncreased : Motion.shapeMedium
                                    stiffness: 460
                                    ratio: 0.82
                                    epsilon: 0.1
                                }
                                SpringValue {
                                    id: artScale
                                    target: tile.hovered ? 1.07 : 1.0
                                    stiffness: 340
                                    ratio: 0.82
                                    epsilon: 0.001
                                }

                                Elevation {
                                    anchors.fill: parent
                                    radius: cardRadius.value
                                    level: tile.hovered ? 2 : 0
                                }

                                Rectangle {
                                    id: cardSurface
                                    anchors.fill: parent
                                    radius: cardRadius.value
                                    color: Colors.surface_container_highest

                                    ColumnLayout {
                                        anchors.fill: parent
                                        anchors.margins: 6
                                        spacing: 0

                                        // Uncut framed artwork — zero scrims, zero noisy badges
                                        ClippingRectangle {
                                            id: posterClip
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            radius: posterRadius.value
                                            color: Colors.surface_container_high

                                            Image {
                                                id: coverImg
                                                anchors.fill: parent
                                                source: cell.modelData.cover ? "file://" + cell.modelData.cover : ""
                                                sourceSize.width: 280
                                                fillMode: Image.PreserveAspectCrop
                                                asynchronous: true
                                                scale: artScale.value
                                                opacity: status === Image.Ready ? 1 : 0
                                                Behavior on opacity { Fade {} }
                                            }

                                            ShapeBadge {
                                                anchors.centerIn: parent
                                                width: 52
                                                height: 52
                                                opacity: !cell.modelData.cover || coverImg.status === Image.Error ? 1 : 0
                                                visible: opacity > 0
                                                Behavior on opacity { Fade {} }
                                                calmRest: false
                                                shapeRest: root.kindOf(cell.modelData) === "video" ? "clover4" : root.kindOf(cell.modelData) === "manga" ? "pentagon" : "cookie4"
                                                spinning: root.open && tile.hovered
                                                color: Colors.primary_container
                                                Icon {
                                                    anchors.centerIn: parent
                                                    name: root.kindOf(cell.modelData) === "video" ? "movie" : root.kindOf(cell.modelData) === "manga" ? "auto_stories" : "menu_book"
                                                    size: 24
                                                    color: Colors.on_primary_container
                                                }
                                            }

                                            // Resting M3E heart medallion on hearted anime cards
                                            readonly property bool _hearted: root.isHearted(cell.modelData)
                                            SpringValue {
                                                id: shelfHeartPop
                                                target: parent._hearted ? 1 : 0
                                                stiffness: parent._hearted ? 580 : 680
                                                ratio: parent._hearted ? 0.54 : 0.9
                                                epsilon: 0.002
                                            }
                                            ShapeIcon {
                                                visible: shelfHeartPop.value > 0.01
                                                opacity: Math.min(1, shelfHeartPop.value * 1.4)
                                                scale: shelfHeartPop.value
                                                anchors.left: parent.left
                                                anchors.top: parent.top
                                                anchors.margins: 7
                                                width: 24
                                                height: 24
                                                shape: "heart"
                                                iconShown: false
                                                color: Colors.tertiary
                                            }
                                        }

                                        // Uniform-height tonal footer so every poster edge aligns across the row
                                        Item {
                                            id: cardFooter
                                            Layout.fillWidth: true
                                            Layout.preferredHeight: 58

                                            ColumnLayout {
                                                anchors {
                                                    left: parent.left
                                                    right: parent.right
                                                    top: parent.top
                                                    bottom: parent.bottom
                                                    leftMargin: 4
                                                    rightMargin: 4
                                                    topMargin: 7
                                                    bottomMargin: 3
                                                }
                                                spacing: 3

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 4

                                                    StyledText {
                                                        Layout.fillWidth: true
                                                        jp: true
                                                        role: "titleSmall"
                                                        emphasized: true
                                                        text: cell.modelData.title || cell.modelData.name
                                                        color: Colors.on_surface
                                                        maximumLineCount: 1
                                                        elide: Text.ElideRight
                                                    }

                                                    Icon {
                                                        visible: !!cell.modelData.pinned
                                                        name: "push_pin"
                                                        filled: true
                                                        size: 13
                                                        color: tile.hovered ? Colors.primary : Colors.on_surface_variant
                                                        opacity: tile.hovered ? 1.0 : 0.72
                                                        Behavior on opacity { Fade {} }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    spacing: 6

                                                    StyledText {
                                                        Layout.fillWidth: true
                                                        role: "labelSmall"
                                                        text: root.detailOf(cell.modelData)
                                                        color: Colors.on_surface_variant
                                                        elide: Text.ElideRight
                                                    }

                                                    Rectangle {
                                                        visible: cardWrap.tagText !== ""
                                                        implicitWidth: tagLabel.implicitWidth + 14
                                                        implicitHeight: 18
                                                        radius: Motion.shapeFull
                                                        color: cardWrap.multiPart ? Colors.secondary_container : Colors.surface_container

                                                        StyledText {
                                                            id: tagLabel
                                                            anchors.centerIn: parent
                                                            role: "labelSmall"
                                                            emphasized: true
                                                            text: cardWrap.tagText
                                                            color: cardWrap.multiPart ? Colors.on_secondary_container : Colors.on_surface_variant
                                                        }
                                                    }
                                                }

                                                Item {
                                                    Layout.fillWidth: true
                                                    Layout.leftMargin: 4
                                                    Layout.rightMargin: 4
                                                    Layout.preferredHeight: 6

                                                    WavyProgress {
                                                        anchors.fill: parent
                                                        visible: cardWrap.hasProgress
                                                        value: cell.modelData.progress || 0
                                                        thickness: 3
                                                        amplitude: 1.2
                                                        wavelength: 12
                                                        activeColor: Colors.primary
                                                        trackColor: Colors.secondary_container
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    // Full-card interactive state layer + pointer handler, clipped to morphing corners
                                    Clickable {
                                        id: tile
                                        anchors.fill: parent
                                        z: 3
                                        color: "transparent"
                                        animate: false
                                        restRadius: cardRadius.value
                                        pressedRadius: cardRadius.value
                                        contentColor: Colors.on_surface
                                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                                        onHoveredChanged: {
                                            if (hovered)
                                                grid.hoveredIndex = cell.index;
                                            else if (grid.hoveredIndex === cell.index)
                                                grid.hoveredIndex = -1;
                                        }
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
                                    }
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        anchors.centerIn: parent
                        opacity: root.shown.length === 0 ? 1 : 0
                        SpringValue {
                            id: emptyScale
                            target: root.shown.length === 0 ? 1 : 0.9
                            stiffness: 380
                            ratio: 0.82
                            epsilon: 0.002
                        }
                        scale: emptyScale.value
                        visible: opacity > 0
                        Behavior on opacity { Fade { speed: "default" } }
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
                            preset: "editorial"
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

            // ---- menu (card / account, androidx SegmentedMenuTokens via MenuGroup) ----
            MouseArea {
                anchors.fill: parent
                visible: root.menu !== ""
                acceptedButtons: Qt.AllButtons
                onClicked: root.menu = ""
            }
            Item {
                id: menuCard
                visible: root.menu !== "" || opacity > 0
                SpringValue {
                    id: menuXSpring
                    target: root.menuX
                    stiffness: 700
                    ratio: 0.90
                    epsilon: 0.5
                    instant: !menuCard.visible
                }
                SpringValue {
                    id: menuYSpring
                    target: Math.min(root.menuY, panel.height - menuCard.height - 8)
                    stiffness: 700
                    ratio: 0.90
                    epsilon: 0.5
                    instant: !menuCard.visible
                }
                SpringValue {
                    id: menuScaleSpring
                    target: root.menu !== "" ? 1.0 : 0.9
                    stiffness: root.menu !== "" ? 420 : 800
                    ratio: root.menu !== "" ? 0.80 : 0.95
                    epsilon: 0.002
                }
                x: menuXSpring.value
                y: menuYSpring.value
                width: 212
                height: menuCol.implicitHeight
                transformOrigin: Item.TopLeft
                opacity: root.menu !== "" ? 1 : 0
                scale: menuScaleSpring.value
                Behavior on opacity { Fade { speed: root.menu !== "" ? "default" : "fast" } }

                Column {
                    id: menuCol
                    width: parent.width
                    spacing: 2
                    Repeater {
                        id: menuGrpRep
                        model: root.menuGroups
                        MenuGroup {
                            id: grp
                            required property var modelData
                            required property int index
                            width: menuCol.width
                            position: menuGrpRep.count === 1 ? "only" : index === 0 ? "first" : index === menuGrpRep.count - 1 ? "last" : "middle"
                            Repeater {
                                model: grp.modelData
                                MenuItem {
                                    id: entry
                                    required property var modelData
                                    required property int index
                                    width: grp.width
                                    grouped: true
                                    text: modelData.text
                                    icon: modelData.icon
                                    tone: modelData.id === "remove" || modelData.id === "out" ? "error" : "normal"
                                    Appear {
                                        shown: root.menu !== ""
                                        delay: modelData.n * 18
                                        lift: 6
                                        from: 0.96
                                        frameSpring: true
                                    }
                                    onClicked: {
                                        const t = root.target;
                                        root.menu = "";
                                        if (modelData.id === "heart") {
                                            const k = root.favKeyOf(root.menuItem);
                                            if (k !== "")
                                                AnimeRecs.toggleFavorite(k);
                                        } else if (modelData.id === "pin")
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
                                        else if (modelData.id === "connect")
                                            root.sheet = "connect";
                                        else if (modelData.id === "mal") {
                                            AnimeRecs.clearMalState();
                                            malClientField.text = "";
                                            root.sheet = "mal";
                                        } else if (modelData.id === "sync")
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

                    Appear { shown: root.sheet !== ""; lift: 16; from: 0.96; frameSpring: true }

                    RowLayout {
                        Layout.fillWidth: true
                        IconButton {
                            icon: "arrow_back"
                            style: "tonal"
                            onClicked: root.sheet = ""
                            Tooltip { text: "Back"; below: true }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            role: "titleLarge"
                            emphasized: true
                            preset: "editorial"
                            text: root.lastSheet === "fix"
                                ? (root.isManga(root.target) ? "Pick the right manga" : "Pick the right anime")
                                : root.lastSheet === "mal"
                                    ? ((AnimeRecs.sources || {}).mal === "ok" ? "MyAnimeList" : "Connect MyAnimeList")
                                    : "Connect AniList"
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
                            color: current ? Colors.secondary_container : Colors.surface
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
                                        text: [hit.modelData.year, hit.modelData.format, hit.modelData.episodes ? hit.modelData.episodes + " eps" : "", hit.modelData.volumes ? hit.modelData.volumes + " vols" : "", hit.modelData.source === "kitsu" ? "Kitsu" : ""].filter(x => x).join("  ·  ")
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
                                    preset: "clock"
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

                    // connect MyAnimeList
                    Rectangle {
                        Layout.fillWidth: true
                        visible: root.lastSheet === "mal"
                        implicitHeight: malStatusRow.implicitHeight + 20
                        radius: Motion.shapeLarge
                        color: (AnimeRecs.sources || {}).mal === "ok" ? Colors.secondary_container : Colors.surface_container_high

                        RowLayout {
                            id: malStatusRow
                            anchors.fill: parent
                            anchors.margins: 10
                            spacing: 10
                            Icon {
                                name: (AnimeRecs.sources || {}).mal === "ok" ? "check" : (AnimeRecs.sources || {}).mal === "off" ? "key" : "error"
                                size: 18
                                color: (AnimeRecs.sources || {}).mal === "ok" ? Colors.on_secondary_container
                                     : (AnimeRecs.sources || {}).mal === "off" ? Colors.on_surface_variant : Colors.error
                            }
                            StyledText {
                                Layout.fillWidth: true
                                role: "bodySmall"
                                wrapMode: Text.Wrap
                                text: (AnimeRecs.sources || {}).mal === "ok"
                                    ? "Connected — MyAnimeList recommendations are active alongside AniList. Paste a new ID below to replace it."
                                    : (AnimeRecs.sources || {}).mal === "off"
                                        ? "Optional — add a MyAnimeList client ID to combine a second recommendation pool with AniList."
                                        : "MyAnimeList status: " + String((AnimeRecs.sources || {}).mal || "error")
                                color: (AnimeRecs.sources || {}).mal === "ok" ? Colors.on_secondary_container : Colors.on_surface_variant
                            }
                        }
                    }
                    Repeater {
                        model: [
                            "Create an app at myanimelist.net/apiconfig (type Other, any redirect URL)",
                            "Paste its Client ID below — stored locally in mal-auth.json"
                        ]
                        RowLayout {
                            required property string modelData
                            required property int index
                            Layout.fillWidth: true
                            visible: root.lastSheet === "mal"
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
                                    preset: "clock"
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
                    Button {
                        visible: root.lastSheet === "mal"
                        style: "tonal"
                        icon: "open_in_new"
                        text: "Open MAL API config"
                        onClicked: Quickshell.execDetached(["librewolf", "--new-window", "https://myanimelist.net/apiconfig"])
                    }
                    TextField {
                        id: malClientField
                        Layout.fillWidth: true
                        visible: root.lastSheet === "mal"
                        label: "Client ID"
                        leadingIcon: "key"
                        onAccepted: t => AnimeRecs.saveMalClient(t)
                        Keys.onEscapePressed: root.sheet = ""
                    }
                    RowLayout {
                        visible: root.lastSheet === "mal" && AnimeRecs.malError !== ""
                        Layout.fillWidth: true
                        spacing: 6
                        Icon { name: "error"; size: 18; color: Colors.error }
                        StyledText {
                            Layout.fillWidth: true
                            role: "labelMedium"
                            wrapMode: Text.Wrap
                            text: AnimeRecs.malError
                            color: Colors.error
                        }
                    }
                    RowLayout {
                        visible: root.lastSheet === "mal" && AnimeRecs.malSaved && AnimeRecs.malError === ""
                        Layout.fillWidth: true
                        spacing: 6
                        Icon { name: "check"; size: 18; color: Colors.primary }
                        StyledText {
                            Layout.fillWidth: true
                            role: "labelMedium"
                            wrapMode: Text.Wrap
                            text: "Saved — refreshing suggestions…"
                            color: Colors.primary
                        }
                    }
                    Button {
                        visible: root.lastSheet === "mal"
                        icon: "check"
                        text: AnimeRecs.malSaving ? "Checking…" : "Save & refresh"
                        enabled: !AnimeRecs.malSaving && malClientField.text.trim() !== ""
                        onClicked: AnimeRecs.saveMalClient(malClientField.text)
                    }
                    Item { Layout.fillHeight: true; visible: root.lastSheet === "mal" }
                }
            }
        }
    }
}
