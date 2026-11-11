pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.Components
import qs.Services

// The break reminder. A card drops in at the top of the focused monitor when a long break is due (eye
// breaks only nudge the bar chip) and turns into the countdown once a break starts. Only a long break the
// user started dims the screen; one click lifts the dim. The dim does not show while the screen is locked.
Scope {
    id: root

    readonly property bool open: Wellbeing.due === "long" || Wellbeing.breaking || Wellbeing.finishedKind !== ""
    readonly property bool finished: Wellbeing.finishedKind !== "" && !Wellbeing.breaking && Wellbeing.due === ""
    readonly property string kind: Wellbeing.breaking ? Wellbeing.breakKind : (Wellbeing.due !== "" ? Wellbeing.due : Wellbeing.finishedKind)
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

    // ---- the dim, only for a long break the user started ----
    property bool dimDismissed: false
    readonly property bool dimShown: !Wellbeing.locked && !dimDismissed && Wellbeing.breaking && Wellbeing.breakKind === "long"
    // while the screen is dimmed for a running break the centre timer is the only one; the card steps aside
    readonly property bool centreShown: dimShown && Wellbeing.breaking
    Connections {
        target: Wellbeing
        function onBreakingChanged() { root.dimDismissed = false; }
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
        visible: card.shown || card.fade > 0.01
        color: "transparent"
        mask: Region { item: card }

        Item {
            id: card
            // it slides down from behind the top edge on a spatial spring (a small overshoot as it lands),
            // fades in quickly and settles from a slight squash; on the way out it rises back up and fades late
            readonly property bool shown: root.open && !root.centreShown
            property real t: shown ? 1 : 0
            Behavior on t { Spring { speed: "default" } }
            property real fade: shown ? 1 : 0
            Behavior on fade { NumberAnimation { duration: card.shown ? 160 : 260; easing.type: card.shown ? Easing.OutQuad : Easing.InQuad } }
            width: 420
            height: col.implicitHeight + 40
            x: 16
            y: 8 - (1 - t) * (height + 24)
            opacity: fade
            scale: 0.96 + 0.04 * Math.min(1, Math.max(0, t))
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
                            value: root.finished ? 1 : Wellbeing.breaking ? 1 - Wellbeing.breakLeft / Math.max(1, Wellbeing.breakTotal) : 1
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
                            shapeRest: root.finished ? "flower" : root.isLong ? "sunny" : "cookie9"
                            color: root.isLong ? Colors.tertiary : Colors.primary
                            Icon {
                                anchors.centerIn: parent
                                size: 18
                                name: root.finished ? "check" : root.isLong ? "coffee" : "visibility"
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
                            value: root.finished ? (root.isLong ? "Welcome back" : "Eyes rested") : Wellbeing.breaking ? (root.isLong ? "Break time" : "Look into the distance") : (root.isLong ? "Time for a break" : "Look away for 20 s")
                        }
                        StyledText {
                            Layout.fillWidth: true
                            visible: Wellbeing.breaking && !root.finished
                            role: "displayMedium"
                            emphasized: true
                            color: root.isLong ? Colors.tertiary : Colors.primary
                            text: root.fmt(Wellbeing.breakLeft)
                        }
                        SwapText {
                            Layout.fillWidth: true
                            role: "bodyMedium"
                            color: Colors.on_surface_variant
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            value: root.finished ? "Nicely done. " + root.hours(Wellbeing.todayTotal) + " on screen today." : Wellbeing.breaking ? (root.isLong ? "Stretch, walk around, drink some water." : "Look at something far away.") : (root.isLong ? "On screen since " + Qt.formatTime(new Date(Wellbeing.sessionStart), "HH:mm") + " (" + root.hours(Wellbeing.onScreenFor) + "). Stand up and stretch for 5 min." : root.hours(Wellbeing.todayTotal) + " on screen today.")
                        }
                    }
                }

                // the answer buttons; a running break only offers to end early
                Collapse {
                    open: !Wellbeing.breaking && !root.finished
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
                    open: Wellbeing.breaking && !root.finished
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
        // only catches the pointer while the dim is meant to be there; a fading or stuck window lets clicks through
        mask: Region { item: root.dimShown ? dim : null }

        Item {
            id: dim
            anchors.fill: parent
            property real t: root.dimShown ? 1 : 0
            // creeps in over a few seconds once the break runs, lifts gently
            Behavior on t {
                NumberAnimation {
                    duration: !root.dimShown ? (root.dimDismissed ? 600 : 2000) : 8000
                    easing.type: Easing.InOutQuad
                }
            }

            // edge vignette: the middle stays clear, the corners go dark
            Rectangle {
                anchors.fill: parent
                opacity: dim.t
                gradient: Gradient {
                    orientation: Gradient.Vertical
                    GradientStop { position: 0.0; color: Qt.alpha(Colors.scrim, 0.55) }
                    GradientStop { position: 0.35; color: Qt.alpha(Colors.scrim, 0.12) }
                    GradientStop { position: 0.65; color: Qt.alpha(Colors.scrim, 0.12) }
                    GradientStop { position: 1.0; color: Qt.alpha(Colors.scrim, 0.55) }
                }
            }
            // the break countdown: a big wavy ring on a surface disc, fading in on its own (not with the slow vignette)
            ColumnLayout {
                id: timer
                anchors.centerIn: parent
                z: 1
                spacing: 20
                opacity: root.centreShown ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { NumberAnimation { duration: root.centreShown ? 300 : 450; easing.type: Easing.OutCubic } }
                // enters from a little above, where the card went, and settles on a spring
                transform: Translate {
                    y: root.centreShown ? 0 : -40
                    Behavior on y { Spring { speed: "default" } }
                }

                Item {
                    id: discBox
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: 280
                    implicitHeight: 280
                    // grows in on a spring, then breathes slowly (about 6 breaths a minute) while the break runs
                    property real pop: root.centreShown ? 1 : 0.7
                    Behavior on pop { Spring { speed: "default" } }
                    property real breath: 0
                    SequentialAnimation on breath {
                        running: root.centreShown
                        loops: Animation.Infinite
                        NumberAnimation { to: 1; duration: 4500; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 0; duration: 5500; easing.type: Easing.InOutSine }
                    }
                    scale: pop * (1 + 0.025 * breath)
                    Elevation {
                        anchors.fill: disc
                        radius: disc.radius
                        level: 3
                    }
                    Rectangle {
                        id: disc
                        anchors.fill: parent
                        radius: width / 2
                        color: Colors.surface_container_high
                    }
                    // clicks on the timer don't count as "hide the dim"
                    MouseArea { anchors.fill: parent }
                    WavyRing {
                        anchors.fill: parent
                        anchors.margins: 18
                        thickness: 10
                        amplitude: 3
                        waves: 14
                        waving: true
                        idleDrift: 0.6
                        // the ring sweeps up to the real progress as the disc arrives
                        property real sweep: root.centreShown ? 1 : 0
                        Behavior on sweep { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }
                        value: sweep * (1 - Wellbeing.breakLeft / Math.max(1, Wellbeing.breakTotal))
                        activeColor: Colors.tertiary
                        trackColor: Colors.tertiary_container
                    }
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 0
                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            role: "displayLarge"
                            emphasized: true
                            color: Colors.on_surface
                            text: root.fmt(Wellbeing.breakLeft)
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            role: "titleSmall"
                            color: Colors.on_surface_variant
                            text: "Stretch, drink some water"
                        }
                    }
                }
                ConnectedButton {
                    Layout.alignment: Qt.AlignHCenter
                    height: 48
                    position: "only"
                    icon: "close"
                    showCheck: false
                    text: "End early"
                    onClicked: Wellbeing.endBreak()
                }
                // a quiet pill so the hint reads over any window
                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: hint.implicitWidth + 32
                    implicitHeight: 36
                    radius: height / 2
                    color: Colors.surface_container_high
                    Row {
                        id: hint
                        anchors.centerIn: parent
                        spacing: 8
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 18
                            name: "visibility_off"
                            color: Colors.on_surface_variant
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelLarge"
                            emphasized: true
                            color: Colors.on_surface
                            text: "Click anywhere else to hide this"
                        }
                    }
                }
            }
            // below the card in stacking order is not needed: the card's own window sits above this one
            MouseArea {
                anchors.fill: parent
                enabled: root.dimShown
                onClicked: root.dimDismissed = true
            }
        }
    }
}
