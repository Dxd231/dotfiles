import QtQuick
import qs
import qs.Components
import qs.Services

// TV's volume HUD: in TV mode the volume keys come to TV (the `tv` submap → IPC `tv volume`), and any change of the
// default output (from anywhere) shows it for 1.6 s. A tall full-round surface_container_high pill at the right
// edge, vertically centred: a primary fill (its own full-round end) rising from the bottom, the level as
// titleMedium on top and a volume glyph at the foot that turns to volume_off when muted. It slides in 24 px from the
// right edge and fades; the fill springs to each new level.
Item {
    id: hud

    readonly property var audio: TvState.audio
    readonly property real level: audio ? Math.max(0, Math.min(1, audio.volume)) : 0
    readonly property bool muted: audio ? audio.muted : false
    property bool shown: false
    // no HUD for the levels reported as the instance starts
    property bool _ready: false

    function poke() {
        if (!_ready || !TvState.live)
            return;
        shown = true;
        hold.restart();
    }

    width: 72
    height: 320
    anchors.verticalCenter: parent.verticalCenter
    x: parent.width - 64 - width + 24 * (1 - show.value)
    opacity: show.value
    visible: show.value > 0.01

    Timer {
        interval: 1200
        running: true
        onTriggered: hud._ready = true
    }
    Timer {
        id: hold
        interval: 1600
        onTriggered: hud.shown = false
    }
    Connections {
        target: hud.audio
        function onVolumeChanged() { hud.poke(); }
        function onMutedChanged() { hud.poke(); }
    }
    Connections {
        target: TvState
        function onVolumeNudged() { hud.poke(); }
    }

    SpringValue {
        id: show
        target: hud.shown ? 1 : 0
        stiffness: 420
        ratio: 0.85
        epsilon: 0.002
    }
    SpringValue {
        id: fill
        target: hud.muted ? 0 : hud.level
        stiffness: 700
        ratio: 0.9
        epsilon: 0.002
    }

    Elevation {
        anchors.fill: parent
        level: 3
        radius: width / 2
    }
    Rectangle {
        id: track
        anchors.fill: parent
        radius: width / 2
        color: Qt.alpha(Colors.secondary_container, 0.88)

        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 20
            role: "titleMedium"
            preset: "clock"
            emphasized: true
            text: hud.muted ? "Off" : Math.round(hud.level * 100)
            color: Colors.on_surface
        }
        // the fill: 8 px in from the track, full round at both ends (one step inside the track's corner)
        Item {
            id: well
            x: 8
            y: 64
            width: parent.width - 16
            height: parent.height - 64 - 8
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: Math.max(width, parent.height * fill.value)
                radius: width / 2
                color: hud.muted ? Colors.surface_container_highest : TvState.accent
                Behavior on color { ColorFade {} }

                Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: (parent.width - 28) / 2
                    name: hud.muted ? "volume_off" : hud.level < 0.4 ? "volume_down" : "volume_up"
                    size: 28
                    color: hud.muted ? Colors.on_surface_variant : TvState.onAccent
                }
            }
        }
    }
}
