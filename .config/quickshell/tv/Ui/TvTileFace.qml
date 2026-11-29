import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The face of one Home tile: a clipped rounded surface that focuses like a TV card, scaled for its size (a big
// tile grows less: `grow`), with a level-3 lift and its corners one step up (28 → 48); OK held squeezes it back
// and the corners to 20. Its children are the tile's content, clipped to the corners.
Item {
    id: face

    property bool focused: false
    property bool pressed: false
    // the focused one tells TvState where the focus is (the mini player stashes itself off a card under it)
    onFocusedChanged: if (focused) TvState.focusedCard = face; else if (TvState.focusedCard === face) TvState.focusedCard = null
    Component.onCompleted: if (focused) TvState.focusedCard = face
    Component.onDestruction: if (TvState.focusedCard === face) TvState.focusedCard = null
    // the focus scale (TV cards use 1.1; a wide tile reads as focused at much less)
    property real grow: 1.04
    property color color: Colors.surface_container_high
    default property alias content: clip.data

    SpringValue {
        id: scaleV
        target: face.focused ? (face.pressed ? 1 + (face.grow - 1) * 0.4 : face.grow) : 1
        stiffness: 800
        ratio: 0.6
        epsilon: 0.0005
    }
    SpringValue {
        id: corner
        target: face.focused ? (face.pressed ? Motion.shapeLargeIncreased : Motion.shapeExtraExtraLarge) : Motion.shapeExtraLarge
        stiffness: 800
        ratio: 0.8
        epsilon: 0.05
    }

    Item {
        anchors.fill: parent
        scale: scaleV.value
        Elevation {
            anchors.fill: parent
            level: face.focused ? 3 : 0
            radius: corner.value
        }
        ClippingRectangle {
            id: clip
            anchors.fill: parent
            radius: corner.value
            color: face.color
        }
    }
}
