pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.Components
import qs.Services

// The break reminder. A card drops in at the top of the focused monitor when Wellbeing.due is set and
// turns into the countdown once the break starts (an eye break starts itself after a few seconds). A long
// break that stays unanswered for two minutes also dims the screen behind the card; one click dismisses
// the dim (snoozes the break), so it never traps the user. The dim does not show while the screen is locked.
Scope {
    id: root

    readonly property bool open: Wellbeing.due !== "" || Wellbeing.breaking
    readonly property string kind: Wellbeing.breaking ? Wellbeing.breakKind : Wellbeing.due
    readonly property bool isLong: kind === "long"
    // the monitor the card lands on is picked when it opens and stays put until it closes
    property var targetScreen: Quickshell.screens[0]
    onOpenChanged: {
        if (open) {
            const m = Hyprland.focusedMonitor;
            const s = m ? Quickshell.screens.find(x => x.name === m.name) : null;
            targetScreen = s || Quickshell.screens[0];
        }
    }

    function fmt(sec) {
        const s = Math.max(0, Math.ceil(sec));
        return s >= 60 ? Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") : s + " s";
    }
    function hours(sec) {
        const m = Math.round(sec / 60);
        return m >= 60 ? Math.floor(m / 60) + " h " + (m % 60) + " min" : m + " min";
    }

    // ---- escalation ----
    property bool dimArmed: false
    property bool dimDismissed: false
    readonly property bool dimShown: !Wellbeing.locked && !dimDismissed && (dimArmed && Wellbeing.due === "long" || Wellbeing.breaking && Wellbeing.breakKind === "long")
    Connections {
        target: Wellbeing
        function onDueChanged() { root.dimArmed = false; }
        function onBreakingChanged() { root.dimDismissed = false; }
    }
    Timer {
        interval: Wellbeing.fast ? 6000 : 120000
        running: Wellbeing.due === "long"
        onTriggered: root.dimArmed = true
    }
    // an eye break starts by itself unless the pointer is on the card
    Timer {
        interval: Wellbeing.fast ? 3000 : 8000
        running: Wellbeing.due === "eye" && !hover.hovered
        onTriggered: Wellbeing.startBreak("eye")
    }

    // ---- the card ----
    PanelWindow {
        id: win
        screen: root.targetScreen
        WlrLayershell.namespace: "quickshell:break_card"
        WlrLayershell.layer: WlrLayer.Overlay
        anchors.top: true
        exclusionMode: ExclusionMode.Ignore
        margins.top: 12
        // fixed size: the card springs inside it, the window never resizes
        implicitWidth: 420 + 32
        implicitHeight: 240
        visible: root.open || card.t > 0.01
        color: "transparent"
        mask: Region { item: card }

        Item {
            id: card
            // enter and exit on the shell's spring: it drops in, swells and fades up, and plays back out
            property real t: root.open ? 1 : 0
            Behavior on t { Spring { speed: "default" } }
            width: 420
            height: col.implicitHeight + 40
            x: 16
            y: 8 - (1 - Math.max(0, t)) * 28
            opacity: Math.max(0, Math.min(1, t * 1.6))
            scale: 0.92 + 0.08 * Math.max(0, Math.min(1.2, t))
            transformOrigin: Item.Top
            Behavior on height { Spring { speed: "fast" } }

            Elevation {
                anchors.fill: bg
                radius: bg.radius
                level: 3
            }
            Rectangle {
                id: bg
                anchors.fill: parent
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_high
            }
            // the card is a surface: pointer events stop here
            MouseArea { anchors.fill: parent; hoverEnabled: true }
            HoverHandler { id: hover }

            ColumnLayout {
                id: col
                x: 20
                y: 20
                width: parent.width - 40
                spacing: 0

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 16

                    Item {
                        implicitWidth: 72
                        implicitHeight: 72
                        WavyRing {
                            anchors.fill: parent
                            thickness: 5
                            amplitude: 2
                            waves: 10
                            waving: Wellbeing.breaking
                            idleDrift: 0.6
                            value: Wellbeing.breaking ? 1 - Wellbeing.breakLeft / Math.max(1, Wellbeing.breakTotal) : 1
                            activeColor: root.isLong ? Colors.tertiary : Colors.primary
                            trackColor: root.isLong ? Colors.tertiary_container : Colors.primary_container
                        }
                        ShapeBadge {
                            anchors.centerIn: parent
                            width: 38
                            height: 38
                            calmRest: false
                            spinning: Wellbeing.breaking
                            spinSpeed: 30
                            shapeRest: root.isLong ? "sunny" : "cookie9"
                            color: root.isLong ? Colors.tertiary : Colors.primary
                            Icon {
                                anchors.centerIn: parent
                                size: 18
                                name: root.isLong ? "coffee" : "visibility"
                                color: root.isLong ? Colors.on_tertiary : Colors.on_primary
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        SwapText {
                            Layout.fillWidth: true
                            role: "titleLarge"
                            emphasized: true
                            elide: Text.ElideRight
                            value: Wellbeing.breaking ? (root.isLong ? "Break time" : "Look into the distance") : (root.isLong ? "Time for a break" : "Look away for 20 s")
                        }
                        SwapText {
                            Layout.fillWidth: true
                            role: "bodyMedium"
                            color: Colors.on_surface_variant
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            value: Wellbeing.breaking ? root.fmt(Wellbeing.breakLeft) + " left" : (root.isLong ? "You've been on screen for " + root.hours(Wellbeing.sinceLong) + ". Stand up and stretch for 5 min." : "Focus on something far away. " + root.hours(Wellbeing.todayTotal) + " on screen today.")
                        }
                    }
                }

                // the answer buttons; a running break only offers to end early
                Collapse {
                    open: !Wellbeing.breaking
                    gap: 16
                    Row {
                        spacing: 2
                        ConnectedButton {
                            height: 40
                            position: "first"
                            tone: "primary"
                            icon: "timer"
                            showCheck: false
                            text: "Start break"
                            onClicked: Wellbeing.startBreak()
                        }
                        ConnectedButton {
                            height: 40
                            position: "middle"
                            icon: "schedule"
                            showCheck: false
                            text: "Snooze 5 min"
                            onClicked: Wellbeing.snooze(5)
                        }
                        ConnectedButton {
                            height: 40
                            position: "last"
                            icon: "skip_next"
                            showCheck: false
                            text: "Skip"
                            onClicked: Wellbeing.skip()
                        }
                    }
                }
                Collapse {
                    open: Wellbeing.breaking
                    gap: 16
                    Row {
                        ConnectedButton {
                            height: 40
                            position: "only"
                            icon: "close"
                            showCheck: false
                            text: "End early"
                            onClicked: Wellbeing.endBreak()
                        }
                    }
                }
            }
        }
    }

    // ---- the dim ----
    PanelWindow {
        screen: root.targetScreen
        WlrLayershell.namespace: "quickshell:break_dim"
        WlrLayershell.layer: WlrLayer.Overlay
        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true
        exclusionMode: ExclusionMode.Ignore
        visible: root.dimShown || dim.t > 0.01
        color: "transparent"

        Item {
            id: dim
            anchors.fill: parent
            property real t: root.dimShown ? 1 : 0
            Behavior on t { NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }

            Rectangle {
                anchors.fill: parent
                color: Colors.scrim
                opacity: 0.5 * dim.t
            }
            ColumnLayout {
                anchors.centerIn: parent
                spacing: 4
                opacity: dim.t
                visible: Wellbeing.breaking
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    role: "displayLarge"
                    emphasized: true
                    color: Colors.inverse_on_surface
                    text: root.fmt(Wellbeing.breakLeft)
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    role: "bodyLarge"
                    color: Colors.inverse_on_surface
                    text: "Click anywhere to hide this"
                }
            }
            // below the card in stacking order is not needed: the card's own window sits above this one
            MouseArea {
                anchors.fill: parent
                enabled: root.dimShown
                onClicked: {
                    if (Wellbeing.breaking)
                        root.dimDismissed = true;
                    else
                        Wellbeing.snooze(5);
                }
            }
        }
    }
}
