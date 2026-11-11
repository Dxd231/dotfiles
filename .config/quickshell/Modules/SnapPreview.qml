pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import QtQuick
import qs
import qs.Components
import qs.Services

// Where a dragged window will land when it is let go near an edge or corner. One click-through window per
// screen, fixed to the screen; only the card inside moves, on the spatial spring.
Variants {
    model: Quickshell.screens

    PanelWindow {
        id: win
        required property var modelData
        screen: modelData

        WlrLayershell.namespace: "quickshell:snap_preview"
        WlrLayershell.layer: WlrLayer.Top
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        mask: Region { x: 0; y: 0; width: 0; height: 0 }

        readonly property bool target: Desktop.snapZone !== "" && Desktop.snapRect.mon === modelData.name
        visible: target || card.opacity > 0

        Rectangle {
            id: card
            // follows the zone with springs once it is showing; the first frame of a new drag just appears
            property bool live: false
            x: Desktop.snapRect.x - (win.modelData.x ?? 0)
            y: Desktop.snapRect.y - (win.modelData.y ?? 0)
            width: Desktop.snapRect.w
            height: Desktop.snapRect.h
            Behavior on x { enabled: card.live; Spring {} }
            Behavior on y { enabled: card.live; Spring {} }
            Behavior on width { enabled: card.live; Spring {} }
            Behavior on height { enabled: card.live; Spring {} }

            // window corners are 20; the preview matches so the window fits it exactly
            radius: Motion.shapeLargeIncreased
            color: Colors.primary_container
            opacity: win.target ? 0.6 : 0
            Behavior on opacity { Fade {} }
            scale: win.target ? 1 : 0.97
            Behavior on scale { Spring {} }

            Connections {
                target: win
                function onTargetChanged() {
                    if (!win.target)
                        card.live = false;
                    else
                        liveDelay.restart();
                }
            }
            Timer {
                id: liveDelay
                interval: 30
                onTriggered: card.live = win.target
            }
        }
    }
}
