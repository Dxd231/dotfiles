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
    property var shownMode: ({ label: "", char: "", icon: "search", empty: "" })
    onModeInfoChanged: if (root.modeInfo) root.shownMode = root.modeInfo
    readonly property bool homeShown: root.query === "" && root.mode === ""
    readonly property bool emojiGridShown: !root.homeShown && root.mode === "emoji" && root.results.length > 0
    // expressive accent family per mode: calc & emoji lean tertiary, others lean primary
    readonly property bool modeTertiary: root.mode === "calc" || root.mode === "emoji"
    readonly property color modeAccent: root.modeTertiary ? Colors.tertiary : Colors.primary
    readonly property color modeOnAccent: root.modeTertiary ? Colors.on_tertiary : Colors.on_primary
    readonly property color modeContainer: root.modeTertiary ? Colors.tertiary_container : Colors.primary_container
    readonly property color modeOnContainer: root.modeTertiary ? Colors.on_tertiary_container : Colors.on_primary_container
    // inline mode buttons in the capsule (clipboard has its own dedicated switcher pill; `,` still activates inline mode)
    readonly property var capsuleModes: Launcher.readyModes.filter(m => m.key !== "clipboard")
    function openClipboard() {
        root.isOpenLauncher = false;
        Launcher.switchToClipboard();
    }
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
        root.homeCol = -1;
        root.homeRow = 0;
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
            if (root.dirty && !root.dragOut)
                root.settleClosed();
            pendingWindow = null;
            dirty = true;
            root.lastMouseX = -1;
            root.lastMouseY = -1;
            launchClose.stop();
            searchField.forceActiveFocus();
            stageTimer.restart();
            Qt.callLater(root.resetResultsScroll);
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
        root.results = [];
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

    // ---- empty query: Asymmetric Bento (1 Hero + 5x2 quick launch) then recent apps; one selection walks both
    readonly property int cols: 5
    readonly property var liveHome: Launcher.home
    property var homeData: ({ grid: [], recent: [] })
    onLiveHomeChanged: if (root.launchingKey === "") root.homeData = root.liveHome
    Component.onCompleted: root.homeData = root.liveHome
    property int homeIndex: 0
    // remembered column (-1 = Hero, 0..4 = 5x2 grid) & row (0..1) for smooth 2D arrow navigation
    property int homeCol: -1
    property int homeRow: 0
    property bool showHidden: false
    Connections {
        target: Launcher
        function onHiddenCountChanged() {
            if (Launcher.hiddenCount === 0)
                root.showHidden = false;
        }
    }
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

    property bool _resettingScroll: false
    function resetResultsScroll() {
        root._resettingScroll = true;
        scroller.stop();
        keepInView.stop();
        resultsList.currentIndex = root.selectedIndex;
        resultsList.positionViewAtBeginning();
        if (root.emojiGridShown) {
            emojiGrid.currentIndex = root.selectedIndex;
            emojiGrid.positionViewAtBeginning();
        }
        root._resettingScroll = false;
    }

    onQueryChanged: {
        Launcher.request(root.query, root.mode);
        root.expandedKey = "";
        root.subIndex = -1;
        root.selectedIndex = 0;
        searchBadge.badgeScale = 1.18;
        kickBack.restart();
        Qt.callLater(root.resetResultsScroll);
    }
    onModeChanged: {
        Launcher.request(root.query, root.mode);
        root.expandedKey = "";
        root.subIndex = -1;
        root.selectedIndex = 0;
        Qt.callLater(root.resetResultsScroll);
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
        Qt.callLater(() => {
            resultsList.currentIndex = root.selectedIndex;
            if (root.selectedIndex === 0)
                root.resetResultsScroll();
        });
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
            Launcher.run(Launcher.actionResult(r.entryId, r.actions[root.subIndex], 0), false);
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
            if (root.homeIndex === 0) {
                root.homeCol = -1;
            } else if (root.homeIndex < root.gridCount) {
                root.homeCol = (root.homeIndex - 1) % root.cols;
                root.homeRow = Math.floor((root.homeIndex - 1) / root.cols);
            }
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
    // arrows walk the Asymmetric Bento (0 = Hero, 1..5 = top right row, 6..10 = bottom right row) and Recent below
    function homeStep(dir) {
        const g = root.gridCount, n = root.homeItems.length, c = root.cols;
        if (n === 0)
            return;
        let i = root.homeIndex;
        const inGrid = i < g;
        if (dir === "left") {
            if (inGrid && i >= 1) {
                const col = (i - 1) % c;
                i = col === 0 ? 0 : i - 1;
            }
        } else if (dir === "right") {
            if (i === 0 && g > 1) {
                i = (root.homeRow === 1 && 1 + c < g) ? (1 + c) : 1;
            } else if (inGrid && i >= 1) {
                const col = (i - 1) % c;
                if (col < c - 1 && i + 1 < g)
                    i++;
            }
        } else if (dir === "down") {
            if (!inGrid)
                i = Math.min(n - 1, i + 1);
            else if (i === 0) {
                if (n > g)
                    i = g;
            } else if (i + c < g)
                i += c;
            else if (i <= c && g > 1 + c)
                i = g - 1;
            else if (n > g)
                i = g;
        } else if (dir === "up") {
            if (i > g)
                i--;
            else if (i === g) {
                if (g > 0) {
                    if (root.homeCol < 0 || g === 1)
                        i = 0;
                    else {
                        const base = g > 1 + c ? 1 + c : 1;
                        i = Math.min(g - 1, base + root.homeCol);
                    }
                }
            } else if (i >= 1 + c)
                i -= c;
        }
        root.homeIndex = i;
        if (i === 0) {
            root.homeCol = -1;
        } else if (i < g) {
            root.homeCol = (i - 1) % c;
            root.homeRow = Math.floor((i - 1) / c);
        }
    }
    // arrows walk the 7-column visual emoji grid
    function emojiStep(dir) {
        const n = root.results.length;
        if (n === 0)
            return;
        const c = 7;
        let i = root.selectedIndex;
        if (dir === "left")
            i = Math.max(0, i - 1);
        else if (dir === "right")
            i = Math.min(n - 1, i + 1);
        else if (dir === "down")
            i = i + c < n ? i + c : n - 1;
        else if (dir === "up")
            i = i - c >= 0 ? i - c : i;
        root.selectedIndex = i;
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
    // hover only selects when the pointer really moved (not on initial enter after open or list scroll)
    function pointerMoved(p) {
        if (root.lastMouseX < 0) {
            root.lastMouseX = p.x;
            root.lastMouseY = p.y;
            return false;
        }
        if (Math.hypot(p.x - root.lastMouseX, p.y - root.lastMouseY) < 4)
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
            home ? root.homeStep("down") : root.emojiGridShown ? root.emojiStep("down") : root.move(1);
        else if (k === Qt.Key_Up)
            home ? root.homeStep("up") : root.emojiGridShown ? root.emojiStep("up") : root.move(-1);
        else if (home && k === Qt.Key_Left)
            root.homeStep("left");
        else if (home && k === Qt.Key_Right)
            root.homeStep("right");
        else if (root.emojiGridShown && k === Qt.Key_Left && (searchField.text === "" || searchField.cursorPosition === 0))
            root.emojiStep("left");
        else if (root.emojiGridShown && k === Qt.Key_Right && (searchField.text === "" || searchField.cursorPosition === searchField.text.length))
            root.emojiStep("right");
        else if (k === Qt.Key_PageDown)
            root.move(7);
        else if (k === Qt.Key_PageUp)
            root.move(-7);
        else if (ctrl && k === Qt.Key_Home)
            root.move(-999);
        else if (ctrl && k === Qt.Key_End)
            root.move(999);
        else if (ctrl && k === Qt.Key_Tab)
            root.openClipboard();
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
        readonly property real cardW: 820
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
                    height: root.homeShown ? homeCol.implicitHeight : root.emojiGridShown ? emojiView.implicitHeight : resultsList.count > 0 ? resultsList.height : 200

                    // ---- home (empty query): Asymmetric Bento (Hero + 5x2) + Segmented M3E Recent cards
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

                        readonly property bool gridFocused: root.homeShown && root.homeIndex < root.gridCount
                        readonly property bool recentFocused: root.homeShown && root.homeIndex >= root.gridCount

                        ColumnLayout {
                            id: homeCol
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: parent.top
                            spacing: 10

                            // Bento grid eyebrow pill + optional Hidden apps drawer toggle
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 4
                                Layout.rightMargin: 4
                                spacing: 8
                                Rectangle {
                                    Layout.preferredHeight: 28
                                    Layout.preferredWidth: gridHeadRow.implicitWidth + 24
                                    radius: height / 2
                                    color: homeView.gridFocused ? Colors.primary_container : Colors.surface_container_highest
                                    Behavior on color { ColorFade {} }
                                    Row {
                                        id: gridHeadRow
                                        anchors.centerIn: parent
                                        spacing: 6
                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            size: 15
                                            name: "apps"
                                            color: homeView.gridFocused ? Colors.on_primary_container : Colors.on_surface_variant
                                            Behavior on color { ColorFade {} }
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "labelMedium"
                                            preset: "eyebrow"
                                            color: homeView.gridFocused ? Colors.on_primary_container : Colors.on_surface_variant
                                            Behavior on color { ColorFade {} }
                                            text: "Quick launch"
                                        }
                                    }
                                }
                                Item { Layout.fillWidth: true }
                                Clickable {
                                    id: hiddenToggle
                                    visible: Launcher.hiddenCount > 0
                                    Layout.preferredHeight: 28
                                    Layout.preferredWidth: hiddenBtnRow.implicitWidth + 22
                                    restRadius: height / 2
                                    pressedRadius: Motion.shapeSmall
                                    color: root.showHidden ? Colors.secondary_container : Colors.surface_container_highest
                                    contentColor: root.showHidden ? Colors.on_secondary_container : Colors.on_surface_variant
                                    onClicked: root.showHidden = !root.showHidden
                                    Row {
                                        id: hiddenBtnRow
                                        anchors.centerIn: parent
                                        spacing: 5
                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            size: 15
                                            name: "visibility_off"
                                            color: hiddenToggle.contentColor
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "labelMedium"
                                            preset: "eyebrow"
                                            color: hiddenToggle.contentColor
                                            text: "Hidden"
                                        }
                                        RollingDigits {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "labelMedium"
                                            preset: "badge"
                                            color: hiddenToggle.contentColor
                                            text: String(Launcher.hiddenCount)
                                        }
                                    }
                                }
                            }

                            // Asymmetric Bento: Left Hero (214 x 236) + Right 5x2 Quick Launch Grid (572 x 236)
                            Row {
                                id: bentoRow
                                Layout.fillWidth: true
                                spacing: 10
                                visible: root.homeData.grid.length > 0

                                // Left Hero tile (index 0) — outer slot owns Appear so it never fights heroTile's focus scale/opacity
                                Item {
                                    id: heroSlot
                                    visible: root.homeData.grid.length > 0
                                    width: 214
                                    height: 236
                                    z: heroTile.current ? 2 : 0
                                    Appear {
                                        shown: root.isOpenLauncher
                                        delay: 40
                                        frameSpring: true
                                    }
                                    Clickable {
                                        id: heroTile
                                        readonly property var modelData: root.homeData.grid.length > 0 ? root.homeData.grid[0] : null
                                        readonly property bool current: root.homeShown && root.homeIndex === 0
                                        readonly property bool launching: !!modelData && root.launchingKey === modelData.key
                                        readonly property bool pinned: !!modelData && Launcher.isPinned(modelData.entryId)
                                        readonly property int launches: modelData && modelData.entryId ? Launcher.launchCount(modelData.entryId) : 0
                                        anchors.fill: parent
                                        animate: false
                                    SpringValue {
                                        id: heroRadS
                                        target: heroTile.pressed ? Motion.shapeLarge : heroTile.current ? Motion.shapeExtraLargeIncreased : Motion.shapeExtraLarge
                                        stiffness: 800
                                        ratio: 0.72
                                        epsilon: 0.2
                                    }
                                    SpringValue {
                                        id: heroS
                                        target: heroTile.launching ? 0.95 : heroTile.current ? 1.03 : 1.0
                                        stiffness: 800
                                        ratio: 0.72
                                        epsilon: 0.002
                                    }
                                    SpringValue {
                                        id: heroIconS
                                        target: heroTile.launching ? 1.22 : heroTile.current ? 1.06 : 1.0
                                        stiffness: 800
                                        ratio: 0.65
                                        epsilon: 0.002
                                    }
                                    SpringValue {
                                        id: heroBadgeS
                                        target: heroTile.launching ? 1.2 : heroTile.current ? 1.0 : 0.0
                                        stiffness: 700
                                        ratio: 0.68
                                        epsilon: 0.005
                                    }
                                    radius: heroRadS.value
                                    scale: heroS.value
                                    color: "transparent"
                                    contentColor: heroTile.current ? Colors.on_primary_container : Colors.on_secondary_container
                                    Behavior on contentColor { ColorFade {} }
                                    opacity: !homeView.gridFocused ? 0.88 : heroTile.current ? 1.0 : 0.84
                                    Behavior on opacity { Fade {} }
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    onClicked: mouse => {
                                        if (!heroTile.modelData)
                                            return;
                                        if (mouse.button === Qt.RightButton)
                                            Launcher.togglePin(heroTile.modelData.entryId);
                                        else
                                            root.activate(heroTile.modelData, false);
                                    }
                                    Connections {
                                        target: heroTile.mouseArea
                                        function onPositionChanged(mouse) {
                                            if (root.pointerMoved(heroTile.mapToItem(null, mouse.x, mouse.y))) {
                                                root.homeIndex = 0;
                                                root.homeCol = -1;
                                            }
                                        }
                                    }
                                    DragOut {
                                        anchors.fill: parent
                                        area: heroTile.mouseArea
                                        mimeData: Launcher.dragData(heroTile.modelData)
                                        imageItem: heroIcon.visible ? heroIcon : null
                                        onStarted: root.dragStarted()
                                        onFinished: root.dragFinished()
                                    }

                                    // clipped card fill + sculptural flat tonal corner watermark (under StateLayer)
                                    ClippingRectangle {
                                        z: -1
                                        anchors.fill: parent
                                        radius: heroRadS.value
                                        color: heroTile.current ? Colors.primary_container : Colors.secondary_container
                                        Behavior on color { ColorFade {} }
                                        MaterialShape {
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            anchors.rightMargin: -28
                                            anchors.bottomMargin: -28
                                            width: 140
                                            height: 140
                                            shape: "cookie9"
                                            color: Qt.alpha(heroTile.contentColor, 0.09)
                                        }
                                    }

                                    // top bar: eyebrow tag + lazy hover actions
                                    RowLayout {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 14
                                        spacing: 6
                                        Rectangle {
                                            Layout.preferredHeight: 24
                                            Layout.preferredWidth: heroTagRow.implicitWidth + 18
                                            radius: height / 2
                                            color: heroTile.current ? Colors.primary : Colors.surface_container_highest
                                            Behavior on color { ColorFade {} }
                                            Row {
                                                id: heroTagRow
                                                anchors.centerIn: parent
                                                spacing: 4
                                                Icon {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    size: 13
                                                    name: heroTile.pinned ? "keep" : "auto_awesome"
                                                    color: heroTile.current ? Colors.on_primary : Colors.on_surface_variant
                                                }
                                                StyledText {
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    role: "labelSmall"
                                                    preset: "eyebrow"
                                                    color: heroTile.current ? Colors.on_primary : Colors.on_surface_variant
                                                    text: heroTile.pinned ? "Pinned" : heroTile.launches > 0 ? "Top · " + heroTile.launches + "×" : "Top app"
                                                }
                                            }
                                        }
                                        Item { Layout.fillWidth: true }
                                        Loader {
                                            id: heroHideLoader
                                            z: 3
                                            property bool btnHovered: false
                                            readonly property bool want: heroTile.hovered || btnHovered
                                            SpringValue {
                                                id: heroHideVis
                                                target: heroHideLoader.want ? 1 : 0
                                                stiffness: 900
                                                ratio: 0.85
                                                epsilon: 0.005
                                            }
                                            active: want || heroHideVis.value > 0.01
                                            onItemChanged: if (!item) btnHovered = false
                                            Connections {
                                                target: heroHideLoader.item
                                                ignoreUnknownSignals: true
                                                function onHoveredChanged() { heroHideLoader.btnHovered = !!heroHideLoader.item && heroHideLoader.item.hovered; }
                                            }
                                            sourceComponent: Clickable {
                                                implicitWidth: 26
                                                implicitHeight: 26
                                                restRadius: height / 2
                                                pressedRadius: Motion.shapeExtraSmall
                                                color: Qt.alpha(heroTile.contentColor, 0.14)
                                                contentColor: heroTile.contentColor
                                                opacity: heroHideVis.value
                                                scale: 0.78 + 0.22 * heroHideVis.value
                                                onClicked: if (heroTile.modelData) Launcher.hideApp(heroTile.modelData.entryId)
                                                Icon {
                                                    anchors.centerIn: parent
                                                    size: 15
                                                    name: "visibility_off"
                                                    color: parent.contentColor
                                                }
                                                Tooltip { text: "Hide from launcher" }
                                            }
                                        }
                                        Loader {
                                            id: heroForgetLoader
                                            z: 3
                                            property bool btnHovered: false
                                            readonly property bool canForget: !heroTile.pinned && !!heroTile.modelData && !!heroTile.modelData.entryId && Launcher.frecency(heroTile.modelData.entryId) > 0
                                            readonly property bool want: canForget && (heroTile.hovered || btnHovered)
                                            SpringValue {
                                                id: heroForgetVis
                                                target: heroForgetLoader.want ? 1 : 0
                                                stiffness: 900
                                                ratio: 0.85
                                                epsilon: 0.005
                                            }
                                            active: want || heroForgetVis.value > 0.01
                                            onItemChanged: if (!item) btnHovered = false
                                            Connections {
                                                target: heroForgetLoader.item
                                                ignoreUnknownSignals: true
                                                function onHoveredChanged() { heroForgetLoader.btnHovered = !!heroForgetLoader.item && heroForgetLoader.item.hovered; }
                                            }
                                            sourceComponent: Clickable {
                                                implicitWidth: 26
                                                implicitHeight: 26
                                                restRadius: height / 2
                                                pressedRadius: Motion.shapeExtraSmall
                                                color: Qt.alpha(heroTile.contentColor, 0.14)
                                                contentColor: heroTile.contentColor
                                                opacity: heroForgetVis.value
                                                scale: 0.78 + 0.22 * heroForgetVis.value
                                                onClicked: if (heroTile.modelData) Launcher.forgetLaunch(heroTile.modelData.entryId)
                                                Icon {
                                                    anchors.centerIn: parent
                                                    size: 15
                                                    name: "close"
                                                    color: parent.contentColor
                                                }
                                                Tooltip { text: "Remove from frequent" }
                                            }
                                        }
                                    }

                                    // large icon stage with pop-in spinning cookie9 medallion
                                    Item {
                                        x: 16
                                        y: 54
                                        width: 76
                                        height: 76
                                        Item {
                                            anchors.fill: parent
                                            scale: heroBadgeS.value
                                            visible: heroTile.current || heroTile.launching || heroBadgeS.value > 0.02
                                            Loader {
                                                anchors.fill: parent
                                                active: heroTile.current || heroTile.launching || heroBadgeS.value > 0.02
                                                sourceComponent: ShapeBadge {
                                                    anchors.fill: parent
                                                    ownHover: false
                                                    calmRest: false
                                                    shapeRest: "cookie9"
                                                    shapeActive: "clover4"
                                                    active: heroTile.launching
                                                    spinning: heroTile.current && homeView.visible && panelWindow.visible
                                                    color: Colors.primary
                                                }
                                            }
                                        }
                                        IconImage {
                                            id: heroIcon
                                            anchors.centerIn: parent
                                            implicitSize: 48
                                            source: Launcher.iconFor(heroTile.modelData)
                                            visible: source.toString() !== "" && status !== Image.Error
                                            scale: heroIconS.value
                                        }
                                        Icon {
                                            anchors.centerIn: parent
                                            visible: !heroIcon.visible
                                            size: 32
                                            name: heroTile.modelData ? heroTile.modelData.glyph : "apps"
                                            scale: heroIconS.value
                                            color: heroTile.current ? Colors.on_primary : heroTile.contentColor
                                            Behavior on color { ColorFade {} }
                                        }
                                    }

                                    // editorial app title + subtitle + bottom-right Open cue
                                    ColumnLayout {
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        anchors.leftMargin: 16
                                        anchors.rightMargin: 16
                                        anchors.bottomMargin: 14
                                        spacing: 2
                                        StyledText {
                                            Layout.fillWidth: true
                                            role: "titleLarge"
                                            preset: "editorial"
                                            active: heroTile.current
                                            color: heroTile.contentColor
                                            elide: Text.ElideRight
                                            text: heroTile.modelData ? heroTile.modelData.title : ""
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 8
                                            StyledText {
                                                Layout.fillWidth: true
                                                role: "bodySmall"
                                                color: heroTile.contentColor
                                                opacity: 0.78
                                                elide: Text.ElideRight
                                                text: heroTile.modelData && heroTile.modelData.subtitle ? heroTile.modelData.subtitle : "Launch app"
                                            }
                                            Rectangle {
                                                Layout.preferredHeight: 26
                                                Layout.preferredWidth: heroOpenRow.implicitWidth + 16
                                                radius: height / 2
                                                color: Colors.primary
                                                SpringValue {
                                                    id: heroOpenS
                                                    target: heroTile.current ? 1 : 0
                                                    stiffness: 800
                                                    ratio: 0.78
                                                    epsilon: 0.005
                                                }
                                                opacity: heroOpenS.value
                                                scale: 0.86 + 0.14 * heroOpenS.value
                                                Row {
                                                    id: heroOpenRow
                                                    anchors.centerIn: parent
                                                    spacing: 4
                                                    StyledText {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        role: "labelSmall"
                                                        preset: "badge"
                                                        color: Colors.on_primary
                                                        text: "Open"
                                                    }
                                                    KeyCap {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        text: "↵"
                                                        tint: Colors.on_primary
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    }
                                }

                                // Right 5x2 Quick Launch Grid (indices 1..10)
                                Grid {
                                    id: grid
                                    readonly property real tileGap: 8
                                    readonly property real availW: stage.width - heroSlot.width - bentoRow.spacing
                                    readonly property real tileW: Math.floor((availW - (root.cols - 1) * tileGap) / root.cols)
                                    columns: root.cols
                                    spacing: tileGap
                                    Repeater {
                                        id: gridRep
                                        model: ScriptModel {
                                            values: root.homeData.grid.slice(1)
                                            objectProp: "key"
                                        }
                                        delegate: Item {
                                            id: tileSlot
                                            required property var modelData
                                            required property int index
                                            width: grid.tileW
                                            height: 114
                                            z: tile.current ? 2 : 0
                                            // outer slot owns Appear so it never fights tile's focus scale/opacity
                                            Appear {
                                                shown: root.isOpenLauncher
                                                delay: 55 + tileSlot.index * 18
                                                frameSpring: true
                                            }
                                            Clickable {
                                                id: tile
                                                readonly property var modelData: tileSlot.modelData
                                                readonly property int index: tileSlot.index
                                                readonly property int homeIdx: tileSlot.index + 1
                                                readonly property bool current: root.homeShown && root.homeIndex === homeIdx
                                                readonly property bool launching: root.launchingKey === tileSlot.modelData.key
                                                readonly property bool pinned: Launcher.isPinned(tileSlot.modelData.entryId)
                                                anchors.fill: parent
                                                animate: false
                                            SpringValue {
                                                id: radS
                                                target: tile.pressed ? Motion.shapeMedium : tile.current ? Motion.shapeExtraLarge : Motion.shapeLarge
                                                stiffness: 800
                                                ratio: 0.72
                                                epsilon: 0.2
                                            }
                                            SpringValue {
                                                id: tileS
                                                target: tile.launching ? 0.94 : tile.current ? 1.04 : 1.0
                                                stiffness: 800
                                                ratio: 0.7
                                                epsilon: 0.002
                                            }
                                            SpringValue {
                                                id: iconS
                                                target: tile.launching ? 1.22 : tile.current ? 1.05 : 1.0
                                                stiffness: 800
                                                ratio: 0.65
                                                epsilon: 0.002
                                            }
                                            SpringValue {
                                                id: badgeS
                                                target: tile.launching ? 1.22 : tile.current ? 1.0 : 0.0
                                                stiffness: 700
                                                ratio: 0.68
                                                epsilon: 0.005
                                            }
                                            radius: radS.value
                                            scale: tileS.value
                                            color: tile.current ? Colors.primary_container : Colors.surface_container_highest
                                            Behavior on color { ColorFade {} }
                                            contentColor: tile.current ? Colors.on_primary_container : Colors.on_surface
                                            Behavior on contentColor { ColorFade {} }
                                            opacity: !homeView.gridFocused ? 0.88 : tile.current ? 1.0 : 0.78
                                            Behavior on opacity { Fade {} }
                                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                                            onClicked: mouse => {
                                                if (mouse.button === Qt.RightButton)
                                                    Launcher.togglePin(tile.modelData.entryId);
                                                else
                                                    root.activate(tile.modelData, false);
                                            }
                                            Connections {
                                                target: tile.mouseArea
                                                function onPositionChanged(mouse) {
                                                    if (root.pointerMoved(tile.mapToItem(null, mouse.x, mouse.y))) {
                                                        root.homeIndex = tile.homeIdx;
                                                        root.homeCol = tile.index % root.cols;
                                                        root.homeRow = Math.floor(tile.index / root.cols);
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

                                            // pin indicator dot (vivid tertiary at rest, high-contrast on_primary_container when focused)
                                            Rectangle {
                                                visible: tile.pinned
                                                anchors.top: parent.top
                                                anchors.right: parent.right
                                                anchors.topMargin: 11
                                                anchors.rightMargin: 11
                                                width: 7
                                                height: 7
                                                radius: Motion.shapeFull
                                                color: tile.current ? Colors.on_primary_container : Colors.tertiary
                                                Behavior on color { ColorFade {} }
                                            }
                                            // hover action: hide app from launcher (compact 22 px tonal circle concentric with 28 px corner)
                                            Loader {
                                                id: tileHideLoader
                                                z: 3
                                                property bool btnHovered: false
                                                readonly property bool want: tile.hovered || btnHovered
                                                SpringValue {
                                                    id: tileHideVis
                                                    target: tileHideLoader.want ? 1 : 0
                                                    stiffness: 900
                                                    ratio: 0.85
                                                    epsilon: 0.005
                                                }
                                                anchors.top: parent.top
                                                anchors.left: parent.left
                                                anchors.topMargin: 7
                                                anchors.leftMargin: 7
                                                active: want || tileHideVis.value > 0.01
                                                onItemChanged: if (!item) btnHovered = false
                                                Connections {
                                                    target: tileHideLoader.item
                                                    ignoreUnknownSignals: true
                                                    function onHoveredChanged() { tileHideLoader.btnHovered = !!tileHideLoader.item && tileHideLoader.item.hovered; }
                                                }
                                                sourceComponent: Clickable {
                                                    width: 22
                                                    height: 22
                                                    restRadius: height / 2
                                                    pressedRadius: Motion.shapeExtraSmall
                                                    color: Qt.alpha(tile.contentColor, 0.14)
                                                    contentColor: tile.current ? Colors.on_primary_container : Colors.on_surface_variant
                                                    opacity: tileHideVis.value
                                                    scale: 0.78 + 0.22 * tileHideVis.value
                                                    onClicked: Launcher.hideApp(tile.modelData.entryId)
                                                    Icon {
                                                        anchors.centerIn: parent
                                                        size: 13
                                                        name: "visibility_off"
                                                        color: parent.contentColor
                                                    }
                                                    Tooltip { text: "Hide from launcher" }
                                                }
                                            }
                                            // hover action: remove unpinned frequent app from launch history
                                            Loader {
                                                id: tileForgetLoader
                                                z: 3
                                                property bool btnHovered: false
                                                anchors.top: parent.top
                                                anchors.right: parent.right
                                                anchors.topMargin: 7
                                                anchors.rightMargin: 7
                                                readonly property bool canForget: !tile.pinned && !!tile.modelData.entryId && Launcher.frecency(tile.modelData.entryId) > 0
                                                readonly property bool want: canForget && (tile.hovered || btnHovered)
                                                SpringValue {
                                                    id: tileForgetVis
                                                    target: tileForgetLoader.want ? 1 : 0
                                                    stiffness: 900
                                                    ratio: 0.85
                                                    epsilon: 0.005
                                                }
                                                active: want || tileForgetVis.value > 0.01
                                                onItemChanged: if (!item) btnHovered = false
                                                Connections {
                                                    target: tileForgetLoader.item
                                                    ignoreUnknownSignals: true
                                                    function onHoveredChanged() { tileForgetLoader.btnHovered = !!tileForgetLoader.item && tileForgetLoader.item.hovered; }
                                                }
                                                sourceComponent: Clickable {
                                                    width: 22
                                                    height: 22
                                                    restRadius: height / 2
                                                    pressedRadius: Motion.shapeExtraSmall
                                                    color: Qt.alpha(tile.contentColor, 0.14)
                                                    contentColor: tile.current ? Colors.on_primary_container : Colors.on_surface_variant
                                                    opacity: tileForgetVis.value
                                                    scale: 0.78 + 0.22 * tileForgetVis.value
                                                    onClicked: Launcher.forgetLaunch(tile.modelData.entryId)
                                                    Icon {
                                                        anchors.centerIn: parent
                                                        size: 13
                                                        name: "close"
                                                        color: parent.contentColor
                                                    }
                                                    Tooltip { text: "Remove from frequent" }
                                                }
                                            }

                                            // pop-in high-contrast cookie9 medallion framing focused icon (generous scalloped collar)
                                            Item {
                                                id: tileBadgeWrap
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                y: 18
                                                width: 60
                                                height: 60
                                                scale: badgeS.value
                                                visible: tile.current || tile.launching || badgeS.value > 0.02
                                                Loader {
                                                    anchors.fill: parent
                                                    active: tile.current || tile.launching || badgeS.value > 0.02
                                                    sourceComponent: ShapeBadge {
                                                        anchors.fill: parent
                                                        ownHover: false
                                                        calmRest: false
                                                        shapeRest: "cookie9"
                                                        shapeActive: "clover4"
                                                        active: tile.launching
                                                        spinning: tile.current && homeView.visible && panelWindow.visible
                                                        color: Colors.primary
                                                    }
                                                }
                                            }

                                            IconImage {
                                                id: tileIcon
                                                anchors.centerIn: tileBadgeWrap
                                                implicitSize: 38
                                                source: Launcher.iconFor(tile.modelData)
                                                visible: source.toString() !== "" && status !== Image.Error
                                                scale: iconS.value
                                            }
                                            Icon {
                                                anchors.centerIn: tileBadgeWrap
                                                visible: !tileIcon.visible
                                                size: 26
                                                name: tile.modelData.glyph
                                                scale: iconS.value
                                                color: tile.current ? Colors.on_primary : Colors.on_surface_variant
                                                Behavior on color { ColorFade {} }
                                            }
                                            StyledText {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                y: 84
                                                width: parent.width - 14
                                                horizontalAlignment: Text.AlignHCenter
                                                role: "labelLarge"
                                                emphasized: tile.current
                                                active: tile.current
                                                color: tile.contentColor
                                                elide: Text.ElideRight
                                                text: tile.modelData.title
                                            }
                                            }
                                        }
                                    }
                                }
                            }

                            Collapse {
                                open: root.homeData.recent.length > 0
                                gap: 4
                                frameSpring: true
                                Layout.fillWidth: true
                                ColumnLayout {
                                    width: parent.width
                                    spacing: 8

                                    // Recent eyebrow pill
                                    Rectangle {
                                        Layout.leftMargin: 4
                                        Layout.preferredHeight: 28
                                        Layout.preferredWidth: recHeadRow.implicitWidth + 24
                                        radius: height / 2
                                        color: homeView.recentFocused ? Colors.secondary_container : Colors.surface_container_highest
                                        Behavior on color { ColorFade {} }
                                        Row {
                                            id: recHeadRow
                                            anchors.centerIn: parent
                                            spacing: 6
                                            Icon {
                                                anchors.verticalCenter: parent.verticalCenter
                                                size: 15
                                                name: "history"
                                                color: homeView.recentFocused ? Colors.on_secondary_container : Colors.on_surface_variant
                                                Behavior on color { ColorFade {} }
                                            }
                                            StyledText {
                                                anchors.verticalCenter: parent.verticalCenter
                                                role: "labelMedium"
                                                preset: "eyebrow"
                                                color: homeView.recentFocused ? Colors.on_secondary_container : Colors.on_surface_variant
                                                Behavior on color { ColorFade {} }
                                                text: "Recent"
                                            }
                                        }
                                    }

                                    // M3E segmented surface cards for Recent apps
                                    ColumnLayout {
                                        id: recentListCol
                                        Layout.fillWidth: true
                                        spacing: 2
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
                                                segPos: recentRep.count <= 1 ? "only" : index === 0 ? "first" : index === recentRep.count - 1 ? "last" : "middle"
                                                actionsEnabled: false
                                                removable: true
                                                current: root.homeShown && root.homeIndex === root.gridCount + index
                                                launching: root.launchingKey === modelData.key
                                                shownNow: root.stage > index + 3
                                                onActivated: root.activate(recentRow.modelData, false)
                                                onPinToggled: Launcher.togglePin(recentRow.modelData.entryId)
                                                onRemoveRequested: Launcher.forgetLaunch(recentRow.modelData.entryId)
                                                onHideRequested: Launcher.hideApp(recentRow.modelData.entryId)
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

                            // Hidden apps drawer (toggled from the "Hidden · N" pill; restores apps to search & home)
                            Collapse {
                                open: root.showHidden && Launcher.hiddenCount > 0
                                gap: 4
                                frameSpring: true
                                Layout.fillWidth: true
                                Rectangle {
                                    width: parent.width
                                    implicitHeight: hiddenListCol.implicitHeight + 12
                                    radius: Motion.shapeLargeIncreased
                                    color: Colors.surface_container
                                    ColumnLayout {
                                        id: hiddenListCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: 6
                                        spacing: 4
                                        Repeater {
                                            model: Launcher.hiddenEntries
                                            delegate: Rectangle {
                                                id: hidRow
                                                required property var modelData
                                                Layout.fillWidth: true
                                                height: 46
                                                radius: Motion.shapeMedium
                                                color: Colors.surface_container_high
                                                RowLayout {
                                                    anchors.fill: parent
                                                    anchors.leftMargin: 12
                                                    anchors.rightMargin: 8
                                                    spacing: 10
                                                    Image {
                                                        Layout.preferredWidth: 26
                                                        Layout.preferredHeight: 26
                                                        sourceSize: Qt.size(52, 52)
                                                        fillMode: Image.PreserveAspectFit
                                                        source: Launcher.iconSource(hidRow.modelData.icon)
                                                    }
                                                    StyledText {
                                                        Layout.fillWidth: true
                                                        role: "bodyMedium"
                                                        emphasized: true
                                                        elide: Text.ElideRight
                                                        text: hidRow.modelData.name
                                                    }
                                                    Clickable {
                                                        Layout.preferredHeight: 30
                                                        Layout.preferredWidth: restoreRow.implicitWidth + 20
                                                        restRadius: height / 2
                                                        pressedRadius: Motion.shapeSmall
                                                        color: Colors.primary_container
                                                        contentColor: Colors.on_primary_container
                                                        onClicked: Launcher.unhideApp(hidRow.modelData)
                                                        Row {
                                                            id: restoreRow
                                                            anchors.centerIn: parent
                                                            spacing: 5
                                                            Icon {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                size: 15
                                                                name: "visibility"
                                                                color: Colors.on_primary_container
                                                            }
                                                            StyledText {
                                                                anchors.verticalCenter: parent.verticalCenter
                                                                role: "labelMedium"
                                                                emphasized: true
                                                                color: Colors.on_primary_container
                                                                text: "Restore"
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---- results (a query or a mode, except emoji which uses its own 7-column visual grid)
                    ListView {
                        id: resultsList
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        // hugs the rows up to the room there is, right under the bar
                        height: Math.min(panelWindow.maxStage, Math.max(64, contentHeight))
                        opacity: (root.homeShown || root.emojiGridShown) ? 0 : 1
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                        SpringValue {
                            id: listS
                            target: (root.homeShown || root.emojiGridShown) ? 0 : 1
                            stiffness: 700
                            ratio: 0.9
                            epsilon: 0.002
                        }
                        scale: 0.96 + 0.04 * listS.value
                        transformOrigin: Item.Top
                        clip: true
                        spacing: 2
                        // rows only exist while the window shows: the app list is rebuilt once per desktop entry as
                        // they load, and a closed launcher re-made every row each time (~250 MB left behind).
                        // Diffed, not reset: Launcher.search hands back the same object for an unchanged app or
                        // action row, so a keystroke builds only the rows that are new
                        model: ScriptModel {
                            values: root.results
                            comparisonMode: ObjectComparison.Identity
                        }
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
                        onContentYChanged: if (!scroller.running && !root._resettingScroll && root.isOpenLauncher && resultsList.visible) keepInView.restart()
                        Timer {
                            id: keepInView
                            interval: 90
                            onTriggered: {
                                const it = resultsList.currentItem;
                                if (scroller.running || root._resettingScroll || !root.isOpenLauncher || resultsList.count === 0)
                                    return;
                                const top = resultsList.contentY, bottom = top + resultsList.height;
                                if (root.selectedIndex === 0 && Math.abs(top - resultsList.originY) < 4)
                                    return;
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

                        delegate: LauncherRow {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property bool _isHero: modelData.kind === "calc" || (index === 0 && root.topHit)
                            readonly property bool _prevSame: !row._isHero && index > 0
                                && !(index - 1 === 0 && root.topHit)
                                && root.results[index - 1]?.kind !== "calc"
                                && root.results[index - 1]?.section === modelData.section
                            readonly property bool _nextSame: !row._isHero && index + 1 < root.results.length
                                && root.results[index + 1]?.kind !== "calc"
                                && root.results[index + 1]?.section === modelData.section
                            width: resultsList.width
                            result: modelData
                            current: index === root.selectedIndex
                            launching: root.launchingKey === modelData.key
                            expanded: root.expandedKey === modelData.key
                            topHit: index === 0 && root.topHit
                            segPos: row._isHero ? "" : (!row._prevSame && !row._nextSame) ? "only" : !row._prevSame ? "first" : !row._nextSame ? "last" : "middle"
                            sub: current && expanded ? root.subIndex : -1
                            // Spotlight's "Top hit": the best match leads on its own as an elevated card; its section
                            // follows under its own pill header
                            header: modelData.kind === "calc" ? ""
                                : index === 0 && root.topHit ? "Top hit"
                                : (root.showHeaders || root.topHit) && (index === 0 || (index === 1 && root.topHit) || root.results[index - 1]?.section !== modelData.section) ? modelData.section : ""
                            rowH: modelData.kind === "calc" ? 124 : index === 0 && root.topHit ? 96 : 58
                            shownNow: index >= 9 || root.stage > index
                            onActivated: root.activate(row.modelData, false)
                            onAltActivated: root.activate(row.modelData, true)
                            onPinToggled: Launcher.togglePin(row.modelData.entryId)
                            onHideRequested: Launcher.hideApp(row.modelData.entryId)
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

                    // ---- visual 7-column emoji tile grid (`:` mode) + floating preview footer
                    Item {
                        id: emojiView
                        readonly property int cols: 7
                        readonly property real cellW: Math.floor(stage.width / cols)
                        readonly property real cellH: 84
                        readonly property int maxRows: Math.max(1, Math.min(4, Math.floor((panelWindow.maxStage - 58) / cellH)))
                        readonly property real gridH: Math.max(1, Math.min(maxRows, Math.ceil(Math.max(1, root.results.length) / cols))) * cellH
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        implicitHeight: gridH + 10 + emojiFooter.height
                        height: implicitHeight
                        opacity: root.emojiGridShown ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                        SpringValue {
                            id: emojiS
                            target: root.emojiGridShown ? 1 : 0
                            stiffness: 700
                            ratio: 0.9
                            epsilon: 0.002
                        }
                        scale: 0.96 + 0.04 * emojiS.value
                        transformOrigin: Item.Top

                        GridView {
                            id: emojiGrid
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: parent.top
                            width: emojiView.cols * emojiView.cellW
                            height: emojiView.gridH
                            cellWidth: emojiView.cellW
                            cellHeight: emojiView.cellH
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            highlightFollowsCurrentItem: false
                            model: root.emojiGridShown ? root.results : []
                            currentIndex: root.selectedIndex
                            onCountChanged: Qt.callLater(() => {
                                if (emojiGrid.currentIndex !== root.selectedIndex)
                                    emojiGrid.currentIndex = root.selectedIndex;
                            })
                            Connections {
                                target: root
                                function onSelectedIndexChanged() {
                                    if (!root.emojiGridShown)
                                        return;
                                    emojiGrid.currentIndex = root.selectedIndex;
                                    emojiGrid.positionViewAtIndex(root.selectedIndex, GridView.Contain);
                                }
                            }
                            delegate: Item {
                                id: eCell
                                required property var modelData
                                required property int index
                                width: emojiGrid.cellWidth
                                height: emojiGrid.cellHeight
                                z: eTile.current ? 2 : 0

                                Clickable {
                                    id: eTile
                                    readonly property bool current: root.emojiGridShown && root.selectedIndex === eCell.index
                                    readonly property bool launching: root.launchingKey === eCell.modelData.key
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    animate: false
                                    SpringValue {
                                        id: eRadS
                                        target: eTile.pressed ? Motion.shapeMedium : eTile.current ? Motion.shapeExtraLargeIncreased : Motion.shapeLarge
                                        stiffness: 800
                                        ratio: 0.72
                                        epsilon: 0.2
                                    }
                                    SpringValue {
                                        id: eScaleS
                                        target: eTile.launching ? 0.92 : eTile.current ? 1.06 : 1.0
                                        stiffness: 800
                                        ratio: 0.7
                                        epsilon: 0.002
                                    }
                                    SpringValue {
                                        id: eGlyphS
                                        target: eTile.launching ? 1.3 : eTile.current ? 1.16 : 1.0
                                        stiffness: 800
                                        ratio: 0.65
                                        epsilon: 0.002
                                    }
                                    SpringValue {
                                        id: eBadgeS
                                        target: eTile.launching ? 1.18 : eTile.current ? 1.0 : 0.0
                                        stiffness: 700
                                        ratio: 0.68
                                        epsilon: 0.005
                                    }
                                    radius: eRadS.value
                                    scale: eScaleS.value
                                    color: eTile.current ? Colors.tertiary_container : Colors.surface_container_highest
                                    Behavior on color { ColorFade {} }
                                    contentColor: eTile.current ? Colors.on_tertiary_container : Colors.on_surface
                                    opacity: eTile.current ? 1.0 : 0.78
                                    Behavior on opacity { Fade {} }
                                    onClicked: root.activate(eCell.modelData, false)
                                    Connections {
                                        target: eTile.mouseArea
                                        function onPositionChanged(mouse) {
                                            if (root.pointerMoved(eTile.mapToItem(null, mouse.x, mouse.y)))
                                                root.selectedIndex = eCell.index;
                                        }
                                    }
                                    DragOut {
                                        anchors.fill: parent
                                        area: eTile.mouseArea
                                        mimeData: Launcher.dragData(eCell.modelData)
                                        onStarted: root.dragStarted()
                                        onFinished: root.dragFinished()
                                    }

                                    // Loader-gated spinning cookie9 medallion behind ONLY the focused emoji tile
                                    Item {
                                        anchors.centerIn: parent
                                        width: 56
                                        height: 56
                                        scale: eBadgeS.value
                                        visible: eTile.current || eTile.launching || eBadgeS.value > 0.02
                                        Loader {
                                            anchors.fill: parent
                                            active: eTile.current || eTile.launching || eBadgeS.value > 0.02
                                            sourceComponent: ShapeBadge {
                                                anchors.fill: parent
                                                ownHover: false
                                                calmRest: false
                                                shapeRest: "cookie9"
                                                shapeActive: "clover4"
                                                active: eTile.launching
                                                spinning: eTile.current && emojiView.visible && panelWindow.visible
                                                color: Colors.tertiary
                                            }
                                        }
                                    }

                                    Text {
                                        anchors.centerIn: parent
                                        text: eCell.modelData.emoji || ""
                                        font.pixelSize: 34
                                        scale: eGlyphS.value
                                    }
                                }
                            }
                        }

                        // floating preview footer: focused emoji + editorial name + Copy cue
                        Rectangle {
                            id: emojiFooter
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.top: emojiGrid.bottom
                            anchors.topMargin: 10
                            height: 48
                            radius: Motion.shapeLargeIncreased
                            color: Colors.surface_container
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 10
                                spacing: 10
                                Text {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: root.current && root.current.kind === "emoji" ? root.current.emoji : ""
                                    font.pixelSize: 24
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    role: "titleSmall"
                                    preset: "editorial"
                                    color: Colors.on_surface
                                    elide: Text.ElideRight
                                    text: root.current && root.current.kind === "emoji" ? root.current.title : ""
                                }
                                StyledText {
                                    Layout.alignment: Qt.AlignVCenter
                                    role: "labelMedium"
                                    preset: "eyebrow"
                                    color: Colors.on_surface_variant
                                    text: root.results.length > 0 ? (root.selectedIndex + 1) + " / " + root.results.length : ""
                                }
                                Rectangle {
                                    Layout.alignment: Qt.AlignVCenter
                                    Layout.preferredHeight: 32
                                    Layout.preferredWidth: emojiCopyRow.implicitWidth + 20
                                    radius: height / 2
                                    color: Colors.tertiary
                                    Row {
                                        id: emojiCopyRow
                                        anchors.centerIn: parent
                                        spacing: 6
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "labelLarge"
                                            preset: "badge"
                                            color: Colors.on_tertiary
                                            text: "Copy"
                                        }
                                        KeyCap {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "↵"
                                            tint: Colors.on_tertiary
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // nothing matched: a big still ghost that pops in
                    ColumnLayout {
                        id: emptyState
                        readonly property bool shown: !root.homeShown && resultsList.count === 0 && root.launchingKey === ""
                        SpringValue {
                            id: emptyS
                            target: emptyState.shown ? 1 : 0.6
                            stiffness: 700
                            ratio: 0.78
                            epsilon: 0.002
                        }
                        anchors.centerIn: parent
                        visible: opacity > 0.02
                        opacity: shown ? 1 : 0
                        scale: emptyS.value
                        spacing: 16
                        Behavior on opacity { Fade {} }
                        // the empty-state shape: a still ghost
                        ShapeIcon {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.preferredWidth: 104
                            Layout.preferredHeight: 104
                            shape: "ghostish"
                            color: Colors.secondary_container
                            iconSize: 40
                            icon: root.shownMode.empty ? root.shownMode.icon : "search_off"
                            iconColor: Colors.on_secondary_container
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

        // ---- Quick Look: its own card beside the results panel, top-aligned with it; lazy-built on first use
        property bool _qlUsed: false
        Connections {
            target: root
            function onLookShownChanged() { if (root.lookShown) panelWindow._qlUsed = true; }
        }
        Loader {
            active: panelWindow._qlUsed || root.lookShown
            x: card.x + panelWindow.cardW + 12
            y: card.y
            width: Math.min(560, panelWindow.width - x - 24)
            height: Math.max(320, Math.min(540, panelWindow.height - y - 120))
            sourceComponent: QuickLook {
                anchors.fill: parent
                shown: root.lookShown
                // the last file stays while the card folds away
                Binding on path { when: root.lookable; value: root.current?.path ?? ""; restoreMode: Binding.RestoreNone }
                Binding on isDir { when: root.lookable; value: !!root.current?.isDir; restoreMode: Binding.RestoreNone }
                onOpenRequested: root.activateCurrent(false)
                onRevealRequested: root.activateCurrent(true)
                onCloseRequested: root.quickLook = false
            }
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
        ClippingRectangle {
            id: pill
            readonly property real zoom: (0.92 + 0.08 * card.p) * card.squash
            x: panelWindow.cardX
            y: panelWindow.cardTop
            width: panelWindow.cardW
            height: 64
            radius: height / 2
            color: root.mode !== "" ? root.modeContainer : Colors.surface_container_high
            Behavior on color { ColorFade {} }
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
                anchors.rightMargin: 8
                spacing: 0

                // the search glyph sits on a morphing shape that shifts to a vivid mode accent when active
                ShapeBadge {
                    id: searchBadge
                    Layout.preferredWidth: 48
                    Layout.preferredHeight: 48
                    calmRest: false
                    shapeRest: "cookie4"
                    shapeActive: root.mode !== "" ? "cookie9" : "clover4"
                    active: root.query.length > 0 || root.mode !== ""
                    spinning: active && card.p > 0.5
                    color: root.mode !== "" ? root.modeAccent : active ? Colors.primary : Colors.primary_container
                    Icon {
                        anchors.centerIn: parent
                        name: root.mode !== "" ? root.shownMode.icon : "search"
                        color: root.mode !== "" ? root.modeOnAccent : searchBadge.active ? Colors.on_primary : Colors.on_primary_container
                    }
                }

                // the active prefix mode as a vivid solid accent pill on the tinted capsule; grows in beside the badge
                Collapse {
                    horizontal: true
                    open: root.mode !== ""
                    frameSpring: true
                    gap: 8
                    Layout.alignment: Qt.AlignVCenter
                    Clickable {
                        id: modePill
                        implicitHeight: 38
                        implicitWidth: modePillRow.implicitWidth + 24
                        restRadius: height / 2
                        pressedRadius: Motion.shapeMedium
                        color: root.modeAccent
                        contentColor: root.modeOnAccent
                        onClicked: root.clearMode()
                        Row {
                            id: modePillRow
                            anchors.centerIn: parent
                            spacing: 6
                            KeyCap {
                                anchors.verticalCenter: parent.verticalCenter
                                text: root.shownMode.char || ""
                                visible: text.length > 0
                                tint: modePill.contentColor
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                preset: "badge"
                                color: modePill.contentColor
                                text: root.shownMode.label
                            }
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 16
                                name: "close"
                                color: modePill.contentColor
                            }
                        }
                    }
                }

                TextInput {
                    id: searchField
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 8
                    color: root.mode !== "" ? root.modeOnContainer : Colors.on_surface
                    selectionColor: root.mode !== "" ? root.modeAccent : Colors.primary
                    selectedTextColor: root.mode !== "" ? root.modeOnAccent : Colors.on_primary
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
                            color: root.mode !== "" ? Qt.alpha(root.modeOnContainer, 0.68) : Colors.on_surface_variant
                            value: root.modeInfo ? root.modeInfo.hint : "Search anything…"
                        }
                    }
                }

                // Spotlight's quick mode buttons: fixed-width hover-stable tonal buttons with rich tooltips
                Collapse {
                    horizontal: true
                    open: root.homeShown && root.capsuleModes.length > 0
                    frameSpring: true
                    gap: 8
                    Layout.alignment: Qt.AlignVCenter
                    Row {
                        spacing: 4
                        Repeater {
                            model: root.capsuleModes
                            delegate: Clickable {
                                id: modeBtn
                                required property var modelData
                                required property int index
                                readonly property bool isTert: modelData.key === "calc" || modelData.key === "emoji"
                                width: 40
                                height: 40
                                restRadius: height / 2
                                pressedRadius: Motion.shapeMedium
                                color: modeBtn.hovered
                                    ? (modeBtn.isTert ? Colors.tertiary_container : Colors.primary_container)
                                    : Colors.surface_container_highest
                                contentColor: modeBtn.hovered
                                    ? (modeBtn.isTert ? Colors.on_tertiary_container : Colors.on_primary_container)
                                    : Colors.on_surface_variant
                                onClicked: root.startMode(modeBtn.modelData)
                                Appear {
                                    shown: root.isOpenLauncher
                                    delay: 100 + modeBtn.index * 32
                                    frameSpring: true
                                }
                                Icon {
                                    anchors.centerIn: parent
                                    size: 20
                                    name: modeBtn.modelData.icon
                                    color: modeBtn.contentColor
                                }
                                Tooltip {
                                    text: modeBtn.modelData.label
                                    keys: modeBtn.modelData.char
                                    below: true
                                }
                            }
                        }
                    }
                }

                // live result count pill (frame-time spring width + scale, padded left & right)
                Item {
                    id: countWrap
                    readonly property bool shown: !root.homeShown
                    SpringValue {
                        id: countW
                        target: countWrap.shown ? Math.max(36, countDigits.implicitWidth + 24) : 0
                        stiffness: 800
                        ratio: 0.8
                        epsilon: 0.5
                    }
                    SpringValue {
                        id: countS
                        target: countWrap.shown ? 1 : 0
                        stiffness: 800
                        ratio: 0.75
                        epsilon: 0.002
                    }
                    Layout.preferredHeight: 34
                    Layout.preferredWidth: Math.max(0, countW.value)
                    Layout.rightMargin: countWrap.shown ? 4 : 0
                    visible: countW.value > 1
                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: root.mode !== "" ? root.modeAccent : Colors.primary_container
                        Behavior on color { ColorFade {} }
                        opacity: countS.value
                        scale: 0.6 + 0.4 * countS.value
                        clip: true
                        RollingDigits {
                            id: countDigits
                            anchors.centerIn: parent
                            role: "labelLarge"
                            preset: "badge"
                            text: String(root.results.length)
                            color: root.mode !== "" ? root.modeOnAccent : Colors.on_primary_container
                        }
                    }
                }

                IconButton {
                    icon: "close"
                    contentColor: root.mode !== "" ? root.modeOnContainer : Colors.on_surface_variant
                    opacity: searchField.text.length > 0 || root.mode !== "" ? 1 : 0
                    enabled: opacity > 0
                    visible: opacity > 0
                    Behavior on opacity { Fade {} }
                    onClicked: {
                        root.mode = "";
                        searchField.text = "";
                        searchField.forceActiveFocus();
                    }
                    Tooltip {
                        text: "Clear search"
                        keys: "Esc"
                        below: true
                    }
                }

                // vivid fixed-width Launcher <-> Clipboard switcher pill (Ctrl+Tab or click; never shifts on hover)
                Clickable {
                    id: clipSwitch
                    Layout.alignment: Qt.AlignVCenter
                    Layout.leftMargin: 6
                    implicitHeight: 42
                    implicitWidth: swRow.implicitWidth + 24
                    restRadius: height / 2
                    pressedRadius: Motion.shapeMedium
                    color: root.modeTertiary ? Colors.secondary_container : Colors.tertiary_container
                    contentColor: root.modeTertiary ? Colors.on_secondary_container : Colors.on_tertiary_container
                    onClicked: root.openClipboard()
                    Appear {
                        shown: root.isOpenLauncher
                        delay: 140
                        frameSpring: true
                    }
                    Row {
                        id: swRow
                        anchors.centerIn: parent
                        spacing: 6
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 20
                            name: "content_paste"
                            color: clipSwitch.contentColor
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelLarge"
                            preset: "badge"
                            color: clipSwitch.contentColor
                            text: "Clips"
                        }
                        KeyCap {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "^⇥"
                            tint: clipSwitch.contentColor
                        }
                    }
                    Tooltip {
                        text: "Switch to Clipboard"
                        keys: "Ctrl+Tab"
                        below: true
                    }
                }
            }
        }
    }
}
