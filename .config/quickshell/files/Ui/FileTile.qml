import QtQuick
import qs
import qs.Components
import "Format.js" as Format

// One item in the icon grid: a big square preview (the thumbnail, or a kind-coloured well with its glyph)
// over the name and a quiet detail line. Siblings share one shape. Hover is a state layer plus a small
// lift; the focused selected tile sits on the grid's fade+grow secondary_container fill, the other selected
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
    // the tile's corner (the state layer's), stepping dramatically with the state:
    // rest 20, hovered or selected 32, a press squeezes it to 16 (pressed wins over the rest)
    readonly property real cornerRadius: hit.pressed ? Motion.shapeLarge : selected || dropping || hit.containsMouse ? Motion.shapeExtraLargeIncreased : Motion.shapeLargeIncreased
    // the picture nests one step down from the tile
    readonly property real pictureRadius: cornerRadius >= Motion.shapeExtraLargeIncreased ? Motion.shapeExtraLarge : cornerRadius >= Motion.shapeLargeIncreased ? Motion.shapeLarge : Motion.shapeMedium
    z: dropping ? 4 : hit.containsMouse ? 3 : selected ? 2 : 0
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

    // a fresh listing feeding in (Tab.feeding): each tile arriving fades and rises into place, so the folder
    // fills from the top as the slices land
    property bool entering: false
    property real _in: 1
    opacity: _in
    transform: Translate { y: (1 - tile._in) * 16 }
    NumberAnimation {
        id: arrive
        target: tile
        property: "_in"
        from: 0
        to: 1
        duration: Motion.medium2
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.emphasizedDecelerate
    }
    function _arrive() {
        if (entering)
            arrive.restart();
    }
    onEntryChanged: _arrive()
    Component.onCompleted: _arrive()

    Rectangle {
        id: body
        // above the tile's mouse area, so the hover action under it can be clicked
        z: 1
        anchors.fill: parent
        anchors.margins: 4
        SpringValue {
            id: bodyR
            target: tile.cornerRadius
            stiffness: 800
            ratio: 0.6
            epsilon: 0.2
        }
        radius: bodyR.value
        // the focused tile's fill is the grid's SelectionFill, gliding under the tiles; the rest of a
        // selection fills here
        color: tile.dropping ? Colors.primary_container : Qt.alpha(Colors.secondary_container, tile.selected && !tile.focused ? 1 : 0)
        Behavior on color { ColorFade { speed: "fast" } }

        // hover lifts, a press sinks
        SpringValue {
            id: lift
            target: tile.dropping ? 1.07 : hit.pressed ? 0.96 : hit.containsMouse ? 1.05 : 1
            stiffness: 750
            ratio: 0.56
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

        Elevation {
            anchors.fill: preview
            level: tile.entry.kind === "folder" && !tile.cover ? 0 : (hit.containsMouse || tile.dropping ? 2 : 0)
            radius: preview.radius
        }

        Thumb {
            id: preview
            entry: tile.entry
            x: 8
            y: 8
            width: parent.width - 16
            height: width * tile.ratio
            SpringValue {
                id: picR
                target: tile.pictureRadius
                stiffness: 800
                ratio: 0.6
                epsilon: 0.2
            }
            radius: picR.value
            cover: tile.cover
            big: tile.ratio !== 1 || tile.cover
            hovered: hit.containsMouse
            dropping: tile.dropping
            glyphSize: Math.round(Math.min(width, height) * 0.36)
            opacity: tile.entry.hidden ? 0.55 : 1

            // selected among several: a cookie9 ShapeBadge check medallion popping in on a spring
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

            // a video's or track's length, in the picture's lower corner: vivid solid M3E primary pill
            Rectangle {
                id: lengthPill
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 8
                height: 24
                width: lengthText.implicitWidth + 18
                radius: height / 2
                color: Colors.primary
                opacity: tile.badge !== "" ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade {} }
                StyledText {
                    id: lengthText
                    anchors.centerIn: parent
                    role: "labelMedium"
                    preset: "clock"
                    emphasized: true
                    color: Colors.on_primary
                    text: tile.badge
                }
            }

            // the hover action ("Read" on a manga volume): vivid primary pill rising over the picture's foot
            Elevation {
                anchors.fill: actionPill
                level: actionPill.on ? 2 : 0
                radius: actionPill.radius
            }
            Rectangle {
                id: actionPill
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 10
                height: 36
                width: actionRow.implicitWidth + 28
                radius: height / 2
                color: actHit.pressed ? Colors.tertiary : Colors.primary
                Behavior on color { ColorFade { speed: "fast" } }
                readonly property bool on: tile.action !== "" && (hit.containsMouse || actHit.containsMouse) && !tile.renaming
                SpringValue {
                    id: rise
                    target: actionPill.on ? 1 : 0
                    stiffness: 700
                    ratio: 0.62
                    epsilon: 0.002
                }
                opacity: Math.min(1, rise.value * 1.4)
                visible: rise.value > 0.01
                transform: Translate { y: (1 - rise.value) * 12 }
                Row {
                    id: actionRow
                    anchors.centerIn: parent
                    spacing: 6
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "menu_book"
                        size: 18
                        color: actHit.pressed ? Colors.on_tertiary : Colors.on_primary
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        preset: "badge"
                        emphasized: true
                        color: actHit.pressed ? Colors.on_tertiary : Colors.on_primary
                        text: tile.action
                    }
                }
                StateLayer {
                    hovered: actHit.containsMouse
                    pressed: actHit.pressed
                    tint: Colors.on_primary
                }
                MouseArea {
                    id: actHit
                    anchors.fill: parent
                    hoverEnabled: true
                    onClicked: tile.actionTriggered()
                }
            }

            // a link: crisp surface_container_highest badge in the leading bottom corner (contrasts with all wells and never collides with lengthPill)
            Rectangle {
                visible: tile.entry.link
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.margins: 8
                width: 24
                height: 24
                radius: width / 2
                color: Colors.surface_container_highest
                Icon {
                    anchors.centerIn: parent
                    name: "link"
                    size: 15
                    color: Colors.on_surface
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
