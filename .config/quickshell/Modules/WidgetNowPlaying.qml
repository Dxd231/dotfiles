import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Android 16 Lock-Screen Media Player widget:
// Full-bleed vivid album artwork with a flat dimmed scrim (no opaque deck, no gradients), floating
// top-left sunny<->cookie4 live badge, top-right timestamp pill, bold title/artist + active synced lyric,
// giant 64×64 Android 16 Play/Pause FAB on the right morphing via 100 Hz SpringValue between circle
// (paused) and shapeLargeIncreased squircle (playing), and a full-width chunky WavyProgress scrubber
// flanked by skip_previous / skip_next along the bottom.
Item {
    id: root

    // the host says when the card can be seen; continuous motion (wave, timer) is gated on this
    property bool seen: true

    readonly property var player: Lyrics.player
    readonly property bool has: !!player
    readonly property bool playing: Lyrics.isPlaying
    readonly property bool live: seen && visible && playing
    // the position shown, held while the card can't be seen: Lyrics ticks every 40 ms with synced lyrics, and
    // each tick redrew the whole full-screen widgets layer under the windows
    property real pos: 0
    Binding on pos {
        when: root.seen && root.visible
        value: Lyrics.position
        restoreMode: Binding.RestoreNone
    }
    readonly property real length: has && player.length > 0 ? player.length : 0
    readonly property string artUrl: has && player.trackArtUrl ? player.trackArtUrl : ""

    // Dynamic MediaPalette accents + crisp light foreground over dimmed full-bleed artwork
    readonly property color fallbackBg: MediaPalette.hasTint ? MediaPalette.accentContainer : Colors.secondary_container
    readonly property color accentBg: MediaPalette.accent
    readonly property color accentFg: MediaPalette.textOnAccent
    readonly property color fgMain: fullArt.status === Image.Ready ? "#FFFFFF"
        : (MediaPalette.hasTint ? MediaPalette.textOnAccentContainer : Colors.on_secondary_container)
    readonly property color fgSub: Qt.alpha(fgMain, 0.80)
    readonly property color chipBg: Qt.alpha(Colors.scrim, 0.52)

    function fmtTime(sec) {
        if (!(sec >= 0) || !isFinite(sec))
            return "0:00";
        const s = Math.floor(sec);
        const m = Math.floor(s / 60);
        const r = s % 60;
        return m + ":" + (r < 10 ? "0" : "") + r;
    }

    // Lyrics only ticks the position while it has synced lines; keep the bar and clock moving without them
    Timer {
        interval: 1000
        repeat: true
        running: root.live && !(Lyrics.synced && Lyrics.hasLyrics)
        onTriggered: if (root.player && root.player.positionChanged) root.player.positionChanged()
    }

    ClippingRectangle {
        id: clip
        anchors.fill: parent
        radius: Motion.shapeExtraLargeIncreased
        color: root.fallbackBg
        Behavior on color { ColorFade {} }

        // ---- 1) Full-bleed vivid album artwork (crisp, unblurred, gentle hover zoom) ----
        SpringValue {
            id: artZoom
            target: artHover.hovered ? 1.06 : root.playing ? 1.02 : 1.0
            stiffness: 420
            ratio: 0.76
        }

        Image {
            id: fullArt
            anchors.fill: parent
            source: root.artUrl
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
            sourceSize: Qt.size(512, 512)
            scale: artZoom.value
            opacity: status === Image.Ready ? 1 : 0
            Behavior on opacity { Fade {} }
        }

        // Uniform flat dimmed scrim across the full artwork (no gradients, no opaque bottom box)
        Rectangle {
            anchors.fill: parent
            color: fullArt.status === Image.Ready
                ? Qt.tint(Qt.alpha(Colors.scrim, 0.56), Qt.alpha(root.fallbackBg, 0.24))
                : "transparent"
            Behavior on color { ColorFade {} }
        }

        HoverHandler { id: artHover }

        // ---- 2) Top-left sculptural live badge + bare timestamp (leaves top-right artwork clean) ----
        Row {
            anchors { left: parent.left; top: parent.top; leftMargin: 18; topMargin: 16 }
            spacing: 10

            Item {
                anchors.verticalCenter: parent.verticalCenter
                width: 38
                height: 38

                SpringValue {
                    id: badgeMorph
                    target: root.playing ? 1 : 0
                    stiffness: 380
                    ratio: 0.78
                    epsilon: 0.002
                }

                MorphShape {
                    anchors.fill: parent
                    fromShape: "cookie4"
                    shape: "sunny"
                    morph: badgeMorph.value
                    color: root.accentBg
                }

                Icon {
                    anchors.centerIn: parent
                    size: 18
                    name: root.playing ? "graphic_eq" : "music_note"
                    color: root.accentFg
                }
            }

            StyledText {
                visible: root.length > 0
                anchors.verticalCenter: parent.verticalCenter
                role: "labelMedium"
                emphasized: true
                preset: "badge"
                color: root.fgSub
                text: root.fmtTime(root.pos) + " / " + root.fmtTime(root.length)
            }
        }

        // ---- 3) Track Title, Artist & Giant 64×64 Floating Play/Pause FAB ----
        Column {
            id: metaCol
            anchors {
                left: parent.left
                right: playFab.left
                bottom: lyricZone.top
                leftMargin: 20
                rightMargin: 14
                bottomMargin: 10
            }
            spacing: 2

            SwapText {
                width: parent.width
                value: root.has ? root.player.trackTitle || "Unknown track" : ""
                role: "headlineSmall"
                emphasized: true
                preset: "editorial"
                jp: true
                elide: Text.ElideRight
                color: root.fgMain
            }

            SwapText {
                width: parent.width
                value: root.has ? root.player.trackArtist || "" : ""
                role: "bodyMedium"
                emphasized: true
                jp: true
                elide: Text.ElideRight
                color: root.fgSub
            }
        }

        // Giant 64×64 Android 16 Play/Pause FAB (circle paused <-> shapeLargeIncreased squircle playing)
        Rectangle {
            id: playFab
            readonly property bool active: root.has && root.player.canTogglePlaying
            anchors {
                right: parent.right
                verticalCenter: metaCol.verticalCenter
                rightMargin: 18
            }
            width: 64
            height: 64
            radius: fabRadius.value
            color: root.accentBg
            Behavior on color { ColorFade {} }
            opacity: active ? 1 : 0.45
            scale: fabScale.value

            SpringValue {
                id: fabRadius
                target: fabArea.pressed ? Motion.shapeMedium
                    : root.playing ? Motion.shapeLargeIncreased : 32
                stiffness: 760
                ratio: 0.62
            }
            SpringValue {
                id: fabScale
                target: fabArea.pressed ? 0.92 : fabArea.containsMouse ? 1.07 : 1.0
                stiffness: 650
                ratio: 0.64
            }

            Icon {
                anchors.centerIn: parent
                size: 32
                name: root.playing ? "pause" : "play_arrow"
                color: root.accentFg
            }

            MouseArea {
                id: fabArea
                anchors.fill: parent
                hoverEnabled: true
                enabled: playFab.active
                cursorShape: Qt.PointingHandCursor
                onClicked: root.player.togglePlaying()
            }

            Tooltip {
                text: root.playing ? "Pause" : "Play"
                hovered: fabArea.containsMouse && !fabArea.pressed
            }
        }

        // ---- 4) Active Lyric Callout (4 px accent bar + crisp bold line, or WavyRing gap, or album) ----
        Item {
            id: lyricZone
            anchors {
                left: parent.left
                right: parent.right
                bottom: scrubberRow.top
                leftMargin: 20
                rightMargin: 20
                bottomMargin: 10
            }
            height: 32
            readonly property bool inGap: Lyrics.activeLine !== null && Lyrics.isGap(Lyrics.activeLine)
            readonly property bool showLyric: Lyrics.hasLyrics && !inGap

            SpringValue {
                id: barHeight
                target: lyricZone.showLyric ? 22 : 0
                stiffness: 600
                ratio: 0.72
            }

            Rectangle {
                id: accentBar
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                width: 4
                height: barHeight.value
                radius: Motion.shapeFull
                color: root.accentBg
                opacity: lyricZone.showLyric ? 1 : 0
                Behavior on opacity { Fade {} }
            }

            SwapText {
                anchors {
                    left: lyricZone.showLyric ? accentBar.right : parent.left
                    leftMargin: lyricZone.showLyric ? 8 : 0
                    right: parent.right
                    verticalCenter: parent.verticalCenter
                }
                value: Lyrics.hasLyrics ? Lyrics.activeText : root.has ? root.player.trackAlbum || "" : ""
                role: Lyrics.hasLyrics ? "labelLarge" : "labelMedium"
                emphasized: Lyrics.hasLyrics
                jp: true
                maximumLineCount: 1
                elide: Text.ElideRight
                color: Lyrics.hasLyrics ? root.fgMain : root.fgSub
                opacity: lyricZone.inGap ? 0 : 1
                Behavior on opacity { Fade { speed: "default" } }
            }

            SpringValue {
                id: gapScale
                target: lyricZone.inGap ? 1 : 0.8
                stiffness: 380
                ratio: 0.8
            }

            Row {
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                spacing: 8
                opacity: lyricZone.inGap ? 1 : 0
                scale: gapScale.value
                visible: opacity > 0.01
                Behavior on opacity { Fade { speed: "default" } }

                WavyRing {
                    width: 24
                    height: 24
                    thickness: 3
                    amplitude: 1.3
                    waves: 8
                    value: lyricZone.inGap && root.seen ? Lyrics.gapProgress(Lyrics.activeLine) : 0
                    waving: lyricZone.inGap && root.live
                    activeColor: root.accentBg
                    trackColor: Qt.alpha(root.fgMain, 0.28)
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelMedium"
                    emphasized: true
                    color: root.accentBg
                    text: "Instrumental"
                }
            }
        }

        // ---- 5) Full-Width Scrubber Row: [skip_previous] ~~~ WavyProgress ~~~ [skip_next] ----
        Item {
            id: scrubberRow
            anchors {
                left: parent.left
                right: parent.right
                bottom: parent.bottom
                leftMargin: 14
                rightMargin: 14
                bottomMargin: 14
            }
            height: 36

            // Skip previous
            Rectangle {
                id: prevBtn
                readonly property bool active: root.has && root.player.canGoPrevious
                anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                width: 36
                height: 36
                radius: prevRadius.value
                color: prevArea.containsMouse ? Qt.alpha("#FFFFFF", 0.16) : "transparent"
                Behavior on color { ColorFade {} }
                opacity: active ? 1 : 0.4
                scale: prevScale.value

                SpringValue {
                    id: prevRadius
                    target: prevArea.pressed ? Motion.shapeSmall : 18
                    stiffness: 800
                    ratio: 0.65
                }
                SpringValue {
                    id: prevScale
                    target: prevArea.pressed ? 0.90 : prevArea.containsMouse ? 1.08 : 1.0
                    stiffness: 650
                    ratio: 0.68
                }

                Icon {
                    anchors.centerIn: parent
                    size: 22
                    name: "skip_previous"
                    color: root.fgMain
                }

                MouseArea {
                    id: prevArea
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: prevBtn.active
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.player.previous()
                }

                Tooltip {
                    text: "Previous"
                    hovered: prevArea.containsMouse && !prevArea.pressed
                }
            }

            // Full-width chunky Android 16 wavy progress scrubber
            WavyProgress {
                anchors {
                    left: prevBtn.right
                    right: nextBtn.left
                    verticalCenter: parent.verticalCenter
                    leftMargin: 8
                    rightMargin: 8
                }
                height: 20
                thickness: 6
                amplitude: 3
                wavelength: 24
                handle: true
                value: root.length > 0 ? root.pos / root.length : 0
                waving: root.live
                activeColor: root.accentBg
                trackColor: Qt.alpha(root.fgMain, 0.30)
            }

            // Skip next
            Rectangle {
                id: nextBtn
                readonly property bool active: root.has && root.player.canGoNext
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                width: 36
                height: 36
                radius: nextRadius.value
                color: nextArea.containsMouse ? Qt.alpha("#FFFFFF", 0.16) : "transparent"
                Behavior on color { ColorFade {} }
                opacity: active ? 1 : 0.4
                scale: nextScale.value

                SpringValue {
                    id: nextRadius
                    target: nextArea.pressed ? Motion.shapeSmall : 18
                    stiffness: 800
                    ratio: 0.65
                }
                SpringValue {
                    id: nextScale
                    target: nextArea.pressed ? 0.90 : nextArea.containsMouse ? 1.08 : 1.0
                    stiffness: 650
                    ratio: 0.68
                }

                Icon {
                    anchors.centerIn: parent
                    size: 22
                    name: "skip_next"
                    color: root.fgMain
                }

                MouseArea {
                    id: nextArea
                    anchors.fill: parent
                    hoverEnabled: true
                    enabled: nextBtn.active
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.player.next()
                }

                Tooltip {
                    text: "Next"
                    hovered: nextArea.containsMouse && !nextArea.pressed
                }
            }
        }
    }
}
