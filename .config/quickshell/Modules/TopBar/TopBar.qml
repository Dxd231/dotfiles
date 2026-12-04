pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Split M3 Expressive floating-island top bar (rebuilt from scratch).
// Layout: Leading Island (Notif, Workspaces, Media) | Center Hero Island (Clock, Date, Focus) |
// Ephemeral Live Activity Island | Trailing Island (Trackers, Stats, Toggles, Tray) + Detached Power FAB.
// Transparent gaps between islands are click-through via multi-Region input masking.
PanelWindow {
    id: bar

    property var player: null
    property var notifications: null
    property var controlCenter: null
    property var calendarPopup: null
    property var focusPopup: null
    property var alarmPopup: null
    property var volumePopup: null
    property var albumPopup: null
    property var tasksPopup: null
    property var tasksQuickMenu: null
    property var hydrationPopup: null
    property var immersionPopup: null
    property var ankiPopup: null
    property var systemStatusPopup: null
    property var powerMenu: null
    property var quickActions: null

    // Popup anchor aliases required by shell.qml
    readonly property Item clockTimeAnchor: clock.timeAnchor
    readonly property Item clockDateAnchor: clock.dateAnchor
    readonly property Item clockFocusAnchor: clock.focusAnchor
    readonly property alias mediaChip: media
    readonly property alias tasksChip: tasks
    readonly property alias hydrationChip: hydration
    readonly property alias immersionChip: immersion
    readonly property alias ankiChip: anki
    readonly property alias statsChip: stats
    readonly property alias volumeModule: volume

    readonly property int edgeMargin: 8
    readonly property int islandGap: 8
    readonly property int islandHeight: 46

    // Collision-free horizontal layout bounds (pure DAG, zero binding loops):
    // centerIsland stays true-centered when room permits, and smoothly yields away from liveIsland / leadingIsland
    // in lockstep with their 100 Hz SpringValue widths; TopBarMedia trims its title width if both sides crowd.
    readonly property real liveFootprint: liveIsland.width + Math.min(islandGap, liveIsland.width)
    readonly property real rightBound: trailingIsland.x - islandGap - liveFootprint
    readonly property real leftBound: leadingIsland.x + leadingIsland.width + islandGap
    readonly property real _leadingFixedW: leadingIsland.pad * 2 + notifChip.width + wsChip.width + leadingIsland.spacing * 2
    readonly property real _mediaAvailW: rightBound - centerIsland.width - islandGap - (edgeMargin + _leadingFixedW)
    readonly property real mediaMaxTitleWidth: Math.max(40, Math.min(200, _mediaAvailW - 53))

    WlrLayershell.namespace: "quickshell:thebar"
    visible: !Tv.gameWs
    WlrLayershell.layer: WlrLayer.Top
    anchors { top: true; left: true; right: true }
    // 8 px top margin + 46 px island + 56 px transparent click-through headroom for shadows and below: true tooltips
    implicitHeight: edgeMargin + islandHeight + 56
    exclusiveZone: edgeMargin + islandHeight
    color: "transparent"

    // Only the visible islands and detached Power FAB accept pointer input; gaps pass through cleanly
    mask: Region {
        item: centerIsland
        Region { item: leadingIsland }
        Region { item: liveIsland }
        Region { item: trailingIsland }
        Region { item: powerFab }
    }

    IdleInhibitor {
        window: bar
        enabled: IdleInhibit.active
    }

    // ---- Leading Island: Control Center Bell · Kanji Workspaces · Media ----
    TopBarIsland {
        id: leadingIsland
        x: bar.edgeMargin
        y: bar.edgeMargin
        islandHeight: bar.islandHeight
        spacing: 6

        TopBarNotif {
            id: notifChip
            notifications: bar.notifications
        }

        TopBarWorkspaces {
            id: wsChip
        }

        TopBarMedia {
            id: media
            player: bar.player
            albumPopup: bar.albumPopup
            maxTitleWidth: bar.mediaMaxTitleWidth
        }
    }

    // ---- Center Hero Island: Connected ButtonGroup (Time/Alarm · Date · Focus) ----
    TopBarIsland {
        id: centerIsland
        x: {
            const ideal = Math.round((bar.width - width) / 2);
            const maxX = Math.max(bar.leftBound, bar.rightBound - width);
            return Math.max(bar.leftBound, Math.min(maxX, ideal));
        }
        y: bar.edgeMargin
        islandHeight: bar.islandHeight
        spacing: 0

        TopBarClock {
            id: clock
            calendarPopup: bar.calendarPopup
            focusPopup: bar.focusPopup
            alarmPopup: bar.alarmPopup
        }
    }

    // ---- Ephemeral Live Activity Island (Live Updates: Recording · Replay · Claude · Downloads · LocalSend · Pomodoro · Alarm) ----
    TopBarIsland {
        id: liveIsland
        anchors.right: trailingIsland.left
        anchors.rightMargin: 8
        y: bar.edgeMargin
        islandHeight: bar.islandHeight
        spacing: 0

        TopBarLive {
            focusPopup: bar.focusPopup
            alarmPopup: bar.alarmPopup
        }
    }

    // ---- Trailing Island: Trackers · Stats · Toggles · Tray ----
    TopBarIsland {
        id: trailingIsland
        anchors.right: powerFab.left
        anchors.rightMargin: 8
        y: bar.edgeMargin
        islandHeight: bar.islandHeight
        spacing: 8

        ButtonGroup {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            expandedRatio: 0.12

            TopBarTasks {
                id: tasks
                popup: bar.tasksPopup
                quickMenu: bar.tasksQuickMenu
            }
            TopBarHydration {
                id: hydration
                popup: bar.hydrationPopup
            }
            TopBarImmersion {
                id: immersion
                popup: bar.immersionPopup
            }
            TopBarAnki {
                id: anki
                popup: bar.ankiPopup
            }
        }

        TopBarStats {
            id: stats
            anchors.verticalCenter: parent.verticalCenter
            popup: bar.systemStatusPopup
        }

        ButtonGroup {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            expandedRatio: 0.14

            TopBarVolume {
                id: volume
                popup: bar.volumePopup
            }
            TopBarAwake {}
        }

        TopBarTray {
            anchors.verticalCenter: parent.verticalCenter
            barWindow: bar
        }
    }

    // ---- Detached M3E Power Toggle FAB ----
    TopBarPowerFab {
        id: powerFab
        anchors.right: parent.right
        anchors.rightMargin: bar.edgeMargin
        y: bar.edgeMargin
        powerMenu: bar.powerMenu
        quickActions: bar.quickActions
    }

    // ---- Daily Milestone ShapeBurst Overlay (0% CPU at rest, click-through, visibility-gated) ----
    readonly property bool barSeen: bar.visible && !Tv.up && !Session.blocked
        && !(Hyprland.focusedMonitor?.activeWorkspace?.hasFullscreen ?? false)
    property bool _celebrationReady: false
    property int _prevTasksPending: -1
    property int _prevPomodoroDone: -1

    function celebrateItem(item, playSound) {
        let ox = bar.width / 2;
        let oy = bar.edgeMargin + bar.islandHeight - 6;
        if (item && item.visible && item.width > 0) {
            const pt = item.mapToItem(bar.contentItem, item.width / 2, item.height - 6);
            ox = pt.x;
            oy = pt.y;
        }
        const pad = milestoneBurst.spreadX + 16;
        ox = Math.max(pad, Math.min(Math.max(pad, bar.width - pad), ox));
        milestoneBurst.burst(ox, oy, playSound === undefined ? true : !!playSound);
    }

    function celebrateChip(chip, playSound) {
        switch (chip) {
        case "anki":
            celebrateItem(anki, playSound);
            break;
        case "immersion":
            celebrateItem(immersion, playSound);
            break;
        case "tasks":
            celebrateItem(tasks, playSound);
            break;
        case "hydration":
            celebrateItem(hydration, playSound);
            break;
        case "focus":
            celebrateItem(clock.focusAnchor, playSound);
            break;
        default:
            celebrateItem(centerIsland, playSound);
            break;
        }
    }

    PanelWindow {
        id: burstWin
        screen: bar.screen
        WlrLayershell.namespace: "quickshell:shape_burst"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        anchors { top: true; left: true; right: true }
        implicitHeight: bar.edgeMargin + bar.islandHeight + 120
        exclusiveZone: -1
        color: "transparent"
        mask: Region {}
        visible: milestoneBurst.active

        ShapeBurst {
            id: milestoneBurst
            anchors.fill: parent
            seen: bar.barSeen
            spreadX: 74
            spreadY: 30
            directionY: 1
        }
    }

    Timer {
        interval: 2500
        running: true
        repeat: false
        onTriggered: {
            bar._prevTasksPending = Tasks.pendingCount;
            bar._prevPomodoroDone = Pomodoro.completedFocus;
            bar._celebrationReady = true;
        }
    }

    Connections {
        target: Anki
        function onGoalReached() {
            bar.celebrateItem(anki, true);
        }
    }

    Connections {
        target: Immersion
        function onGoalReached() {
            bar.celebrateItem(immersion, true);
        }
    }

    Connections {
        target: Hydration
        function onGoalReached() {
            bar.celebrateItem(hydration, true);
        }
    }

    Connections {
        target: Tasks
        function onPendingCountChanged() {
            const now = Tasks.pendingCount;
            const was = bar._prevTasksPending;
            bar._prevTasksPending = now;
            if (bar._celebrationReady && was > 0 && now === 0 && Tasks.dueCount > 0)
                bar.celebrateItem(tasks, true);
        }
    }

    Connections {
        target: Pomodoro
        function onCompletedFocusChanged() {
            const now = Pomodoro.completedFocus;
            const was = bar._prevPomodoroDone;
            bar._prevPomodoroDone = now;
            if (bar._celebrationReady && was >= 0 && now > was)
                bar.celebrateItem(clock.focusAnchor, true);
        }
    }

    IpcHandler {
        target: "topbar"
        function celebrate(chip: string): void {
            bar.celebrateChip(chip || "anki", true);
        }
    }
}
