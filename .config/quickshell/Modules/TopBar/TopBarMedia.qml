pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell.Services.Mpris
import qs
import qs.Components
import qs.Services

// Leading Media pill (36 px): adaptive MediaPalette tinting, ShapeBadge 3-bar equalizer (CPU-gated),
// capped marquee title, and 100 Hz SpringValue inline volume bar on wheel scroll.
// Collapses smoothly to 0 width when no player is active.
TopBarPill {
    id: media

    property var player: null
    property var albumPopup: null
    property real maxTitleWidth: 200
    readonly property bool hasPlayer: !!player
    readonly property bool playing: hasPlayer && player.playbackState === MprisPlaybackState.Playing
    readonly property bool onScreen: visible && !!Window.window && Window.window.visible
    readonly property bool tinted: playing && MediaPalette.hasTint
    readonly property bool checkedTint: checked && MediaPalette.hasTint
    readonly property bool trackLoop: hasPlayer && player.loopSupported && player.loopState === MprisLoopState.Track
    property bool showVolume: false

    readonly property string rawTitle: {
        if (!hasPlayer)
            return "";
        const t = (player.trackTitle || "").trim();
        const a = (player.trackArtist || "").trim();
        if (t && a)
            return t + " · " + a;
        return t || a || player.identity || "Media";
    }

    onHoveredChanged: if (hovered && albumPopup) albumPopup.prewarm()

    checked: !!albumPopup && albumPopup.isOpen
    color: checked ? (checkedTint ? MediaPalette.accent : Colors.primary)
        : tinted ? MediaPalette.accentContainer
        : playing ? Colors.surface_container_highest
        : Colors.surface_container_high
    contentColor: checked ? (checkedTint ? MediaPalette.textOnAccent : Colors.on_primary)
        : tinted ? MediaPalette.textOnAccentContainer
        : Colors.on_surface
    tip: playing ? "Now playing · Middle-click pause" : "Paused · Middle-click play"
    forceTip: false

    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    wheelEnabled: true

    SpringValue {
        id: presentSv
        target: media.hasPlayer ? 1 : 0
        stiffness: 380
        ratio: 0.8
    }
    SpringValue {
        id: volMixSv
        target: media.showVolume ? 1 : 0
        stiffness: 380
        ratio: 0.8
    }
    SpringValue {
        id: titleBoxW
        target: Math.min(media.maxTitleWidth, Math.max(40, titleText.implicitWidth))
        stiffness: 380
        ratio: 0.8
    }

    readonly property real _titleRowW: 5 + badgeWrap.width + 8 + titleBoxW.value + 14
    readonly property real _volRowW: 12 + volRow.implicitWidth + 12
    readonly property real _targetW: _titleRowW + (_volRowW - _titleRowW) * volMixSv.value
    implicitWidth: Math.max(0, _targetW * presentSv.value)
    width: implicitWidth
    visible: implicitWidth > 0.5 || hasPlayer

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
        volHideTimer.restart();
    }

    Timer {
        id: volHideTimer
        interval: 1200
        onTriggered: media.showVolume = false
    }

    // ---- Title + Equalizer view ----
    Row {
        id: titleRow
        x: 5
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        opacity: media.showVolume ? 0 : 1
        Behavior on opacity { Fade {} }

        Item {
            id: badgeWrap
            width: 26
            height: 26
            anchors.verticalCenter: parent.verticalCenter

            ShapeBadge {
                anchors.centerIn: parent
                width: 26
                height: 26
                calmRest: !media.playing
                hovered: false
                ownHover: false
                shapeRest: "softBurst"
                shapeActive: "flower"
                active: media.checked
                spinning: false
                badgeScale: media.playing ? 1.0 : 0.92
                color: media.checked ? (media.checkedTint ? MediaPalette.textOnAccent : Colors.on_primary)
                    : media.tinted ? MediaPalette.accent
                    : media.playing ? Colors.primary
                    : Colors.primary_container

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
                            radius: Motion.shapeFull
                            height: 4
                            color: media.checked ? (media.checkedTint ? MediaPalette.accent : Colors.primary)
                                : media.tinted ? MediaPalette.textOnAccent
                                : media.playing ? Colors.on_primary
                                : Colors.on_primary_container
                            Behavior on color { ColorFade {} }

                            SequentialAnimation on height {
                                running: media.playing && media.onScreen
                                loops: Animation.Infinite
                                // paused: the bars sink back to rest instead of freezing at the heights they had
                                onRunningChanged: {
                                    if (running)
                                        eqRest.stop();
                                    else if (eqBar.height !== 4)
                                        eqRest.restart();
                                }
                                NumberAnimation { to: 11 - (eqBar.index % 2) * 2; duration: 240 + eqBar.index * 95; easing.type: Easing.InOutSine }
                                NumberAnimation { to: 4; duration: 220 + eqBar.index * 85; easing.type: Easing.InOutSine }
                            }
                            NumberAnimation {
                                id: eqRest
                                target: eqBar
                                property: "height"
                                to: 4
                                duration: Motion.short4
                                easing.type: Easing.OutCubic
                            }
                        }
                    }
                }
            }

            // Tiny track-loop indicator pip on the badge corner
            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                width: 8
                height: 8
                radius: Motion.shapeFull
                color: media.checked ? Colors.primary : Colors.tertiary
                scale: loopSv.value
                visible: scale > 0.01
                SpringValue {
                    id: loopSv
                    target: media.trackLoop ? 1 : 0
                    stiffness: 800
                    ratio: 0.6
                }
            }
        }

        Item {
            id: titleClip
            width: Math.max(0, Math.min(titleBoxW.value, media.width - 5 - badgeWrap.width - 8 - 14))
            height: media.pillHeight
            clip: true

            readonly property real overflow: Math.max(0, titleText.implicitWidth - width)
            // Wait for width/presence springs to settle so NumberAnimation never latches a huge
            // transient overflow while the pill is expanding (e.g. on shell reload or track change).
            readonly property bool canScroll: overflow > 4
                && media.playing
                && media.onScreen
                && !media.showVolume
                && !presentSv.moving
                && !titleBoxW.moving
                && !volMixSv.moving

            StyledText {
                id: titleText
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                emphasized: media.playing || media.checked
                jp: true
                color: media.contentColor
                text: media.rawTitle
                x: 0

                onTextChanged: {
                    titleScroll.stop();
                    titleRest.stop(); // a new title starts at 0 (the settle would carry the old offset)
                    x = 0;
                    titleScroll.running = Qt.binding(() => titleClip.canScroll);
                }
            }

            NumberAnimation {
                id: titleRest
                target: titleText
                property: "x"
                to: 0
                duration: Motion.medium2
                easing.type: Easing.OutCubic
            }
            SequentialAnimation {
                id: titleScroll
                running: titleClip.canScroll
                loops: Animation.Infinite
                // stopped mid-scroll (the title now fits): it glides home instead of jumping
                onRunningChanged: {
                    if (running)
                        titleRest.stop();
                    else if (titleText.x !== 0)
                        titleRest.restart();
                }
                PauseAnimation { duration: 1800 }
                NumberAnimation {
                    target: titleText
                    property: "x"
                    to: -titleClip.overflow
                    duration: Math.max(1800, titleClip.overflow * 28)
                    easing.type: Easing.InOutSine
                }
                PauseAnimation { duration: 1400 }
                NumberAnimation {
                    target: titleText
                    property: "x"
                    to: 0
                    duration: Math.max(1400, titleClip.overflow * 22)
                    easing.type: Easing.InOutSine
                }
            }
        }
    }

    // ---- Inline scroll-to-volume view ----
    Row {
        id: volRow
        x: 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        opacity: media.showVolume ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { Fade {} }

        Icon {
            anchors.verticalCenter: parent.verticalCenter
            size: 18
            filled: true
            name: (media.player && media.player.volume <= 0.001) ? "volume_off" : "volume_up"
            color: media.contentColor
        }
        LinearProgress {
            anchors.verticalCenter: parent.verticalCenter
            width: 76
            value: media.player ? Math.max(0, Math.min(1, media.player.volume)) : 0
            trackColor: media.checked ? Qt.alpha(media.contentColor, 0.30) : Colors.secondary_container
            activeColor: media.checked ? media.contentColor : (media.tinted ? MediaPalette.accent : Colors.primary)
        }
        RollingDigits {
            anchors.verticalCenter: parent.verticalCenter
            role: "labelLarge"
            emphasized: true
            color: media.contentColor
            text: Math.round((media.player ? media.player.volume : 0) * 100) + "%"
        }
    }
}
