import QtQuick
import qs
import qs.Components
import qs.Services

// TV's one message slot (TvState.say), centred 48 px above the bottom edge: the snackbar's tokens at 10-foot size
// (docs/m3e/components.md "Snackbar"): an inverse_surface full-round 64 px pill, a 24 px icon and titleMedium text, level-3
// lift. It rises 24 px and fades in, falls back out when the message ends, and a new message while shown gives a
// small scale kick. The width springs, so the content is pinned to the left pad and clipped ("Sizing a pill").
// `overVideo` (over the player, whose controls hold the bottom): 48 px under the top edge instead, dropping in from above;
// a change while shown springs it across.
Item {
    id: toast

    property bool overVideo: false
    SpringValue {
        id: atTop
        target: toast.overVideo ? 1 : 0
        value: target
        stiffness: 300
        ratio: 0.85
        epsilon: 0.002
    }

    readonly property var msg: TvState.toast
    property string _text: ""
    property string _icon: "info"
    onMsgChanged: {
        if (!msg)
            return;
        const kick = show.value > 0.5;
        _text = msg.text;
        _icon = msg.icon;
        if (kick)
            bump.fling(1, -2.5);
    }

    readonly property real _pad: 16
    readonly property real _want: _pad + 36 + 14 + Math.ceil(label.implicitWidth) + 28

    anchors.horizontalCenter: parent.horizontalCenter
    y: (1 - atTop.value) * (parent.height - 48 - 64 + 24 * (1 - show.value)) + atTop.value * (48 - 24 * (1 - show.value))
    width: wide.value
    height: 64
    opacity: show.value
    visible: show.value > 0.01
    scale: bump.value

    SpringValue {
        id: show
        target: toast.msg ? 1 : 0
        stiffness: 420
        ratio: 0.85
        epsilon: 0.002
    }
    SpringValue {
        id: wide
        target: toast._want
        stiffness: 700
        ratio: 0.9
        epsilon: 0.3
    }
    SpringValue {
        id: bump
        target: 1
        stiffness: 800
        ratio: 0.5
        epsilon: 0.001
    }

    Elevation {
        anchors.fill: parent
        level: 3
        radius: height / 2
    }
    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Qt.alpha(Colors.inverse_surface, 0.94)
        clip: true

        Rectangle {
            x: toast._pad
            anchors.verticalCenter: parent.verticalCenter
            width: 36
            height: 36
            radius: width / 2
            color: TvState.accentContainer
            Icon {
                anchors.centerIn: parent
                name: toast._icon
                size: 20
                color: TvState.onAccentContainer
            }
        }
        StyledText {
            id: label
            x: toast._pad + 36 + 14
            anchors.verticalCenter: parent.verticalCenter
            role: "titleMedium"
            emphasized: true
            text: toast._text
            color: Colors.inverse_on_surface
        }
    }
}
