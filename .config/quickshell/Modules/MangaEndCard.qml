import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Shown at the end of a volume: cinema up-next card to continue or return to the library.
Item {
    id: card

    property var next: null          // { id, title } or null for the last volume
    property string nextCover: ""
    property string seriesTitle: ""
    property bool shown: false
    signal nextVolume()
    signal library()
    signal dismissed()

    SpringValue {
        id: cardS
        target: card.shown ? 1.0 : 0.92
        stiffness: 420
        ratio: 0.80
        epsilon: 0.002
    }

    implicitWidth: row.implicitWidth + 52
    implicitHeight: row.implicitHeight + 48
    opacity: shown ? 1 : 0
    visible: opacity > 0.01
    scale: cardS.value
    Behavior on opacity { Fade {} }

    Elevation {
        anchors.fill: surface
        radius: surface.radius
        level: 3
    }

    Rectangle {
        id: surface
        anchors.fill: parent
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_high

        // a click on the card is not a click on the page behind it
        MouseArea { anchors.fill: parent }

        RowLayout {
            id: row
            anchors.centerIn: parent
            spacing: 24

            Item {
                visible: card.next !== null
                Layout.preferredWidth: 120
                Layout.preferredHeight: 170

                SpringValue {
                    id: coverZoom
                    target: coverHover.hovered ? 1.07 : 1.0
                    stiffness: 340
                    ratio: 0.82
                    epsilon: 0.001
                }
                Elevation {
                    anchors.fill: coverClip
                    radius: coverClip.radius
                    level: coverHover.hovered ? 3 : 2
                }
                ClippingRectangle {
                    id: coverClip
                    anchors.fill: parent
                    radius: Motion.shapeLarge
                    color: Colors.surface_container
                    Image {
                        anchors.fill: parent
                        source: card.nextCover
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        scale: coverZoom.value
                    }
                    HoverHandler { id: coverHover }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: card.nextVolume()
                    }
                }
            }

            ColumnLayout {
                Layout.alignment: Qt.AlignVCenter
                spacing: 8

                Row {
                    spacing: 8
                    ShapeBadge {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 30
                        height: 30
                        shapeRest: "cookie9"
                        shapeActive: "sunny"
                        active: card.shown
                        spinning: card.shown
                        color: Colors.tertiary
                        Icon {
                            anchors.centerIn: parent
                            name: "check"
                            size: 16
                            color: Colors.on_tertiary
                        }
                    }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        implicitHeight: 26
                        implicitWidth: finLbl.implicitWidth + 20
                        radius: Motion.shapeFull
                        color: Colors.tertiary_container
                        StyledText {
                            id: finLbl
                            anchors.centerIn: parent
                            role: "labelMedium"
                            emphasized: true
                            preset: "eyebrow"
                            color: Colors.on_tertiary_container
                            text: card.next ? (card.next.skipped ? "FINISHED · NEXT UNREAD" : "FINISHED · UP NEXT") : "FINISHED"
                        }
                    }
                }

                StyledText {
                    role: "headlineSmall"
                    emphasized: true
                    jp: true
                    color: Colors.on_surface
                    text: card.next ? card.next.title : card.seriesTitle
                    Layout.maximumWidth: 340
                    elide: Text.ElideRight
                }
                StyledText {
                    visible: card.next !== null && card.seriesTitle !== ""
                    role: "bodyMedium"
                    jp: true
                    color: Colors.on_surface_variant
                    text: card.seriesTitle
                    Layout.maximumWidth: 340
                    elide: Text.ElideRight
                }

                RowLayout {
                    Layout.topMargin: 10
                    spacing: 10
                    Button {
                        visible: card.next !== null
                        text: "Next volume"
                        icon: "skip_next"
                        onClicked: card.nextVolume()
                    }
                    Button {
                        text: "Library"
                        icon: "grid_view"
                        style: card.next ? "tonal" : "filled"
                        onClicked: card.library()
                    }
                }
            }
        }
    }
}
