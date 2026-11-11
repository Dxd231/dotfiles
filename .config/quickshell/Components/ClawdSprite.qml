import QtQuick
import qs

// Clawd's pixel sprite. The GIFs are drawn larger than shown and off the pixel grid, so they're smoothed
// on the way down; a new `source` pops in from a smaller size on the shell's spatial spring, and the
// sprite leans a touch while pressed.
Item {
    id: sprite

    property url source
    property real size: 96
    property bool pressed: false
    property bool playing: true
    implicitWidth: size
    implicitHeight: size

    property real pop: 1
    property real lean: pressed ? 0.94 : 1
    Behavior on lean { Spring { speed: "fast"; expressive: false } }
    property bool _animate: true
    Behavior on pop { enabled: sprite._animate; Spring { speed: "default"; expressive: false } }
    onSourceChanged: {
        _animate = false;
        pop = 0.78;
        _animate = true;
        pop = 1;
    }

    AnimatedImage {
        id: img
        anchors.fill: parent
        source: sprite.source
        smooth: true
        mipmap: false
        cache: false
        fillMode: Image.PreserveAspectFit
        // AnimatedImage drops to playing=false (stuck on frame 0) after its source changes: start it again
        // once the new image is ready
        playing: sprite.playing
        onStatusChanged: {
            if (status === Image.Ready && sprite.playing) {
                playing = false;
                playing = true;
            }
        }
        scale: Math.max(0, sprite.pop) * Math.max(0, sprite.lean)
        transformOrigin: Item.Bottom
    }
}
