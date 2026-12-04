import QtQuick
import qs
import qs.Components

// What a drop here would do, in a pill by the pointer while a drag is over the window: "Move to Downloads",
// "Copy to Pictures", "Move to the Trash", "Duplicate". An inverse-surface pill (the M3 plain tooltip's colours,
// so it reads over any tile); it springs in, follows the pointer as it is, swaps its words in place and its
// width springs with them (content pinned to the leading pad, clipped).
Item {
    id: cue

    // the pointer, in this item's coordinates
    property point at
    property bool shown: false
    property string icon: "drive_file_move"
    property string text: ""

    // the words stay while the pill fades out
    property string _text: ""
    onTextChanged: if (text !== "") _text = text
    readonly property real _w: label.implicitWidth + 12 + 18 + 8 + 16
    x: Math.max(8, Math.min(at.x + 78, parent.width - pill.width - 8))
    y: Math.max(8, Math.min(at.y - 18, parent.height - pill.height - 8))
    width: pill.width
    height: pill.height

    SpringValue {
        id: grow
        target: cue._w
        stiffness: 700
        ratio: 0.9
    }
    SpringValue {
        id: pop
        target: cue.shown ? 1 : 0
        stiffness: 800
        ratio: 0.6
        epsilon: 0.002
    }

    Rectangle {
        id: pill
        width: grow.value
        height: 36
        radius: height / 2
        color: Colors.inverse_surface
        clip: true
        transformOrigin: Item.TopLeft
        scale: 0.85 + 0.15 * pop.value
        opacity: Math.min(1, pop.value * 1.5)
        visible: pop.value > 0.01

        Icon {
            id: glyph
            x: 12
            anchors.verticalCenter: parent.verticalCenter
            name: cue.icon
            size: 18
            filled: true
            color: Colors.inverse_on_surface
        }
        SwapText {
            id: label
            anchors.left: glyph.right
            anchors.leftMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            role: "labelLarge"
            emphasized: true
            value: cue._text
            color: Colors.inverse_on_surface
        }
    }
}
