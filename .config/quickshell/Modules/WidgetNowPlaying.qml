import QtQuick
import qs
import qs.Components
import qs.Services

// Now-playing card face: cover in a shape mask (cookie4 paused, sunny playing), title and artist, a
// connected prev / play / next group, the current lyric line (from Services/Lyrics, the same fetch as the music
// popup) and a wavy progress bar. An instrumental break shows the filling ring the lyric pane uses.
Item {
    id: root

    readonly property var player: Lyrics.player
    readonly property bool has: !!player
    readonly property bool playing: Lyrics.isPlaying
    readonly property real length: has && player.length > 0 ? player.length : 0

    // Lyrics only ticks the position while it has synced lines; keep the bar moving without them
    Timer {
        interval: 1000
        repeat: true
        running: root.visible && root.playing && !(Lyrics.synced && Lyrics.hasLyrics)
        onTriggered: if (root.player && root.player.positionChanged) root.player.positionChanged()
    }

    ShapeMask {
        id: cover
        anchors { left: parent.left; top: parent.top; margins: 20 }
        width: 96
        height: 96
        source: root.has && root.player.trackArtUrl ? root.player.trackArtUrl : ""
        sourceWidth: 192
        shape: "cookie4"
        activeShape: "sunny"
        active: root.playing
    }

    Column {
        anchors { left: cover.right; right: parent.right; top: cover.top; leftMargin: 16; rightMargin: 20 }
        spacing: 2
        SwapText {
            width: parent.width
            value: root.has ? root.player.trackTitle || "Unknown track" : ""
            role: "titleMedium"
            emphasized: true
            jp: true
            elide: Text.ElideRight
            color: Colors.on_secondary_container
        }
        SwapText {
            width: parent.width
            value: root.has ? root.player.trackArtist || "" : ""
            role: "bodyMedium"
            jp: true
            elide: Text.ElideRight
            color: Qt.alpha(Colors.on_secondary_container, 0.72)
        }
    }

    // connected transport group, sitting on the cover's bottom line
    Row {
        anchors { left: cover.right; leftMargin: 16; bottom: cover.bottom }
        spacing: 2
        IconButton {
            size: "s"
            style: "tonal"
            icon: "skip_previous"
            enabled: root.has && root.player.canGoPrevious
            onClicked: root.player.previous()
        }
        IconButton {
            size: "s"
            widthMode: "wide"
            style: "filled"
            icon: root.playing ? "pause" : "play_arrow"
            // round while paused, square-ish while playing
            restRadius: root.playing ? Motion.shapeMedium : height / 2
            enabled: root.has && root.player.canTogglePlaying
            onClicked: root.player.togglePlaying()
        }
        IconButton {
            size: "s"
            style: "tonal"
            icon: "skip_next"
            enabled: root.has && root.player.canGoNext
            onClicked: root.player.next()
        }
    }

    // ---- the current lyric line (or the album, when there are no lyrics) ----
    Item {
        id: lyricZone
        anchors { left: parent.left; right: parent.right; top: cover.bottom; leftMargin: 20; rightMargin: 20; topMargin: 12 }
        height: 60
        readonly property bool inGap: Lyrics.activeLine !== null && Lyrics.isGap(Lyrics.activeLine)

        SwapText {
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
            value: Lyrics.hasLyrics ? Lyrics.activeText : root.has ? root.player.trackAlbum || "" : ""
            role: Lyrics.hasLyrics ? "titleLarge" : "bodyMedium"
            emphasized: Lyrics.hasLyrics
            jp: true
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            color: Lyrics.hasLyrics ? Colors.on_secondary_container : Qt.alpha(Colors.on_secondary_container, 0.6)
            opacity: lyricZone.inGap ? 0 : 1
            Behavior on opacity { Fade { speed: "default" } }
        }
        WavyRing {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            width: 36
            height: 36
            thickness: 4
            amplitude: 1.6
            waves: 9
            value: lyricZone.inGap ? Lyrics.gapProgress(Lyrics.activeLine) : 0
            waving: lyricZone.inGap && root.playing
            activeColor: Colors.primary
            trackColor: Qt.tint(Colors.secondary_container, Qt.alpha(Colors.on_secondary_container, 0.14))
            opacity: lyricZone.inGap ? 1 : 0
            scale: lyricZone.inGap ? 1 : 0.6
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
            Behavior on scale { Spring { speed: "default" } }
        }
    }

    WavyProgress {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20 }
        height: 12
        value: root.length > 0 ? Lyrics.position / root.length : 0
        waving: root.playing
        activeColor: Colors.primary
        trackColor: Qt.tint(Colors.secondary_container, Qt.alpha(Colors.on_secondary_container, 0.14))
    }
}
