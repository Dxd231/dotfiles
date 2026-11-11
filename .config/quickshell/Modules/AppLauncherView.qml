pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// App launcher as an M3 search view, Spotlight-style: centred, the search bar near the top of the screen and
// results opening below it. It pops from the bar (scale + fade) and the results area springs open downward.
// An empty query shows the pinned + frequent grid, recent apps and the prefix-mode chips; a query shows
// sectioned results. Right-click (or the pin button, or Shift+Enter) pins an app to the dock.
// Built on demand by its handle (Modules/AppLauncher.qml), which owns the IPC and Launcher.dock.
Item {
    id: root

    property bool isOpenLauncher: false
    property string query: ""
    // active prefix mode (a Launcher.modes key; "" searches everything)
    property string mode: ""
    property int selectedIndex: 0
    // last real pointer position (scene coords): hover only selects when the pointer actually moves
    property real lastMouseX: -1
    property real lastMouseY: -1

    // row wave on open: `stage` counts up and each row rises in when it passes its index
    property int stage: 0
    // the result that was just launched (its badge swells before the card folds away)
    property string launchingKey: ""
    // 0 -> 1 when something is launched: a small squash before the fold
    property real squish: 0
    // something to tidy once the card has folded shut
    property bool dirty: false

    readonly property var modeInfo: root.mode !== "" ? Launcher.mode(root.mode) : null
    // the chip keeps the last mode's words while it folds away
    property var shownMode: ({ label: "", icon: "search", empty: "" })
    onModeInfoChanged: if (root.modeInfo) root.shownMode = root.modeInfo
    readonly property bool homeShown: root.query === "" && root.mode === ""
    // Quick Look (Shift+Space on a file row): the card beside the results follows the selection; it hides
    // over rows that aren't files and comes back on the next one
    property bool quickLook: false
    readonly property bool lookable: !root.homeShown && !!root.current && root.current.kind === "file"
    readonly property bool lookShown: root.quickLook && root.lookable && root.isOpenLauncher

    function resetLauncher() {
        root.mode = "";
        searchField.text = "";
        root.query = "";
        root.selectedIndex = 0;
        root.homeIndex = 0;
        root.homeCol = 0;
    }

    // a mode's character typed first becomes the chip in the search pill
    function takeText(t) {
        if (root.mode === "" && t.length > 0) {
            const m = Launcher.modeFor(t[0]);
            if (m) {
                root.mode = m.key;
                searchField.text = t.slice(1).replace(/^\s+/, "");
                return;
            }
        }
        root.query = t;
    }
    function startMode(m) {
        searchField.text = m.char;
        searchField.forceActiveFocus();
    }
    function clearMode() {
        root.mode = "";
        searchField.forceActiveFocus();
    }

    onIsOpenLauncherChanged: {
        if (!isOpenLauncher)
            quickLook = false;
        if (isOpenLauncher) {
            pendingWindow = null;
            dirty = true;
            launchClose.stop();
            searchField.forceActiveFocus();
            stageTimer.restart();
        }
    }

    Timer {
        id: stageTimer
        interval: 35
        repeat: true
        onTriggered: {
            if (root.stage < 10)
                root.stage++;
            else
                stop();
        }
    }
    // closing is a fold, so the list is only reset once it has shut
    Timer {
        id: launchClose
        interval: 150
        onTriggered: root.isOpenLauncher = false
    }
    property var pendingWindow: null

    // ---- drag out: a dragged result folds the launcher away at once, so the app it's going to is in reach. The
    // window stays mapped (the drag's source) but lets the pointer through, and the list isn't reset until the
    // drop: the row being dragged has to live until then.
    property bool dragOut: false
    function dragStarted() {
        root.dragOut = true;
        root.quickLook = false;
        root.isOpenLauncher = false;
    }
    function settleClosed() {
        if (!root.dirty)
            return;
        root.dirty = false;
        stageTimer.stop();
        root.stage = 0;
        root.launchingKey = "";
        root.expandedKey = "";
        root.subIndex = -1;
        root.squish = 0;
        squishS.jump(0);
        root.resetLauncher();
        scroller.stop();
        resultsList.positionViewAtBeginning();
    }
    // a release reaching the row after the drop isn't a click
    property real dragEndedAt: 0
    function dragFinished() {
        root.dragOut = false;
        root.dragEndedAt = Date.now();
        if (!root.isOpenLauncher && openS.value < 0.02)
            root.settleClosed();
    }
    Timer {
        id: windowRelease
        interval: 80
        onTriggered: {
            const r = root.pendingWindow;
            root.pendingWindow = null;
            if (r && !root.isOpenLauncher)
                Launcher.run(r, false);
        }
    }

    // ---- typed results
    // the key of an app whose actions are unfolded inside its row (Tab / Right), and which of those
    // actions is selected (-1: the app row itself). Unfolding never touches the list model.
    property string expandedKey: ""
    property int subIndex: -1
    // results stay put while a launched row folds away (recording the launch re-ranks the list), and while
    // the list fades out for the home grid
    readonly property var liveResults: panelWindow.visible && !root.homeShown ? Launcher.search(root.query, root.mode) : []
    property var results: []
    onLiveResultsChanged: if (root.launchingKey === "" && !root.homeShown) root.results = root.liveResults
    readonly property var current: root.results[root.selectedIndex] ?? null
    readonly property bool currentExpanded: !!root.current && root.current.key === root.expandedKey
    readonly property int currentActions: root.current && root.current.actions ? root.current.actions.length : 0
    // a typed search with a few matches leads with the best one under "Top hit" (not inside a mode, and not
    // when a sum's answer leads)
    readonly property bool topHit: root.mode === "" && root.results.length > 2 && root.results[0].kind !== "calc"
    // section headers only help when there's more than one section
    readonly property bool showHeaders: {
        const r = root.results;
        return r.length > 0 && r.some(x => x.section !== r[0].section);
    }

    // ---- empty query: grid (pins + most used) then recent apps; one selection walks both
    readonly property int cols: 6
    readonly property var liveHome: Launcher.home
    property var homeData: ({ grid: [], recent: [] })
    onLiveHomeChanged: if (root.launchingKey === "") root.homeData = root.liveHome
    Component.onCompleted: root.homeData = root.liveHome
    property int homeIndex: 0
    // the column the selection left the grid from (Up from the recent list goes back to it)
    property int homeCol: 0
    readonly property int gridCount: root.homeData.grid.length
    readonly property var homeItems: root.homeData.grid.concat(root.homeData.recent)
    readonly property var currentHome: root.homeItems[root.homeIndex] ?? null
    onHomeItemsChanged: if (root.homeIndex >= root.homeItems.length) root.homeIndex = Math.max(0, root.homeItems.length - 1)

    onLaunchingKeyChanged: {
        if (root.launchingKey === "") {
            if (!root.homeShown)
                root.results = root.liveResults;
            root.homeData = root.liveHome;
        }
    }

    onQueryChanged: {
        Launcher.request(root.query, root.mode);
        root.expandedKey = "";
        root.subIndex = -1;
        root.selectedIndex = 0;
        searchBadge.badgeScale = 1.18;
        kickBack.restart();
    }
    onModeChanged: {
        Launcher.request(root.query, root.mode);
        root.expandedKey = "";
        root.subIndex = -1;
        root.selectedIndex = 0;
    }
    Timer {
        id: kickBack
        interval: 90
        onTriggered: searchBadge.badgeScale = 1
    }
    onResultsChanged: {
        if (root.selectedIndex >= root.results.length)
            root.selectedIndex = Math.max(0, root.results.length - 1);
        if (root.expandedKey !== "" && !root.results.some(r => r.key === root.expandedKey)) {
            root.expandedKey = "";
            root.subIndex = -1;
        }
    }
    onSelectedIndexChanged: if (!root.currentExpanded) root.subIndex = -1

    // Shift+Enter is the alternate action (pin / unpin an app); that one keeps the launcher open
    function activate(r, alt) {
        if (!r || root.dragOut || Date.now() - root.dragEndedAt < 400)
            return;
        root.launchingKey = r.key;
        // a window is focused only once the launcher has unmapped: focus sent while it holds the keyboard
        // is undone when it lets go, and unmapping refocuses whatever sits under the pointer (follow_mouse)
        if (r.kind === "window") {
            root.pendingWindow = r;
            root.squish = 1;
            launchClose.restart();
            return;
        }
        if (!Launcher.run(r, alt)) {
            root.launchingKey = "";
            return;
        }
        root.squish = 1;
        launchClose.restart();
    }
    function activateCurrent(alt) {
        if (root.homeShown) {
            root.activate(root.currentHome, alt);
            return;
        }
        const r = root.current;
        if (r && root.currentExpanded && root.subIndex >= 0) {
            root.launchingKey = r.key;
            Launcher.run(Launcher.actionResult(r.entry, r.actions[root.subIndex], 0), false);
            root.squish = 1;
            launchClose.restart();
        } else {
            root.activate(r, alt);
        }
    }
    function runAction(r, i) {
        root.selectedIndex = root.results.indexOf(r);
        root.expandedKey = r.key;
        root.subIndex = i;
        root.activateCurrent(false);
    }

    // Tab / Right unfolds the selected app's actions; Left / Shift+Tab / Esc folds them back
    function expand() {
        if (root.homeShown || root.currentActions === 0 || root.currentExpanded)
            return false;
        root.expandedKey = root.current.key;
        root.subIndex = -1;
        revealLater.restart();
        return true;
    }
    function collapse() {
        if (root.expandedKey === "")
            return false;
        const parent = root.expandedKey;
        root.expandedKey = "";
        root.subIndex = -1;
        const i = root.results.findIndex(x => x.key === parent);
        if (i >= 0)
            root.selectedIndex = i;
        return true;
    }
    // the unfolded row has grown once its spring settles: scroll it into view then
    Timer {
        id: revealLater
        interval: 260
        onTriggered: scroller.reveal()
    }
    // one step walks through an unfolded app's actions before leaving it
    function step(by) {
        if (root.results.length === 0)
            return;
        if (by > 0 && root.currentExpanded && root.subIndex < root.currentActions - 1) {
            root.subIndex++;
            return;
        }
        if (by < 0 && root.currentExpanded && root.subIndex >= 0) {
            root.subIndex--;
            return;
        }
        const next = Math.max(0, Math.min(root.results.length - 1, root.selectedIndex + by));
        if (next === root.selectedIndex)
            return;
        root.selectedIndex = next;
        // walking up into an unfolded app lands on its last action
        if (by < 0 && root.currentExpanded)
            root.subIndex = root.currentActions - 1;
    }
    function move(by) {
        if (root.homeShown) {
            root.homeIndex = Math.max(0, Math.min(root.homeItems.length - 1, root.homeIndex + by));
            if (root.homeIndex < root.gridCount)
                root.homeCol = root.homeIndex % root.cols;
            return;
        }
        if (Math.abs(by) === 1) {
            root.step(by);
            return;
        }
        if (root.results.length === 0)
            return;
        root.selectedIndex = Math.max(0, Math.min(root.results.length - 1, root.selectedIndex + by));
        root.subIndex = -1;
    }
    // arrows walk the grid in two directions and drop into the recent list below it
    function homeStep(dir) {
        const g = root.gridCount, n = root.homeItems.length, c = root.cols;
        if (n === 0)
            return;
        let i = root.homeIndex;
        const inGrid = i < g;
        if (dir === "left") {
            if (inGrid && i % c > 0)
                i--;
        } else if (dir === "right") {
            if (inGrid && i % c < c - 1 && i + 1 < g)
                i++;
        } else if (dir === "down") {
            if (!inGrid)
                i = Math.min(n - 1, i + 1);
            else if (i + c < g)
                i += c;
            else if (Math.floor(i / c) < Math.floor((g - 1) / c))
                i = g - 1;
            else if (n > g)
                i = g;
        } else if (dir === "up") {
            if (inGrid)
                i = i - c >= 0 ? i - c : i;
            else if (i > g)
                i--;
            else if (g > 0)
                i = Math.min(g - 1, Math.floor((g - 1) / c) * c + root.homeCol);
        }
        root.homeIndex = i;
        if (i < g)
            root.homeCol = i % c;
    }
    // Alt+N runs the Nth item from the top of what's showing
    function runVisible(n) {
        if (root.homeShown) {
            root.activate(root.homeItems[n - 1], false);
            return;
        }
        const top = resultsList.indexAt(resultsList.width / 2, resultsList.contentY + 2);
        root.activate(root.results[Math.max(0, top) + n - 1], false);
    }
    // hover only selects when the pointer really moved (not when the list scrolls under it)
    function pointerMoved(p) {
        if (p.x === root.lastMouseX && p.y === root.lastMouseY)
            return false;
        root.lastMouseX = p.x;
        root.lastMouseY = p.y;
        return true;
    }

    function handleKey(event) {
        const ctrl = event.modifiers & Qt.ControlModifier;
        const shift = event.modifiers & Qt.ShiftModifier;
        const alt = event.modifiers & Qt.AltModifier;
        const k = event.key;
        const home = root.homeShown;
        if (shift && k === Qt.Key_Space && (root.lookShown || root.lookable))
            root.quickLook = !root.lookShown;
        else if (alt && k >= Qt.Key_1 && k <= Qt.Key_9)
            root.runVisible(k - Qt.Key_0);
        else if (k === Qt.Key_Backspace && root.mode !== "" && searchField.text === "")
            root.clearMode();
        else if (ctrl && (k === Qt.Key_N || k === Qt.Key_J))
            root.move(1);
        else if (ctrl && (k === Qt.Key_P || k === Qt.Key_K))
            root.move(-1);
        else if (k === Qt.Key_Down)
            home ? root.homeStep("down") : root.move(1);
        else if (k === Qt.Key_Up)
            home ? root.homeStep("up") : root.move(-1);
        else if (home && k === Qt.Key_Left)
            root.homeStep("left");
        else if (home && k === Qt.Key_Right)
            root.homeStep("right");
        else if (k === Qt.Key_PageDown)
            root.move(7);
        else if (k === Qt.Key_PageUp)
            root.move(-7);
        else if (ctrl && k === Qt.Key_Home)
            root.move(-999);
        else if (ctrl && k === Qt.Key_End)
            root.move(999);
        else if (k === Qt.Key_Tab) {
            if (!root.expand())
                root.collapse();
        } else if (k === Qt.Key_Backtab)
            root.collapse();
        else if (k === Qt.Key_Right && searchField.cursorPosition === searchField.text.length && root.currentActions > 0)
            root.expand();
        else if (k === Qt.Key_Left && root.expandedKey !== "" && (searchField.cursorPosition === 0 || root.subIndex >= 0))
            root.collapse();
        else if (k === Qt.Key_Return || k === Qt.Key_Enter)
            root.activateCurrent(shift);
        else if (k === Qt.Key_Escape) {
            if (root.lookShown)
                root.quickLook = false;
            else if (!root.collapse())
                root.isOpenLauncher = false;
        } else
            return;
        event.accepted = true;
    }

    PanelWindow {
        id: panelWindow
        WlrLayershell.namespace: "quickshell:applauncher"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.isOpenLauncher ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        anchors { top: true; bottom: true; left: true; right: true }
        exclusiveZone: -1
        color: "transparent"
        visible: root.isOpenLauncher || openS.value > 0.01 || root.dragOut
        mask: Region { item: root.dragOut ? null : panelWindow.contentItem }
        onVisibleChanged: if (!visible && root.pendingWindow) windowRelease.restart()

        // Spotlight-like: centred across the screen, the search bar's top about a fifth of the way down. The
        // bar never moves; results open below it.
        readonly property real cardW: 720
        readonly property real cardX: Math.round((width - cardW) / 2)
        readonly property real cardTop: Math.round(height * 0.2)
        // space between the bar and the results panel
        readonly property real gap: 8
        // room for the results below the bar, clear of the dock
        readonly property real maxStage: Math.max(240, Math.min(600, height - cardTop - pill.height - gap - 24 - 120))

        // open: expressive default spring (overshoots a touch); close: no overshoot, quicker
        SpringValue {
            id: openS
            target: root.isOpenLauncher ? 1 : 0
            stiffness: root.isOpenLauncher ? 380 : 700
            ratio: root.isOpenLauncher ? 0.8 : 1
            epsilon: 0.002
            onValueChanged: {
                if (!root.isOpenLauncher && value < 0.02 && !root.dragOut)
                    root.settleClosed();
            }
        }
        // the results panel hugs what it shows: it springs open below the bar (default spatial spring) and
        // folds back up into it on close
        SpringValue {
            id: hugS
            target: root.isOpenLauncher ? content.height : 0
            stiffness: root.isOpenLauncher ? 380 : 700
            ratio: root.isOpenLauncher ? 0.8 : 1
            epsilon: 0.5
        }
        SpringValue {
            id: squishS
            target: root.squish
            stiffness: 800
            ratio: 0.6
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.isOpenLauncher = false
        }

        // ---- the results panel: its own card 8 px under the bar (Spotlight's split), surface-container-high on
        // the extra-large corner. It grows downward from nothing as it opens and folds back up on close.
        Elevation {
            anchors.fill: card
            radius: card.radius
            level: 3
            opacity: card.opacity
            transform: Scale {
                origin.x: card.width / 2
                origin.y: 0
                xScale: card.squash
                yScale: card.squash
            }
        }
        ClippingRectangle {
            id: card
            readonly property real p: openS.value
            readonly property real squash: 1 - 0.05 * squishS.value
            x: panelWindow.cardX
            y: panelWindow.cardTop + pill.height + panelWindow.gap
            width: panelWindow.cardW
            height: Math.max(0, hugS.value)
            visible: height > 1
            radius: Math.min(Motion.shapeExtraLarge, height / 2)
            color: Colors.surface_container_high
            opacity: Math.max(0, Math.min(1, card.p / 0.6, height / 48))
            transform: Scale {
                origin.x: card.width / 2
                origin.y: 0
                xScale: card.squash
                yScale: card.squash
            }

            // swallow clicks so they don't close the launcher
            MouseArea { anchors.fill: parent }

            // full height from the start; the panel's height reveals it from the top down
            Item {
                id: content
                width: panelWindow.cardW
                height: 12 + stage.height + 12

                // ---- below the bar: the home grid, the results list or the empty state
                Item {
                    id: stage
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 12
                    anchors.top: parent.top
                    anchors.topMargin: 12
                    height: root.homeShown ? homeCol.implicitHeight : resultsList.count > 0 ? resultsList.height : 200

                    // ---- home (empty query)
                    Item {
                        id: homeView
                        anchors.fill: parent
                        opacity: root.homeShown ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                        SpringValue {
                            id: homeS
                            target: root.homeShown ? 1 : 0
                            stiffness: 700
                            ratio: 0.9
                            epsilon: 0.002
                        }
                        scale: 0.96 + 0.04 * homeS.value
                        transformOrigin: Item.Top

                        // the selected item's place in homeCol, for the gliding selection behind it
                        function rectOf(i) {
                            const g = root.gridCount;
                            const it = i < g ? gridRep.itemAt(i) : recentRep.itemAt(i - g);
                            if (!it || !it.parent)
                                return null;
                            // from the item's parent, so the item's own entrance motion doesn't count
                            const p = it.parent.mapToItem(homeCol, it.x, it.y);
                            if (i < g)
                                return Qt.rect(p.x, p.y, it.width, it.height);
                            return Qt.rect(p.x, p.y + it.selY, it.width, it.selH);
                        }
                        readonly property var sel: {
                            root.homeIndex;
                            root.homeData;
                            homeCol.height;
                            homeCol.width;
                            gridRep.count;
                            recentRep.count;
                            return homeView.rectOf(root.homeIndex);
                        }
                        readonly property bool selInGrid: root.homeIndex < root.gridCount
                        property bool placed: false
                        onSelChanged: homeView.glide()
                        function glide() {
                            const r = homeView.sel;
                            if (!r)
                                return;
                            if (!homeView.placed || !panelWindow.visible || card.p < 0.3) {
                                selX.jump(r.x);
                                selY.jump(r.y);
                                selW.jump(r.width);
                                selH.jump(r.height);
                                homeView.placed = panelWindow.visible;
                                return;
                            }
                            selX.target = r.x;
                            selY.target = r.y;
                            selW.target = r.width;
                            selH.target = r.height;
                        }
                        Connections {
                            target: panelWindow
                            function onVisibleChanged() {
                                homeView.placed = false;
                                Qt.callLater(homeView.glide);
                            }
                        }
                        SpringValue { id: selX; stiffness: 700; ratio: 0.8 }
                        SpringValue { id: selY; stiffness: 700; ratio: 0.8 }
                        SpringValue { id: selW; stiffness: 700; ratio: 0.85 }
                        SpringValue { id: selH; stiffness: 700; ratio: 0.85 }

                        // selected item: secondary container on the expressive 16 px list shape; it glides
                        // between grid cells and morphs into a row when it drops into the recent list
                        Rectangle {
                            x: selX.value
                            y: homeCol.y + selY.value
                            width: Math.max(8, selW.value)
                            height: Math.max(8, selH.value)
                            radius: Motion.shapeLarge
                            color: Colors.secondary_container
                            visible: root.homeItems.length > 0 && !!homeView.sel
                            opacity: Math.max(0, Math.min(1, root.stage / 4))
                        }
                        // the grid's icon badge travels with the selection
                        ShapeBadge {
                            width: 64
                            height: 64
                            x: selX.value + selW.value / 2 - width / 2
                            y: homeCol.y + selY.value + 8
                            shapeRest: "cookie4"
                            shapeActive: "clover4"
                            active: !!root.currentHome && root.launchingKey === root.currentHome.key
                            spinning: homeView.selInGrid && homeView.visible
                            badgeScale: !homeView.selInGrid ? 0 : active ? 1.3 : 1
                            color: Colors.primary_container
                        }

                        ColumnLayout {
                            id: homeCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            spacing: 0

                            Grid {
                                id: grid
                                Layout.fillWidth: true
                                columns: root.cols
                                Repeater {
                                    id: gridRep
                                    model: ScriptModel {
                                        values: root.homeData.grid
                                        objectProp: "key"
                                    }
                                    delegate: Clickable {
                                        id: tile
                                        required property var modelData
                                        required property int index
                                        readonly property bool current: root.homeShown && root.homeIndex === index
                                        readonly property bool launching: root.launchingKey === modelData.key
                                        width: stage.width / root.cols
                                        height: 108
                                        restRadius: Motion.shapeMedium
                                        pressedRadius: Motion.shapeLarge
                                        contentColor: current ? Colors.on_secondary_container : Colors.on_surface
                                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                                        onClicked: mouse => {
                                            if (mouse.button === Qt.RightButton)
                                                Launcher.togglePin(tile.modelData.entry);
                                            else
                                                root.activate(tile.modelData, false);
                                        }
                                        Connections {
                                            target: tile.mouseArea
                                            function onPositionChanged(mouse) {
                                                if (root.pointerMoved(tile.mapToItem(null, mouse.x, mouse.y))) {
                                                    root.homeIndex = tile.index;
                                                    root.homeCol = tile.index % root.cols;
                                                }
                                            }
                                        }
                                        DragOut {
                                            anchors.fill: parent
                                            area: tile.mouseArea
                                            mimeData: Launcher.dragData(tile.modelData)
                                            imageItem: tileIcon.visible ? tileIcon : null
                                            onStarted: root.dragStarted()
                                            onFinished: root.dragFinished()
                                        }
                                        // cells pop in one after another as the card opens
                                        Appear {
                                            shown: root.isOpenLauncher
                                            delay: 60 + tile.index * 22
                                            frameSpring: true
                                        }

                                        IconImage {
                                            id: tileIcon
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            y: 16
                                            implicitSize: 48
                                            source: Launcher.iconFor(tile.modelData)
                                            visible: source.toString() !== "" && status !== Image.Error
                                            scale: tile.launching ? 1.28 : (tile.current ? 1.08 : 1)
                                            Behavior on scale { Spring { speed: "fast" } }
                                        }
                                        Icon {
                                            anchors.centerIn: tileIcon
                                            visible: !tileIcon.visible
                                            size: 32
                                            name: tile.modelData.glyph
                                            color: tile.current ? Colors.on_primary_container : Colors.on_surface_variant
                                        }
                                        StyledText {
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            y: 76
                                            width: parent.width - 12
                                            horizontalAlignment: Text.AlignHCenter
                                            role: "labelLarge"
                                            color: tile.contentColor
                                            elide: Text.ElideRight
                                            text: tile.modelData.title
                                        }
                                    }
                                }
                            }

                            Collapse {
                                open: root.homeData.recent.length > 0
                                gap: 8
                                frameSpring: true
                                ColumnLayout {
                                    spacing: 2
                                    StyledText {
                                        Layout.leftMargin: 16
                                        Layout.preferredHeight: 32
                                        verticalAlignment: Text.AlignVCenter
                                        role: "labelLarge"
                                        emphasized: true
                                        color: Colors.on_surface_variant
                                        text: "Recent"
                                    }
                                    Repeater {
                                        id: recentRep
                                        model: ScriptModel {
                                            values: root.homeData.recent
                                            objectProp: "key"
                                        }
                                        delegate: LauncherRow {
                                            id: recentRow
                                            required property var modelData
                                            required property int index
                                            Layout.fillWidth: true
                                            result: modelData
                                            rowH: 52
                                            actionsEnabled: false
                                            current: root.homeShown && root.homeIndex === root.gridCount + index
                                            launching: root.launchingKey === modelData.key
                                            shownNow: root.stage > index + 3
                                            onActivated: root.activate(recentRow.modelData, false)
                                            onPinToggled: Launcher.togglePin(recentRow.modelData.entry)
                                            onDragStarted: root.dragStarted()
                                            onDragFinished: root.dragFinished()
                                            onPointerMoved: (scene, subIndex) => {
                                                if (root.pointerMoved(scene))
                                                    root.homeIndex = root.gridCount + recentRow.index;
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---- results (a query or a mode)
                    ListView {
                        id: resultsList
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        // hugs the rows up to the room there is, right under the bar
                        height: Math.min(panelWindow.maxStage, Math.max(64, contentHeight))
                        opacity: root.homeShown ? 0 : 1
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                        SpringValue {
                            id: listS
                            target: root.homeShown ? 0 : 1
                            stiffness: 700
                            ratio: 0.9
                            epsilon: 0.002
                        }
                        scale: 0.96 + 0.04 * listS.value
                        transformOrigin: Item.Top
                        clip: true
                        reuseItems: true
                        spacing: 2
                        // rows only exist while the window shows: the app list is rebuilt once per desktop entry as
                        // they load, and a closed launcher re-made every row each time (~250 MB left behind)
                        model: root.results
                        // kept in step by hand: a model reset makes the ListView fall back to row 0, which a plain
                        // binding would not undo
                        currentIndex: root.selectedIndex
                        onCountChanged: Qt.callLater(() => { if (resultsList.currentIndex !== root.selectedIndex) resultsList.currentIndex = root.selectedIndex; })
                        Connections {
                            target: root
                            function onSelectedIndexChanged() { resultsList.currentIndex = root.selectedIndex; }
                        }
                        highlightFollowsCurrentItem: false
                        ScrollIntoView { id: scroller; view: resultsList }
                        boundsBehavior: Flickable.StopAtBounds

                        // wheel / flick scrolling leaves the selected row behind, so once the list settles the
                        // selection moves to the row under the pointer (or the nearest visible one)
                        HoverHandler { id: listHover }
                        onContentYChanged: if (!scroller.running) keepInView.restart()
                        Timer {
                            id: keepInView
                            interval: 90
                            onTriggered: {
                                const it = resultsList.currentItem;
                                if (scroller.running || resultsList.count === 0)
                                    return;
                                const top = resultsList.contentY, bottom = top + resultsList.height;
                                // a pooled (scrolled-out) selected row has no item: judge by its index instead
                                const above = it ? it.y < top : root.selectedIndex < resultsList.indexAt(resultsList.width / 2, top + 2);
                                if (it && it.y + it.height > top + 4 && it.y < bottom - 4)
                                    return;
                                const y = listHover.hovered ? listHover.point.position.y : (above ? 8 : resultsList.height - 8);
                                const idx = resultsList.indexAt(resultsList.width / 2, top + Math.max(2, Math.min(resultsList.height - 2, y)));
                                if (idx >= 0)
                                    root.selectedIndex = idx;
                            }
                        }

                        // selected row: secondary container with the expressive 16px list shape. Its two
                        // edges ride separate springs so the blob stretches toward the row it moves to
                        // and snaps back behind it.
                        Rectangle {
                            id: blob
                            // in the content item so it scrolls with the rows (children of a ListView
                            // otherwise sit in the viewport)
                            parent: resultsList.contentItem
                            readonly property real topT: resultsList.currentItem ? resultsList.currentItem.y + resultsList.currentItem.selY : topE
                            readonly property real bottomT: resultsList.currentItem ? topT + resultsList.currentItem.selH : bottomE
                            property real topE: 0
                            property real bottomE: 64
                            property real lastTop: 0
                            property bool movingDown: true
                            function sync() {
                                if (!resultsList.currentItem)
                                    return;
                                movingDown = topT > lastTop;
                                lastTop = topT;
                                topE = topT;
                                bottomE = bottomT;
                            }
                            onTopTChanged: sync()
                            onBottomTChanged: sync()
                            Behavior on topE { Spring { speed: blob.movingDown ? "default" : "fast" } }
                            Behavior on bottomE { Spring { speed: blob.movingDown ? "fast" : "default" } }
                            z: -1
                            x: 0
                            y: topE
                            width: resultsList.width
                            height: Math.max(8, bottomE - topE)
                            radius: Motion.shapeLarge
                            color: Colors.secondary_container
                            visible: resultsList.count > 0
                            opacity: Math.max(0, Math.min(1, root.stage / 4))
                        }

                        delegate: LauncherRow {
                            id: row
                            required property var modelData
                            required property int index
                            width: resultsList.width
                            result: modelData
                            current: index === root.selectedIndex
                            launching: root.launchingKey === modelData.key
                            expanded: root.expandedKey === modelData.key
                            sub: current && expanded ? root.subIndex : -1
                            // Spotlight's "Top hit": the best match leads on its own, a little taller; its section
                            // follows under its own header
                            header: modelData.kind === "calc" ? ""
                                : index === 0 && root.topHit ? "Top hit"
                                : (root.showHeaders || root.topHit) && (index === 0 || (index === 1 && root.topHit) || root.results[index - 1]?.section !== modelData.section) ? modelData.section : ""
                            rowH: modelData.kind === "calc" ? 96 : index === 0 && root.topHit ? 64 : 52
                            shownNow: index >= 9 || root.stage > index
                            onActivated: root.activate(row.modelData, false)
                            onPinToggled: Launcher.togglePin(row.modelData.entry)
                            onLookToggled: {
                                root.selectedIndex = row.index;
                                root.quickLook = !root.lookShown;
                            }
                            onExpandToggled: {
                                root.selectedIndex = row.index;
                                if (!root.expand())
                                    root.collapse();
                            }
                            onActionActivated: i => root.runAction(row.modelData, i)
                            onDragStarted: root.dragStarted()
                            onDragFinished: root.dragFinished()
                            onPointerMoved: (scene, subIndex) => {
                                if (!root.pointerMoved(scene))
                                    return;
                                root.selectedIndex = row.index;
                                if (row.expanded)
                                    root.subIndex = subIndex;
                            }
                        }
                    }

                    // nothing matched: a big turning shape that pops in
                    ColumnLayout {
                        id: emptyState
                        readonly property bool shown: !root.homeShown && resultsList.count === 0 && root.launchingKey === ""
                        anchors.centerIn: parent
                        visible: opacity > 0.02
                        opacity: shown ? 1 : 0
                        scale: shown ? 1 : 0.6
                        spacing: 16
                        Behavior on opacity { Fade {} }
                        Behavior on scale { Spring {} }
                        ShapeBadge {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 104
                            Layout.preferredHeight: 104
                            shapeRest: "softBurst"
                            spinning: emptyState.shown && emptyState.visible
                            color: Colors.secondary_container
                            Icon { anchors.centerIn: parent; size: 40; name: root.shownMode.empty ? root.shownMode.icon : "search_off"; color: Colors.on_secondary_container }
                        }
                        SwapText {
                            Layout.alignment: Qt.AlignHCenter
                            role: "titleMedium"
                            value: root.mode === "" ? "No results"
                                : root.mode === "files" && Launcher.filesBusy ? "Searching…"
                                : root.modeInfo ? root.modeInfo.empty : ""
                        }
                    }
                }

            }
        }

        // ---- Quick Look: its own card beside the results panel, top-aligned with it; it grows out of the
        // panel's side
        QuickLook {
            x: card.x + panelWindow.cardW + 12
            y: card.y
            width: Math.min(560, panelWindow.width - x - 24)
            height: Math.max(320, Math.min(540, panelWindow.height - y - 120))
            shown: root.lookShown
            // the last file stays while the card folds away
            Binding on path { when: root.lookable; value: root.current?.path ?? ""; restoreMode: Binding.RestoreNone }
            Binding on isDir { when: root.lookable; value: !!root.current?.isDir; restoreMode: Binding.RestoreNone }
            onOpenRequested: root.activateCurrent(false)
            onRevealRequested: root.activateCurrent(true)
            onCloseRequested: root.quickLook = false
        }

        // ---- the search bar: a floating full-round M3 search bar, Spotlight's capsule. It never moves; it pops
        // in (scale 0.92 -> 1 around its centre + fade) and the results panel opens below it.
        Elevation {
            anchors.fill: pill
            radius: pill.radius
            level: 3
            opacity: pill.opacity
            transform: Scale {
                origin.x: pill.width / 2
                origin.y: pill.height / 2
                xScale: pill.zoom
                yScale: pill.zoom
            }
        }
        Rectangle {
            id: pill
            readonly property real zoom: (0.92 + 0.08 * card.p) * card.squash
            x: panelWindow.cardX
            y: panelWindow.cardTop
            width: panelWindow.cardW
            height: 64
            radius: height / 2
            color: Colors.surface_container_high
            opacity: Math.max(0, Math.min(1, card.p / 0.6))
            transform: Scale {
                origin.x: pill.width / 2
                origin.y: pill.height / 2
                xScale: pill.zoom
                yScale: pill.zoom
            }
            // swallow clicks so they don't close the launcher
            MouseArea { anchors.fill: parent }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 8
                anchors.rightMargin: 4
                spacing: 0

                // the search glyph sits on a shape that turns into a clover once there's a query
                ShapeBadge {
                    id: searchBadge
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 48
                    shapeRest: "cookie4"
                    shapeActive: "clover4"
                    active: root.query.length > 0 || root.mode !== ""
                    spinning: active && card.p > 0.5
                    color: active ? Colors.primary : Colors.secondary_container
                    Icon {
                        anchors.centerIn: parent
                        name: "search"
                        color: searchBadge.active ? Colors.on_primary : Colors.on_secondary_container
                    }
                }

                // the active prefix mode as an input chip; it grows in beside the glyph
                Collapse {
                    horizontal: true
                    open: root.mode !== ""
                    frameSpring: true
                    gap: 8
                    Layout.alignment: Qt.AlignVCenter
                    Chip {
                        kind: "input"
                        selected: true
                        icon: root.shownMode.icon
                        text: root.shownMode.label
                        trailingIcon: "close"
                        onClicked: root.clearMode()
                        onTrailingClicked: root.clearMode()
                    }
                }

                TextInput {
                    id: searchField
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 8
                    color: Colors.on_surface
                    selectionColor: Colors.primary
                    selectedTextColor: Colors.on_primary
                    font.family: Typography.family
                    font.pixelSize: Typography.size("titleLarge")
                    font.variableAxes: Typography.axes(Typography.size("titleLarge"))
                    font.weight: Typography.weight("titleLarge")
                    clip: true
                    onTextChanged: root.takeText(text)

                    // Tab is ours (actions), not focus navigation
                    activeFocusOnTab: false
                    Keys.onPressed: event => root.handleKey(event)

                    Item {
                        anchors.fill: parent
                        opacity: searchField.text.length === 0 ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { Fade {} }
                        SwapText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleLarge"
                            color: Colors.on_surface_variant
                            value: root.modeInfo ? root.modeInfo.hint : "Search apps, windows and more"
                        }
                    }
                }

                // Spotlight's quick buttons: the ready prefix modes as round tonal buttons at the bar's end. Hovering
                // one slides its label out; a click (or typing its character) starts the mode. They step aside
                // once there's a query or a mode.
                Collapse {
                    horizontal: true
                    open: root.homeShown && Launcher.readyModes.length > 0
                    frameSpring: true
                    gap: 8
                    Layout.alignment: Qt.AlignVCenter
                    Row {
                        spacing: 4
                        Repeater {
                            model: Launcher.readyModes
                            delegate: Clickable {
                                id: modeBtn
                                required property var modelData
                                required property int index
                                SpringValue {
                                    id: labelS
                                    target: modeBtn.hovered ? 1 : 0
                                    stiffness: 800
                                    ratio: 0.8
                                    epsilon: 0.002
                                }
                                height: 40
                                width: 40 + (modeLabel.implicitWidth + 8 + modeKey.width + 12) * labelS.value
                                clip: true
                                restRadius: height / 2
                                pressedRadius: Motion.shapeMedium
                                color: Colors.secondary_container
                                contentColor: Colors.on_secondary_container
                                onClicked: root.startMode(modeBtn.modelData)
                                Appear {
                                    shown: root.isOpenLauncher
                                    delay: 120 + modeBtn.index * 40
                                    frameSpring: true
                                }
                                Icon {
                                    x: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: modeBtn.modelData.icon
                                    color: modeBtn.contentColor
                                }
                                Row {
                                    x: 40
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8
                                    opacity: labelS.value
                                    StyledText {
                                        id: modeLabel
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelLarge"
                                        color: modeBtn.contentColor
                                        text: modeBtn.modelData.label
                                    }
                                    KeyCap {
                                        id: modeKey
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: modeBtn.modelData.char
                                        tint: modeBtn.contentColor
                                    }
                                }
                            }
                        }
                    }
                }

                // live result count
                Rectangle {
                    id: countPill
                    readonly property bool shown: !root.homeShown
                    Layout.preferredHeight: 32
                    Layout.preferredWidth: shown ? Math.max(32, countDigits.implicitWidth + 20) : 0
                    Layout.rightMargin: shown ? 4 : 0
                    radius: height / 2
                    color: Colors.secondary_container
                    opacity: shown ? 1 : 0
                    scale: shown ? 1 : 0.5
                    Behavior on Layout.preferredWidth { Spring {} }
                    Behavior on opacity { Fade {} }
                    Behavior on scale { Spring { speed: "fast" } }
                    RollingDigits {
                        id: countDigits
                        anchors.centerIn: parent
                        role: "labelLarge"
                        text: String(root.results.length)
                        color: Colors.on_secondary_container
                    }
                }

                IconButton {
                    icon: "close"
                    opacity: searchField.text.length > 0 || root.mode !== "" ? 1 : 0
                    enabled: opacity > 0
                    visible: opacity > 0
                    Behavior on opacity { Fade {} }
                    onClicked: {
                        root.mode = "";
                        searchField.text = "";
                        searchField.forceActiveFocus();
                    }
                }
            }
        }
    }
}
