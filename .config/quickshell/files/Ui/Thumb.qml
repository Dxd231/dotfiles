import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import qs
import qs.Components
import qs.Services
import "Format.js" as Format

// A file's preview: its thumbnail (from the shared freedesktop cache, made by the helper on demand)
// cropped to this item's rounded corners, or a kind-coloured well with the kind's glyph. Every sibling
// uses the same shape; the picture fades in over the well when it arrives. A folder at preview size has no
// well: it is drawn as a tonal folder (the app icon's), whose front panel tips open under the pointer and
// further when a drag hovers it.
Item {
    id: thumb

    required property var entry
    property real radius: Motion.shapeLarge
    property real glyphSize: 48
    // the pointer is over the item / a drag would drop into it: the drawn folder opens a little / more
    property bool hovered: false
    property bool dropping: false
    // a folder's or comic archive's cover picture (media layouts), and the bigger cache size for large tiles
    property bool cover: false
    property bool big: false

    // kinds a thumbnailer can draw (the helper remembers files it couldn't, so asking again is cheap)
    // a function, not a binding: onEntryChanged runs before a binding on `entry` has re-evaluated
    function _wants() {
        return (cover && entry.kind === "folder") || ["image", "video", "pdf", "document", "audio", "archive", "font"].indexOf(entry.kind) >= 0
            || (entry.kind === "program" && /\.exe$/i.test(entry.path));
    }
    property string _src: ""
    // text and code at tile size: a small page with the file's first lines (Finder-like), not the glyph
    readonly property bool _textKind: entry && (entry.kind === "text" || entry.kind === "code")
    readonly property string _head: _textKind && width >= 64 && Media.rev >= 0 ? Media.head(entry) : ""
    readonly property bool _paged: _head.trim() !== ""
    readonly property var _tone: Format.tone(entry.kind)
    readonly property bool _shown: pic.status === Image.Ready && _src !== ""
    // a program's thumbnail is its icon: drawn whole in the kind's well at its own size (a 32 px icon doubles,
    // pixel-sharp; a big one shrinks to fit), never cropped to fill the tile
    readonly property bool _icon: entry && entry.kind === "program"
    readonly property real _native: Math.max(pic.implicitWidth, pic.implicitHeight)
    readonly property real _side: {
        // list rows are small: the icon takes more of them
        const side = Math.min(width, height), box = side * (side < 48 ? 0.82 : 0.62);
        if (_native <= 0 || _native >= box)
            return box;
        return _native * Math.max(1, Math.min(2, Math.floor(box / _native)));
    }
    // a folder big enough to draw (small ones, list rows, keep the glyph in its well)
    readonly property bool _drawn: entry && entry.kind === "folder" && width >= 64 && !_shown

    // what the picture on show was asked for: the same file, size and kind of picture isn't asked again (a
    // listing refresh swaps the entry objects but keeps the picture)
    property string _key: ""
    function _ask() {
        // handlers can fire while the delegate is still being filled in
        if (!entry) {
            _key = "";
            _src = "";
            return;
        }
        const key = entry.path + "|" + entry.mtime + "|" + big + "|" + cover;
        if (key === _key)
            return;
        _key = key;
        _src = "";
        if (!_wants())
            return;
        const p = entry.path, m = entry.mtime;
        Fs.thumb(p, (t, cancelled) => {
            // the delegate may have been reused for another file, or dropped with a tab's listing, meanwhile
            if (!thumb || thumb._key !== key)
                return;
            if (t) {
                thumb._src = "file://" + t + "?m=" + m;
            } else if (cancelled && thumb.visible) {
                // still on show: the folder that cancelled it was another window's
                thumb._key = "";
                retry.restart();
            }
        }, big ? "x-large" : "large", cover);
    }
    Timer {
        id: retry
        interval: 200
        onTriggered: thumb._ask()
    }
    // a delegate reused for another file (a new folder) takes its new look at once: the view's own slide and
    // fade carry the change, and fading every tile's parts again only costs frames; a picture that arrives
    // later still fades in
    property bool _snap: false
    property string _was: ""
    onEntryChanged: {
        const p = entry ? entry.path : "";
        if (p !== _was && _was !== "") {
            _snap = true;
            Qt.callLater(() => {
                if (thumb)
                    thumb._snap = false;
            });
        }
        _was = p;
        _ask();
    }
    onCoverChanged: _ask()
    onBigChanged: _ask()
    Component.onCompleted: _ask()

    Rectangle {
        id: well
        anchors.fill: parent
        radius: thumb.radius
        // stays under a picture (transparent PNGs need a backing) and turns neutral once it has one; a text
        // page keeps its kind's tint around it; a drawn folder has none
        color: thumb._drawn ? Qt.alpha(Colors[thumb._tone[0]], 0) : thumb._shown && !thumb._icon ? Colors.surface_container_high : Colors[thumb._tone[0]]
        Behavior on color { enabled: !thumb._snap; ColorFade { speed: "default" } }
        // the page: a light (inverse) portrait sheet inset in the well, its lines in small type, cut off at
        // the bottom
        Rectangle {
            id: page
            anchors.centerIn: parent
            width: parent.width * 0.62
            height: parent.height * 0.8
            radius: Math.max(Motion.shapeExtraSmall, Math.min(Motion.shapeSmall, thumb.radius / 2))
            color: Colors.inverse_surface
            clip: true
            opacity: thumb._paged ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { enabled: !thumb._snap; Fade { speed: "default" } }
            SpringValue {
                id: pageScale
                target: thumb._paged ? 1 : 0.94
                stiffness: 800
                ratio: 0.6
                epsilon: 0.002
                instant: thumb._snap
            }
            scale: pageScale.value
            Text {
                x: page.width * 0.1
                y: page.width * 0.1
                width: page.width * 0.8
                height: page.height - y
                text: thumb._head
                textFormat: Text.PlainText
                wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                maximumLineCount: Math.max(1, Math.floor(height / (font.pixelSize * 1.3)))
                elide: Text.ElideNone
                lineHeight: 1.3
                font.family: thumb.entry.kind === "code" ? Typography.familyMono : Typography.family
                font.pixelSize: Math.max(4, Math.min(10, Math.round(page.width / 16)))
                color: Colors.inverse_on_surface
            }
        }
        Icon {
            anchors.centerIn: parent
            opacity: thumb._shown || thumb._paged || thumb._drawn ? 0 : 1
            Behavior on opacity { enabled: !thumb._snap; Fade { speed: "default" } }
            kick: !thumb._snap
            fadeColor: !thumb._snap
            name: Format.glyph(thumb.entry.kind)
            size: thumb.glyphSize
            color: Colors[thumb._tone[1]]
        }
    }

    // the drawn folder: the back with its tab (primary_container), a crisp paper sheet that peeks out on
    // hover/drop, and the front panel (primary), which tips forward on its bottom edge to open
    Item {
        id: folder
        anchors.centerIn: parent
        width: Math.min(parent.width, parent.height / 0.74) * 0.86
        height: width * 0.74
        readonly property real r: width * 0.09
        opacity: thumb._drawn ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { enabled: !thumb._snap; Fade { speed: "default" } }
        SpringValue {
            id: tip
            target: thumb.dropping ? 1 : thumb.hovered ? 0.55 : 0
            stiffness: 650
            ratio: 0.52
            epsilon: 0.002
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeWidth: -1
                strokeColor: "transparent"
                fillColor: thumb.dropping ? Colors.secondary_container : Colors.primary_container
                startX: 0
                startY: folder.r
                PathQuad { x: folder.r; y: 0; controlX: 0; controlY: 0 }
                PathLine { x: folder.width * 0.30; y: 0 }
                PathCubic {
                    x: folder.width * 0.46
                    y: folder.height * 0.11
                    control1X: folder.width * 0.40
                    control1Y: 0
                    control2X: folder.width * 0.40
                    control2Y: folder.height * 0.11
                }
                PathLine { x: folder.width - folder.r; y: folder.height * 0.11 }
                PathQuad { x: folder.width; y: folder.height * 0.11 + folder.r; controlX: folder.width; controlY: folder.height * 0.11 }
                PathLine { x: folder.width; y: folder.height - folder.r }
                PathQuad { x: folder.width - folder.r; y: folder.height; controlX: folder.width; controlY: folder.height }
                PathLine { x: folder.r; y: folder.height }
                PathQuad { x: 0; y: folder.height - folder.r; controlX: 0; controlY: folder.height }
                PathLine { x: 0; y: folder.r }
            }
        }
        // paper peek sheet tucked behind the front flap: lifts and tilts gently as the folder opens
        Rectangle {
            x: folder.width * 0.12
            y: folder.height * (0.28 - 0.16 * tip.value)
            width: folder.width * 0.76
            height: folder.height * 0.56
            radius: Math.max(4, folder.r * 0.7)
            color: Colors.inverse_surface
            rotation: -3 * tip.value
            opacity: Math.min(1, tip.value * 2.2)
            visible: tip.value > 0.02
        }
        Rectangle {
            y: parent.height * 0.26
            width: parent.width
            height: parent.height * 0.74
            radius: folder.r
            color: Colors.primary
            // tipping forward: shorter from the top, a touch wider, pivoting on the bottom edge
            transform: Scale {
                origin.x: folder.width / 2
                origin.y: folder.height * 0.74
                yScale: 1 - 0.24 * tip.value
                xScale: 1 + 0.06 * tip.value
            }
        }
    }

    // inner artwork zoom on hover/drop: clips inside the rounded mask so the tile silhouette stays crisp
    SpringValue {
        id: picZoom
        target: thumb._shown && (thumb.hovered || thumb.dropping) ? 1.08 : 1
        stiffness: 520
        ratio: 0.72
        epsilon: 0.001
    }
    Item {
        id: picFrame
        anchors.fill: parent
        clip: true
        visible: false
        layer.enabled: true
        Image {
            id: pic
            anchors.centerIn: parent
            width: thumb._icon ? thumb._side : parent.width
            height: thumb._icon ? thumb._side : parent.height
            source: thumb._src
            sourceSize.width: thumb.big ? 512 : 256
            sourceSize.height: thumb.big ? 512 : 256
            // Stretch for icons (square): its implicit size stays the icon's own, which _side reads
            fillMode: thumb._icon ? Image.Stretch : Image.PreserveAspectCrop
            smooth: !thumb._icon || thumb._side <= thumb._native
            mipmap: thumb._icon && thumb._side < thumb._native
            asynchronous: true
            scale: picZoom.value
            transformOrigin: Item.Center
        }
    }
    Rectangle {
        id: mask
        anchors.fill: parent
        radius: thumb.radius
        visible: false
        layer.enabled: true
        layer.smooth: true
    }
    MultiEffect {
        anchors.fill: parent
        source: picFrame
        maskEnabled: true
        maskSource: mask
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1
        visible: thumb._shown
        opacity: visible ? 1 : 0
        Behavior on opacity { Fade { speed: "default" } }
    }
}
