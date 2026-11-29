import QtQuick
import QtQuick.Effects
import qs
import qs.Components

// A picture cropped to an M3E shape, for TV (lean: no loading sweep, frame-time spring). It rests in `restShape` and
// morphs to `focusShape` while `active` (the power menu's spring: stiffness 420, ratio 0.7). Until the picture is in
// (or with none), the shape is a `surface_container_high` plate holding `glyph`; the picture fades in over it.
Item {
    id: art

    property url source
    property string restShape: "circle"
    property string focusShape: "cookie9"
    property bool active: false
    property string glyph: "music_note"
    property int sourceSize: 512
    readonly property bool loaded: img.status === Image.Ready

    SpringValue {
        id: morph
        target: art.active ? 1 : 0
        stiffness: 420
        ratio: 0.7
        epsilon: 0.002
    }

    // the outline: a plate under the picture, and the picture's mask (a hidden MorphShape draws no outline, so the
    // mask is this visible plate, layered)
    MorphShape {
        id: plate
        anchors.fill: parent
        layer.enabled: true
        layer.smooth: true
        fromShape: art.restShape
        shape: art.focusShape
        morph: morph.value
        color: Colors.surface_container_high
    }
    Icon {
        anchors.centerIn: parent
        name: art.glyph
        size: Math.round(art.width * 0.3)
        color: Colors.on_surface_variant
        opacity: art.loaded ? 0 : 1
        visible: opacity > 0
        Behavior on opacity { Fade {} }
    }

    Item {
        anchors.fill: parent
        opacity: art.loaded ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { Fade {} }
        layer.enabled: true
        layer.smooth: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: plate
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
        }
        Image {
            id: img
            anchors.fill: parent
            source: art.source
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: art.sourceSize
            sourceSize.height: art.sourceSize
        }
    }
}
