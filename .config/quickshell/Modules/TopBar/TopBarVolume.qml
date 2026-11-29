pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.Pipewire
import qs
import qs.Components

// Trailing Volume segment (first in Quick Toggles connected ButtonGroup).
// Icon-only at rest; wheel scroll smoothly expands it to reveal LinearProgress + rolling %.
// Left: mixer popup · Middle: mute · Right: toggle 150% boost ceiling.
TopBarPill {
    id: vol

    property var popup: null
    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property var audio: sink ? sink.audio : null
    readonly property real volume: audio ? audio.volume : 0
    readonly property bool muted: audio ? audio.muted : false
    readonly property bool boostEnabled: !!popup && popup.boostEnabled
    readonly property real maxVolume: boostEnabled ? 1.5 : 1.0
    property bool showIndicator: false

    readonly property string iconName: muted ? "volume_off"
        : volume <= 0 ? "volume_mute"
        : volume < 0.5 ? "volume_down"
        : "volume_up"

    PwObjectTracker { objects: [vol.sink] }

    function changeVolume(delta) {
        if (!audio)
            return;
        if (delta > 0)
            audio.muted = false;
        audio.volume = Math.max(0, Math.min(maxVolume, audio.volume + delta));
    }
    function flash() {
        showIndicator = true;
        hideTimer.restart();
    }

    segmentPosition: "first"
    checked: !!popup && popup.isOpen
    color: checked ? Colors.primary
        : muted ? Colors.error_container
        : Colors.surface_container_high
    contentColor: checked ? Colors.on_primary
        : muted ? Colors.on_error_container
        : Colors.on_surface
    tip: muted ? "Volume · Muted" : "Volume · " + Math.round(volume * 100) + "%"
    forceTip: !showIndicator

    acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
    wheelEnabled: true

    SpringValue {
        id: widthSv
        target: vol.showIndicator ? 12 + row.implicitWidth + 12 : vol.pillHeight
        stiffness: 380
        ratio: 0.8
    }
    implicitWidth: Math.max(pillHeight, widthSv.value)

    onClicked: mouse => {
        if (mouse.button === Qt.RightButton) {
            if (popup)
                popup.boostEnabled = !popup.boostEnabled;
            if (audio && audio.volume > maxVolume)
                audio.volume = maxVolume;
            flash();
        } else if (mouse.button === Qt.MiddleButton && audio) {
            audio.muted = !audio.muted;
        } else if (popup) {
            popup.toggle();
        }
    }
    onScrolled: wheel => {
        changeVolume(wheel.angleDelta.y > 0 ? 0.05 : -0.05);
        flash();
    }

    Timer {
        id: hideTimer
        interval: 2000
        onTriggered: vol.showIndicator = false
    }

    Row {
        id: row
        x: rowXSv.value
        SpringValue {
            id: rowXSv
            target: vol.showIndicator ? 12 : Math.round((vol.pillHeight - 20) / 2)
            stiffness: 380
            ratio: 0.8
        }
        anchors.verticalCenter: parent.verticalCenter
        spacing: 6

        Icon {
            anchors.verticalCenter: parent.verticalCenter
            size: 20
            name: vol.iconName
            filled: true
            color: vol.contentColor
            scale: iconScaleSv.value
            SpringValue {
                id: iconScaleSv
                target: vol.pressed ? 0.90 : (vol.hovered || vol.showIndicator) ? 1.12 : 1.0
                stiffness: 760
                ratio: 0.62
                epsilon: 0.001
            }
        }

        LinearProgress {
            anchors.verticalCenter: parent.verticalCenter
            width: 84
            value: vol.muted ? 0 : vol.volume / vol.maxVolume
            trackColor: vol.checked ? Qt.alpha(Colors.on_primary, 0.35) : Colors.secondary_container
            activeColor: vol.checked ? Colors.on_primary
                : vol.boostEnabled && vol.volume > 1 ? Colors.tertiary
                : Colors.primary
            opacity: vol.showIndicator ? 1 : 0
            Behavior on opacity { Fade {} }
        }

        Item {
            anchors.verticalCenter: parent.verticalCenter
            width: 36
            height: pctDigits.implicitHeight
            opacity: vol.showIndicator ? 1 : 0
            Behavior on opacity { Fade {} }
            RollingDigits {
                id: pctDigits
                anchors.right: parent.right
                role: "labelLarge"
                emphasized: false
                color: vol.contentColor
                text: Math.round(vol.volume * 100) + "%"
            }
        }
    }
}
