pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Notifications
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Combined left shade (docs/m3e/surfaces/shade.md): two stacked floating cards on the left (474 wide, 24 from
// the left edge, corner 46, surface_container, level 3) — Quick Settings on top, Notifications directly below
// (12 px gap, hidden when there are no notifications or while a QS detail page is open). No scrim: a click
// outside or Escape closes it (Escape backs out of a detail view first). Open state is unified on
// Notifications.centerOpen (leading bell button, SUPER+C, SUPER+SHIFT+C, top-left hot corner).
PanelWindow {
    id: panel

    property var controlCenter: null
    property var notifications: null
    readonly property bool open: (!!controlCenter && controlCenter.centerOpen) || (!!notifications && notifications.centerOpen)
    // U6: "wifi" / "bluetooth" swap the whole QS card body for that tile's detail view (TileDetails.kt)
    readonly property string page: controlCenter ? controlCenter.page : ""
    readonly property bool onDetails: page === "wifi" || page === "bluetooth"
    readonly property real detailsHeight: page === "wifi" && wifiDetails.item ? wifiDetails.item.implicitHeight
        : page === "bluetooth" && btDetails.item ? btDetails.item.implicitHeight : 300

    // Desktop M3E shade geometry (aligned with BarPopup: 28px corners, tight left anchor)
    readonly property int panelWidth: 424
    readonly property int edgeMargin: 12
    readonly property int panelRadius: Motion.shapeExtraLarge
    readonly property int padding: 16
    readonly property int cardGap: 10

    // extra content below the tile grid
    default property alias content: body.data
    // clamped to the screen only once the window has its real height (it reads 0 / 100 while it maps)
    readonly property real contentHeight: onDetails ? detailsHeight : body.implicitHeight + padding * 2
    readonly property real fullHeight: height > 200 ? Math.min(contentHeight, height - 8 - 8) : contentHeight

    function closeAll(): void {
        if (controlCenter)
            controlCenter.hide();
        else if (notifications)
            notifications.centerOpen = false;
    }

    WlrLayershell.namespace: "quickshell:center"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    exclusiveZone: 0
    anchors { top: true; bottom: true; left: true }
    implicitWidth: panelWidth + edgeMargin + 16  // 16 spare on the right for the shadow
    color: "transparent"
    visible: warming || open || reveal.value > 0.5 || notifStack.height > 0.5
    mask: Region {
        item: surface
        Region { item: notifStack.visible ? notifStack : null }
    }

    // the first map after a restart builds the scene graph and compiles shaders, which ate the first expand:
    // map once with an empty mask, unmap after a few frames
    property bool warming: true
    property int warmFrames: 0
    Connections {
        target: panel.warming ? surface.Window.window : null
        function onFrameSwapped() { if (++panel.warmFrames >= 3) panel.warming = false; }
    }
    Timer { running: panel.warming; interval: 3000; onTriggered: panel.warming = false }

    HyprlandFocusGrab {
        windows: [panel]
        active: panel.visible && panel.open
        onCleared: panel.closeAll()
    }

    Item {
        anchors.fill: parent
        focus: panel.open
        // back out of a detail view first (Android's back), then close
        Keys.onEscapePressed: {
            if (panel.onDetails && panel.controlCenter)
                panel.controlCenter.page = "";
            else
                panel.closeAll();
        }
    }

    // vertical expand: the QS card's height springs from 0 to its content height, top edge fixed; opening uses
    // the expressive default spatial spring, closing the standard fast one so it gets out of the way
    SpringValue {
        id: reveal
        target: panel.open && !panel.warming ? panel.fullHeight : 0
        stiffness: panel.open ? 380 : 1400   // Motion springDefaultSpatial / springStandardFastSpatial
        ratio: panel.open ? 0.8 : 0.9
    }

    Elevation {
        anchors.fill: surface
        radius: surface.radius
        level: 3
        opacity: surface.opacity
    }

    Rectangle {
        id: surface
        x: panel.edgeMargin
        y: 8
        width: panel.panelWidth
        height: Math.max(0, reveal.value)
        // while the panel is shorter than its own corners, shrink them so it stays a pill, not a blob
        radius: Math.min(panel.panelRadius, height / 2)
        color: Colors.surface_container
        clip: true
        opacity: panel.warming ? 0 : Math.min(1, height / 48)

        // swallow clicks on the panel's empty parts so they don't reach the layers below
        MouseArea { anchors.fill: parent }

        // content fades in as the panel opens and out as it closes, ahead of the height
        Item {
            id: stack
            width: panel.panelWidth
            height: parent.height
            opacity: panel.open ? 1 : 0
            Behavior on opacity { Fade {} }

            // detail views: the panel body cross-fades (fadeIn/fadeOut tween(500), QuickSettingsShadeOverlay.kt
            // AnimatedContent) while the height springs to the new content
            Loader {
                id: wifiDetails
                readonly property bool on: panel.page === "wifi"
                width: parent.width
                height: parent.height
                opacity: on ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 500; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.4, 0, 0.2, 1, 1, 1] } }
                active: !!panel.controlCenter && (on || opacity > 0)
                visible: opacity > 0
                enabled: on
                sourceComponent: QsInternetDetails {
                    cc: panel.controlCenter
                    onBack: panel.controlCenter.page = ""
                }
            }
            Loader {
                id: btDetails
                readonly property bool on: panel.page === "bluetooth"
                width: parent.width
                height: parent.height
                opacity: on ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: 500; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.4, 0, 0.2, 1, 1, 1] } }
                active: !!panel.controlCenter && (on || opacity > 0)
                visible: opacity > 0
                enabled: on
                sourceComponent: QsBluetoothDetails {
                    cc: panel.controlCenter
                    onBack: panel.controlCenter.page = ""
                }
            }

            Column {
                id: body
                x: panel.padding
                y: panel.padding
                width: panel.panelWidth - panel.padding * 2
                spacing: 0
                opacity: panel.onDetails ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: 500; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.4, 0, 0.2, 1, 1, 1] } }
                visible: opacity > 0
                enabled: !panel.onDetails

                // Desktop header: date · uptime on the left, quick Lock + Power actions on the right
                Item {
                    width: parent.width
                    height: 32

                    SystemClock { id: qsClock; precision: SystemClock.Minutes }

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        SwapText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleSmall"
                            preset: "editorial"
                            color: Colors.on_surface
                            value: Qt.formatDate(qsClock.date, "ddd d MMM")
                        }
                        SwapText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !!panel.controlCenter && SystemStats.uptimeSec > 0
                            role: "labelMedium"
                            color: Colors.on_surface_variant
                            value: panel.controlCenter && SystemStats.uptimeSec > 0
                                ? "· " + panel.controlCenter.uptimeText : ""
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        IconButton {
                            size: "xs"
                            style: "tonal"
                            checkable: true
                            checked: UiCues.enabled
                            icon: UiCues.enabled ? "graphic_eq" : "volume_off"
                            iconSize: 16
                            onClicked: UiCues.toggle()
                            Tooltip { text: UiCues.enabled ? "UI sounds: on" : "UI sounds: off" }
                        }
                        IconButton {
                            size: "xs"
                            style: "tonal"
                            icon: "lock"
                            iconSize: 16
                            onClicked: if (panel.controlCenter) panel.controlCenter.lockScreen()
                            Tooltip { text: "Lock screen" }
                        }
                        IconButton {
                            size: "xs"
                            style: "tonal"
                            icon: "power_settings_new"
                            iconSize: 16
                            onClicked: if (panel.controlCenter) panel.controlCenter.openPowerMenu()
                            Tooltip { text: "Power menu" }
                        }
                    }
                }

                Item { width: 1; height: 10 }

                // Core desktop toggles: 6 labelled 2-col tiles (58px high)
                QsGrid {
                    id: tiles
                    readonly property var cc: panel.controlCenter
                    width: parent.width
                    columns: 4
                    rowHeight: 58
                    gap: 8

                    QsTile {
                        icon: tiles.cc && tiles.cc.wifiOn ? "wifi" : "wifi_off"
                        label: "Internet"
                        secondaryLabel: !tiles.cc ? "" : !tiles.cc.wifiOn ? "Off" : tiles.cc.activeSsid || "Not connected"
                        active: !!tiles.cc && tiles.cc.wifiOn
                        dualTarget: true
                        onToggled: tiles.cc.toggleWifi()
                        onClicked: tiles.cc.openPage("wifi")
                    }
                    QsTile {
                        icon: !tiles.cc || !tiles.cc.bluetoothOn ? "bluetooth_disabled"
                            : tiles.cc.activeBtDevice ? "bluetooth_connected" : "bluetooth"
                        label: "Bluetooth"
                        secondaryLabel: !tiles.cc ? "" : tiles.cc.activeBtDevice ? (tiles.cc.activeBtDevice.name || "Connected")
                            : tiles.cc.bluetoothOn ? "On" : "Off"
                        active: !!tiles.cc && tiles.cc.bluetoothOn
                        dualTarget: true
                        onToggled: tiles.cc.toggleBluetooth()
                        onClicked: tiles.cc.openPage("bluetooth")
                    }
                    QsTile {
                        icon: "nightlight"
                        label: "Night light"
                        secondaryLabel: tiles.cc && tiles.cc.sunsetActive ? tiles.cc.sunsetGamma + "%" : "Off"
                        active: !!tiles.cc && tiles.cc.sunsetActive
                        onToggled: tiles.cc.toggleSunset()
                    }
                    QsTile {
                        icon: "do_not_disturb_on"
                        label: "Do not disturb"
                        secondaryLabel: tiles.cc && tiles.cc.dnd ? "On" : "Off"
                        active: !!tiles.cc && tiles.cc.dnd
                        onToggled: tiles.cc.toggleDnd()
                    }
                    QsTile {
                        readonly property string mode: tiles.cc ? tiles.cc.currentProfile : "balanced"
                        readonly property bool dark: Colors.surface.hslLightness < 0.5
                        icon: mode === "performance" ? "bolt"
                            : mode === "power-saver" ? "energy_savings_leaf" : "balance"
                        label: "Power mode"
                        secondaryLabel: tiles.cc ? tiles.cc.currentProfileText : ""
                        active: true
                        activeBg: mode === "power-saver" ? (dark ? "#2b753f" : "#2e7d32")
                            : mode === "performance" ? (dark ? "#b83b36" : Colors.error)
                            : Colors.primary
                        activeFg: mode === "power-saver" ? (dark ? "#e8faec" : "#ffffff")
                            : mode === "performance" ? (dark ? "#ffeceb" : Colors.on_error)
                            : Colors.on_primary
                        onToggled: tiles.cc.cyclePowerProfile()
                    }
                    QsTile {
                        icon: "mobile_share"
                        label: "LocalSend"
                        secondaryLabel: LocalSend.visibility === "everyone" ? "Everyone"
                            : LocalSend.visibility === "known" ? "Known devices" : "Hidden"
                        active: LocalSend.visibility !== "off"
                        available: LocalSend.enabled
                        onToggled: LocalSend.cycleVisibility()
                    }
                }

                Item { width: 1; height: 8 }

                // Sleek desktop gamma slider (hyprsunset): 30px track with inset icon + live value bubble
                Slider {
                    readonly property var cc: panel.controlCenter
                    width: parent.width
                    size: "s"
                    trackHeight: 30
                    icon: "brightness_6"
                    iconSize: 18
                    iconPlacement: "end"
                    iconColor: Colors.on_primary
                    inactiveIconColor: Colors.on_surface
                    inactiveColor: Colors.surface_container_highest
                    stopIndicator: false
                    valueIndicator: true
                    valueText: Math.round(value) + "%"
                    from: cc ? cc.minGamma : 20
                    to: cc ? cc.maxGamma : 100
                    stepSize: 5
                    value: cc && cc.sunsetActive ? cc.sunsetGamma : 100
                    onMoved: v => cc.setSunsetGamma(v)
                    onPressedChanged: if (!pressed && cc) cc.flushGamma()
                }

                Item { width: 1; height: 8 }

                // Balanced 6-icon secondary toggle strip (1 row, 46px high, zero orphan slots)
                QsGrid {
                    id: quickStrip
                    width: parent.width
                    columns: 6
                    rowHeight: 46
                    gap: 6

                    QsTile {
                        iconOnly: true
                        icon: "dark_mode"
                        label: "Dark theme"
                        active: !!tiles.cc && tiles.cc.darkTheme
                        onToggled: tiles.cc.toggleDarkTheme()
                    }
                    QsTile {
                        iconOnly: true
                        icon: tiles.cc && tiles.cc.micMuted ? "mic_off" : "mic"
                        label: "Mic mute"
                        active: !!tiles.cc && tiles.cc.micMuted
                        onToggled: tiles.cc.toggleMicMute()
                    }
                    QsTile {
                        iconOnly: true
                        icon: "flight"
                        label: "Airplane mode"
                        active: !!tiles.cc && tiles.cc.airplane
                        onToggled: tiles.cc.toggleAirplane()
                    }
                    QsTile {
                        iconOnly: true
                        icon: tiles.cc && tiles.cc.hotspotOn ? "wifi_tethering" : "wifi_tethering_off"
                        label: "Hotspot"
                        active: !!tiles.cc && tiles.cc.hotspotOn
                        available: !tiles.cc || !tiles.cc.hotspotBusy
                        onToggled: tiles.cc.toggleHotspot()
                    }
                    QsTile {
                        iconOnly: true
                        icon: tiles.cc && tiles.cc.grayscaleMode === "low" ? "opacity" : "contrast"
                        label: !tiles.cc ? "Grayscale" : tiles.cc.grayscaleMode === "gray" ? "Grayscale: black & white"
                            : tiles.cc.grayscaleMode === "low" ? "Grayscale: low colour" : "Grayscale"
                        active: !!tiles.cc && tiles.cc.grayscaleActive
                        onToggled: tiles.cc.cycleGrayscale()
                    }
                    QsTile {
                        iconOnly: true
                        icon: Desktop.active ? "desktop_windows" : "view_carousel"
                        label: Desktop.active ? "Desktop mode: floating" : "Desktop mode: tiling"
                        active: Desktop.active
                        available: !Desktop.busy
                        onToggled: Desktop.toggle()
                    }
                }

                Item { width: 1; height: 10 }

                // Dedicated M3E connected toolbar for one-shot desktop capture tools
                Row {
                    id: captureBar
                    width: parent.width
                    spacing: 2
                    readonly property real segW: (width - spacing * 3) / 4

                    ConnectedButton {
                        width: captureBar.segW
                        height: 40
                        position: "first"
                        icon: "screenshot_region"
                        iconSize: 18
                        text: "Shot"
                        showCheck: false
                        color: Colors.surface_container_highest
                        contentColor: Colors.on_surface
                        onClicked: if (tiles.cc) tiles.cc.screenshot()
                        Tooltip { text: "Screenshot" }
                    }
                    ConnectedButton {
                        id: recBtn
                        width: captureBar.segW
                        height: 40
                        position: "middle"
                        selected: !!tiles.cc && tiles.cc.recording
                        icon: selected ? "stop_circle" : "screen_record"
                        iconSize: 18
                        iconFilled: selected
                        text: selected ? "Stop" : "Rec"
                        showCheck: false
                        color: selected ? Colors.error : Colors.surface_container_highest
                        contentColor: selected ? Colors.on_error : Colors.on_surface
                        onClicked: if (tiles.cc) tiles.cc.toggleRecord()
                        Tooltip { text: recBtn.selected ? "Stop recording" : "Screen record" }
                    }
                    ConnectedButton {
                        width: captureBar.segW
                        height: 40
                        position: "middle"
                        icon: "document_scanner"
                        iconSize: 18
                        text: "OCR"
                        showCheck: false
                        color: Colors.surface_container_highest
                        contentColor: Colors.on_surface
                        onClicked: if (tiles.cc) tiles.cc.ocrSnip()
                        Tooltip { text: "OCR snip" }
                    }
                    ConnectedButton {
                        width: captureBar.segW
                        height: 40
                        position: "last"
                        icon: "colorize"
                        iconSize: 18
                        text: "Pick"
                        showCheck: false
                        color: Colors.surface_container_highest
                        contentColor: Colors.on_surface
                        onClicked: if (tiles.cc) tiles.cc.pickColor()
                        Tooltip { text: "Colour picker" }
                    }
                }
            }
        }
    }

    // Notifications card: floats directly below Quick Settings (stays alive when empty with Android 16 / M3E
    // EmptyShade view; hides only while a QS detail page is open)
    Item {
        id: notifStack

        readonly property var n: panel.notifications
        readonly property int count: n ? n.historyModel.count : 0
        readonly property var mutedApps: n ? n.mutedApps : []
        readonly property int mutedCount: mutedApps ? mutedApps.length : 0
        readonly property bool dndOn: !!panel.controlCenter && panel.controlCenter.dnd
        readonly property bool shown: panel.open && !panel.warming && !panel.onDetails
        readonly property int pad: panel.padding   // notification_side_paddings

        property bool mutedOpen: false
        readonly property bool showMutedDrawer: mutedCount > 0 && (mutedOpen || count === 0)
        onMutedCountChanged: if (mutedCount === 0) mutedOpen = false

        // U9: which groups are open (key -> true), and the header swipe that its children ride
        property var expandedGroups: ({})
        function toggleGroup(key) {
            const m = Object.assign({}, expandedGroups);
            m[key] = !m[key];
            expandedGroups = m;
        }
        property string swipeKey: ""
        property real swipeOffset: 0
        property real swipeProgress: 0

        x: panel.edgeMargin
        y: surface.y + surface.height + panel.cardGap
        width: panel.panelWidth
        // remaining vertical room below the QS card (8 top + fullHeight + cardGap + 8 bottom)
        readonly property real room: panel.height > 200 ? Math.max(0, panel.height - 8 - panel.fullHeight - panel.cardGap - 8) : 400
        readonly property real headerBlockHeight: notifHeader.implicitHeight
        readonly property real bodyBlockHeight: count > 0 ? 10 + cards.implicitHeight : 10 + emptyShade.implicitHeight
        readonly property real contentHeight: headerBlockHeight + bodyBlockHeight
        height: Math.max(0, notifSized.value)
        property bool opening: false
        SpringValue {
            id: notifSized
            target: notifStack.shown ? Math.min(notifStack.room, notifStack.contentHeight + notifStack.pad * 2) : 0
            stiffness: !notifStack.shown ? 1400 : notifStack.opening ? 380 : 2200
            ratio: !notifStack.shown ? 0.9 : notifStack.opening ? 0.8 : 0.95
            onMovingChanged: if (!moving) notifStack.opening = false
        }
        Connections {
            target: panel
            function onOpenChanged() {
                notifStack.opening = panel.open;
                if (!panel.open)
                    notifStack.mutedOpen = false;
            }
        }
        opacity: panel.warming ? 0 : Math.min(1, height / 48)
        visible: opacity > 0 && height > 0

        Elevation {
            anchors.fill: notifSurface
            radius: notifSurface.radius
            level: 3
        }
        Rectangle {
            id: notifSurface
            anchors.fill: parent
            radius: Math.min(panel.panelRadius, height / 2)
            color: Colors.surface_container
            // swallow clicks on the card's empty parts so they don't reach the layers below
            MouseArea { anchors.fill: parent }
        }

        Item {
            id: notifBody
            x: notifStack.pad
            y: notifStack.pad
            width: parent.width - notifStack.pad * 2
            height: Math.max(0, parent.height - notifStack.pad * 2)
            clip: true
            opacity: notifStack.shown ? 1 : 0
            Behavior on opacity { Fade {} }

            // Desktop M3E notification center header: title + count pill, muted apps manager,
            // fullscreen silence, and Clear all; inline muted apps drawer below when toggled or when empty.
            Column {
                id: notifHeader
                width: parent.width
                spacing: 0

                Item {
                    width: parent.width
                    height: 36

                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleMedium"
                            emphasized: true
                            preset: "editorial"
                            color: Colors.on_surface
                            text: "Notifications"
                        }

                        // unread/history count pill
                        Rectangle {
                            visible: notifStack.count > 0
                            anchors.verticalCenter: parent.verticalCenter
                            height: 22
                            width: Math.max(24, countDigits.implicitWidth + 14)
                            radius: Motion.shapeFull
                            color: Colors.primary_container

                            RollingDigits {
                                id: countDigits
                                anchors.centerIn: parent
                                role: "labelSmall"
                                emphasized: true
                                preset: "badge"
                                active: notifStack.count > 0
                                color: Colors.on_primary_container
                                text: String(notifStack.count)
                            }
                        }
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4

                        // muted apps pill button (only shown while at least one app is muted)
                        Clickable {
                            visible: notifStack.mutedCount > 0
                            anchors.verticalCenter: parent.verticalCenter
                            height: 32
                            width: mutedPillRow.implicitWidth + 18
                            restRadius: height / 2
                            pressedRadius: Motion.shapeSmall
                            color: notifStack.showMutedDrawer ? Colors.secondary_container : Colors.surface_container_high
                            contentColor: notifStack.showMutedDrawer ? Colors.on_secondary_container : Colors.on_surface_variant
                            onClicked: notifStack.mutedOpen = !notifStack.mutedOpen

                            Row {
                                id: mutedPillRow
                                anchors.centerIn: parent
                                spacing: 4
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "notifications_off"
                                    size: 16
                                    color: parent.parent.contentColor
                                }
                                RollingDigits {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelMedium"
                                    preset: "badge"
                                    active: notifStack.showMutedDrawer
                                    color: parent.parent.contentColor
                                    text: String(notifStack.mutedCount)
                                }
                            }
                            Tooltip { text: "Muted apps (" + notifStack.mutedCount + ")" }
                        }

                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            size: "xs"
                            widthMode: "narrow"
                            icon: "fullscreen"
                            iconSize: 18
                            checkable: true
                            checked: !!notifStack.n && notifStack.n.fullscreenSilence
                            style: checked ? "tonal" : "standard"
                            onClicked: if (notifStack.n) notifStack.n.setFullscreenSilence(!notifStack.n.fullscreenSilence)
                            Tooltip {
                                text: notifStack.n && notifStack.n.fullscreenSilence
                                    ? "Silence in fullscreen: on"
                                    : "Silence in fullscreen: off"
                            }
                        }

                        IconButton {
                            visible: notifStack.count > 0
                            anchors.verticalCenter: parent.verticalCenter
                            size: "xs"
                            widthMode: "narrow"
                            icon: "clear_all"
                            iconSize: 18
                            style: "standard"
                            onClicked: if (notifStack.n) notifStack.n.clearAllHistory()
                            Tooltip { text: "Clear all" }
                        }
                    }
                }

                // inline muted apps manager (height snaps; notifSized's 100 Hz SpringValue glides the card)
                Item {
                    id: mutedDrawer
                    width: parent.width
                    height: notifStack.showMutedDrawer ? mutedBox.implicitHeight + 10 : 0
                    opacity: notifStack.showMutedDrawer ? 1 : 0
                    visible: notifStack.showMutedDrawer || opacity > 0.01
                    clip: true
                    Behavior on opacity { Fade { speed: "fast" } }

                    Rectangle {
                        id: mutedBox
                        y: 8
                        width: parent.width
                        implicitHeight: mutedCol.implicitHeight + 20
                        height: implicitHeight
                        radius: Motion.shapeLarge
                        color: Colors.surface_container_high

                        Column {
                            id: mutedCol
                            x: 12
                            y: 10
                            width: parent.width - 24
                            spacing: 8

                            Item {
                                width: parent.width
                                height: 24

                                StyledText {
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelMedium"
                                    preset: "eyebrow"
                                    color: Colors.on_surface_variant
                                    text: "Muted apps"
                                }

                                Button {
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    size: "xs"
                                    style: "text"
                                    text: "Unmute all"
                                    onClicked: if (notifStack.n) notifStack.n.unmuteAll()
                                }
                            }

                            Flow {
                                width: parent.width
                                spacing: 6

                                Repeater {
                                    model: notifStack.mutedApps
                                    delegate: Chip {
                                        required property string modelData
                                        kind: "input"
                                        icon: "notifications_off"
                                        trailingIcon: "close"
                                        text: modelData
                                        onClicked: if (notifStack.n) notifStack.n.unmuteApp(modelData)
                                        onTrailingClicked: if (notifStack.n) notifStack.n.unmuteApp(modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // Android 16 QPR2 / M3E empty shade (systemui res/layout/empty_shade_view.xml,
            // dimens.xml empty_shade_vertical_padding 32dp, strings.xml empty_shade_text / modes_suppressing_shade_text)
            Item {
                id: emptyShade
                y: notifHeader.implicitHeight + 10
                width: parent.width
                implicitHeight: emptyCol.implicitHeight + 48
                height: implicitHeight
                visible: notifStack.count === 0

                Appear {
                    shown: notifStack.shown && notifStack.count === 0
                    delay: 40
                    lift: 10
                }

                Column {
                    id: emptyCol
                    anchors.centerIn: parent
                    width: parent.width - 32
                    spacing: 12

                    ShapeBadge {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 56
                        height: 56
                        shapeRest: "cookie9"
                        shapeActive: "clover4"
                        calmRest: false
                        active: notifStack.dndOn
                        color: notifStack.dndOn ? Colors.tertiary_container : Colors.secondary_container
                        Behavior on color { ColorFade {} }

                        Icon {
                            anchors.centerIn: parent
                            size: 28
                            name: notifStack.dndOn ? "do_not_disturb_on" : "notifications"
                            color: notifStack.dndOn ? Colors.on_tertiary_container : Colors.on_secondary_container
                        }
                    }

                    Column {
                        width: parent.width
                        spacing: 4

                        StyledText {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            role: "titleMedium"
                            emphasized: true
                            color: Colors.on_surface
                            text: notifStack.dndOn ? "Notifications paused" : "No notifications"
                        }

                        StyledText {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            role: "bodySmall"
                            color: Colors.on_surface_variant
                            text: notifStack.dndOn
                                ? "Do not disturb is on"
                                : notifStack.mutedCount > 0
                                    ? notifStack.mutedCount + (notifStack.mutedCount === 1 ? " app muted" : " apps muted")
                                    : "You're all caught up"
                        }
                    }

                    Button {
                        visible: notifStack.dndOn
                        anchors.horizontalCenter: parent.horizontalCenter
                        size: "xs"
                        style: "tonal"
                        icon: "notifications_active"
                        text: "Turn off Do not disturb"
                        onClicked: if (panel.controlCenter) panel.controlCenter.toggleDnd()
                    }
                }
            }

            // every card is built (the history caps at 100): a ListView sized to its own contentHeight only builds
            // what fits, so it never grew past the first card
            Flickable {
                id: list
                y: notifHeader.implicitHeight + 10
                width: parent.width
                visible: notifStack.count > 0
                height: Math.min(contentHeight, Math.max(0, notifStack.room - notifStack.pad * 2 - notifHeader.implicitHeight - 10))
                contentHeight: cards.implicitHeight
                interactive: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                // each open starts at the top of the stack
                Connections {
                    target: panel
                    function onOpenChanged() { if (panel.open) list.contentY = 0; }
                }

                Column {
                    id: cards
                    width: list.width
                    // each row puts its own gap above it: 2 between cards, none inside a group;
                    // no Column move transition — child height springs already glide neighbours at 100 Hz
                    spacing: 0

                    Repeater {
                        model: notifStack.n ? notifStack.n.historyModel : null

                        delegate: Column {
                            id: row
                            required property var model
                            required property int index

                            // where this row sits (Notifications.qml rowsInfo: sections, groups)
                            readonly property var info: notifStack.n.rowsInfo[index] || ({ key: "", silent: !!model.silent,
                                sectionStart: true, sectionEnd: true, groupSize: 1, pos: 0, groupEndsSection: true })
                            readonly property bool grouped: info.groupSize >= 2
                            readonly property bool groupOpen: grouped && !!notifStack.expandedGroups[info.key]
                            // a collapsed group shows its 2 newest (NUMBER_OF_CHILDREN_WHEN_COLLAPSED)
                            readonly property bool hiddenInGroup: grouped && !groupOpen && info.pos >= 2
                            readonly property bool lastShownInGroup: groupOpen ? info.pos === info.groupSize - 1
                                : info.pos === Math.min(info.groupSize, 2) - 1
                            readonly property bool silentHeader: info.silent && info.sectionStart
                            readonly property bool groupSwiped: notifStack.swipeKey !== "" && notifStack.swipeKey === info.key

                            width: cards.width
                            property bool built: false
                            Component.onCompleted: built = true

                            Item {
                                width: 1
                                height: row.index === 0 || row.silentHeader || row.grouped && row.info.pos > 0 ? 0 : 2
                            }

                            // Silent section header: compact 36 px desktop divider with clear button
                            Collapse {
                                width: parent.width
                                frameSpring: true
                                open: row.silentHeader
                                gap: row.index > 0 ? 10 : 0

                                Item {
                                    implicitHeight: 36
                                    StyledText {
                                        x: 8
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "titleSmall"
                                        preset: "eyebrow"
                                        color: Colors.on_surface_variant
                                        text: "Silent"
                                    }
                                    IconButton {
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        size: "xs"
                                        widthMode: "narrow"
                                        icon: "close"
                                        iconSize: 16
                                        onClicked: notifStack.n.clearSilent()
                                        Tooltip { text: "Clear silent" }
                                    }
                                }
                            }

                            // a group's head, on its newest row
                            Collapse {
                                width: parent.width
                                frameSpring: true
                                open: row.grouped && row.info.pos === 0

                                NotifGroupHeader {
                                    id: groupHeader
                                    appName: row.model.appName
                                    appIcon: row.model.appIcon ?? ""
                                    iconSource: row.model.image
                                    iconIsImage: row.model.hasImage ?? false
                                    critical: row.model.urgency === NotificationUrgency.Critical
                                    timeText: notifStack.n.relTime(row.model.stamp)
                                    count: row.info.groupSize
                                    expanded: row.groupOpen
                                    appMuted: notifStack.n.mutedApps.indexOf(row.model.appName) !== -1
                                    topRadius: row.info.sectionStart ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall
                                    onToggled: notifStack.toggleGroup(row.info.key)
                                    onDismissed: notifStack.n.dismissGroup(row.info.key)
                                    onMuteToggled: notifStack.n.toggleMute(row.model.appName)
                                    onOpenAppRequested: {
                                        notifStack.n.focusAppWindow(row.model.desktopEntry ?? "", row.model.appName, row.model.appIcon ?? "");
                                        panel.closeAll();
                                    }
                                    Connections {
                                        target: panel
                                        function onOpenChanged() {
                                            if (!panel.open)
                                                groupHeader.menuOpen = false;
                                        }
                                    }
                                }
                                // the children ride the header's swipe
                                Binding {
                                    target: notifStack
                                    property: "swipeKey"
                                    value: row.info.key
                                    when: groupHeader.swiping
                                }
                                Binding {
                                    target: notifStack
                                    property: "swipeOffset"
                                    value: groupHeader.swipeOffset
                                    when: groupHeader.swiping
                                }
                                Binding {
                                    target: notifStack
                                    property: "swipeProgress"
                                    value: groupHeader.swipeProgress
                                    when: groupHeader.swiping
                                }
                            }

                            Collapse {
                                width: parent.width
                                frameSpring: true
                                open: !row.hiddenInGroup

                                NotifCard {
                                    id: card
                                    appearTarget: row.built ? 1 : 0
                                    // hidden 3rd+ cards stay at full height inside the closed Collapse so opening
                                    // the group runs one 100 Hz Collapse spring instead of two fighting springs
                                    compact: row.grouped && !row.groupOpen && !row.hiddenInGroup
                                    joinedTop: row.grouped
                                    joinedBottom: row.grouped && !row.lastShownInGroup
                                    first: row.info.sectionStart
                                    last: row.grouped ? row.info.groupEndsSection : row.info.sectionEnd
                                    groupOffset: row.groupSwiped ? notifStack.swipeOffset : 0
                                    groupProgress: row.groupSwiped ? notifStack.swipeProgress : 0
                                    summary: row.model.summary
                                    body: row.model.body
                                    appName: row.model.appName
                                    desktopEntry: row.model.desktopEntry ?? ""
                                    appIcon: row.model.appIcon ?? ""
                                    url: row.model.url ?? ""
                                    iconSource: row.model.image
                                    iconIsImage: row.model.hasImage ?? false
                                    urgency: row.model.urgency
                                    progress: row.model.progress ?? -1
                                    appMuted: notifStack.n.mutedApps.indexOf(row.model.appName) !== -1
                                    timeText: notifStack.n.relTime(row.model.stamp)
                                    actions: notifStack.n.actionsFor(row.model.notifId)
                                    // a collapsed group's line opens the group (Android expands it on tap)
                                    onActivated: {
                                        if (card.compact)
                                            notifStack.toggleGroup(row.info.key);
                                        else
                                            notifStack.n.openNotification(row.model, row.index);
                                    }
                                    onActionInvoked: action => notifStack.n.invokeAction(action)
                                    onCloseRequested: notifStack.n.dismissNotification(row.model.notifId, row.index)
                                    onCopyRequested: notifStack.n.copyNotification(row.model.summary, row.model.body)
                                    onMuteToggled: notifStack.n.toggleMute(row.model.appName)
                                    onDismissAppRequested: notifStack.n.dismissApp(row.model.appName)
                                }
                            }
                        }
                    }
                }
            }

        }
    }
}
