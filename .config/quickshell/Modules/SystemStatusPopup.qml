pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// System status: a hero shape that changes form with the machine's state, two wavy load dials
// (CPU, memory) that ripple harder as load climbs, a one-minute history graph and storage bars.
BarPopup {
    id: win

    WlrLayershell.namespace: "quickshell:system_status_popup"
    panelWidth: 440
    spacing: 12

    readonly property real cpu: SystemStats.cpuPercent
    readonly property real mem: SystemStats.memPercent
    readonly property bool cpuHot: SystemStats.cpuTemp >= 80
    readonly property bool cpuWarm: SystemStats.cpuTemp >= 70
    readonly property bool critical: cpuHot || mem >= 90 || cpu >= 90
    readonly property bool busy: critical || cpuWarm || mem >= 80 || cpu >= 80 || SystemStats.swapPercent >= 85
        || SystemStats.disks.some(d => d.percent >= 85)
    readonly property int statusLevel: critical ? 2 : busy ? 1 : 0

    // [container, content, accent] colors for a severity: 0 normal, 1 warning, 2 critical
    function severity(level, normal) {
        return level >= 2 ? [Colors.error_container, Colors.on_error_container, Colors.error]
             : level === 1 ? [Colors.tertiary_container, Colors.on_tertiary_container, Colors.tertiary]
             : normal;
    }
    function levelOf(percent) {
        return percent >= 90 ? 2 : percent >= 80 ? 1 : 0;
    }
    function uptimeText(sec) {
        const d = Math.floor(sec / 86400), h = Math.floor(sec % 86400 / 3600), m = Math.floor(sec % 3600 / 60);
        return (d ? d + "d " : "") + (d || h ? h + "h " : "") + m + "m";
    }
    function peakOf(arr) {
        let p = 0;
        if (arr)
            for (let i = 0; i < arr.length; i++)
                if (arr[i] > p)
                    p = arr[i];
        return Math.round(p);
    }

    readonly property color heroBg: statusLevel === 2 ? Colors.error_container
        : statusLevel === 1 ? Colors.tertiary_container : Colors.primary_container
    readonly property color heroFg: statusLevel === 2 ? Colors.on_error_container
        : statusLevel === 1 ? Colors.on_tertiary_container : Colors.on_primary_container
    readonly property color heroSubFg: Qt.alpha(heroFg, 0.8)
    readonly property color heroAccent: statusLevel === 2 ? Colors.error
        : statusLevel === 1 ? Colors.tertiary : Colors.primary
    readonly property color textOnHeroAccent: statusLevel === 2 ? Colors.on_error
        : statusLevel === 1 ? Colors.on_tertiary : Colors.on_primary

    // ---- hero: its shape follows the status (calm cookie, flower when busy, burst when critical) ----
    readonly property var statusShapes: ["cookie4", "flower", "boom"]
    property var heroShape: statusShapes[statusLevel]
    property var heroFrom: heroShape
    readonly property real heroMorph: heroSpring.value
    property real spin: 0
    onStatusLevelChanged: {
        heroFrom = heroShape;
        heroShape = statusShapes[statusLevel];
        heroSpring.jump(0);
        heroSpring.target = 1;
        pillPopSpring.jump(0.6);
        pillPopSpring.target = 1;
    }
    SpringValue {
        id: heroSpring
        target: 1
        stiffness: Motion.landingStiffness
        ratio: Motion.landingRatio
        epsilon: 0.001
    }
    SpringValue {
        id: pillPopSpring
        target: 1
        stiffness: 700
        ratio: 0.65
        epsilon: 0.002
    }
    FrameAnimation {
        running: win.isOpen
        onTriggered: win.spin = (win.spin + frameTime * (win.statusLevel === 2 ? 42 : 14)) % 360
    }

    // ---- entrance: the pieces pop in one after another ----
    property int stage: 0
    onIsOpenChanged: {
        SystemStats.detailUsers += isOpen ? 1 : -1;
        stage = 0;
        if (isOpen)
            stageTimer.restart();
    }
    Timer {
        id: stageTimer
        interval: 70
        repeat: true
        onTriggered: {
            win.stage += 1;
            if (win.stage >= 5)
                stop();
        }
    }

    IpcHandler {
        target: "systemstatus"
        function toggle(): void { win.toggle(); }
        function show(): void { win.show(); }
        function open(): void { win.show(); }
        function hide(): void { win.hide(); }
        function close(): void { win.hide(); }
    }

    // ---- severity-reactive hero banner ----
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: 92
        radius: Motion.shapeLargeIncreased
        color: win.heroBg
        Behavior on color { ColorFade {} }

        SpringValue {
            id: headSpring
            target: win.stage >= 1 ? 1 : 0
            stiffness: 380
            ratio: 0.8
            epsilon: 0.002
        }
        opacity: Math.max(0, Math.min(1, headSpring.value * 1.6))
        scale: 0.9 + 0.1 * headSpring.value

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            spacing: 14

            Item {
                Layout.preferredWidth: 64
                Layout.preferredHeight: 64
                MorphShape {
                    anchors.fill: parent
                    shape: win.heroShape
                    fromShape: win.heroFrom
                    morph: win.heroMorph
                    spin: win.spin
                    color: win.heroAccent
                    Behavior on color { ColorFade {} }
                }
                Icon {
                    anchors.centerIn: parent
                    name: "monitor_heart"
                    size: 28
                    color: win.textOnHeroAccent
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                StyledText {
                    role: "headlineSmall"
                    emphasized: true
                    preset: "editorial"
                    active: win.statusLevel > 0
                    color: win.heroFg
                    text: "System status"
                }
                StyledText {
                    Layout.fillWidth: true
                    role: "labelMedium"
                    color: win.heroSubFg
                    elide: Text.ElideRight
                    text: SystemStats.cpuModel + (SystemStats.uptimeSec > 0 ? " · up " + win.uptimeText(SystemStats.uptimeSec) : "")
                }
            }

            // solid status pill that pops on severity transitions
            Rectangle {
                id: statusPill
                implicitHeight: 34
                implicitWidth: statusLabel.implicitWidth + 24
                radius: height / 2
                color: win.heroAccent
                Behavior on color { ColorFade {} }
                scale: pillPopSpring.value
                StyledText {
                    id: statusLabel
                    anchors.centerIn: parent
                    role: "labelLarge"
                    emphasized: true
                    preset: win.critical ? "live" : "badge"
                    active: win.statusLevel > 0
                    color: win.textOnHeroAccent
                    text: win.critical ? "Critical" : win.busy ? "High load" : "Optimal"
                }
            }
        }
    }

    // ---- load dials ----
    RowLayout {
        Layout.fillWidth: true
        spacing: 12

        MetricDial {
            Layout.preferredWidth: 1
            Layout.fillHeight: true
            SpringValue {
                id: cpuCardSpring
                target: win.stage >= 2 ? 1 : 0
                stiffness: 380
                ratio: 0.8
                epsilon: 0.002
            }
            opacity: Math.max(0, Math.min(1, cpuCardSpring.value * 1.6))
            scale: 0.88 + 0.12 * cpuCardSpring.value
            severityColors: win.severity
            waving: win.isOpen
            icon: "memory"
            title: "Processor"
            subtitle: SystemStats.cpuFreqMhz > 0 ? (SystemStats.cpuFreqMhz / 1000).toFixed(2) + " GHz average" : "CPU load"
            percent: win.cpu
            level: win.levelOf(win.cpu)
            details: [
                ["Temp", SystemStats.cpuTemp > 0 ? Math.round(SystemStats.cpuTemp) + " °C" : "—", win.cpuHot ? 2 : win.cpuWarm ? 1 : 0],
                ["Power", SystemStats.cpuPowerW >= 0 ? SystemStats.cpuPowerW.toFixed(1) + " W" : "—", 0]
            ]
        }
        MetricDial {
            Layout.preferredWidth: 1
            Layout.fillHeight: true
            SpringValue {
                id: memCardSpring
                target: win.stage >= 3 ? 1 : 0
                stiffness: 380
                ratio: 0.8
                epsilon: 0.002
            }
            opacity: Math.max(0, Math.min(1, memCardSpring.value * 1.6))
            scale: 0.88 + 0.12 * memCardSpring.value
            severityColors: win.severity
            waving: win.isOpen
            icon: "memory_alt"
            title: "Memory"
            subtitle: SystemStats.gb(SystemStats.memUsedKb) + " of " + SystemStats.gb(SystemStats.memTotalKb) + " GB"
            percent: win.mem
            level: win.levelOf(win.mem)
            details: [
                ["Free", SystemStats.gb(SystemStats.memAvailKb) + " GB", 0],
                ["Cache", SystemStats.gb(SystemStats.memCacheKb) + " GB", 0],
                ["Swap", SystemStats.gb(SystemStats.swapUsedKb) + " GB", SystemStats.swapPercent >= 85 ? 1 : 0]
            ]
        }
    }

    // ---- last minute ----
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: histCol.implicitHeight + 28
        radius: Motion.shapeLargeIncreased
        color: Colors.surface_container_highest
        SpringValue {
            id: histSpring
            target: win.stage >= 4 ? 1 : 0
            stiffness: 380
            ratio: 0.8
            epsilon: 0.002
        }
        opacity: Math.max(0, Math.min(1, histSpring.value * 1.6))
        scale: 0.92 + 0.08 * histSpring.value

        ColumnLayout {
            id: histCol
            x: 14
            y: 14
            width: parent.width - 28
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 6
                StyledText {
                    Layout.fillWidth: true
                    role: "titleMedium"
                    emphasized: true
                    preset: "editorial"
                    text: "Last minute"
                }
                Rectangle {
                    implicitHeight: 24
                    implicitWidth: cpuPillRow.implicitWidth + 16
                    radius: height / 2
                    color: Colors.primary_container
                    Row {
                        id: cpuPillRow
                        anchors.centerIn: parent
                        spacing: 5
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: Motion.shapeFull; color: Colors.primary }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelSmall"
                            emphasized: true
                            preset: "badge"
                            color: Colors.on_primary_container
                            text: "CPU " + Math.round(win.cpu) + "% · pk " + win.peakOf(SystemStats.cpuHistory) + "%"
                        }
                    }
                }
                Rectangle {
                    implicitHeight: 24
                    implicitWidth: memPillRow.implicitWidth + 16
                    radius: height / 2
                    color: Colors.tertiary_container
                    Row {
                        id: memPillRow
                        anchors.centerIn: parent
                        spacing: 5
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: Motion.shapeFull; color: Colors.tertiary }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelSmall"
                            emphasized: true
                            preset: "badge"
                            color: Colors.on_tertiary_container
                            text: "Mem " + Math.round(win.mem) + "%"
                        }
                    }
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 92
                radius: Motion.shapeLarge
                color: Colors.surface
                Sparkline {
                    anchors.fill: parent
                    anchors.margins: 4
                    series: SystemStats.cpuHistory
                    series2: SystemStats.memHistory
                    count: SystemStats.historyLength
                }
            }
        }
    }

    // ---- storage ----
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: diskCol.implicitHeight + 28
        radius: Motion.shapeLargeIncreased
        color: Colors.surface_container_highest
        SpringValue {
            id: diskSpring
            target: win.stage >= 5 ? 1 : 0
            stiffness: 380
            ratio: 0.8
            epsilon: 0.002
        }
        opacity: Math.max(0, Math.min(1, diskSpring.value * 1.6))
        scale: 0.92 + 0.08 * diskSpring.value

        ColumnLayout {
            id: diskCol
            x: 14
            y: 14
            width: parent.width - 28
            spacing: 12

            RowLayout {
                spacing: 10
                ShapeBadge {
                    Layout.preferredWidth: 42
                    Layout.preferredHeight: 42
                    shapeRest: "clover4"
                    calmRest: false
                    color: Colors.tertiary_container
                    Icon { anchors.centerIn: parent; name: "hard_drive"; size: 20; color: Colors.on_tertiary_container }
                }
                StyledText { Layout.fillWidth: true; role: "titleMedium"; emphasized: true; preset: "editorial"; text: "Storage" }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2

                Repeater {
                    model: SystemStats.disks
                    delegate: SegmentedItem {
                        id: disk
                        required property var modelData
                        required property int index
                        readonly property int level: win.levelOf(modelData.percent)
                        readonly property var tone: win.severity(level, [Colors.secondary_container, Colors.on_secondary_container, Colors.primary])

                        first: index === 0
                        last: index === SystemStats.disks.length - 1
                        hovered: diskHover.hovered
                        Layout.fillWidth: true
                        implicitHeight: diskRow.implicitHeight + 20
                        color: Colors.surface
                        HoverHandler { id: diskHover }

                        ColumnLayout {
                            id: diskRow
                            anchors {
                                left: parent.left
                                right: parent.right
                                verticalCenter: parent.verticalCenter
                                leftMargin: 12
                                rightMargin: 12
                            }
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                StyledText {
                                    Layout.fillWidth: true
                                    role: "labelLarge"
                                    emphasized: true
                                    text: disk.modelData.mount === "/" ? "System" : disk.modelData.mount === "/home" ? "Home" : disk.modelData.mount.split("/").pop()
                                }
                                StyledText {
                                    role: "bodySmall"
                                    color: Colors.on_surface_variant
                                    text: SystemStats.gb(disk.modelData.availKb) + " of " + SystemStats.gb(disk.modelData.sizeKb) + " GB free"
                                }
                                Rectangle {
                                    implicitHeight: 22
                                    Layout.preferredWidth: pctRow.implicitWidth + 14
                                    radius: height / 2
                                    color: disk.tone[0]
                                    Row {
                                        id: pctRow
                                        anchors.centerIn: parent
                                        RollingDigits {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "labelSmall"
                                            preset: "badge"
                                            active: disk.level > 0
                                            color: disk.tone[1]
                                            text: String(Math.round(disk.modelData.percent))
                                        }
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "labelSmall"
                                            emphasized: true
                                            preset: "badge"
                                            active: disk.level > 0
                                            color: disk.tone[1]
                                            text: "%"
                                        }
                                    }
                                }
                            }
                            LinearProgress {
                                Layout.fillWidth: true
                                value: disk.modelData.percent / 100
                                activeColor: disk.tone[2]
                            }
                        }
                    }
                }
            }
        }
    }
}
