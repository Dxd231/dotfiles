pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import qs
import qs.Components
import qs.Services

// M3 Expressive HorizontalFloatingToolbarWithFabLayout (Phase U2):
// Floats 16 px above the bottom of the Editorial Main Stage:
//   - Left/Center : 64 px full-round floating toolbar pill (`pal.surface_container_high`, Level 3 elevation)
//                   with morphing mini cover (square <-> circle when playing), SwapText title/artist,
//                   tonal source chip (Spotify / YT Music), live WavyProgress scrubber, and a
//                   ButtonGroup (15% press-expansion) for Prev / Next / Like / Volume / Supporting Pane / Expand.
//   - Right (8 px): Detached 56 px Play/Pause Toggle FAB (`pal.primary_container` rounded square <->
//                   `pal.primary` full circle when playing) following androidx ToggleFloatingActionButton.
Item {
    id: dock

    required property QtObject pal
    property bool shown: !Music.nowExpanded
    property bool volumeOpen: false
    property real _preMuteVolume: 1.0

    // Expose live track / playback state (regular properties so offscreen previews can override cleanly)
    property var track: Music.currentTrack
    property bool hasTrack: Music.hasTrack && !!track
    property bool playing: Music.playing
    property bool liked: hasTrack ? Music.isLiked(track) : false
    property string srcName: Music.currentSource

    // Track-change & like-celebration state
    readonly property string trackKey: hasTrack ? ((track.id || "") + "|" + (track.title || "")) : ""
    property string _lastTrackKey: ""
    property bool _prevLiked: false

    Component.onCompleted: {
        _lastTrackKey = trackKey;
        _prevLiked = liked;
    }

    SpringValue {
        id: coverSquish
        target: 1.0
        stiffness: 380
        ratio: 0.68
        epsilon: 0.002
        Component.onCompleted: value = 1.0
    }

    onTrackKeyChanged: {
        const changed = trackKey !== _lastTrackKey;
        _lastTrackKey = trackKey;
        _prevLiked = liked;
        if (changed && visible && trackKey !== "") {
            coverSquish.jump(0.88);
            coverSquish.target = 1.0;
        }
    }

    onLikedChanged: {
        const becameLiked = liked && !_prevLiked && trackKey !== "" && trackKey === _lastTrackKey;
        _prevLiked = liked;
        if (becameLiked && visible && shown) {
            const pt = dockLikeBtn.mapToItem(dockLikeBurst, dockLikeBtn.width / 2, dockLikeBtn.height / 2);
            dockLikeBurst.burst(pt.x, pt.y, false);
        }
    }

    // Live position & volume synced with activePlayer (CPU-gated when visible & playing)
    // ticks every frame while playing on screen: the position is worked out from the player's own
    // anchor (where it was, and when), so the bar glides instead of stepping on a poll
    property real _now: 0
    FrameAnimation {
        running: dock.playing && dock.visible && !!dock.Window.window && dock.Window.window.visible
        onTriggered: dock._now = Date.now()
    }
    readonly property real duration: hasTrack && Music.activePlayer ? Math.max(0, Music.activePlayer.length || track.duration || 0) : 0
    readonly property real position: {
        const p = Music.activePlayer;
        if (!dock.hasTrack || !p)
            return 0;
        if (dock.playing && p.anchorAt > 0) {
            void dock._now;
            const est = Math.max(0, p.anchorPos + (Date.now() - p.anchorAt) / 1000);
            return dock.duration > 0 ? Math.min(dock.duration, est) : est;
        }
        return Math.max(0, p.position || 0);
    }
    readonly property real progress: duration > 0 ? Math.max(0, Math.min(1, position / duration)) : 0
    readonly property real volume: Music.activePlayer && Music.activePlayer.volume !== undefined
        ? Math.max(0, Math.min(1, Music.activePlayer.volume)) : 1.0

    function setVolume(v) {
        const clamped = Math.max(0, Math.min(1, v));
        if (Music.activePlayer && Music.activePlayer.volume !== undefined && Music.activePlayer.volumeSupported !== false)
            Music.activePlayer.volume = clamped;
    }

    function seekFraction(f) {
        if (!hasTrack || duration <= 0 || !Music.activePlayer || Music.activePlayer.canSeek === false)
            return;
        Music.activePlayer.position = Math.max(0, Math.min(duration, f * duration));
    }

    // Spring entrance / collapse when Now Playing expands
    SpringValue {
        id: showT
        target: dock.shown ? 1 : 0
        stiffness: dock.shown ? 420 : 700
        ratio: dock.shown ? 0.78 : 0.95
        epsilon: 0.003
        Component.onCompleted: value = target
    }

    onShownChanged: if (!shown) volumeOpen = false

    implicitHeight: 64
    height: 64
    visible: showT.value > 0.01
    enabled: dock.shown
    opacity: Math.min(1, showT.value * 1.35)
    scale: 0.96 + 0.04 * showT.value
    transformOrigin: Item.Bottom
    transform: Translate { y: (1 - showT.value) * 28 }

    // Click-outside catcher for volume popover (only active when popover is open)
    MouseArea {
        visible: dock.volumeOpen
        x: -dock.x
        y: -dock.y
        width: dock.parent ? dock.parent.width : 0
        height: dock.parent ? dock.parent.height : 0
        z: 10
        onPressed: dock.volumeOpen = false
    }

    // ---- Volume Popover (M3E Slider card floating above the toolbar) ----
    Item {
        id: volPopover
        z: 20
        SpringValue {
            id: volT
            target: dock.volumeOpen ? 1 : 0
            stiffness: 560
            ratio: 0.78
            epsilon: 0.004
        }
        visible: volT.value > 0.01
        opacity: Math.min(1, volT.value * 1.4)
        scale: 0.88 + 0.12 * volT.value
        transformOrigin: Item.Bottom
        width: 248
        height: 56
        anchors {
            bottom: toolbarPill.top
            bottomMargin: 10
            right: toolbarPill.right
            rightMargin: 24
        }

        Elevation {
            anchors.fill: volCard
            radius: volCard.radius
            level: 3
        }
        Rectangle {
            id: volCard
            anchors.fill: parent
            radius: Motion.shapeExtraLarge
            color: dock.pal.surface_container_highest

            // Swallow clicks inside the popover
            MouseArea { anchors.fill: parent }

            Row {
                anchors { fill: parent; leftMargin: 12; rightMargin: 16 }
                spacing: 8

                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    size: "xs"
                    icon: dock.volume <= 0.005 ? "volume_off" : dock.volume < 0.5 ? "volume_down" : "volume_up"
                    contentColor: dock.pal.on_surface
                    onClicked: {
                        if (dock.volume > 0.01) {
                            dock._preMuteVolume = dock.volume;
                            dock.setVolume(0);
                        } else {
                            dock.setVolume(dock._preMuteVolume > 0.01 ? dock._preMuteVolume : 1.0);
                        }
                    }
                    Tooltip { text: dock.volume > 0.01 ? "Mute" : "Unmute" }
                }

                Slider {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 56
                    size: "s"
                    from: 0
                    to: 1
                    value: dock.volume
                    activeColor: dock.pal.primary
                    inactiveColor: dock.pal.secondary_container
                    bubbleColor: dock.pal.inverse_surface
                    bubbleTextColor: dock.pal.inverse_on_surface
                    valueIndicator: true
                    valueText: Math.round(dock.volume * 100) + "%"
                    onMoved: v => dock.setVolume(v)
                }
            }
        }
    }

    // ---- 1. Floating Toolbar Pill (64 px high, full-round) ----
    Elevation {
        anchors.fill: toolbarPill
        radius: toolbarPill.radius
        level: 3
    }

    Rectangle {
        id: toolbarPill
        anchors {
            left: parent.left
            right: fabHost.left
            rightMargin: 8
            verticalCenter: parent.verticalCenter
        }
        height: 64
        radius: height / 2
        color: dock.pal.surface_container_high

        // Swallow pointer events so clicks never bleed through to the scrolling stage below
        MouseArea { anchors.fill: parent }

        // Left: Track Info + Morphing Cover + Live WavyProgress (click to expand Now Playing)
        Item {
            id: trackZone
            anchors {
                left: parent.left
                leftMargin: 10
                right: controlsGroup.left
                rightMargin: 10
                top: parent.top
                bottom: parent.bottom
            }

            // Cover + Meta hit zone (top 48 px, leaving bottom 14 px for wavy seek bar)
            MouseArea {
                id: trackHit
                anchors { top: parent.top; left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 14 }
                hoverEnabled: true
                cursorShape: dock.hasTrack ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: if (dock.hasTrack) Music.nowExpanded = true
            }

            // Mini Album Cover (44 x 44, morphs square <-> circle when playing)
            Item {
                id: coverBox
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                width: 44
                height: 44

                SpringValue {
                    id: coverHover
                    target: trackHit.containsMouse && dock.hasTrack ? 1.06 : 1.0
                    stiffness: 650
                    ratio: 0.68
                    epsilon: 0.002
                }
                scale: coverHover.value * coverSquish.value

                Rectangle {
                    anchors.fill: parent
                    visible: !dock.hasTrack || !dock.track.cover
                    radius: dock.playing ? height / 2 : Motion.shapeMedium
                    color: dock.pal.surface_container_highest
                    Icon {
                        anchors.centerIn: parent
                        name: "music_note"
                        size: 20
                        color: dock.pal.on_surface_variant
                    }
                }

                ShapeMask {
                    anchors.fill: parent
                    visible: dock.hasTrack && !!dock.track.cover
                    source: dock.hasTrack ? (dock.track.cover || "") : ""
                    sourceWidth: 128
                    shape: "square"
                    activeShape: "circle"
                    active: dock.playing
                    placeholder: dock.pal.surface_container_highest
                }
            }

            // Title, Artist + Source Chip, and Micro WavyProgress
            Column {
                anchors {
                    left: coverBox.right
                    leftMargin: 12
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                }
                spacing: 2

                // Row 1: Title (editorial Kinetic Mix + tactile GRAD+ROND lift on hover)
                SwapText {
                    id: titleText
                    width: parent.width
                    value: dock.hasTrack ? (dock.track.title || "Untitled") : "Nothing playing"
                    role: "titleSmall"
                    preset: "editorial"
                    emphasized: true
                    active: trackHit.containsMouse && dock.hasTrack
                    color: dock.pal.on_surface
                    elide: Text.ElideRight
                }

                // Row 2: Artist · Source
                SwapText {
                    width: parent.width
                    value: {
                        if (!dock.hasTrack) return "Pick a song from Home, Explore, or Library";
                        const a = dock.track.artist || "";
                        const s = dock.srcName === "ytmusic" ? "YT Music" : dock.srcName ? "Spotify" : "";
                        return (a && s) ? (a + " · " + s) : (a || s);
                    }
                    role: "bodySmall"
                    color: dock.pal.on_surface_variant
                    elide: Text.ElideRight
                }

                // Row 3: Live WavyProgress micro-scrubber
                Item {
                    width: parent.width
                    height: 10
                    visible: dock.hasTrack

                    WavyProgress {
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                        height: 8
                        value: dock.progress
                        thickness: 2.5
                        amplitude: dock.playing ? 1.6 : 0
                        wavelength: 18
                        waving: dock.playing
                        showStop: false
                        activeColor: dock.pal.primary
                        trackColor: dock.pal.secondary_container
                    }

                    MouseArea {
                        anchors { fill: parent; topMargin: -3; bottomMargin: -3 }
                        cursorShape: Qt.PointingHandCursor
                        onPressed: m => dock.seekFraction(m.x / Math.max(1, width))
                        onPositionChanged: m => {
                            if (pressed)
                                dock.seekFraction(m.x / Math.max(1, width));
                        }
                    }
                }
            }
        }

        // Right: M3E ButtonGroup (press-expansion physics, 40 px icon buttons, all with Tooltips)
        ButtonGroup {
            id: controlsGroup
            anchors {
                right: parent.right
                rightMargin: 12
                verticalCenter: parent.verticalCenter
            }
            spacing: 4
            expandedRatio: 0.16

            IconButton {
                size: "s"
                icon: "skip_previous"
                enabled: dock.hasTrack
                contentColor: dock.hasTrack ? dock.pal.on_surface : Qt.alpha(dock.pal.on_surface, Motion.disabledContent)
                onClicked: Music.previous()
                Tooltip { text: "Previous"; keys: "Shift+P" }
            }

            IconButton {
                size: "s"
                icon: "skip_next"
                enabled: dock.hasTrack
                contentColor: dock.hasTrack ? dock.pal.on_surface : Qt.alpha(dock.pal.on_surface, Motion.disabledContent)
                onClicked: Music.next()
                Tooltip { text: "Next"; keys: "Shift+N" }
            }

            IconButton {
                id: dockLikeBtn
                size: "s"
                icon: "favorite"
                checkable: true
                checked: dock.liked
                enabled: dock.hasTrack
                color: dock.liked ? dock.pal.tertiary_container : "transparent"
                contentColor: !dock.hasTrack
                    ? Qt.alpha(dock.pal.on_surface, Motion.disabledContent)
                    : dock.liked ? dock.pal.on_tertiary_container : dock.pal.on_surface_variant
                onClicked: Music.toggleLike()
                Tooltip { text: dock.liked ? "Unlike" : "Like"; keys: "L" }
            }

            IconButton {
                size: "s"
                icon: dock.volume <= 0.005 ? "volume_off" : dock.volume < 0.5 ? "volume_down" : "volume_up"
                checkable: true
                checked: dock.volumeOpen
                color: dock.volumeOpen ? dock.pal.secondary_container : "transparent"
                contentColor: dock.volumeOpen ? dock.pal.on_secondary_container : dock.pal.on_surface_variant
                onClicked: dock.volumeOpen = !dock.volumeOpen
                Tooltip { text: "Volume " + Math.round(dock.volume * 100) + "%" }
                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: w => {
                        const d = (w.angleDelta.y || -w.angleDelta.x) > 0 ? 0.05 : -0.05;
                        dock.setVolume(dock.volume + d);
                    }
                }
            }

            IconButton {
                size: "s"
                icon: Music.supportingTab === "queue" ? "queue_music" : "lyrics"
                checkable: true
                checked: Music.supportingPaneOpen
                color: Music.supportingPaneOpen ? dock.pal.secondary_container : "transparent"
                contentColor: Music.supportingPaneOpen ? dock.pal.on_secondary_container : dock.pal.on_surface_variant
                onClicked: Music.supportingPaneOpen = !Music.supportingPaneOpen
                Tooltip { text: "Lyrics & Queue"; keys: "]" }
            }

            IconButton {
                size: "s"
                icon: "keyboard_arrow_up"
                enabled: dock.hasTrack
                contentColor: dock.hasTrack ? dock.pal.on_surface_variant : Qt.alpha(dock.pal.on_surface, Motion.disabledContent)
                onClicked: Music.nowExpanded = true
                Tooltip { text: "Expand Now Playing"; keys: "N" }
            }
        }
    }

    // ---- 2. Detached 56 px Play/Pause Toggle FAB (bound to dynamic `pal`) ----
    Item {
        id: fabHost
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        width: 56
        height: 56
        scale: 1 - 0.07 * fabPress.value

        SpringValue {
            id: fabPress
            target: fabBody.pressed ? 1 : 0
            stiffness: 800
            ratio: 0.6
            epsilon: 0.002
            Component.onCompleted: value = 0
        }

        SpringValue {
            id: fabCk
            target: dock.playing ? 1 : 0
            stiffness: 800
            ratio: 0.6
            epsilon: 0.002
            Component.onCompleted: value = target
        }
        readonly property real prog: Math.max(0, Math.min(1, fabCk.value))
        function mix(a, b, t) {
            return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t);
        }

        Elevation {
            anchors.fill: fabBody
            radius: fabBody.radius
            level: !fabBody.enabled ? 0 : fabBody.hovered && !fabBody.pressed ? 3 : 2
        }

        Clickable {
            id: fabBody
            anchors.fill: parent
            enabled: dock.hasTrack
            animate: !fabCk.moving
            color: enabled
                ? fabHost.mix(dock.pal.primary_container, dock.pal.primary, fabHost.prog)
                : Qt.alpha(dock.pal.on_surface, Motion.disabledContainer)
            contentColor: enabled
                ? fabHost.mix(dock.pal.on_primary_container, dock.pal.on_primary, fabHost.prog)
                : Qt.alpha(dock.pal.on_surface, Motion.disabledContent)
            // Morphs from Motion.shapeLarge (16 px) rounded square -> full circle (28 px) when playing
            restRadius: Motion.shapeLarge + (height / 2 - Motion.shapeLarge) * fabHost.prog
            pressedRadius: dock.playing ? restRadius : Motion.shapeMedium
            onClicked: Music.togglePlaying()

            Tooltip { text: dock.playing ? "Pause" : "Play"; keys: "Space" }

            // Icon crossfade & scale pop at halfway point
            readonly property string wantIcon: fabHost.prog > 0.5 ? "pause" : "play_arrow"
            property string curIcon: wantIcon
            property string prevIcon: ""
            // icon swap: the old icon shrinks out as the new one springs in (scale overshoots a little)
            readonly property real xf: fabXfAnim.value
            SpringValue {
                id: fabXfAnim
                target: 1
                stiffness: 520
                ratio: 0.72
                epsilon: 0.004
            }
            onWantIconChanged: {
                prevIcon = curIcon;
                curIcon = wantIcon;
                fabXfAnim.jump(0);
                fabXfAnim.fling(1, 0);
            }

            Icon {
                anchors.centerIn: parent
                visible: fabBody.xf < 1 && fabBody.prevIcon !== ""
                name: fabBody.prevIcon
                size: 24
                filled: true
                color: fabBody.contentColor
                fadeColor: false
                kick: false
                opacity: 1 - fabBody.xf
                scale: 1 - 0.35 * fabBody.xf
            }
            Icon {
                anchors.centerIn: parent
                name: fabBody.curIcon
                size: 24
                filled: true
                color: fabBody.contentColor
                fadeColor: false
                kick: false
                opacity: fabBody.xf
                scale: 0.65 + 0.35 * fabBody.xf
            }
        }
    }

    // Ephemeral M3E ShapeBurst celebration bursting upward from the dock Like button (CPU-gated: 0% idle)
    ShapeBurst {
        id: dockLikeBurst
        anchors { left: parent.left; right: parent.right }
        y: -96
        height: dock.height + 96
        z: 25
        directionY: -1
        spreadX: 44
        spreadY: 18
        playSound: false
        seen: dock.visible && dock.shown && !!dock.Window.window && dock.Window.window.visible
    }
}
