pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.Components
import qs.Modules
import qs.Services

// Unified M3 Expressive popup host for Modules/Dock:
//   - mode === "menu":    Android 16 segmented MenuGroup right-click menu (DockAppMenu)
//   - mode === "windows": Exposé-style live multi-window strip (DockWindowStrip)
//   - mode === "peek":    Single-window hover live preview (DockWindowStrip, no focus grab)
//   - mode === "stack":   Downloads stack grid (DockDownloadsGrid) + Space QuickLook
// Uses a fixed full-screen layer-shell window with a Region mask (never resizes the window per frame).
Scope {
    id: host

    property var missionControl: null

    property bool isOpen: false
    property string mode: "windows" // menu | windows | peek | stack
    property Item targetAnchor: null
    property string targetAppKey: ""
    property string targetRawAppId: ""
    property string targetAppName: ""
    property string targetAppIcon: ""
    property var targetEntry: null
    property var windows: []
    property var appActions: []
    property var dockActions: []
    property var recents: []

    property int selectedIndex: 0
    property bool keyNav: false
    property bool looking: false
    readonly property var lookFile: isOpen && mode === "stack" && looking && selectedIndex >= 0 && selectedIndex < Downloads.files.length
        ? Downloads.files[selectedIndex] : null

    property real anchorCenterX: 960
    property real lastClosedAt: 0
    property string lastClosedKey: ""

    readonly property bool isPeek: mode === "peek"

    function sortedWindows(wins) {
        return (wins || []).slice().sort((a, b) => Dock.getWorkspaceId(a) - Dock.getWorkspaceId(b))
    }

    function updateAnchor() {
        if (!targetAnchor) return
        const p = targetAnchor.mapToItem(null, targetAnchor.width / 2, 0)
        if (!isNaN(p.x) && p.x > 0)
            anchorCenterX = p.x
    }

    function buildMenuGroups(cell) {
        const appA = []
        const dockA = []
        if (!cell.isWin) {
            const acts = Array.from(cell.entry?.actions ?? [])
            for (const a of acts)
                appA.push({ text: a.name, icon: "add", run: () => { if (!Launcher.launch(cell.entry, a)) a.execute() } })
            if (acts.length === 0 && cell.running && cell.entry)
                appA.push({ text: "New window", icon: "add", run: () => Dock.launchApp(cell.rawAppId, cell.appKey) })
            const rescued = cell.rescued
            if (rescued && cell.running && (rescued.cmd ?? []).length > 0)
                appA.push({ text: "New window", icon: "add", run: () => AppRescue.launch(rescued) })

            if (cell.isPin)
                dockA.push({ text: "Remove from dock", icon: "keep_off", run: () => Dock.unpin(cell.appKey) })
            else if (cell.canPin || cell.isApp) {
                const raw = cell.entry?.id ? String(cell.entry.id).replace(/\.desktop$/, "") : cell.rawAppId
                dockA.push({ text: "Keep in dock", icon: "keep", run: () => Dock.pin(cell.appKey, raw) })
            }
            if (rescued)
                dockA.push({ text: "Forget icon", icon: "delete", run: () => { if (cell.isPin) Dock.unpin(cell.appKey); AppRescue.forget(rescued.key) } })
        }

        const wins = (cell.wins || []).slice()
        if (wins.length > 1 && host.missionControl) {
            appA.push({
                text: "Show all windows",
                icon: "grid_view",
                run: () => host.missionControl.openApp(wins.map(w => Dock.normalizeAddress(String(w.address))), "", cell.appName)
            })
        }
        const shown = wins.filter(w => !Desktop.isMinimized(w.address))
        if (Desktop.active && shown.length > 0) {
            appA.push({
                text: shown.length > 1 ? "Minimize all" : "Minimize",
                icon: "minimize",
                run: () => shown.forEach(w => Desktop.minimize(Dock.normalizeAddress(String(w.address))))
            })
        }
        if (wins.length > 0) {
            dockA.push({
                text: wins.length > 1 ? "Close all windows" : "Close window",
                icon: "close",
                tone: "error",
                run: () => wins.forEach(w => Dock.closeToplevel(w))
            })
        }
        return { app: appA, dock: dockA }
    }

    function toggleFor(cell) { openFor(cell, "windows") }
    function menuFor(cell) { openFor(cell, "menu") }
    function stackFor(anchor) { openStack(anchor) }

    function openStack(anchor) {
        cancelPeek()
        const now = Date.now()
        if ((isOpen && mode === "stack") || (now - lastClosedAt < 250 && lastClosedKey === "__stack__|stack")) {
            close()
            return
        }
        mode = "stack"
        targetAnchor = anchor
        targetAppKey = "__stack__"
        targetRawAppId = ""
        targetAppName = "Downloads"
        targetAppIcon = ""
        targetEntry = null
        windows = []
        appActions = []
        dockActions = []
        recents = []
        selectedIndex = 0
        keyNav = false
        looking = false
        Downloads.markSeen()
        updateAnchor()
        isOpen = true
        popupWin.focusKeys()
    }

    function openFor(cell, m) {
        cancelPeek()
        const now = Date.now()
        const key = String(cell.appKey || "")
        const same = targetAppKey === key && mode === m
        if ((isOpen && same) || (now - lastClosedAt < 250 && lastClosedKey === key + "|" + m)) {
            close()
            return
        }
        mode = m
        targetAnchor = cell
        targetAppKey = key
        targetRawAppId = String(cell.rawAppId || "")
        targetAppName = String(cell.appName || "")
        targetAppIcon = String(cell.iconSource || "")
        targetEntry = cell.entry ?? null
        windows = sortedWindows(cell.wins)
        if (m === "menu") {
            const g = buildMenuGroups(cell)
            appActions = g.app
            dockActions = g.dock
            recents = RecentFiles.forEntry(cell.entry)
            RecentFiles.touch()
        } else {
            appActions = []
            dockActions = []
            recents = []
        }
        selectedIndex = 0
        keyNav = false
        looking = false
        updateAnchor()
        isOpen = true
        if (m !== "peek")
            popupWin.focusKeys()
    }

    function close() {
        cancelPeek()
        if (!isOpen) return
        lastClosedAt = Date.now()
        lastClosedKey = targetAppKey + "|" + mode
        looking = false
        isOpen = false
    }

    // ---- Hover peek state machine ----
    property var _peekCell: null

    Timer {
        id: peekDelay
        interval: host._peekCell && host._peekCell.wins && host._peekCell.wins.length > 1 ? 160 : 320
        onTriggered: {
            if (!host._peekCell || Dock.dragKey !== "")
                return
            if (host.isOpen && !host.isPeek)
                return
            const c = host._peekCell
            if (!c.running || c.wins.length < 1)
                return
            host._showPeek(c)
        }
    }

    Timer {
        id: peekGrace
        interval: 220
        onTriggered: {
            if (host.isOpen && host.isPeek && !peekCardHover.hovered && !host._peekCell)
                host.close()
        }
    }

    function _showPeek(cell) {
        mode = "peek"
        targetAnchor = cell
        targetAppKey = String(cell.appKey || "")
        targetRawAppId = String(cell.rawAppId || "")
        targetAppName = String(cell.appName || "")
        targetAppIcon = String(cell.iconSource || "")
        targetEntry = cell.entry ?? null
        windows = sortedWindows(cell.wins)
        appActions = []
        dockActions = []
        recents = []
        looking = false
        updateAnchor()
        isOpen = true
    }

    function peekSoon(cell) {
        if (Dock.dragKey !== "") return
        peekGrace.stop()
        _peekCell = cell
        if (isOpen && isPeek) {
            _showPeek(cell)
        } else if (!isOpen) {
            peekDelay.restart()
        }
    }

    function peekLeave(cell) {
        if (_peekCell === cell)
            _peekCell = null
        peekDelay.stop()
        if (isOpen && isPeek)
            peekGrace.restart()
    }

    function cancelPeek() {
        _peekCell = null
        peekDelay.stop()
        peekGrace.stop()
    }

    Connections {
        target: RecentFiles
        function onByProgramChanged() {
            if (host.isOpen && host.mode === "menu" && host.targetEntry)
                host.recents = RecentFiles.forEntry(host.targetEntry)
        }
    }
    Connections {
        target: Downloads
        function onFilesChanged() {
            if (host.isOpen && host.mode === "stack")
                Downloads.markSeen()
        }
    }

    // ---- Main Overlay Popup Window ----
    PanelWindow {
        id: popupWin

        WlrLayershell.namespace: "quickshell:dock_preview"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: host.isOpen && !host.isPeek ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        visible: host.isOpen || revealSv.value > 0.01

        // Modal modes catch outside clicks; peek mode only masks the card itself so windows below stay clickable
        mask: Region {
            item: host.isOpen && !host.isPeek ? outsideCatcher : cardWrap
        }

        function focusKeys() {
            keyCatcher.forceActiveFocus()
        }

        SpringValue {
            id: revealSv
            target: host.isOpen ? 1 : 0
            stiffness: 700
            ratio: 0.72
            epsilon: 0.005
        }
        readonly property real revealP: Math.max(0, Math.min(1, revealSv.value))

        // Outside click catcher (modal modes only)
        MouseArea {
            id: outsideCatcher
            anchors.fill: parent
            enabled: host.isOpen && !host.isPeek
            onClicked: {
                UiCues.play("dismiss")
                host.close()
            }
        }

        // Keyboard navigation for menu / windows / stack
        Item {
            id: keyCatcher
            anchors.fill: parent
            Keys.onPressed: event => {
                if (!host.isOpen || host.isPeek) return
                if (event.key === Qt.Key_Escape) {
                    if (host.looking) {
                        host.looking = false
                    } else {
                        UiCues.play("dismiss")
                        host.close()
                    }
                    event.accepted = true
                    return
                }
                if (host.mode === "windows") {
                    const n = host.windows.length
                    if (n === 0) return
                    if (event.key === Qt.Key_Left) {
                        host.keyNav = true
                        host.selectedIndex = (host.selectedIndex - 1 + n) % n
                        event.accepted = true
                    } else if (event.key === Qt.Key_Right) {
                        host.keyNav = true
                        host.selectedIndex = (host.selectedIndex + 1) % n
                        event.accepted = true
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        const w = host.windows[Math.max(0, Math.min(n - 1, host.selectedIndex))]
                        if (w) {
                            UiCues.play("tap")
                            host.close()
                            Dock.focusToplevel(w)
                        }
                        event.accepted = true
                    } else if (event.key === Qt.Key_Delete) {
                        const w = host.windows[Math.max(0, Math.min(n - 1, host.selectedIndex))]
                        if (w) {
                            UiCues.play("dismiss")
                            Dock.closeToplevel(w)
                            host.windows = host.windows.filter(x => x !== w)
                            if (host.windows.length === 0) host.close()
                        }
                        event.accepted = true
                    }
                } else if (host.mode === "stack") {
                    const n = Math.min(12, Downloads.files.length)
                    if (n === 0) return
                    const cols = 3
                    if (event.key === Qt.Key_Left) {
                        host.keyNav = true
                        host.selectedIndex = (host.selectedIndex - 1 + n) % n
                        event.accepted = true
                    } else if (event.key === Qt.Key_Right) {
                        host.keyNav = true
                        host.selectedIndex = (host.selectedIndex + 1) % n
                        event.accepted = true
                    } else if (event.key === Qt.Key_Up) {
                        host.keyNav = true
                        host.selectedIndex = Math.max(0, host.selectedIndex - cols)
                        event.accepted = true
                    } else if (event.key === Qt.Key_Down) {
                        host.keyNav = true
                        host.selectedIndex = Math.min(n - 1, host.selectedIndex + cols)
                        event.accepted = true
                    } else if (event.key === Qt.Key_Space) {
                        host.keyNav = true
                        host.looking = !host.looking
                        event.accepted = true
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        const f = Downloads.files[Math.max(0, Math.min(n - 1, host.selectedIndex))]
                        if (f) {
                            UiCues.play("tap")
                            host.close()
                            Downloads.open(f)
                        }
                        event.accepted = true
                    }
                }
            }
        }

        // Clamped card host positioned above the anchor island (100 Hz spring glide on preview switch)
        Item {
            id: cardWrap

            readonly property Item activeView: host.mode === "menu" ? menuView
                : host.mode === "stack" ? stackView
                : stripView
            readonly property real targetW: activeView ? activeView.implicitWidth : 0
            readonly property real targetH: activeView ? activeView.implicitHeight : 0
            readonly property real targetX: Math.max(16, Math.min(popupWin.width - targetW - 16, Math.round(host.anchorCenterX - targetW / 2)))
            readonly property bool snapGeom: !host.isOpen || popupWin.revealP < 0.05

            SpringValue {
                id: xSv
                target: cardWrap.targetX
                stiffness: 620
                ratio: 0.82
                epsilon: 0.5
                instant: cardWrap.snapGeom
            }
            SpringValue {
                id: wSv
                target: cardWrap.targetW
                stiffness: 620
                ratio: 0.82
                epsilon: 0.5
                instant: cardWrap.snapGeom
            }
            SpringValue {
                id: hSv
                target: cardWrap.targetH
                stiffness: 620
                ratio: 0.82
                epsilon: 0.5
                instant: cardWrap.snapGeom
            }

            width: Math.max(1, Math.round(wSv.value))
            height: Math.max(1, Math.round(hSv.value))
            x: Math.round(xSv.value)
            y: Math.round(popupWin.height - Dock.dockHeight - Dock.bottomMargin - 12 - height)
            opacity: popupWin.revealP
            scale: 0.94 + 0.06 * popupWin.revealP
            transformOrigin: Item.Bottom
            transform: Translate { y: (1 - popupWin.revealP) * 14 }

            // Swallows clicks inside the card so outsideCatcher doesn't dismiss on interior taps
            MouseArea {
                anchors.fill: parent
            }

            HoverHandler {
                id: peekCardHover
                onHoveredChanged: {
                    if (hovered)
                        peekGrace.stop()
                    else if (host.isOpen && host.isPeek && !host._peekCell)
                        peekGrace.restart()
                }
            }

            DockAppMenu {
                id: menuView
                visible: host.mode === "menu"
                appActions: host.appActions
                recentFiles: host.recents
                dockActions: host.dockActions
                onActionTriggered: a => {
                    UiCues.play(a.tone === "error" ? "dismiss" : "tap")
                    host.close()
                    if (a && a.run) a.run()
                }
                onRecentTriggered: r => {
                    const e = host.targetEntry
                    UiCues.play("tap")
                    host.close()
                    RecentFiles.open(e, r.path)
                }
            }

            DockWindowStrip {
                id: stripView
                anchors.fill: parent
                visible: host.mode === "windows" || host.mode === "peek"
                mode: host.mode === "peek" && host.windows.length <= 1 ? "peek" : "windows"
                appName: host.targetAppName
                appIcon: host.targetAppIcon
                windows: host.windows
                liveActive: host.isOpen && (host.mode === "windows" || host.mode === "peek")
                canShowAll: !!host.missionControl
                maxStripWidth: Math.max(320, popupWin.width - 64)
                selectedIndex: host.keyNav ? host.selectedIndex : -1
                onWindowSelected: w => {
                    UiCues.play("tap")
                    host.close()
                    Dock.focusToplevel(w)
                }
                onWindowClosed: w => {
                    UiCues.play("dismiss")
                    Dock.closeToplevel(w)
                    host.windows = host.windows.filter(x => x !== w)
                    if (host.windows.length === 0)
                        host.close()
                }
                onShowAllRequested: {
                    const wins = host.windows.slice()
                    const name = host.targetAppName
                    UiCues.play("bloom")
                    host.close()
                    if (host.missionControl)
                        host.missionControl.openApp(wins.map(w => Dock.normalizeAddress(String(w.address))), "", name)
                }
            }

            DockDownloadsGrid {
                id: stackView
                visible: host.mode === "stack"
                selectedIndex: host.selectedIndex
                keyNav: host.keyNav
                onFileActivated: f => {
                    UiCues.play("tap")
                    host.close()
                    Downloads.open(f)
                }
                onFolderRequested: {
                    UiCues.play("tap")
                    host.close()
                    if (Downloads.dir !== "")
                        Paths.showInFiles(Downloads.dir)
                }
            }
        }
    }

    // ---- Quick Look beside Downloads stack (Space on a tile) ----
    PanelWindow {
        id: quickLookWin
        readonly property var file: host.lookFile
        WlrLayershell.namespace: "quickshell:quicklook"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        visible: stackLook.active
        mask: Region { item: stackLook }

        QuickLook {
            id: stackLook
            readonly property real stackLeft: cardWrap.x
            readonly property bool roomLeft: stackLeft - 12 - width >= 16
            width: 560
            height: Math.min(520, quickLookWin.height - 160)
            x: roomLeft ? stackLeft - 12 - width : stackLeft + cardWrap.width + 12
            y: quickLookWin.height - Dock.dockHeight - Dock.bottomMargin - 12 - height
            from: roomLeft ? 1 : -1
            shown: quickLookWin.file !== null
            Binding on path { when: quickLookWin.file !== null; value: quickLookWin.file?.path ?? ""; restoreMode: Binding.RestoreNone }
            Binding on isDir { when: quickLookWin.file !== null; value: !!quickLookWin.file?.isDir; restoreMode: Binding.RestoreNone }
            revealKeys: ""
            closeKeys: "Space"
            onOpenRequested: {
                if (quickLookWin.file) {
                    host.close()
                    Downloads.open(quickLookWin.file)
                }
            }
            onRevealRequested: {
                const p = quickLookWin.file?.path ?? ""
                host.close()
                if (p) Paths.showInFiles(p)
                else if (Downloads.dir !== "") Paths.showInFiles(Downloads.dir)
            }
            onCloseRequested: host.looking = false
        }
    }
}
