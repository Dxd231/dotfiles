import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Continue widget — unplated Android 16 / M3E Expressive split-bento of floating full-bleed cover tiles
// (the anime you watched last and the manga you read last). Each tile floats directly on the desktop with
// its own elevation, dramatic 100 Hz corner morph (shapeExtraLargeIncreased -> shapeExtraExtraLarge on hover
// -> shapeLarge on press), 1.09x spring cover zoom over a flat dimmed scrim, a vivid paired-role kind pill,
// a pop-in spinning cookie9->sunny action medallion, sibling dimming, and a chunky wavy progress bar.
// Tap a tile to resume (player at that file, reader at that volume); the host DesktopCard owns press/drag
// and delegates clicks via `tapAt` so dragging via the grip never fights a tap.
Item {
    id: root

    // the series watched or read most recently, off the shelf entries the user removed excluded
    function latest(manga) {
        let best = null;
        for (const s of Immersion.seriesList) {
            if (!(s.last > 0) || s.kind === "book" || (s.kind === "manga") !== manga || !Immersion.onShelf(s.key, s.last))
                continue;
            if (!best || s.last > best.last)
                best = s;
        }
        return best;
    }
    readonly property var video: latest(false)
    readonly property var manga: latest(true)
    readonly property bool hasAny: video !== null || manga !== null

    // video: current episode (or highest completed) + smooth partial progress into it; manga: the reader's share
    readonly property int videoEp: !video ? 0 : (video.currentEp > 0 ? video.currentEp : video.watchedEp)
    readonly property real videoFrac: {
        if (!video)
            return -1;
        const tot = video.total || 0;
        if (tot > 0) {
            const done = video.watchedEp || 0;
            const epFrac = video.lastDur > 0 ? Math.min(1, Math.max(0, (video.lastPos || 0) / video.lastDur)) : 0;
            const cur = video.currentEp > done ? (done + epFrac) : done;
            if (cur > 0)
                return Math.min(1, cur / tot);
        }
        return video.progress !== null && video.progress !== undefined ? video.progress
            : tot > 0 ? Math.min(1, (video.watchedEp || 0) / tot) : -1;
    }
    readonly property real mangaFrac: manga && manga.progress !== null && manga.progress !== undefined ? manga.progress : -1
    readonly property string videoDetail: !video ? "" : video.partKind === "movie" ? "Movie"
        : videoEp > 0 ? "Ep " + videoEp + (video.total > 0 ? " / " + video.total : "") : "Watching"
    readonly property string mangaDetail: {
        if (!manga)
            return "";
        const bits = [];
        if (manga.partName)
            bits.push(manga.partName);
        if (mangaFrac >= 0)
            bits.push(Math.round(mangaFrac * 100) + "%");
        return bits.length > 0 ? bits.join(" · ") : "Reading";
    }

    function resumeVideo() {
        if (video)
            Mpv.resume(video.path);
    }
    function resumeManga() {
        if (!manga)
            return;
        const vol = (manga.face || manga).mangaVol;
        Manga.show(vol !== undefined ? vol : -1);
    }

    // set by the host from the card: the pointer is down, and where
    property bool cardPressed: false
    // the host says when the card can be seen; continuous motion is gated on this
    property bool seen: true
    property real pointX: 0
    property real pointY: 0
    function hits(panel) {
        const p = panel.mapFromItem(root, pointX, pointY);
        return panel.visible && panel.present && panel.contains(p);
    }
    // a click on the card (not after a drag): the tile under it is resumed
    function tapAt(x, y) {
        pointX = x;
        pointY = y;
        if (hits(videoPanel))
            resumeVideo();
        else if (hits(mangaPanel))
            resumeManga();
    }

    readonly property bool both: video !== null && manga !== null
    // the split-bento gap closes smoothly when one of the two tiles is absent
    SpringValue {
        id: seamSpring
        target: root.both ? 12 : 0
        stiffness: 700
        ratio: 0.78
    }
    readonly property real seam: seamSpring.value
    readonly property real avail: width - seam

    component Tile: Item {
        id: tile

        property bool present: false
        property bool wide: false
        property string kindLabel: "Anime"
        property string title
        property string detail
        property string cover
        property string glyph: "movie"
        property string actionIcon: "play_arrow"
        // 0..1, or negative when the progress is not known
        property real fraction: -1
        property color container: Colors.primary_container
        property color content: Colors.on_primary_container
        property color accent: Colors.primary
        property color textOnAccent: Colors.on_primary
        // the width the content lays out in; stays put while the tile itself narrows or widens
        property real faceWidth: 0
        property bool pressed: false
        // sibling is hovered: gently dim this tile so the hovered one takes the stage
        property bool dimmed: false
        readonly property bool hovered: hover.hovered
        readonly property bool hasArt: poster.status === Image.Ready
        readonly property color fg: hasArt ? "#ffffff" : tile.content
        readonly property color fgSub: hasArt ? Qt.alpha("#ffffff", 0.84) : Qt.alpha(tile.content, 0.80)

        height: parent ? parent.height : 0
        visible: width > 1
        opacity: present ? (dimmed ? 0.68 : 1) : 0
        Behavior on opacity { Fade {} }

        SpringValue {
            id: wSpring
            target: tile.present ? tile.faceWidth : 0
            stiffness: 380
            ratio: 0.80
        }
        width: wSpring.value

        // Android 16 expressive corner morph (32 -> 48 hover -> 16 press), art zoom, press settle, medallion pop
        SpringValue {
            id: cornerSpring
            target: tile.pressed ? Motion.shapeLarge
                : tile.hovered ? Motion.shapeExtraExtraLarge
                : Motion.shapeExtraLargeIncreased
            stiffness: 620
            ratio: 0.68
        }
        SpringValue {
            id: artZoom
            target: tile.pressed ? 1.03 : tile.hovered ? 1.09 : 1.0
            stiffness: 520
            ratio: 0.72
        }
        SpringValue {
            id: pressScale
            target: tile.pressed ? 0.97 : 1.0
            stiffness: 800
            ratio: 0.70
        }
        SpringValue {
            id: medallionScale
            target: tile.pressed ? 0.92 : tile.hovered ? 1.0 : 0.42
            stiffness: 650
            ratio: 0.58
        }

        scale: pressScale.value

        Elevation {
            anchors.fill: clipBox
            radius: cornerSpring.value
            level: tile.hovered ? 4 : 2
        }

        ClippingRectangle {
            id: clipBox
            anchors.fill: parent
            radius: cornerSpring.value
            color: tile.container

            // the face keeps its own width while the tile narrows, so nothing squeezes mid-close
            Item {
                id: face
                anchors { top: parent.top; horizontalCenter: parent.horizontalCenter }
                width: Math.max(1, tile.faceWidth)
                height: parent.height

                // Full-bleed crisp cover artwork with spring zoom-on-hover
                Image {
                    id: poster
                    anchors.fill: parent
                    source: tile.cover ? "file://" + tile.cover : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    smooth: true
                    sourceSize: Qt.size(560, 560)
                    scale: artZoom.value
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { Fade {} }
                }

                // Sculptural fallback when no cover file is loaded
                Item {
                    anchors.fill: parent
                    visible: !tile.hasArt
                    Rectangle {
                        anchors.fill: parent
                        color: tile.container
                    }
                    MorphShape {
                        anchors { right: parent.right; top: parent.top; rightMargin: -34; topMargin: -34 }
                        width: 156
                        height: 156
                        shape: "cookie9"
                        fromShape: "cookie9"
                        color: Qt.alpha(tile.accent, 0.20)
                    }
                    Icon {
                        anchors.centerIn: parent
                        anchors.verticalCenterOffset: -18
                        size: 46
                        name: tile.glyph
                        color: Qt.alpha(tile.content, 0.65)
                        scale: artZoom.value
                    }
                }

                // Uniform flat dimmed scrim (zero gradients, crisp white typography over any cover art)
                Rectangle {
                    anchors.fill: parent
                    visible: tile.hasArt
                    color: Qt.tint(Qt.alpha(Colors.scrim, 0.54), Qt.alpha(tile.container, 0.22))
                }

                // Borderless tonal accent wash on hover
                Rectangle {
                    anchors.fill: parent
                    color: Qt.alpha(tile.accent, tile.hovered ? 0.14 : 0)
                    Behavior on color { ColorFade {} }
                }

                StateLayer {
                    tint: tile.fg
                    hovered: tile.hovered
                    pressed: tile.pressed
                }

                // Top-left vivid solid paired-role kind pill
                Rectangle {
                    id: kindPill
                    anchors { left: parent.left; top: parent.top; leftMargin: 16; topMargin: 16 }
                    height: 28
                    width: 10 + kindRow.implicitWidth + 12
                    radius: height / 2
                    color: tile.accent

                    Row {
                        id: kindRow
                        anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                        spacing: 5
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 15
                            name: tile.glyph
                            color: tile.textOnAccent
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            emphasized: true
                            preset: "eyebrow"
                            color: tile.textOnAccent
                            text: tile.kindLabel
                        }
                    }
                }

                // Pop-in spinning ShapeBadge action medallion (clears both top-left pill and top-right drag grip)
                ShapeBadge {
                    id: playMedallion
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -18
                    width: tile.wide ? 64 : 56
                    height: tile.wide ? 64 : 56
                    shapeRest: "cookie9"
                    shapeActive: "sunny"
                    calmRest: false
                    ownHover: false
                    active: tile.hovered
                    spinning: tile.hovered && root.seen
                    spinSpeed: 28
                    color: tile.accent
                    scale: medallionScale.value
                    opacity: tile.hovered ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { Fade { speed: "fast" } }

                    Icon {
                        anchors.centerIn: parent
                        size: tile.wide ? 30 : 26
                        name: tile.actionIcon
                        color: tile.textOnAccent
                    }
                }

                // Bottom editorial block: bold title, clean bare episode/volume detail, chunky wavy progress
                Column {
                    anchors {
                        left: parent.left
                        right: parent.right
                        bottom: parent.bottom
                        leftMargin: 16
                        rightMargin: 16
                        bottomMargin: 16
                    }
                    spacing: 6

                    SwapText {
                        width: parent.width
                        role: tile.wide ? "titleLarge" : "titleMedium"
                        emphasized: true
                        jp: true
                        maximumLineCount: 2
                        wrapMode: Text.Wrap
                        elide: Text.ElideRight
                        color: tile.fg
                        value: tile.title
                    }

                    Row {
                        visible: tile.detail !== ""
                        width: parent.width
                        spacing: 6

                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 6
                            height: 6
                            radius: 3
                            color: tile.accent
                        }
                        SwapText {
                            width: Math.max(0, parent.width - 12)
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            emphasized: true
                            elide: Text.ElideRight
                            color: tile.fgSub
                            value: tile.detail
                        }
                    }

                    // Chunky wavy progress bar (waves while hovered & visible)
                    WavyProgress {
                        width: parent.width
                        height: 10
                        thickness: 5
                        visible: tile.fraction >= 0
                        value: Math.max(0, tile.fraction)
                        waving: tile.hovered && root.seen
                        activeColor: tile.accent
                        trackColor: tile.hasArt ? Qt.alpha("#ffffff", 0.28) : Qt.alpha(tile.content, 0.22)
                    }
                }
            }
        }

        // hover only: the host DesktopCard's MouseArea owns press, drag and click (see `tapAt`)
        HoverHandler { id: hover }
    }

    Item {
        anchors.fill: parent

        Tile {
            id: videoPanel
            x: 0
            present: root.video !== null
            wide: !root.both
            faceWidth: root.avail / (root.both ? 2 : 1)
            kindLabel: "Anime"
            title: root.video ? (root.video.title || root.video.name) : ""
            detail: root.videoDetail
            cover: root.video ? root.video.cover || "" : ""
            glyph: "movie"
            actionIcon: "play_arrow"
            fraction: root.videoFrac
            container: Colors.primary_container
            content: Colors.on_primary_container
            accent: Colors.primary
            textOnAccent: Colors.on_primary
            pressed: root.cardPressed && root.hits(videoPanel)
            dimmed: root.both && mangaPanel.hovered && !videoPanel.hovered
        }
        Tile {
            id: mangaPanel
            x: videoPanel.width + root.seam
            present: root.manga !== null
            wide: !root.both
            faceWidth: root.avail / (root.both ? 2 : 1)
            kindLabel: "Manga"
            title: root.manga ? root.manga.name : ""
            detail: root.mangaDetail
            cover: root.manga ? root.manga.cover || "" : ""
            glyph: "auto_stories"
            actionIcon: "auto_stories"
            fraction: root.mangaFrac
            container: Colors.tertiary_container
            content: Colors.on_tertiary_container
            accent: Colors.tertiary
            textOnAccent: Colors.on_tertiary
            pressed: root.cardPressed && root.hits(mangaPanel)
            dimmed: root.both && videoPanel.hovered && !mangaPanel.hovered
        }
    }
}
