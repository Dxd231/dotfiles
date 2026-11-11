import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs
import qs.Services

// One clipboard history row: a small picture of the clip (the image itself, a video's frame, a colour swatch
// or a kind glyph), the clip's text, and kind · size · time under it. `header` puts a section label (Pinned,
// Today, ...) above the row. The view draws the selection and reads `selY` / `selH`. A removed row folds shut.
Item {
    id: row

    property var entry: null
    property bool current: false
    property bool working: false
    property bool removing: false
    property string header: ""
    property bool shownNow: true
    readonly property real rowH: 60

    signal activated()
    signal pointerMoved(point scene)

    readonly property string kind: entry ? entry.kind : "text"
    readonly property var facts: entry && (kind === "video" || kind === "file") ? Clipboard.factsFor(entry) : null
    readonly property real selY: head.height
    readonly property real selH: main.height

    readonly property string title: Clipboard.titleOf(entry, facts)
    readonly property string meta: Clipboard.metaOf(entry, facts)

    // rises in when its turn in the opening wave comes; folds shut when removed
    SpringValue {
        id: rise
        target: row.shownNow ? 1 : 0
        stiffness: 380
        ratio: 0.8
        epsilon: 0.002
    }
    SpringValue {
        id: fold
        target: row.removing ? 0 : 1
        stiffness: 700
        ratio: 1
        epsilon: 0.002
    }
    opacity: Math.max(0, Math.min(1, rise.value * 1.6)) * fold.value
    scale: 0.94 + 0.06 * rise.value
    transform: Translate { y: (1 - rise.value) * 18 }

    implicitHeight: (head.height + main.height) * fold.value
    height: implicitHeight
    clip: fold.value < 1

    Collapse {
        id: head
        width: parent.width
        open: row.header !== ""
        frameSpring: true
        Item {
            implicitHeight: 32
            SwapText {
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                emphasized: true
                color: Colors.on_surface_variant
                value: row.header
            }
        }
    }

    Clickable {
        id: main
        y: head.height
        width: parent.width
        height: row.rowH
        restRadius: hovered ? Motion.shapeMedium : Motion.shapeExtraSmall
        pressedRadius: Motion.shapeLarge
        contentColor: row.current ? Colors.on_secondary_container : Colors.on_surface
        onClicked: row.activated()
        Connections {
            target: main.mouseArea
            function onPositionChanged(mouse) { row.pointerMoved(main.mapToItem(null, mouse.x, mouse.y)); }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 8
            anchors.rightMargin: 12
            spacing: 12

            // the clip's own picture where it has one, else its kind on a tonal tile
            ClippingRectangle {
                Layout.preferredWidth: 44
                Layout.preferredHeight: 44
                radius: Motion.shapeMedium
                color: row.kind === "color" ? Clipboard.colorOf(row.entry.preview) : row.current ? Colors.primary_container : Colors.surface_container_highest
                Behavior on color { ColorFade {} }
                scale: row.working ? 1.15 : 1
                Behavior on scale { Spring { speed: "fast" } }

                Image {
                    id: pic
                    anchors.fill: parent
                    visible: status === Image.Ready
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: 88
                    sourceSize.height: 88
                    source: row.kind === "image" ? Clipboard.imageFor(row.entry)
                        : row.kind === "video" && row.facts && row.facts.thumb ? "file://" + row.facts.thumb
                        : Clipboard.pictureOf(row.entry, row.facts)
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { Fade {} }
                }
                Icon {
                    anchors.centerIn: parent
                    // over a video's frame: a play mark; without a picture: the kind
                    readonly property bool overFrame: row.kind === "video" && pic.visible
                    visible: overFrame || (!pic.visible && row.kind !== "color")
                    size: 20
                    name: overFrame ? "play_arrow" : ({ link: "link", image: "image", video: "movie", file: "description", binary: "description" })[row.kind] ?? "notes"
                    color: overFrame ? "white" : row.current ? Colors.on_primary_container : Colors.on_surface_variant
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                StyledText {
                    Layout.fillWidth: true
                    role: "bodyLarge"
                    color: main.contentColor
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    text: row.title
                }
                StyledText {
                    Layout.fillWidth: true
                    role: "bodySmall"
                    color: row.current ? Colors.on_secondary_container : Colors.on_surface_variant
                    elide: Text.ElideRight
                    text: row.meta
                }
            }

            Icon {
                visible: !!row.entry && Clipboard.isPinned(row.entry)
                size: 18
                name: "keep"
                color: row.current ? Colors.on_secondary_container : Colors.primary
            }
        }
    }
}
