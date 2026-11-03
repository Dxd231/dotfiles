pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Screen time and breaks: today's total with the next break, the apps it went to, the last seven
// days, and the switches for the reminders. Everything comes from the Wellbeing singleton.
BarPopup {
    id: win

    // same layer namespace as the calendar so Hyprland's existing layer rule styles it too
    WlrLayershell.namespace: "quickshell:calendar_popup"
    panelWidth: 360
    spacing: 16

    readonly property string todayKey: Wellbeing.today
    // recomputed when the service says the day data moved (every few seconds), not every second
    property var week: []
    property var apps: []
    function refresh() {
        week = Wellbeing.recent(7);
        apps = Wellbeing.topApps(todayKey).slice(0, 5);
    }
    Connections {
        target: Wellbeing
        function onDaysChanged() { if (win.isOpen) win.refresh(); }
    }
    onIsOpenChanged: if (isOpen) refresh()

    function clock(sec) {
        if (sec < 60)
            return "< 1 min";
        const m = Math.round(sec / 60);
        return m >= 60 ? Math.floor(m / 60) + " h " + (m % 60) + " min" : m + " min";
    }
    function until(sec) {
        return Wellbeing.fast ? sec + " s" : Math.max(1, Math.ceil(sec / 60)) + " min";
    }
    function appName(id) {
        if (id === "video")
            return "Video";
        if (id === "desktop")
            return "Desktop";
        const e = DesktopEntries.heuristicLookup(id);
        return e ? e.name : id;
    }
    function appIcon(id) {
        const e = id ? DesktopEntries.heuristicLookup(id) : null;
        return e && e.icon ? Quickshell.iconPath(e.icon, true) : "";
    }

    IpcHandler {
        target: "wellbeingpanel"
        function toggle(): void { win.toggle(); }
        function open(): void { win.show(); }
        function close(): void { win.hide(); }
    }

    // ---- hero: total time and the next break ----
    RowLayout {
        Layout.fillWidth: true
        spacing: 16
        Appear { visible: false; shown: win.isOpen; delay: 0 }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 0
            StyledText {
                role: "labelLarge"
                color: Colors.on_surface_variant
                text: "Screen time today"
            }
            RollingDigits {
                pixelSize: 40
                weight: Font.Bold
                color: Colors.on_surface
                text: {
                    const m = Math.floor(Wellbeing.todayTotal / 60);
                    return m >= 60 ? Math.floor(m / 60) + "h " + String(m % 60).padStart(2, "0") + "m" : m + "m";
                }
            }
            SwapText {
                Layout.topMargin: 4
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                role: "bodyMedium"
                color: Colors.on_surface_variant
                value: !Wellbeing.enabled ? "Reminders are off" : Wellbeing.quiet ? "Reminders paused" : Wellbeing.held ? "Next break waits for the video" : "Eye break in " + win.until(Wellbeing.untilEye) + " · long in " + win.until(Wellbeing.untilLong)
            }
        }
        WavyRing {
            implicitWidth: 80
            implicitHeight: 80
            thickness: 6
            amplitude: 2
            waves: 10
            idleDrift: Wellbeing.quiet ? 0 : 0.6
            value: Wellbeing.quiet ? 0 : Wellbeing.progress
            activeColor: Wellbeing.due !== "" ? Colors.tertiary : Colors.primary
            trackColor: Colors.secondary_container
            Icon {
                anchors.centerIn: parent
                size: 26
                name: Wellbeing.quiet ? "bedtime" : "visibility"
                color: Colors.on_surface_variant
            }
        }
    }

    // ---- apps ----
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 2
        Appear { visible: false; shown: win.isOpen; delay: 60 }

        StyledText {
            Layout.bottomMargin: 6
            role: "labelLarge"
            color: Colors.on_surface_variant
            text: "Where it went"
        }
        StyledText {
            visible: win.apps.length === 0
            role: "bodyMedium"
            color: Colors.on_surface_variant
            text: "Nothing counted yet today."
        }
        // a count, not the array: refresh() hands over a new array every few seconds, and an array model
        // would rebuild every row (the bars twitched); with a count the rows stay and their values move
        Repeater {
            model: win.apps.length
            delegate: Rectangle {
                id: row
                required property int index
                readonly property var modelData: win.apps[index] || ["", 0]
                readonly property bool first: index === 0
                readonly property bool last: index === win.apps.length - 1
                Layout.fillWidth: true
                implicitHeight: 52
                color: Colors.surface_container_high
                topLeftRadius: first ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall
                topRightRadius: topLeftRadius
                bottomLeftRadius: last ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall
                bottomRightRadius: bottomLeftRadius

                Image {
                    id: glyph
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: 24
                    height: 24
                    sourceSize: Qt.size(48, 48)
                    source: win.appIcon(row.modelData[0])
                    visible: source != ""
                }
                Icon {
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !glyph.visible
                    size: 24
                    name: row.modelData[0] === "video" ? "headphones" : "monitor"
                    color: Colors.on_surface_variant
                }
                StyledText {
                    x: 50
                    y: 8
                    width: parent.width - 50 - 90
                    role: "bodyLarge"
                    emphasized: true
                    elide: Text.ElideRight
                    text: win.appName(row.modelData[0])
                }
                StyledText {
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    y: 8
                    role: "bodyMedium"
                    color: Colors.on_surface_variant
                    text: win.clock(row.modelData[1])
                }
                // share of the biggest app
                Rectangle {
                    x: 50
                    y: parent.height - 14
                    height: 4
                    radius: 2
                    color: Colors.primary
                    width: Math.max(4, (parent.width - 64) * row.modelData[1] / Math.max(1, win.apps[0][1]))
                    Behavior on width { Spring {} }
                }
            }
        }
    }

    // ---- last seven days ----
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 8
        Appear { visible: false; shown: win.isOpen; delay: 120 }

        StyledText {
            role: "labelLarge"
            color: Colors.on_surface_variant
            text: "Last 7 days"
        }
        RowLayout {
            id: weekRow
            Layout.fillWidth: true
            spacing: 6
            readonly property real peak: Math.max(3600, ...win.week.map(d => d.total))
            Repeater {
                model: win.week.length
                delegate: ColumnLayout {
                    id: col
                    required property int index
                    readonly property var modelData: win.week[index] || ({ total: 0, date: new Date() })
                    readonly property bool isToday: index === win.week.length - 1
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    spacing: 4
                    // a full-height track so an empty week still reads as a chart
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 64
                        radius: Motion.shapeSmall
                        color: Colors.surface_container_high
                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: Math.max(8, parent.height * Math.min(1, col.modelData.total / weekRow.peak))
                            Behavior on height { Spring {} }
                            radius: Motion.shapeSmall
                            color: col.isToday ? Colors.primary : Colors.secondary
                        }
                    }
                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        role: "labelSmall"
                        emphasized: col.isToday
                        color: col.isToday ? Colors.on_surface : Colors.on_surface_variant
                        text: Qt.formatDate(col.modelData.date, "ddd").slice(0, 2)
                    }
                }
            }
        }
        Row {
            spacing: 6
            InfoPill {
                text: Wellbeing.dayOf(win.todayKey).breaks + (Wellbeing.dayOf(win.todayKey).breaks === 1 ? " break taken" : " breaks taken")
            }
            InfoPill {
                text: Wellbeing.dayOf(win.todayKey).skipped + " skipped"
            }
        }
    }

    // ---- controls ----
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 12
        Appear { visible: false; shown: win.isOpen; delay: 180 }

        RowLayout {
            Layout.fillWidth: true
            StyledText {
                Layout.fillWidth: true
                role: "bodyLarge"
                text: "Break reminders"
            }
            Switch {
                checked: Wellbeing.enabled
                onToggled: Wellbeing.setEnabled(!Wellbeing.enabled)
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 2
            ConnectedButton {
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                position: "first"
                tone: "primary"
                icon: "coffee"
                showCheck: false
                text: "Break now"
                onClicked: {
                    win.hide();
                    Wellbeing.startBreak("eye");
                }
            }
            ConnectedButton {
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                position: "last"
                icon: Wellbeing.quiet && Wellbeing.enabled ? "timer" : "bedtime"
                showCheck: false
                text: Wellbeing.quiet && Wellbeing.enabled ? "Resume" : "Pause 1 h"
                enabled: Wellbeing.enabled
                onClicked: {
                    if (Wellbeing.quiet)
                        Wellbeing.resume();
                    else
                        Wellbeing.pauseFor(60);
                }
            }
        }
    }
}
