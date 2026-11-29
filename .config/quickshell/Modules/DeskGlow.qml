pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// While Claude uses the desk (Services/Desk), a soft tertiary glow lines every screen's edges, brightening for a
// moment on each tool call; a call the block turns away flashes it in the error colour. Fixed full-screen layer
// with an empty input mask: everything, Claude's own clicks too, passes through. Still between calls, so it costs
// nothing then; the window is hidden once the glow has faded out.
Variants {
    model: Quickshell.screens

    PanelWindow {
        id: win

        required property var modelData
        screen: modelData

        readonly property bool shown: Desk.active && !Desk.blocked

        WlrLayershell.namespace: "quickshell:deskglow"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        anchors { top: true; bottom: true; left: true; right: true }
        exclusiveZone: -1
        color: "transparent"
        mask: Region {}
        visible: glow.opacity > 0.01 || win.shown || flash.running

        Connections {
            target: Desk
            function onBeatChanged() {
                glow.tint = Desk.refused ? Colors.error : Colors.tertiary;
                flash.restart();
            }
        }

        Item {
            id: glow
            anchors.fill: parent
            property color tint: Colors.tertiary
            property real lift: 0           // the brightening on a tool call
            readonly property real thick: 4 + 3 * lift
            readonly property real alpha: 0.72 + 0.28 * lift
            opacity: win.shown || flash.running ? 1 : 0
            Behavior on opacity { Fade { speed: "slow" } }
            Behavior on tint { ColorFade {} }

            SequentialAnimation {
                id: flash
                NumberAnimation { target: glow; property: "lift"; to: 1; duration: 90; easing.type: Easing.OutQuad }
                NumberAnimation { target: glow; property: "lift"; to: 0; duration: 520; easing.type: Easing.InOutSine }
            }

            Rectangle {
                width: parent.width
                height: glow.thick
                color: Qt.alpha(glow.tint, glow.alpha)
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: glow.thick
                color: Qt.alpha(glow.tint, glow.alpha)
            }
            Rectangle {
                width: glow.thick
                height: parent.height
                color: Qt.alpha(glow.tint, glow.alpha)
            }
            Rectangle {
                anchors.right: parent.right
                width: glow.thick
                height: parent.height
                color: Qt.alpha(glow.tint, glow.alpha)
            }
        }
    }
}
