import QtQuick
import qs
import qs.Components
import qs.Services

// A tag as an M3 chip (32 px, small corners, labelLarge) led by its colour dot. `kind: "filter"` (the search
// chips): selected fills secondary_container and the dot swells into a round check in the tag's colour.
// `kind: "input"` (the tag card's field): a trailing × takes the tag off.
Clickable {
    id: chip

    property string tag
    property string kind: "filter"
    property bool selected: false
    signal removeClicked()

    readonly property color tint: Tags.colorOf(tag)
    readonly property bool ring: tint.a === 0
    readonly property bool _check: kind === "filter" && selected

    implicitHeight: 32
    implicitWidth: ws.value
    SpringValue {
        id: ws
        target: row.implicitWidth + 8 + (chip.kind === "input" ? 8 : 16)
        stiffness: 800
        ratio: 0.8
        epsilon: 0.05
    }
    clip: true
    restRadius: Motion.shapeSmall
    color: selected ? Colors.secondary_container : Colors.surface_container_low
    contentColor: selected ? Colors.on_secondary_container : Colors.on_surface_variant

    Row {
        id: row
        x: 8
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8

        // the dot (10 px), or the round check (18 px) it swells into
        Item {
            width: 18
            height: 18
            anchors.verticalCenter: parent.verticalCenter
            Rectangle {
                anchors.centerIn: parent
                width: sz.value
                height: width
                radius: width / 2
                color: chip.ring ? (chip._check ? chip.contentColor : "transparent") : chip.tint
                border.width: chip.ring && !chip._check ? 1.5 : 0
                border.color: chip.contentColor
                SpringValue {
                    id: sz
                    target: chip._check ? 18 : 10
                    stiffness: 800
                    ratio: 0.6
                    epsilon: 0.01
                }
                Icon {
                    anchors.centerIn: parent
                    name: "check"
                    size: 14
                    color: Colors.surface_container_lowest
                    opacity: chip._check ? 1 : 0
                    SpringValue {
                        id: ckScale
                        target: chip._check ? 1 : 0.4
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.002
                    }
                    scale: ckScale.value
                    Behavior on opacity { Fade {} }
                }
            }
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            role: "labelLarge"
            preset: "badge"
            text: chip.tag
            color: chip.contentColor
        }
        Icon {
            visible: chip.kind === "input"
            anchors.verticalCenter: parent.verticalCenter
            name: "close"
            size: 18
            color: chip.contentColor
            MouseArea {
                anchors.fill: parent
                anchors.margins: -6
                cursorShape: Qt.PointingHandCursor
                onClicked: chip.removeClicked()
            }
        }
    }
}
