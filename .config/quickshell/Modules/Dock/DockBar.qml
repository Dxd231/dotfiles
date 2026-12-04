pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Centered M3 Expressive split-island Dock (rebuilt from scratch):
//   [Detached 56×56 Launcher FAB]  [64 px App Pill: Pinned · Running · Special]  [64 px Downloads Pill]
// Pure 100 Hz tactile springs (no macOS magnification wave), gliding dual-spring primary focus indicator,
// frozen-model drag-to-reorder & drag-out-to-unpin, file drop support, and click-through multi-Region mask.
PanelWindow {
    id: dockWin

    property var launcher: null
    property var missionControl: null
    readonly property alias popupHost: dockPopup

    DockPopupHost {
        id: dockPopup
        missionControl: dockWin.missionControl
    }

    readonly property bool popupOpen: !!popupHost && popupHost.isOpen
    readonly property string popupMode: popupHost ? String(popupHost.mode || "") : ""
    readonly property string popupAppKey: popupHost ? String(popupHost.targetAppKey || "") : ""
    readonly property bool launcherOpen: !!launcher && launcher.isOpenLauncher

    WlrLayershell.layer: WlrLayer.Top
    WlrLayershell.namespace: "quickshell:dock"
    visible: !Tv.gameWs
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    exclusiveZone: 0
    color: "transparent"
    anchors { bottom: true; left: true; right: true }
    implicitHeight: Dock.dockHeight + Dock.bottomMargin + Dock.hoverHeadroom

    // Reveal logic: stays up when pinned (incl. Desktop mode), empty workspace, hovered, dragging, dropping, or popup/launcher open
    readonly property bool isHovered: revealHover.hovered || clusterHover.hovered
        || launcherFab.hovered || downloadsPill.hovered || appList.hoverIndex >= 0
    readonly property bool dropHover: dockDrop.containsDrag
    property string dropKey: ""

    readonly property bool shouldReveal: Dock.dockPinned
        || (Dock.hoverToReveal && isHovered)
        || popupOpen
        || Dock.dragKey !== ""
        || dropHover
        || launcherOpen
        || !Dock.hasActiveWindow

    onShouldRevealChanged: {
        if (!shouldReveal && popupHost)
            popupHost.close()
    }

    Connections {
        target: Dock
        function onClosePopupRequested() {
            if (dockWin.popupHost)
                dockWin.popupHost.close()
        }
    }

    // 100 Hz SpringValue reveal (0 = hidden below bottom edge, 1 = resting above bottomMargin)
    SpringValue {
        id: revealSv
        target: dockWin.shouldReveal ? 1 : 0
        stiffness: 520
        ratio: 0.80
        epsilon: 0.002
    }
    readonly property real revealP: Math.max(0, Math.min(1, revealSv.value))
    readonly property bool isRevealed: revealP > 0.04

    // Only the centered cluster (when revealed) or the 2 px bottom reveal strip (when hidden) accepts pointer input
    mask: Region {
        item: dockWin.isRevealed ? clusterMask : revealStrip
        Region { item: revealStrip }
    }

    // ---- Desktop Alt+1..9, Alt+0, Alt+N shortcuts ----
    Item {
        id: dockKeyHandler
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            if (!(event.modifiers & Qt.AltModifier))
                return
            const n = event.key >= Qt.Key_1 && event.key <= Qt.Key_9
                ? event.key - Qt.Key_1 + 1
                : event.key === Qt.Key_0 ? 10
                : event.key === Qt.Key_N ? 1 : -1
            if (n > 0) {
                Dock.openPin(n)
                event.accepted = true
            }
        }
    }
    Connections {
        target: Dock
        function onHasActiveWindowChanged() {
            if (!Dock.hasActiveWindow)
                dockKeyHandler.forceActiveFocus()
        }
    }
    Repeater {
        model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "N"]
        delegate: Item {
            required property string modelData
            Shortcut {
                sequence: "Alt+" + parent.modelData
                enabled: !Dock.hasActiveWindow || dockKeyHandler.activeFocus
                onActivated: Dock.openPin(parent.modelData === "0" ? 10 : parent.modelData === "N" ? 1 : Number(parent.modelData))
            }
        }
    }

    // ---- 2 px bottom reveal sensor ----
    Item {
        id: revealStrip
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Dock.hoverRegionHeight
        HoverHandler { id: revealHover }
    }

    // ---- File drop handling (from Material Finder or browsers) ----
    function dropTarget(area, x, y) {
        const p = area.mapToItem(appList, x, y)
        const c = appList.itemAt(p.x + appList.contentX, p.y + appList.contentY)
        return c && c.takesFiles ? c : null
    }
    function dropUrlsOk(c, urls) {
        return urls.length > 0 && urls.every(u => String(u).startsWith("file://") || c.takesUrls)
    }
    function dropTrack(area, drag) {
        const c = dockWin.dropTarget(area, drag.x, drag.y)
        const ok = !!c && dockWin.dropUrlsOk(c, Array.from(drag.urls))
        dockWin.dropKey = ok ? String(c.itemKey) : ""
        appList.hoverIndex = ok ? c.index : -1
    }
    function dropEnd() {
        dockWin.dropKey = ""
        appList.hoverIndex = -1
    }
    function dropOpen(area, drop) {
        const c = dockWin.dropTarget(area, drop.x, drop.y)
        const urls = Array.from(drop.urls).map(u => String(u))
        dockWin.dropEnd()
        if (!c || !dockWin.dropUrlsOk(c, urls))
            return
        drop.dropAction = Qt.CopyAction
        drop.accept()
        if (c.isPin && !c.running)
            Dock.markLaunching(c.appKey)
        UiCues.play("tap")
        Quickshell.execDetached(["gtk-launch", String(c.entry.id).replace(/\.desktop$/, "")].concat(urls))
    }

    DropArea {
        id: dockDrop
        anchors.fill: parent
        onEntered: drag => dockWin.dropTrack(dockDrop, drag)
        onPositionChanged: drag => dockWin.dropTrack(dockDrop, drag)
        onExited: dockWin.dropEnd()
        onDropped: drop => dockWin.dropOpen(dockDrop, drop)
    }

    // ---- Centered Split-Island Cluster ----
    readonly property real islandGap: 10
    readonly property real clusterRestY: dockWin.height - Dock.dockHeight - Dock.bottomMargin
    readonly property real clusterHiddenY: dockWin.height + 16
    readonly property real clusterY: clusterHiddenY + (clusterRestY - clusterHiddenY) * revealP

    // Pointer mask & hover bridge covering the 3 islands + their gaps (so moving between islands never auto-hides)
    Item {
        id: clusterMask
        x: dockCluster.x - 4
        y: dockCluster.y - 4
        width: dockCluster.width + 8
        height: Dock.dockHeight + Dock.bottomMargin + 8
        HoverHandler { id: clusterHover }
    }

    Item {
        id: dockCluster
        y: dockWin.clusterY
        height: Dock.dockHeight
        width: clusterRow.implicitWidth
        anchors.horizontalCenter: parent.horizontalCenter
        opacity: Math.min(1, dockWin.revealP * 1.4)

        Row {
            id: clusterRow
            height: Dock.dockHeight
            spacing: dockWin.islandGap

            // 1. Detached Launcher Toggle FAB (56×56, vertically centered)
            DockLauncherFab {
                id: launcherFab
                anchors.verticalCenter: parent.verticalCenter
                launcher: dockWin.launcher
            }

            // 2. Main App Pill (64 px capsule)
            DockIsland {
                id: appIsland
                islandHeight: Dock.dockHeight
                padX: 10
                contentWidth: appList.targetContentWidth

                // Focused app key with 250 ms grace timer so workspace switches never flicker the gliding dot
                property string focusKey: ""
                readonly property string liveFocusKey: {
                    Dock.itemsTick
                    Dock.wsTick
                    const cur = Hyprland.activeToplevel
                    if (!cur || !Dock.isWindowFocused(cur))
                        return ""
                    const items = Dock.items
                    if (Dock.isSpecial(cur) && !Dock.isMinimized(cur)) {
                        const wk = "win:" + cur.address
                        return items.some(it => it.key === wk) ? wk : ""
                    }
                    const ak = Dock.appKey(cur)
                    const pk = "pin:" + ak
                    if (items.some(it => it.key === pk)) return pk
                    const rk = "app:" + ak
                    if (items.some(it => it.key === rk)) return rk
                    return ""
                }
                onLiveFocusKeyChanged: {
                    if (liveFocusKey !== "") {
                        focusGone.stop()
                        focusKey = liveFocusKey
                    } else {
                        focusGone.restart()
                    }
                }
                Timer {
                    id: focusGone
                    interval: 250
                    onTriggered: appIsland.focusKey = ""
                }

                ListView {
                    id: appList
                    height: Dock.dockHeight
                    width: targetContentWidth
                    orientation: ListView.Horizontal
                    spacing: Dock.cellSpacing
                    interactive: false
                    boundsBehavior: Flickable.StopAtBounds
                    clip: false

                    property int hoverIndex: -1

                    readonly property real targetContentWidth: {
                        const arr = Dock.items
                        if (arr.length === 0) return 0
                        let w = 0
                        for (let i = 0; i < arr.length; i++) {
                            w += Dock.itemWidth(arr[i])
                            if (i > 0) w += Dock.cellSpacing
                        }
                        return w
                    }

                    // Dual-spring gliding primary focus indicator on shared bottom dot line
                    readonly property real dotLine: Dock.dockHeight - 9
                    readonly property real dotWidth: 16
                    property real dotLeftTarget: -1
                    property real dotRightTarget: -1
                    property bool dotVisible: false

                    function updateFocusDot() {
                        const fk = appIsland.focusKey
                        if (fk === "" || Dock.dragKey !== "") {
                            dotVisible = false
                            return
                        }
                        const xs = Dock.slotXs(Dock.items)
                        if (!(fk in xs)) {
                            dotVisible = false
                            return
                        }
                        const cx = xs[fk] + Dock.cellWidth / 2
                        const l = cx - dotWidth / 2
                        const r = cx + dotWidth / 2
                        const goingRight = dotVisible && l > dotLeftTarget
                        leftSpring.stiffness = goingRight ? 380 : 800
                        leftSpring.ratio = goingRight ? 0.75 : 0.60
                        rightSpring.stiffness = goingRight ? 800 : 380
                        rightSpring.ratio = goingRight ? 0.60 : 0.75
                        if (!dotVisible) {
                            leftSpring.instant = true
                            rightSpring.instant = true
                            dotLeftTarget = l
                            dotRightTarget = r
                            leftSpring.instant = false
                            rightSpring.instant = false
                        } else {
                            dotLeftTarget = l
                            dotRightTarget = r
                        }
                        dotVisible = true
                    }

                    Connections {
                        target: appIsland
                        function onFocusKeyChanged() { appList.updateFocusDot() }
                    }
                    Connections {
                        target: Dock
                        function onItemsChanged() { appList.updateFocusDot() }
                        function onDragKeyChanged() { appList.updateFocusDot() }
                    }

                    SpringValue {
                        id: leftSpring
                        target: appList.dotLeftTarget
                        stiffness: 800
                        ratio: 0.60
                        epsilon: 0.1
                    }
                    SpringValue {
                        id: rightSpring
                        target: appList.dotRightTarget
                        stiffness: 800
                        ratio: 0.60
                        epsilon: 0.1
                    }

                    model: ScriptModel {
                        values: Dock.items
                    }

                    displaced: Transition {
                        enabled: !Dock.committing
                        NumberAnimation { properties: "x"; duration: 220; easing.type: Easing.OutCubic }
                    }
                    move: Transition {
                        enabled: !Dock.committing
                        NumberAnimation { properties: "x"; duration: 220; easing.type: Easing.OutCubic }
                    }

                    delegate: DockAppTile {
                        hoverIndex: appList.hoverIndex
                        focusKey: appIsland.focusKey
                        dropKey: dockWin.dropKey
                        popupOpen: dockWin.popupOpen
                        popupAppKey: dockWin.popupAppKey

                        onTileHovered: (idx, entered) => {
                            if (entered)
                                appList.hoverIndex = idx
                            else if (appList.hoverIndex === idx)
                                appList.hoverIndex = -1
                        }
                        onTileActivated: cell => {
                            if (!cell.running) {
                                UiCues.play("tap")
                                if (dockWin.popupHost) dockWin.popupHost.close()
                                Dock.markLaunching(cell.appKey)
                                Dock.launchApp(cell.rawAppId, cell.appKey)
                            } else if (cell.wins.length === 1) {
                                UiCues.play("tap")
                                if (dockWin.popupHost) dockWin.popupHost.close()
                                Dock.focusToplevel(cell.wins[0])
                            } else {
                                if (dockWin.popupHost) {
                                    UiCues.play("bloom")
                                    dockWin.popupHost.toggleFor(cell)
                                } else {
                                    UiCues.play("tap")
                                    Dock.focusToplevel(Dock.targetFor(cell.wins))
                                }
                            }
                        }
                        onTileMenuRequested: cell => {
                            if (dockWin.popupHost) {
                                UiCues.play("bloom")
                                dockWin.popupHost.menuFor(cell)
                            }
                        }
                        onTileMiddleClicked: cell => {
                            if (cell.wins.length > 0) {
                                UiCues.play("dismiss")
                                if (dockWin.popupHost) dockWin.popupHost.close()
                                cell.wins.forEach(w => Dock.closeToplevel(w))
                            }
                        }
                        onTilePeekEnter: cell => {
                            if (dockWin.popupHost)
                                dockWin.popupHost.peekSoon(cell)
                        }
                        onTilePeekLeave: cell => {
                            if (dockWin.popupHost)
                                dockWin.popupHost.peekLeave(cell)
                        }
                        onDragStarted: (cell, sx, sy) => {
                            appList.hoverIndex = -1
                            Dock.dragBegin(cell)
                            dockWin.updateDragGhost(sx, sy)
                        }
                        onDragMoved: (sx, sy) => dockWin.updateDragGhost(sx, sy)
                        onDragFinished: aborted => {
                            Dock.dragEnd(aborted)
                            if (!aborted)
                                UiCues.play("tap")
                        }
                    }

                    // Gliding primary focus pill/dot
                    Rectangle {
                        id: focusDot
                        z: 5
                        visible: appList.dotVisible && opacity > 0.01
                        x: Math.min(leftSpring.value, rightSpring.value)
                        y: appList.dotLine
                        width: Math.max(5, Math.abs(rightSpring.value - leftSpring.value))
                        height: 5
                        radius: height / 2
                        color: Colors.primary
                        opacity: appList.dotVisible ? 1 : 0
                        Behavior on opacity { Fade {} }
                        Behavior on color { ColorFade {} }
                    }
                }
            }

            // 3. Trailing Downloads Pill (64×64, hidden if Downloads.dir is empty)
            DockDownloadsPill {
                id: downloadsPill
                stackOpen: dockWin.popupOpen && dockWin.popupMode === "stack"
                onToggleRequested: anchor => {
                    if (dockWin.popupHost)
                        dockWin.popupHost.stackFor(anchor)
                }
            }
        }
    }

    // ---- Drag ghost following pointer during reorder / drag-out-to-unpin ----
    property real ghostX: 0
    property real ghostY: 0
    function updateDragGhost(sceneX, sceneY) {
        ghostX = sceneX
        ghostY = Math.max(24, Math.min(dockWin.height - 24, sceneY))
        const lp = appList.contentItem.mapFromItem(null, sceneX, sceneY)
        const ip = appIsland.mapFromItem(null, sceneX, sceneY)
        Dock.dragUpdate(lp.x, ip.y)
    }

    Item {
        id: dragGhost
        visible: Dock.dragKey !== ""
        z: 20
        x: dockWin.ghostX - width / 2
        y: dockWin.ghostY - height / 2
        width: 52
        height: 52
        scale: ghostScaleSv.value

        SpringValue {
            id: ghostScaleSv
            target: Dock.dragOut ? 0.85 : 1.08
            stiffness: 800
            ratio: 0.60
            epsilon: 0.002
        }

        Elevation {
            anchors.fill: ghostPlate
            radius: ghostPlate.radius
            level: 4
            visible: dragGhost.visible
        }

        Rectangle {
            id: ghostPlate
            anchors.fill: parent
            radius: Motion.shapeLarge
            color: Dock.dragOut ? Colors.error_container : Colors.surface_container_highest
            opacity: 0.94
            Behavior on color { ColorFade {} }

            Image {
                anchors.centerIn: parent
                width: 38
                height: 38
                source: Dock.dragIcon
                sourceSize: Qt.size(76, 76)
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
                opacity: Dock.dragOut ? 0.55 : 1.0
                Behavior on opacity { Fade {} }
            }

            // Unpin badge when dragged upward off the dock
            Rectangle {
                visible: Dock.dragOut
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.rightMargin: -4
                anchors.topMargin: -4
                width: 22
                height: 22
                radius: height / 2
                color: Colors.error

                Icon {
                    anchors.centerIn: parent
                    name: "keep_off"
                    size: 14
                    color: Colors.on_error
                }
            }
        }
    }
}
