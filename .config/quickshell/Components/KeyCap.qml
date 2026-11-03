import QtQuick
import qs

// A small keyboard-key label ("F", "Esc", "⌫") shown beside an action to tell which key triggers it.
// `tint` is the colour of the text on the button it sits in; the cap is a faint wash of it.
Rectangle {
    id: cap

    property string text
    property color tint: Colors.on_surface_variant
    // a bigger cap for lists of shortcuts (the cheat sheet)
    property bool large: false

    implicitHeight: large ? 28 : 20
    implicitWidth: Math.max(implicitHeight, label.implicitWidth + (large ? 16 : 10))
    radius: Motion.shapeExtraSmall
    color: Qt.alpha(tint, 0.14)
    Behavior on color { ColorFade {} }
    Behavior on implicitWidth { Spring { speed: "fast" } }

    SwapText {
        id: label
        anchors.centerIn: parent
        role: cap.large ? "labelLarge" : "labelSmall"
        emphasized: true
        value: cap.text
        color: cap.tint
        fadeColor: false
    }
}
