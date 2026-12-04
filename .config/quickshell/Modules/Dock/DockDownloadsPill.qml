pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Trailing M3 Expressive circular island for the Downloads stack (64×64, matching App Pill height).
// Uses real MaterialShape: circle at rest, fan while the stack grid is open, softBurst when unseen
// downloads have arrived, and subtle tactile lift/press springs (no macOS zoom).
Item {
    id: pill

    property bool stackOpen: false
    readonly property bool hovered: btn.hovered
    readonly property bool shown: Downloads.dir !== ""

    signal toggleRequested(Item anchor)

    implicitWidth: shown ? 64 : 0
    implicitHeight: 64
    width: implicitWidth
    height: implicitHeight
    visible: shown

    Elevation {
        anchors.fill: surface
        radius: surface.radius
        level: btn.hovered ? 3 : 2
        visible: pill.shown
    }

    Rectangle {
        id: surface
        anchors.fill: parent
        radius: height / 2
        color: Colors.surface_container
        antialiasing: true
        Behavior on color { ColorFade {} }

        Clickable {
            id: btn
            anchors.fill: parent
            restRadius: height / 2
            pressedRadius: Motion.shapeLarge
            hoverPlate: false
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: mouse => {
                if (mouse.button === Qt.RightButton) {
                    UiCues.play("tap")
                    if (Downloads.dir !== "")
                        Paths.showInFiles(Downloads.dir)
                } else {
                    UiCues.play(pill.stackOpen ? "dismiss" : "bloom")
                    pill.toggleRequested(pill)
                }
            }

            Tooltip {
                hovered: btn.hovered && !pill.stackOpen
                text: Downloads.receiving ? "Downloading" : Downloads.unseen ? "New downloads" : "Downloads"
            }

            Item {
                id: shapeHost
                width: 44
                height: 44
                anchors.centerIn: parent
                scale: scaleSv.value
                transform: Translate { y: liftSv.value }

                SpringValue {
                    id: liftSv
                    target: btn.pressed ? 0 : btn.hovered ? -3 : 0
                    stiffness: 800
                    ratio: 0.6
                    epsilon: 0.05
                }
                SpringValue {
                    id: scaleSv
                    target: btn.pressed ? 0.92 : btn.hovered ? 1.05 : 1.0
                    stiffness: 800
                    ratio: 0.6
                    epsilon: 0.001
                }

                MaterialShape {
                    id: badgeShape
                    anchors.fill: parent
                    shape: pill.stackOpen ? "fan" : Downloads.unseen ? "softBurst" : "circle"
                    color: pill.stackOpen
                        ? Colors.primary_container
                        : Downloads.unseen
                            ? Colors.tertiary_container
                            : Colors.surface_container_high
                    Behavior on color { ColorFade {} }
                }

                // M3E StateLayer clipped to the circular/pill silhouette
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: "transparent"
                    clip: true
                    StateLayer {
                        tint: pill.stackOpen
                            ? Colors.on_primary_container
                            : Downloads.unseen
                                ? Colors.on_tertiary_container
                                : Colors.on_surface
                        hovered: btn.hovered
                        pressed: btn.pressed
                    }
                }

                Icon {
                    anchors.centerIn: parent
                    name: Downloads.receiving ? "downloading" : "download"
                    size: 22
                    filled: pill.stackOpen || Downloads.unseen
                    color: pill.stackOpen
                        ? Colors.on_primary_container
                        : Downloads.unseen
                            ? Colors.on_tertiary_container
                            : Colors.on_surface
                }
            }

            // Active download pulse dot (CPU-gated on Downloads.receiving && visible)
            Rectangle {
                visible: Downloads.receiving || Downloads.stalled
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height - 8
                width: Downloads.receiving ? 12 : 5
                height: 4
                radius: height / 2
                color: Downloads.stalled ? Colors.error : Colors.primary
                Behavior on color { ColorFade {} }
            }
        }
    }
}
