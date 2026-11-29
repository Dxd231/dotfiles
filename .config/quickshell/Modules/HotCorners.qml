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
        else if (corner === "tr" && shelf)
            shelf.toggleFromCorner();
        else if (corner === "bl")
            Desktop.showDesktop();
        else if (corner === "br" && missionControl)
            missionControl.toggle();
    }

    Variants {
        model: Quickshell.screens

        Scope {
            id: scr
            required property var modelData
            readonly property var ws: Hyprland.monitorFor(modelData)?.activeWorkspace ?? null
            // Hyprland hides overlays over a fullscreen window anyway; a SUPER+drag owns the corners for snapping
            // no corners under the TV overlay
            readonly property bool off: (!!ws && ws.hasFullscreen) || Desktop.dragging || Tv.up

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

                    // a fan whose square corner sits in this screen corner, growing out of it (scaled, so the
                    // outline isn't rebuilt per frame); the fan's square corner is bottom-left unturned
                    ShapeIcon {
                        x: win.isLeft ? 0 : win.width - width
                        y: win.isTop ? 0 : win.height - height
                        width: 44
                        height: 44
                        transformOrigin: win.isTop ? (win.isLeft ? Item.TopLeft : Item.TopRight) : (win.isLeft ? Item.BottomLeft : Item.BottomRight)
                        scale: Math.max(0, charge.value)
                        shape: "fan"
                        turn: win.isTop ? (win.isLeft ? 90 : 180) : (win.isLeft ? 0 : -90)
                        color: Colors.primary
                        opacity: Math.min(1, charge.value * 1.5) * 0.85
                        visible: scale > 0.02
                    }
                }
            }
        }
    }
}
