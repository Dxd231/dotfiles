import QtQuick
import qs

// M3 chip (assist / filter / input / suggestion): 32px, 8px corners.
// Filter chips show a leading check and secondary-container fill when selected.
Clickable {
    id: chip

    property string text
    property string icon
    property string kind: "assist" // assist | filter | input | suggestion
    property string trailingIcon
    property bool selected: false
    signal trailingClicked()

    readonly property bool _showCheck: kind === "filter" && selected
    readonly property string _leading: _showCheck ? "check" : icon

    implicitHeight: 32
    implicitWidth: Math.max(0, wSpring.value)
    SpringValue {
        id: wSpring
        target: row.implicitWidth + (chip._leading !== "" ? 8 : 16) + (chip.trailingIcon !== "" ? 8 : 16)
        stiffness: 800
        ratio: 0.6
        epsilon: 0.2
        instant: !chip.animate
    }
    restRadius: Motion.shapeSmall
    // elevated chip (androidx FilterChip/AssistChipTokens Elevated*): the flat chip's 1px outline is out
    // (no borders), so unselected = surface_container_low lifted by a level-1 shadow, 2 on hover
    color: selected ? Colors.secondary_container : Colors.surface_container_low
    contentColor: selected ? Colors.on_secondary_container : Colors.on_surface_variant

    Elevation {
        z: -1
        anchors.fill: parent
        radius: chip.radius
        level: chip.enabled ? (chip.hovered ? 2 : 1) : 0
    }

    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        SpringValue {
            id: rowX
            target: chip._leading !== "" ? 8 : 16
            stiffness: 800
            ratio: 0.6
            epsilon: 0.1
            instant: !chip.animate
        }
        x: rowX.value
        spacing: 8

        Icon {
            id: leadIcon
            // the check grows in and out as the chip is selected (M3 filter chip)
            readonly property bool on: chip._leading !== ""
            SpringValue {
                id: leadGrow
                target: leadIcon.on ? 1 : 0
                stiffness: 800
                ratio: 0.6
                epsilon: 0.005
                instant: !chip.animate
            }
            readonly property real grow: leadGrow.value
            visible: grow > 0.01
            width: 18 * Math.max(0, Math.min(1, grow))
            opacity: Math.max(0, Math.min(1, grow))
            scale: Math.max(0, grow)
            anchors.verticalCenter: parent.verticalCenter
            name: on ? chip._leading : "check"
            size: 18
            color: chip.selected ? Colors.on_secondary_container : (chip.kind === "assist" ? Colors.primary : Colors.on_surface_variant)
        }
        SwapText {
            anchors.verticalCenter: parent.verticalCenter
            role: "labelLarge"
            active: chip.selected || chip.pressed
            value: chip.text
            color: chip.contentColor
        }
        Icon {
            visible: chip.trailingIcon !== ""
            anchors.verticalCenter: parent.verticalCenter
            name: chip.trailingIcon
            size: 18
            color: chip.contentColor
            MouseArea {
                anchors.fill: parent
                anchors.margins: -6
                cursorShape: Qt.PointingHandCursor
                onClicked: chip.trailingClicked()
            }
        }
    }
}
