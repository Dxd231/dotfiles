import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs
import qs.Components

// Lopsided shapes in place: five mockups, each "today" beside "lopsided", to judge whether they fit the shell
// before any lands in a real module. Pictures: the newest Spotify art and manga cover in the shell's cache.
Item {
    id: page

    property string cover: ""
    property string manga: ""
    property bool liked: true

    Process {
        running: true
        command: ["sh", "-c", "c=\"${XDG_CACHE_HOME:-$HOME/.cache}/quickshell\"; ls -t \"$c\"/spotify-art/*.jpg 2>/dev/null | head -1; ls -t \"$c\"/manga/thumbs/*-360.jpg 2>/dev/null | head -1"]
        stdout: StdioCollector {
            onStreamFinished: {
                const l = text.trim().split("\n");
                page.cover = l[0] ? "file://" + l[0] : "";
                page.manga = l[1] ? "file://" + l[1] : "";
            }
        }
    }

    // an icon on the shape's own centre (its centroid), not the box's: a lopsided shape's middle isn't the box's
    component CentredIcon: Icon {
        property string shapeName
        property real box
        readonly property var _p: Shapes.poly(shapeName)
        x: _p.centerX * box - size / 2
        y: _p.centerY * box - size / 2
    }

    component Card: Rectangle {
        id: card
        property string title
        property string note
        default property alias body: bodyRow.data
        width: 360
        height: 290
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container
        Column {
            x: 20
            y: 18
            width: parent.width - 40
            spacing: 4
            StyledText { role: "titleMedium"; emphasized: true; text: card.title }
            StyledText {
                width: parent.width
                role: "bodySmall"
                color: Colors.on_surface_variant
                wrapMode: Text.Wrap
                text: card.note
            }
        }
        Row {
            id: bodyRow
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 20
            spacing: 24
        }
    }

    // a labelled mockup column inside a card
    component Side: Column {
        property string label
        default property alias content: holder.data
        spacing: 8
        Item {
            id: holder
            width: childrenRect.width
            height: childrenRect.height
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            width: tag.implicitWidth + 20
            height: 24
            radius: height / 2
            color: parent.label === "Today" ? Colors.surface_container_highest : Colors.tertiary_container
            StyledText {
                id: tag
                anchors.centerIn: parent
                role: "labelMedium"
                emphasized: true
                color: parent.parent.label === "Today" ? Colors.on_surface_variant : Colors.on_tertiary_container
                text: parent.parent.label
            }
        }
    }

    Flickable {
        anchors.fill: parent
        contentHeight: flow.height + 32
        clip: true
        Flow {
            id: flow
            x: 32
            width: parent.width - 64
            spacing: 16

            // 1. cover art in an arch: a doorway frames the picture
            Card {
                title: "1 · Arch on cover art"
                note: "Now playing art and a manga cover. Still crop, never spins."
                Side {
                    label: "Today"
                    ClippingRectangle {
                        width: 104
                        height: 104
                        radius: Motion.shapeExtraLarge
                        color: Colors.surface_container_high
                        Image { anchors.fill: parent; source: page.cover; fillMode: Image.PreserveAspectCrop; sourceSize.width: 240; asynchronous: true }
                    }
                }
                Side {
                    label: "Lopsided"
                    Row {
                        spacing: 10
                        ShapeMask { width: 104; height: 104; shape: "arch"; source: page.cover; sourceWidth: 208 }
                        ShapeMask { width: 74; height: 104; shape: "arch"; source: page.manga; sourceWidth: 148 }
                    }
                }
            }

            // 2. a fan whose square corner sits in the screen corner it comes from
            Card {
                title: "2 · Fan in a corner"
                note: "Hot-corner cue and the dock's Downloads cell: the square corner points at where it lives."
                Side {
                    label: "Today"
                    Item {
                        width: 140
                        height: 120
                        ClippingRectangle {
                            anchors.fill: parent
                            radius: Motion.shapeLarge
                            color: Colors.surface_container_highest
                        }
                        Rectangle {
                            x: parent.width - 60
                            y: parent.height - 60
                            width: 48
                            height: 48
                            radius: 24
                            color: Colors.primary_container
                            Icon { anchors.centerIn: parent; size: 24; name: "grid_view"; color: Colors.on_primary_container }
                        }
                    }
                }
                Side {
                    label: "Lopsided"
                    Item {
                        width: 140
                        height: 120
                        ClippingRectangle {
                            anchors.fill: parent
                            radius: Motion.shapeLarge
                            color: Colors.surface_container_highest
                            // the fan's square corner is its bottom-left; a quarter turn puts it bottom-right
                            Item {
                                x: parent.width - 64
                                y: parent.height - 64
                                width: 64
                                height: 64
                                MaterialShape {
                                    anchors.fill: parent
                                    shape: "fan"
                                    rotation: -90
                                    color: Colors.primary_container
                                }
                                Icon { x: 30; y: 30; size: 24; name: "grid_view"; color: Colors.on_primary_container }
                            }
                        }
                    }
                }
            }

            // 3. the like button morphs circle -> heart when liked
            Card {
                title: "3 · Heart on Like"
                note: "The shape is the state: circle unliked, heart liked. Click the right one to toggle."
                Side {
                    label: "Today"
                    Row {
                        spacing: 8
                        Rectangle {
                            width: 56; height: 56; radius: 28
                            color: Colors.surface_container_highest
                            Icon { anchors.centerIn: parent; size: 24; name: "favorite"; filled: false; color: Colors.on_surface_variant }
                        }
                        Rectangle {
                            width: 56; height: 56; radius: 28
                            color: Colors.primary_container
                            Icon { anchors.centerIn: parent; size: 24; name: "favorite"; color: Colors.on_primary_container }
                        }
                    }
                }
                Side {
                    label: "Lopsided"
                    Row {
                        spacing: 8
                        Item {
                            width: 56; height: 56
                            MaterialShape { anchors.fill: parent; shape: "circle"; color: Colors.surface_container_highest }
                            Icon { anchors.centerIn: parent; size: 24; name: "favorite"; filled: false; color: Colors.on_surface_variant }
                        }
                        Item {
                            width: 56; height: 56
                            MaterialShape {
                                anchors.fill: parent
                                shape: page.liked ? "heart" : "circle"
                                color: page.liked ? Colors.primary_container : Colors.surface_container_highest
                            }
                            CentredIcon {
                                shapeName: page.liked ? "heart" : "circle"
                                box: 56
                                size: 24
                                name: "favorite"
                                filled: page.liked
                                color: page.liked ? Colors.on_primary_container : Colors.on_surface_variant
                                Behavior on x { Spring { speed: "fast" } }
                                Behavior on y { Spring { speed: "fast" } }
                            }
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: page.liked = !page.liked
                            }
                        }
                    }
                }
            }

            // 4. a big still ghost on an empty state
            Card {
                title: "4 · Ghost on empty states"
                note: "Empty notification centre, empty Trash, no results. Large and still, one per surface."
                Side {
                    label: "Today"
                    Item {
                        width: 120; height: 120
                        Rectangle {
                            anchors.centerIn: parent
                            width: 96; height: 96; radius: 48
                            color: Colors.secondary_container
                            Icon { anchors.centerIn: parent; size: 40; name: "inbox"; color: Colors.on_secondary_container }
                        }
                    }
                }
                Side {
                    label: "Lopsided"
                    Item {
                        width: 120; height: 120
                        MaterialShape { anchors.fill: parent; shape: "ghostish"; color: Colors.secondary_container }
                        CentredIcon { shapeName: "ghostish"; box: 120; size: 40; name: "inbox"; color: Colors.on_secondary_container }
                    }
                }
            }

            // 5. forward shapes behind "Up next"
            Card {
                title: "5 · Arrow / slanted on Up next"
                note: "Behind the next-item button only. The weakest fit of the five."
                Side {
                    label: "Today"
                    Rectangle {
                        width: 64; height: 64; radius: 32
                        color: Colors.tertiary_container
                        Icon { anchors.centerIn: parent; size: 28; name: "skip_next"; color: Colors.on_tertiary_container }
                    }
                }
                Side {
                    label: "Lopsided"
                    Row {
                        spacing: 12
                        Item {
                            width: 64; height: 64
                            // the arrow points up; a quarter turn points it forward
                            MaterialShape { anchors.fill: parent; shape: "arrow"; rotation: 90; color: Colors.tertiary_container }
                            Icon { anchors.centerIn: parent; size: 24; name: "skip_next"; color: Colors.on_tertiary_container }
                        }
                        Item {
                            width: 64; height: 64
                            MaterialShape { anchors.fill: parent; shape: "slanted"; color: Colors.tertiary_container }
                            Icon { anchors.centerIn: parent; size: 28; name: "skip_next"; color: Colors.on_tertiary_container }
                        }
                    }
                }
            }
        }
    }
}
