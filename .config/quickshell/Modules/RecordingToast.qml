pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// The moment a recording (or the replay buffer) really starts: a solid M3E edge sweep runs along the screen
// edges from the top-right corner, and an ExpressiveToast pill blooms under the top-right bar with a spinning
// ShapeBadge, mode subtitle, and connected Stop/Save KeyCap group. Click or swipe to dismiss early.
PanelWindow {
    id: win

    property string kind: "rec"         // rec | replay
    property bool shown: false
    readonly property real sw: win.screen ? win.screen.width : win.width
    readonly property real sh: win.screen ? win.screen.height : win.height
    // over a fullscreen window there is no bar to keep clear of
    readonly property var ws: (screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor)?.activeWorkspace ?? null
    readonly property bool fullscreen: !!ws && ws.hasFullscreen

    function show(k) {
        kind = k;
        shown = true;
        sweep.restart();
        holdTimer.restart();
    }
    function hide() {
        holdTimer.stop();
        shown = false;
    }

    Connections {
        target: Capture
        function onRecordingBegan() { win.show("rec"); }
        function onReplayBegan() { win.show("replay"); }
    }
    Timer {
        id: holdTimer
        interval: 3000
        onTriggered: if (et.hovered) restart(); else win.hide()
    }

    screen: Quickshell.screens.find(s => s.name === Capture.mon.name) ?? Quickshell.screens[0]
    WlrLayershell.namespace: "quickshell:rectoast"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: "transparent"
    visible: et.visibleOnScreen || glow.opacity > 0.01
    mask: Region { item: win.shown ? et.surfaceItem : null }

    // ---------------------------------------------------------------- the edge sweep
    Item {
        id: glow
        anchors.fill: parent
        opacity: 0
        // how far the sweep has run from the top-right corner: top + right edge first, then bottom + left
        property real a: 0
        property real b: 0
        readonly property color tint: win.kind === "replay" ? Colors.tertiary : Colors.error

        SequentialAnimation {
            id: sweep
            ScriptAction { script: { glow.a = 0; glow.b = 0; } }
            NumberAnimation { target: glow; property: "opacity"; to: 1; duration: 120 }
            NumberAnimation { target: glow; property: "a"; to: 1; duration: 380; easing.type: Easing.OutCubic }
            NumberAnimation { target: glow; property: "b"; to: 1; duration: 380; easing.type: Easing.OutCubic }
            PauseAnimation { duration: 260 }
            NumberAnimation { target: glow; property: "opacity"; to: 0; duration: 900; easing.type: Easing.InOutSine }
        }

        // top, from the right (solid M3E edge frame)
        Rectangle {
            anchors.right: parent.right
            width: win.sw * glow.a
            height: 5
            color: Qt.alpha(glow.tint, 0.85)
        }
        // right, from the top
        Rectangle {
            anchors.right: parent.right
            width: 5
            height: win.sh * glow.a
            color: Qt.alpha(glow.tint, 0.85)
        }
        // bottom, from the right
        Rectangle {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: win.sw * glow.b
            height: 5
            color: Qt.alpha(glow.tint, 0.85)
        }
        // left, from the top
        Rectangle {
            width: 5
            height: win.sh * glow.b
            color: Qt.alpha(glow.tint, 0.85)
        }
    }

    // ---------------------------------------------------------------- the expressive toast pill
    ExpressiveToast {
        id: et
        x: win.sw - 24 - width
        y: win.fullscreen ? 24 : 8 + 48 + 16
        shown: win.shown
        compact: true
        pillHeight: 64
        badgeSize: 48
        maxCardWidth: 680
        riseFrom: -14
        icon: win.kind === "replay" ? "history" : "videocam"
        shapeRest: win.kind === "replay" ? "cookie9" : "boom"
        shapeActive: win.kind === "replay" ? "clover4" : "softBurst"
        badgeActive: win.shown
        shapeSpin: true
        badgeColor: win.kind === "replay" ? Colors.tertiary : Colors.error
        badgeIconColor: win.kind === "replay" ? Colors.on_tertiary : Colors.on_error
        title: win.kind === "replay" ? "Replay buffer on" : "Recording"
        subtitle: win.kind === "replay"
            ? "Keeping the last " + (Capture.replaySecs >= 60 ? Capture.replaySecs / 60 + " min" : Capture.replaySecs + " s")
            : Capture.recTarget === "window" ? "Window"
            : Capture.recTarget === "workspace" ? "Workspace"
            : Capture.recTarget === "region" ? "Region" : "Screen"
        onClicked: win.hide()
        onDismissed: win.hide()

        trailingContent: Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            height: 36
            width: keys.implicitWidth + 24
            radius: Motion.shapeFull
            color: win.kind === "replay" ? Colors.tertiary_container : Colors.error_container
            Behavior on color { ColorFade {} }

            Row {
                id: keys
                anchors.centerIn: parent
                spacing: 4
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    rightPadding: 4
                    role: "labelMedium"
                    emphasized: true
                    color: win.kind === "replay" ? Colors.on_tertiary_container : Colors.on_error_container
                    text: win.kind === "replay" ? "Save" : "Stop"
                }
                Repeater {
                    model: win.kind === "replay" ? ["Super", "Alt", "Shift", "Print"] : ["Super", "Alt", "R"]
                    delegate: KeyCap {
                        required property string modelData
                        anchors.verticalCenter: parent.verticalCenter
                        tint: win.kind === "replay" ? Colors.on_tertiary_container : Colors.on_error_container
                        text: modelData
                    }
                }
            }
        }
    }
}
