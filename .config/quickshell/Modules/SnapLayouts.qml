pragma ComponentBehavior: Bound
import Quickshell
import Quickshell.Wayland
import QtQuick
import qs
import qs.Components
import qs.Services

// Windows 11 snap layouts: dragging a window to the top edge drops a pill of mini layouts under the pointer;
// the cell under the pointer is where the window lands (SnapPreview shows it full size). The compositor holds
// the pointer during the drag, so Desktop does the hit-testing and this only draws its geometry.
Variants {
    model: Quickshell.screens

    PanelWindow {
        id: win
        required property var modelData
        screen: modelData

        WlrLayershell.namespace: "quickshell:snaplayouts"
        WlrLayershell.layer: WlrLayer.Overlay
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        mask: Region { x: 0; y: 0; width: 0; height: 0 }

        readonly property var geo: Desktop.layoutsGeo
        readonly property bool shown: Desktop.layoutsOpen && geo.mon === modelData.name
        visible: shown || card.opacity > 0.01

        // drops in from the top edge, swelling a touch
        SpringValue {
            id: rise
            target: win.shown ? 1 : 0
            stiffness: 800
            ratio: 0.6
            epsilon: 0.002
        }

        Elevation {
            x: card.x
            y: card.y
            width: card.width
            height: card.height
            radius: card.radius
            level: 3
            opacity: card.opacity
            scale: card.scale
        }
        Rectangle {
            id: card
            x: win.geo.x
            y: win.geo.y - 12 * (1 - rise.value)
            width: win.geo.w
            height: win.geo.h
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_high
            opacity: win.shown ? 1 : 0
            Behavior on opacity { Fade {} }
            scale: 0.9 + 0.1 * rise.value
            transformOrigin: Item.Top

            Repeater {
                model: win.geo.tiles

                // one mini layout: its cells as a connected group (round outer corners, small inner ones)
                Item {
                    id: tile
                    required property var modelData
                    required property int index
                    x: modelData.x
                    y: modelData.y
                    width: modelData.w
                    height: modelData.h

                    Appear {
                        shown: win.shown
                        delay: 30 * tile.index
                        lift: -6
                        frameSpring: true
                    }

                    Repeater {
                        model: tile.modelData.cells

                        Rectangle {
                            id: cell
                            required property var modelData
                            readonly property bool hit: Desktop.layoutsHit === modelData.key
                            x: modelData.x
                            y: modelData.y
                            width: modelData.w
                            height: modelData.h

                            // which corners are the tile's own
                            readonly property bool atL: modelData.fx < 0.001
                            readonly property bool atR: modelData.fx + modelData.fw > 0.999
                            readonly property bool atT: modelData.fy < 0.001
                            readonly property bool atB: modelData.fy + modelData.fh > 0.999
                            // the hovered cell rounds all over, as a selected connected button does
                            SpringValue {
                                id: round
                                target: cell.hit ? 1 : 0
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.005
                            }
                            // the card's corners less its padding
                            readonly property real outer: Motion.shapeLarge
                            readonly property real inner: Motion.shapeExtraSmall
                            function corner(own) { return Math.max(0, own ? outer : inner + (outer - inner) * round.value); }
                            topLeftRadius: corner(atT && atL)
                            topRightRadius: corner(atT && atR)
                            bottomLeftRadius: corner(atB && atL)
                            bottomRightRadius: corner(atB && atR)
                            color: hit ? Colors.primary : Colors.surface_container_highest
                            Behavior on color { ColorFade {} }
                            scale: 1 + 0.04 * round.value
                            z: hit ? 1 : 0
                        }
                    }
                }
            }
        }
    }
}
