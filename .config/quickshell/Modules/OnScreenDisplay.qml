pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import qs
import qs.Components

// Volume OSD: one pill with a morphing mute badge, an M3 Expressive medium slider,
// a big percentage and a shortcut to the full mixer.
Scope {
    id: osd

    property var volumePopup: null

    PwObjectTracker { objects: [Pipewire.defaultAudioSink] }
    readonly property var audio: Pipewire.defaultAudioSink ? Pipewire.defaultAudioSink.audio : null
    // the bar chip's boost ceiling (what the keys may raise the volume to)
    readonly property real ceiling: volumePopup ? volumePopup.maxVolume : 1
    // slider scale: 0-100%, or 0-150% with boost on or a level above 100% set elsewhere
    // (two fixed scales, so the slider doesn't rescale while it's being dragged)
    readonly property real maxVolume: ceiling > 1 || (audio && audio.volume > 1) ? 1.5 : 1
    readonly property real volume: audio ? Math.max(0, Math.min(maxVolume, audio.volume)) : 0
    readonly property bool muted: audio ? audio.muted : false
    // muted or turned all the way down: the badge shows both the same way
    readonly property bool silent: muted || volume <= 0

    property bool shown: false
    property bool ready: false // suppress the OSD for volume events fired during startup

    function show() {
        shown = true;
        hideTimer.restart();
    }
    function setVolume(v) {
        if (!audio)
            return;
        if (v > 0)
            audio.muted = false;
        // never raise past the ceiling, but don't snap down a level that's already above it
        audio.volume = Math.max(0, Math.min(maxVolume, v, Math.max(ceiling, audio.volume)));
    }

    Timer {
        id: hideTimer
        interval: 1800
        onTriggered: if (!panelHover.hovered && !slider.pressed) osd.shown = false
    }
    Timer {
        interval: 1200
        running: true
        onTriggered: osd.ready = true
    }

    Connections {
        target: osd.audio
        function onVolumeChanged() {
            if (!osd.ready)
                return;
            osd.show();
            if (!osd.muted) {
                badge.badgeScale = 1.12;
                pulseBack.restart();
            }
        }
        function onMutedChanged() { if (osd.ready) osd.show(); }
    }

    IpcHandler {
        target: "osd"
        function volumeUp(): void { osd.setVolume(osd.volume + 0.05); osd.show(); }
        function volumeDown(): void { osd.setVolume(osd.volume - 0.05); osd.show(); }
        function mute(): void { if (osd.audio) osd.audio.muted = !osd.audio.muted; osd.show(); }
        function show(): void { osd.show(); }
    }

    PanelWindow {
        WlrLayershell.namespace: "quickshell:osd"
        WlrLayershell.layer: WlrLayer.Overlay
        anchors.top: true
        exclusiveZone: 0
        visible: osd.shown || surface.opacity > 0
        implicitWidth: surface.width + 32
        implicitHeight: surface.height + 32
        color: "transparent"
        mask: Region { item: surface }

        Elevation {
            anchors.fill: surface
            radius: surface.radius
            level: 3
            opacity: surface.opacity
            scale: surface.scale
        }

        Rectangle {
            id: surface
            x: 16
            y: 8
            width: 460
            height: 72
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container
            transformOrigin: Item.Top
            opacity: osd.shown ? 1 : 0
            scale: osd.shown ? 1 : 0.9
            Behavior on opacity { Fade { speed: "default" } }
            Behavior on scale { Spring { speed: "default" } }

            HoverHandler {
                id: panelHover
                onHoveredChanged: if (!hovered) hideTimer.restart()
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 12

                // mute: the badge morphs to a calm squircle and greys out while muted
                Clickable {
                    id: muteButton
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 48
                    implicitHeight: 48
                    color: "transparent"
                    restRadius: Motion.shapeFull
                    pressedRadius: Motion.shapeMedium
                    onClicked: {
                        if (osd.audio)
                            osd.audio.muted = !osd.audio.muted;
                    }

                    ShapeBadge {
                        id: badge
                        anchors.fill: parent
                        shapeRest: osd.volume > 1 ? "sunny" : "cookie4"
                        shapeActive: "squircle"
                        active: osd.muted
                        color: osd.silent ? Colors.error_container : osd.volume > 1 ? Colors.tertiary_container : Colors.primary_container
                        Behavior on color { ColorFade {} }

                        // the shape turns like a knob with the level (half a turn per 100%), settling with overshoot
                        property real knob: osd.silent ? 0 : osd.volume * 180
                        Behavior on knob { Spring { speed: "default" } }
                        turn: knob

                        // silent (muted or at 0): it keeps turning like the workspace shape; the speed eases up and
                        // down on a spring so it never snaps
                        property real spinTarget: osd.silent ? 90 : 0
                        property real spinNow: spinTarget
                        Behavior on spinNow { Spring { speed: "slow" } }
                        spinSpeed: Math.max(0, spinNow)
                        spinning: spinTarget > 0 || spinNow > 0.5

                        Timer {
                            id: pulseBack
                            interval: 120
                            onTriggered: badge.badgeScale = 1
                        }

                        Icon {
                            anchors.centerIn: parent
                            size: 24
                            name: osd.muted ? "volume_off" : osd.volume <= 0 ? "volume_mute" : osd.volume < 0.5 ? "volume_down" : "volume_up"
                            color: osd.silent ? Colors.on_error_container : osd.volume > 1 ? Colors.on_tertiary_container : Colors.on_primary_container
                        }
                    }
                }

                Slider {
                    id: slider
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    size: "m"
                    to: osd.maxVolume
                    value: osd.muted ? 0 : osd.volume
                    activeColor: osd.muted ? Colors.outline : osd.volume > 1 ? Colors.tertiary : Colors.primary
                    onMoved: v => {
                        osd.setVolume(v);
                        osd.show();
                    }
                    onPressedChanged: if (!pressed) hideTimer.restart()
                }

                // big percentage in a fixed slot; "Off" cross-fades with the digits while muted
                Item {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.preferredWidth: 72
                    Layout.preferredHeight: pct.implicitHeight

                    Row {
                        anchors.centerIn: parent
                        spacing: 2
                        opacity: osd.muted ? 0 : 1
                        Behavior on opacity { Fade {} }

                        RollingDigits {
                            id: pct
                            pixelSize: 22
                            weight: Font.Bold
                            color: osd.volume > 1 ? Colors.tertiary : Colors.on_surface
                            text: String(Math.round(osd.volume * 100))
                        }
                        StyledText {
                            y: pct.height - height - 3
                            role: "labelLarge"
                            color: Colors.on_surface_variant
                            text: "%"
                        }
                    }
                    StyledText {
                        anchors.centerIn: parent
                        role: "titleLarge"
                        color: Colors.error
                        text: "Off"
                        opacity: osd.muted ? 1 : 0
                        Behavior on opacity { Fade {} }
                    }
                }

                IconButton {
                    Layout.alignment: Qt.AlignVCenter
                    icon: "tune"
                    onClicked: {
                        if (osd.volumePopup)
                            osd.volumePopup.show();
                        osd.shown = false;
                    }
                }
            }
        }
    }
}
