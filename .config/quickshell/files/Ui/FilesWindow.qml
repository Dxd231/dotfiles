import QtQuick
import qs
import qs.Components
import qs.Services
import "Format.js" as Format

// The Files window's content (Finder × M3E): panes on the window surface, the sidebar card, the content
// card and (Ctrl+Shift+P) the preview pane on the right; Space opens Quick Look over everything. The content
// card opens with the folder's headline (count and free space under it) and its path chips, then the folder
// (big-preview grid or list), with the floating toolbar over its bottom edge and the snackbar (undo, the
// delete ask) above that. Owns the keys. Plain QtQuick, so it could move to a standalone Qt app later;
// everything Quickshell lives in Services/ and shell.qml.
Rectangle {
    id: win

    required property var tab
    // this window's tabs (a TabSet), and the request for another window (Ctrl+N)
    required property var tabs
    signal newWindow()
    // the layout on show: rows, the justified pictures, the gallery, else the tile grid (icons and the media tiles)
    readonly property var view: tab.view === "list" ? list : tab.view === "pictures" ? pics : tab.view === "gallery" && galleryL.item ? galleryL.item : grid

    color: Colors.surface
    focus: true
    onActiveFocusChanged: if (activeFocus) Ops.refreshClipboard()

    function refocus() {
        win.forceActiveFocus();
    }

    // The rarely-open overlays (menus, cards, sheets) and the gallery are built on first use and then kept:
    // built up front they were about half of a window's ~10k objects. `want(loader)` builds one (synchronously,
    // complete before the caller opens it, so its entrance still runs) and gives the item; an unbuilt one is
    // closed, which the reads below report.
    function want(l) {
        l.active = true;
        return l.item;
    }
    readonly property bool viewMenuOpen: !!menuL.item && menuL.item.open
    readonly property bool layoutMenuOpen: !!layoutMenuL.item && layoutMenuL.item.open
    readonly property bool lookShown: !!lookL.item && lookL.item.shown
    readonly property bool infoShown: !!infoL.item && infoL.item.shown
    readonly property bool helpShown: !!helpSheetL.item && helpSheetL.item.shown
    readonly property bool hubOpen: !!sessionHubL.item && sessionHubL.item.open
    // the window's Peek for the lazy views: inside their components a bare `peek` is their own property
    readonly property var peekRef: peek
    function setViewMenu(on) {
        if (on)
            want(menuL).open = true;
        else if (menuL.item)
            menuL.item.open = false;
    }
    function setLayoutMenu(on) {
        if (on)
            want(layoutMenuL).open = true;
        else if (layoutMenuL.item)
            layoutMenuL.item.open = false;
    }
    function setLook(on) {
        if (on)
            want(lookL).shown = true;
        else if (lookL.item)
            lookL.item.shown = false;
    }
    function closeInfo() {
        if (infoL.item)
            infoL.item.close();
    }

    // while the tab is at/inside ~/Vault and the vault is not open, hide the grid and show VaultUnlockCard
    // (unless the user clicked "Show files" to move out stray unencrypted files)
    property bool showingStray: false
    readonly property bool inVault: Vault.inside(win.tab.path)
    readonly property bool vaultGated: inVault && !Vault.open && !(Vault.stray && showingStray)
    readonly property bool strayBannerShown: inVault && !Vault.open && Vault.stray && showingStray
    onInVaultChanged: if (!inVault) showingStray = false
    Connections {
        target: Vault
        function onOpenChanged() {
            if (Vault.open)
                win.showingStray = false;
        }
        function onStrayChanged() {
            if (!Vault.stray)
                win.showingStray = false;
        }
    }
    Connections {
        target: win.tab
        function onCountChanged() {
            if (win.strayBannerShown && !win.tab.loading && win.tab.count === 0) {
                win.showingStray = false;
                Vault.refresh();
            }
        }
    }

    Connections {
        target: win.tab
        function onListed(travel) {
            // a new folder opens at its top, or straight at the item it came back to (the last folder's scroll
            // kept under a new listing made the view fill every row from there up, hundreds of tiles at once)
            if (travel !== 0) {
                win.view.restore(0);
                win._land();
                if (Sessions.bannerVisible && win.tab.path !== Places.home)
                    Sessions.dismissBanner();
            }
            // a new folder slides in from the side it came from and fades up; the same one just fades
            slide.jump(travel * 36);
            slide.target = 0;
            fade.jump(travel === 0 ? 0.5 : 0);
            fade.target = 1;
            typed.text = "";
            toolbar.tucked = false;
            // a drag resting over the window now rests on whatever the new listing put under it
            if (win.dragOver)
                Qt.callLater(() => win._hover(win.dragAt.x, win.dragAt.y));
        }
        function onFeedingChanged() {
            if (!win.tab.feeding && win._landing)
                win._land();
        }
        function onRenamingChanged() {
            if (win.tab.renaming === "")
                win.refocus();
        }
    }
    // the type a listing uses, set once at the start with Japanese and Vietnamese in it (and the text pages'
    // small mono): the first folder with such names otherwise loaded the fallback fonts mid-frame (50-70 ms)
    readonly property string _warmText: "東方天空璋 漢字 ひらがな カタカナ 〜～　｜ Tiếng Việt ệặữỗờạ"
    Item {
        visible: false
        Repeater {
            model: ["labelLarge", "labelMedium", "labelSmall", "bodyMedium", "titleMedium", "headlineMedium", "headlineLarge"]
            delegate: Item {
                id: warm
                required property string modelData
                StyledText { role: warm.modelData; text: win._warmText }
                StyledText { role: warm.modelData; emphasized: true; text: win._warmText }
            }
        }
        Repeater {
            model: [6, 7, 8, 9, 10]
            delegate: Item {
                id: warmPage
                required property int modelData
                Text { font.family: Typography.familyMono; font.pixelSize: warmPage.modelData; text: win._warmText }
                Text { font.family: Typography.family; font.pixelSize: warmPage.modelData; text: win._warmText }
            }
        }
    }
    // a new folder lands on the item it opens on (going up: the folder we came out of) at once, when the feed
    // has reached it
    property bool _landing: false
    function _land() {
        _landing = tab.feeding;
        if (!_landing && tab.currentIndex >= 0 && view.reveal)
            view.reveal(tab.currentIndex, true);
    }
    // switching tabs: the old tab keeps its scroll, the new one gets its own back and slides in from the side
    // its pill sits on
    property var _shownTab: null
    onTabChanged: {
        win.closeInfo();
        const old = _shownTab;
        _shownTab = tab;
        win.setLook(false);
        if (!old || !tab)
            return;
        old.renaming = "";
        const d = win.tabs.list.indexOf(tab) > win.tabs.list.indexOf(old) ? 1 : -1;
        slide.jump(d * 36);
        slide.target = 0;
        fade.jump(0.5);
        fade.target = 1;
        typed.text = "";
        toolbar.tucked = false;
        const t = tab;
        Qt.callLater(() => {
            if (win.tab === t)
                win.view.restore(t.scroll);
            if (win.dragOver)
                win._hover(win.dragAt.x, win.dragAt.y);
        });
    }
    Component.onCompleted: _shownTab = tab

    // the line under the headline: what is in the folder, what a filter keeps, or how a search is going
    readonly property string statusPrimary: {
        const t = tab, n = t.treeOn ? t.listing.length : t.count;  // the tree's open folder rows aren't counted
        if (t.deepActive) {
            const where = t.scope === "home" ? "Home" : t.name;
            if (t.searching)
                return "Searching " + where + "…  " + n + " found";
            return (n === 1 ? "1 result" : n + " results") + " in " + where + (t.capped ? "  ·  showing the first " + n : "");
        }
        if (t.filtering)
            return n + " of " + t.listing.length + (t.listing.length === 1 ? " item" : " items");
        if (t.isRecents)
            return (n === 1 ? "1 file" : n + " files") + " opened lately";
        if (t.isDevice)
            return (n === 1 ? "1 item" : n + " items") + " received from " + t.deviceName;
        if (t.isTag)
            return (n === 1 ? "1 item" : n + " items") + " tagged “" + t.tagName + "”";
        return n === 1 ? "1 item" : n + " items";
    }
    readonly property bool showFreeSpace: !tab.deepActive && !tab.filtering && !tab.isVirtual && tab.total > 0
    readonly property string status: statusPrimary + (showFreeSpace ? "  ·  " + Format.size(tab.free) + " free" : "")

    // a LocalSend device's icon by its fingerprint (nearby or remembered)
    function _deviceIcon(fp) {
        const d = Nearby.devices.find(x => x.fingerprint === fp) || Nearby.known.find(x => x.fingerprint === fp);
        return Nearby.iconOf(d ? d.deviceType : "");
    }

    // ---- preview: the selected item (or the open folder) for the preview pane and Quick Look
    readonly property var _entry: tab.entryAt(tab.currentIndex)
    Peek {
        id: peek
        path: win._entry ? win._entry.path : win.tab.isVirtual ? "" : win.tab.path
        kind: win._entry ? win._entry.kind : "folder"
        active: Places.prefs.preview || win.lookShown || win.infoShown || win.tab.view === "gallery"
    }
    // a refreshed listing may mean the file itself changed
    Connections {
        target: win.tab
        function onEntriesChanged() { peek.refresh(); }
        function onPathChanged() {
            win.setLook(false);
            win.closeInfo();
            fabMenu.expanded = false;
        }
        function onSelCountChanged() {
            fabMenu.expanded = false;
        }
    }
    // the next / previous item (Quick Look's ←/→)
    function step(d) {
        _move(tab.currentIndex < 0 ? 0 : tab.currentIndex + d);
    }
    function openSearch() {
        searchBar.open();
    }
    function showInfo() {
        win.setLook(false);
        win.want(infoL).show(tab);
    }
    function toggleLook() {
        win.setLook(!win.lookShown && tab.currentIndex >= 0);
    }
    // the preview pane's width springs open and shut. M3 puts a supporting pane beside the content only in
    // expanded windows (840 and up); narrower, it stays folded and the setting waits
    readonly property bool previewFits: width >= 840
    SpringValue {
        id: previewW
        target: Places.prefs.preview && win.previewFits ? previewPane.bodyWidth : 0
        stiffness: 500
        ratio: 0.9
    }
    // the sidebar folds into a rail under 840 (M3 medium widths), springing between the two
    SpringValue {
        id: sideW
        target: side.rail ? 80 : 232
        stiffness: 500
        ratio: 0.9
    }
    SpringValue { id: slide; stiffness: 380; ratio: 0.8 }
    SpringValue { id: fade; stiffness: 1600; ratio: 1; epsilon: 0.002; Component.onCompleted: jump(1) }

    // a new view starts at its own scroll position: show the toolbar again
    onViewChanged: {
        toolbar.tucked = false;
        _lastScroll = view.scrollY;
    }
    // the toolbar tucks away while scrolling down and returns on the way up or near the top
    property real _lastScroll: 0
    Connections {
        target: win.view
        function onScrollYChanged() {
            // remembered per tab (not while a switch swaps the model under the view)
            if (win._shownTab === win.tab)
                win.tab.scroll = win.view.contentY;
            const y = win.view.scrollY, d = y - win._lastScroll;
            if (y < 24)
                toolbar.tucked = false;
            else if (d > 6)
                toolbar.tucked = true;
            else if (d < -6)
                toolbar.tucked = false;
            if (Math.abs(d) > 6 || y < 24)
                win._lastScroll = y;
        }
    }

    Item {
        id: shell
        anchors.fill: parent
        Appear { frameSpring: true; lift: 12; from: 0.97 }

        Sidebar {
            id: side
            tab: win.tab
            x: 12
            y: 12
            // a pin pulled out of it (or the rail's tooltip) rides over the panes
            z: lift || tipShown ? 10 : 0
            rail: win.width < 840
            width: sideW.value
            height: parent.height - 24
            dropKey: win.dropKey
            pinDropAt: win.dropMode === "pin" ? win.dropTarget.at : -1
            pinDropLabel: win.dropMode !== "pin" ? "" : win.dragPaths.length === 1 ? Places._name(win.dragPaths[0]) : win.dragPaths.length + " folders"
            onGo: p => {
                win.tab.go(p, "in");
                win.refocus();
            }
            onVaultCreateAsked: win.openVaultCreate()
            onMenuAsked: (place, at) => win.openPlaceMenu(place, side.mapToItem(win, at.x, at.y))
            onEjectAsked: p => win.eject(p)
            onEditDone: win.refocus()
        }

        // the preview pane (a supporting pane) on the trailing side
        PreviewPane {
            id: previewPane
            tab: win.tab
            peek: peek
            x: parent.width - 12 - width
            y: 12
            width: previewW.value
            height: parent.height - 24
            visible: width > 0.5
            onQuickAction: (action, path) => win.runQuickAction(action, [path])
        }

        // the content pane
        Rectangle {
            id: pane
            anchors.left: side.right
            anchors.leftMargin: 12
            anchors.right: parent.right
            anchors.rightMargin: 12 + previewW.value + Math.min(12, previewW.value)
            anchors.top: parent.top
            anchors.topMargin: 12
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 12
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_low
            clip: true

            // the tabs, folded in once there are two
            Collapse {
                id: tabs
                x: 12
                y: 12
                width: parent.width - 24
                open: win.tabs.open.length > 1
                frameSpring: true
                TabStrip {
                    id: tabStrip
                    tabs: win.tabs
                    dropKey: win.dropKey
                }
            }

            // the surface's one emphasized element: the folder's place glyph on a semantic symmetric M3E shape,
            // which morphs by place type and turns 40° on its spring each time the folder changes
            Item {
                id: hero
                x: 28
                y: header.y + 4
                width: 64
                height: 64
                property int turns: 0
                // a coloured tag's view wears its colour (with dark or light ink to suit it)
                readonly property bool _tagged: win.tab.isTag && Tags.keyOf(win.tab.tagName) !== ""
                readonly property color fill: _tagged ? Tags.colorOf(win.tab.tagName) : Colors.primary_container
                readonly property color ink: _tagged ? (fill.hslLightness > 0.6 ? "#1d1b16" : "white") : Colors.on_primary_container
                readonly property string shape: {
                    const t = win.tab, p = t.path;
                    if (p === Places.home)
                        return "clover4";
                    if (Vault.inside(p))
                        return Vault.open ? "arch" : "cookie9";
                    if (t.isRecents)
                        return "sunny";
                    if (t.isTag)
                        return "flower";
                    if (t.inTrash)
                        return "burst";
                    if (t.isDevice)
                        return "softBurst";
                    return "cookie9";
                }
                readonly property string icon: {
                    const t = win.tab, p = t.path;
                    if (t.isRecents)
                        return "schedule";
                    if (t.isDevice)
                        return win._deviceIcon(t.deviceFp);
                    if (t.isTag)
                        return "label";
                    if (t.inTrash)
                        return "delete";
                    if (p === Places.home)
                        return "home";
                    if (Vault.inside(p))
                        return Vault.open ? "lock_open" : "lock";
                    const b = Places.favorites.find(f => f.path === p) || Places.disks.find(d => d.path === p);
                    return b && b.icon ? b.icon : "folder";
                }
                Connections {
                    target: win.tab
                    function onPathChanged() {
                        hero.turns++;
                    }
                }
                // a new place glyph pops in on its spring
                onIconChanged: {
                    glyphPop.value = 0.6;
                    glyphPop.fling(1, 0);
                }
                SpringValue {
                    id: heroSpin
                    target: hero.turns * 40
                    stiffness: 260
                    ratio: 0.6
                    epsilon: 0.05
                }
                ShapeBadge {
                    anchors.fill: parent
                    calmRest: false
                    ownHover: false
                    shapeRest: hero.shape
                    shapeActive: hero.shape
                    turn: heroSpin.value
                    color: hero.fill
                }
                Icon {
                    id: heroGlyph
                    anchors.centerIn: parent
                    name: hero.icon
                    size: 28
                    color: hero.ink
                    Behavior on color { ColorFade {} }
                    scale: glyphPop.value
                    SpringValue {
                        id: glyphPop
                        target: 1
                        stiffness: 700
                        ratio: 0.5
                        epsilon: 0.002
                    }
                }
            }

            // headline: the folder's name, what is in it, where it is
            Column {
                id: header
                x: hero.x + hero.width + 16
                y: 20 + tabs.height
                width: parent.width - 28 - x
                spacing: 4
                SwapText {
                    id: headName
                    // under a search that took the whole row it keeps its last width and fades away (the path
                    // chips still name the folder)
                    width: parent.width - (searchBar.over && searchBar.active ? (searchBar.collapsed ? 40 : 216) : searchBar.width) - 16
                    opacity: searchBar.over && searchBar.active ? 0 : 1
                    Behavior on opacity { Fade {} }
                    role: "headlineLarge"
                    emphasized: true
                    elide: Text.ElideMiddle
                    value: win.tab.name
                }
                // a search over the whole row: the lines below step down so the 40 px pill doesn't sit on them
                Item {
                    width: 1
                    SpringValue {
                        id: searchStep
                        target: searchBar.over && searchBar.active ? 8 : 0
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.1
                    }
                    height: searchStep.value
                }
                Row {
                    id: statusRow
                    spacing: 10
                    SwapText {
                        id: statusText
                        anchors.verticalCenter: parent.verticalCenter
                        role: "bodyMedium"
                        preset: "clock"
                        color: Colors.on_surface_variant
                        value: win.status
                    }
                    // typing filtered this folder only: one tap walks the folders below too
                    Clickable {
                        id: deepAsk
                        anchors.verticalCenter: parent.verticalCenter
                        readonly property bool on: win.tab.words.length > 0 && !win.tab.deepActive && !win.tab.isVirtual
                        implicitHeight: 28
                        implicitWidth: askRow.implicitWidth + 24
                        restRadius: height / 2
                        color: Colors.secondary_container
                        contentColor: Colors.on_secondary_container
                        opacity: on ? 1 : 0
                        visible: opacity > 0.01
                        scale: 0.9 + 0.1 * opacity
                        Behavior on opacity { Fade {} }
                        onClicked: {
                            win.tab.startDeep();
                            win.refocus();
                        }
                        Row {
                            id: askRow
                            anchors.centerIn: parent
                            spacing: 8
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                preset: "badge"
                                color: deepAsk.contentColor
                                // a narrow headline keeps the short word, so the chip stays inside the pane
                                text: statusText.implicitWidth + 12 + 230 > header.width ? "Subfolders" : "Search subfolders"
                            }
                            KeyCap {
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Enter"
                                tint: deepAsk.contentColor
                            }
                        }
                    }
                    // typed so far (type to select), as a keycap
                    KeyCap {
                        id: typed
                        anchors.verticalCenter: parent.verticalCenter
                        opacity: text !== "" ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                    }
                }
                Item { width: 1; height: 4 }
                Row {
                    width: parent.width
                    spacing: 8

                    PathBar {
                        id: path
                        tab: win.tab
                        dropKey: win.dropKey
                        width: parent.width - (vaultLockPill.visible ? vaultLockPill.implicitWidth + 8 : 0)
                        onGo: p => win.tab.go(p, "in")
                        onDone: win.refocus()
                    }

                    Button {
                        id: vaultLockPill
                        anchors.verticalCenter: parent.verticalCenter
                        readonly property bool shown: win.inVault && Vault.open
                        size: "s"
                        style: "tonal"
                        color: Colors.tertiary_container
                        contentColor: Colors.on_tertiary_container
                        icon: "lock"
                        text: Vault.state === "locking" ? "Locking…" : "Lock"
                        enabled: shown && Vault.state !== "locking"
                        opacity: shown ? 1 : 0
                        scale: 0.9 + 0.1 * opacity
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                        Tooltip {
                            text: "Lock Vault"
                            keys: "⇧Ctrl L"
                            position: "below"
                        }
                        onClicked: win.lockVault()
                    }
                }
                // what a search covers, folded in while a search is open
                Collapse {
                    id: chipsRow
                    width: parent.width
                    open: win.tab.searchOpen || win.tab.filtering
                    frameSpring: true
                    SearchChips {
                        tab: win.tab
                    }
                }
                // Smart Resume Banner (non-intrusive offer on bare fresh launch)
                ResumeBanner {
                    id: resumeBanner
                    width: parent.width
                    onPickRequested: s => win.want(sessionHubL).show(s)
                }
            }

            // the search pill, at the headline's right edge
            SearchBar {
                id: searchBar
                tab: win.tab
                // the name would be cut beside the full pill: fold the pill into a round button
                collapsed: headName.implicitWidth > header.width - 216 - 16
                // searching: up to 360 beside the name; when the name wouldn't fit beside that, the whole row
                readonly property real _beside: Math.min(360, header.width * 0.6)
                readonly property bool over: headName.implicitWidth + 16 + _beside > header.width
                openWidth: over ? header.width : _beside
                x: header.x + header.width - width
                // centred on the name's 40 px line
                y: header.y
                z: 5
                onRelease: win.refocus()
                onShortcut: e => win.handleKey(e)
            }

            Item {
                id: stage
                anchors.top: header.bottom
                anchors.topMargin: 8
                anchors.bottom: parent.bottom
                anchors.left: parent.left
                anchors.right: parent.right

                Item {
                    width: stage.width
                    y: strayBanner.visible ? strayBanner.height + 12 : 0
                    height: Math.max(0, stage.height - y)
                    x: slide.value
                    opacity: win.vaultGated ? 0 : fade.value
                    enabled: !win.vaultGated
                    visible: opacity > 0.01
                    Behavior on opacity { Fade { speed: "default" } }

                    FileGrid {
                        id: grid
                        anchors.fill: parent
                        tab: win.tab
                        dropKey: win.dropKey
                        onDragPrepared: dragger.prepare(win.tab)
                        onDragRequested: dragger.start()
                        onPointerUsed: win.refocus()
                        onTabRequested: p => win.tabs.add(p, false)
                        onMenuRequested: (i, at) => win.openMenu(i, at)
                        onReadRequested: p => Reader.read(p)
                        opacity: shown ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade { speed: "default" } }
                    }
                    PictureGrid {
                        id: pics
                        anchors.fill: parent
                        tab: win.tab
                        shown: win.tab.view === "pictures"
                        dropKey: win.dropKey
                        onDragPrepared: dragger.prepare(win.tab)
                        onDragRequested: dragger.start()
                        onPointerUsed: win.refocus()
                        onTabRequested: p => win.tabs.add(p, false)
                        onMenuRequested: (i, at) => win.openMenu(i, at)
                        opacity: shown ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade { speed: "default" } }
                    }
                    // built the first time a tab shows the gallery, then kept; it shows a turn after it is built,
                    // so it fades in like the other layouts
                    Loader {
                        id: galleryL
                        property bool used: false
                        property bool ready: false
                        anchors.fill: parent
                        active: used || win.tab.view === "gallery"
                        onLoaded: {
                            used = true;
                            Qt.callLater(() => galleryL.ready = true);
                        }
                        sourceComponent: Component {
                            Gallery {
                                tab: win.tab
                                peek: win.peekRef
                                shown: galleryL.ready && win.tab.view === "gallery"
                                dropKey: win.dropKey
                                onDragPrepared: dragger.prepare(win.tab)
                                onDragRequested: dragger.start()
                                onPointerUsed: win.refocus()
                                onTabRequested: p => win.tabs.add(p, false)
                                onMenuRequested: (i, at) => win.openMenu(i, at)
                                opacity: shown ? 1 : 0
                                visible: opacity > 0.01
                                Behavior on opacity { Fade { speed: "default" } }
                            }
                        }
                    }
                    FileList {
                        id: list
                        anchors.fill: parent
                        tab: win.tab
                        dropKey: win.dropKey
                        onDragPrepared: dragger.prepare(win.tab)
                        onDragRequested: dragger.start()
                        onPointerUsed: win.refocus()
                        onTabRequested: p => win.tabs.add(p, false)
                        onMenuRequested: (i, at) => win.openMenu(i, at)
                        onSortBy: key => {
                            if (Places.prefs.sort === key)
                                Places.set("desc", !Places.prefs.desc);
                            else
                                Places.set("sort", key);
                        }
                        opacity: win.tab.view === "list" ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade { speed: "default" } }
                    }
                }

                // a drop on the folder itself: the content tints
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: 4
                    radius: Motion.shapeExtraLarge - 4
                    color: Qt.alpha(Colors.primary, 0.08)
                    opacity: win.dropKey === "here" && win.dropMode !== "" ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { Fade { speed: "default" } }
                }

                // waiting on a slow disk: show the loading indicator after a beat, not on every quick listing
                LoadingIndicator {
                    anchors.centerIn: parent
                    visible: opacity > 0.01
                    opacity: slow.on ? 1 : 0
                    Behavior on opacity { Fade {} }
                }
                Timer {
                    id: slow
                    property bool on: false
                    interval: 250
                    running: win.tab.loading
                    onRunningChanged: if (!running) on = false
                    onTriggered: on = true
                }

                // stray plain files banner (shown only after "Show files" on the locked Vault card)
                Rectangle {
                    id: strayBanner
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    anchors.topMargin: 4
                    height: strayBannerRow.implicitHeight + 16
                    radius: Motion.shapeLarge
                    color: Colors.error_container
                    opacity: win.strayBannerShown ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }

                    Row {
                        id: strayBannerRow
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 16
                        anchors.rightMargin: 10
                        spacing: 12

                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "warning"
                            size: 20
                            filled: true
                            color: Colors.on_error_container
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(80, parent.width - 32 - strayBackBtn.implicitWidth - 12)
                            role: "bodyMedium"
                            emphasized: true
                            color: Colors.on_error_container
                            wrapMode: Text.WordWrap
                            text: "Unencrypted files in ~/Vault — move or delete them to unlock"
                        }
                        Button {
                            id: strayBackBtn
                            anchors.verticalCenter: parent.verticalCenter
                            size: "xs"
                            style: "filled"
                            color: Colors.on_error_container
                            contentColor: Colors.error_container
                            icon: "lock"
                            text: "Back to unlock"
                            onClicked: {
                                win.showingStray = false;
                                Vault.refresh();
                            }
                        }
                    }
                }

                // empty folder, a folder that can't be read, or no helper at all
                Column {
                    id: note
                    readonly property string kind: win.vaultGated ? ""
                        : Fs.missing ? "missing" : win.tab.error !== "" ? "error"
                        : win.tab.filtering && win.tab.count === 0 && !win.tab.searching && !win.tab.loading ? "none"
                        : !win.tab.filtering && !win.tab.loading && win.tab.count === 0 && Fs.ready ? "empty" : ""
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -32
                    spacing: 12
                    opacity: kind !== "" ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { Fade { speed: "default" } }
                    // nothing here: a still ghost (the empty-state shape); a problem: a rounded square, morphing between
                    Item {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 96
                        height: 96
                        Appear { shown: note.kind !== ""; frameSpring: true }
                        ShapeIcon {
                            readonly property bool calm: note.kind === "empty" || note.kind === "none"
                            anchors.fill: parent
                            shape: calm ? "ghostish" : "square"
                            color: calm ? Colors.surface_container_high : Colors.error_container
                            icon: note.kind === "empty" ? (win.tab.isTag ? "label" : win.tab.isRecents ? "schedule" : win.tab.isDevice ? win._deviceIcon(win.tab.deviceFp) : "folder_open") : note.kind === "none" ? "search_off" : note.kind === "missing" ? "build" : "folder_off"
                            iconSize: 44
                            iconColor: calm ? Colors.on_surface_variant : Colors.on_error_container
                        }
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "titleMedium"
                        preset: "editorial"
                        emphasized: note.kind !== "empty" && note.kind !== "none"
                        text: note.kind === "none" ? "Nothing matches" : note.kind === "missing" ? "The file helper isn't installed"
                            : note.kind === "error" ? (/os error 13/.test(win.tab.error) ? "You can't open this folder"
                                                     : /os error 2\b/.test(win.tab.error) ? "This folder doesn't exist" : "This folder can't be read")
                            : win.tab.isRecents ? "Nothing opened lately" : win.tab.isDevice ? "Nothing received from " + win.tab.deviceName + " yet" : win.tab.isTag ? "Nothing is tagged “" + win.tab.tagName + "”" : "This folder is empty"
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "bodyMedium"
                        color: Colors.on_surface_variant
                        text: note.kind === "none" ? (win.tab.deepActive || win.tab.isVirtual ? "Try other words, or take a filter off" : "Press Enter to look in the folders below too")
                            : note.kind === "missing" ? "Run files/install.sh, then open Finder again"
                            : note.kind === "error" ? win.tab.error.replace(/ \(os error \d+\)$/, "") : ""
                        visible: text !== ""
                    }
                }

                // lazy Vault unlock card (built on first visit to a locked/uncreated Vault, kept thereafter)
                Loader {
                    id: vaultUnlockL
                    property bool used: false
                    anchors.fill: parent
                    active: used || win.vaultGated
                    onLoaded: used = true
                    sourceComponent: Component {
                        VaultUnlockCard {
                            shown: win.vaultGated
                            onCreateRequested: win.openVaultCreate()
                            onForgotRequested: win.openVaultPassword("recover")
                            onShowStrayRequested: {
                                win.showingStray = true;
                                win.tab.reload(true);
                                win.refocus();
                            }
                        }
                    }
                }
            }

            // the snackbar / delete ask, just above the toolbar (it drops to the toolbar's place while that is tucked away)
            Snackbar {
                id: snackbar
                tab: win.tab
                anchors.horizontalCenter: parent.horizontalCenter
                width: implicitWidth
                maxWidth: Math.min(560, pane.width - 32)
                y: parent.height - 16 - height - snackLift.value
                SpringValue {
                    id: snackLift
                    target: toolbar.tucked && !win.viewMenuOpen && !toolbar.selecting ? 0 : 64 + 8
                    stiffness: 380
                    ratio: 0.8
                }
            }

            FloatingToolbar {
                id: toolbar
                tab: win.tab
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 16
                opacity: win.vaultGated ? 0 : 1
                visible: opacity > 0.01
                enabled: !win.vaultGated
                Behavior on opacity { Fade {} }
                maxWidth: Math.max(0, pane.width - 32)
                menuOpen: win.viewMenuOpen
                layoutOpen: win.layoutMenuOpen
                fabMenuOpen: fabMenu.expanded
                onMenu: {
                    win.setLayoutMenu(false);
                    fabMenu.expanded = false;
                    win.setViewMenu(!win.viewMenuOpen);
                }
                onLayouts: {
                    win.setViewMenu(false);
                    fabMenu.expanded = false;
                    win.setLayoutMenu(!win.layoutMenuOpen);
                }
                previewOpen: Places.prefs.preview && win.previewFits
                previewEnabled: win.previewFits
                onPreview: Places.set("preview", !Places.prefs.preview)
                moreOpen: itemMenu.open && itemMenu.up
                onPin: win.pinSelection()
                onFabAction: id => win.runFabAction(id)
                onFabMenuToggle: p => win.toggleFabMenu(toolbar.mapToItem(win, p.x, p.y))
                onTags: p => win.want(tagCardL).show(win.tab, win.tab.selectedPaths(), toolbar.mapToItem(win, p.x, p.y - 8), true)
                onMore: p => {
                    fabMenu.expanded = false;
                    const at = toolbar.mapToItem(win, p.x, p.y - 8);
                    win.openMenu(-2, at);
                }
            }
        }
    }

    Loader {
        id: menuL
        anchors.fill: parent
        active: false
        sourceComponent: Component {
            ViewMenu {
                id: menu
                up: true
                centered: true
                inVault: win.inVault
                anchorPoint: Qt.point(pane.x + pane.width / 2, pane.y + pane.height - 16 - 64 - 8)
                onClosed: open = false
                onOpenChanged: if (!open) win.refocus()
                onHelpRequested: win.want(helpSheetL).open()
                onVaultIdleSelected: v => win.setVaultIdle(v)
            }
        }
    }

    Loader {
        id: layoutMenuL
        anchors.fill: parent
        active: false
        sourceComponent: Component {
            LayoutMenu {
                id: layoutMenu
                tab: win.tab
                up: true
                centered: true
                anchorPoint: Qt.point(pane.x + pane.width / 2, pane.y + pane.height - 16 - 64 - 8)
                onClosed: open = false
                onOpenChanged: if (!open) win.refocus()
            }
        }
    }

    FileMenu {
        id: itemMenu
        anchors.fill: parent
        z: 150
        onClosed: open = false
        onOpenChanged: if (!open) win.refocus()
        onTriggered: id => win.act(id)
    }

    // Upward M3E FabMenu blooming 8 px above the toolbar's detached FAB (right-click or Quick Actions)
    property point fabMenuAnchor: Qt.point(0, 0)
    Item {
        id: fabMenuOverlay
        anchors.fill: parent
        z: 155
        visible: fabMenu.showing

        MouseArea {
            anchors.fill: parent
            enabled: fabMenu.expanded
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: fabMenu.expanded = false
        }

        FabMenu {
            id: fabMenu
            direction: "up"
            alignment: "right"
            containerColor: toolbar.selecting ? Colors.tertiary_container : Colors.primary_container
            contentColor: toolbar.selecting ? Colors.on_tertiary_container : Colors.on_primary_container
            x: Math.max(16, Math.min(parent.width - width - 16, win.fabMenuAnchor.x - width))
            y: Math.max(16, win.fabMenuAnchor.y - 8 - height)
            onTriggered: key => {
                fabMenu.expanded = false;
                win.runFabAction(key);
            }
            onExpandedChanged: if (!expanded) win.refocus()
        }
    }

    // lazy Vault create flow modal (built on first use, kept alive for the 60s clipboard clear timer)
    Loader {
        id: vaultCreateL
        anchors.fill: parent
        z: 185
        active: false
        sourceComponent: Component {
            VaultCreateCard {
                onClosed: win.refocus()
            }
        }
    }

    // lazy Vault Change / Forgot password modal
    Loader {
        id: vaultPwL
        anchors.fill: parent
        z: 185
        active: false
        sourceComponent: Component {
            VaultPasswordCard {
                onClosed: win.refocus()
            }
        }
    }

    // the tag card ("Tags…"): takes the keys while it is open
    Loader {
        id: tagCardL
        anchors.fill: parent
        z: 150
        active: false
        sourceComponent: Component {
            TagCard {
                id: tagCard
                onClosed: win.refocus()
            }
        }
    }

    // Send to device (LocalSend): nearby devices, tap one to send the items
    Loader {
        id: shareCardL
        anchors.fill: parent
        z: 150
        active: false
        sourceComponent: Component {
            ShareCard {
                id: shareCard
                onClosed: win.refocus()
            }
        }
    }

    // Image Convert & Resize modal dialog
    Loader {
        id: imageToolCardL
        anchors.fill: parent
        z: 150
        active: false
        sourceComponent: Component {
            ImageToolCard {
                id: imageToolCard
                onClosed: win.refocus()
            }
        }
    }

    // Remove Background model selector dialog
    Loader {
        id: removeBgCardL
        anchors.fill: parent
        z: 150
        active: false
        sourceComponent: Component {
            RemoveBgCard {
                id: removeBgCard
                onClosed: win.refocus()
            }
        }
    }

    // Video Tools modal dialog (Convert / Extract Audio / GIF / Trim)
    Loader {
        id: videoToolCardL
        anchors.fill: parent
        z: 150
        active: false
        sourceComponent: Component {
            VideoToolCard {
                id: videoToolCard
                onClosed: win.refocus()
            }
        }
    }

    // Go to folder (Ctrl+Shift+G): a path card with folder completion; it takes the keys while it is open
    Loader {
        id: goToL
        anchors.fill: parent
        z: 150
        active: false
        sourceComponent: Component {
            GoToCard {
                id: goTo
                onClosed: win.refocus()
            }
        }
    }

    // Modal Session Hub (Ctrl+Shift+S / FAB menu / Resume Banner "Pick…")
    Loader {
        id: sessionHubL
        anchors.fill: parent
        z: 160
        active: false
        sourceComponent: Component {
            SessionHubCard {
                id: sessionHub
                onClosed: win.refocus()
            }
        }
    }

    function toggleSessionHub() {
        if (win.hubOpen)
            sessionHubL.item.close();
        else
            win.want(sessionHubL).show(null);
    }

    // Get Info (Ctrl+I): a modal side sheet under the menus and the tag card (its "Tags…" opens over it)
    Loader {
        id: infoL
        anchors.fill: parent
        z: 140
        active: false
        sourceComponent: Component {
            InfoSheet {
                id: info
                peek: win.peekRef
                onClosed: win.refocus()
                onRefocus: win.refocus()
                onTagsRequested: (ps, at) => win.want(tagCardL).show(info.tab, ps, win.mapFromItem(null, at.x, at.y), false)
            }
        }
    }

    // Quick Look: over everything, the window still owns the keys
    Loader {
        id: lookL
        anchors.fill: parent
        z: 200
        active: false
        sourceComponent: Component {
            QuickLookSheet {
                id: look
                peek: win.peekRef
                onCloseRequested: shown = false
                onOpenRequested: {
                    shown = false;
                    win.tab.open(win.tab.currentIndex);
                }
                onShownChanged: if (!shown) win.refocus()
            }
        }
    }

    // Keyboard shortcuts & help cheat sheet (? or F1, or View menu)
    Loader {
        id: helpSheetL
        anchors.fill: parent
        z: 205
        active: false
        sourceComponent: Component {
            HelpSheet {
                id: helpSheet
                onClosed: win.refocus()
            }
        }
    }

    // "this name is taken" during a copy or move: over everything (Quick Look and the menus give way to it)
    ConflictDialog {
        id: conflict
        anchors.fill: parent
        z: 210
        onShownChanged: {
            if (shown) {
                win.setLook(false);
                if (helpSheetL.item)
                    helpSheetL.item.shown = false;
                win.setViewMenu(false);
                itemMenu.open = false;
            } else {
                win.refocus();
            }
        }
    }

    // ---- drag and drop. Drags start from the one DragSource; drops land on one DropArea over the whole window
    // (nested ones flicker as the pointer crosses them), which asks the regions what is under the pointer:
    // a sidebar place, a tab, a path chip, a folder tile/row, else the open folder. The target lights up, the
    // pill says what a drop does, and resting on a folder or tab for 700 ms opens it (spring-loaded); a drag
    // that ends without a drop here springs the tabs back to where they were.
    DragSource {
        id: dragger
        onFinished: action => {
            // a drag from here that wasn't dropped here: dropped in another app, or let go of nowhere
            if (!win._droppedHere)
                win._springBack();
            win._endDrag();
        }
    }
    // what is being dragged over the window (paths), whether it came from here, and what the keys ask for
    property var dragPaths: []
    property bool dragOurs: false
    property string dragForced: ""
    property bool dragOver: false
    property point dragAt
    // the target under the pointer: { key, path, label, here, trash, spring, tab } or null
    property var dropTarget: null
    readonly property string dropKey: dropTarget ? dropTarget.key : ""
    // what a drop does here: "move", "copy", "trash", "" (nothing: the items themselves, a folder into itself, …)
    readonly property string dropMode: {
        const t = dropTarget, ps = dragPaths;
        Ops.devs;
        if (!t || !ps.length)
            return "";
        // a seam between the Favorites: folders only (asked of the helper as the drag comes in)
        if (t.pin)
            return ps.every(p => Ops.isDir[p] === true && Places.canPin(p)) ? "pin" : "";
        // a LocalSend device in the sidebar: send them (a copy, never a move)
        if (t.device !== undefined)
            return "send";
        // a tag in the sidebar: tag them (unless they all have it)
        if (t.tag !== undefined)
            return ps.every(p => _hasTag(p, t.tag)) ? "" : "tag";
        if (t.trash || Places.trash !== "" && (t.path === Places.trash || t.path.startsWith(Places.trash + "/")))
            return ps.every(p => Places.isTrashDir(Ops._dir(p))) ? "" : "trash";
        // Recents, a tag's files and a device's are lists, not folders: nothing is dropped in
        if (t.path === Places.recents || Tags.isTagPath(t.path) || Nearby.isDevicePath(t.path))
            return "";
        for (const p of ps)
            if (t.path === p || t.path.startsWith(p + "/"))
                return "";
        const mode = Ops.dropMode(ps, t.path, dragForced);
        // back into the folder they're in: only a copy (a duplicate) does anything
        if (ps.every(p => Ops._dir(p) === t.path))
            return mode === "copy" && dragForced === "copy" ? "copy" : "";
        return mode;
    }
    // whether a dragged path already has a tag (as far as the open listing knows; other apps' files: no)
    function _hasTag(p, tag) {
        const e = tab.entries.find(x => x.path === p);
        return !!e && (e.tags || []).indexOf(tag) >= 0;
    }
    readonly property string dropText: {
        const t = dropTarget;
        if (!t || dropMode === "")
            return "";
        if (dropMode === "trash")
            return "Move to the Trash";
        if (dropMode === "pin")
            return "Add to Favorites";
        if (dropMode === "tag")
            return "Tag “" + t.tag + "”";
        if (dropMode === "send")
            return "Send to " + t.label;
        if (dragPaths.every(p => Ops._dir(p) === t.path))
            return "Duplicate";
        return (dropMode === "move" ? "Move to " : "Copy to ") + t.label;
    }
    property bool _droppedHere: false
    // where the tabs were before the first spring: [{ tab, path, back, forward }] and the tab that was shown
    property var _springFrom: []
    property var _springTab: null

    function _paths(urls) {
        const out = [];
        for (let i = 0; i < urls.length; i++) {
            const u = urls[i].toString();
            if (!u.startsWith("file://"))
                continue;
            let p = decodeURIComponent(u.slice(7));
            // file://host/path: keep the path
            if (!p.startsWith("/"))
                p = p.slice(p.indexOf("/"));
            p = p.replace(/\/+$/, "") || "/";
            out.push(p);
        }
        return out;
    }
    // the region under (x, y) in window coordinates
    function _targetAt(x, y) {
        const inside = it => {
            if (!it || !it.visible)
                return false;
            const p = win.mapToItem(it, x, y);
            return p.x >= 0 && p.y >= 0 && p.x < it.width && p.y < it.height;
        };
        const ask = it => {
            const p = win.mapToItem(it, x, y);
            return it.dropAt(p.x, p.y);
        };
        if (inside(side))
            return ask(side);
        // search results come from many folders: the open one is no place to drop
        const here = tab.scattered ? null : { key: "here", path: tab.path, label: tab.name, here: true };
        if (inside(tabs) && tabs.open)
            return ask(tabStrip) || here;
        if (inside(path))
            return ask(path) || here;
        if (inside(stage))
            return ask(view);
        if (inside(pane))
            return here;
        return null;
    }
    function _hover(x, y) {
        dragAt = Qt.point(x, y);
        const t = _targetAt(x, y);
        if ((t ? t.key : "") !== dropKey) {
            dropTarget = t;
            if (t)
                Ops.learnDevs([t.path]);
            if (t && t.spring)
                springTimer.restart();
            else
                springTimer.stop();
        } else if (t && dropTarget && (t.path !== dropTarget.path || t.label !== dropTarget.label)) {
            // the same spot over a new folder (after a spring): new words, the timer runs on
            dropTarget = t;
            Ops.learnDevs([t.path]);
        }
        // resting near the top or bottom of the folder: scroll on, faster the closer it gets
        const v = win.mapToItem(stage, x, y);
        dragScroll.speed = !t || v.x < 0 || v.x > stage.width ? 0 : v.y < 48 && v.y > -24 ? -(48 - v.y) : v.y > stage.height - 48 && v.y < stage.height ? v.y - (stage.height - 48) : 0;
    }
    function _spring() {
        const t = dropTarget;
        if (!t || !t.spring)
            return;
        if (t.tab && t.tab === tab)
            return;
        if (!_springTab)
            _springTab = tab;
        // each tab a spring touches remembers where it was, once
        const at = t.tab || tab;
        if (!_springFrom.some(f => f.tab === at))
            _springFrom = _springFrom.concat([{ tab: at, path: at.path, back: at.back, forward: at.forward }]);
        if (t.tab)
            win.tabs.current = t.tab;
        else
            tab.go(t.path, "in");
    }
    function _springBack() {
        for (const f of _springFrom) {
            if (f.tab.closing)
                continue;
            if (f.tab.path !== f.path)
                f.tab.go(f.path, "back");
            f.tab.back = f.back;
            f.tab.forward = f.forward;
        }
        if (_springTab && win.tabs.list.indexOf(_springTab) >= 0)
            win.tabs.current = _springTab;
        _springFrom = [];
        _springTab = null;
    }
    function _endDrag() {
        dragOver = false;
        dropTarget = null;
        dragPaths = [];
        dragScroll.speed = 0;
        springTimer.stop();
        leaveTimer.stop();
        _springFrom = [];
        _springTab = null;
        _droppedHere = false;
    }
    Timer {
        id: springTimer
        interval: 700
        onTriggered: win._spring()
    }
    // the drag left the window: if it doesn't come back soon, it was dropped elsewhere or let go of
    Timer {
        id: leaveTimer
        interval: 300
        onTriggered: {
            if (dragger.active)
                return; // ours: its own end says how it went
            win._springBack();
            win._endDrag();
        }
    }
    Timer {
        id: dragScroll
        property real speed: 0
        interval: 16
        repeat: true
        running: speed !== 0 && win.dragOver
        onTriggered: win.view.nudge(speed * 0.5)
    }

    DropArea {
        id: drops
        anchors.fill: parent
        z: 400
        // always take it on entering (refusing here stops all later events); a spot that takes nothing says so on move
        onEntered: drag => {
            leaveTimer.stop();
            win.dragOurs = dragger.active;
            win.dragPaths = dragger.active ? dragger.paths : win._paths(drag.urls);
            win.dragOver = true;
            Ops.learnDevs(win.dragPaths.map(p => Ops._dir(p)));
            Ops.learnDirs(win.dragPaths);
            win._take(drag, true);
        }
        onPositionChanged: drag => win._take(drag)
        onExited: {
            win.dragOver = false;
            win.dropTarget = null;
            dragScroll.speed = 0;
            springTimer.stop();
            leaveTimer.restart();
        }
        onDropped: drop => {
            win._take(drop);
            const t = win.dropTarget, mode = win.dropMode, paths = win.dragPaths;
            if (!t || mode === "") {
                drop.accepted = false;
                if (!dragger.active) {
                    win._springBack();
                    win._endDrag();
                }
                return;
            }
            drop.accept(mode === "copy" || mode === "pin" || mode === "tag" || mode === "send" ? Qt.CopyAction : Qt.MoveAction);
            win._droppedHere = true;
            const shown = win.tab;
            if (mode === "pin")
                Places.pin(paths, t.at);
            else if (mode === "tag")
                Tags.edit(paths, [t.tag], []);
            else if (mode === "send")
                Nearby.send(t.device, paths);
            else
                Ops.drop(paths, t.path, mode, shown, r => {
                // what landed in the open folder comes up selected
                if (shown.path === t.path && (r.done || []).length) {
                    shown.selectNext = r.done.map(d => d.to);
                    shown.reload(false);
                }
            });
            if (!dragger.active)
                win._endDrag();
            else {
                win.dragOver = false;
                win.dropTarget = null;
            }
            win.refocus();
        }
    }
    // the keys during a drag (Qt's defaults): ours drag as Move, Ctrl/Alt make it Copy; another app's drag as
    // Copy, Shift makes it Move. Only the non-default one is a choice; otherwise the disks decide
    function _take(drag, entering) {
        win.dragForced = win.dragOurs ? (drag.proposedAction === Qt.CopyAction ? "copy" : "") : (drag.proposedAction === Qt.MoveAction ? "move" : "");
        win._hover(drag.x, drag.y);
        if (win.dropMode === "") {
            // refusing on entry ends the drag's events for good (it starts over its own tile, a no-drop spot)
            if (!entering)
                drag.accepted = false;
            return;
        }
        drag.accept(win.dropMode === "copy" || win.dropMode === "pin" || win.dropMode === "send" ? Qt.CopyAction : Qt.MoveAction);
    }

    DropCue {
        z: 205
        at: win.dragAt
        // once the disks are known (a moment on a new target), so it never says Copy and then Move
        shown: win.dragOver && win.dropText !== "" && (win.dropMode === "trash" || win.dropMode === "pin" || win.dropMode === "send" || win.dragForced !== "" || Ops.devs[win.dropTarget.path] !== undefined)
        icon: win.dropMode === "trash" ? "delete" : win.dropMode === "pin" ? "bookmark_add" : win.dropMode === "send" ? "send" : win.dropMode === "copy" ? "file_copy" : "drive_file_move"
        text: win.dropText
    }

    // the mouse's back and forward buttons
    MouseArea {
        anchors.fill: parent
        z: 100
        acceptedButtons: Qt.BackButton | Qt.ForwardButton
        onPressed: m => m.button === Qt.BackButton ? win.tab.goBack() : win.tab.goForward()
    }

    Timer {
        id: typedReset
        interval: 900
        onTriggered: typed.text = ""
    }

    // ---- the item menu: right-click on an item (it joins or becomes the selection) or the empty space
    // (index -1: the folder's own menu), or the selection bar's More (index -2: the selection as it is)
    // a newer right-click wins: the menus wait on the helper or the clipboard, and an older answer landing
    // after it opened the earlier menu over the newer one
    property int _menuAsk: 0
    function openMenu(index, at) {
        const t = tab;
        const ask = ++_menuAsk;
        win.setLook(false);
        if (index >= 0 && !t.isSelected(t.entryAt(index).path))
            t.select(index);
        else if (index === -1)
            t.clearSelection();
        const n = t.selCount;
        const up = index === -2;
        if (n === 0) {
            // the folder: paste only when the clipboard holds files
            Ops.clipboard(c => {
                if (t !== win.tab || ask !== win._menuAsk)
                    return;
                const g = [];
                const make = [];
                if (!t.inTrash && !t.scattered) {
                    make.push({ id: "newfolder", text: "New folder", icon: "create_new_folder", key: "Ctrl Shift N" });
                    if (c.paths.length)
                        make.push({ id: "paste", text: c.paths.length === 1 ? "Paste" : "Paste " + c.paths.length + " items", icon: "content_paste", key: "Ctrl V" });
                }
                if (make.length)
                    g.push(make);
                const v = t.isVirtual ? [] : [{ id: "copypath", text: "Copy path", icon: "link", key: "Ctrl Shift C" }];
                if (!t.scattered && Places.canPin(t.path))
                    v.push(Places.isPinned(t.path) ? { id: "unpin", text: "Unfavorite", icon: "bookmark_remove" }
                                                   : { id: "pin", text: "Favorite", icon: "bookmark_add", key: "Ctrl Shift T" });
                if (t.count)
                    v.push({ id: "selectall", text: "Select all", icon: "select_all", key: "Ctrl A" });
                v.push({ id: "hidden", text: Places.prefs.hidden ? "Hide hidden files" : "Show hidden files", icon: "visibility", key: "Ctrl H" });
                if (!t.isVirtual)
                    v.push({ id: "info", text: "Get Info", icon: "info", key: "Ctrl I" });
                g.push(v);
                const go = [{ id: "goto", text: "Go to folder", icon: "folder_open", key: "Ctrl Shift G" }];
                if (!t.inTrash)
                    go.push({ id: "terminal", text: "Open terminal here", icon: "terminal", key: "Ctrl Alt T" });
                g.push(go);
                _showMenu(g, at, up);
            });
            return;
        }
        const e = t.entryAt(t.currentIndex);
        const one = n === 1 && e;
        const g = [];
        // the main card keeps the everyday actions; the rarer ones sit on More ▸ (docs/m3e/components.md "Menus")
        const openG = [{ id: "open", text: n > 1 ? "Open " + n + " items" : "Open", icon: "open_in_new", key: "Enter" }];
        if (one && t.scattered)
            openG.push({ id: "reveal", text: "Show in folder", icon: "folder_open" });
        if (one)
            openG.push({ id: "look", text: "Quick Look", icon: "visibility", key: "Space" });
        const sel = t.entries.filter(x => t.isSelected(x.path));
        if (!t.inTrash && !t.scattered) {
            const qa = _quickActionGroups(sel);
            if (qa.length)
                openG.push({ id: "quickactions", text: "Quick Actions", icon: "auto_awesome", items: qa });
        }
        openG.push({ id: "info", text: "Get Info", icon: "info", key: "Ctrl I" });
        if (!t.inTrash)
            openG.push({ id: "share", text: "Send to device…", icon: "send" });
        g.push(openG);
        const finish = () => {
            if (t !== win.tab || ask !== win._menuAsk)
                return;
            _showMenu(g, at, up);
        };
        const edit = [{ id: "copy", text: "Copy", icon: "content_copy", key: "Ctrl C" }];
        if (!t.inTrash) {
            edit.push({ id: "cut", text: "Cut", icon: "content_cut", key: "Ctrl X" });
            if (one)
                edit.push({ id: "rename", text: "Rename", icon: "edit", key: "F2" });
        }
        const more = [];
        const go = [];
        if (one && e.dir)
            go.push({ id: "newtab", text: "Open in new tab", icon: "tab" });
        if (one && e.dir && !t.inTrash)
            go.push({ id: "terminal", text: "Open terminal here", icon: "terminal" });
        if (go.length)
            more.push(go);
        const keep = [];
        if (!t.inTrash)
            keep.push({ id: "duplicate", text: "Duplicate", icon: "file_copy", key: "Ctrl D" });
        keep.push({ id: "copypath", text: n > 1 ? "Copy paths" : "Copy path", icon: "link", key: "Ctrl Shift C" });
        const pins = win.pinTargets();
        if (pins.length)
            keep.push(pins.length === 1 && Places.isPinned(pins[0]) ? { id: "unpin", text: "Unfavorite", icon: "bookmark_remove" }
                                                                     : { id: "pin", text: "Favorite", icon: "bookmark_add", key: "Ctrl Shift T" });
        more.push(keep);
        const arch = [];
        if (t.canExtract())
            arch.push({ id: "extract", text: n > 1 ? "Extract " + n + " archives" : "Extract", icon: "unarchive" });
        if (t.canCompress())
            arch.push({ id: "compress", text: n > 1 ? "Compress " + n + " items" : "Compress", icon: "folder_zip" });
        if (arch.length)
            more.push(arch);
        edit.push({ id: "more", text: "More", icon: "more_horiz", items: more });
        g.push(edit);
        if (!t.inTrash)
            g.push([{ id: "tagrow", entries: t.entries.filter(x => t.isSelected(x.path)) }, { id: "tags", text: "Tags…", icon: "label" }]);
        g.push([t.inTrash ? { id: "trash", text: "Delete for good", icon: "delete_forever", key: "Del", tone: "error" }
                          : { id: "trash", text: "Move to Trash", icon: "delete", key: "Del" }]);
        // Open with: for files of one type; the helper answers fast, so the menu waits for it
        if (sel.length && sel.every(x => !x.dir) && !t.inTrash && !t.scattered) {
            const ps = sel.map(x => x.path);
            Fs.request({ op: "apps", paths: ps }, r => {
                if (ask !== win._menuAsk)
                    return;
                const list = Ops.appChoices(r);
                if (list.length)
                    openG.splice(1, 0, { id: "openwith", text: "Open with", icon: "apps", apps: list });
                win.itemPaths = ps;
                // Windows programs: unified Run with ▸ (primary runners + expandable older Protons, trailing pin for default, then Wine tools & launcher shortcut)
                if (!ps.every(p => Fs.isWindows(p))) {
                    finish();
                    return;
                }
                Fs.request({ op: "runners", path: ps.length === 1 ? ps[0] : undefined }, rr => {
                    if (ask !== win._menuAsk)
                        return;
                    const raw = rr.runners || [];
                    const chosen = rr.chosen || "";
                    const icon = x => x.id === "bottles" ? "wine_bar" : "play_arrow";
                    // preserve qs-winrun --list order (Protons newest→oldest, then Wine/Bottles); avoid unstable JS sort
                    const protons = raw.filter(x => x.id.startsWith("proton:"));
                    const nonProtons = raw.filter(x => !x.id.startsWith("proton:"));
                    const newest = protons.find(x => x.default) || protons[0] || null;
                    const pinnedProton = chosen && chosen.startsWith("proton:") && (!newest || chosen !== newest.id)
                        ? protons.find(x => x.id === chosen) || null : null;
                    const primaryList = [];
                    if (newest)
                        primaryList.push(newest);
                    if (pinnedProton)
                        primaryList.push(pinnedProton);
                    nonProtons.forEach(x => primaryList.push(x));
                    const primaryIds = {};
                    primaryList.forEach(x => primaryIds[x.id] = true);
                    const extraList = protons.filter(x => !primaryIds[x.id]);
                    const mapRunner = x => ({ id: x.id, name: x.name, icon: icon(x), isNewest: !!x.default });
                    const runners = {
                        primary: primaryList.map(mapRunner),
                        extra: extraList.map(mapRunner),
                        chosen: chosen
                    };
                    const groups = [[{ id: "wintool:winecfg", text: "Wine settings", icon: "settings" },
                                     { id: "wintool:winetricks", text: "Winetricks", icon: "build" }]];
                    const put = () => {
                        if (primaryList.length)
                            openG.splice(list.length ? 2 : 1, 0, { id: "runwith", text: "Run with", icon: "play_circle", runners: runners, items: groups });
                        finish();
                    };
                    // one program: a shortcut in the app launcher (added, or taken out again)
                    if (ps.length !== 1) {
                        put();
                        return;
                    }
                    Fs.request({ op: "shortcut", action: "state", path: ps[0] }, s => {
                        if (ask !== win._menuAsk)
                            return;
                        // the launcher files it under Games or Apps: picked when adding, movable later
                        groups.push(s.exists ? [s.kind === "app" ? { id: "shortcut:game", text: "Move to Games", icon: "sports_esports" }
                                                                 : { id: "shortcut:app", text: "Move to Apps", icon: "apps" },
                                                { id: "shortcut:remove", text: "Remove from launcher", icon: "remove_from_queue" }]
                                             : [{ id: "shortcut:addgame", text: "Add as game", icon: "sports_esports" },
                                                { id: "shortcut:addapp", text: "Add as app", icon: "add_to_queue" }]);
                        put();
                    });
                });
            });
            return;
        }
        win.itemPaths = [];
        finish();
    }
    // the files the item menu's Open with acts on
    property var itemPaths: []
    function _quickActionGroups(sel) {
        if (MediaTools.canQuickImage(sel)) {
            const groups = [];
            const g1 = [];
            if (MediaTools.hasMagick)
                g1.push({ id: "qa:img_convert", text: "Convert image…", icon: "transform" });
            if (MediaTools.hasRembg)
                g1.push({ id: "qa:img_rmbg", text: "Remove background…", icon: "auto_awesome" });
            if (g1.length)
                groups.push(g1);
            if (MediaTools.hasMagick) {
                groups.push([
                    { id: "qa:img_rot_left", text: "Rotate left", icon: "rotate_left" },
                    { id: "qa:img_rot_right", text: "Rotate right", icon: "rotate_right" },
                    { id: "qa:img_flip_h", text: "Flip horizontal", icon: "flip" },
                    { id: "qa:img_flip_v", text: "Flip vertical", icon: "swap_horiz" }
                ]);
                groups.push([
                    { id: "qa:img_optimize", text: "Optimize", icon: "compress" },
                    { id: "qa:img_pdf", text: "Create PDF", icon: "picture_as_pdf" }
                ]);
            }
            return groups;
        }
        if (MediaTools.canQuickVideo(sel)) {
            return [
                [
                    { id: "qa:vid_convert", text: "Convert video…", icon: "movie" },
                    { id: "qa:vid_trim", text: "Trim video…", icon: "content_cut" }
                ],
                [
                    { id: "qa:vid_audio", text: "Extract audio (MP3)", icon: "music_note" },
                    { id: "qa:vid_gif", text: "Make GIF…", icon: "gif" }
                ]
            ];
        }
        return [];
    }
    function runQuickAction(qaId, paths) {
        const t = tab;
        const ps = paths && paths.length ? paths : (win.itemPaths.length ? win.itemPaths : t.selectedPaths());
        if (!ps.length)
            return;
        if (qaId === "img_rmbg")
            win.want(removeBgCardL).show(ps, t);
        else if (qaId === "img_rot_left")
            MediaTools.run("img_rotate", ps, { dir: "left" }, t);
        else if (qaId === "img_rot_right")
            MediaTools.run("img_rotate", ps, { dir: "right" }, t);
        else if (qaId === "img_flip_h")
            MediaTools.run("img_flip", ps, { axis: "horizontal" }, t);
        else if (qaId === "img_flip_v")
            MediaTools.run("img_flip", ps, { axis: "vertical" }, t);
        else if (qaId === "img_optimize")
            MediaTools.run("img_optimize", ps, {}, t);
        else if (qaId === "img_pdf")
            MediaTools.run("img_pdf", ps, {}, t);
        else if (qaId === "vid_audio")
            MediaTools.run("vid_audio", ps, { format: MediaTools.audioFormat }, t);
        else if (qaId === "img_convert")
            win.want(imageToolCardL).show(ps, t);
        else if (qaId === "vid_convert")
            win.want(videoToolCardL).show(ps, "convert", t);
        else if (qaId === "vid_gif")
            win.want(videoToolCardL).show(ps, "gif", t);
        else if (qaId === "vid_trim")
            win.want(videoToolCardL).show(ps, "trim", t);
    }
    function _showMenu(groups, at, up) {
        // a menu already open closes first, then the new one grows from the new point
        itemMenu.open = false;
        itemMenu.groups = groups;
        itemMenu.up = up;
        itemMenu.at = at;
        itemMenu.open = true;
    }
    // what Add to Favorites pins: the selection when it is all folders, else (nothing selected) the open folder
    function pinTargets() {
        const t = tab;
        if (t.inTrash)
            return [];
        if (t.selCount === 0)
            return t.scattered || !Places.canPin(t.path) ? [] : [t.path];
        const sel = t.entries.filter(e => t.isSelected(e.path));
        return sel.length && sel.every(e => e.dir) ? sel.map(e => e.path) : [];
    }
    function pinSelection() {
        const ps = pinTargets();
        if (ps.length)
            Places.pin(ps, -1);
        else
            Ops.say("Only folders go in Favorites");
    }
    // ---- the sidebar's menu: a pin (open in a tab, rename, remove), a built-in row (hide it), a disk (pin it),
    // or the sidebar itself (which built-in rows show)
    property var _place: null
    function openPlaceMenu(place, at) {
        win.setLook(false);
        _place = place;
        const g = [];
        if (place.kind === "vault") {
            if (Vault.state === "none") {
                g.push([{ id: "vault-create", text: "Set up Vault…", icon: "lock" }]);
                g.push([{ id: "place-unpin", text: "Hide from sidebar", icon: "visibility_off" }]);
            } else {
                const top = [{ id: "place-newtab", text: "Open in new tab", icon: "tab" }];
                if (Vault.open)
                    top.push({ id: "vault-lock", text: "Lock Vault", icon: "lock", key: "⇧Ctrl L" });
                g.push(top);
                g.push([
                    { id: "vault-passwd", text: "Change password…", icon: "password" },
                    { id: "vault-recover", text: "Forgot password…", icon: "key" },
                    {
                        id: "vault-autolock",
                        text: "Auto-lock",
                        icon: "timer",
                        items: [[
                            { id: "vault-idle:5m", text: "5 minutes", selected: Vault.idle === "5m" },
                            { id: "vault-idle:15m", text: "15 minutes", selected: Vault.idle === "15m" },
                            { id: "vault-idle:1h", text: "1 hour", selected: Vault.idle === "1h" },
                            { id: "vault-idle:", text: "Never", selected: Vault.idle === "" }
                        ]]
                    }
                ]);
                g.push([{ id: "place-unpin", text: "Hide from sidebar", icon: "visibility_off" }]);
            }
            _showMenu(g, at, false);
            return;
        }
        if (place.kind === "tag") {
            g.push([{ id: "place-newtab", text: "Open in new tab", icon: "tab" }]);
            g.push([{ id: "tagrow", pick: Tags.keyOf(place.name) }, { id: "place-tagrename", text: "Rename", icon: "edit" }]);
            g.push([{ id: "place-tagdelete", text: "Delete tag", icon: "delete", tone: "error" }]);
            _showMenu(g, at, false);
            return;
        }
        if (place.kind === "image") {
            g.push([{ id: "place-newtab", text: "Open in new tab", icon: "tab" }]);
            g.push([{ id: "place-eject", text: "Eject", icon: "eject" }]);
            _showMenu(g, at, false);
            return;
        }
        if (place.kind === "device") {
            g.push([{ id: "place-newtab", text: "Open in new tab", icon: "tab" }]);
            g.push([{ id: "place-forget", text: "Forget device", icon: "eject" }]);
            _showMenu(g, at, false);
            return;
        }
        if (place.kind === "section") {
            const hidden = Places.prefs.hiddenPlaces || [];
            g.push(Places.builtins.map(b => ({ id: "show:" + b.path, text: b.name, icon: hidden.indexOf(b.path) < 0 ? "check_box" : "check_box_outline_blank" })));
        } else {
            g.push([{ id: "place-newtab", text: "Open in new tab", icon: "tab" }]);
            if (place.kind === "pin")
                g.push([{ id: "place-rename", text: "Rename", icon: "edit" }, { id: "place-unpin", text: "Remove from Favorites", icon: "bookmark_remove" }]);
            else if (place.kind === "builtin")
                g.push([{ id: "place-unpin", text: "Hide from sidebar", icon: "visibility_off" }]);
            else if (Places.canPin(place.path) && !Places.isPinned(place.path))
                g.push([{ id: "place-pin", text: "Add to Favorites", icon: "bookmark_add" }]);
        }
        _showMenu(g, at, false);
    }
    // ---- Vault actions (create/password cards wire in phases U3/U5)
    function lockVault() {
        if (!Vault.open)
            return;
        Vault.lock(ok => {
            if (ok)
                return;
            if (Vault.error === "busy" && Vault.holders && Vault.holders.length > 0) {
                const names = [...new Set(Vault.holders.map(h => h.name).filter(Boolean))];
                Ops.say("Close " + (names.length ? names.join(", ") : "open files") + " to lock");
            } else if (Vault.error) {
                Ops.say("Couldn't lock Vault");
            }
        });
    }
    function openVaultCreate() {
        win.setLook(false);
        win.want(vaultCreateL).show(win.tab);
    }
    function openVaultPassword(mode) {
        win.setLook(false);
        win.want(vaultPwL).show(mode);
    }
    function setVaultIdle(val) {
        Places.set("vaultIdle", val);
        const labels = { "5m": "5 min", "15m": "15 min", "1h": "1 hour", "": "Never" };
        Ops.say(val === "" ? "Vault auto-lock turned off" : "Vault auto-locks after " + (labels[val] || val));
    }
    // a mounted disc image: this window's tabs inside it go home first, then it is unmounted (a failure comes
    // as a notification from mountimage.sh)
    function eject(path) {
        for (const t of win.tabs.list) {
            if (t.path === path || String(t.path).startsWith(path + "/"))
                t.go(Places.home, "out");
        }
        Places.eject(path);
    }
    function act(id) {
        const t = tab;
        if (id.startsWith("tag:")) {
            Tags.toggle(t.entries.filter(x => t.isSelected(x.path)), id.slice(4));
        } else if (id.startsWith("app:")) {
            Ops.openWith(id.slice(4), win.itemPaths);
        } else if (id.startsWith("run:")) {
            win.itemPaths.forEach(p => Fs.runWindows(p, id.slice(4), ""));
        } else if (id.startsWith("shortcut:")) {
            const what = id.slice(9);
            if (what === "remove")
                Ops.shortcut(win.itemPaths[0], false);
            else if (what === "addgame" || what === "addapp")
                Ops.shortcut(win.itemPaths[0], true, false, what === "addapp" ? "app" : "game");
            else
                Ops.shortcutKind(win.itemPaths[0], what);
        } else if (id.startsWith("runner:")) {
            Ops.alwaysRun(win.itemPaths, id.slice(7));
        } else if (id.startsWith("wintool:")) {
            // open winecfg/winetricks on this program's Proton prefix
            Fs.runWindows(win.itemPaths[0] || "", "", id.slice(8));
        } else if (id.startsWith("qa:")) {
            win.runQuickAction(id.slice(3), win.itemPaths);
        } else if (id === "tags") {
            win.want(tagCardL).show(t, t.selectedPaths(), itemMenu.at, itemMenu.up);
        } else if (id === "share") {
            win.want(shareCardL).show(t.selectedPaths(), itemMenu.at, itemMenu.up);
        } else if (id === "vault-lock") {
            win.lockVault();
        } else if (id === "vault-create") {
            win.openVaultCreate();
        } else if (id === "vault-passwd") {
            win.openVaultPassword("change");
        } else if (id === "vault-recover") {
            win.openVaultPassword("recover");
        } else if (id.startsWith("vault-idle:")) {
            win.setVaultIdle(id.slice(11));
        } else if (id === "place-tagrename") {
            side.renaming = _place.path;
        } else if (id === "place-forget") {
            Nearby.forget(_place.device);
        } else if (id === "place-eject") {
            win.eject(_place.path);
        } else if (id === "place-tagdelete") {
            Tags.remove(_place.name);
        } else if (id.startsWith("tagcolor:")) {
            Tags.setColor(_place.name, id.slice(9));
        } else if (id.startsWith("show:")) {
            const p = id.slice(5);
            Places.setShown(p, (Places.prefs.hiddenPlaces || []).indexOf(p) >= 0);
        } else if (id === "place-newtab")
            win.tabs.add(_place.path, false);
        else if (id === "place-rename")
            side.renaming = _place.path;
        else if (id === "place-unpin")
            side.remove(_place.path);
        else if (id === "place-pin")
            Places.pin([_place.path], -1);
        else if (id === "pin")
            pinSelection();
        else if (id === "unpin")
            side.remove(pinTargets()[0]);
        else if (id === "open")
            openSelected();
        else if (id === "newtab")
            win.tabs.add(t.current, false);
        else if (id === "look")
            win.setLook(t.currentIndex >= 0);
        else if (id === "info")
            win.showInfo();
        else if (id === "reveal")
            t.reveal(t.currentIndex);
        else if (id === "copy")
            t.copySelected(false);
        else if (id === "cut")
            t.copySelected(true);
        else if (id === "duplicate")
            t.duplicateSelected();
        else if (id === "rename")
            t.startRename();
        else if (id === "copypath")
            t.copyPath();
        else if (id === "trash")
            t.trashSelected();
        else if (id === "newfolder")
            t.newFolder();
        else if (id === "compress")
            t.compressSelected();
        else if (id === "extract")
            t.extractSelected();
        else if (id === "goto")
            win.want(goToL).show(t);
        else if (id === "sessions")
            win.toggleSessionHub();
        else if (id === "terminal")
            t.openTerminal(t.selCount === 1 && t.entryAt(t.currentIndex) && t.entryAt(t.currentIndex).dir ? t.current : "");
        else if (id === "paste")
            t.paste();
        else if (id === "selectall")
            t.selectAll();
        else if (id === "hidden")
            Places.set("hidden", !Places.prefs.hidden);
    }

    function toggleFabMenu(at) {
        if (fabMenu.expanded) {
            fabMenu.expanded = false;
            return;
        }
        win.setViewMenu(false);
        win.setLayoutMenu(false);
        itemMenu.open = false;
        win.fabMenuAnchor = at;
        if (toolbar.writable) {
            Ops.clipboard(() => {
                fabMenu.items = win._buildFabMenuItems();
                fabMenu.expanded = true;
            });
        } else {
            fabMenu.items = win._buildFabMenuItems();
            fabMenu.expanded = true;
        }
    }

    function _buildFabMenuItems() {
        const t = tab;
        const sel = toolbar.selectedEntries;
        const items = [];
        // 1. Trash with selection
        if (t.inTrash && t.selCount >= 1) {
            items.push({ key: "restore", icon: "undo", label: t.selCount > 1 ? "Put back " + t.selCount + " items" : "Put back" });
            items.push({ key: "trash", icon: "delete_forever", label: "Delete for good", containerColor: Colors.error_container, contentColor: Colors.on_error_container });
            items.push({ key: "info", icon: "info", label: "Get Info" });
            return items;
        }
        // 2. Trash without selection
        if (t.inTrash) {
            if (t.count > 0)
                items.push({ key: "emptytrash", icon: "delete_sweep", label: "Empty Trash", containerColor: Colors.error_container, contentColor: Colors.on_error_container });
            items.push({ key: "goto", icon: "folder_open", label: "Go to folder" });
            items.push({ key: "newtab", icon: "add", label: "New tab" });
            return items;
        }
        // 3. Images / Videos selected → direct Quick Actions pills
        if (toolbar.canQuickMedia) {
            if (MediaTools.canQuickImage(sel)) {
                if (MediaTools.hasMagick)
                    items.push({ key: "qa:img_convert", icon: "transform", label: "Convert image…" });
                if (MediaTools.hasRembg)
                    items.push({ key: "qa:img_rmbg", icon: "auto_awesome", label: "Remove background…" });
                if (MediaTools.hasMagick) {
                    items.push({ key: "qa:img_optimize", icon: "compress", label: "Optimize" });
                    items.push({ key: "qa:img_pdf", icon: "picture_as_pdf", label: "Create PDF" });
                }
            } else if (MediaTools.canQuickVideo(sel)) {
                items.push({ key: "qa:vid_convert", icon: "movie", label: "Convert video…" });
                items.push({ key: "qa:vid_trim", icon: "content_cut", label: "Trim video…" });
                items.push({ key: "qa:vid_audio", icon: "music_note", label: "Extract audio (MP3)" });
                items.push({ key: "qa:vid_gif", icon: "gif", label: "Make GIF…" });
            }
            items.push({ key: "share", icon: "send", label: "Send to device…" });
            items.push({ key: "info", icon: "info", label: "Get Info" });
            return items;
        }
        // 4. Archive(s) selected
        if (t.selCount >= 1 && t.canExtract()) {
            items.push({ key: "extract", icon: "unarchive", label: t.selCount > 1 ? "Extract " + t.selCount + " archives" : "Extract here" });
            items.push({ key: "share", icon: "send", label: "Send to device…" });
            items.push({ key: "info", icon: "info", label: "Get Info" });
            return items;
        }
        // 5. General multi-select (2+)
        if (toolbar.selecting) {
            items.push({ key: "share", icon: "send", label: "Send to device…" });
            if (t.canCompress())
                items.push({ key: "compress", icon: "folder_zip", label: "Compress " + t.selCount + " items" });
            items.push({ key: "tags", icon: "label", label: "Tags…" });
            items.push({ key: "info", icon: "info", label: "Get Info" });
            return items;
        }
        // 6. Writable folder (0 or ordinary single selection)
        if (toolbar.writable) {
            if (toolbar.canPasteHere)
                items.push({ key: "paste", icon: "content_paste", label: Ops.clipCount === 1 ? "Paste" : "Paste " + Ops.clipCount + " items", containerColor: Colors.secondary_container, contentColor: Colors.on_secondary_container });
            items.push({ key: "newfolder", icon: "create_new_folder", label: "New folder" });
            items.push({ key: "newfile", icon: "draft", label: "New file" });
            items.push({ key: "terminal", icon: "terminal", label: "Open terminal" });
            items.push({ key: "goto", icon: "folder_open", label: "Go to folder" });
            items.push({ key: "sessions", icon: "history", label: "Sessions…" });
            if (t.filtering)
                items.push({ key: "clearsearch", icon: "search_off", label: "Clear search" });
            return items;
        }
        // 7. Virtual locations (Recents, Tags, Nearby Device)
        if (t.filtering)
            items.push({ key: "clearsearch", icon: "search_off", label: "Clear search" });
        else
            items.push({ key: "search", icon: "search", label: "Search" });
        items.push({ key: "goto", icon: "folder_open", label: "Go to folder" });
        items.push({ key: "sessions", icon: "history", label: "Sessions…" });
        items.push({ key: "newtab", icon: "add", label: "New tab" });
        return items;
    }

    function runFabAction(id) {
        const t = tab;
        if (id.startsWith("qa:"))
            win.runQuickAction(id.slice(3), t.selectedPaths());
        else if (id === "newfolder")
            t.newFolder();
        else if (id === "newfile")
            t.newFile();
        else if (id === "paste")
            t.paste();
        else if (id === "terminal")
            t.openTerminal("");
        else if (id === "goto")
            win.want(goToL).show(t);
        else if (id === "sessions")
            win.toggleSessionHub();
        else if (id === "newtab")
            win.tabs.add(t.path);
        else if (id === "restore")
            t.restoreSelected();
        else if (id === "emptytrash")
            t.emptyTrash();
        else if (id === "trash")
            t.trashSelected();
        else if (id === "extract")
            t.extractSelected();
        else if (id === "compress")
            t.compressSelected();
        else if (id === "share")
            win.want(shareCardL).show(t.selectedPaths(), Qt.point(win.fabMenuAnchor.x || (pane.x + pane.width / 2), pane.y + pane.height - 16 - 64 - 8), true);
        else if (id === "tags")
            win.want(tagCardL).show(t, t.selectedPaths(), Qt.point(win.fabMenuAnchor.x || (pane.x + pane.width / 2), pane.y + pane.height - 16 - 64 - 8), true);
        else if (id === "info")
            win.showInfo();
        else if (id === "deepsearch")
            t.startDeep();
        else if (id === "clearsearch")
            t.clearSearch(true);
        else if (id === "search")
            win.openSearch();
    }
    // open the selection: one item as Enter does; several open in their apps, folders in background tabs
    function openSelected() {
        const t = tab;
        if (t.selCount <= 1) {
            t.open(t.currentIndex);
            return;
        }
        const archives = [];
        t.entries.forEach(x => {
            if (!t.isSelected(x.path))
                return;
            if (x.dir)
                win.tabs.add(x.path, false);
            else if (t.extractable(x) && !t.mountable(x))
                archives.push(x.path);
            else
                Fs.open(x.path);
        });
        if (archives.length)
            t.extract(archives);
    }

    // move the focus (and with it the selection); `extend` (Shift) grows the selection from its anchor instead
    function _move(i, extend) {
        const n = tab.count;
        if (n === 0)
            return;
        const k = Math.max(0, Math.min(n - 1, i));
        if (extend)
            tab.extend(k, false);
        else
            tab.select(k);
    }

    Keys.onPressed: e => win.handleKey(e)
    function handleKey(e) {
        const t = win.tab;
        const ctrl = e.modifiers & Qt.ControlModifier, alt = e.modifiers & Qt.AltModifier;
        // a conflict waits on an answer: Enter replaces (the old one goes to the Trash), Esc skips; nothing else
        if (Ops.conflict) {
            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter)
                conflict.choose("replace");
            else if (e.key === Qt.Key_Escape)
                conflict.choose("skip");
            e.accepted = true;
            return;
        }
        if (win.viewMenuOpen || itemMenu.open || win.layoutMenuOpen || fabMenu.expanded) {
            if (e.key === Qt.Key_Escape) {
                win.setViewMenu(false);
                win.setLayoutMenu(false);
                itemMenu.open = false;
                fabMenu.expanded = false;
                e.accepted = true;
            }
            return;
        }
        // Vault create / password modals: Esc closes when allowed, the rest stays inside their TextFields
        if (vaultCreateL.item && vaultCreateL.item.open) {
            if (e.key === Qt.Key_Escape && vaultCreateL.item.canCancel)
                vaultCreateL.item.close();
            e.accepted = true;
            return;
        }
        if (vaultPwL.item && vaultPwL.item.open) {
            if (e.key === Qt.Key_Escape)
                vaultPwL.item.close();
            e.accepted = true;
            return;
        }
        // Session Hub is modal: Esc or Ctrl+Shift+S closes it
        if (win.hubOpen) {
            if (e.key === Qt.Key_Escape || (ctrl && (e.modifiers & Qt.ShiftModifier) && e.key === Qt.Key_S))
                sessionHubL.item.close();
            e.accepted = true;
            return;
        }
        // Help cheat sheet is modal: Esc, F1 or ? closes it
        if (win.helpShown) {
            if (e.key === Qt.Key_Escape || e.key === Qt.Key_F1 || e.key === Qt.Key_Question)
                helpSheetL.item.close();
            e.accepted = true;
            return;
        }
        // Get Info is modal: Esc or Ctrl+I closes it, the rest waits (its name field takes its own keys)
        if (win.infoShown) {
            if (e.key === Qt.Key_Escape || ctrl && e.key === Qt.Key_I)
                win.closeInfo();
            e.accepted = true;
            return;
        }
        if (path.overflowOpen) {
            if (e.key === Qt.Key_Escape) {
                path.overflowOpen = false;
                e.accepted = true;
            }
            return;
        }
        if (path.editing) {
            if (e.key === Qt.Key_Escape) {
                path.cancel();
                e.accepted = true;
            }
            return;
        }
        if (t.renaming !== "")
            return;
        // the "delete for good?" ask: Enter or Shift+Delete again goes ahead, Esc drops it; other keys go on
        if (Ops.confirm) {
            // a modifier on its own (the Shift of a second Shift+Delete) is not "another key"
            if (e.key === Qt.Key_Shift || e.key === Qt.Key_Control || e.key === Qt.Key_Alt || e.key === Qt.Key_Meta || e.key === Qt.Key_AltGr)
                return;
            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Delete && (e.modifiers & Qt.ShiftModifier || t.inTrash)) {
                Ops.confirmDelete(t);
                e.accepted = true;
                return;
            }
            if (e.key === Qt.Key_Escape) {
                Ops.cancelDelete();
                e.accepted = true;
                return;
            }
            Ops.cancelDelete();
        }
        // the layouts know their own geometry: the item one row up or down, a page of items; the list has
        // no left / right
        const page = win.view.pageItems();
        const sideways = t.view !== "list";
        const i = t.currentIndex;
        const shift = e.modifiers & Qt.ShiftModifier;
        e.accepted = true;
        if (ctrl && shift && e.key === Qt.Key_P) {
            Places.set("preview", !Places.prefs.preview);
            return;
        }
        // Quick Look up: ←/→ step through the folder (in either view), Space/Esc close, Enter opens; the
        // rest of the keys wait
        if (win.lookShown) {
            if (e.key === Qt.Key_Escape || e.key === Qt.Key_Space)
                win.setLook(false);
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter)
                lookL.item.openRequested();
            else if (e.key === Qt.Key_Right)
                _move(i + 1);
            else if (e.key === Qt.Key_Left)
                _move(i - 1);
            else if (e.key === Qt.Key_Down)
                _move(win.view.vertical(i, 1));
            else if (e.key === Qt.Key_Up)
                _move(win.view.vertical(i, -1));
            return;
        }
        if ((alt && e.key === Qt.Key_Left) || (ctrl && e.key === Qt.Key_BracketLeft))
            t.goBack();
        else if ((alt && e.key === Qt.Key_Right) || (ctrl && e.key === Qt.Key_BracketRight))
            t.goForward();
        else if (alt && e.key === Qt.Key_Up)
            t.goUp();
        else if ((ctrl && e.key === Qt.Key_Down) || e.key === Qt.Key_Return || e.key === Qt.Key_Enter)
            win.openSelected();
        else if (ctrl && e.key === Qt.Key_1)
            t.setView("grid");
        else if (ctrl && e.key === Qt.Key_2)
            t.setView("list");
        else if (ctrl && e.key === Qt.Key_3)
            t.setView("gallery");
        else if (ctrl && e.key === Qt.Key_4) {
            win.setViewMenu(false);
            win.setLayoutMenu(true);
        }
        else if (ctrl && !shift && e.key === Qt.Key_F)
            searchBar.open();
        else if (ctrl && e.key === Qt.Key_H)
            Places.set("hidden", !Places.prefs.hidden);
        else if (ctrl && shift && e.key === Qt.Key_L)
            win.lockVault();
        else if (ctrl && e.key === Qt.Key_L)
            path.edit();
        else if (ctrl && shift && e.key === Qt.Key_G)
            win.want(goToL).show(t);
        else if (ctrl && shift && e.key === Qt.Key_S)
            win.toggleSessionHub();
        else if (ctrl && alt && e.key === Qt.Key_T)
            t.openTerminal();
        else if ((ctrl && e.key === Qt.Key_R) || e.key === Qt.Key_F5)
            t.reload(false);
        else if (e.key === Qt.Key_F1 || (e.key === Qt.Key_Question && !ctrl && !alt && typed.text === ""))
            win.want(helpSheetL).open();
        else if (e.key === Qt.Key_F2)
            t.startRename();
        else if (ctrl && e.key === Qt.Key_I)
            win.showInfo();
        else if (ctrl && !shift && e.key === Qt.Key_N)
            win.newWindow();
        else if (ctrl && shift && e.key === Qt.Key_T)
            win.pinSelection();
        else if (ctrl && e.key === Qt.Key_T)
            win.tabs.add(t.path);
        else if (ctrl && e.key === Qt.Key_W)
            win.tabs.close(t);
        else if (ctrl && e.key === Qt.Key_Tab)
            win.tabs.step(1);
        else if (ctrl && e.key === Qt.Key_Backtab)
            win.tabs.step(-1);
        else if (alt && e.key >= Qt.Key_1 && e.key <= Qt.Key_8)
            win.tabs.activate(e.key - Qt.Key_1);
        else if (alt && e.key === Qt.Key_9)
            win.tabs.activate(win.tabs.open.length - 1);
        else if (shift && e.key === Qt.Key_Delete)
            t.deleteSelected();
        else if (e.key === Qt.Key_Delete && !ctrl && !alt)
            t.trashSelected();
        else if (ctrl && !shift && e.key === Qt.Key_Z)
            Ops.undo();
        else if (ctrl && shift && e.key === Qt.Key_N)
            t.newFolder();
        else if (ctrl && e.key === Qt.Key_D)
            t.duplicateSelected();
        else if (ctrl && shift && e.key === Qt.Key_C)
            t.copyPath();
        else if (ctrl && e.key === Qt.Key_C)
            t.copySelected(false);
        else if (ctrl && e.key === Qt.Key_X)
            t.copySelected(true);
        else if (ctrl && e.key === Qt.Key_V)
            t.paste();
        else if (e.key === Qt.Key_Menu || shift && e.key === Qt.Key_F10)
            win.openMenu(i, win.view.itemPoint(i));
        else if (ctrl && e.key === Qt.Key_A)
            t.selectAll();
        else if (e.key === Qt.Key_Escape) {
            // first what was typed, then a message, then the selection down to the focused item, then nothing
            if (typed.text !== "")
                typed.text = "";
            else if (t.filtering || t.searchOpen)
                t.clearSearch(true);
            else if (Ops.snack)
                Ops.dismiss();
            else if (t.selCount > 1)
                t.collapse();
            else
                t.clearSelection();
        }
        else if (e.key === Qt.Key_Space && !ctrl && !alt && typed.text === "")
            win.toggleLook();
        else if (ctrl || alt)
            e.accepted = false;
        else if (e.key === Qt.Key_Right && sideways)
            _move(i < 0 ? 0 : i + 1, shift);
        else if (e.key === Qt.Key_Left && sideways)
            _move(i < 0 ? 0 : i - 1, shift);
        else if (e.key === Qt.Key_Right && t.treeOn)
            t.discloseKey(true);
        else if (e.key === Qt.Key_Left && t.treeOn)
            t.discloseKey(false);
        else if (e.key === Qt.Key_Down)
            _move(i < 0 ? 0 : win.view.vertical(i, 1), shift);
        else if (e.key === Qt.Key_Up)
            _move(i < 0 ? 0 : win.view.vertical(i, -1), shift);
        else if (e.text === "/" && !ctrl && !alt)
            searchBar.open();
        else if (e.key === Qt.Key_PageDown)
            _move(i + page, shift);
        else if (e.key === Qt.Key_PageUp)
            _move(i - page, shift);
        else if (e.key === Qt.Key_Home)
            _move(0, shift);
        else if (e.key === Qt.Key_End)
            _move(t.count - 1, shift);
        else if (e.text.length === 1 && e.text >= " " && (e.text !== " " || typed.text !== "")) {
            // type to select: the first name that starts with what was typed
            typed.text += e.text;
            typedReset.restart();
            const q = typed.text.toLowerCase();
            const hit = t.entries.findIndex(x => x.name.toLowerCase().startsWith(q));
            if (hit >= 0)
                _move(hit);
        } else
            e.accepted = false;
    }
}
