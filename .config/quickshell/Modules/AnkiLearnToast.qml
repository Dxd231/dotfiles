pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// "Anki cards ready": a learning step came due while the review overlay was closed (AnkiReview.toastShown; it
// waits while something plays, a manga is open or a window is fullscreen). Built on ExpressiveToast under the
// bar's right end with Later / Resume actions, Super+N keycaps, swipe-to-dismiss (counts as Later), and UiCues.
PanelWindow {
    id: win

    // false while Lazy is still building this view (shell.qml), so it sees the open as a change
    property bool armed: true
    readonly property bool shown: AnkiReview.toastShown && armed && !Tv.up
    readonly property real sw: win.screen ? win.screen.width : win.width

    onShownChanged: {
        if (shown) {
            win.screen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0];
            idleTimer.restart();
        } else {
            idleTimer.stop();
        }
    }

    // nobody answered: step aside until the snooze runs out (the bar chip keeps the badge)
    Timer {
        id: idleTimer
        interval: 20000
        running: false
        onTriggered: if (!et.hovered) AnkiReview.later(); else restart()
    }

    WlrLayershell.namespace: "quickshell:ankitoast"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: "transparent"
    visible: et.visibleOnScreen
    mask: Region { item: win.shown ? et.surfaceItem : null }

    ExpressiveToast {
        id: et
        x: win.sw - 24 - width
        y: 8 + 48 + 16
        shown: win.shown
        compact: true
        pillHeight: 64
        badgeSize: 48
        maxCardWidth: 720
        riseFrom: -14
        containerColor: Colors.inverse_surface
        contentColor: Colors.inverse_on_surface
        subtitleColor: Qt.alpha(Colors.inverse_on_surface, 0.78)
        badgeColor: Colors.primary_container
        badgeIconColor: Colors.on_primary_container
        icon: "style"
        shapeRest: "cookie9"
        shapeActive: "star4"
        badgeActive: win.shown
        title: AnkiReview.learnDue + (AnkiReview.learnDue === 1 ? " Anki card ready" : " Anki cards ready")
        subtitle: "A learning step is due"
        onDismissed: AnkiReview.later()

        trailingContent: Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Button {
                anchors.verticalCenter: parent.verticalCenter
                size: "xs"
                style: "tonal"
                text: "Later"
                onClicked: {
                    UiCues.play("tap");
                    AnkiReview.later();
                }
            }
            Button {
                anchors.verticalCenter: parent.verticalCenter
                size: "xs"
                style: "filled"
                icon: "play_arrow"
                text: "Resume"
                onClicked: {
                    UiCues.play("tap");
                    AnkiReview.resume();
                }
            }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "Super"; tint: Colors.inverse_on_surface }
                KeyCap { anchors.verticalCenter: parent.verticalCenter; text: "N"; tint: Colors.inverse_on_surface }
            }
        }
    }
}
