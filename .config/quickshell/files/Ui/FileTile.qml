import QtQuick
import qs
import qs.Components
import "Format.js" as Format

// One item in the icon grid: a big square preview (the thumbnail, or a kind-coloured well with its glyph)
// over the name and a quiet detail line. Siblings share one shape. Hover is a state layer plus a small
// lift; the focused selected tile sits on the grid's gliding secondary_container fill, the other selected
// ones fade in a fill of their own, and with two or more selected each wears a check badge (M3 checked card:
// check icon + colour). Hover and selection step the corners up, a press squeezes them and sinks.
Item {
    id: tile

    required property var entry
    required property int index
    property bool selected: false
    // the focused item (the grid's gliding fill is under it, so no fill of its own)
    property bool focused: false
    // two or more selected: selected tiles show their check badge
    property bool multi: false
    property bool renaming: false
    // cut to the clipboard: dimmed until it is pasted somewhere
    property bool cut: false
    property string renameError: ""
    // a drag hovers this folder: filled primary_container and swollen (the drop goes in here)
    property bool dropping: false
    // the preview's height / width (1 square; 9/16 video frames; covers are taller)
    property real ratio: 1
    // a folder's / archive's cover instead of the kind glyph
    property bool cover: false
    // the words of a search: marked in the name
    property var words: []
    // a small pill over the picture's corner (a video's length)
    property string badge: ""
    // a hover button under the badge ("Read"); it emits actionTriggered
    property string action: ""
    // the tile's corner (the state layer's), stepping with the state (docs/m3e.md "Cards / image tiles"):
    // rest 20, hovered or selected 28, a press squeezes it to 16 (pressed wins over the rest)
    readonly property real cornerRadius: hit.pressed ? Motion.shapeLarge : selected || dropping || hit.containsMouse ? Motion.shapeExtraLarge : Motion.shapeLargeIncreased
    // the picture nests one step down from the tile
    readonly property real pictureRadius: cornerRadius >= Motion.shapeExtraLarge ? Motion.shapeLargeIncreased : cornerRadius >= Motion.shapeLargeIncreased ? Motion.shapeLarge : Motion.shapeMedium
    // left press / release-without-drag, with the keyboard modifiers held
    signal pressed(int modifiers)
    signal clicked(int modifiers)
    signal middlePressed()
    // a right press, at this point in scene coordinates
    signal menuPressed(point at)
    signal activated()
    // the left press moved past the drag distance
    signal dragRequested()
    signal actionTriggered()
    signal renamed(string text)
    signal renameCancelled()

    Rectangle {
        id: body
        // above the tile's mouse area, so the hover action under it can be clicked
        z: 1
        anchors.fill: parent
        anchors.margins: 4
        radius: tile.cornerRadius
        // the focused tile's fill is the grid's SelectionFill, gliding under the tiles; the rest of a
        // selection fills here
        color: tile.dropping ? Colors.primary_container : Qt.alpha(Colors.secondary_container, tile.selected && !tile.focused ? 1 : 0)
        Behavior on color { ColorFade { speed: "fast" } }
        Behavior on radius { Spring { speed: "fast" } }

        // hover lifts, a press sinks
        SpringValue {
            id: lift
            target: tile.dropping ? 1.05 : hit.pressed ? 0.97 : hit.containsMouse ? 1.02 : 1
            stiffness: 800
            ratio: 0.6
            epsilon: 0.001
        }
        scale: lift.value
        opacity: tile.cut ? 0.5 : 1
        Behavior on opacity { Fade {} }

        StateLayer {
            hovered: hit.containsMouse
            pressed: hit.pressed
            tint: tile.selected ? Colors.on_secondary_container : Colors.on_surface
        }

        Thumb {
            id: preview
            entry: tile.entry
            x: 8
            y: 8
            width: parent.width - 16
            height: width * tile.ratio
            radius: tile.pictureRadius
            Behavior on radius { Spring { speed: "fast" } }
            cover: tile.cover
            big: tile.ratio !== 1 || tile.cover
            hovered: hit.containsMouse
            dropping: tile.dropping
            glyphSize: Math.round(Math.min(width, height) * 0.36)
            opacity: tile.entry.hidden ? 0.55 : 1

            // selected among several: a check badge in the leading corner, popping in on a spring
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

            // a video's length, in the picture's lower corner
            Rectangle {
                id: lengthPill
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 8
                height: 24
                width: lengthText.implicitWidth + 16
                radius: height / 2
                color: Qt.rgba(0, 0, 0, 0.62)
                opacity: tile.badge !== "" ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade {} }
                StyledText {
                    id: lengthText
                    anchors.centerIn: parent
                    role: "labelMedium"
                    color: "white"
                    text: tile.badge
                }
            }

            // the hover action ("Read" on a manga volume): a tonal pill that rises over the picture's foot
            Rectangle {
                id: actionPill
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 10
                height: 36
                width: actionRow.implicitWidth + 28
                radius: height / 2
                color: actHit.pressed ? Colors.primary_container : Colors.secondary_container
                readonly property bool on: tile.action !== "" && (hit.containsMouse || actHit.containsMouse) && !tile.renaming
                SpringValue {
                    id: rise
                    target: actionPill.on ? 1 : 0
                    stiffness: 800
                    ratio: 0.7
                    epsilon: 0.002
                }
                opacity: Math.min(1, rise.value * 1.4)
                visible: rise.value > 0.01
                transform: Translate { y: (1 - rise.value) * 10 }
                Row {
                    id: actionRow
                    anchors.centerIn: parent
                    spacing: 6
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "menu_book"
                        size: 18
                        color: Colors.on_secondary_container
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        emphasized: true
                        color: Colors.on_secondary_container
                        text: tile.action
                    }
                }
                StateLayer {
                    hovered: actHit.containsMouse
                    pressed: actHit.pressed
                    tint: Colors.on_secondary_container
                }
                MouseArea {
                    id: actHit
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: tile.actionTriggered()
                }
            }

            // a link: a small badge in the corner
            Rectangle {
                visible: tile.entry.link
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 6
                width: 24
                height: 24
                radius: width / 2
                color: Colors.surface_container_high
                Icon {
                    anchors.centerIn: parent
                    name: "link"
                    size: 16
                    color: Colors.on_surface_variant
                }
            }
        }

        Column {
            visible: !tile.renaming
            anchors.top: preview.bottom
            anchors.topMargin: 8
            x: 8
            width: parent.width - 16
            spacing: 2
            opacity: tile.entry.hidden ? 0.6 : 1
            StyledText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                role: "labelLarge"
                emphasized: tile.selected
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                maximumLineCount: 2
                elide: Text.ElideRight
                textFormat: tile.words.length ? Text.StyledText : Text.PlainText
                text: tile.words.length ? Format.mark(tile.entry.name, tile.words, String(tile.selected ? Colors.on_secondary_container : Colors.primary)) : tile.entry.name
                color: tile.dropping ? Colors.on_primary_container : tile.selected ? Colors.on_secondary_container : Colors.on_surface
            }
            // the size (or kind) line, led by the tag dots (Finder puts them by the name)
            Item {
                width: parent.width
                height: sizeText.implicitHeight
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: tagDots.width > 0 ? 6 : 0
                    TagDots {
                        id: tagDots
                        anchors.verticalCenter: parent.verticalCenter
                        tags: tile.entry.tags || []
                        gap: tile.dropping ? Colors.primary_container : tile.selected ? Colors.secondary_container : Colors.surface_container_low
                        ringColor: tile.selected ? Colors.on_secondary_container : Colors.on_surface_variant
                    }
                    StyledText {
                        id: sizeText
                        width: Math.min(implicitWidth, tile.width - 16 - tagDots.width - 6)
                        role: "labelSmall"
                        elide: Text.ElideRight
                        text: tile.entry.dir ? Format.kindName(tile.entry.kind) : Format.size(tile.entry.size)
                        color: tile.dropping ? Colors.on_primary_container : tile.selected ? Colors.on_secondary_container : Colors.on_surface_variant
                    }
                }
            }
        }
    }

    MouseArea {
        id: hit
        anchors.fill: body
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
        anchors.top: body.top
        anchors.topMargin: 8 + preview.height + 6
        anchors.horizontalCenter: body.horizontalCenter
        width: body.width - 16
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
