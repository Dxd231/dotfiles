pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Widgets
import qs
import "FileKind.js" as FileKind

// One file shown without opening it: pictures show themselves (gifs play), videos a frame, PDFs their first
// page, audio its cover, text and code their first 4 KB, folders their first entries (or the host's
// `dirView`), anything else a big
// glyph on a decorative shape. Services-free: the host reads the facts (the shell's Quick Look through
// scripts/quicklook.sh, Files through its helper's `peek`) and fills them in; `ready` says they are for
// `path`. A new file (or a new view of it) lifts in; `swap` is that motion, for the host's header.
// Used by Modules/QuickLook (launcher, dock) and Files' preview pane and Quick Look sheet.
Item {
    id: fp

    property string path: ""
    // FileKind.of() for the shell, the helper's kind for Files; "folder" for folders
    property string kind: "text"
    property bool ready: false
    property bool missing: false
    // a picture of a non-picture: video frame, PDF page, audio cover ("" none)
    property string thumb: ""
    // a text file's head (null when it isn't text); `more` adds an ellipsis line
    property var text: null
    property bool more: false
    // a folder's first entries (folders end in /) and its item count
    property var entries: []
    property int count: 0
    // a host's own folder look (Files: a grid of thumbnails) in place of the name list; it binds to the
    // host's data itself. The list stays for empty folders.
    property Component dirView: null
    readonly property bool _dirGrid: dirView !== null && view === "dir" && count > 0
    // gifs play and the loading indicator runs only while this is true (the host is up)
    property bool active: true
    property real picRadius: Motion.shapeLarge
    // the badge glyph's size; the shape around it is 120/52 of it
    property real glyphSize: 52
    // a picture's width / height before it has loaded (Files knows it from its helper; 0 = unknown)
    property real aspectHint: 0

    readonly property string name: path.slice(path.lastIndexOf("/") + 1)
    readonly property string ext: kind === "folder" ? "" : (name.match(/\.([^.]+)$/) || [, ""])[1].toLowerCase()
    readonly property string view: {
        if (path === "")
            return "";
        if (kind === "image" && !(ready && missing))
            return "image";
        if (!ready)
            return "wait";
        if (missing)
            return "missing";
        // a program's thumbnail is its icon: shown on the glyph's shape, not as a picture
        if (thumb !== "")
            return kind === "program" ? "icon" : "thumb";
        if (kind === "folder")
            return "dir";
        // an empty file has nothing to read: its glyph instead
        return typeof text === "string" && text !== "" ? "text" : "glyph";
    }
    readonly property bool mono: kind === "code" || (view === "text" && /\n[ \t]{2,}\S|[{};]\s*\n|^\s*(import|def|function|const|let|class|#include|fn|pub|use)\b/m.test(text))
    readonly property real swap: swapS.value

    // what the content wants, so a host can hug it (Files' Quick Look dialog): a picture's aspect and the widest
    // it shows (0 when this isn't a picture), else the height its text, list or glyph needs
    readonly property real naturalAspect: picBox.on ? picBox.ar : 0
    readonly property real naturalWidth: !picBox.on ? 0 : picBox.loaded.width > 0 ? Math.max(96, picBox.loaded.width * 2) : 1e6
    readonly property real naturalHeight: view === "text" ? (textLoader.item ? textLoader.item.contentHeight : 0)
        : view === "dir" ? (count === 0 ? 96 : _dirGrid ? (dirLoader.item ? dirLoader.item.implicitHeight : 96) : dirCol.implicitHeight)
        : view === "glyph" || view === "missing" || view === "icon" ? glyphSize * 120 / 52
        : view === "wait" ? 96 : 0

    // a new file's preview lifts in
    SpringValue {
        id: swapS
        stiffness: 700
        ratio: 0.85
        epsilon: 0.002
    }
    readonly property string showKey: path + "|" + view
    onShowKeyChanged: {
        swapS.jump(0);
        swapS.target = 1;
    }

    clip: true

    Item {
        id: stage
        anchors.fill: parent
        opacity: swapS.value
        transform: Translate { y: (1 - swapS.value) * 10 }

        // pictures, video frames, PDF pages and covers: fitted on the large corner
        ClippingRectangle {
            id: picBox
            readonly property bool on: fp.view === "image" || fp.view === "thumb"
            readonly property bool gif: fp.view === "image" && fp.ext === "gif"
            readonly property Item pic: gif ? gifPic : stillPic
            // the loaded picture's size, read once it is ready: Image's implicit size follows its own width under
            // PreserveAspectFit, so binding to it loops once a host sizes itself from it
            property size loaded: Qt.size(0, 0)
            readonly property real ar: loaded.height > 0 ? loaded.width / loaded.height
                : fp.aspectHint > 0 ? fp.aspectHint : 16 / 9
            function measure() {
                loaded = pic.status === Image.Ready ? Qt.size(pic.implicitWidth, pic.implicitHeight) : Qt.size(0, 0);
            }
            onPicChanged: measure()
            anchors.centerIn: parent
            visible: on
            width: Math.min(parent.width, parent.height * ar, loaded.width > 0 ? Math.max(96, loaded.width * 2) : 1e6)
            height: width / ar
            radius: fp.picRadius
            color: "transparent"
            Image {
                id: stillPic
                anchors.fill: parent
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                sourceSize: Qt.size(1024, 1024)
                onStatusChanged: picBox.measure()
                source: !picBox.on || picBox.gif ? "" : fp.view === "image" ? "file://" + fp.path : "file://" + fp.thumb
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { Fade {} }
            }
            AnimatedImage {
                id: gifPic
                anchors.fill: parent
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                source: picBox.gif ? "file://" + fp.path : ""
                playing: fp.active && picBox.gif
                onStatusChanged: picBox.measure()
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { Fade {} }
            }
            // a video frame says it is a video
            Rectangle {
                visible: fp.kind === "video"
                anchors.centerIn: parent
                width: 56
                height: 56
                radius: width / 2
                color: Qt.alpha(Colors.surface_container_highest, 0.85)
                Icon {
                    anchors.centerIn: parent
                    size: 28
                    name: "play_arrow"
                    color: Colors.on_surface
                }
            }
        }

        // text and code: the first 4 KB, selectable. Built when the first text shows, then kept: built with
        // its window it cost ~400 ms per window (every text item's font was matched again)
        Loader {
            id: textLoader
            property bool used: false
            anchors.fill: parent
            active: used || fp.view === "text"
            visible: fp.view === "text"
            onLoaded: used = true
            sourceComponent: Component {
                Flickable {
                    id: textFlick
                    anchors.fill: parent
                    visible: fp.view === "text"
                    contentHeight: textBody.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    TextEdit {
                        id: textBody
                        width: textFlick.width
                        readOnly: true
                        selectByMouse: true
                        wrapMode: TextEdit.Wrap
                        textFormat: TextEdit.PlainText
                        color: Colors.on_surface
                        selectionColor: Colors.primary
                        selectedTextColor: Colors.on_primary
                        font.family: fp.mono ? Typography.familyMono : Typography.family
                        font.pixelSize: Typography.size(fp.mono ? "bodyMedium" : "bodyLarge")
                        font.weight: Typography.weight(fp.mono ? "bodyMedium" : "bodyLarge")
                        font.letterSpacing: Typography.tracking(fp.mono ? "bodyMedium" : "bodyLarge")
                        text: fp.view === "text" ? fp.text + (fp.more ? "\n…" : "") : ""
                    }
                    onVisibleChanged: contentY = 0
                }
            }
        }

        // folders: the first entries, folders first
        Flickable {
            id: dirFlick
            anchors.fill: parent
            visible: fp.view === "dir" && !fp._dirGrid
            contentHeight: dirCol.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Column {
                id: dirCol
                width: dirFlick.width
                spacing: 2
                Repeater {
                    model: fp.view === "dir" ? fp.entries : []
                    delegate: Row {
                        id: entry
                        required property string modelData
                        readonly property bool sub: modelData.endsWith("/")
                        readonly property string label: sub ? modelData.slice(0, -1) : modelData
                        height: 30
                        spacing: 10
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 20
                            name: entry.sub ? "folder" : FileKind.glyph(FileKind.of(entry.label))
                            color: entry.sub ? Colors.primary : Colors.on_surface_variant
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: dirCol.width - 30
                            role: "bodyLarge"
                            elide: Text.ElideMiddle
                            text: entry.label
                        }
                    }
                }
                StyledText {
                    visible: fp.view === "dir" && fp.count > fp.entries.length
                    height: 30
                    verticalAlignment: Text.AlignVCenter
                    leftPadding: 30
                    role: "bodyMedium"
                    color: Colors.on_surface_variant
                    text: fp.view === "dir" ? "and " + (fp.count - fp.entries.length) + " more" : ""
                }
                StyledText {
                    visible: fp.view === "dir" && fp.count === 0
                    width: dirCol.width
                    height: dirFlick.height
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    role: "bodyLarge"
                    color: Colors.on_surface_variant
                    text: "Empty folder"
                }
            }
            onVisibleChanged: contentY = 0
        }

        Loader {
            id: dirLoader
            anchors.fill: parent
            active: fp._dirGrid
            sourceComponent: fp.dirView
        }

        // anything else, or a file that has gone: a big glyph on a decorative shape; a program: its own icon there
        ShapeBadge {
            id: badge
            anchors.centerIn: parent
            width: fp.glyphSize * 120 / 52
            height: width
            visible: fp.view === "glyph" || fp.view === "missing" || fp.view === "icon"
            shapeRest: fp.view === "missing" ? "softBurst" : "cookie4"
            color: fp.view === "missing" ? Colors.error_container : Colors.secondary_container
            Icon {
                anchors.centerIn: parent
                visible: fp.view !== "icon"
                size: fp.glyphSize
                name: fp.view === "missing" ? "error" : FileKind.glyph(fp.kind)
                color: fp.view === "missing" ? Colors.on_error_container : Colors.on_secondary_container
            }
            // the icon at its own size (a 32 px one doubles, pixel-sharp; a big one shrinks to fit the shape)
            Image {
                id: appIcon
                readonly property real own: Math.max(implicitWidth, implicitHeight)
                readonly property real box: badge.width * 0.62
                readonly property real side: own <= 0 || own >= box ? box : own * Math.max(1, Math.min(2, Math.floor(box / own)))
                anchors.centerIn: parent
                width: side
                height: side
                // Stretch (icons are square): the implicit size stays the icon's own, which `side` reads
                fillMode: Image.Stretch
                asynchronous: true
                sourceSize: Qt.size(256, 256)
                smooth: side <= own
                mipmap: side < own
                source: fp.view === "icon" ? "file://" + fp.thumb : ""
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { Fade {} }
            }
        }

        // reading (video and PDF thumbnails take a moment the first time)
        LoadingIndicator {
            anchors.centerIn: parent
            visible: fp.view === "wait" && fp.active
            running: visible
        }
    }
}
