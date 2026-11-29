pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Popup of a dock app, four modes in one layer window (never shrunk while up, so it doesn't shake):
//   windows: left click on an app with several windows; a row per window with a live thumbnail
//   menu:    right click; the same rows plus the app's actions as one connected MenuItem group
//   peek:    resting on a single-window icon; one large live thumbnail, no focus grab
//   stack:   the Downloads stack; a grid of the newest files (Services/Downloads) and "Open in Finder"
// The header badge and each row's workspace badge rest as circles and spring into shape under the pointer;
// the focused window's goes sunny.
// The layer namespace stays "quickshell:dock_preview" because the Hyprland layer rules match it.
PanelWindow {
    id: win

    required property var dockRoot

    property bool isOpen: false
    property bool animatingClosed: false
    property Item targetAnchor: null
    property string targetAppKey: ""
    property string targetRawAppId: ""
    property string targetAppName: ""
    property string targetAppIcon: ""
    property var windows: []
    // "windows": left click on an app with several windows; "menu": right click, the windows plus the app's actions
    property string mode: "windows"
    property var actions: []
    // menu mode: the files the app opened last ([{ path, name, dir }], Services/RecentFiles)
    property var recents: []
    // stack mode: Quick Look (Space) on the tile under the pointer, or the one the arrows moved to; the card
    // lives in AppDock's quicklook window (`lookWindow`, kept inside the focus grab)
    property bool looking: false
    property int lookIndex: 0
    property var lookWindow: null
    // the arrows moved the look; the tile shows it even before Space
    property bool keyNav: false
    readonly property var lookFile: isOpen && mode === "stack" && looking ? Downloads.files[lookIndex] ?? null : null
    function stackKey(event) {
        const n = Downloads.files.length;
        const k = event.key;
        if (k === Qt.Key_Escape) {
            if (looking)
                looking = false;
            else
                close();
        } else if (n === 0) {
            return;
        } else if (k === Qt.Key_Space)
            looking = !looking;
        else if (k === Qt.Key_Return || k === Qt.Key_Enter)
            openDownload(Downloads.files[Math.min(lookIndex, n - 1)]);
        else if (k === Qt.Key_Left || k === Qt.Key_Right || k === Qt.Key_Up || k === Qt.Key_Down) {
            keyNav = true;
            lookIndex = Math.max(0, Math.min(n - 1, lookIndex + ({ [Qt.Key_Left]: -1, [Qt.Key_Right]: 1, [Qt.Key_Up]: -3, [Qt.Key_Down]: 3 })[k]));
        } else
            return;
        event.accepted = true;
    }

    property real lastClosedAt: 0
    property string lastClosedKey: ""

    // ---- entrance: the header and then each row pop in, one after another ----
    property int stage: 0
    onVisibleChanged: if (!visible) { stage = 0; _winW = _targetW; _winH = _targetH; }
    onIsOpenChanged: {
        if (isOpen) {
            stage = 0;
            stageTimer.restart();
        } else {
            looking = false;
            keyNav = false;
        }
    }
    Timer {
        id: stageTimer
        interval: 45
        repeat: true
        onTriggered: {
            win.stage += 1;
            if (win.stage >= win.stageCount)
                stop();
        }
    }

    readonly property int stageCount: mode === "stack" ? Downloads.files.length + 3 : windows.length + recents.length + actions.length + 2

    readonly property var wsKanji: ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十", "十一", "十二", "十三", "十四", "十五"]

    // minimized windows sort after the visible ones, by the workspace they came from
    function getWsId(w) {
        if (!w || !w.workspace) return 9999
        if (Desktop.isMinimized(w.address)) {
            const from = Desktop.minimizedFrom(w.address)
            return 20000 + (from > 0 ? from : 0)
        }
        const id = Number(w.workspace.id)
        if (isNaN(id)) return 9999
        return id > 0 ? id : 10000 + Math.abs(id)
    }

    function sortedWindows(wins) {
        if (!wins || wins.length <= 1) return wins ? wins.slice() : []
        const copy = wins.slice()
        copy.sort((a, b) => getWsId(a) - getWsId(b))
        return copy
    }

    function toggleFor(cell) {
        openFor(cell, "windows")
    }

    function menuFor(cell) {
        openFor(cell, "menu")
    }

    function stackFor(cell) {
        openFor(cell, "stack")
    }

    function openFor(cell, m) {
        const now = Date.now()
        const same = targetAppKey === cell.appKey && mode === m
        if ((isOpen && same) || (now - lastClosedAt < 300 && lastClosedKey === cell.appKey + "|" + m)) {
            close()
            return
        }
        // switching straight from one mode to the other replays the entrance
        if (isOpen && !same) {
            stage = 0
            stageTimer.restart()
        }
        mode = m
        targetAnchor = cell
        targetAppKey = cell.appKey
        targetRawAppId = cell.rawAppId
        targetAppName = cell.appName
        targetAppIcon = cell.iconSource
        windows = sortedWindows(cell.wins)
        actions = m === "menu" ? buildActions(cell) : []
        recents = m === "menu" ? RecentFiles.forEntry(cell.entry) : []
        if (m === "menu")
            RecentFiles.touch()
        if (m === "stack") {
            Downloads.markSeen()
            lookIndex = 0
        }
        reposition()
        isOpen = true
    }

    // the app's actions, as one connected group; anything that can't apply is left out, not greyed
    function buildActions(cell) {
        const out = []
        const d = win.dockRoot
        if (!cell.isWin) {
            const acts = Array.from(cell.entry?.actions ?? [])
            for (const a of acts)
                out.push({ text: a.name, icon: "add", run: () => a.execute() })
            if (acts.length === 0 && cell.running && cell.entry)
                out.push({ text: "New window", icon: "add", run: () => d.launchApp(cell.rawAppId, cell.appKey) })
            if (cell.isPin)
                out.push({ text: "Remove from dock", icon: "keep_off", run: () => d.unpin(cell.appKey) })
            else if (cell.canPin || cell.isApp) {
                const raw = cell.entry?.id ? String(cell.entry.id).replace(/\.desktop$/, "") : cell.rawAppId
                out.push({ text: "Keep in dock", icon: "keep", run: () => d.pin(cell.appKey, raw) })
            }
        }
        const wins = cell.wins.slice()
        // App Exposé: every window of the app, from every workspace, in Mission Control
        if (wins.length > 1 && d.missionControl)
            out.push({ text: "Show all windows", icon: "grid_view",
                       run: () => d.missionControl.openApp(wins.map(w => d.normalizeAddress(String(w.address))), "", cell.appName) })
        const shown = wins.filter(w => !Desktop.isMinimized(w.address))
        if (Desktop.active && shown.length > 0)
            out.push({ text: shown.length > 1 ? "Minimize all" : "Minimize", icon: "minimize",
                       run: () => shown.forEach(w => Desktop.minimize(d.normalizeAddress(String(w.address)))) })
        if (wins.length > 0)
            out.push({ text: wins.length > 1 ? "Close all windows" : "Close window", icon: "close", tone: "error",
                       run: () => wins.forEach(w => d.closeToplevel(w)) })
        return out
    }

    function openRecent(r) {
        const e = targetAnchor?.entry
        close()
        RecentFiles.open(e, r.path)
    }

    // a fresher read of the recent files lands while the menu is up: its rows come in after the windows
    Connections {
        target: RecentFiles
        function onByProgramChanged() {
            if (!win.isOpen || win.mode !== "menu" || !win.targetAnchor)
                return
            win.recents = RecentFiles.forEntry(win.targetAnchor.entry)
            if (!stageTimer.running)
                stageTimer.start()
        }
    }

    // a download landing while the stack is up is seen; its tile comes in at the front
    Connections {
        target: Downloads
        function onFilesChanged() {
            if (!win.isOpen || win.mode !== "stack")
                return
            Downloads.markSeen()
            if (!stageTimer.running)
                stageTimer.start()
        }
    }
    function openDownload(f) {
        close()
        Downloads.open(f)
    }

    function runAction(a) {
        close()
        a.run()
    }

    // ---- peek: rest on a single-window icon for a moment and its live picture comes up; once one is up,
    // moving to the next icon swaps straight over
    property var _peekCell: null
    // the peek takes the window's shape (from the first frame, else Hyprland's size, else 16:9) at about the
    // same area for every window, so a small one stays readable and an odd one doesn't become a sliver
    readonly property real peekArea: 340 * 192
    readonly property real peekAspect: {
        let a = 16 / 9
        if (peekView.hasContent && peekView.sourceSize.height > 0) {
            a = peekView.sourceSize.width / peekView.sourceSize.height
        } else if (windows.length > 0 && windows[0].lastIpcObject && windows[0].lastIpcObject.size) {
            const sz = windows[0].lastIpcObject.size
            if (sz[1] > 0) a = sz[0] / sz[1]
        }
        return Math.max(0.75, Math.min(2.4, a))
    }
    readonly property real peekW: Math.round(Math.sqrt(peekArea * peekAspect))
    readonly property real peekH: Math.round(Math.sqrt(peekArea / peekAspect))
    // a shape known only once the first frame lands can widen the window; keep it centred on the icon
    onImplicitWidthChanged: if (isOpen) reposition()
    function peekSoon(cell) {
        peekClose.stop()
        if (isOpen && mode !== "peek") return
        _peekCell = cell
        if (isOpen) openPeek()
        else peekOpen.restart()
    }
    function peekLeave(cell) {
        if (_peekCell === cell) peekOpen.stop()
        if (isOpen && mode === "peek") peekClose.restart()
    }
    function cancelPeek() {
        peekOpen.stop()
        if (isOpen && mode === "peek") close()
    }
    function openPeek() {
        const cell = _peekCell
        if (!cell || cell.wins.length !== 1) return
        if (isOpen && mode === "peek" && targetAppKey === cell.appKey && windows[0] === cell.wins[0]) return
        if (isOpen) {
            stage = 0
            stageTimer.restart()
        }
        mode = "peek"
        targetAnchor = cell
        targetAppKey = cell.appKey
        targetRawAppId = cell.rawAppId
        targetAppName = cell.appName
        targetAppIcon = cell.iconSource
        windows = cell.wins.slice()
        actions = []
        recents = []
        reposition()
        isOpen = true
    }
    Timer {
        id: peekOpen
        interval: 600
        onTriggered: win.openPeek()
    }
    Timer {
        id: peekClose
        interval: 150
        onTriggered: if (win.mode === "peek" && !peekHover.hovered) win.close()
    }

    function close() {
        if (isOpen) {
            lastClosedAt = Date.now()
            lastClosedKey = targetAppKey + "|" + mode
            isOpen = false
        }
    }

    function selectWindow(w) {
        close()
        dockRoot.focusToplevel(w)
    }

    function closeWindow(w) {
        if (!w) return
        dockRoot.closeToplevel(w)
        windows = sortedWindows(windows.filter(item => item !== w && item.address !== w.address))
        if (mode === "menu") {
            reposition()
        } else if (windows.length <= 1) {
            close()
        } else {
            reposition()
        }
    }

    function reposition() {
        if (!targetAnchor) return
        const p = targetAnchor.mapToItem(null, targetAnchor.width / 2, 0)
        const sw = win.screen ? win.screen.width : 1920
        margins.left = Math.max(8, Math.min(sw - implicitWidth - 8, Math.round(p.x - implicitWidth / 2)))
    }

    Connections {
        target: win.dockRoot
        function onItemsTickChanged() {
            if (!win.isOpen || win.targetAppKey === "" || win.mode === "stack")
                return
            const updated = win.dockRoot.windowsFor(win.targetAppKey)
            if (win.mode === "peek") {
                win.close()
            } else if (win.mode === "menu") {
                // the menu stays up while windows come and go; its actions follow them
                if (!win.targetAnchor) {
                    win.close()
                    return
                }
                win.windows = win.sortedWindows(win.targetAnchor.wins)
                win.actions = win.buildActions(win.targetAnchor)
                win.reposition()
            } else if (updated.length <= 1) {
                win.close()
            } else {
                win.windows = win.sortedWindows(updated)
                win.reposition()
            }
        }
    }

    WlrLayershell.namespace: "quickshell:dock_preview"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: isOpen && mode !== "peek" ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    visible: isOpen || menu.opacity > 0
    exclusionMode: ExclusionMode.Ignore // position from the screen edge, not above the pinned dock's reserved space
    color: "transparent"
    anchors { bottom: true; left: true }
    margins.bottom: dockRoot.dockHeight + dockRoot.bottomMargin
    // the window is sized to where the menu is going and never shrinks while it is up: resizing a layer
    // surface on every frame of the menu's spring would make the whole thing shake
    readonly property real _targetW: mode === "peek" ? peekW + 16 : mode === "stack" ? 3 * 120 + 2 * 6 + 16 : Math.max(324, Math.min(440, col.implicitWidth + 16))
    readonly property real _targetH: mode === "peek" ? peekH + 16 : col.implicitHeight + 16
    property real _winW: _targetW
    property real _winH: _targetH
    on_TargetWChanged: if (_targetW > _winW || !visible) _winW = _targetW
    on_TargetHChanged: if (_targetH > _winH || !visible) _winH = _targetH
    implicitWidth: _winW + 32
    implicitHeight: _winH + 24
    mask: Region { item: menu }

    HyprlandFocusGrab {
        windows: win.lookWindow ? [win, win.lookWindow] : [win]
        active: win.visible && win.isOpen && win.mode !== "peek"
        onCleared: win.close()
    }

    Item {
        anchors.fill: parent
        focus: win.isOpen
        Keys.onPressed: event => {
            if (win.mode === "stack")
                win.stackKey(event)
            else if (event.key === Qt.Key_Escape) {
                win.close()
                event.accepted = true
            }
        }
    }

    Elevation {
        anchors.fill: menu
        radius: menu.radius
        level: 3
        opacity: menu.opacity
        scale: menu.scale
        transformOrigin: Item.Bottom
        transform: Translate { y: (1 - menu.openP) * 24 }
    }

    // M3 Expressive floating menu: surface-container-high, 28px corners, 8px group padding; 100 Hz SpringValue
    // springs up out of the dock icon, then its rows follow
    Rectangle {
        id: menu
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 4
        SpringValue {
            id: wSpring
            stiffness: 380
            ratio: 0.8
            Component.onCompleted: jump(win._targetW)
        }
        SpringValue {
            id: hSpring
            stiffness: 380
            ratio: 0.8
            Component.onCompleted: jump(win._targetH)
        }
        Connections {
            target: win
            function on_TargetWChanged() {
                if (win.isOpen)
                    wSpring.target = win._targetW
                else
                    wSpring.jump(win._targetW)
            }
            function on_TargetHChanged() {
                if (win.isOpen)
                    hSpring.target = win._targetH
                else
                    hSpring.jump(win._targetH)
            }
        }
        width: Math.max(0, wSpring.value)
        height: Math.max(0, hSpring.value)
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_low
        transformOrigin: Item.Bottom
        SpringValue {
            id: openSpring
            target: win.isOpen ? 1 : 0
            stiffness: 380
            ratio: 0.8
        }
        readonly property real openP: openSpring.value
        opacity: win.isOpen ? 1 : 0
        scale: 0.6 + 0.4 * openP
        transform: Translate { y: (1 - menu.openP) * 24 }
        Behavior on opacity { Fade { speed: "default" } }

        // keeps a peek up while the pointer is on it
        HoverHandler {
            id: peekHover
            onHoveredChanged: if (!hovered && win.mode === "peek") peekClose.restart()
        }

        Column {
            id: col
            x: 8
            y: 8
            width: parent.width - 16
            spacing: 2

            // peek: edge-to-edge live window preview with flat bottom scrim title bar & 100 Hz hover zoom
            Clickable {
                id: peek
                visible: win.mode === "peek"
                width: parent.width
                // follows the menu's spring rather than the target, so picture and card reshape together
                height: Math.max(0, menu.height - 16)
                SpringValue {
                    id: peekRadiusSpring
                    target: peek.hovered ? Motion.shapeExtraLarge : Motion.shapeLarge
                    stiffness: 800
                    ratio: 0.6
                }
                SpringValue {
                    id: peekZoomSpring
                    target: peek.hovered ? 1.04 : 1.0
                    stiffness: 800
                    ratio: 0.6
                }
                SpringValue {
                    id: peekAppearSpring
                    target: win.stage >= 1 ? 1 : 0
                    stiffness: 800
                    ratio: 0.6
                }
                restRadius: peekRadiusSpring.value
                pressedRadius: Motion.shapeMedium
                color: "transparent"
                contentColor: Colors.on_surface
                readonly property real appear: peekAppearSpring.value
                opacity: Math.max(0, Math.min(1, appear * 1.6))
                transform: Translate { y: (1 - peek.appear) * 14 }
                onClicked: win.selectWindow(win.windows[0])

                readonly property string peekWsLabel: {
                    const w = win.windows.length > 0 ? win.windows[0] : null
                    if (!w || !w.workspace) return ""
                    if (Desktop.isMinimized(w.address)) {
                        const from = Desktop.minimizedFrom(w.address)
                        return from > 0 ? (win.wsKanji[from - 1] || String(from)) : ""
                    }
                    const n = String(w.workspace.name || w.workspace.id || "")
                    if (n.startsWith("special:")) return "S"
                    return win.wsKanji[Number(n) - 1] || n
                }

                ClippingRectangle {
                    id: peekShot
                    anchors.fill: parent
                    radius: peek.radius
                    color: Colors.surface_container_highest
                    ScreencopyView {
                        id: peekView
                        anchors.fill: parent
                        scale: peekZoomSpring.value
                        captureSource: win.isOpen && win.mode === "peek" && win.windows.length > 0 ? win.windows[0].wayland : null
                        live: win.isOpen && win.mode === "peek"
                        paintCursor: false
                        constraintSize: Qt.size(720, 520)
                    }
                    Image {
                        anchors.centerIn: parent
                        width: 52
                        height: 52
                        sourceSize: Qt.size(104, 104)
                        fillMode: Image.PreserveAspectFit
                        source: win.targetAppIcon
                        opacity: peekView.hasContent ? 0 : 1
                        visible: opacity > 0
                        Behavior on opacity { Fade {} }
                    }
                    // flat bottom scrim title bar (zero gradient)
                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        height: 44
                        color: Qt.alpha(Colors.surface_container_lowest, 0.86)
                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 10
                            anchors.rightMargin: 10
                            spacing: 8
                            ShapeBadge {
                                Layout.preferredWidth: 26
                                Layout.preferredHeight: 26
                                shapeRest: "cookie9"
                                color: Colors.primary_container
                                Image {
                                    anchors.centerIn: parent
                                    width: 16
                                    height: 16
                                    sourceSize: Qt.size(32, 32)
                                    fillMode: Image.PreserveAspectFit
                                    source: win.targetAppIcon
                                }
                            }
                            StyledText {
                                Layout.fillWidth: true
                                role: "titleSmall"
                                emphasized: true
                                color: Colors.on_surface
                                elide: Text.ElideRight
                                text: win.windows.length > 0 ? (win.windows[0].title || win.targetAppName) : win.targetAppName
                            }
                            ShapeBadge {
                                Layout.preferredWidth: 24
                                Layout.preferredHeight: 24
                                visible: peek.peekWsLabel !== ""
                                shapeRest: "sunny"
                                color: Colors.primary
                                StyledText {
                                    anchors.centerIn: parent
                                    anchors.verticalCenterOffset: -1
                                    text: peek.peekWsLabel
                                    jp: true
                                    role: peek.peekWsLabel.length > 1 ? "labelSmall" : "labelMedium"
                                    emphasized: true
                                    color: Colors.on_primary
                                }
                            }
                        }
                    }
                }
            }

            // header: vivid primary_container cookie9 medallion, bold title, and solid secondary_container count pill
            RowLayout {
                id: headerRow
                visible: win.mode !== "peek"
                width: parent.width
                height: 60
                spacing: 12
                SpringValue {
                    id: headerAppearSpring
                    target: win.stage >= 1 ? 1 : 0
                    stiffness: 800
                    ratio: 0.6
                }
                readonly property real appear: headerAppearSpring.value
                opacity: Math.max(0, Math.min(1, appear * 1.6))
                transform: Translate { y: (1 - headerRow.appear) * 14 }

                ShapeBadge {
                    Layout.leftMargin: 6
                    Layout.preferredWidth: 46
                    Layout.preferredHeight: 46
                    scale: 0.5 + 0.5 * headerRow.appear
                    shapeRest: "cookie9"
                    color: Colors.primary_container
                    Image {
                        anchors.centerIn: parent
                        visible: win.mode !== "stack"
                        width: 26
                        height: 26
                        sourceSize: Qt.size(52, 52)
                        fillMode: Image.PreserveAspectFit
                        source: win.targetAppIcon
                    }
                    Icon {
                        anchors.centerIn: parent
                        visible: win.mode === "stack"
                        name: "download"
                        size: 24
                        color: Colors.on_primary_container
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    role: "titleMedium"
                    emphasized: true
                    elide: Text.ElideRight
                    text: win.targetAppName
                }
                Rectangle {
                    id: countPill
                    readonly property int countVal: win.mode === "stack" ? Downloads.files.length : win.windows.length
                    readonly property string countUnit: win.mode === "stack" ? (countVal === 1 ? "file" : "files") : (countVal === 1 ? "window" : "windows")
                    Layout.rightMargin: 6
                    opacity: countVal > 0 ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { Fade {} }
                    implicitHeight: 30
                    implicitWidth: countRow.implicitWidth + 24
                    radius: height / 2
                    color: Colors.secondary_container
                    Row {
                        id: countRow
                        anchors.centerIn: parent
                        spacing: 5
                        RollingDigits {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelLarge"
                            color: Colors.on_secondary_container
                            text: String(countPill.countVal)
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            color: Colors.on_secondary_container
                            text: countPill.countUnit
                        }
                    }
                }
            }

            Repeater {
                model: win.windows
                delegate: Clickable {
                    id: item
                    visible: win.mode !== "peek"
                    required property var modelData
                    required property int index
                    readonly property bool active: !!modelData && !!modelData.activated
                    readonly property bool lastItem: index === win.windows.length - 1
                    readonly property bool minimized: !!modelData && Desktop.isMinimized(modelData.address)
                    readonly property string wsLabel: {
                        if (!modelData || !modelData.workspace)
                            return "";
                        // a minimized window shows where it came from (and goes back to), not its parking spot
                        if (minimized) {
                            const from = Desktop.minimizedFrom(modelData.address);
                            return from > 0 ? (win.wsKanji[from - 1] || String(from)) : "";
                        }
                        const n = String(modelData.workspace.name || modelData.workspace.id || "");
                        if (n.startsWith("special:")) return "S";
                        return win.wsKanji[Number(n) - 1] || n;
                    }

                    width: col.width
                    height: 74
                    SpringValue {
                        id: itemAppearSpring
                        target: win.stage >= item.index + 2 ? 1 : 0
                        stiffness: 800
                        ratio: 0.6
                    }
                    SpringValue {
                        id: itemSquishSpring
                        target: item.pressed ? 0.97 : 1
                        stiffness: 800
                        ratio: 0.6
                    }
                    SpringValue {
                        id: itemBlSpring
                        target: item.lastItem && !item.active ? Motion.shapeLarge : item.radius
                        stiffness: 800
                        ratio: 0.6
                    }
                    readonly property real appear: itemAppearSpring.value
                    opacity: Math.max(0, Math.min(1, appear * 1.6))
                    scale: (0.92 + 0.08 * appear) * itemSquishSpring.value
                    transform: Translate { y: (1 - item.appear) * 14 }
                    // segmented-menu item shape; focused window pops in vivid primary_container
                    restRadius: active ? Motion.shapeLarge : Motion.shapeExtraSmall
                    pressedRadius: Motion.shapeSmall
                    bottomLeftRadius: Math.max(0, itemBlSpring.value)
                    bottomRightRadius: bottomLeftRadius
                    color: active ? Colors.primary_container : Colors.surface_container
                    contentColor: active ? Colors.on_primary_container : Colors.on_surface
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    onClicked: mouse => mouse.button === Qt.MiddleButton ? win.closeWindow(modelData) : win.selectWindow(modelData)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 6
                        spacing: 12

                        // live thumbnail of the window (only captured while the popup is up); the app icon stands in
                        // until a frame arrives or when there is none (a minimized window may not render).
                        Item {
                            id: slot
                            Layout.preferredWidth: 104
                            Layout.preferredHeight: 58
                            readonly property real srcAspect: {
                                if (thumb.hasContent && thumb.sourceSize.height > 0)
                                    return thumb.sourceSize.width / thumb.sourceSize.height
                                const o = item.modelData ? item.modelData.lastIpcObject : null
                                if (o && o.size && o.size[1] > 0)
                                    return o.size[0] / o.size[1]
                                return 16 / 9
                            }
                            readonly property real boxAspect: Math.max(1, Math.min(width / height, srcAspect))
                            readonly property real targetBoxW: Math.round(height * boxAspect)
                            SpringValue {
                                id: thumbWSpring
                                stiffness: 800
                                ratio: 0.6
                                Component.onCompleted: jump(slot.targetBoxW)
                            }
                            onTargetBoxWChanged: {
                                if (win.isOpen)
                                    thumbWSpring.target = targetBoxW
                                else
                                    thumbWSpring.jump(targetBoxW)
                            }
                            SpringValue {
                                id: thumbRSpring
                                target: item.hovered ? Motion.shapeLarge : Motion.shapeMedium
                                stiffness: 800
                                ratio: 0.6
                            }
                            SpringValue {
                                id: thumbZoomSpring
                                target: item.hovered ? 1.05 : 1.0
                                stiffness: 800
                                ratio: 0.6
                            }
                            ClippingRectangle {
                                id: thumbBox
                                anchors.centerIn: parent
                                height: parent.height
                                width: Math.max(1, thumbWSpring.value)
                                radius: thumbRSpring.value
                                color: Colors.surface_container_highest
                                opacity: item.minimized ? 0.5 : 1
                                Behavior on opacity { Fade {} }
                                // sized to the window's own shape and cropped by the box: centred when wider, top when taller
                                ScreencopyView {
                                    id: thumb
                                    readonly property bool taller: slot.srcAspect < slot.boxAspect
                                    width: taller ? parent.width : Math.round(parent.height * slot.srcAspect)
                                    height: taller ? Math.round(parent.width / slot.srcAspect) : parent.height
                                    x: Math.round((parent.width - width) / 2)
                                    scale: thumbZoomSpring.value
                                    captureSource: win.isOpen && item.modelData ? item.modelData.wayland : null
                                    live: win.isOpen
                                    paintCursor: false
                                    constraintSize: Qt.size(208, 360)
                                }
                                Image {
                                    anchors.centerIn: parent
                                    width: 28
                                    height: 28
                                    sourceSize: Qt.size(56, 56)
                                    fillMode: Image.PreserveAspectFit
                                    source: win.targetAppIcon
                                    opacity: thumb.hasContent ? 0 : 1
                                    visible: opacity > 0
                                    Behavior on opacity { Fade {} }
                                }
                            }
                            // workspace kanji medallion: solid primary sunny on focused window, cookie9 on others
                            ShapeBadge {
                                width: 24
                                height: 24
                                x: thumbBox.x + thumbBox.width - width + 6
                                y: parent.height - height + 6
                                opacity: item.wsLabel !== "" ? (item.minimized ? 0.5 : 1) : 0
                                visible: opacity > 0
                                Behavior on opacity { Fade {} }
                                shapeRest: "cookie9"
                                shapeActive: "sunny"
                                active: item.active
                                hovered: item.hovered
                                color: item.active ? Colors.primary : Colors.surface_container_highest
                                StyledText {
                                    anchors.centerIn: parent
                                    anchors.verticalCenterOffset: -1
                                    text: item.wsLabel
                                    jp: true
                                    role: item.wsLabel.length > 1 ? "labelSmall" : "labelMedium"
                                    emphasized: true
                                    color: item.active ? Colors.on_primary : Colors.on_surface
                                }
                            }
                        }
                        Badge {
                            opacity: !!item.modelData && item.modelData.urgent ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { Fade {} }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            role: "bodyLarge"
                            emphasized: item.active
                            color: item.contentColor
                            opacity: item.minimized ? 0.6 : 1
                            Behavior on opacity { Fade {} }
                            elide: Text.ElideRight
                            text: item.modelData ? (item.modelData.title || item.modelData.lastIpcObject?.title || win.targetAppName) : ""
                        }
                        IconButton {
                            size: "xs"
                            icon: "close"
                            contentColor: item.contentColor
                            opacity: item.hovered || hovered ? 1 : 0
                            Behavior on opacity { Fade {} }
                            onClicked: win.closeWindow(item.modelData)
                            Tooltip { text: "Close window" }
                        }
                    }
                }
            }

            // stack mode: full-bleed 3-column thumbnail tiles with 1.06x hover zoom & vivid tertiary_container active tiles
            Grid {
                id: stackGrid
                visible: win.mode === "stack"
                width: parent.width
                columns: 3
                spacing: 6
                readonly property real tileW: Math.floor((width - 2 * spacing) / 3)
                // downloads still arriving lead the grid: vivid tertiary_container tile with cookie9 badge & WavyProgress
                Repeater {
                    model: win.mode === "stack" ? Downloads.active : []
                    delegate: Clickable {
                        id: busyTile
                        required property var modelData
                        implicitWidth: 120
                        width: stackGrid.tileW
                        height: 118
                        SpringValue {
                            id: busyRadiusSpring
                            target: busyTile.hovered ? Motion.shapeExtraLarge : Motion.shapeLarge
                            stiffness: 800
                            ratio: 0.6
                        }
                        SpringValue {
                            id: busyAppearSpring
                            target: win.stage >= 2 ? 1 : 0
                            stiffness: 800
                            ratio: 0.6
                        }
                        SpringValue {
                            id: busySquishSpring
                            target: busyTile.pressed ? 0.95 : 1
                            stiffness: 800
                            ratio: 0.6
                        }
                        restRadius: busyRadiusSpring.value
                        pressedRadius: Motion.shapeMedium
                        color: Colors.tertiary_container
                        contentColor: Colors.on_tertiary_container
                        readonly property real appear: busyAppearSpring.value
                        opacity: Math.max(0, Math.min(1, appear * 1.6))
                        scale: (0.85 + 0.15 * appear) * busySquishSpring.value
                        transform: Translate { y: (1 - busyTile.appear) * 14 }
                        onClicked: {
                            win.close()
                            Downloads.openFolder()
                        }

                        ShapeBadge {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 12
                            width: 34
                            height: 34
                            shapeRest: "cookie9"
                            color: Colors.tertiary
                            Icon {
                                anchors.centerIn: parent
                                name: "download"
                                size: 18
                                color: Colors.on_tertiary
                            }
                        }
                        StyledText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 52
                            width: parent.width - 14
                            horizontalAlignment: Text.AlignHCenter
                            role: "labelSmall"
                            emphasized: true
                            elide: Text.ElideRight
                            color: Colors.on_tertiary_container
                            text: Downloads.bytesText(busyTile.modelData.bytes) + (busyTile.modelData.speed > 0 ? " · " + Downloads.bytesText(busyTile.modelData.speed) + "/s" : "")
                        }
                        WavyProgress {
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 72
                            width: parent.width - 20
                            thickness: 4
                            amplitude: 2
                            wavelength: 16
                            indeterminate: true
                            showStop: false
                            activeColor: Colors.tertiary
                            trackColor: Qt.alpha(Colors.on_tertiary_container, 0.22)
                        }
                        StyledText {
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 8
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            horizontalAlignment: Text.AlignHCenter
                            role: "labelMedium"
                            emphasized: true
                            color: Colors.on_tertiary_container
                            elide: Text.ElideMiddle
                            text: busyTile.modelData.name
                        }
                    }
                }
                Repeater {
                    model: win.mode === "stack" ? Downloads.files : []
                    delegate: Clickable {
                        id: tile
                        required property var modelData
                        required property int index
                        implicitWidth: 120
                        width: stackGrid.tileW
                        height: 118
                        // the tile Quick Look shows (or Space would show): primary_container, rounder
                        readonly property bool looked: win.lookIndex === index && (win.looking || win.keyNav)
                        readonly property bool hasPic: tilePic.status === Image.Ready
                        SpringValue {
                            id: tileRadiusSpring
                            target: (tile.hovered || tile.looked) ? Motion.shapeExtraLarge : Motion.shapeLarge
                            stiffness: 800
                            ratio: 0.6
                        }
                        SpringValue {
                            id: tileZoomSpring
                            target: (tile.hovered || tile.looked) ? 1.06 : 1.0
                            stiffness: 800
                            ratio: 0.6
                        }
                        SpringValue {
                            id: tileAppearSpring
                            target: win.stage >= tile.index + 2 ? 1 : 0
                            stiffness: 800
                            ratio: 0.6
                        }
                        SpringValue {
                            id: tileSquishSpring
                            target: tile.pressed ? 0.95 : 1
                            stiffness: 800
                            ratio: 0.6
                        }
                        restRadius: tileRadiusSpring.value
                        pressedRadius: Motion.shapeMedium
                        color: looked ? Colors.primary_container : Colors.surface_container
                        contentColor: looked ? Colors.on_primary_container : Colors.on_surface
                        onHoveredChanged: if (hovered) win.lookIndex = index
                        readonly property real appear: tileAppearSpring.value
                        opacity: Math.max(0, Math.min(1, appear * 1.6))
                        scale: (0.85 + 0.15 * appear) * tileSquishSpring.value
                        transform: Translate { y: (1 - tile.appear) * 14 }
                        onClicked: win.openDownload(modelData)

                        ClippingRectangle {
                            id: tileBox
                            anchors.fill: parent
                            radius: tile.radius
                            color: "transparent"
                            ShapeBadge {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 20
                                width: 44
                                height: 44
                                shapeRest: "cookie9"
                                shapeActive: "sunny"
                                active: tile.looked
                                hovered: tile.hovered
                                color: tile.looked ? Colors.primary : Colors.primary_container
                                opacity: tile.hasPic ? 0 : 1
                                visible: opacity > 0
                                Icon {
                                    anchors.centerIn: parent
                                    name: tile.modelData.isDir ? "folder" : tile.modelData.kind === "archive" ? "archive" : Launcher.fileGlyph(tile.modelData.name)
                                    size: 22
                                    color: tile.looked ? Colors.on_primary : Colors.on_primary_container
                                }
                            }
                            Image {
                                id: tilePic
                                anchors.fill: parent
                                scale: tileZoomSpring.value
                                source: tile.modelData.kind === "image" ? tile.modelData.url : ""
                                sourceSize: Qt.size(240, 236)
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                opacity: status === Image.Ready ? 1 : 0
                                Behavior on opacity { Fade {} }
                            }
                            // flat bottom scrim caption (solid, zero gradient)
                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 28
                                color: tile.hasPic
                                    ? Qt.alpha(Colors.surface_container_lowest, 0.84)
                                    : (tile.looked ? Colors.primary : Colors.surface_container_highest)
                                StyledText {
                                    anchors.fill: parent
                                    anchors.leftMargin: 8
                                    anchors.rightMargin: 8
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    role: "labelMedium"
                                    emphasized: tile.looked || tile.hasPic
                                    color: tile.hasPic
                                        ? Colors.on_surface
                                        : (tile.looked ? Colors.on_primary : Colors.on_surface)
                                    elide: Text.ElideMiddle
                                    text: tile.modelData.name
                                }
                            }
                        }
                    }
                }
            }
            StyledText {
                visible: win.mode === "stack" && Downloads.files.length === 0 && !Downloads.receiving
                width: parent.width
                height: 48
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                role: "bodyMedium"
                color: Colors.on_surface_variant
                text: "Nothing downloaded yet"
            }
            Item {
                width: parent.width
                height: win.mode === "stack" ? 6 : 0
            }
            MenuGroup {
                visible: win.mode === "stack"
                width: col.width
                position: "only"
                containerColor: Colors.surface_container_high
                MenuItem {
                    id: openFolderRow
                    width: col.width
                    grouped: true
                    text: "Open in Finder"
                    icon: "folder_open"
                    position: "only"
                    SpringValue {
                        id: openFolderAppearSpring
                        target: win.stage >= Downloads.files.length + 2 ? 1 : 0
                        stiffness: 800
                        ratio: 0.6
                    }
                    readonly property real appear: openFolderAppearSpring.value
                    opacity: Math.max(0, Math.min(1, appear * 1.6))
                    scale: 0.92 + 0.08 * appear
                    transform: Translate { y: (1 - openFolderRow.appear) * 14 }
                    onClicked: {
                        win.close()
                        Downloads.openFolder()
                    }
                }
            }

            // menu mode: the files the app opened last, a labelled MenuGroup under the windows
            Item {
                width: parent.width
                height: win.recents.length > 0 ? 34 : 0
                visible: height > 0
                StyledText {
                    x: 12
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 8
                    role: "labelMedium"
                    emphasized: true
                    color: Colors.on_surface_variant
                    text: "Recent"
                    SpringValue {
                        id: recentLblAppearSpring
                        target: win.stage >= win.windows.length + 2 ? 1 : 0
                        stiffness: 800
                        ratio: 0.6
                    }
                    opacity: Math.max(0, Math.min(1, recentLblAppearSpring.value * 1.6))
                }
            }
            MenuGroup {
                visible: win.recents.length > 0
                width: col.width
                position: "only"
                containerColor: Colors.surface_container_high
                Repeater {
                    model: win.recents
                    delegate: MenuItem {
                        id: rec
                        required property var modelData
                        required property int index
                        width: col.width
                        grouped: true
                        text: modelData.name
                        icon: modelData.dir ? "folder" : Launcher.fileGlyph(modelData.name)
                        position: win.recents.length === 1 ? "only" : index === 0 ? "first" : index === win.recents.length - 1 ? "last" : "middle"
                        SpringValue {
                            id: recAppearSpring
                            target: win.stage >= win.windows.length + 2 + rec.index ? 1 : 0
                            stiffness: 800
                            ratio: 0.6
                        }
                        readonly property real appear: recAppearSpring.value
                        opacity: Math.max(0, Math.min(1, appear * 1.6))
                        scale: 0.92 + 0.08 * appear
                        transform: Translate { y: (1 - rec.appear) * 14 }
                        onClicked: win.openRecent(modelData)
                    }
                }
            }

            // menu mode: the app's actions split into normal + destructive MenuGroups
            Item {
                width: parent.width
                height: win.actions.length > 0 && (win.windows.length > 0 || win.recents.length > 0) ? 6 : 0
            }
            Column {
                id: actGroups
                readonly property var normalActs: win.actions.filter(a => a.tone !== "error")
                readonly property var dangerActs: win.actions.filter(a => a.tone === "error")
                readonly property bool hasBoth: normalActs.length > 0 && dangerActs.length > 0
                visible: win.actions.length > 0
                width: col.width
                spacing: 2

                MenuGroup {
                    visible: actGroups.normalActs.length > 0
                    width: col.width
                    position: actGroups.hasBoth ? "first" : "only"
                    containerColor: Colors.surface_container_high
                    Repeater {
                        model: actGroups.normalActs
                        delegate: MenuItem {
                            id: act
                            required property var modelData
                            required property int index
                            width: col.width
                            grouped: true
                            text: modelData.text
                            icon: modelData.icon
                            tone: modelData.tone ?? "normal"
                            position: actGroups.normalActs.length === 1 ? "only" : index === 0 ? "first" : index === actGroups.normalActs.length - 1 ? "last" : "middle"
                            SpringValue {
                                id: actAppearSpring
                                target: win.stage >= win.windows.length + win.recents.length + 2 + act.index ? 1 : 0
                                stiffness: 800
                                ratio: 0.6
                            }
                            readonly property real appear: actAppearSpring.value
                            opacity: Math.max(0, Math.min(1, appear * 1.6))
                            scale: 0.92 + 0.08 * appear
                            transform: Translate { y: (1 - act.appear) * 14 }
                            onClicked: win.runAction(modelData)
                        }
                    }
                }

                MenuGroup {
                    visible: actGroups.dangerActs.length > 0
                    width: col.width
                    position: actGroups.hasBoth ? "last" : "only"
                    containerColor: Colors.surface_container_high
                    Repeater {
                        model: actGroups.dangerActs
                        delegate: MenuItem {
                            id: dAct
                            required property var modelData
                            required property int index
                            width: col.width
                            grouped: true
                            text: modelData.text
                            icon: modelData.icon
                            tone: "error"
                            position: actGroups.dangerActs.length === 1 ? "only" : index === 0 ? "first" : index === actGroups.dangerActs.length - 1 ? "last" : "middle"
                            SpringValue {
                                id: dActAppearSpring
                                target: win.stage >= win.windows.length + win.recents.length + actGroups.normalActs.length + 2 + dAct.index ? 1 : 0
                                stiffness: 800
                                ratio: 0.6
                            }
                            readonly property real appear: dActAppearSpring.value
                            opacity: Math.max(0, Math.min(1, appear * 1.6))
                            scale: 0.92 + 0.08 * appear
                            transform: Translate { y: (1 - dAct.appear) * 14 }
                            onClicked: win.runAction(modelData)
                        }
                    }
                }
            }
        }
    }
}
