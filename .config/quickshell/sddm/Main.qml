import QtQuick
import QtQuick.Effects

// SDDM greeter: the shell's lock screen (GreeterView) over the blurred wallpaper (the palette Backdrop
// until it has loaded, or if there is none). state/bg.jpg and state/Colors.qml are written by sync.sh
// whenever the matugen palette changes.
Rectangle {
    id: root
    width: 1920
    height: 1080
    color: Colors.surface

    property real enter: 0
    Component.onCompleted: enter = 1
    Behavior on enter { NumberAnimation { duration: 700; easing.type: Easing.OutCubic } }

    Backdrop {
        anchors.fill: parent
        opacity: root.enter
    }

    Image {
        id: wallpaper
        anchors.fill: parent
        source: "state/bg.jpg"
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        visible: false
    }
    MultiEffect {
        anchors.fill: parent
        source: wallpaper
        visible: wallpaper.status === Image.Ready
        blurEnabled: true
        blur: 0.45
        blurMax: 48
        autoPaddingEnabled: false
        opacity: root.enter
    }
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Colors.surface, 0.35)
        visible: wallpaper.status === Image.Ready
        opacity: root.enter
    }

    GreeterView {
        anchors.fill: parent
    }
}
