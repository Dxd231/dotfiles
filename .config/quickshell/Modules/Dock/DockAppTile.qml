pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs
import qs.Components
import qs.Services

// One app tile inside the central App Pill (52×64 slot; 48×48 rounded-square Clickable plate + 40×40 icon).
// Pure M3 Expressive tactile springs: hover lift (-3 px), subtle ButtonGroup-like neighbor nudge (±2.5 px),
// corner squeeze on press (shapeLarge → shapeMedium), zero macOS magnification wave.
// Drag-to-reorder / drag-out-to-unpin is tracked on Clickable's internal MouseArea (never an overlapping DragHandler).
Item {
    id: tile

    required property var modelData
    required property int index
    required property int hoverIndex
    required property string focusKey
    required property string dropKey
    required property bool popupOpen
    required property string popupAppKey

    signal tileHovered(int idx, bool entered)
    signal tileActivated(Item cell)
    signal tileMenuRequested(Item cell)
    signal tileMiddleClicked(Item cell)
    signal tilePeekEnter(Item cell)
    signal tilePeekLeave(Item cell)
    signal dragStarted(Item cell, real sceneX, real sceneY)
    signal dragMoved(real sceneX, real sceneY)
    signal dragFinished(bool aborted)

    readonly property bool isSep: modelData.kind === "sep"
    readonly property bool isPin: modelData.kind === "pin"
    readonly property bool isApp: modelData.kind === "app"
    readonly property bool isWin: modelData.kind === "win"

    readonly property string itemKey: String(modelData.key || "")
    readonly property var toplevel: isWin ? modelData.toplevel : (isApp ? modelData.toplevel : null)
    readonly property string appKey: isPin || isApp ? String(modelData.id || "") : (toplevel ? Dock.appKey(toplevel) : "")
    readonly property string rawAppId: isPin || isApp ? String(modelData.raw || modelData.id || "")
        : (toplevel ? String(toplevel.wayland?.appId || toplevel.lastIpcObject?.class || "") : "")

    readonly property var wins: {
        Dock.itemsTick
        Dock.wsTick
        if (isSep) return []
        if (isPin) return Dock.windowsFor(appKey)
        if (isApp) return modelData.wins ?? (toplevel ? [toplevel] : [])
        return toplevel ? [toplevel] : []
    }
    readonly property bool running: wins.length > 0
    readonly property bool focused: !isSep && itemKey !== "" && itemKey === focusKey
    readonly property bool isLaunching: !isSep && isPin && !running && Dock.isLaunching(appKey)
    readonly property bool isDragged: Dock.dragKey !== "" && Dock.dragKey === itemKey
    readonly property bool isDropTarget: !isSep && dropKey !== "" && dropKey === itemKey

    readonly property var entry: {
        Dock.desktopEntriesTick
        if (isSep) return null
        const w = wins.length > 0 ? wins[0] : toplevel
        return Dock.matchDesktopEntry(rawAppId, w ? Dock.windowTitleOf(w) : "", w)
    }
    readonly property var rescued: {
        Dock.desktopEntriesTick
        if (isSep || entry) return null
        const w = wins.length > 0 ? wins[0] : toplevel
        return AppRescue.recordFor(rawAppId || appKey, w)
    }
    readonly property string appName: {
        if (entry && entry.name) return String(entry.name)
        if (rescued && rescued.name) return String(rescued.name)
        if (toplevel) {
            const t = Dock.windowTitleOf(toplevel)
            if (t) return t
        }
        return rawAppId || appKey
    }
    readonly property string iconSource: {
        Dock.desktopEntriesTick
        if (isSep) return ""
        const w = wins.length > 0 ? wins[0] : toplevel
        return Dock.iconForApp(rawAppId || appKey, w, w ? Dock.windowTitleOf(w) : "")
    }
    readonly property bool canPin: !isSep && !isPin && !isWin && (entry !== null || rescued !== null || Dock.hasProperIcon(appKey))
    readonly property bool takesFiles: {
        if (isSep || !entry || !entry.execString) return false
        const ex = String(entry.execString)
        return /%[fFuU]/.test(ex)
    }
    readonly property bool takesUrls: {
        if (isSep || !entry || !entry.execString) return false
        return /%[uU]/.test(String(entry.execString))
    }

    // Badge count & progress from Services/AppBadges
    readonly property var badgeInfo: {
        AppBadges.entries
        AppBadges.notes
        if (isSep) return ({ count: 0, progress: -1 })
        const keys = [appKey, rawAppId, entry?.id ?? "", appName]
        return AppBadges.forKeys(keys)
    }
    readonly property int badgeCount: badgeInfo.count || 0
    readonly property real badgeProgress: badgeInfo.progress !== undefined ? badgeInfo.progress : -1

    // Layout geometry: slot collapses to 0 when a pin is dragged upward off the dock
    readonly property real targetW: isSep ? Dock.sepWidth : (isDragged && Dock.dragOut ? 0 : Dock.cellWidth)
    width: wSv.value
    height: Dock.dockHeight
    SpringValue {
        id: wSv
        target: tile.targetW
        stiffness: 650
        ratio: 0.78
        epsilon: 0.2
        instant: Dock.committing
    }

    // Frozen-model drag shift + subtle ButtonGroup-like neighbor nudge on hover
    readonly property real dragOffset: Dock.dragShifts[itemKey] ?? 0
    readonly property real neighborNudge: {
        if (isSep || Dock.dragKey !== "" || hoverIndex < 0 || index === hoverIndex)
            return 0
        const d = index - hoverIndex
        if (d === -1) return -3
        if (d === 1) return 3
        return 0
    }

    SpringValue {
        id: shiftSv
        target: tile.dragOffset + tile.neighborNudge
        stiffness: 700
        ratio: 0.75
        epsilon: 0.1
        instant: Dock.committing
    }

    transform: Translate { x: shiftSv.value }

    // Drag tracking state (purely on Clickable's internal MouseArea)
    property bool _down: false
    property bool _dragging: false
    property real _downX: 0
    property real _downY: 0
    property bool _dragConsumed: false

    Clickable {
        id: btn
        visible: !tile.isSep && tile.width > 16
        width: 48
        height: 48
        anchors.horizontalCenter: parent.horizontalCenter
        y: 4
        restRadius: Motion.shapeLarge
        pressedRadius: Motion.shapeMedium
        tactile: Dock.dragKey === ""
        highlighted: tile.popupOpen && tile.popupAppKey === tile.appKey
        color: tile.isDropTarget ? Colors.primary_container : "transparent"
        contentColor: tile.isDropTarget ? Colors.on_primary_container : Colors.on_surface
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        opacity: tile.isDragged ? 0.18 : 1.0
        Behavior on opacity { Fade {} }

        onHoveredChanged: {
            if (Dock.dragKey !== "") return
            tile.tileHovered(tile.index, hovered)
            if (hovered && tile.running && tile.wins.length >= 1)
                tile.tilePeekEnter(tile)
            else if (!hovered)
                tile.tilePeekLeave(tile)
        }

        onClicked: mouse => {
            if (tile._dragConsumed) {
                tile._dragConsumed = false
                return
            }
            if (mouse.button === Qt.RightButton) {
                tile.tileMenuRequested(tile)
            } else if (mouse.button === Qt.MiddleButton) {
                tile.tileMiddleClicked(tile)
            } else if (mouse.button === Qt.LeftButton) {
                tile.tileActivated(tile)
            }
        }

        Connections {
            target: btn.mouseArea
            function onPressed(mouse) {
                if (mouse.button !== Qt.LeftButton || tile.isSep || tile.isWin)
                    return
                const p = btn.mouseArea.mapToItem(null, mouse.x, mouse.y)
                tile._down = true
                tile._dragging = false
                tile._dragConsumed = false
                tile._downX = p.x
                tile._downY = p.y
            }
            function onPositionChanged(mouse) {
                if (!tile._down)
                    return
                const p = btn.mouseArea.mapToItem(null, mouse.x, mouse.y)
                if (!tile._dragging) {
                    const dx = p.x - tile._downX
                    const dy = p.y - tile._downY
                    if (dx * dx + dy * dy < 64) // 8 px drag threshold
                        return
                    tile._dragging = true
                    tile._dragConsumed = true
                    btn.mouseArea.preventStealing = true
                    tile.dragStarted(tile, p.x, p.y)
                }
                tile.dragMoved(p.x, p.y)
            }
            function onReleased() {
                if (!tile._down)
                    return
                const wasDragging = tile._dragging
                tile._down = false
                tile._dragging = false
                btn.mouseArea.preventStealing = false
                if (wasDragging)
                    tile.dragFinished(false)
            }
            function onCanceled() {
                if (!tile._down)
                    return
                const wasDragging = tile._dragging
                tile._down = false
                tile._dragging = false
                btn.mouseArea.preventStealing = false
                if (wasDragging)
                    tile.dragFinished(true)
            }
        }

        // Running apps use live hover preview (peek or Exposé strip) instead of tooltip so they never stack
        Tooltip {
            hovered: btn.hovered && Dock.dragKey === "" && (!tile.popupOpen || tile.popupAppKey !== tile.appKey) && !tile.running
            text: tile.appName
        }

        // App icon with pure M3E tactile lift & press spring (no macOS zoom wave)
        Item {
            id: iconWrap
            width: 40
            height: 40
            anchors.centerIn: parent
            scale: scaleSv.value
            transform: Translate { y: liftSv.value }

            SpringValue {
                id: liftSv
                target: (Dock.dragKey !== "" && !tile.isDropTarget)
                    ? 0
                    : tile.isDropTarget
                        ? -4
                        : btn.pressed
                            ? 0
                            : btn.hovered
                                ? -3
                                : 0
                stiffness: 800
                ratio: 0.6
                epsilon: 0.05
            }
            SpringValue {
                id: scaleSv
                target: tile.isLaunching
                    ? 0.75
                    : btn.pressed && btn.tactile
                        ? 0.92
                        : (btn.hovered && btn.tactile) || tile.isDropTarget
                            ? 1.06
                            : 1.0
                stiffness: 800
                ratio: 0.6
                epsilon: 0.001
            }

            // Launch feedback behind scaled-down icon (CPU-gated on isLaunching && visible)
            LoadingIndicator {
                anchors.centerIn: parent
                width: 46
                height: 46
                running: tile.isLaunching && tile.visible
                visible: tile.isLaunching
                contained: true
            }

            Image {
                anchors.fill: parent
                source: tile.iconSource
                sourceSize: Qt.size(80, 80)
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
                asynchronous: true
            }
        }

        // AppBadges count pill (top-right, full pill with proper left+right padding)
        Rectangle {
            visible: tile.badgeCount > 0 && !tile.isDragged
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.rightMargin: 1
            anchors.topMargin: 1
            height: 18
            width: Math.max(18, badgeLabel.implicitWidth + 10)
            radius: height / 2
            color: Colors.error
            antialiasing: true

            StyledText {
                id: badgeLabel
                anchors.centerIn: parent
                role: "labelSmall"
                text: tile.badgeCount > 99 ? "99+" : String(tile.badgeCount)
                color: Colors.on_error
            }
        }

        // AppBadges progress pill (bottom of icon plate)
        Rectangle {
            visible: tile.badgeProgress >= 0 && !tile.isDragged
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 2
            width: 32
            height: 4
            radius: height / 2
            color: Colors.surface_container_highest
            clip: true

            Rectangle {
                height: parent.height
                width: Math.max(4, parent.width * Math.max(0, Math.min(1, tile.badgeProgress)))
                radius: height / 2
                color: Colors.primary
            }
        }
    }

    // Running indicator dot on shared bottom line (hidden on focused tile — gliding primary dot takes over)
    Rectangle {
        visible: !tile.isSep && tile.running && !tile.focused && !tile.isDragged && tile.width > 16
        anchors.horizontalCenter: parent.horizontalCenter
        y: tile.height - 9
        width: tile.wins.length > 1 ? 8 : 4
        height: 4
        radius: height / 2
        color: Colors.on_surface_variant
        opacity: 0.72
        Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        Behavior on color { ColorFade {} }
    }
}
