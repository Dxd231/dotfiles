pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell.Services.Mpris
import qs
import qs.Components

// Now-playing chip: equalizer badge + marquee title. Scroll adjusts the player's volume.
BarChip {
    id: mpris
    // the panel builds while the pointer rests here, so the click opens it without a hitch
    onHoveredChanged: if (hovered && albumPopup) albumPopup.prewarm()

    property var player: null
    readonly property bool hasPlayer: !!player
    property var albumPopup: null
    readonly property bool playing: hasPlayer && player.playbackState === MprisPlaybackState.Playing
    property bool showVolume: false

    checked: !!albumPopup && albumPopup.isOpen
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    wheelEnabled: true
    // the chip follows its content frame for frame: the title row's own parts (loop icon, title width)
    // are sprung, and only the title <-> volume swap is sprung here, so nothing springs on a spring
    readonly property real volMix: volSpring.value
    SpringValue {
        id: volSpring
        target: mpris.showVolume ? 1 : 0
        stiffness: 380
        ratio: 0.8
    }
    implicitWidth: titleRow.implicitWidth + (volumeRow.implicitWidth - titleRow.implicitWidth) * volMix + 4 + 14
    clip: true

    onClicked: mouse => {
        if (mouse.button === Qt.LeftButton && albumPopup)
            albumPopup.isOpen = !albumPopup.isOpen;
        else if (mouse.button === Qt.MiddleButton && player)
            player.togglePlaying();
        else if (mouse.button === Qt.RightButton && player && player.loopSupported && player.canControl)
            player.loopState = player.loopState === MprisLoopState.Track ? MprisLoopState.Playlist : MprisLoopState.Track;
    }
    onScrolled: wheel => {
        if (!player)
            return;
        player.volume = Math.max(0, Math.min(1, player.volume + (wheel.angleDelta.y > 0 ? 0.05 : -0.05)));
        showVolume = true;
        volumeHide.restart();
    }

    Timer {
        id: volumeHide
        interval: 1200
        onTriggered: mpris.showVolume = false
    }

    Row {
        id: titleRow
        x: 4
        anchors.verticalCenter: parent.verticalCenter
        spacing: 0
        opacity: mpris.showVolume ? 0 : 1
        Behavior on opacity { Fade {} }

        // equalizer badge: a turning shape while playing, the sunny shape while the popup is open
        ShapeBadge {
            anchors.verticalCenter: parent.verticalCenter
            calmRest: true
            hovered: mpris.hovered
            shapeRest: "softBurst"
            shapeActive: "flower"
            active: mpris.checked
            spinning: mpris.playing
            badgeScale: mpris.pressed ? 0.85 : mpris.playing ? 1 : 0.9
            color: mpris.playing ? Colors.primary : Colors.primary_container

            Row {
                anchors.centerIn: parent
                spacing: 2
                Repeater {
                    model: 3
                    delegate: Rectangle {
                        id: eqBar
                        required property int index
                        anchors.verticalCenter: parent.verticalCenter
                        width: 3
                        radius: 1.5
                        height: 4
                        color: mpris.playing ? Colors.on_primary : Colors.on_primary_container
                        Behavior on color { ColorFade {} }

                        SequentialAnimation on height {
                            running: mpris.playing
                            loops: Animation.Infinite
                            onRunningChanged: if (!running) eqBar.height = 4
                            NumberAnimation { to: [10, 14, 8][eqBar.index]; duration: 260 + eqBar.index * 55; easing.type: Easing.InOutSine }
                            NumberAnimation { to: 4; duration: 260 + eqBar.index * 55; easing.type: Easing.InOutSine }
                        }
                    }
                }
            }
        }

        Item { width: 8; height: 1 }

        Item {
            // the slot (icon + gap) grows in beside the title, which makes way for it
            id: loopSlot
            readonly property real grow: growSpring.value
            SpringValue {
                id: growSpring
                target: mpris.hasPlayer && mpris.player.loopState === MprisLoopState.Track ? 1 : 0
                stiffness: 380
                ratio: 0.8
            }
            width: 26 * Math.max(0, grow)
            height: 18
            anchors.verticalCenter: parent.verticalCenter
            Icon {
                visible: loopSlot.grow > 0.01
                opacity: Math.max(0, Math.min(1, loopSlot.grow))
                scale: Math.max(0, loopSlot.grow)
                anchors.verticalCenter: parent.verticalCenter
                name: "repeat_one"
                size: 18
                color: Colors.primary
            }
        }

        Item {
            id: marquee
            anchors.verticalCenter: parent.verticalCenter
            readonly property real fullWidth: Math.min(title.implicitWidth, 240)
            width: Math.max(0, widthSpring.value)
            SpringValue {
                id: widthSpring
                target: marquee.fullWidth
                stiffness: 380
                ratio: 0.8
            }
            height: title.implicitHeight
            clip: true
            readonly property real overflow: Math.max(0, title.implicitWidth - fullWidth)

            // a cut-off end fades out instead of stopping mid-glyph: the right one while text runs past it,
            // the left one once the scroll has pushed text out that side; both follow the scroll frame by frame
            readonly property real fadeW: 20
            readonly property real fadeLeft: Math.max(0, Math.min(1, -title.x / fadeW))
            readonly property real fadeRight: Math.max(0, Math.min(1, (title.x + title.implicitWidth - width) / fadeW))
            layer.enabled: overflow > 0.5 || fadeRight > 0
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSpreadAtMin: 1.0
                maskThresholdMin: 0.5
                maskSource: fadeMask
            }

            Rectangle {
                id: fadeMask
                layer.enabled: true
                visible: false
                width: Math.max(1, marquee.width)
                height: Math.max(1, marquee.height)
                readonly property real edge: Math.min(0.5, marquee.fadeW / width)
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 1 - marquee.fadeLeft) }
                    GradientStop { position: fadeMask.edge; color: "black" }
                    GradientStop { position: 1.0 - fadeMask.edge; color: "black" }
                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 1 - marquee.fadeRight) }
                }
            }

            StyledText {
                id: title
                role: "labelLarge"
                jp: true
                color: mpris.contentColor
                text: mpris.hasPlayer ? (mpris.player.trackTitle || "Unknown track") : "No media"
                onTextChanged: {
                    scroll.stop();
                    x = 0;
                    if (marquee.overflow > 5)
                        scroll.restart();
                }

                SequentialAnimation {
                    id: scroll
                    loops: Animation.Infinite
                    running: marquee.overflow > 5 && mpris.hasPlayer
                    onRunningChanged: if (!running) title.x = 0
                    PauseAnimation { duration: 1800 }
                    NumberAnimation { target: title; property: "x"; to: -marquee.overflow; duration: Math.max(2000, marquee.overflow * 32) }
                    PauseAnimation { duration: 1400 }
                    NumberAnimation { target: title; property: "x"; to: 0; duration: 600; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasized }
                    PauseAnimation { duration: 500 }
                }
            }
        }
    }

    // player volume feedback while scrolling
    Row {
        id: volumeRow
        x: 4
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        opacity: mpris.showVolume ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { Fade {} }

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 24
            height: 24
            radius: Motion.shapeMedium
            color: Colors.primary_container
            Icon {
                anchors.centerIn: parent
                size: 18
                name: !mpris.hasPlayer || mpris.player.volume <= 0 ? "volume_mute" : mpris.player.volume < 0.5 ? "volume_down" : "volume_up"
                color: Colors.on_primary_container
            }
        }
        LinearProgress {
            anchors.verticalCenter: parent.verticalCenter
            width: 160
            value: mpris.hasPlayer ? mpris.player.volume : 0
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            width: 36
            horizontalAlignment: Text.AlignRight
            role: "labelLarge"
            text: Math.round((mpris.hasPlayer ? mpris.player.volume : 0) * 100) + "%"
        }
    }
}
