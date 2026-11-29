pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components

// Compact M3E keyboard shortcut cheat sheet opened via `?` or the bottom action Toolbar.
Item {
    id: sheet

    property bool open: false
    signal closeRequested()

    readonly property var reviewKeys: [
        { label: "Show answer / Good", key: "Space" },
        { label: "Again", key: "1" },
        { label: "Toggle sentence (front)", key: "S" },
        { label: "Replay word audio", key: "R" },
        { label: "Replay sentence audio", key: "Shift+R" },
        { label: "Toggle furigana", key: "F" },
        { label: "Flag card (1–4, 0 clear)", key: "Ctrl+1..4" },
        { label: "Bury card", key: "-" },
        { label: "Suspend card", key: "@" },
        { label: "Copy word", key: "Ctrl+C" },
        { label: "Copy sentence", key: "Ctrl+Shift+C" },
        { label: "Card info", key: "I" },
        { label: "Remine / 480p upgrade", key: "M" },
        { label: "Edit note", key: "E" },
        { label: "Undo", key: "Z" }
    ]

    readonly property var navKeys: [
        { label: "Review / Browse", key: "B" },
        { label: "Statistics", key: "T" },
        { label: "Focus search (Browse)", key: "/" },
        { label: "Preview card (Browse)", key: "P" },
        { label: "Move selection", key: "↑ / ↓" },
        { label: "Select all", key: "Ctrl+A" },
        { label: "Save note", key: "Ctrl+S" },
        { label: "Delete selected", key: "Del" },
        { label: "Shortcuts", key: "?" },
        { label: "Close / Back", key: "Esc" }
    ]

    SpringValue {
        id: anim
        target: sheet.open ? 1 : 0
        stiffness: sheet.open ? 440 : 720
        ratio: sheet.open ? 0.8 : 1
        epsilon: 0.002
        Component.onCompleted: value = target
    }

    implicitWidth: 740
    implicitHeight: col.implicitHeight + 56
    visible: anim.value > 0.005
    opacity: Math.min(1, anim.value * 1.4)
    scale: 0.94 + 0.06 * anim.value

    Elevation {
        anchors.fill: card
        radius: card.radius
        level: 3
    }

    Rectangle {
        id: card
        anchors.fill: parent
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_high
        clip: true

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onWheel: w => w.accepted = true
        }

        Column {
            id: col
            x: 28
            y: 28
            width: parent.width - 56
            spacing: 18

            // Header
            Item {
                width: parent.width
                height: 40

                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12

                    Rectangle {
                        width: 36
                        height: 36
                        radius: height / 2
                        color: Colors.secondary_container
                        Icon {
                            anchors.centerIn: parent
                            name: "keyboard"
                            size: 20
                            color: Colors.on_secondary_container
                            fadeColor: false
                        }
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "titleLarge"
                        emphasized: true
                        text: "Keyboard shortcuts"
                        color: Colors.on_surface
                    }
                }

                IconButton {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "close"
                    size: "s"
                    onClicked: sheet.closeRequested()
                    Tooltip { text: "Close"; keys: "Esc" }
                }
            }

            // Two columns: Review & Browse / Global
            Row {
                width: parent.width
                spacing: 14

                KeyGroup {
                    width: Math.floor((parent.width - 14) / 2)
                    title: "REVIEW"
                    items: sheet.reviewKeys
                }
                KeyGroup {
                    width: Math.floor((parent.width - 14) / 2)
                    title: "BROWSE & GLOBAL"
                    items: sheet.navKeys
                }
            }
        }
    }

    component KeyGroup: Rectangle {
        id: kg
        property string title
        property var items: []

        implicitHeight: kgCol.implicitHeight + 28
        radius: Motion.shapeLarge
        color: Colors.surface_container

        Column {
            id: kgCol
            x: 16
            y: 14
            width: parent.width - 32
            spacing: 8

            StyledText {
                role: "labelMedium"
                emphasized: true
                text: kg.title
                color: Colors.primary
            }

            Repeater {
                model: kg.items
                Item {
                    id: kr
                    required property var modelData
                    width: kgCol.width
                    height: 24

                    StyledText {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        role: "bodyMedium"
                        text: kr.modelData.label
                        color: Colors.on_surface
                    }
                    KeyCap {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: kr.modelData.key
                        tint: Colors.on_surface_variant
                    }
                }
            }
        }
    }
}
