import QtQuick
import qs
import qs.Components
import qs.Services

// Continue card face: the anime you watched last and the manga you read last, as two connected panels. Each has the
// cover in a calm shape inside a wavy progress ring, the title and where you are. Tap a panel to pick it up again
// (the player at that file, the reader at that volume); the card's own drag area takes the click and `tapAt` finds
// the panel, so dragging works from anywhere on the card. A half with nothing to resume shuts and the other fills
// the card; with neither, `hasAny` is false and the host hides the card.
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

    // video: the AniList-based share when known, else episodes seen of the total; manga: the reader's share
    readonly property real videoFrac: !video ? -1 : video.progress !== null && video.progress !== undefined ? video.progress
        : video.total > 0 ? Math.min(1, video.watchedEp / video.total) : -1
    readonly property real mangaFrac: manga && manga.progress !== null && manga.progress !== undefined ? manga.progress : -1
    readonly property string videoDetail: !video ? "" : video.partKind === "movie" ? "Movie"
        : video.watchedEp > 0 ? "Episode " + video.watchedEp + (video.total > 0 ? " of " + video.total : "") : "Watching"
    readonly property string mangaDetail: {
        if (!manga)
            return "";
        const bits = [];
        if (manga.partName)
            bits.push(manga.partName);
        if (mangaFrac >= 0)
            bits.push(Math.round(mangaFrac * 100) + "%");
        return bits.length > 0 ? bits.join("  ·  ") : "Reading";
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
    // the host says when the card can be seen; the rings drift only then
    property bool seen: true
    property real pointX: 0
    property real pointY: 0
    function hits(panel) {
        const p = panel.mapFromItem(root, pointX, pointY);
        return panel.visible && panel.present && panel.contains(p);
    }
    // a click on the card (not after a drag): the panel under it is resumed
    function tapAt(x, y) {
        pointX = x;
        pointY = y;
        if (hits(videoPanel))
            resumeVideo();
        else if (hits(mangaPanel))
            resumeManga();
    }

    readonly property int pad: 24
    readonly property bool both: video !== null && manga !== null
    // the seam between the two panels closes up when one of them is gone
    property real seam: both ? 2 : 0
    Behavior on seam { Spring { speed: "fast" } }
    readonly property real avail: width - 2 * pad - seam

    component Panel: Rectangle {
        id: panel

        property bool present: false
        property string title
        property string detail
        property string cover
        property string glyph: "movie"
        // one shape for both panels: siblings share it (docs/m3e.md)
        property var shape: "cookie9"
        // 0..1, or negative when the progress is not known
        property real fraction: -1
        property color container: Colors.primary_container
        property color accent: Colors.primary
        property color content: Colors.on_primary_container
        // joined to a panel on that side: the corners there are the small ones
        property bool joinLeft: false
        property bool joinRight: false
        // the width the content lays out in; it stays put while the panel itself narrows or widens
        property real faceWidth: 0
        // the pointer is down on this panel
        property bool pressed: false

        height: parent ? parent.height : 0
        visible: width > 1
        opacity: present ? 1 : 0
        Behavior on opacity { Fade {} }
        Behavior on width { Spring { speed: "default" } }
        color: container
        Behavior on color { ColorFade {} }
        topLeftRadius: joinLeft ? Motion.shapeSmall : Motion.shapeLarge
        bottomLeftRadius: joinLeft ? Motion.shapeSmall : Motion.shapeLarge
        topRightRadius: joinRight ? Motion.shapeSmall : Motion.shapeLarge
        bottomRightRadius: joinRight ? Motion.shapeSmall : Motion.shapeLarge
        Behavior on topLeftRadius { Spring { speed: "default" } }
        Behavior on bottomLeftRadius { Spring { speed: "default" } }
        Behavior on topRightRadius { Spring { speed: "default" } }
        Behavior on bottomRightRadius { Spring { speed: "default" } }
        clip: true

        // the face keeps its own width while the panel narrows, so nothing squeezes mid-close
        Item {
            id: face
            anchors { top: parent.top; horizontalCenter: parent.horizontalCenter }
            width: Math.max(1, panel.faceWidth)
            height: parent.height
            scale: panel.pressed ? 0.97 : 1
            Behavior on scale { Spring { speed: "fast" } }

            WavyRing {
                id: ring
                anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 12 }
                width: 104
                height: 104
                thickness: 6
                amplitude: 2
                value: Math.max(0, panel.fraction)
                idleDrift: root.seen ? 0.8 : 0
                opacity: panel.fraction >= 0 ? 1 : 0
                Behavior on opacity { Fade {} }
                activeColor: panel.accent
                trackColor: Qt.tint(panel.container, Qt.alpha(panel.content, 0.14))
            }
            ShapeMask {
                id: coverMask
                anchors.centerIn: ring
                width: 76
                height: 76
                shape: panel.shape
                source: panel.cover ? "file://" + panel.cover : ""
                sourceWidth: 240
                placeholder: Qt.tint(panel.container, Qt.alpha(panel.content, 0.1))
            }
            Icon {
                anchors.centerIn: ring
                size: 28
                name: panel.glyph
                color: Qt.alpha(panel.content, 0.55)
                // also when the cover file is gone: the mask draws nothing for a picture that failed
                opacity: coverMask.loaded ? 0 : 1
                Behavior on opacity { Fade {} }
            }

            Column {
                anchors { left: parent.left; right: parent.right; top: ring.bottom; topMargin: 8; leftMargin: 12; rightMargin: 12 }
                spacing: 0

                SwapText {
                    width: parent.width
                    role: "labelLarge"
                    emphasized: true
                    jp: true
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    color: panel.content
                    value: panel.title
                }
                SwapText {
                    width: parent.width
                    role: "labelMedium"
                    horizontalAlignment: Text.AlignHCenter
                    elide: Text.ElideRight
                    color: Qt.alpha(panel.content, 0.7)
                    value: panel.detail
                }
            }
        }

        StateLayer {
            tint: panel.content
            hovered: hover.hovered
            pressed: panel.pressed
        }
        // hover only: the card's own MouseArea owns press, drag and click (see `tapAt`)
        HoverHandler { id: hover }
    }

    Item {
        anchors { fill: parent; margins: root.pad }

        Panel {
            id: videoPanel
            x: 0
            width: root.video ? (root.manga ? root.avail / 2 : root.avail) : 0
            present: root.video !== null
            faceWidth: root.avail / (root.both ? 2 : 1)
            joinRight: root.both
            title: root.video ? (root.video.title || root.video.name) : ""
            detail: root.videoDetail
            cover: root.video ? root.video.cover || "" : ""
            glyph: "movie"
            fraction: root.videoFrac
            pressed: root.cardPressed && root.hits(videoPanel)
        }
        Panel {
            id: mangaPanel
            x: videoPanel.width + root.seam
            width: root.manga ? (root.video ? root.avail / 2 : root.avail) : 0
            present: root.manga !== null
            faceWidth: root.avail / (root.both ? 2 : 1)
            joinLeft: root.both
            title: root.manga ? root.manga.name : ""
            detail: root.mangaDetail
            cover: root.manga ? root.manga.cover || "" : ""
            glyph: "auto_stories"
            fraction: root.mangaFrac
            container: Colors.secondary_container
            accent: Colors.secondary
            content: Colors.on_secondary_container
            pressed: root.cardPressed && root.hits(mangaPanel)
        }
    }
}
