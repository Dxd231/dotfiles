import QtQuick
import qs
import qs.Components
import qs.Services

// The item menu's tag colours (Finder's row of dots): one round swatch per colour tag on a menu row's
// surface, spread across the row. A tag every item has wears a check, one only some have a dash; hover swells
// a swatch and names the tag in a plain tooltip (inverse_surface) above it. `picked(name)` toggles it
// (Tags.toggle).
// With `pick` set (a colour key, "" = none) it is a tag's colour picker instead (the sidebar's tag menu): the
// seven colours and "No colour" (a ring), the current one checked; `picked(key)`.
Rectangle {
    id: tagRow

    // the listing entries the menu is for
    property var entries: []
    // a colour picker: the current colour key ("" = none); null = the tag row
    property var pick: null
    readonly property bool picker: pick !== null && pick !== undefined
    signal picked(string name)

    property string hoverName: ""
    property real hoverX: 0
    implicitHeight: 48
    height: implicitHeight
    radius: Motion.shapeMedium
    color: Colors.surface_container_high

    Row {
        id: swatches
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0
        Repeater {
            model: tagRow.picker ? Tags.colorKeys.concat([""]).map(k => ({ name: k ? Tags.colorNames[k] : "No colour", color: k })) : Tags.colored
            delegate: Item {
                id: sw
                required property var modelData
                readonly property string st: tagRow.picker ? (tagRow.pick === modelData.color ? "on" : "off") : Tags.state(tagRow.entries, modelData.name)
                readonly property bool ring: modelData.color === ""
                width: Math.floor((tagRow.width - 8) / Math.max(1, tagRow.picker ? 8 : Tags.colored.length))
                height: 40
                MouseArea {
                    id: swHit
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: {
                        if (containsMouse) {
                            tagRow.hoverName = sw.modelData.name;
                            tagRow.hoverX = sw.mapToItem(tagRow, sw.width / 2, 0).x;
                        }
                        else if (tagRow.hoverName === sw.modelData.name)
                            tagRow.hoverName = "";
                    }
                    onClicked: tagRow.picked(tagRow.picker ? sw.modelData.color : sw.modelData.name)
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    radius: width / 2
                    color: sw.ring ? (sw.st === "on" ? Colors.on_surface_variant : "transparent") : Tags.palette[sw.modelData.color]
                    border.width: sw.ring && sw.st !== "on" ? 2 : 0
                    border.color: Colors.on_surface_variant
                    scale: sc.value
                    SpringValue {
                        id: sc
                        target: swHit.pressed ? 0.9 : swHit.containsMouse ? 1.2 : 1
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.002
                    }
                    Icon {
                        anchors.centerIn: parent
                        name: sw.st === "some" ? "remove" : "check"
                        size: 16
                        color: Colors.surface_container_lowest
                        opacity: sw.st === "off" ? 0 : 1
                        SpringValue {
                            id: swIconScale
                            target: sw.st === "off" ? 0.4 : 1
                            stiffness: 800
                            ratio: 0.6
                            epsilon: 0.002
                        }
                        scale: swIconScale.value
                        Behavior on opacity { Fade {} }
                    }
                }
            }
        }
    }
    // the name of the swatch under the pointer, in a plain tooltip that glides between swatches
    Rectangle {
        id: tip
        z: 2
        readonly property bool on: tagRow.hoverName !== ""
        width: tipText.implicitWidth + 16
        height: 24
        radius: Motion.shapeExtraSmall
        color: Colors.inverse_surface
        y: -height + 2
        x: Math.max(0, Math.min(tagRow.width - width, tx.value - width / 2))
        SpringValue {
            id: tx
            target: tagRow.hoverX
            stiffness: 700
            ratio: 0.85
            instant: !tip.on
        }
        opacity: on ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }
        SwapText {
            id: tipText
            anchors.centerIn: parent
            role: "bodySmall"
            value: tagRow.hoverName
            color: Colors.inverse_on_surface
        }
    }
}
