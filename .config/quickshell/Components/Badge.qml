import QtQuick
import qs

// M3 badge: 6px dot when `text` is empty, otherwise a 16px pill with labelSmall text.
Rectangle {
    id: badge

    property string text
    property color textColor: Colors.on_error

    readonly property bool large: text !== ""
    implicitHeight: large ? 16 : 6
    implicitWidth: large ? Math.max(16, label.implicitWidth + 8) : 6
    width: Math.max(0, wSpring.value)
    height: Math.max(0, hSpring.value)
    SpringValue { id: wSpring; target: badge.implicitWidth; stiffness: 800; ratio: 0.6; epsilon: 0.1 }
    SpringValue { id: hSpring; target: badge.implicitHeight; stiffness: 800; ratio: 0.6; epsilon: 0.1 }
    Behavior on color { ColorFade {} }
    radius: height / 2
    color: Colors.error

    StyledText {
        id: label
        opacity: badge.large ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { Fade {} }
        anchors.centerIn: parent
        role: "labelSmall"
        text: badge.text
        color: badge.textColor
    }
}
