import QtQuick
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.Components

// The mode splash between Desktop and TV (SteamOS's switch between Desktop and Game mode), drawn by shell.qml's
// switch. Entering: a still of the desktop (`grab()` takes it while the window is still clear) sinks to 0.92 into
// a dark room and rounds its corners (`sink`), then the surface covers it with a big morphing shape holding the
// mode's glyph and name (`cover`) while the home loads; the home rises over it. Leaving: the cover comes up over the
// sinking home, then `recede` shrinks the whole splash a little as it fades, showing the live desktop again.
Item {
    id: splash

    // "tv" or "desktop": the mode being switched to
    property string mode: "tv"
    // 0..1: the desktop still sinks into the dark
    property real sink: 0
    // 0..1: the surface, shape and name cover the screen
    property real cover: 0
    // leaving: the splash shrinks as it fades instead of the shape growing in
    property bool recede: false
    property var screen: null
    // the morph runs only while the splash is up (no idle loop behind the home)
    readonly property bool _running: cover > 0.01 && visible

    readonly property bool hasSnapshot: snap.hasContent
    function grab() { snap.captureFrame(); }
    // the still is in use (shell.qml sets it for the entrance; capturing needs the view on screen)
    property bool snapOn: false

    visible: snapOn || sink > 0.002 || cover > 0.002

    // the dark room the desktop sinks into
    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: splash.snapOn ? Math.min(1, splash.sink * 1.4) : 0
    }
    // the desktop still
    ClippingRectangle {
        anchors.centerIn: parent
        width: parent.width
        height: parent.height
        scale: 1 - 0.08 * splash.sink
        radius: Motion.shapeExtraLarge * splash.sink
        color: "transparent"
        opacity: splash.snapOn ? 1 - 0.45 * splash.sink : 0
        visible: splash.snapOn

        ScreencopyView {
            id: snap
            anchors.fill: parent
            captureSource: splash.screen
            live: false
        }
    }

    // the cover: surface, shape, name
    Item {
        anchors.fill: parent
        opacity: Math.min(1, splash.cover * 1.25)
        scale: splash.recede ? 0.94 + 0.06 * splash.cover : 1
        visible: opacity > 0.002

        Rectangle {
            anchors.fill: parent
            color: Colors.surface
        }

        Item {
            id: mark
            anchors.centerIn: parent
            anchors.verticalCenterOffset: -40
            width: 320
            height: 320
            scale: splash.recede ? 1 : 0.5 + 0.5 * splash.cover
            rotation: splash.recede ? 0 : -30 * (1 - splash.cover)

            MorphShape {
                id: shape
                anchors.fill: parent
                color: Colors.primary_container
                shape: "cookie9"
                fromShape: "sunny"
                morph: 1
            }
            Icon {
                anchors.centerIn: parent
                name: splash.mode === "tv" ? "tv" : "desktop_windows"
                size: 136
                color: Colors.on_primary_container
            }
        }
        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: mark.bottom
            anchors.topMargin: 40 + 24 * (1 - splash.cover)
            role: "displayLarge"
            preset: "hero"
            emphasized: true
            text: splash.mode === "tv" ? "TV" : "Desktop"
            color: Colors.on_surface
        }
    }

    // the shape steps through a short sequence while the splash holds (soft burst → cookie → sunny → …)
    readonly property var _seq: ["cookie9", "softBurst", "sunny", "cookie4", "pentagon"]
    property int _at: 0
    Timer {
        interval: 700
        repeat: true
        running: splash._running
        onTriggered: {
            shape.fromShape = shape.shape;
            splash._at = (splash._at + 1) % splash._seq.length;
            shape.shape = splash._seq[splash._at];
            shape.morph = 0;
            morphIn.restart();
        }
    }
    NumberAnimation {
        id: morphIn
        target: shape
        property: "morph"
        to: 1
        duration: Motion.expressiveDefaultSpatialDuration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.expressiveDefaultSpatial
    }
}
