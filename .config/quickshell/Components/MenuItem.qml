import QtQuick
import qs

// One row of an M3 Expressive menu, a vertical connected group: place the rows of a group in a Column with
// spacing 2. Outer corners are medium, inner ones extra small; a pressed row tightens, a hovered one rounds
// off on a spring. `tone: "error"` marks a destructive action.
Clickable {
    id: item

    property string text
    property string icon
    property string position: "middle" // first | middle | last | only
    // normal | error
    property string tone: "normal"

    readonly property real _outer: Motion.shapeMedium
    property real _inner: pressed ? Motion.shapeSmall : hovered ? Motion.shapeMedium : Motion.shapeExtraSmall
    Behavior on _inner { Spring {} }

    implicitHeight: 44
    implicitWidth: row.implicitWidth + 32
    restRadius: _outer
    pressedRadius: _outer
    topLeftRadius: position === "first" || position === "only" ? _outer : _inner
    topRightRadius: topLeftRadius
    bottomLeftRadius: position === "last" || position === "only" ? _outer : _inner
    bottomRightRadius: bottomLeftRadius
    color: Colors.surface_container_high
    contentColor: tone === "error" ? Colors.error : Colors.on_surface

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        x: 16
        spacing: 12
        Icon {
            visible: item.icon !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: item.icon
            size: 20
            color: item.tone === "error" ? Colors.error : Colors.on_surface_variant
            fadeColor: false
        }
        SwapText {
            anchors.verticalCenter: parent.verticalCenter
            role: "labelLarge"
            value: item.text
            color: item.contentColor
            fadeColor: false
        }
    }
}
