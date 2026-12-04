pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Rethought M3 Expressive live window preview surface:
//   - mode === "peek": single-window hover preview with aspect-aware live ScreencopyView, header & close button.
//   - mode === "windows": Exposé-style horizontal strip of rich live ScreencopyView cards with active tonal focus,
//     workspace kanji badges, per-card close buttons, keyboard nav, and Mission Control "Show all" jump.
Item {
    id: strip

    property string mode: "windows" // "peek" | "windows"
    property string appName: ""
    property string appIcon: ""
    property var windows: []
    property bool liveActive: false
    property bool canShowAll: false
    property real maxStripWidth: 960
    property int selectedIndex: -1

    signal windowSelected(var toplevel)
    signal windowClosed(var toplevel)
    signal showAllRequested()

    readonly property bool isPeek: mode === "peek"
    readonly property var wsKanji: ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十"]

    function wsLabel(w) {
        if (!w) return ""
        if (Desktop.isHidden(w.address)) return "Hidden"
        if (Desktop.isMinimized(w.address)) {
            const from = Desktop.minimizedFrom(w.address)
            return from > 0 ? ("Min " + (wsKanji[from - 1] || String(from))) : "Minimized"
        }
        if (!w.workspace) return ""
        const n = String(w.workspace.name || w.workspace.id || "")
        if (n.startsWith("special:")) return "S"
        return wsKanji[Number(n) - 1] || n
    }

    function showWsBadge(w) {
        if (!w) return false
        if (Desktop.isMinimized(w.address) || Desktop.isHidden(w.address)) return true
        const act = Dock.activeWorkspace
        return !!(act && w.workspace && w.workspace.id !== act.id)
    }

    // Aspect-aware sizing for single-window peek (spacious area ~350×200, aspect clamped 0.75..2.4)
    readonly property real peekArea: 350 * 200
    readonly property var peekWin: windows.length > 0 ? windows[0] : null
    readonly property real peekAspect: {
        let a = 16 / 9
        if (peekWin && peekWin.lastIpcObject && peekWin.lastIpcObject.size && peekWin.lastIpcObject.size[1] > 0) {
            a = peekWin.lastIpcObject.size[0] / peekWin.lastIpcObject.size[1]
        } else if (peekCapture.hasContent && peekCapture.sourceSize.height > 0) {
            a = peekCapture.sourceSize.width / peekCapture.sourceSize.height
        }
        return Math.max(0.75, Math.min(2.4, a))
    }
    readonly property real peekFrameW: Math.round(Math.sqrt(peekArea * peekAspect))
    readonly property real peekFrameH: Math.round(peekFrameW / peekAspect)

    // Aspect-aware full-bleed Exposé cards (shared tall height, natural window width — zero black pillarboxes)
    readonly property real cardH: 184
    readonly property real cardGap: 12
    property int hoveredCardIndex: -1
    onWindowsChanged: hoveredCardIndex = -1
    onVisibleChanged: if (!visible) hoveredCardIndex = -1

    function windowAspect(w) {
        let a = 16 / 9
        if (w && w.lastIpcObject && w.lastIpcObject.size && w.lastIpcObject.size[1] > 0)
            a = w.lastIpcObject.size[0] / w.lastIpcObject.size[1]
        return Math.max(0.75, Math.min(2.15, a))
    }

    function cardWidthFor(w) {
        return Math.round(Math.max(150, Math.min(340, cardH * windowAspect(w))))
    }

    readonly property real multiContentW: {
        if (windows.length === 0) return 224
        let total = 0
        for (let i = 0; i < windows.length; i++) {
            total += cardWidthFor(windows[i])
            if (i > 0) total += cardGap
        }
        return total
    }
    readonly property real multiW: Math.min(maxStripWidth, Math.max(300, multiContentW + 32))

    implicitWidth: isPeek ? (peekFrameW + 24) : multiW
    implicitHeight: isPeek ? (peekFrameH + 58) : (cardH + 76)

    // Elevation sibling before Rectangle (never clipped)
    Elevation {
        anchors.fill: surface
        radius: surface.radius
        level: 3
    }

    Rectangle {
        id: surface
        anchors.fill: parent
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_high
        antialiasing: true
        clip: true
        Behavior on color { ColorFade {} }

        // ---- Single-Window Hover Peek ----
        Column {
            visible: strip.isPeek
            anchors.fill: parent
            anchors.margins: 12
            spacing: 8

            RowLayout {
                width: parent.width
                height: 26
                spacing: 8

                Image {
                    visible: strip.appIcon !== ""
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                    source: strip.appIcon
                    sourceSize: Qt.size(36, 36)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }

                StyledText {
                    Layout.fillWidth: true
                    role: "labelLarge"
                    text: strip.peekWin ? (Dock.windowTitleOf(strip.peekWin) || strip.appName) : strip.appName
                    color: Colors.on_surface
                    elide: Text.ElideRight
                }

                // Workspace indicator (only when on another workspace or minimized)
                Rectangle {
                    visible: strip.showWsBadge(strip.peekWin)
                    Layout.preferredHeight: 20
                    Layout.preferredWidth: wsTxt.implicitWidth + 12
                    radius: height / 2
                    color: Colors.secondary_container
                    StyledText {
                        id: wsTxt
                        anchors.centerIn: parent
                        role: "labelSmall"
                        text: strip.wsLabel(strip.peekWin)
                        color: Colors.on_secondary_container
                    }
                }

                IconButton {
                    visible: !!strip.peekWin
                    icon: "close"
                    size: "xs"
                    style: "standard"
                    onClicked: {
                        if (strip.peekWin)
                            strip.windowClosed(strip.peekWin)
                    }
                    Tooltip { text: "Close window" }
                }
            }

            Clickable {
                id: peekClickable
                width: parent.width
                height: Math.max(40, parent.height - 34)
                restRadius: Motion.shapeLarge
                pressedRadius: Motion.shapeMedium
                color: Colors.surface_container_highest
                acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                onClicked: mouse => {
                    if (!strip.peekWin) return
                    if (mouse.button === Qt.MiddleButton)
                        strip.windowClosed(strip.peekWin)
                    else
                        strip.windowSelected(strip.peekWin)
                }

                ClippingRectangle {
                    anchors.fill: parent
                    radius: peekClickable.radius
                    color: "transparent"

                    ScreencopyView {
                        id: peekCapture
                        anchors.fill: parent
                        captureSource: strip.isPeek && strip.liveActive && strip.peekWin ? strip.peekWin.wayland : null
                        live: strip.isPeek && strip.liveActive && strip.visible
                        paintCursor: false
                    }
                }
            }
        }

        // ---- Multi-Window Exposé Strip (Full-bleed aspect-aware cards) ----
        Column {
            visible: !strip.isPeek
            anchors.fill: parent
            anchors.margins: 16
            spacing: 12

            RowLayout {
                width: parent.width
                height: 32
                spacing: 8

                Image {
                    visible: strip.appIcon !== ""
                    Layout.preferredWidth: 20
                    Layout.preferredHeight: 20
                    source: strip.appIcon
                    sourceSize: Qt.size(40, 40)
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }

                StyledText {
                    role: "titleSmall"
                    text: strip.appName
                    color: Colors.on_surface
                    elide: Text.ElideRight
                    Layout.maximumWidth: 200
                }

                // Window count pill
                Rectangle {
                    visible: strip.windows.length > 1
                    Layout.preferredHeight: 20
                    Layout.preferredWidth: countTxt.implicitWidth + 14
                    radius: height / 2
                    color: Colors.secondary_container

                    StyledText {
                        id: countTxt
                        anchors.centerIn: parent
                        role: "labelSmall"
                        text: String(strip.windows.length)
                        color: Colors.on_secondary_container
                    }
                }

                Item { Layout.fillWidth: true }

                Button {
                    visible: strip.canShowAll && strip.windows.length >= 2
                    text: "Show all"
                    icon: "grid_view"
                    style: "tonal"
                    size: "xs"
                    onClicked: strip.showAllRequested()
                }
            }

            Flickable {
                width: parent.width
                height: strip.cardH
                contentWidth: cardsRow.implicitWidth
                contentHeight: strip.cardH
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.HorizontalFlick

                Row {
                    id: cardsRow
                    height: strip.cardH
                    spacing: strip.cardGap

                    Repeater {
                        model: strip.isPeek ? [] : strip.windows
                        delegate: Clickable {
                            id: winCard
                            required property var modelData
                            required property int index

                            readonly property bool focusedWin: Dock.isWindowFocused(modelData)
                            readonly property bool keySelected: index === strip.selectedIndex
                            readonly property bool cardHovered: hovered || closeBtn.hovered
                            readonly property bool lit: cardHovered || keySelected
                            readonly property bool anyLit: strip.hoveredCardIndex >= 0 || strip.selectedIndex >= 0

                            onCardHoveredChanged: {
                                if (cardHovered)
                                    strip.hoveredCardIndex = index
                                else if (strip.hoveredCardIndex === index)
                                    strip.hoveredCardIndex = -1
                            }

                            width: strip.cardWidthFor(modelData)
                            height: strip.cardH
                            restRadius: lit ? Motion.shapeExtraLarge : Motion.shapeLarge
                            pressedRadius: Motion.shapeMedium
                            color: "transparent"
                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                            opacity: anyLit && !lit ? 0.70 : 1.0
                            Behavior on opacity { Fade {} }

                            onClicked: mouse => {
                                if (mouse.button === Qt.MiddleButton)
                                    strip.windowClosed(modelData)
                                else
                                    strip.windowSelected(modelData)
                            }

                            SpringValue {
                                id: zoomSv
                                target: winCard.lit ? 1.045 : 1.0
                                stiffness: 700
                                ratio: 0.74
                                epsilon: 0.001
                            }

                            // Full-bleed live ScreencopyView with true rounded clipping
                            ClippingRectangle {
                                anchors.fill: parent
                                radius: winCard.radius
                                color: Colors.surface_container_lowest

                                ScreencopyView {
                                    anchors.fill: parent
                                    scale: zoomSv.value
                                    captureSource: !strip.isPeek && strip.liveActive && winCard.modelData ? winCard.modelData.wayland : null
                                    live: !strip.isPeek && strip.liveActive && strip.visible
                                    paintCursor: false
                                }

                                StateLayer {
                                    tint: Colors.on_surface
                                    hovered: winCard.hovered
                                    pressed: winCard.pressed
                                }
                            }

                            // Top-left badges: active-window cookie9 medallion + off-workspace/minimized pill
                            Row {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.margins: 10
                                spacing: 6

                                ShapeBadge {
                                    visible: winCard.focusedWin
                                    width: 26
                                    height: 26
                                    shapeRest: "cookie9"
                                    shapeActive: "cookie9"
                                    calmRest: false
                                    active: true
                                    color: Colors.primary
                                    badgeScale: winCard.focusedWin ? 1.0 : 0.0

                                    Icon {
                                        anchors.centerIn: parent
                                        name: "check"
                                        size: 14
                                        color: Colors.on_primary
                                    }
                                }

                                Rectangle {
                                    visible: strip.showWsBadge(winCard.modelData)
                                    anchors.verticalCenter: parent.verticalCenter
                                    height: 22
                                    width: cardWsLbl.implicitWidth + 14
                                    radius: height / 2
                                    color: Colors.inverse_surface

                                    StyledText {
                                        id: cardWsLbl
                                        anchors.centerIn: parent
                                        role: "labelSmall"
                                        text: strip.wsLabel(winCard.modelData)
                                        color: Colors.inverse_on_surface
                                    }
                                }
                            }

                            // Top-right floating close button (pops in with spring on hover/focus)
                            SpringValue {
                                id: closeScaleSv
                                target: winCard.lit ? 1.0 : 0.80
                                stiffness: 750
                                ratio: 0.65
                                epsilon: 0.002
                            }
                            IconButton {
                                id: closeBtn
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 10
                                icon: "close"
                                size: "xs"
                                style: "tonal"
                                opacity: winCard.lit ? 1.0 : 0.0
                                scale: closeScaleSv.value
                                enabled: winCard.lit
                                Behavior on opacity { Fade {} }
                                onClicked: strip.windowClosed(winCard.modelData)
                                Tooltip { text: "Close window" }
                            }

                            // Bottom-left floating M3E title pill (zero gradients, never hugs corners)
                            Rectangle {
                                anchors.left: parent.left
                                anchors.bottom: parent.bottom
                                anchors.margins: 10
                                height: 28
                                width: Math.min(titleLbl.implicitWidth + 24, Math.max(48, parent.width - 20))
                                radius: height / 2
                                color: winCard.focusedWin ? Colors.primary_container : Colors.surface_container_highest
                                opacity: 0.94
                                Behavior on color { ColorFade {} }

                                StyledText {
                                    id: titleLbl
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    role: "labelMedium"
                                    text: Dock.windowTitleOf(winCard.modelData) || strip.appName
                                    color: winCard.focusedWin ? Colors.on_primary_container : Colors.on_surface
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
