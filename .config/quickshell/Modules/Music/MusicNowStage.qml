pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Window
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Full-Canvas Material 3 Expressive Now Playing Stage:
// Expands smoothly over `mainStage` when `Music.nowExpanded` is true:
//   - Top Bar   : Minimal collapse button + Radio CTA + Supporting Pane toggle
//   - Widescreen: Asymmetric Editorial Gallery Split — oversized crisp poster cover on the left
//                 (deep Level 4 elevation, play/pause corner & scale morph, track-change spring,
//                 zero badges) paired with oversized display typography, clean clickable artist
//                 links, tactile WavyProgress scrubber, and left-aligned hero transport on the right.
//   - Compact   : Graceful vertical stack when stage width < 820 px.
Item {
    id: stage

    required property QtObject pal
    property bool expanded: Music.nowExpanded
    property bool lyricsMode: false
    property bool lyricsSyncOpen: false
    property bool _userDismissedLyrics: false
    property bool _autoHidPane: false

    // Spring 0 (poster showcase) <-> 1 (split-stage cinema lyrics inside the Now Playing card)
    SpringValue {
        id: lyricsT
        target: stage.lyricsMode ? 1 : 0
        stiffness: 320
        ratio: 0.84
        epsilon: 0.002
        Component.onCompleted: value = target
    }

    function _syncLyricsLayout() {
        if (Lyrics.loading)
            return;
        if (Lyrics.hasLyrics) {
            if (stage.expanded) {
                if (!stage._userDismissedLyrics)
                    stage.lyricsMode = true;
                if (Music.supportingPaneOpen) {
                    stage._autoHidPane = true;
                    Music.supportingPaneOpen = false;
                }
            }
        } else {
            Music.supportingTab = "queue";
            if (stage.expanded) {
                stage.lyricsMode = false;
                stage.lyricsSyncOpen = false;
                if (stage._autoHidPane) {
                    stage._autoHidPane = false;
                    Music.supportingPaneOpen = true;
                }
            }
        }
    }

    Connections {
        target: Lyrics
        function onLyricsDetected(detected) {
            if (!detected) {
                Music.supportingTab = "queue";
                if (stage.expanded) {
                    stage.lyricsMode = false;
                    stage.lyricsSyncOpen = false;
                    if (stage._autoHidPane) {
                        stage._autoHidPane = false;
                        Music.supportingPaneOpen = true;
                    }
                }
                return;
            }
            if (stage.expanded) {
                if (!stage._userDismissedLyrics)
                    stage.lyricsMode = true;
                if (Music.supportingPaneOpen) {
                    stage._autoHidPane = true;
                    Music.supportingPaneOpen = false;
                }
            }
        }
    }

    onExpandedChanged: {
        if (expanded) {
            _userDismissedLyrics = false;
            _syncLyricsLayout();
        } else {
            lyricsSyncOpen = false;
            if (_autoHidPane) {
                _autoHidPane = false;
                Music.supportingPaneOpen = true;
            }
        }
    }

    property var track: Music.currentTrack
    property bool hasTrack: Music.hasTrack && !!track
    property bool playing: Music.playing
    property bool liked: hasTrack ? Music.isLiked(track) : false
    property string srcName: Music.currentSource
    readonly property string trackKey: hasTrack ? ((track.id || "") + "|" + (track.title || "") + "|" + (track.cover || "")) : ""
    readonly property bool wideMode: width >= 820

    // Live playback position (CPU-gated when visible & playing)
    property int _tick: 0
    Timer {
        interval: 400
        repeat: true
        running: stage.playing && stage.visible && !!stage.Window.window && stage.Window.window.visible
        onTriggered: stage._tick++
    }
    readonly property real duration: hasTrack && Music.activePlayer ? Math.max(0, Music.activePlayer.length || track.duration || 0) : 0
    readonly property real position: {
        void _tick;
        return hasTrack && Music.activePlayer ? Math.max(0, Music.activePlayer.position || 0) : 0;
    }
    property bool dragging: false
    property real dragFrac: 0
    readonly property real progress: dragging
        ? dragFrac
        : (duration > 0 ? Math.max(0, Math.min(1, position / duration)) : 0)

    function fmtTime(sec) {
        const s = Math.max(0, Math.floor(sec || 0));
        const m = Math.floor(s / 60);
        const r = s % 60;
        return m + ":" + (r < 10 ? "0" : "") + r;
    }

    function commitSeek(frac) {
        if (!hasTrack || duration <= 0 || !Music.activePlayer || !Music.activePlayer.canSeek)
            return;
        Music.activePlayer.position = Math.max(0, Math.min(duration, frac * duration));
        _tick++;
    }

    // Track-change spring squish + directional slide on the poster cover
    property string _artUrlA: ""
    property string _artUrlB: ""
    property bool _artUseB: false
    property string _lastTrackKey: ""
    property bool _prevLiked: false

    function _syncArtUrl(url, animate) {
        const u = url || "";
        const cur = _artUseB ? _artUrlB : _artUrlA;
        if (u === cur && (u !== "" || (_artUrlA === "" && _artUrlB === "")))
            return;
        if (!animate || !visible) {
            _artUrlA = u;
            _artUrlB = u;
            _artUseB = false;
            coverSlide.jump(0);
            return;
        }
        if (_artUseB) {
            _artUrlA = u;
            _artUseB = false;
        } else {
            _artUrlB = u;
            _artUseB = true;
        }
        coverSlide.jump(18);
        coverSlide.target = 0;
    }

    Component.onCompleted: {
        _lastTrackKey = trackKey;
        _prevLiked = liked;
        _syncArtUrl(hasTrack ? track.cover : "", false);
        _syncLyricsLayout();
    }

    SpringValue {
        id: trackSquish
        target: 1.0
        stiffness: 380
        ratio: 0.68
        epsilon: 0.002
        Component.onCompleted: value = 1.0
    }
    SpringValue {
        id: coverSlide
        target: 0
        stiffness: 380
        ratio: 0.80
        epsilon: 0.1
        Component.onCompleted: value = 0
    }
    onTrackKeyChanged: {
        const changed = trackKey !== _lastTrackKey;
        _lastTrackKey = trackKey;
        _prevLiked = liked;
        if (changed)
            _userDismissedLyrics = false;
        _syncArtUrl(hasTrack ? track.cover : "", changed && trackKey !== "");
        if (visible && trackKey !== "") {
            trackSquish.jump(0.92);
            trackSquish.target = 1.0;
        }
    }
    onLikedChanged: {
        const becameLiked = liked && !_prevLiked && trackKey !== "" && trackKey === _lastTrackKey;
        _prevLiked = liked;
        if (becameLiked && visible && expanded) {
            const pt = likeBtn.mapToItem(stageBg, likeBtn.width / 2, likeBtn.height / 2);
            likeBurst.burst(pt.x, pt.y, false);
        }
    }

    // Spring open / close over mainStage
    SpringValue {
        id: openT
        target: stage.expanded ? 1 : 0
        stiffness: stage.expanded ? 360 : 620
        ratio: stage.expanded ? 0.84 : 0.96
        epsilon: 0.003
        Component.onCompleted: value = target
    }

    visible: openT.value > 0.01
    opacity: Math.min(1, openT.value * 1.25)
    scale: 0.96 + 0.04 * openT.value
    transform: Translate { y: (1 - openT.value) * 44 }

    // Solid M3E surface + dual-buffer blurred cover art backdrop + pointer swallower (zero bleed-through)
    Rectangle {
        id: stageBg
        anchors.fill: parent
        radius: Motion.shapeExtraLarge
        color: stage.pal.surface_container_low
        clip: true

        // Dual-buffer full-bleed heavily blurred album cover backdrop (clipped to stage corners,
        // single quarter-res MultiEffect so foreground controls don't re-composite through an FBO)
        ClippingRectangle {
            anchors.fill: parent
            radius: Motion.shapeExtraLarge
            color: "transparent"
            visible: stage.hasTrack && (stage._artUrlA !== "" || stage._artUrlB !== "")

            Item {
                anchors.fill: parent
                layer.enabled: true
                layer.smooth: true
                layer.textureSize: Qt.size(Math.max(1, Math.round(width / 4)), Math.max(1, Math.round(height / 4)))
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 1.0
                    blurMax: 64
                    saturation: 0.28
                    brightness: 0.06
                    autoPaddingEnabled: false
                }

                Image {
                    id: bgArtA
                    anchors.fill: parent
                    anchors.margins: -48
                    scale: 1.4
                    source: stage._artUrlA
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    sourceSize.width: 256
                    opacity: (!stage._artUseB && status === Image.Ready) ? 1 : 0
                    Behavior on opacity {
                        NumberAnimation { duration: Motion.expressiveSlowEffectsDuration; easing.type: Easing.OutCubic }
                    }
                }

                Image {
                    id: bgArtB
                    anchors.fill: parent
                    anchors.margins: -48
                    scale: 1.4
                    source: stage._artUrlB
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    sourceSize.width: 256
                    opacity: (stage._artUseB && status === Image.Ready) ? 1 : 0
                    Behavior on opacity {
                        NumberAnimation { duration: Motion.expressiveSlowEffectsDuration; easing.type: Easing.OutCubic }
                    }
                }
            }

            // Flat tonal scrim (no gradients) for crisp editorial legibility on any cover
            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(stage.pal.surface_container_lowest, 0.56)
            }
        }

        MouseArea { anchors.fill: parent }

        // ---- Minimal Top App Bar (64 px) ----
        Item {
            id: topBar
            anchors { top: parent.top; left: parent.left; right: parent.right }
            height: 64

            IconButton {
                anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
                size: "s"
                icon: "keyboard_arrow_down"
                contentColor: stage.pal.on_surface
                onClicked: Music.nowExpanded = false
                Tooltip { text: "Collapse Now Playing"; keys: "Esc / N"; below: true }
            }

            Row {
                anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
                spacing: 8

                // Contextual lyrics sync-offset toggle (only shown in cinema lyrics mode when synced)
                IconButton {
                    readonly property bool hasOffset: Math.abs(Lyrics.timingOffset) >= 0.05
                    anchors.verticalCenter: parent.verticalCenter
                    visible: stage.lyricsMode && Lyrics.synced && Lyrics.hasLyrics
                    size: "s"
                    checkable: true
                    checked: stage.lyricsSyncOpen || hasOffset
                    style: checked ? "tonal" : "standard"
                    icon: "tune"
                    color: hasOffset ? stage.pal.primary_container : stage.pal.secondary_container
                    contentColor: hasOffset
                        ? stage.pal.on_primary_container
                        : checked ? stage.pal.on_secondary_container : stage.pal.on_surface_variant
                    onClicked: stage.lyricsSyncOpen = !stage.lyricsSyncOpen
                    Tooltip {
                        text: Math.abs(Lyrics.timingOffset) >= 0.05
                            ? ("Lyrics sync (" + (Lyrics.timingOffset > 0 ? "+" : "") + Lyrics.timingOffset.toFixed(1) + "s)")
                            : "Adjust lyrics sync"
                        below: true
                    }
                }

                // Toggle expressive cinema lyrics inside the Now Playing card
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    size: "s"
                    icon: "lyrics"
                    checkable: true
                    checked: stage.lyricsMode
                    color: stage.lyricsMode ? stage.pal.primary_container : "transparent"
                    contentColor: stage.lyricsMode ? stage.pal.on_primary_container : stage.pal.on_surface_variant
                    onClicked: {
                        stage.lyricsMode = !stage.lyricsMode;
                        stage._userDismissedLyrics = !stage.lyricsMode;
                        if (stage.lyricsMode && Music.supportingPaneOpen && Music.supportingTab === "lyrics") {
                            stage._autoHidPane = true;
                            Music.supportingPaneOpen = false;
                        }
                        if (!stage.lyricsMode)
                            stage.lyricsSyncOpen = false;
                    }
                    Tooltip { text: stage.lyricsMode ? "Hide lyrics" : "Lyrics"; below: true }
                }

                // Cross-source Start Radio action
                Clickable {
                    id: radioChip
                    anchors.verticalCenter: parent.verticalCenter
                    height: 36
                    width: radioChipRow.implicitWidth + 24
                    enabled: stage.hasTrack && !Music.radioLoading
                    restRadius: height / 2
                    pressedRadius: Motion.shapeMedium
                    color: enabled ? stage.pal.tertiary_container : Qt.alpha(stage.pal.on_surface, Motion.disabledContainer)
                    contentColor: enabled ? stage.pal.on_tertiary_container : Qt.alpha(stage.pal.on_surface, Motion.disabledContent)
                    onClicked: Music.startRadio()

                    Row {
                        id: radioChipRow
                        anchors.centerIn: parent
                        spacing: 6
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: Music.radioLoading ? "sync" : "radio"
                            size: 18
                            color: radioChip.contentColor
                            fadeColor: false
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            text: Music.radioLoading ? "Starting..." : "Radio"
                            role: "labelLarge"
                            emphasized: true
                            color: radioChip.contentColor
                        }
                    }
                }

                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    size: "s"
                    icon: (stage.lyricsMode || Music.supportingTab === "queue") ? "queue_music" : "lyrics"
                    checkable: true
                    checked: Music.supportingPaneOpen
                    color: Music.supportingPaneOpen ? stage.pal.secondary_container : "transparent"
                    contentColor: Music.supportingPaneOpen ? stage.pal.on_secondary_container : stage.pal.on_surface_variant
                    onClicked: {
                        stage._autoHidPane = false;
                        if (stage.lyricsMode && !Music.supportingPaneOpen)
                            Music.supportingTab = "queue";
                        Music.supportingPaneOpen = !Music.supportingPaneOpen;
                    }
                    Tooltip { text: stage.lyricsMode ? "Queue" : "Lyrics & Queue"; keys: "]"; below: true }
                }
            }
        }

        // ---- Main Cinema Canvas (Poster Showcase <-> Split-Stage Cinema Lyrics) ----
        Item {
            id: canvas
            anchors {
                top: topBar.bottom
                bottom: parent.bottom
                left: parent.left
                right: parent.right
                leftMargin: stage.wideMode ? 52 : 32
                rightMargin: stage.wideMode ? 52 : 32
                bottomMargin: 28
            }

            readonly property real lt: Math.max(0, Math.min(1, lyricsT.value))
            readonly property bool splitLyrics: width >= 680

            // Poster mode (lt = 0) geometry
            readonly property real splitGap: stage.width >= 1160 ? 64 : 44
            readonly property real contentW: Math.min(width, 1140)
            readonly property real wideCoverSide: Math.round(Math.max(300, Math.min(480, height - 48, (contentW - splitGap) * 0.45)))
            readonly property real compactCoverSide: Math.round(Math.max(180, Math.min(320, height - 340, width - 32)))
            readonly property real coverSide0: stage.wideMode ? wideCoverSide : compactCoverSide
            readonly property real infoW0: stage.wideMode
                ? Math.max(300, contentW - coverSide0 - splitGap)
                : Math.min(width, 580)
            readonly property real groupW0: stage.wideMode ? (coverSide0 + splitGap + infoW0) : infoW0
            readonly property real groupH0: stage.wideMode
                ? Math.max(coverSide0, editorialCol.implicitHeight)
                : (coverSide0 + 28 + editorialCol.implicitHeight)
            readonly property real groupX0: Math.round((width - groupW0) / 2)
            readonly property real groupY0: Math.round((height - groupH0) / 2)

            // Cinema lyrics split mode (lt = 1) geometry — centered in a balanced max-width stage
            // so hiding the right supporting pane never leaves a wide empty void on the right
            readonly property real lyricsStageW: Math.min(width, 1240)
            readonly property real lyricsOriginX: Math.round((width - lyricsStageW) / 2)
            readonly property real lyricsGap: lyricsStageW >= 1040 ? 72 : 44
            readonly property real lyricsColW: Math.round(Math.max(320, Math.min(420, lyricsStageW * 0.36)))
            readonly property real coverSide1: Math.round(Math.max(190, Math.min(360, lyricsColW, height - 290)))
            readonly property real stackH1: coverSide1 + 22 + editorialCol.implicitHeight
            readonly property real stackY1: Math.max(0, Math.round((height - stackH1) / 2))

            // Smooth spring-interpolated cover & editorial bounds
            readonly property real coverSide: coverSide0 + (coverSide1 - coverSide0) * lt
            readonly property real infoW: infoW0 + (lyricsColW - infoW0) * lt
            readonly property real coverX0: stage.wideMode ? groupX0 : Math.round((width - coverSide0) / 2)
            readonly property real coverY0: stage.wideMode ? Math.round((height - coverSide0) / 2) : groupY0
            readonly property real infoX0: stage.wideMode ? (groupX0 + coverSide0 + splitGap) : Math.round((width - infoW0) / 2)
            readonly property real infoY0: stage.wideMode ? Math.round((height - editorialCol.implicitHeight) / 2) : (groupY0 + coverSide0 + 28)

            // ---- 1. Giant Gallery Poster Cover (Clean, Deep Elevation, Morphing Corners) ----
            Item {
                id: coverSlot
                x: canvas.coverX0 + (canvas.lyricsOriginX - canvas.coverX0) * canvas.lt
                y: canvas.coverY0 + (canvas.stackY1 - canvas.coverY0) * canvas.lt
                width: canvas.coverSide
                height: canvas.coverSide
                opacity: canvas.splitLyrics ? 1 : Math.max(0, 1 - canvas.lt * 1.4)
                visible: opacity > 0.01

                    SpringValue {
                        id: playScale
                        target: (stage.playing ? 1.0 : 0.94) * (coverHit.containsMouse ? 1.015 : 1.0)
                        stiffness: 420
                        ratio: 0.74
                        epsilon: 0.002
                        Component.onCompleted: value = target
                    }
                    SpringValue {
                        id: coverRadius
                        target: stage.playing ? Motion.shapeExtraLargeIncreased : Motion.shapeLarge
                        stiffness: 460
                        ratio: 0.76
                        epsilon: 0.1
                        Component.onCompleted: value = target
                    }

                    Item {
                        id: coverCard
                        anchors.centerIn: parent
                        width: parent.width
                        height: parent.height
                        scale: playScale.value * trackSquish.value
                        transform: Translate { x: coverSlide.value }

                        Elevation {
                            anchors.fill: coverSurface
                            radius: Math.max(0, coverRadius.value)
                            level: stage.playing ? 4 : 2
                        }

                        ClippingRectangle {
                            id: coverSurface
                            anchors.fill: parent
                            radius: Math.max(0, coverRadius.value)
                            color: stage.pal.surface_container_highest

                            Icon {
                                anchors.centerIn: parent
                                visible: !stage.hasTrack || (stage._artUrlA === "" && stage._artUrlB === "")
                                name: "music_note"
                                size: 80
                                color: stage.pal.on_surface_variant
                            }

                            // Dual-buffer artwork crossfade inside ClippingRectangle (zero flash on track change)
                            Image {
                                id: coverImgA
                                anchors.fill: parent
                                source: stage._artUrlA
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true
                                mipmap: true
                                sourceSize.width: 960
                                opacity: (!stage._artUseB && status === Image.Ready) ? 1 : 0
                                Behavior on opacity {
                                    NumberAnimation { duration: Motion.expressiveFastEffectsDuration; easing.type: Easing.OutCubic }
                                }
                            }
                            Image {
                                id: coverImgB
                                anchors.fill: parent
                                source: stage._artUrlB
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true
                                mipmap: true
                                sourceSize.width: 960
                                opacity: (stage._artUseB && status === Image.Ready) ? 1 : 0
                                Behavior on opacity {
                                    NumberAnimation { duration: Motion.expressiveFastEffectsDuration; easing.type: Easing.OutCubic }
                                }
                            }

                            MouseArea {
                                id: coverHit
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Music.togglePlaying()
                            }
                        }
                    }
                }

                // ---- 2. Editorial Typography, Scrubber & Hero Transport ----
                Column {
                    id: editorialCol
                    readonly property bool leftAlign: stage.wideMode || stage.lyricsMode
                    x: canvas.infoX0 + (canvas.lyricsOriginX - canvas.infoX0) * canvas.lt
                    y: canvas.infoY0 + (canvas.stackY1 + canvas.coverSide1 + 22 - canvas.infoY0) * canvas.lt
                    width: canvas.infoW
                    spacing: stage.lyricsMode ? 16 : (stage.wideMode ? 28 : 20)
                    opacity: canvas.splitLyrics ? 1 : Math.max(0, 1 - canvas.lt * 1.4)
                    visible: opacity > 0.01

                    // Editorial Metadata Block
                    Column {
                        width: parent.width
                        spacing: stage.lyricsMode ? 6 : (stage.wideMode ? 12 : 8)

                        // Source + Album Eyebrow (clean editorial line, zero pills or dots)
                        Row {
                            x: editorialCol.leftAlign ? 0 : Math.round((parent.width - width) / 2)
                            spacing: 10
                            width: editorialCol.leftAlign ? parent.width : Math.min(parent.width, implicitWidth)

                            StyledText {
                                id: srcEyebrow
                                anchors.verticalCenter: parent.verticalCenter
                                text: stage.srcName === "ytmusic" ? "YOUTUBE MUSIC" : "SPOTIFY"
                                role: "labelMedium"
                                preset: "eyebrow"
                                emphasized: true
                                color: stage.pal.primary
                            }

                            StyledText {
                                id: albumSep
                                visible: albumText.text !== ""
                                anchors.verticalCenter: parent.verticalCenter
                                text: "·"
                                role: "labelMedium"
                                color: Qt.alpha(stage.pal.on_surface_variant, 0.6)
                            }

                            StyledText {
                                id: albumText
                                visible: text !== ""
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(0, Math.min(implicitWidth, editorialCol.width - srcEyebrow.implicitWidth - albumSep.implicitWidth - 20))
                                text: stage.hasTrack ? (stage.track.album || stage.track.contextName || "") : ""
                                role: "bodyMedium"
                                color: stage.pal.on_surface_variant
                                elide: Text.ElideRight
                            }
                        }

                        // Ultra-wide Cinema Poster Display Title (Kinetic Mix)
                        SwapText {
                            width: parent.width
                            horizontalAlignment: editorialCol.leftAlign ? Text.AlignLeft : Text.AlignHCenter
                            value: stage.hasTrack ? (stage.track.title || "Untitled") : "Nothing playing"
                            role: stage.lyricsMode ? "headlineSmall" : (stage.wideMode ? "displayMedium" : "displaySmall")
                            preset: "cinematic"
                            emphasized: true
                            color: stage.pal.on_surface
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }

                        // Clean Clickable Artist Typography with tactile GRAD+ROND variable-font lift
                        Flow {
                            x: editorialCol.leftAlign ? 0 : Math.round((parent.width - width) / 2)
                            width: editorialCol.leftAlign ? parent.width : Math.min(parent.width, implicitWidth)
                            spacing: 8

                            readonly property var artistList: {
                                if (!stage.hasTrack) return [];
                                if (stage.track.artists && stage.track.artists.length > 0)
                                    return stage.track.artists.slice(0, 3);
                                if (stage.track.artist)
                                    return [{ id: "", name: stage.track.artist, source: stage.srcName }];
                                return [];
                            }

                            Repeater {
                                model: parent.artistList
                                delegate: Row {
                                    id: artEntry
                                    required property var modelData
                                    required property int index
                                    readonly property bool navigable: !!(modelData && modelData.id)
                                    spacing: 8

                                    StyledText {
                                        visible: artEntry.index > 0
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "·"
                                        role: stage.wideMode ? "titleLarge" : "titleMedium"
                                        color: Qt.alpha(stage.pal.on_surface_variant, 0.5)
                                    }

                                    Item {
                                        anchors.verticalCenter: parent.verticalCenter
                                        implicitWidth: artTxt.implicitWidth
                                        implicitHeight: artTxt.implicitHeight

                                        StyledText {
                                            id: artTxt
                                            text: artEntry.modelData ? (artEntry.modelData.name || "") : ""
                                            role: stage.wideMode ? "titleLarge" : "titleMedium"
                                            preset: "editorial"
                                            active: artHover.containsMouse && artEntry.navigable
                                            color: artHover.containsMouse && artEntry.navigable
                                                ? stage.pal.primary
                                                : stage.pal.on_surface_variant
                                            font.underline: artHover.containsMouse && artEntry.navigable
                                        }

                                        MouseArea {
                                            id: artHover
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            enabled: artEntry.navigable
                                            cursorShape: artEntry.navigable ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: if (artEntry.navigable) Music.openArtist(artEntry.modelData)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Full-Width Tactile WavyProgress Scrubber
                    Column {
                        width: parent.width
                        spacing: 6

                        Item {
                            id: scrubHost
                            width: parent.width
                            height: 36

                            // Floating inverse_surface time bubble while dragging
                            Rectangle {
                                id: timeBubble
                                visible: bubbleT.value > 0.01
                                opacity: Math.min(1, bubbleT.value * 1.4)
                                scale: 0.72 + 0.28 * bubbleT.value
                                transformOrigin: Item.Bottom
                                SpringValue {
                                    id: bubbleT
                                    target: stage.dragging ? 1 : 0
                                    stiffness: 760
                                    ratio: 0.65
                                    epsilon: 0.005
                                }
                                width: Math.max(54, bubbleTxt.implicitWidth + 22)
                                height: 36
                                radius: height / 2
                                color: stage.pal.inverse_surface
                                anchors.bottom: parent.top
                                anchors.bottomMargin: 6
                                x: Math.max(0, Math.min(scrubHost.width - width, stage.progress * scrubHost.width - width / 2))

                                StyledText {
                                    id: bubbleTxt
                                    anchors.centerIn: parent
                                    text: stage.fmtTime(stage.progress * stage.duration)
                                    role: "labelLarge"
                                    emphasized: true
                                    color: stage.pal.inverse_on_surface
                                }
                            }

                            WavyProgress {
                                anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
                                value: stage.progress
                                thickness: 6
                                amplitude: stage.playing ? 2.8 : 0
                                wavelength: 26
                                waving: stage.playing && !stage.dragging
                                handle: true
                                handlePressed: stage.dragging
                                showStop: true
                                activeColor: stage.pal.primary
                                trackColor: stage.pal.secondary_container
                            }

                            MouseArea {
                                id: scrubMouse
                                anchors.fill: parent
                                cursorShape: stage.hasTrack ? Qt.PointingHandCursor : Qt.ArrowCursor
                                preventStealing: true
                                onPressed: m => {
                                    if (!stage.hasTrack) return;
                                    stage.dragging = true;
                                    stage.dragFrac = Math.max(0, Math.min(1, m.x / Math.max(1, width)));
                                }
                                onPositionChanged: m => {
                                    if (stage.dragging)
                                        stage.dragFrac = Math.max(0, Math.min(1, m.x / Math.max(1, width)));
                                }
                                onReleased: {
                                    if (stage.dragging) {
                                        const f = stage.dragFrac;
                                        stage.dragging = false;
                                        stage.commitSeek(f);
                                    }
                                }
                            }
                        }

                        // Tabular RollingDigits timestamps row
                        Item {
                            width: parent.width
                            height: 18

                            RollingDigits {
                                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                                text: stage.fmtTime(stage.dragging ? stage.dragFrac * stage.duration : stage.position)
                                role: "labelMedium"
                                emphasized: true
                                color: stage.pal.on_surface_variant
                            }
                            RollingDigits {
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                text: stage.fmtTime(stage.duration)
                                role: "labelMedium"
                                emphasized: true
                                color: stage.pal.on_surface_variant
                            }
                        }
                    }

                    // Hero Transport: Detached 80 px Medium FAB + 68 px Floating Toolbar Pill
                    Row {
                        id: transportRow
                        x: editorialCol.leftAlign ? 0 : Math.round((parent.width - width) / 2)
                        spacing: 14
                        transformOrigin: editorialCol.leftAlign ? Item.Left : Item.Center
                        scale: Math.min(1, editorialCol.width / Math.max(1, implicitWidth))

                        // Detached 80 x 80 Medium Play/Pause Toggle FAB (anchors the left editorial axis)
                        Item {
                            id: heroFabHost
                            anchors.verticalCenter: parent.verticalCenter
                            width: 80
                            height: 80
                            scale: 1 - 0.07 * fabPressT.value

                            SpringValue {
                                id: fabPressT
                                target: heroFabBody.pressed ? 1 : 0
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.004
                                Component.onCompleted: value = 0
                            }

                            SpringValue {
                                id: heroFabCk
                                target: stage.playing ? 1 : 0
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.002
                                Component.onCompleted: value = target
                            }
                            readonly property real prog: Math.max(0, Math.min(1, heroFabCk.value))
                            function mix(a, b, t) {
                                return Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, a.a + (b.a - a.a) * t);
                            }

                            Elevation {
                                anchors.fill: heroFabBody
                                radius: heroFabBody.radius
                                level: !heroFabBody.enabled ? 0 : heroFabBody.hovered && !heroFabBody.pressed ? 3 : 2
                            }

                            Clickable {
                                id: heroFabBody
                                anchors.fill: parent
                                enabled: stage.hasTrack
                                animate: !heroFabCk.moving
                                color: enabled
                                    ? heroFabHost.mix(stage.pal.primary_container, stage.pal.primary, heroFabHost.prog)
                                    : Qt.alpha(stage.pal.on_surface, Motion.disabledContainer)
                                contentColor: enabled
                                    ? heroFabHost.mix(stage.pal.on_primary_container, stage.pal.on_primary, heroFabHost.prog)
                                    : Qt.alpha(stage.pal.on_surface, Motion.disabledContent)
                                // Morphs Motion.shapeLargeIncreased (20 px) -> full circle (40 px) when playing
                                restRadius: Motion.shapeLargeIncreased + (height / 2 - Motion.shapeLargeIncreased) * heroFabHost.prog
                                pressedRadius: stage.playing ? restRadius : Motion.shapeLarge
                                onClicked: Music.togglePlaying()

                                Tooltip { text: stage.playing ? "Pause" : "Play"; keys: "Space" }

                                readonly property string wantIcon: heroFabHost.prog > 0.5 ? "pause" : "play_arrow"
                                property string curIcon: wantIcon
                                property string prevIcon: ""
                                // icon swap: the old icon shrinks out as the new one springs in (scale overshoots a little)
                                readonly property real xf: heroXf.value
                                SpringValue {
                                    id: heroXf
                                    target: 1
                                    stiffness: 520
                                    ratio: 0.72
                                    epsilon: 0.004
                                }
                                onWantIconChanged: {
                                    prevIcon = curIcon;
                                    curIcon = wantIcon;
                                    heroXf.jump(0);
                                    heroXf.fling(1, 0);
                                }

                                Icon {
                                    anchors.centerIn: parent
                                    visible: heroFabBody.xf < 1 && heroFabBody.prevIcon !== ""
                                    name: heroFabBody.prevIcon
                                    size: 32
                                    filled: true
                                    color: heroFabBody.contentColor
                                    fadeColor: false
                                    kick: false
                                    opacity: 1 - heroFabBody.xf
                                    scale: 1 - 0.35 * heroFabBody.xf
                                }
                                Icon {
                                    anchors.centerIn: parent
                                    name: heroFabBody.curIcon
                                    size: 32
                                    filled: true
                                    color: heroFabBody.contentColor
                                    fadeColor: false
                                    kick: false
                                    opacity: heroFabBody.xf
                                    scale: 0.65 + 0.35 * heroFabBody.xf
                                }
                            }
                        }

                        // 68 px Floating Toolbar Pill
                        Item {
                            anchors.verticalCenter: parent.verticalCenter
                            width: heroBtnGroup.implicitWidth + 28
                            height: 68

                            Elevation {
                                anchors.fill: heroPill
                                radius: heroPill.radius
                                level: 3
                            }
                            Rectangle {
                                id: heroPill
                                anchors.fill: parent
                                radius: height / 2
                                color: stage.pal.surface_container_high

                                ButtonGroup {
                                    id: heroBtnGroup
                                    anchors.centerIn: parent
                                    spacing: 6
                                    expandedRatio: 0.16

                                    IconButton {
                                        size: "s"
                                        icon: "shuffle"
                                        checkable: true
                                        checked: Music.shuffle
                                        enabled: stage.hasTrack
                                        color: Music.shuffle ? stage.pal.secondary_container : "transparent"
                                        contentColor: !stage.hasTrack
                                            ? Qt.alpha(stage.pal.on_surface, Motion.disabledContent)
                                            : Music.shuffle ? stage.pal.on_secondary_container : stage.pal.on_surface_variant
                                        onClicked: Music.toggleShuffle()
                                        Tooltip { text: Music.shuffle ? "Shuffle on" : "Shuffle" }
                                    }

                                    IconButton {
                                        size: "m"
                                        widthMode: "narrow"
                                        icon: "skip_previous"
                                        iconSize: 28
                                        enabled: stage.hasTrack
                                        contentColor: stage.hasTrack ? stage.pal.on_surface : Qt.alpha(stage.pal.on_surface, Motion.disabledContent)
                                        onClicked: Music.previous()
                                        Tooltip { text: "Previous"; keys: "Shift+P" }
                                    }

                                    IconButton {
                                        size: "m"
                                        widthMode: "narrow"
                                        icon: "skip_next"
                                        iconSize: 28
                                        enabled: stage.hasTrack
                                        contentColor: stage.hasTrack ? stage.pal.on_surface : Qt.alpha(stage.pal.on_surface, Motion.disabledContent)
                                        onClicked: Music.next()
                                        Tooltip { text: "Next"; keys: "Shift+N" }
                                    }

                                    IconButton {
                                        size: "s"
                                        icon: Music.repeatMode === 2 ? "repeat_one" : "repeat"
                                        checkable: true
                                        checked: Music.repeatMode > 0
                                        enabled: stage.hasTrack
                                        color: Music.repeatMode > 0 ? stage.pal.secondary_container : "transparent"
                                        contentColor: !stage.hasTrack
                                            ? Qt.alpha(stage.pal.on_surface, Motion.disabledContent)
                                            : Music.repeatMode > 0 ? stage.pal.on_secondary_container : stage.pal.on_surface_variant
                                        onClicked: Music.cycleRepeat()
                                        Tooltip { text: Music.repeatMode === 2 ? "Repeat one" : Music.repeatMode === 1 ? "Repeat all" : "Repeat off" }
                                    }

                                    // Authentic M3E IconToggleButton (round ↔ rounded-square shapeMedium + outline → filled heart + ShapeBurst)
                                    IconButton {
                                        id: likeBtn
                                        size: "s"
                                        icon: "favorite"
                                        checkable: true
                                        checked: stage.liked
                                        enabled: stage.hasTrack
                                        color: stage.liked ? stage.pal.tertiary_container : "transparent"
                                        contentColor: !stage.hasTrack
                                            ? Qt.alpha(stage.pal.on_surface, Motion.disabledContent)
                                            : stage.liked ? stage.pal.on_tertiary_container : stage.pal.on_surface_variant
                                        onClicked: Music.toggleLike()
                                        Tooltip { text: stage.liked ? "Unlike" : "Like"; keys: "L" }
                                    }
                                }
                            }
                        }
                    }
                }

            // ---- 3. Split-Stage Cinema Lyrics (inside the Now Playing card over blurred backdrop) ----
            MusicCinemaLyrics {
                id: cinemaLyrics
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                x: canvas.splitLyrics ? (canvas.lyricsOriginX + canvas.lyricsColW + canvas.lyricsGap) : 0
                width: Math.max(0, canvas.splitLyrics ? (canvas.lyricsStageW - canvas.lyricsColW - canvas.lyricsGap) : canvas.width)
                pal: stage.pal
                syncBarOpen: stage.lyricsSyncOpen
                opacity: Math.max(0, (canvas.lt - 0.12) / 0.88)
                visible: opacity > 0.01
                enabled: stage.lyricsMode
                transform: Translate { x: (1 - canvas.lt) * 44 }
            }
        }

        // Ephemeral M3E ShapeBurst celebration when liking a track (CPU-gated: 0% idle)
        ShapeBurst {
            id: likeBurst
            anchors.fill: parent
            z: 10
            directionY: -1
            spreadX: 72
            spreadY: 34
            playSound: false
            seen: stage.visible && stage.expanded && !!stage.Window.window && stage.Window.window.visible
        }
    }
}
