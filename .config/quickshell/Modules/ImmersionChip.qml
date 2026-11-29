import QtQuick
import qs
import qs.Components

// A small read-only pill of facts on the immersion/jimaku card: "Ep 3", "SRT", "96% known", "Cleaned 中日 subs".
Rectangle {
    id: chip

    property string text
    property string icon
    // { known, learning } (0..1): a tiny three-way wavy ring in place of the icon
    property var ring: null
    property color tint: Colors.surface_container_highest
    property color ink: Colors.on_surface_variant

    readonly property int padLeft: (icon !== "" || ring !== null) ? 8 : 12
    readonly property int padRight: 12

    implicitHeight: 26
    implicitWidth: Math.max(0, wSv.value)
    clip: true
    SpringValue { id: wSv; target: chip.padLeft + row.implicitWidth + chip.padRight; stiffness: 800; ratio: 0.6; epsilon: 0.2 }
    radius: height / 2
    color: tint
    Behavior on color { ColorFade {} }
    Appear { frameSpring: true }

    Row {
        id: row
        anchors.left: parent.left
        anchors.leftMargin: chip.padLeft
        anchors.verticalCenter: parent.verticalCenter
        spacing: 5
        WavyRing {
            opacity: chip.ring !== null ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { Fade {} }
            anchors.verticalCenter: parent.verticalCenter
            width: 16
            height: 16
            thickness: 3
            amplitude: 0.5
            waves: 8
            gap: 44
            value: chip.ring ? chip.ring.known : 0
            secondValue: chip.ring ? chip.ring.learning : 0
            activeColor: chip.ink
            secondColor: Colors.secondary
            trackColor: Qt.alpha(chip.ink, 0.28)
        }
        Icon {
            opacity: chip.icon !== "" && chip.ring === null ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { Fade {} }
            anchors.verticalCenter: parent.verticalCenter
            size: 14
            name: chip.icon
            color: chip.ink
        }
        SwapText {
            anchors.verticalCenter: parent.verticalCenter
            role: "labelMedium"
            emphasized: true
            preset: "badge"
            color: chip.ink
            value: chip.text
        }
    }
}
