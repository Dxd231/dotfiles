import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs
import qs.Services

// One clipboard history card: M3E segmented surface card per day section (outer shapeLargeIncreased,
// inner shapeExtraSmall, morphing to shapeLargeIncreased in secondary_container on focus). Media rows
// break out at 96 px with wide 104x76 full-bleed thumbnails; colour rows at 78 px with inline HEX swatches.
Item {
    id: row

    property var entry: null
    property bool current: false
    property bool working: false
    property bool removing: false
    property string header: ""
    property string segPos: "only"
    property bool shownNow: true

    signal activated()
    signal pointerMoved(point scene)

    readonly property string kind: entry ? entry.kind : "text"
    readonly property var facts: entry && (kind === "video" || kind === "file") ? Clipboard.factsFor(entry) : null
    readonly property bool isMediaCard: row.kind === "image" || row.kind === "video" || (row.kind === "file" && !!row.entry && !!row.entry.picture)
    readonly property bool isColorCard: row.kind === "color"
    readonly property real rowH: row.isMediaCard ? 96 : row.isColorCard ? 78 : 64
    readonly property real selY: head.height
    readonly property real selH: main.height
    readonly property bool isPinned: !!row.entry && (!!row.entry.pinned || Clipboard.isPinned(row.entry))
    readonly property var colorInfo: row.isColorCard && row.entry ? Clipboard.colorFormats(row.entry.preview) : null

    readonly property string title: Clipboard.titleOf(entry, facts)
    readonly property string meta: Clipboard.metaOf(entry, facts)

    readonly property color tileBg: row.isColorCard ? Clipboard.colorOf(row.entry.preview)
        : row.kind === "link" ? (row.current ? Colors.tertiary : Colors.tertiary_container)
        : row.kind === "video" ? (row.current ? Colors.tertiary : Colors.tertiary_container)
        : (row.kind === "file" || row.kind === "binary") ? (row.current ? Colors.primary : Colors.primary_container)
        : row.kind === "image" ? (row.current ? Colors.secondary : Colors.secondary_container)
        : (row.current ? Colors.primary : Colors.surface_container_highest)
    readonly property color tileFg: (row.kind === "link" || row.kind === "video")
        ? (row.current ? Colors.on_tertiary : Colors.on_tertiary_container)
        : (row.kind === "file" || row.kind === "binary")
        ? (row.current ? Colors.on_primary : Colors.on_primary_container)
        : row.kind === "image"
        ? (row.current ? Colors.on_secondary : Colors.on_secondary_container)
        : (row.current ? Colors.on_primary : Colors.on_surface_variant)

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
    SpringValue {
        id: topRadS
        target: main.pressed ? Motion.shapeMedium
            : (row.current || main.hovered) ? Motion.shapeLargeIncreased
            : (row.segPos === "only" || row.segPos === "first") ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall
        stiffness: 700
        ratio: 0.85
        epsilon: 0.5
    }
    SpringValue {
        id: botRadS
        target: main.pressed ? Motion.shapeMedium
            : (row.current || main.hovered) ? Motion.shapeLargeIncreased
            : (row.segPos === "only" || row.segPos === "last") ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall
        stiffness: 700
        ratio: 0.85
        epsilon: 0.5
    }
    SpringValue {
        id: tileScaleS
        target: row.working ? 1.12 : row.current ? 1.04 : 1.0
        stiffness: 700
        ratio: 0.82
        epsilon: 0.002
    }
    SpringValue {
        id: picZoomS
        target: row.working ? 1.12 : row.current ? 1.06 : 1.0
        stiffness: 700
        ratio: 0.82
        epsilon: 0.002
    }
    SpringValue {
        id: tileRadS
        target: row.current ? Motion.shapeLarge : Motion.shapeMedium
        stiffness: 700
        ratio: 0.85
        epsilon: 0.5
    }
    opacity: Math.max(0, Math.min(1, rise.value * 1.6)) * fold.value
    scale: 0.94 + 0.06 * rise.value
    transform: Translate { y: (1 - rise.value) * 18 }

    implicitHeight: (head.height + main.height) * fold.value
    height: implicitHeight
    clip: fold.value < 1

    ListView.onReused: {
        rise.snap();
        fold.snap();
        topRadS.snap();
        botRadS.snap();
        tileScaleS.snap();
        picZoomS.snap();
        tileRadS.snap();
    }

    // section eyebrow pill (Pinned, Today, Yesterday, This week, Earlier)
    Collapse {
        id: head
        width: parent.width
        open: row.header !== ""
        animate: false
        Item {
            implicitHeight: 34
            Rectangle {
                id: headPill
                readonly property bool isPin: row.header === "Pinned"
                readonly property bool isToday: row.header === "Today"
                anchors.left: parent.left
                anchors.leftMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                height: 24
                width: headRow.implicitWidth + 20
                radius: height / 2
                color: isPin ? Colors.tertiary_container
                    : isToday ? Colors.primary_container
                    : Colors.surface_container_highest
                Behavior on color { ColorFade {} }
                Row {
                    id: headRow
                    anchors.centerIn: parent
                    spacing: 5
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: headPill.isPin
                        size: 14
                        name: "keep"
                        color: Colors.on_tertiary_container
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelMedium"
                        preset: "eyebrow"
                        color: headPill.isPin ? Colors.on_tertiary_container
                            : headPill.isToday ? Colors.on_primary_container
                            : Colors.on_surface_variant
                        text: row.header
                    }
                }
            }
        }
    }

    Clickable {
        id: main
        y: head.height
        width: parent.width
        height: row.rowH
        animate: false
        topLeftRadius: topRadS.value
        topRightRadius: topRadS.value
        bottomLeftRadius: botRadS.value
        bottomRightRadius: botRadS.value
        color: row.current ? Colors.secondary_container : Colors.surface
        contentColor: row.current ? Colors.on_secondary_container : Colors.on_surface
        Behavior on color { ColorFade {} }
        Behavior on contentColor { ColorFade {} }
        onClicked: row.activated()
        Connections {
            target: main.mouseArea
            function onPositionChanged(mouse) { row.pointerMoved(main.mapToItem(null, mouse.x, mouse.y)); }
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 12
            spacing: 12

            // visual stage: 104x76 full-bleed media thumb, 78x56 inline HEX swatch, or 44x44 kind tile
            ClippingRectangle {
                Layout.preferredWidth: row.isMediaCard ? 104 : row.isColorCard ? 78 : 44
                Layout.preferredHeight: row.isMediaCard ? 76 : row.isColorCard ? 56 : 44
                radius: tileRadS.value
                color: row.tileBg
                Behavior on color { ColorFade {} }
                scale: row.isMediaCard ? 1.0 : tileScaleS.value

                Image {
                    id: pic
                    anchors.fill: parent
                    visible: status === Image.Ready
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: row.isMediaCard ? 208 : 88
                    sourceSize.height: row.isMediaCard ? 152 : 88
                    source: row.kind === "image" ? Clipboard.imageFor(row.entry)
                        : row.kind === "video" && row.facts && row.facts.thumb ? "file://" + row.facts.thumb
                        : Clipboard.pictureOf(row.entry, row.facts)
                    scale: picZoomS.value
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { Fade {} }
                }
                Icon {
                    anchors.centerIn: parent
                    visible: !pic.visible && !row.isColorCard
                    size: row.isMediaCard ? 28 : 20
                    name: ({ link: "link", image: "image", video: "movie", file: "description", binary: "description" })[row.kind] ?? "notes"
                    color: row.tileFg
                }
                // inline contrast-aware HEX pill right on the colour swatch card
                StyledText {
                    anchors.centerIn: parent
                    visible: row.isColorCard && !!row.colorInfo
                    role: "labelSmall"
                    preset: "badge"
                    color: row.colorInfo && row.colorInfo.light ? "#141414" : "#F6F6F6"
                    text: row.colorInfo ? row.colorInfo.hex : ""
                }
                // vivid tertiary play + duration pill on video frames
                Rectangle {
                    visible: row.kind === "video"
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 5
                    height: 20
                    width: vidPillRow.implicitWidth + 10
                    radius: height / 2
                    color: Colors.tertiary
                    Row {
                        id: vidPillRow
                        anchors.centerIn: parent
                        spacing: 3
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 13
                            name: "play_arrow"
                            color: Colors.on_tertiary
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: text.length > 0
                            role: "labelSmall"
                            preset: "badge"
                            color: Colors.on_tertiary
                            text: row.facts && row.facts.dur ? Clipboard.duration(row.facts.dur) : ""
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                StyledText {
                    Layout.fillWidth: true
                    role: row.isMediaCard ? "titleSmall" : "bodyLarge"
                    emphasized: row.current || row.isMediaCard
                    active: row.current
                    color: main.contentColor
                    elide: Text.ElideRight
                    maximumLineCount: row.isMediaCard ? 2 : 1
                    wrapMode: row.isMediaCard ? Text.Wrap : Text.NoWrap
                    text: row.title
                }
                StyledText {
                    Layout.fillWidth: true
                    role: "bodySmall"
                    color: row.current ? Colors.on_secondary_container : Colors.on_surface_variant
                    opacity: row.current ? 0.85 : 0.8
                    elide: Text.ElideRight
                    text: row.meta
                }
            }

            // vivid pin badge pill
            Rectangle {
                visible: row.isPinned
                Layout.preferredWidth: 26
                Layout.preferredHeight: 26
                radius: Motion.shapeFull
                color: row.current ? Colors.tertiary : Colors.tertiary_container
                Behavior on color { ColorFade {} }
                Icon {
                    anchors.centerIn: parent
                    size: 15
                    name: "keep"
                    color: row.current ? Colors.on_tertiary : Colors.on_tertiary_container
                }
            }

            KeyCap {
                visible: row.current
                text: "↵"
                tint: Colors.on_secondary_container
            }
        }
    }
}
