pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Now playing: cookie-shaped spinning artwork (drag or scroll it to seek), wavy progress,
// an M3 Expressive button group for transport, and an attached lyrics pane.
PanelWindow {
    id: win

    property var player: null
    property var players: []
    property bool hasPlayer: !!player
    signal selectPlayer(var target)
    property real discSpinSpeed: 0.62
    property bool isOpen: false
    // the bar chip it drops from; the panel lines up under it (picked when it opens) and the lyrics
    // grow out to the right
    property Item anchorItem: null
    property real anchorX: width / 2
    property bool showLyrics: false
    property bool pickerOpen: false
    readonly property bool multiPlayer: !!players && players.length > 1
    readonly property bool playing: hasPlayer && player.playbackState === MprisPlaybackState.Playing
    readonly property string artUrl: hasPlayer && player.trackArtUrl ? player.trackArtUrl : ""
    readonly property bool hasArt: artA.status === Image.Ready || artB.status === Image.Ready
    readonly property color fgMain: hasArt ? "#FFFFFF" : textOnAccentContainer
    readonly property color fgSub: Qt.alpha(fgMain, 0.78)
    readonly property color chipBg: hasArt ? Qt.alpha(Colors.scrim, 0.42) : Qt.alpha(textOnAccentContainer, 0.14)

    function formatTime(seconds) {
        if (isNaN(seconds) || seconds < 0)
            return "0:00";
        const s = Math.floor(seconds % 60);
        return Math.floor(seconds / 60) + ":" + (s < 10 ? "0" : "") + s;
    }

    // ---- entrance: the pieces pop in one after another (reset once the window is hidden) ----
    property int stage: 0
    onVisibleChanged: if (!visible) stage = 0
    Timer {
        id: stageTimer
        interval: 75
        repeat: true
        onTriggered: {
            win.stage += 1;
            if (win.stage >= 6)
                stop();
        }
    }

    // ---- track change: cover shape morphs with overshoot, the text slides over ----
    readonly property string titleNow: hasPlayer && player.trackTitle ? player.trackTitle : "No media"
    readonly property string artistNow: hasPlayer ? (player.trackArtist || "") : ""
    readonly property string trackKey: titleNow + "\n" + artistNow
    property string shownTitle: titleNow
    property string shownArtist: artistNow
    property int slideDir: 1                 // 1 sends the old text left, -1 right
    property int nextDir: 1                  // set by "previous" so the next change slides the other way

    // cover-art-derived paired M3E palette (falls back to Colors.primary* on grey/missing art)
    readonly property color accent: MediaPalette.accent
    readonly property color textOnAccent: MediaPalette.textOnAccent
    readonly property color accentContainer: MediaPalette.accentContainer
    readonly property color textOnAccentContainer: MediaPalette.textOnAccentContainer

    onTrackKeyChanged: {
        if (!isOpen) {
            shownTitle = titleNow;
            shownArtist = artistNow;
            return;
        }
        slideDir = nextDir;
        nextDir = 1;
        textSwap.restart();
        discSquishSpring.jump(0.86);
        discSquishSpring.target = 1;
    }

    SpringValue {
        id: playRotSpring
        target: 0
        stiffness: 500
        ratio: 0.7
        epsilon: 0.2
    }
    SpringValue {
        id: playIconScaleSpring
        target: 1
        stiffness: 500
        ratio: 0.7
        epsilon: 0.002
    }

    onPlayingChanged: {
        if (!isOpen)
            return;
        playRotSpring.jump(-90);
        playRotSpring.target = 0;
        playIconScaleSpring.jump(0.4);
        playIconScaleSpring.target = 1;
    }

    onIsOpenChanged: {
        if (isOpen) {
            if (anchorItem)
                anchorX = anchorItem.mapToItem(null, anchorItem.width / 2, 0).x;
            shownTitle = titleNow;
            shownArtist = artistNow;
            stage = 0;
            stageTimer.restart();
            pickerOpen = false;
            showLyrics = lyricViewer.hasLyrics && !lyricViewer.loading;
        } else {
            pickerOpen = false;
            // commit any in-flight scrub so the seek isn't lost and playback resumes
            if (discMouseArea.wheelSeeking)
                discMouseArea.commitWheel();
            if (discMouseArea.isDragging)
                discMouseArea.endDrag();
        }
    }

    WlrLayershell.namespace: "quickshell:mpris_popup"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: isOpen ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    readonly property real _alpha: Math.max(0, Math.min(1, alphaSv.value))
    readonly property real _scaleX: 0.84 + 0.16 * openSv.value
    readonly property real _scaleY: 0.78 + 0.22 * openSv.value
    readonly property real _dropY: (1 - openSv.value) * -14
    readonly property real anchorOriginX: Math.max(24, Math.min(panel.width - 24, win.anchorX - panel.x))
    visible: (isOpen || _alpha > 0.01 || openSv.moving || alphaSv.moving) && hasPlayer
    color: "transparent"
    anchors { top: true; left: true; right: true }
    exclusiveZone: 0
    implicitHeight: panel.height + 56
    mask: Region {
        x: Math.round(panel.x)
        y: Math.round(panel.y)
        width: Math.round(panel.width)
        height: Math.round(panel.height)
    }

    SpringValue {
        id: openSv
        target: win.isOpen ? 1 : 0
        stiffness: win.isOpen ? 460 : 880
        ratio: win.isOpen ? 0.75 : 1.0
        epsilon: 0.002
    }
    SpringValue {
        id: alphaSv
        target: win.isOpen ? 1 : 0
        stiffness: win.isOpen ? 2200 : 3200
        ratio: 1.0
        epsilon: 0.005
    }

    HyprlandFocusGrab {
        windows: [win]
        active: win.visible && win.isOpen
        onCleared: win.isOpen = false
    }

    // Grounded cinema drop shadow (soft wide ambient + crisp key contact), matching BarPopup Expressive Anchor Bloom
    Item {
        x: panel.x
        y: panel.y
        width: panel.width
        height: panel.height
        opacity: win._alpha
        transform: [
            Scale {
                origin.x: win.anchorOriginX
                origin.y: 0
                xScale: win._scaleX
                yScale: win._scaleY
            },
            Translate {
                y: win._dropY
            }
        ]

        RectangularShadow {
            anchors.fill: parent
            radius: panel.radius
            offset.y: 12
            blur: 32
            spread: 2
            color: Qt.alpha(Colors.shadow, 0.28)
        }
        RectangularShadow {
            anchors.fill: parent
            radius: panel.radius
            offset.y: 4
            blur: 10
            spread: 0
            color: Qt.alpha(Colors.shadow, 0.36)
        }
    }

    ClippingRectangle {
        id: panel
        SpringValue {
            id: widthSv
            target: 368 + (win.showLyrics ? 400 : 0)
            stiffness: 380
            ratio: 0.85
            epsilon: 0.5
        }
        x: Math.max(32, Math.min(win.width - width - 32, win.anchorX - 184))
        y: 6
        width: Math.max(368, widthSv.value)
        height: 548
        radius: Math.max(Motion.shapeExtraLargeIncreased, Motion.shapeExtraLargeIncreased + (1 - openSv.value) * 10)
        color: win.hasArt ? "transparent" : Qt.alpha(win.accentContainer, 0.84)
        Behavior on color { ColorFade { speed: "slow" } }
        opacity: win._alpha
        transform: [
            Scale {
                origin.x: win.anchorOriginX
                origin.y: 0
                xScale: win._scaleX
                yScale: win._scaleY
            },
            Translate {
                y: win._dropY
            }
        ]

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onWheel: wheel => wheel.accepted = true
        }

        Item {
            anchors.fill: parent
            focus: win.isOpen
            Keys.onEscapePressed: {
                if (win.pickerOpen)
                    win.pickerOpen = false;
                else
                    win.isOpen = false;
            }
        }

        // ---- crisp full-bleed album artwork backdrop, cross-faded between tracks ----
        Item {
            id: backdrop
            anchors.fill: parent

            readonly property string target: win.artUrl
            property bool useA: true
            onTargetChanged: {
                const next = useA ? artB : artA;
                next.source = target;
                if (!target || next.status === Image.Ready)
                    useA = !useA;
            }
            Component.onCompleted: artA.source = target

            Image {
                id: artA
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
                sourceSize: Qt.size(512, 512)
                opacity: backdrop.useA && source != "" ? 0.78 : 0
                Behavior on opacity { Fade { speed: "slow" } }
                onStatusChanged: if (status === Image.Ready && !backdrop.useA && source == backdrop.target) backdrop.useA = true
            }
            Image {
                id: artB
                anchors.fill: parent
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                smooth: true
                sourceSize: Qt.size(512, 512)
                opacity: !backdrop.useA && source != "" ? 0.78 : 0
                Behavior on opacity { Fade { speed: "slow" } }
                onStatusChanged: if (status === Image.Ready && backdrop.useA && source == backdrop.target) backdrop.useA = false
            }
        }
        // Flat dimmed tonal scrim across the full artwork (translucent so Hyprland blur breathes through)
        Rectangle {
            anchors.fill: parent
            color: win.hasArt
                ? Qt.tint(Qt.alpha(Colors.scrim, 0.52), Qt.alpha(win.accentContainer, 0.22))
                : "transparent"
            Behavior on color { ColorFade { speed: "slow" } }
        }

        // ---------------------------------------------------------------- player
        Item {
            id: playerPane
            width: 368
            height: parent.height

            Row {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 16
                z: 20
                spacing: 8
                opacity: win.stage >= 2 ? 1 : 0
                Behavior on opacity { Fade { speed: "default" } }

                IconButton {
                    icon: Lyrics.pillEnabled ? "subtitles" : "subtitles_off"
                    checkable: true
                    checked: Lyrics.pillEnabled
                    color: Lyrics.pillEnabled ? win.accent : win.chipBg
                    contentColor: Lyrics.pillEnabled ? win.textOnAccent : win.fgMain
                    enabled: lyricViewer.hasLyrics && Lyrics.synced && !lyricViewer.loading
                    opacity: enabled ? 1 : 0.45
                    onClicked: {
                        Lyrics.pillEnabled = !Lyrics.pillEnabled;
                        UiCues.play(Lyrics.pillEnabled ? "toggle_on" : "toggle_off");
                    }
                    Tooltip { below: true; text: Lyrics.pillEnabled ? "Hide floating lyrics" : "Floating lyrics" }
                }

                IconButton {
                    icon: "lyrics"
                    checkable: true
                    checked: win.showLyrics
                    color: win.showLyrics ? win.accent : win.chipBg
                    contentColor: win.showLyrics ? win.textOnAccent : win.fgMain
                    enabled: lyricViewer.hasLyrics && !lyricViewer.loading
                    opacity: enabled ? 1 : 0.45
                    onClicked: win.showLyrics = !win.showLyrics
                    Tooltip { below: true; text: win.showLyrics ? "Hide lyrics" : "Show lyrics" }
                }
            }

            // Interactive player switcher pill (plain Rectangle so StateLayer never bleeds corners)
            Rectangle {
                id: playerPill
                x: 16
                y: 16
                z: 20
                height: 38
                width: Math.min(216, chipRow.implicitWidth + 20)
                radius: height / 2
                clip: true
                color: win.pickerOpen ? win.accent : win.chipBg
                Behavior on color { ColorFade {} }
                visible: win.hasPlayer
                opacity: win.stage >= 2 ? 1 : 0
                Behavior on opacity { Fade { speed: "default" } }

                StateLayer {
                    hovered: win.multiPlayer && playerPillMouse.containsMouse
                    pressed: win.multiPlayer && playerPillMouse.pressed
                    color: win.pickerOpen ? win.textOnAccent : win.fgMain
                }

                Row {
                    id: chipRow
                    anchors.verticalCenter: parent.verticalCenter
                    x: 7
                    spacing: 8

                    ShapeBadge {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 24
                        height: 24
                        shapeRest: "circle"
                        shapeActive: "sunny"
                        calmRest: false
                        ownHover: false
                        active: win.playing
                        color: win.pickerOpen ? win.textOnAccent : win.accent
                        Icon {
                            anchors.centerIn: parent
                            name: win.playing ? "graphic_eq" : "music_note"
                            size: 14
                            filled: true
                            color: win.pickerOpen ? win.accent : win.textOnAccent
                        }
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, 168)
                        elide: Text.ElideRight
                        role: "labelLarge"
                        emphasized: true
                        preset: win.playing ? "live" : "badge"
                        active: win.playing
                        color: win.pickerOpen ? win.textOnAccent : win.fgMain
                        text: win.hasPlayer ? (win.player.identity || "Player") : ""
                    }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        visible: win.multiPlayer
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelSmall"
                            emphasized: true
                            color: Qt.alpha(win.pickerOpen ? win.textOnAccent : win.fgMain, 0.78)
                            text: (Math.max(0, win.players.indexOf(win.player)) + 1) + "/" + win.players.length
                        }
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "expand_more"
                            size: 16
                            color: win.pickerOpen ? win.textOnAccent : win.fgMain
                            SpringValue {
                                id: chevronSv
                                target: win.pickerOpen ? 180 : 0
                                stiffness: 450
                                ratio: 0.78
                            }
                            rotation: chevronSv.value
                        }
                    }
                }

                MouseArea {
                    id: playerPillMouse
                    anchors.fill: parent
                    hoverEnabled: win.multiPlayer
                    enabled: win.multiPlayer
                    cursorShape: win.multiPlayer ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: win.pickerOpen = !win.pickerOpen
                }
            }

            // Inline multi-player switcher dropdown card (only visible when 2+ players & user clicked header pill)
            Item {
                id: pickerWrap
                x: 16
                y: 60
                z: 40
                width: playerPane.width - 32
                SpringValue {
                    id: pickerSv
                    target: win.pickerOpen && win.multiPlayer ? 1 : 0
                    stiffness: 420
                    ratio: 0.82
                    epsilon: 0.002
                }
                height: pickerCol.implicitHeight * pickerSv.value
                opacity: Math.max(0, Math.min(1, pickerSv.value * 1.4))
                visible: pickerSv.value > 0.01
                clip: true

                Elevation {
                    anchors.fill: pickerCard
                    radius: pickerCard.radius
                    level: 3
                }
                Rectangle {
                    id: pickerCard
                    width: parent.width
                    height: pickerCol.implicitHeight
                    radius: Motion.shapeLargeIncreased
                    color: Qt.tint(Qt.alpha(Colors.surface_container_high, 0.96), Qt.alpha(win.accentContainer, 0.16))

                    Column {
                        id: pickerCol
                        width: parent.width
                        padding: 6
                        spacing: 4

                        Repeater {
                            model: win.players
                            delegate: Rectangle {
                                id: pRow
                                required property var modelData
                                required property int index
                                readonly property bool isSel: modelData === win.player
                                width: pickerCol.width - 12
                                height: 42
                                radius: height / 2
                                clip: true
                                color: isSel ? win.accent : "transparent"
                                Behavior on color { ColorFade {} }

                                StateLayer {
                                    hovered: pRowMouse.containsMouse
                                    pressed: pRowMouse.pressed
                                    color: pRow.isSel ? win.textOnAccent : Colors.on_surface
                                }

                                Row {
                                    anchors.fill: parent
                                    anchors.leftMargin: 12
                                    anchors.rightMargin: 12
                                    spacing: 10

                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: pRow.modelData && pRow.modelData.playbackState === MprisPlaybackState.Playing ? "graphic_eq" : "music_note"
                                        size: 18
                                        filled: true
                                        color: pRow.isSel ? win.textOnAccent : win.accent
                                    }
                                    Column {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: parent.width - 28 - (pRow.isSel ? 24 : 0)
                                        StyledText {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            role: "labelLarge"
                                            emphasized: true
                                            color: pRow.isSel ? win.textOnAccent : Colors.on_surface
                                            text: pRow.modelData ? (pRow.modelData.identity || "Player") : ""
                                        }
                                        StyledText {
                                            width: parent.width
                                            elide: Text.ElideRight
                                            role: "bodySmall"
                                            jp: true
                                            visible: text !== ""
                                            color: Qt.alpha(pRow.isSel ? win.textOnAccent : Colors.on_surface_variant, 0.85)
                                            text: pRow.modelData ? (pRow.modelData.trackTitle || "") : ""
                                        }
                                    }
                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: pRow.isSel
                                        name: "check"
                                        size: 18
                                        color: win.textOnAccent
                                    }
                                }

                                MouseArea {
                                    id: pRowMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        win.selectPlayer(pRow.modelData);
                                        win.pickerOpen = false;
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Item {
                id: discContainer
                width: 260
                height: 260
                anchors.horizontalCenter: parent.horizontalCenter
                y: 60

                // 100 Hz springs for entrance pop, track-change squish, and drag press
                SpringValue {
                    id: discPopSpring
                    target: win.stage >= 1 ? 1 : 0.72
                    stiffness: 380
                    ratio: 0.78
                    epsilon: 0.002
                }
                SpringValue {
                    id: discSquishSpring
                    target: 1
                    stiffness: 500
                    ratio: 0.72
                    epsilon: 0.002
                }
                SpringValue {
                    id: discPressSpring
                    target: discMouseArea.isDragging ? 0.96 : win.playing ? 1 : 0.94
                    stiffness: 420
                    ratio: 0.8
                    epsilon: 0.002
                }
                scale: discPopSpring.value * discSquishSpring.value * discPressSpring.value
                rotation: (1 - discPopSpring.value) * -60
                opacity: win.stage >= 1 ? 1 : 0
                Behavior on opacity { Fade { speed: "default" } }

                // Grounded elevation shadow under the vinyl platter
                Elevation {
                    anchors.fill: parent
                    radius: width / 2
                    level: discMouseArea.isDragging ? 5 : win.playing ? 4 : 2
                }

                // Classic spinning vinyl record: dark grooved platter, circular/cookie center cover label,
                // and center spindle hole. Outer discImage carries interactive scrub rotation + rubber-band stretch;
                // inner discSpinner runs a render-thread RotationAnimator for silky-smooth vsync spin.
                Item {
                    id: discImage
                    anchors.fill: parent
                    antialiasing: true
                    transform: Rotation {
                        origin.x: discImage.width / 2
                        origin.y: discImage.height / 2
                        angle: discMouseArea.stretch
                    }

                    Item {
                        id: discSpinner
                        anchors.fill: parent
                        antialiasing: true
                        readonly property color vinylBase: Qt.tint("#141418", Qt.alpha(win.accentContainer, 0.22))

                        RotationAnimator on rotation {
                            from: 0
                            to: 360
                            duration: Math.max(1000, Math.round(360 / (win.discSpinSpeed / 0.030) * 1000))
                            loops: Animation.Infinite
                            running: win.isOpen
                            paused: win.isOpen && (!win.playing || discMouseArea.isScrubbing)
                        }

                        // Vinyl disc body
                        Rectangle {
                            anchors.fill: parent
                            radius: width / 2
                            color: discSpinner.vinylBase
                        }
                        // Concentric tonal vinyl grooves
                        Repeater {
                            model: [0.94, 0.87, 0.80, 0.74]
                            delegate: Rectangle {
                                required property real modelData
                                required property int index
                                anchors.centerIn: parent
                                width: discSpinner.width * modelData
                                height: width
                                radius: width / 2
                                color: "transparent"
                                Rectangle {
                                    anchors.fill: parent
                                    radius: width / 2
                                    color: Qt.alpha("#FFFFFF", index % 2 ? 0.05 : 0.09)
                                }
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.width - 2.5
                                    height: width
                                    radius: width / 2
                                    color: discSpinner.vinylBase
                                }
                            }
                        }

                        // Center artwork label (morphs circle <-> cookie9 while playing)
                        ShapeMask {
                            id: coverLabel
                            anchors.centerIn: parent
                            width: discSpinner.width * 0.66
                            height: width
                            shape: "circle"
                            activeShape: "cookie9"
                            active: win.playing
                            source: win.artUrl
                            sourceWidth: 512
                            placeholder: win.accentContainer
                        }
                        // music_note fallback when track has no artwork
                        SpringValue {
                            id: fallbackMorphSv
                            target: win.playing ? 1 : 0
                            stiffness: Motion.landingStiffness
                            ratio: Motion.landingRatio
                            epsilon: 0.001
                        }
                        MorphShape {
                            anchors.centerIn: parent
                            width: discSpinner.width * 0.66
                            height: width
                            fromShape: "circle"
                            shape: "cookie9"
                            morph: fallbackMorphSv.value
                            color: win.accentContainer
                            opacity: win.artUrl === "" ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { Fade {} }
                            Icon {
                                anchors.centerIn: parent
                                name: "music_note"
                                size: 48
                                color: win.textOnAccentContainer
                            }
                        }

                        // Center vinyl spindle hole
                        Rectangle {
                            anchors.centerIn: parent
                            width: 24
                            height: 24
                            radius: 12
                            color: Qt.alpha(discSpinner.vinylBase, 0.92)
                            Rectangle {
                                anchors.centerIn: parent
                                width: 12
                                height: 12
                                radius: 6
                                color: Colors.scrim
                            }
                        }
                    }
                }

                MouseArea {
                    id: discMouseArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: (!win.hasPlayer || !win.player || win.player.length <= 0)
                        ? Qt.ArrowCursor
                        : (isDragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor)

                    property real lastAngle: 0
                    property real initialRotation: 0
                    // Raw (capped) drag rotation; any excess past a boundary drives the rubber-band stretch
                    property real accumulatedDelta: 0
                    property real startPosition: 0
                    property real previewPosition: 0
                    property bool isDragging: false
                    property bool wasPlaying: false
                    property bool hasMoved: false
                    property bool wheelSeeking: false
                    property bool isAtBeginning: false
                    property bool isAtEnd: false
                    readonly property bool isAtBoundary: isAtBeginning || isAtEnd
                    readonly property bool isScrubbing: isDragging || wheelSeeking
                    readonly property real seekDeltaSec: previewPosition - startPosition

                    // Rubber-band overscroll (degrees), applied as a separate transform on disc + wave
                    property real stretch: 0
                    readonly property real stretchMax: 16
                    readonly property real stretchFalloff: 32
                    readonly property real overscrollCap: 96
                    // Travel (degrees) needed to leave a boundary; acts as a small detent and stops flicker
                    readonly property real boundaryHysteresis: 4
                    // One-shot pulse applied to the badge when a boundary is reached
                    property real boundaryPulse: 1.0

                    // Spring back with the expressive default spatial spring (slight overshoot = settle wobble)
                    Behavior on stretch {
                        enabled: !discMouseArea.isDragging && !stretchKick.running
                        NumberAnimation {
                            duration: Motion.expressiveDefaultSpatialDuration
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Motion.expressiveDefaultSpatial
                        }
                    }

                    // Wheel hitting a boundary: push into the end, then spring back
                    SequentialAnimation {
                        id: stretchKick
                        property real kickTo: 0
                        NumberAnimation {
                            target: discMouseArea
                            property: "stretch"
                            to: stretchKick.kickTo
                            duration: Motion.expressiveFastEffectsDuration
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Motion.expressiveFastEffects
                        }
                        NumberAnimation {
                            target: discMouseArea
                            property: "stretch"
                            to: 0
                            duration: Motion.expressiveDefaultSpatialDuration
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Motion.expressiveDefaultSpatial
                        }
                    }

                    SequentialAnimation {
                        id: boundaryPulseAnim
                        NumberAnimation {
                            target: discMouseArea
                            property: "boundaryPulse"
                            to: 1.1
                            duration: Motion.expressiveFastEffectsDuration
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Motion.expressiveFastEffects
                        }
                        NumberAnimation {
                            target: discMouseArea
                            property: "boundaryPulse"
                            to: 1.0
                            duration: Motion.expressiveFastSpatialDuration
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Motion.expressiveFastSpatial
                        }
                    }

                    onIsAtBoundaryChanged: {
                        if (isAtBoundary && isScrubbing)
                            boundaryPulseAnim.restart();
                    }

                    function getAngle(x, y) {
                        var cx = discContainer.width / 2;
                        var cy = discContainer.height / 2;
                        var angle = Math.atan2(y - cy, x - cx) * 180 / Math.PI;
                        return angle < 0 ? angle + 360 : angle;
                    }

                    function formatDelta(deltaSec) {
                        if (isNaN(deltaSec) || Math.abs(deltaSec) < 0.5) return "";
                        var sign = deltaSec > 0 ? "+" : "-";
                        var absSec = Math.round(Math.abs(deltaSec));
                        var m = Math.floor(absSec / 60);
                        var s = absSec % 60;
                        if (m > 0) {
                            return sign + m + ":" + (s < 10 ? "0" + s : s);
                        }
                        return sign + s + "s";
                    }

                    // Asymptotic resistance: approaches stretchMax the further you pull past the end
                    function rubberBand(excess) {
                        var s = stretchMax * (1 - Math.exp(-Math.abs(excess) / stretchFalloff));
                        return excess < 0 ? -s : s;
                    }

                    function wrap360(deg) {
                        var r = deg % 360;
                        return r < 0 ? r + 360 : r;
                    }

                    function rotateBy(deg) {
                        discImage.rotation = wrap360(discImage.rotation + deg);
                    }

                    function commitWheel() {
                        wheelCommitTimer.stop();
                        if (!wheelSeeking) return;
                        if (win.player && win.player.length > 0) {
                            win.player.position = previewPosition;
                            if (wasPlaying && win.player.canPlay)
                                win.player.play();
                        }
                        wheelSeeking = false;
                        hasMoved = false;
                        // Boundary flags are kept so the badge doesn't morph back while it fades out
                    }

                    function endDrag() {
                        if (!isDragging) return;
                        if (hasMoved && win.player && win.player.length > 0)
                            win.player.position = previewPosition;
                        hasMoved = false;
                        isDragging = false;     // re-enables the stretch Behavior before releasing it
                        stretch = 0;            // springs back
                        if (win.player && wasPlaying && win.player.canPlay && win.player.playbackState !== MprisPlaybackState.Playing)
                            win.player.play();
                    }

                    Timer {
                        id: wheelCommitTimer
                        interval: 300
                        onTriggered: discMouseArea.commitWheel()
                    }

                    onWheel: wheel => {
                        if (!win.hasPlayer || !win.player || win.player.length <= 0) return;
                        if (isDragging) return;

                        var delta = wheel.angleDelta.y !== 0 ? wheel.angleDelta.y : wheel.angleDelta.x;
                        if (delta === 0) return;

                        var totalLen = win.player.length;

                        if (!wheelSeeking) {
                            isAtBeginning = false;
                            isAtEnd = false;
                            wasPlaying = (win.player.playbackState === MprisPlaybackState.Playing);
                            if (wasPlaying && win.player.canPause)
                                win.player.pause();
                            startPosition = Math.max(0, Math.min(totalLen, win.player.position));
                            previewPosition = startPosition;
                            wheelSeeking = true;
                        }

                        hasMoved = true;
                        // Step size: 5 seconds per standard wheel tick (120 units)
                        var stepSec = (delta / 120.0) * 5.0;
                        var target = previewPosition + stepSec;

                        if (target <= 0 || target >= totalLen) {
                            var dir = target <= 0 ? -1 : 1;
                            var edge = dir < 0 ? 0 : totalLen;
                            // Finish the remaining travel to the edge, then kick against it
                            rotateBy(((edge - previewPosition) / totalLen) * 720.0);
                            previewPosition = edge;
                            isAtBeginning = dir < 0;
                            isAtEnd = dir > 0;

                            stretchKick.stop();
                            stretchKick.kickTo = dir * stretchMax * 0.5;
                            stretchKick.start();
                        } else {
                            previewPosition = target;
                            isAtBeginning = false;
                            isAtEnd = false;
                            rotateBy((stepSec / totalLen) * 720.0);
                        }

                        wheelCommitTimer.restart();
                    }

                    onPressed: function(mouse) {
                        if (!win.hasPlayer || !win.player || win.player.length <= 0) {
                            mouse.accepted = false;
                            return;
                        }

                        var totalLen = win.player.length;
                        var from, resume;
                        if (wheelSeeking) {
                            // Continue from the pending wheel seek instead of discarding it
                            wheelCommitTimer.stop();
                            wheelSeeking = false;
                            from = previewPosition;
                            resume = wasPlaying;
                        } else {
                            from = win.player.position;
                            resume = (win.player.playbackState === MprisPlaybackState.Playing);
                        }

                        stretchKick.stop();
                        // Reset boundary state before the badge becomes visible again
                        isAtBeginning = false;
                        isAtEnd = false;
                        hasMoved = false;
                        accumulatedDelta = 0;
                        startPosition = Math.max(0, Math.min(totalLen, from));
                        previewPosition = startPosition;
                        lastAngle = getAngle(mouse.x, mouse.y);

                        isDragging = true;
                        // Fold any in-flight spring-back into the base rotation so grabbing never jumps
                        initialRotation = discImage.rotation + stretch;
                        stretch = 0;

                        // Pausing waits for the drag to actually move, so a plain click doesn't interrupt playback
                        wasPlaying = resume;
                    }

                    onPositionChanged: function(mouse) {
                        if (!isDragging || !win.player || win.player.length <= 0) return;

                        var cx = discContainer.width / 2;
                        var cy = discContainer.height / 2;
                        var dist = Math.hypot(mouse.x - cx, mouse.y - cy);
                        var currentAngle = getAngle(mouse.x, mouse.y);

                        // Deadzone filtering: ignore jitter near center singularity
                        if (dist < 20) {
                            lastAngle = currentAngle;
                            return;
                        }

                        var delta = currentAngle - lastAngle;
                        if (delta > 180) {
                            delta -= 360;
                        } else if (delta < -180) {
                            delta += 360;
                        }

                        lastAngle = currentAngle;

                        // Threshold to declare intentional movement
                        if (Math.abs(delta) > 0.3) {
                            if (!hasMoved && wasPlaying && win.player.canPause && win.player.playbackState === MprisPlaybackState.Playing)
                                win.player.pause();
                            hasMoved = true;
                        }

                        var totalLen = win.player.length;
                        var degPerSec = 720.0 / totalLen;
                        var minDelta = -startPosition * degPerSec;
                        var maxDelta = (totalLen - startPosition) * degPerSec;

                        // Keep the raw rotation (capped) so pulling past an end stretches instead of stopping dead,
                        // and reversing unwinds the stretch first
                        accumulatedDelta = Math.max(minDelta - overscrollCap, Math.min(maxDelta + overscrollCap, accumulatedDelta + delta));
                        var clamped = Math.max(minDelta, Math.min(maxDelta, accumulatedDelta));

                        // Boundary state with hysteresis (small detent at each end)
                        isAtBeginning = accumulatedDelta < minDelta || (isAtBeginning && clamped - minDelta < boundaryHysteresis);
                        isAtEnd = accumulatedDelta > maxDelta || (isAtEnd && maxDelta - clamped < boundaryHysteresis);

                        if (isAtBeginning)
                            previewPosition = 0;
                        else if (isAtEnd)
                            previewPosition = totalLen;
                        else
                            previewPosition = Math.max(0, Math.min(totalLen, startPosition + clamped / degPerSec));

                        discImage.rotation = wrap360(initialRotation + clamped);
                        stretch = rubberBand(accumulatedDelta - clamped);
                    }

                    onReleased: endDrag()
                    onCanceled: endDrag()
                }

                // scrub readout (100 Hz SpringValue)
                Item {
                    anchors.centerIn: parent
                    width: scrubBadge.width
                    height: scrubBadge.height
                    z: 30
                    opacity: discMouseArea.isScrubbing ? 1 : 0
                    SpringValue {
                        id: scrubScaleSv
                        target: discMouseArea.isScrubbing ? 1 : 0.75
                        stiffness: 800
                        ratio: 0.65
                        epsilon: 0.002
                    }
                    scale: scrubScaleSv.value * discMouseArea.boundaryPulse
                    visible: opacity > 0.001
                    Behavior on opacity { Fade {} }

                    Elevation { anchors.fill: scrubBadge; radius: scrubBadge.radius; level: 2 }
                    Rectangle {
                        id: scrubBadge
                        height: 40
                        SpringValue {
                            id: scrubWidthSv
                            target: scrubRow.implicitWidth + 24
                            stiffness: 650
                            ratio: 0.78
                            epsilon: 0.2
                        }
                        width: Math.max(40, scrubWidthSv.value)
                        // full pill normally, 12px square at a boundary (clamped so overshoot can't invert it)
                        SpringValue {
                            id: scrubMorphSv
                            target: discMouseArea.isAtBoundary ? 1 : 0
                            stiffness: 800
                            ratio: 0.65
                            epsilon: 0.002
                        }
                        radius: Math.max(Motion.shapeSmall, Math.min(height / 2, height / 2 + (Motion.shapeMedium - height / 2) * scrubMorphSv.value))
                        // a slider value indicator (androidx SliderTokens.ValueIndicatorContainerColor: inverse surface)
                        color: discMouseArea.isAtBoundary ? Colors.tertiary_container : Colors.inverse_surface
                        Behavior on color { ColorFade {} }

                        Row {
                            id: scrubRow
                            anchors.centerIn: parent
                            spacing: 8
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 18
                                name: discMouseArea.isAtBeginning ? "skip_previous" : discMouseArea.isAtEnd ? "skip_next" : discMouseArea.seekDeltaSec < 0 ? "fast_rewind" : "fast_forward"
                                color: discMouseArea.isAtBoundary ? Colors.on_tertiary_container : Colors.inverse_primary
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleSmall"
                                preset: "clock"
                                active: true
                                color: discMouseArea.isAtBoundary ? Colors.on_tertiary_container : Colors.inverse_on_surface
                                text: win.formatTime(discMouseArea.previewPosition)
                            }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                opacity: (discMouseArea.isAtBoundary || Math.abs(discMouseArea.seekDeltaSec) >= 1) ? 1 : 0
                                visible: opacity > 0
                                Behavior on opacity { Fade {} }
                                height: 20
                                width: deltaLabel.implicitWidth + 12
                                radius: height / 2
                                color: discMouseArea.isAtBoundary ? Colors.tertiary : Colors.primary_container
                                StyledText {
                                    id: deltaLabel
                                    anchors.centerIn: parent
                                    role: "labelSmall"
                                    emphasized: true
                                    preset: "badge"
                                    color: discMouseArea.isAtBoundary ? Colors.on_tertiary : Colors.on_primary_container
                                    text: discMouseArea.isAtBeginning ? "START" : discMouseArea.isAtEnd ? "END" : discMouseArea.formatDelta(discMouseArea.seekDeltaSec)
                                }
                            }
                        }
                    }
                }
            }

            // ---- track info: slides out and springs in (100 Hz) on a track change ----
            Column {
                id: info
                anchors.top: discContainer.bottom
                anchors.topMargin: 16
                anchors.horizontalCenter: parent.horizontalCenter
                width: 312
                spacing: 2

                property real outShift: 0
                property real textOp: 1
                property real enter: win.stage >= 2 ? 1 : 0
                Behavior on enter { Fade { speed: "default" } }
                SpringValue {
                    id: shiftSv
                    target: 0
                    stiffness: 380
                    ratio: 0.8
                    epsilon: 0.2
                }
                opacity: enter * textOp
                transform: Translate { x: info.outShift + shiftSv.value; y: (1 - info.enter) * 16 }

                SequentialAnimation {
                    id: textSwap
                    ParallelAnimation {
                        NumberAnimation { target: info; property: "outShift"; to: -42 * win.slideDir; duration: Motion.short3; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasizedAccelerate }
                        NumberAnimation { target: info; property: "textOp"; to: 0; duration: Motion.short3 }
                    }
                    ScriptAction {
                        script: {
                            win.shownTitle = win.titleNow;
                            win.shownArtist = win.artistNow;
                            info.outShift = 0;
                            shiftSv.jump(42 * win.slideDir);
                            shiftSv.target = 0;
                        }
                    }
                    Fade { target: info; property: "textOp"; to: 1; speed: "default" }
                }

                Marquee {
                    width: parent.width
                    role: "titleLarge"
                    emphasized: true
                    jp: true
                    running: win.isOpen
                    color: win.fgMain
                    text: win.shownTitle
                }
                Marquee {
                    width: parent.width
                    opacity: win.shownArtist !== "" ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { Fade {} }
                    role: "bodyLarge"
                    jp: true
                    running: win.isOpen
                    color: win.fgSub
                    text: win.shownArtist
                }
            }

            // ---- M3E 100 Hz WavyProgress scrubber ----
            Item {
                id: seekBar
                anchors.top: info.bottom
                anchors.topMargin: 14
                anchors.horizontalCenter: parent.horizontalCenter
                width: 312
                height: 26
                opacity: win.stage >= 3 ? 1 : 0
                Behavior on opacity { Fade { speed: "default" } }

                readonly property real length: win.hasPlayer ? win.player.length : 0
                readonly property real progress: {
                    if (length <= 0)
                        return 0;
                    if (seekMouse.pressed)
                        return Math.max(0, Math.min(1, seekMouse.mouseX / width));
                    if (discMouseArea.isScrubbing)
                        return Math.max(0, Math.min(1, discMouseArea.previewPosition / length));
                    return Math.max(0, Math.min(1, win.player.position / length));
                }

                WavyProgress {
                    id: waveBar
                    anchors.fill: parent
                    value: seekBar.progress
                    thickness: 6
                    amplitude: 3
                    wavelength: 36
                    waving: win.playing && win.isOpen
                    handle: true
                    handlePressed: seekMouse.pressed
                    activeColor: win.accent
                    trackColor: Qt.alpha(win.fgMain, 0.26)
                }

                MouseArea {
                    id: seekMouse
                    anchors.fill: parent
                    anchors.topMargin: -8
                    anchors.bottomMargin: -8
                    cursorShape: Qt.PointingHandCursor
                    property bool resume: false
                    function seekTo(x) {
                        if (seekBar.length > 0)
                            win.player.position = seekBar.length * Math.max(0, Math.min(1, x / width));
                    }
                    onPressed: mouse => {
                        resume = win.playing;
                        if (resume && win.player.canPause)
                            win.player.pause();
                        seekTo(mouse.x);
                    }
                    onReleased: mouse => {
                        seekTo(mouse.x);
                        if (resume && win.player.canPlay)
                            win.player.play();
                        resume = false;
                    }
                    onCanceled: {
                        if (resume && win.player.canPlay)
                            win.player.play();
                        resume = false;
                    }
                }

                // MPRIS doesn't push position updates; poll while visible
                Timer {
                    running: win.playing && win.isOpen && !seekMouse.pressed && !discMouseArea.isScrubbing
                    interval: 250
                    repeat: true
                    onTriggered: win.player.positionChanged()
                }
            }

            Item {
                id: times
                anchors.top: seekBar.bottom
                anchors.topMargin: 2
                anchors.left: seekBar.left
                anchors.right: seekBar.right
                height: 18
                opacity: win.stage >= 3 ? 1 : 0
                Behavior on opacity { Fade { speed: "default" } }
                RollingDigits {
                    role: "labelMedium"
                    preset: "clock"
                    active: seekMouse.pressed || discMouseArea.isScrubbing
                    color: win.fgSub
                    text: win.formatTime(seekBar.progress * seekBar.length)
                }
                RollingDigits {
                    anchors.right: parent.right
                    role: "labelMedium"
                    preset: "clock"
                    active: seekMouse.pressed || discMouseArea.isScrubbing
                    color: win.fgSub
                    text: win.formatTime(seekBar.length)
                }
            }

            // ---- floating translucent M3E transport dock ----
            Rectangle {
                anchors.top: times.bottom
                anchors.topMargin: 12
                anchors.horizontalCenter: parent.horizontalCenter
                height: 68
                width: transport.implicitWidth + 14
                radius: height / 2
                color: win.chipBg
                Behavior on color { ColorFade {} }

                Row {
                    id: transport
                    anchors.centerIn: parent
                    spacing: 6
                    readonly property int pressedIndex: prev.pressed ? 0 : play.pressed ? 1 : next.pressed ? 2 : -1
                    function widthFor(i, base) {
                        if (pressedIndex < 0)
                            return base;
                        if (pressedIndex === i)
                            return base * 1.15;
                        return base - (pressedIndex === 1 ? 92 : 52) * 0.15 / 2;
                    }

                    IconButton {
                        id: shuffle
                        anchors.verticalCenter: parent.verticalCenter
                        size: "s"
                        style: "standard"
                        icon: "shuffle"
                        checkable: true
                        visible: win.hasPlayer && win.player.shuffleSupported
                        checked: win.hasPlayer && win.player.shuffle
                        color: checked ? win.accent : "transparent"
                        contentColor: checked ? win.textOnAccent : win.fgSub
                        enabled: win.hasPlayer && win.player.canControl
                        opacity: win.stage >= 4 ? 1 : 0
                        Behavior on opacity { Fade { speed: "default" } }
                        onClicked: win.player.shuffle = !win.player.shuffle
                        Tooltip { text: "Shuffle" }
                    }
                    IconButton {
                        id: prev
                        size: "m"
                        style: "standard"
                        icon: "skip_previous"
                        color: "transparent"
                        contentColor: win.fgMain
                        SpringValue {
                            id: prevWSv
                            target: transport.widthFor(0, 52)
                            stiffness: 650
                            ratio: 0.78
                            epsilon: 0.2
                        }
                        width: prevWSv.value
                        opacity: win.stage >= 4 ? 1 : 0
                        Behavior on opacity { Fade { speed: "default" } }
                        enabled: win.hasPlayer && win.player.canGoPrevious
                        onClicked: {
                            win.nextDir = -1;
                            win.player.previous();
                        }
                        Tooltip { text: "Previous" }
                    }
                    IconButton {
                        id: play
                        size: "m"
                        style: "filled"
                        icon: win.playing ? "pause" : "play_arrow"
                        iconSize: 28
                        color: win.accent
                        contentColor: win.textOnAccent
                        SpringValue {
                            id: playWSv
                            target: transport.widthFor(1, 92)
                            stiffness: 650
                            ratio: 0.78
                            epsilon: 0.2
                        }
                        width: playWSv.value
                        iconKick: false
                        iconRotation: playRotSpring.value
                        iconScale: playIconScaleSpring.value
                        opacity: win.stage >= 5 ? 1 : 0
                        Behavior on opacity { Fade { speed: "default" } }
                        // round while paused, squircle while playing
                        restRadius: win.playing ? Motion.shapeLarge : height / 2
                        enabled: win.hasPlayer && win.player.canTogglePlaying
                        onClicked: win.player.togglePlaying()
                        Tooltip { text: win.playing ? "Pause" : "Play" }
                    }
                    IconButton {
                        id: next
                        size: "m"
                        style: "standard"
                        icon: "skip_next"
                        color: "transparent"
                        contentColor: win.fgMain
                        SpringValue {
                            id: nextWSv
                            target: transport.widthFor(2, 52)
                            stiffness: 650
                            ratio: 0.78
                            epsilon: 0.2
                        }
                        width: nextWSv.value
                        opacity: win.stage >= 6 ? 1 : 0
                        Behavior on opacity { Fade { speed: "default" } }
                        enabled: win.hasPlayer && win.player.canGoNext
                        onClicked: win.player.next()
                        Tooltip { text: "Next" }
                    }
                    IconButton {
                        id: loop
                        anchors.verticalCenter: parent.verticalCenter
                        size: "s"
                        style: "standard"
                        icon: win.hasPlayer && win.player.loopState === MprisLoopState.Track ? "repeat_one" : "repeat"
                        checkable: true
                        visible: win.hasPlayer && win.player.loopSupported
                        checked: win.hasPlayer && win.player.loopState !== MprisLoopState.None
                        color: checked ? win.accent : "transparent"
                        contentColor: checked ? win.textOnAccent : win.fgSub
                        enabled: win.hasPlayer && win.player.canControl
                        opacity: win.stage >= 6 ? 1 : 0
                        Behavior on opacity { Fade { speed: "default" } }
                        onClicked: win.player.loopState = win.player.loopState === MprisLoopState.None ? MprisLoopState.Playlist
                            : win.player.loopState === MprisLoopState.Playlist ? MprisLoopState.Track : MprisLoopState.None
                        Tooltip { text: "Repeat" }
                    }
                }
            }
        }

        // ---------------------------------------------------------------- lyrics (attached tonal well)
        Rectangle {
            id: lyricWell
            x: 368
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.topMargin: 12
            anchors.bottomMargin: 12
            width: 388
            radius: Motion.shapeLargeIncreased
            clip: true
            color: win.hasArt ? Qt.alpha(Colors.scrim, 0.32) : Colors.surface_container_low
            Behavior on color { ColorFade {} }
            opacity: win.showLyrics ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }

            LyricViewer {
                id: lyricViewer
                anchors.fill: parent
                textColor: win.fgMain
                accent: win.accent
                textOnAccent: win.textOnAccent
                container: win.accentContainer
                textOnContainer: win.textOnAccentContainer
                track: Qt.alpha(win.fgMain, 0.24)
            }
        }
        Connections {
            target: Lyrics
            function onLyricsDetected(detected) { win.showLyrics = detected; }
        }
    }
}
