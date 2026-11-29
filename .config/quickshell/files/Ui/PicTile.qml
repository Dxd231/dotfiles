import QtQuick
import qs
import qs.Components
import "Format.js" as Format

// One tile of the justified picture grid: the picture at its own aspect ratio (the row sets the size), the
// name rising over its foot on hover or focus. Selected: the picture insets on a secondary_container card with
// its corner stepped down one (nested one step inside the card) and, among several, a check badge. Pressed sinks.
Item {
    id: tile

    required property var entry
    required property int index
    property bool selected: false
    property bool focused: false
    property bool multi: false
    property bool renaming: false
    property bool cut: false
    property string renameError: ""
    property bool dropping: false
    property var words: []
    signal pressed(int modifiers)
    signal clicked(int modifiers)
    signal middlePressed()
    signal menuPressed(point at)
    signal activated()
    signal dragRequested()
    signal renamed(string text)
    signal renameCancelled()

    readonly property real cornerRadius: hit.pressed ? Motion.shapeMedium : tile.selected || tile.dropping || hit.containsMouse ? Motion.shapeExtraLarge : Motion.shapeLarge
    readonly property real pictureRadius: tile.selected || tile.dropping ? Motion.shapeLarge : cornerRadius
    z: tile.dropping ? 4 : hit.containsMouse ? 3 : tile.selected ? 2 : 0

    Rectangle {
        id: card
        z: 1
        anchors.fill: parent
        SpringValue {
            id: cardR
            target: tile.cornerRadius
            stiffness: 750
            ratio: 0.8
            epsilon: 0.2
        }
        radius: cardR.value
        color: tile.dropping ? Colors.primary_container : tile.selected ? Colors.secondary_container : "transparent"
        Behavior on color { ColorFade { speed: "fast" } }
        opacity: tile.cut ? 0.5 : 1
        Behavior on opacity { Fade {} }

        SpringValue {
            id: inset
            target: tile.selected || tile.dropping ? 8 : 0
            stiffness: 800
            ratio: 0.75
            epsilon: 0.01
        }
        SpringValue {
            id: lift
            target: tile.dropping ? 1.05 : hit.pressed ? 0.96 : hit.containsMouse ? 1.04 : 1
            stiffness: 750
            ratio: 0.58
            epsilon: 0.001
        }
        scale: lift.value

        Elevation {
            anchors.fill: pic
            level: hit.containsMouse || tile.dropping ? 2 : 0
            radius: pic.radius
        }

        Thumb {
            id: pic
            x: inset.value
            y: inset.value
            width: parent.width - inset.value * 2
            height: parent.height - inset.value * 2
            entry: tile.entry
            big: true
            hovered: hit.containsMouse
            dropping: tile.dropping
            SpringValue {
                id: picR
                target: tile.pictureRadius
                stiffness: 750
                ratio: 0.8
                epsilon: 0.2
            }
            radius: picR.value
            glyphSize: Math.round(Math.min(width, height) * 0.34)
            opacity: tile.entry.hidden ? 0.55 : 1

            StateLayer {
                hovered: hit.containsMouse
                pressed: hit.pressed
                tint: "white"
                radius: pic.radius
            }

            // the name over the picture's foot: crisp solid M3E tonal pill rising on hover/focus
            Rectangle {
                id: foot
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 8
                height: Math.min(parent.height - 16, 32)
                radius: height / 2
                readonly property bool on: (hit.containsMouse || tile.focused || tile.entry.dir) && !tile.renaming
                SpringValue {
                    id: footRise
                    target: foot.on ? 1 : 0
                    stiffness: 700
                    ratio: 0.7
                    epsilon: 0.002
                }
                opacity: Math.min(1, footRise.value * 1.4)
                visible: footRise.value > 0.01
                transform: Translate { y: (1 - footRise.value) * 8 }
                color: Colors.inverse_surface
                StyledText {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    role: "labelMedium"
                    emphasized: true
                    color: Colors.inverse_on_surface
                    elide: Text.ElideMiddle
                    textFormat: tile.words.length ? Text.StyledText : Text.PlainText
                    text: tile.words.length ? Format.mark(tile.entry.name, tile.words, Colors.inverse_primary) : tile.entry.name
                }
            }

            // tags: their dots on a crisp solid pill in the trailing corner
            Rectangle {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                width: picDots.width + 14
                height: 22
                radius: height / 2
                color: Colors.surface_container_highest
                visible: picDots.width > 0.5
                opacity: Math.min(1, picDots.width / 6)
                TagDots {
                    id: picDots
                    x: 7
                    anchors.verticalCenter: parent.verticalCenter
                    tags: tile.entry.tags || []
                    gap: Colors.surface_container_highest
                }
            }

            // among several selected: a cookie9 ShapeBadge check medallion popping in on a spring
            ShapeBadge {
                id: check
                x: 8
                y: 8
                width: 30
                height: 30
                shapeRest: "cookie9"
                shapeActive: "cookie9"
                calmRest: false
                ownHover: false
                color: Colors.primary
                readonly property bool on: tile.selected && tile.multi
                SpringValue {
                    id: pop
                    target: check.on ? 1 : 0
                    stiffness: 850
                    ratio: 0.55
                    epsilon: 0.002
                }
                turn: (1 - pop.value) * -45
                scale: pop.value
                opacity: Math.min(1, pop.value * 2)
                visible: pop.value > 0.01
                Icon {
                    anchors.centerIn: parent
                    name: "check"
                    size: 18
                    color: Colors.on_primary
                }
            }
        }
    }

    MouseArea {
        id: hit
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        property point from
        property bool dragged: false
        onPositionChanged: m => {
            if (dragged || !(pressedButtons & Qt.LeftButton) || tile.renaming)
                return;
            if (Math.hypot(m.x - from.x, m.y - from.y) < Qt.styleHints.startDragDistance)
                return;
            dragged = true;
            tile.dragRequested();
        }
        onPressed: m => {
            from = Qt.point(m.x, m.y);
            dragged = false;
            if (m.button === Qt.MiddleButton)
                tile.middlePressed();
            else if (m.button === Qt.RightButton)
                tile.menuPressed(mapToItem(null, m.x, m.y));
            else
                tile.pressed(m.modifiers);
        }
        onClicked: m => {
            if (m.button === Qt.LeftButton && !dragged)
                tile.clicked(m.modifiers);
        }
        onDoubleClicked: m => {
            if (m.button === Qt.LeftButton)
                tile.activated();
        }
    }

    Loader {
        active: tile.renaming
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 8
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(parent.width - 16, 160)
        z: 2
        sourceComponent: RenameField {
            name: tile.entry.name
            dir: tile.entry.dir
            align: "center"
            error: tile.renameError
            onDone: t => tile.renamed(t)
            onCancelled: tile.renameCancelled()
        }
    }
}
