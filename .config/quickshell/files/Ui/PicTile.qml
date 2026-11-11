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

    Rectangle {
        id: card
        z: 1
        anchors.fill: parent
        radius: Motion.shapeLarge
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
            target: hit.pressed ? 0.97 : 1
            stiffness: 800
            ratio: 0.6
            epsilon: 0.001
        }
        scale: lift.value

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
            radius: tile.selected || tile.dropping ? Motion.shapeMedium : Motion.shapeLarge
            Behavior on radius { Spring { speed: "fast" } }
            glyphSize: Math.round(Math.min(width, height) * 0.34)
            opacity: tile.entry.hidden ? 0.55 : 1

            StateLayer {
                hovered: hit.containsMouse
                pressed: hit.pressed
                tint: "white"
                radius: pic.radius
            }

            // the name over the picture's foot
            Rectangle {
                id: foot
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Math.min(parent.height, 52)
                radius: pic.radius
                readonly property bool on: (hit.containsMouse || tile.focused || tile.entry.dir) && !tile.renaming
                opacity: on ? 1 : 0
                Behavior on opacity { Fade {} }
                gradient: Gradient {
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: 1; color: Qt.rgba(0, 0, 0, 0.62) }
                }
                StyledText {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 10
                    role: "labelMedium"
                    color: "white"
                    elide: Text.ElideMiddle
                    textFormat: tile.words.length ? Text.StyledText : Text.PlainText
                    text: tile.words.length ? Format.mark(tile.entry.name, tile.words, "#ffffff") : tile.entry.name
                }
            }

            // tags: their dots on a small pill in the trailing corner (always; the name shows on hover, and always on folders)
            Rectangle {
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 8
                width: picDots.width + 12
                height: 20
                radius: height / 2
                color: Colors.surface_container_high
                visible: picDots.width > 0.5
                opacity: Math.min(1, picDots.width / 6)
                TagDots {
                    id: picDots
                    x: 6
                    anchors.verticalCenter: parent.verticalCenter
                    tags: tile.entry.tags || []
                    gap: Colors.surface_container_high
                }
            }

            // among several selected: a check badge in the leading corner, popping in on a spring
            Rectangle {
                id: check
                x: 8
                y: 8
                width: 28
                height: 28
                radius: width / 2
                color: Colors.primary
                readonly property bool on: tile.selected && tile.multi
                SpringValue {
                    id: pop
                    target: check.on ? 1 : 0
                    stiffness: 900
                    ratio: 0.6
                    epsilon: 0.002
                }
                scale: pop.value
                opacity: Math.min(1, pop.value * 2)
                visible: pop.value > 0.01
                Icon {
                    anchors.centerIn: parent
                    name: "check"
                    size: 20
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
