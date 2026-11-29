import QtQuick
import qs

// A small read-only label in a tonal pill (a frequency rank, an inflection, a part of speech). Not
// clickable, so it stays visibly different from a Chip.
Rectangle {
    id: pill

    property string text
    property color container: Colors.surface_container_highest
    property color content: Colors.on_surface_variant
    property bool jp: false
    // false snaps its colour and width (a card that is still being placed)
    property bool animate: true

    SpringValue {
        id: widthS
        target: label.implicitWidth + 20
        instant: !pill.animate
        stiffness: 800
        ratio: 0.6
    }

    implicitHeight: 24
    implicitWidth: widthS.value
    radius: height / 2
    color: container
    clip: true

    Behavior on color { enabled: pill.animate; ColorFade {} }

    StyledText {
        id: label
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        role: "labelMedium"
        preset: "badge"
        emphasized: true
        jp: pill.jp
        text: pill.text
        color: pill.content
    }
}
