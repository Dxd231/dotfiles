import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// "Anki cards ready": a learning step came due while the review overlay was closed (AnkiReview.toastShown; it
// waits while something plays, a manga is open or a window is fullscreen). A pill under the bar's right end pops in
// as the cards mark, opens into the count + Later / Resume (Super+N works too), and folds away when answered.
// Left alone for a while it leaves on its own, which counts as Later. Fixed full-screen window; only the pill
// takes the pointer.
PanelWindow {
    id: win

    // false while Lazy is still building this view (shell.qml), so it sees the open as a change
    property bool armed: true
    readonly property bool shown: AnkiReview.toastShown && armed
    property bool popped: false         // the mark is out
    property bool wide: false           // the pill is open
    readonly property real sw: win.screen ? win.screen.width : win.width

    onShownChanged: {
        if (shown) {
            // the screen being looked at, taken once per showing (moving a mapped window would remap it)
            win.screen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0];
            closeTimer.stop();
            popped = true;
            openTimer.restart();
            idleTimer.restart();
        } else {
            openTimer.stop();
            idleTimer.stop();
            wide = false;
            closeTimer.restart();
        }
    }
    Timer { id: openTimer; interval: 160; onTriggered: win.wide = true }
    Timer { id: closeTimer; interval: 260; onTriggered: win.popped = false }
    // nobody answered: step aside until the snooze runs out (the bar chip keeps the badge)
    Timer {
        id: idleTimer
        interval: 20000
        running: false
        onTriggered: if (!hover.hovered) AnkiReview.later(); else restart()
    }

    WlrLayershell.namespace: "quickshell:ankitoast"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: "transparent"
    visible: popped || pill.opacity > 0.01
    mask: Region { item: pill }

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
        SpringValue {
            id: k
            target: win.wide ? 1 : 0
            stiffness: 380
            ratio: 0.8
        }
        SpringValue {
            id: pop
            target: win.popped ? 1 : 0.4
            stiffness: 800
            ratio: 0.6
        }

        x: win.sw - 24 - width
        y: 8 + 48 + 16   // just under the bar
        height: 64
        width: height + Math.max(0, full - height) * Math.max(0, k.value)
        radius: Motion.shapeFull
        color: Colors.surface_container_high
        clip: true
        scale: pop.value
        opacity: win.popped ? 1 : 0
        transformOrigin: Item.Right
        Behavior on opacity { Fade {} }

        HoverHandler { id: hover }

        ShapeBadge {
            id: mark
            x: pill.pad
            anchors.verticalCenter: parent.verticalCenter
            width: 48
            height: 48
            shapeRest: "cookie9"
            shapeActive: "star4"
            active: win.wide
            color: Colors.primary_container
            Icon {
                anchors.centerIn: parent
                size: 22
                name: "style"
                color: Colors.on_primary_container
            }
        }

        Row {
            id: body
            x: mark.x + mark.width + 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 16
            opacity: Math.max(0, Math.min(1, k.value * 1.4 - 0.4))

            Column {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0
                SwapText {
                    role: "titleSmall"
                    emphasized: true
                    color: Colors.on_surface
                    value: AnkiReview.learnDue + (AnkiReview.learnDue === 1 ? " Anki card ready" : " Anki cards ready")
                }
                StyledText {
                    role: "labelMedium"
                    color: Colors.on_surface_variant
                    text: "A learning step is due"
                }
            }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 8
                Button {
                    anchors.verticalCenter: parent.verticalCenter
                    size: "xs"
                    style: "tonal"
                    text: "Later"
                    onClicked: AnkiReview.later()
                }
                Button {
                    anchors.verticalCenter: parent.verticalCenter
                    size: "xs"
                    style: "filled"
                    icon: "play_arrow"
                    text: "Resume"
                    onClicked: AnkiReview.resume()
                }
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "Super" }
                    KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "N" }
                }
            }
        }
    }
}
