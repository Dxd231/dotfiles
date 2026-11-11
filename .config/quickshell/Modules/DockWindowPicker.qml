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
    readonly property real peekArea: 300 * 169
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
    readonly property real _targetW: mode === "peek" ? peekW + 16 : mode === "stack" ? 3 * 112 + 2 * 4 + 16 : Math.max(300, Math.min(420, col.implicitWidth + 16))
    readonly property real _targetH: mode === "peek" ? peekH + 44 + 16 : col.implicitHeight + 16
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
        level: 2
        opacity: menu.opacity
        scale: menu.scale
        transformOrigin: Item.Bottom
        transform: Translate { y: (1 - menu.openP) * 24 }
    }

    // M3 Expressive menu: surface-container-low, 28px corners, 8px group padding; it springs up out of
    // the dock icon, then its rows follow
    Rectangle {
        id: menu
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 4
        property real _w: win._targetW
        property real _h: win._targetH
        // the first size (while it is hidden) is taken as it is; after that it springs
        Behavior on _w { enabled: win.isOpen; Spring { speed: "default" } }
        Behavior on _h { enabled: win.isOpen; Spring { speed: "default" } }
        width: Math.max(0, _w)
        height: Math.max(0, _h)
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_low
        transformOrigin: Item.Bottom
        property real openP: win.isOpen ? 1 : 0
        Behavior on openP { Spring { speed: "default" } }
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

            // peek: the window's live picture and its title; a click goes to the window
            Clickable {
                id: peek
                visible: win.mode === "peek"
                width: parent.width
                // follows the menu's spring rather than the target, so picture and card reshape together
                height: Math.max(0, menu.height - 16)
                restRadius: Motion.shapeLarge
                pressedRadius: Motion.shapeMedium
                color: "transparent"
                contentColor: Colors.on_surface
                property real appear: win.stage >= 1 ? 1 : 0
                Behavior on appear { Spring {} }
                opacity: Math.max(0, Math.min(1, appear * 1.6))
                transform: Translate { y: (1 - peek.appear) * 14 }
                onClicked: win.selectWindow(win.windows[0])

                ClippingRectangle {
                    id: peekShot
                    width: parent.width
                    height: Math.max(0, parent.height - 44)
                    radius: Motion.shapeLarge
                    color: Colors.surface_container_highest
                    ScreencopyView {
                        id: peekView
                        anchors.fill: parent
                        captureSource: win.isOpen && win.mode === "peek" && win.windows.length > 0 ? win.windows[0].wayland : null
                        live: win.isOpen && win.mode === "peek"
                        paintCursor: false
                        constraintSize: Qt.size(720, 520)
                    }
                    Image {
                        anchors.centerIn: parent
                        width: 48
                        height: 48
                        sourceSize: Qt.size(96, 96)
                        fillMode: Image.PreserveAspectFit
                        source: win.targetAppIcon
                        opacity: peekView.hasContent ? 0 : 1
                        visible: opacity > 0
                        Behavior on opacity { Fade {} }
                    }
                }
                StyledText {
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 8
                    anchors.rightMargin: 8
                    height: 40
                    verticalAlignment: Text.AlignVCenter
                    role: "titleSmall"
                    emphasized: true
                    elide: Text.ElideRight
                    text: win.windows.length > 0 ? (win.windows[0].title || win.targetAppName) : win.targetAppName
                }
            }

            // header: the app in a turning shape, its name, and a rolling window count
            RowLayout {
                id: headerRow
                visible: win.mode !== "peek"
                width: parent.width
                height: 60
                spacing: 12
                property real appear: win.stage >= 1 ? 1 : 0
                Behavior on appear { Spring {} }
                opacity: Math.max(0, Math.min(1, appear * 1.6))
                transform: Translate { y: (1 - headerRow.appear) * 14 }

                ShapeBadge {
                    Layout.leftMargin: 6
                    Layout.preferredWidth: 44
                    Layout.preferredHeight: 44
                    scale: 0.5 + 0.5 * headerRow.appear
                    shapeRest: "cookie9"
                    color: Colors.primary_container
                    Image {
                        anchors.centerIn: parent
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
                    Layout.rightMargin: 6
                    opacity: win.windows.length > 0 ? 1 : 0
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
                            text: String(win.windows.length)
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            color: Colors.on_secondary_container
                            text: win.windows.length === 1 ? "window" : "windows"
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
                    height: 64
                    property real appear: win.stage >= index + 2 ? 1 : 0
                    Behavior on appear { Spring {} }
                    opacity: Math.max(0, Math.min(1, appear * 1.6))
                    scale: (0.92 + 0.08 * appear) * squish
                    transform: Translate { y: (1 - item.appear) * 14 }
                    // segmented-menu item shape; the focused window matches the dock's focused-app highlight (secondary container)
                    restRadius: active ? Motion.shapeMedium : Motion.shapeExtraSmall
                    pressedRadius: Motion.shapeSmall
                    property real squish: pressed ? 0.97 : 1
                    Behavior on squish { Spring { speed: "fast" } }
                    property real _bl: lastItem && !active ? Motion.shapeMedium : radius
                    Behavior on _bl { Spring {} }
                    bottomLeftRadius: Math.max(0, _bl)
                    bottomRightRadius: bottomLeftRadius
                    color: active ? Colors.secondary_container : "transparent"
                    contentColor: active ? Colors.on_secondary_container : Colors.on_surface
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    onClicked: mouse => mouse.button === Qt.MiddleButton ? win.closeWindow(modelData) : win.selectWindow(modelData)

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 7
                        anchors.rightMargin: 4
                        spacing: 12

                        // live thumbnail of the window (only captured while the popup is up); the app icon stands in
                        // until a frame arrives or when there is none (a minimized window may not render).
                        // The slot is fixed so the titles line up; the picture box inside takes the window's shape,
                        // no narrower than a square (a tall window shows its top) and the picture always fills it
                        Item {
                            id: slot
                            Layout.preferredWidth: 88
                            Layout.preferredHeight: 50
                            readonly property real srcAspect: {
                                if (thumb.hasContent && thumb.sourceSize.height > 0)
                                    return thumb.sourceSize.width / thumb.sourceSize.height
                                const o = item.modelData ? item.modelData.lastIpcObject : null
                                if (o && o.size && o.size[1] > 0)
                                    return o.size[0] / o.size[1]
                                return 16 / 9
                            }
                            readonly property real boxAspect: Math.max(1, Math.min(width / height, srcAspect))
                            ClippingRectangle {
                                id: thumbBox
                                anchors.centerIn: parent
                                height: parent.height
                                width: Math.round(height * slot.boxAspect)
                                Behavior on width { enabled: win.isOpen; Spring {} }
                                radius: Motion.shapeSmall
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
                                    captureSource: win.isOpen && item.modelData ? item.modelData.wayland : null
                                    live: win.isOpen
                                    paintCursor: false
                                    constraintSize: Qt.size(176, 320)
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
                            // workspace number, as kanji, on a badge at the thumbnail's corner: a circle until
                            // pointed at, the focused window's goes sunny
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
                            color: item.contentColor
                            opacity: item.minimized ? 0.6 : 1
                            Behavior on opacity { Fade {} }
                            elide: Text.ElideRight
                            text: item.modelData ? (item.modelData.title || item.modelData.lastIpcObject?.title || win.targetAppName) : ""
                        }
                        IconButton {
                            size: "xs"
                            icon: "close"
                            opacity: item.hovered || hovered ? 1 : 0
                            Behavior on opacity { Fade {} }
                            onClicked: win.closeWindow(item.modelData)
                        }
                    }
                }
            }

            // stack mode: the newest downloads, three across; pictures show themselves, the rest a glyph
            Grid {
                id: stackGrid
                visible: win.mode === "stack"
                width: parent.width
                columns: 3
                spacing: 4
                readonly property real tileW: Math.floor((width - 2 * spacing) / 3)
                // downloads still arriving lead the grid: glyph, bytes so far · speed, and a stepping strip
                Repeater {
                    model: win.mode === "stack" ? Downloads.active : []
                    delegate: Clickable {
                        id: busyTile
                        required property var modelData
                        implicitWidth: 112
                        width: stackGrid.tileW
                        height: 108
                        restRadius: Motion.shapeLarge
                        pressedRadius: Motion.shapeMedium
                        color: Colors.surface_container_high
                        contentColor: Colors.on_surface
                        property real appear: win.stage >= 2 ? 1 : 0
                        Behavior on appear { Spring {} }
                        opacity: Math.max(0, Math.min(1, appear * 1.6))
                        scale: (0.85 + 0.15 * appear) * (pressed ? 0.95 : 1)
                        transform: Translate { y: (1 - busyTile.appear) * 14 }
                        onClicked: {
                            win.close()
                            Downloads.openFolder()
                        }

                        Rectangle {
                            id: busyBox
                            x: 6
                            y: 6
                            width: parent.width - 12
                            height: 70
                            radius: Motion.shapeMedium
                            color: Colors.secondary_container
                            Icon {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 8
                                name: "download"
                                size: 22
                                color: Colors.on_secondary_container
                            }
                            StyledText {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: 34
                                width: parent.width - 8
                                horizontalAlignment: Text.AlignHCenter
                                role: "labelSmall"
                                emphasized: true
                                elide: Text.ElideRight
                                color: Colors.on_secondary_container
                                text: Downloads.bytesText(busyTile.modelData.bytes) + (busyTile.modelData.speed > 0 ? " · " + Downloads.bytesText(busyTile.modelData.speed) + "/s" : "")
                            }
                            LinearProgress {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: 9
                                width: parent.width - 20
                                stepping: true
                                tick: Downloads.tick
                                activeColor: Colors.on_secondary_container
                                trackColor: Qt.alpha(Colors.on_secondary_container, 0.2)
                            }
                        }
                        StyledText {
                            anchors.top: busyBox.bottom
                            anchors.topMargin: 6
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            horizontalAlignment: Text.AlignHCenter
                            role: "labelMedium"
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
                        implicitWidth: 112
                        width: stackGrid.tileW
                        height: 108
                        restRadius: looked ? Motion.shapeLargeIncreased : Motion.shapeLarge
                        pressedRadius: Motion.shapeMedium
                        // the tile Quick Look shows (or Space would show): secondary container, rounder
                        readonly property bool looked: win.lookIndex === index && (win.looking || win.keyNav)
                        color: looked ? Colors.secondary_container : Colors.surface_container_high
                        contentColor: looked ? Colors.on_secondary_container : Colors.on_surface
                        onHoveredChanged: if (hovered) win.lookIndex = index
                        property real appear: win.stage >= index + 2 ? 1 : 0
                        Behavior on appear { Spring {} }
                        opacity: Math.max(0, Math.min(1, appear * 1.6))
                        scale: (0.85 + 0.15 * appear) * (pressed ? 0.95 : 1)
                        transform: Translate { y: (1 - tile.appear) * 14 }
                        onClicked: win.openDownload(modelData)

                        ClippingRectangle {
                            id: tileBox
                            x: 6
                            y: 6
                            width: parent.width - 12
                            height: 70
                            radius: Motion.shapeMedium
                            color: Colors.surface_container_highest
                            Icon {
                                anchors.centerIn: parent
                                name: tile.modelData.isDir ? "folder" : tile.modelData.kind === "archive" ? "archive" : Launcher.fileGlyph(tile.modelData.name)
                                size: 28
                                color: Colors.on_surface_variant
                                opacity: tilePic.status === Image.Ready ? 0 : 1
                            }
                            Image {
                                id: tilePic
                                anchors.fill: parent
                                source: tile.modelData.kind === "image" ? tile.modelData.url : ""
                                sourceSize: Qt.size(224, 140)
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                opacity: status === Image.Ready ? 1 : 0
                                Behavior on opacity { Fade {} }
                            }
                        }
                        StyledText {
                            anchors.top: tileBox.bottom
                            anchors.topMargin: 6
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            horizontalAlignment: Text.AlignHCenter
                            role: "labelMedium"
                            elide: Text.ElideMiddle
                            text: tile.modelData.name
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
            MenuItem {
                id: openFolderRow
                visible: win.mode === "stack"
                width: col.width
                text: "Open in Finder"
                icon: "folder_open"
                position: "only"
                property real appear: win.stage >= Downloads.files.length + 2 ? 1 : 0
                Behavior on appear { Spring {} }
                opacity: Math.max(0, Math.min(1, appear * 1.6))
                scale: 0.92 + 0.08 * appear
                transform: Translate { y: (1 - openFolderRow.appear) * 14 }
                onClicked: {
                    win.close()
                    Downloads.openFolder()
                }
            }

            // menu mode: the files the app opened last, a labelled connected group under the windows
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
                    property real appear: win.stage >= win.windows.length + 2 ? 1 : 0
                    Behavior on appear { Spring {} }
                    opacity: Math.max(0, Math.min(1, appear * 1.6))
                }
            }
            Repeater {
                model: win.recents
                delegate: MenuItem {
                    id: rec
                    required property var modelData
                    required property int index
                    width: col.width
                    text: modelData.name
                    icon: modelData.dir ? "folder" : Launcher.fileGlyph(modelData.name)
                    position: win.recents.length === 1 ? "only" : index === 0 ? "first" : index === win.recents.length - 1 ? "last" : "middle"
                    property real appear: win.stage >= win.windows.length + 2 + index ? 1 : 0
                    Behavior on appear { Spring {} }
                    opacity: Math.max(0, Math.min(1, appear * 1.6))
                    scale: 0.92 + 0.08 * appear
                    transform: Translate { y: (1 - rec.appear) * 14 }
                    onClicked: win.openRecent(modelData)
                }
            }

            // menu mode: the app's actions as one connected group under the windows
            Item {
                width: parent.width
                height: win.actions.length > 0 && (win.windows.length > 0 || win.recents.length > 0) ? 6 : 0
            }
            Repeater {
                model: win.actions
                delegate: MenuItem {
                    id: act
                    required property var modelData
                    required property int index
                    width: col.width
                    text: modelData.text
                    icon: modelData.icon
                    tone: modelData.tone ?? "normal"
                    position: win.actions.length === 1 ? "only" : index === 0 ? "first" : index === win.actions.length - 1 ? "last" : "middle"
                    property real appear: win.stage >= win.windows.length + win.recents.length + 2 + index ? 1 : 0
                    Behavior on appear { Spring {} }
                    opacity: Math.max(0, Math.min(1, appear * 1.6))
                    scale: 0.92 + 0.08 * appear
                    transform: Translate { y: (1 - act.appear) * 14 }
                    onClicked: win.runAction(modelData)
                }
            }
        }
    }
}
