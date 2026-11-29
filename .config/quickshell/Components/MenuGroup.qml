import QtQuick
import qs

// M3 Expressive menu group (androidx compose/material3 Menu.kt DropdownMenuGroup, MenuDefaults.groupShape,
// SegmentedMenuTokens): a menu is a column of these, 2 px apart (MenuDefaults.GroupSpacing), with no card
// around them. Each group is its own surface: surface_container_low (groupStandardContainerColor), shadow
// level 2 (MenuTokens.ContainerElevation), 2 px top/bottom padding (DropdownMenuGroupContentPadding).
// Corners by position: only = large all round; first = large top, small bottom; last = small top, large
// bottom; middle = small. Once the pointer has been in a group and leaves, it settles to small corners
// (inactiveGroupShape), on the fast spatial spring. Put `MenuItem { grouped: true }` rows inside.
Item {
    id: group

    default property alias content: col.data
    property string position: "only" // first | middle | last | only
    property color containerColor: Colors.surface_container_low
    readonly property alias hovered: hover.hovered
    property bool _been: false
    onHoveredChanged: if (hovered) _been = true
    readonly property bool _inactive: _been && !hovered

    SpringValue {
        id: topSpring
        target: group._inactive ? Motion.shapeSmall : group.position === "first" || group.position === "only" ? Motion.shapeLarge : Motion.shapeSmall
        stiffness: 800
        ratio: 0.6
        epsilon: 0.05
    }
    SpringValue {
        id: botSpring
        target: group._inactive ? Motion.shapeSmall : group.position === "last" || group.position === "only" ? Motion.shapeLarge : Motion.shapeSmall
        stiffness: 800
        ratio: 0.6
        epsilon: 0.05
    }
    readonly property real _top: Math.max(0, topSpring.value)
    readonly property real _bottom: Math.max(0, botSpring.value)

    implicitWidth: col.implicitWidth
    implicitHeight: col.implicitHeight + 4

    Elevation {
        anchors.fill: parent
        radius: Math.max(group._top, group._bottom)
        level: 2
    }
    Rectangle {
        anchors.fill: parent
        topLeftRadius: group._top
        topRightRadius: group._top
        bottomLeftRadius: group._bottom
        bottomRightRadius: group._bottom
        color: group.containerColor
    }
    Column {
        id: col
        y: 2
        width: parent.width
    }
    HoverHandler { id: hover }
}
