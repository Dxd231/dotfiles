import QtQuick
import qs
import qs.Components

// XS (32px) bar item following M3 Expressive toggle-button shape rules:
// full pill at rest, 8px while pressed, 12px square while selected (its popup is open).
// Set `position` to make it one segment of a connected group (a Row with spacing 2): outer corners stay
// round, inner corners are 8px (4px pressed), and the selected segment rounds fully, like ConnectedButton.
Clickable {
    id: chip

    property bool danger: false // selected state uses the error container (power)
    property int horizontalPadding: 12
    property string position: "" // "" (standalone) | first | middle | last
    readonly property bool grouped: position !== ""

    readonly property real _outer: height / 2
    readonly property real _inner: innerSpring.value
    SpringValue {
        id: innerSpring
        target: chip.checked ? chip.height / 2 : chip.pressed ? Motion.shapeExtraSmall : Motion.shapeSmall
        stiffness: 380
        ratio: 0.8
    }
    topLeftRadius: !grouped ? radius : position === "first" ? _outer : _inner
    bottomLeftRadius: topLeftRadius
    topRightRadius: !grouped ? radius : position === "last" ? _outer : _inner
    bottomRightRadius: topRightRadius

    implicitHeight: 32
    height: 32
    restRadius: 16
    pressedRadius: Motion.shapeSmall
    checkedRadius: Motion.shapeMedium
    checkable: true
    color: checked ? (danger ? Colors.error_container : Colors.secondary_container) : Colors.surface_container_high
    contentColor: checked ? (danger ? Colors.on_error_container : Colors.on_secondary_container) : Colors.on_surface

    // squishes on press and swells on hover; the fast spring overshoots, so releasing bounces
    // segments only squish: swelling would push into their neighbours
    scale: scaleSpring.value
    SpringValue {
        id: scaleSpring
        target: chip.pressed ? (chip.grouped ? 0.96 : 0.93) : chip.hovered && !chip.grouped ? 1.05 : 1
        stiffness: 800
        ratio: 0.6
    }
}
