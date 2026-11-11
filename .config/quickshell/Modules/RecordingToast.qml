import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// The moment a recording (or the replay buffer) really starts: a red glow sweeps out along the screen
// edges from the top-right corner, and a pill pops in there as a turning mark that opens into
// "Recording" + the key that stops it, holds, and folds back into the mark before it leaves.
// Fixed full-screen window; only the pill takes the pointer (a click sends it away early).
PanelWindow {
    id: win

    property string kind: "rec"         // rec | replay
    property bool popped: false         // the mark is out
    property bool wide: false           // the pill is open
    readonly property real sw: win.screen ? win.screen.width : win.width
    readonly property real sh: win.screen ? win.screen.height : win.height
    // over a fullscreen window there is no bar to keep clear of
    readonly property var ws: (screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor)?.activeWorkspace ?? null
    readonly property bool fullscreen: !!ws && ws.hasFullscreen

    function show(k) {
        kind = k;
        wide = false;
        popped = true;
        sweep.restart();
        openTimer.restart();
        holdTimer.restart();
        closeTimer.stop();
    }
    function hide() {
        openTimer.stop();
        holdTimer.stop();
        wide = false;
        closeTimer.restart();
    }

    Connections {
        target: Capture
        function onRecordingBegan() { win.show("rec"); }
        function onReplayBegan() { win.show("replay"); }
    }
    Timer { id: openTimer; interval: 160; onTriggered: win.wide = true }
    Timer { id: holdTimer; interval: 2800; onTriggered: win.hide() }
    Timer { id: closeTimer; interval: 260; onTriggered: win.popped = false }

    screen: Quickshell.screens.find(s => s.name === Capture.mon.name) ?? Quickshell.screens[0]
    WlrLayershell.namespace: "quickshell:rectoast"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: "transparent"
    visible: popped || pill.opacity > 0.01 || glow.opacity > 0.01
    mask: Region { item: pill }

    // ---------------------------------------------------------------- the edge glow
    Item {
        id: glow
        anchors.fill: parent
        opacity: 0
        // how far the glow has run from the top-right corner: top + right edge first, then bottom + left
        property real a: 0
        property real b: 0
        readonly property real thick: 36
        readonly property color tint: Colors.error

        SequentialAnimation {
            id: sweep
            ScriptAction { script: { glow.a = 0; glow.b = 0; } }
            NumberAnimation { target: glow; property: "opacity"; to: 1; duration: 120 }
            NumberAnimation { target: glow; property: "a"; to: 1; duration: 380; easing.type: Easing.OutCubic }
            NumberAnimation { target: glow; property: "b"; to: 1; duration: 380; easing.type: Easing.OutCubic }
            PauseAnimation { duration: 260 }
            NumberAnimation { target: glow; property: "opacity"; to: 0; duration: 900; easing.type: Easing.InOutSine }
        }

        // top, from the right
        Rectangle {
            anchors.right: parent.right
            width: win.sw * glow.a
            height: glow.thick
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.alpha(glow.tint, 0.55) }
                GradientStop { position: 1; color: Qt.alpha(glow.tint, 0) }
            }
        }
        // right, from the top
        Rectangle {
            anchors.right: parent.right
            width: glow.thick
            height: win.sh * glow.a
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(glow.tint, 0) }
                GradientStop { position: 1; color: Qt.alpha(glow.tint, 0.55) }
            }
        }
        // bottom, from the right
        Rectangle {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: win.sw * glow.b
            height: glow.thick
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.alpha(glow.tint, 0) }
                GradientStop { position: 1; color: Qt.alpha(glow.tint, 0.55) }
            }
        }
        // left, from the top
        Rectangle {
            width: glow.thick
            height: win.sh * glow.b
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(glow.tint, 0.55) }
                GradientStop { position: 1; color: Qt.alpha(glow.tint, 0) }
            }
        }
    }

    // ---------------------------------------------------------------- the pill
    Elevation {
        x: pill.x
        y: pill.y
        width: pill.width
        height: pill.height
        radius: pill.radius
        level: 3
        transformOrigin: Item.Right
        scale: pill.scale
        opacity: pill.opacity
    }
    Rectangle {
        id: pill

        readonly property real pad: 8
        readonly property real full: pad + mark.width + 12 + body.implicitWidth + 16
        // the mark alone is a circle; opening springs the width out toward the left
        property real k: win.wide ? 1 : 0
        Behavior on k { Spring { speed: "default" } }

        x: win.sw - 24 - width
        y: win.fullscreen ? 24 : 8 + 48 + 16   // just under the bar
        height: 64
        width: height + Math.max(0, full - height) * Math.max(0, k)
        radius: Motion.shapeFull
        color: Colors.surface_container_high
        clip: true
        scale: win.popped ? 1 : 0.4
        opacity: win.popped ? 1 : 0
        transformOrigin: Item.Right
        Behavior on scale { Spring { speed: "fast" } }
        Behavior on opacity { Fade {} }

        TapHandler {
            gesturePolicy: TapHandler.WithinBounds
            onTapped: win.hide()
        }

        ShapeBadge {
            id: mark
            x: pill.pad
            anchors.verticalCenter: parent.verticalCenter
            width: 48
            height: 48
            calmRest: false
            shapeRest: "boom"
            shapeActive: "softBurst"
            active: win.wide
            color: Colors.error
            spinning: win.popped
            spinSpeed: 60
            Icon {
                anchors.centerIn: parent
                size: 22
                name: win.kind === "replay" ? "history" : "videocam"
                color: Colors.on_error
            }
        }

        Row {
            id: body
            x: mark.x + mark.width + 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 16
            opacity: Math.max(0, Math.min(1, pill.k * 1.4 - 0.4))

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0
                StyledText {
                    role: "titleSmall"
                    emphasized: true
                    color: Colors.on_surface
                    text: win.kind === "replay" ? "Replay buffer on" : "Recording"
                }
                StyledText {
                    role: "labelMedium"
                    color: Colors.on_surface_variant
                    text: win.kind === "replay" ? "Keeping the last " + (Capture.replaySecs >= 60 ? Capture.replaySecs / 60 + " min" : Capture.replaySecs + " s")
                        : Capture.recTarget === "window" ? "Window" : Capture.recTarget === "workspace" ? "Workspace" : Capture.recTarget === "region" ? "Region" : "Screen"
                }
            }
            // what stops it (or saves the buffer): a label and its keys as one connected group
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                height: 32
                width: keys.implicitWidth + 20
                radius: Motion.shapeLarge
                color: Colors.surface_container_highest
                Row {
                    id: keys
                    anchors.centerIn: parent
                    spacing: 4
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        rightPadding: 4
                        role: "labelMedium"
                        emphasized: true
                        color: Colors.on_surface_variant
                        text: win.kind === "replay" ? "Save" : "Stop"
                    }
                    Repeater {
                        model: win.kind === "replay" ? ["Super", "Alt", "Shift", "Print"] : ["Super", "Alt", "R"]
                        delegate: KeyCap {
                            required property string modelData
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData
                        }
                    }
                }
            }
        }
    }
}
