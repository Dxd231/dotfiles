import QtQuick
import qs

// Container for one item of an M3 Expressive segmented list: 4px inner corners,
// 16px outer corners (first/last), morphing to 12px on hover and 16px all round on
// focus / selected / dragged / pressed (fast spatial spring 800 / 0.6).
// Stack items with 2px spacing. Defaults to `surface` (or `secondary_container` when selected).
Rectangle {
    id: seg
    property bool first: false
    property bool last: false
    property bool hovered: false
    property bool focused: false
    property bool pressed: false
    property bool dragged: false
    property bool selected: false

    // M3E list state precedence: pressed > dragged > selected > focused > hovered > rest
    readonly property bool _allRound: pressed || dragged || selected || focused
    readonly property real _innerTarget: _allRound ? Motion.shapeLarge : hovered ? Motion.shapeMedium : Motion.shapeExtraSmall

    color: selected ? Colors.secondary_container : Colors.surface
    radius: Motion.shapeExtraSmall
    // corners spring on the fast spatial spring (800 / 0.6)
    SpringValue {
        id: topSpring
        target: seg.first ? Motion.shapeLarge : seg._innerTarget
        stiffness: 800
        ratio: 0.6
        epsilon: 0.05
    }
    SpringValue {
        id: botSpring
        target: seg.last ? Motion.shapeLarge : seg._innerTarget
        stiffness: 800
        ratio: 0.6
        epsilon: 0.05
    }
    readonly property real topRadius: Math.max(0, topSpring.value)
    readonly property real bottomRadius: Math.max(0, botSpring.value)
    topLeftRadius: topRadius
    topRightRadius: topRadius
    bottomLeftRadius: bottomRadius
    bottomRightRadius: bottomRadius

    Behavior on color { ColorFade {} }
}
