pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import qs
import qs.Components
import qs.Services

// macOS hot corners: resting the pointer in a screen corner for `rest` ms fires its action. While it charges a
// primary quarter-circle grows out of the corner; leaving early shrinks it away. A corner fires once per visit.
// Only a 6 px square at the very corner takes the pointer; the window is larger so the circle can draw.
Scope {
    id: root

    property var notifications: null
    property var missionControl: null
    property var shelf: null
    readonly property int rest: 250

    function fire(corner) {
        if (corner === "tl" && notifications)
            notifications.toggleCenter();
        else if (corner === "tr" && missionControl)
            missionControl.toggle();
        else if (corner === "bl")
            Desktop.showDesktop();
        else if (corner === "br" && shelf)
            shelf.toggleFromCorner();
    }

    Variants {
        model: Quickshell.screens

        Scope {
            id: scr
            required property var modelData
            readonly property var ws: Hyprland.monitorFor(modelData)?.activeWorkspace ?? null
            // Hyprland hides overlays over a fullscreen window anyway; a SUPER+drag owns the corners for snapping
            readonly property bool off: (!!ws && ws.hasFullscreen) || Desktop.dragging

            Variants {
                model: ["tl", "tr", "bl", "br"]

                PanelWindow {
                    id: win
                    required property string modelData
                    readonly property bool isTop: modelData[0] === "t"
                    readonly property bool isLeft: modelData[1] === "l"
                    readonly property int hot: 6
                    // armed until it fires; the pointer has to leave before it can fire again
                    property bool fired: false

                    screen: scr.modelData
                    WlrLayershell.namespace: "quickshell:hotcorner"
                    WlrLayershell.layer: WlrLayer.Overlay
                    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                    exclusionMode: ExclusionMode.Ignore
                    anchors {
                        top: win.isTop
                        bottom: !win.isTop
                        left: win.isLeft
                        right: !win.isLeft
                    }
                    implicitWidth: 56
                    implicitHeight: 56
                    color: "transparent"
                    visible: !scr.off || charge.value > 0.01
                    mask: Region { item: spot }

                    Item {
                        id: spot
                        x: win.isLeft ? 0 : win.width - win.hot
                        y: win.isTop ? 0 : win.height - win.hot
                        width: win.hot
                        height: win.hot

                        HoverHandler {
                            id: hover
                            enabled: !scr.off
                            onHoveredChanged: {
                                if (hovered) {
                                    restTimer.restart();
                                } else {
                                    restTimer.stop();
                                    win.fired = false;
                                }
                            }
                        }
                    }

                    Timer {
                        id: restTimer
                        interval: root.rest
                        onTriggered: {
                            if (scr.off || !hover.hovered || win.fired)
                                return;
                            // a quick swell, then it falls back into the corner (the target binding drops to 0)
                            charge.velocity = 6;
                            win.fired = true;
                            root.fire(win.modelData);
                        }
                    }

                    // grows over about the rest time; overshoots a touch when it fires
                    SpringValue {
                        id: charge
                        target: hover.hovered && !win.fired && !scr.off ? 1 : 0
                        stiffness: 500
                        ratio: 1
                        epsilon: 0.005
                    }

                    Rectangle {
                        readonly property real size: 2 * 40 * Math.max(0, charge.value)
                        x: (win.isLeft ? 0 : win.width) - size / 2
                        y: (win.isTop ? 0 : win.height) - size / 2
                        width: size
                        height: size
                        radius: Motion.shapeFull
                        color: Colors.primary
                        opacity: Math.min(1, charge.value * 1.5) * 0.85
                        visible: size > 0.5
                    }
                }
            }
        }
    }
}
