import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services
import "Format.js" as Format
import "../Components/FileKind.js" as FileKind

// Quick Look (Space) as an M3 basic dialog (docs/m3e/components.md "Dialogs"; M3 has no viewer, and full-screen dialogs
// are for compact windows only): a 32 % scrim, then a surface_container_high container, 28 corners, at most
// 560 wide, 24 padding; the name as the headline (headlineSmall), kind · size · date as supporting text, the
// item itself (Components/FilePreview, the same body as the shell's Quick Look) and the actions as text
// buttons on the trailing edge, Open (the confirming one) last. It hugs its content: a picture sets its
// shape. The window owns the keys: ←/→ (and ↑/↓) move the selection under it and the dialog follows, Space
// or Esc closes, Enter opens. A click on the scrim closes it; clicks on the dialog stay there.
Item {
    id: sheet

    required property var peek
    property bool shown: false
    signal closeRequested()
    signal openRequested()

    readonly property var f: peek.ready ? peek.facts : null
    readonly property bool gone: !!f && !f.exists
    readonly property string name: peek.path.slice(peek.path.lastIndexOf("/") + 1)
    readonly property string kind: f ? f.kind : peek.kind
    readonly property color kindBg: gone ? Colors.error_container
        : (kind === "image" || kind === "video" || kind === "audio") ? Colors.tertiary_container
        : (kind === "folder" || kind === "archive") ? Colors.primary_container
        : Colors.secondary_container
    readonly property color kindFg: gone ? Colors.on_error_container
        : (kind === "image" || kind === "video" || kind === "audio") ? Colors.on_tertiary_container
        : (kind === "folder" || kind === "archive") ? Colors.on_primary_container
        : Colors.on_secondary_container
    readonly property string sizeChip: !f || gone ? "" : f.dir ? (f.count === 1 ? "1 item" : f.count + " items") : Format.size(f.size)
    readonly property string dimsChip: !f || gone || !f.width ? "" : f.width + " × " + f.height
    readonly property string dateChip: !f || gone ? "" : Format.date(f.mtime)

    // open springs out (expressive default), close folds back quicker without overshoot
    SpringValue {
        id: openS
        target: sheet.shown ? 1 : 0
        stiffness: sheet.shown ? 380 : 700
        ratio: sheet.shown ? 0.8 : 1
        epsilon: 0.002
    }
    visible: openS.value > 0.01

    // the scrim blocks the window under it; a click on it closes
    Rectangle {
        anchors.fill: parent
        color: Colors.scrim
        opacity: 0.32 * Math.min(1, openS.value)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onClicked: sheet.closeRequested()
            onWheel: w => w.accepted = true
        }
    }

    // M3 dialogs hug their content between 280 and 560 wide and grow in height with it, scrolling only once the
    // window runs out (48 clear of its edges). The body here is the preview: a picture sets the well to its own
    // aspect (no mat around it), text, folders and glyphs take the full width and the height they need.
    readonly property real maxW: Math.max(280, Math.min(560, width - 96))
    readonly property real maxH: Math.max(240, height - 96)
    readonly property real chrome: 48 + head.implicitHeight + 16 + 24 + actions.implicitHeight
    readonly property bool pic: preview.naturalAspect > 0
    readonly property real wellW: !pic ? maxW - 48
        : Math.min(maxW - 48, Math.max(1, maxH - chrome) * preview.naturalAspect, preview.naturalWidth)
    readonly property real wellH: pic ? wellW / preview.naturalAspect
        : Math.min(maxH - chrome, preview.naturalHeight + 24)

    // the dialog's size springs to the new item's (spatial: no overshoot); while closed it just follows
    SpringValue {
        id: sizeW
        target: Math.max(280, sheet.wellW + 48)
        stiffness: 500
        ratio: 1
        epsilon: 0.5
        instant: !sheet.shown
    }
    SpringValue {
        id: sizeH
        target: sheet.chrome + sheet.wellH
        stiffness: 500
        ratio: 1
        epsilon: 0.5
        instant: !sheet.shown
    }

    // opens scaling up from 92 %, closes back
    Item {
        anchors.centerIn: parent
        width: card.width
        height: card.height
        scale: 0.92 + 0.08 * openS.value
        opacity: Math.max(0, Math.min(1, openS.value / 0.5))

        Elevation {
            anchors.fill: card
            radius: card.radius
            level: 3
        }
        Rectangle {
            id: card
            width: Math.round(sizeW.value)
            height: Math.round(sizeH.value)
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_high
            clip: true

            MouseArea {
                anchors.fill: parent
                onWheel: w => w.accepted = true
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 24
                spacing: 0

                // ---- kind-coded header + solid InfoPill row
                RowLayout {
                    id: head
                    Layout.fillWidth: true
                    spacing: 12
                    opacity: preview.swap
                    transform: Translate { y: (1 - preview.swap) * 6 }

                    ShapeBadge {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        shapeRest: "cookie9"
                        color: sheet.kindBg
                        Icon {
                            anchors.centerIn: parent
                            size: 22
                            name: sheet.gone ? "error" : FileKind.glyph(sheet.kind)
                            color: sheet.kindFg
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        StyledText {
                            Layout.fillWidth: true
                            role: "headlineSmall"
                            preset: "editorial"
                            emphasized: true
                            elide: Text.ElideMiddle
                            color: Colors.on_surface
                            text: sheet.name
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            InfoPill {
                                text: sheet.gone ? "Moved or deleted" : Format.kindName(sheet.kind)
                                container: sheet.kindBg
                                content: sheet.kindFg
                            }
                            InfoPill {
                                visible: sheet.sizeChip !== ""
                                text: sheet.sizeChip
                                container: Colors.secondary_container
                                content: Colors.on_secondary_container
                            }
                            InfoPill {
                                visible: sheet.dimsChip !== ""
                                text: sheet.dimsChip
                                container: Colors.tertiary_container
                                content: Colors.on_tertiary_container
                            }
                            InfoPill {
                                visible: sheet.dateChip !== ""
                                text: sheet.dateChip
                                container: Colors.surface_container_highest
                                content: Colors.on_surface_variant
                            }
                        }
                    }
                }

                // ---- the item itself: a picture fills its well edge to edge, anything else sits on it with a
                // 12 inset; the well is one corner step down from the dialog
                Rectangle {
                    Layout.topMargin: 16
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Motion.shapeLargeIncreased
                    color: sheet.pic ? "transparent" : Colors.surface_container

                    FilePreview {
                        id: preview
                        anchors.fill: parent
                        anchors.margins: sheet.pic ? 0 : 12
                        path: sheet.peek.path
                        kind: sheet.f ? sheet.f.kind : sheet.peek.kind
                        ready: sheet.peek.ready
                        missing: sheet.gone
                        thumb: sheet.peek.ready ? sheet.peek.thumb : ""
                        text: sheet.f && sheet.f.text !== undefined ? sheet.f.text : null
                        more: !!sheet.f && !!sheet.f.more
                        entries: sheet.f && sheet.f.entries ? sheet.f.entries : []
                        count: sheet.f && sheet.f.count ? sheet.f.count : 0
                        // a folder: its first items as thumbnails
                        dirView: Component {
                            FolderPeek {
                                items: sheet.f && sheet.f.items ? sheet.f.items : []
                                count: sheet.f && sheet.f.count ? sheet.f.count : 0
                                minCell: 96
                            }
                        }
                        aspectHint: sheet.f && sheet.f.width && sheet.f.height ? sheet.f.width / sheet.f.height : 0
                        picRadius: Motion.shapeLargeIncreased
                        active: sheet.shown
                    }
                }

                // ---- actions: tonal Close + filled Open trailing
                RowLayout {
                    id: actions
                    Layout.topMargin: 20
                    Layout.fillWidth: true
                    spacing: 8
                    Item { Layout.fillWidth: true }
                    Button {
                        style: "tonal"
                        text: "Close"
                        onClicked: sheet.closeRequested()
                    }
                    Button {
                        style: "filled"
                        icon: "open_in_new"
                        text: "Open"
                        enabled: !sheet.gone
                        onClicked: sheet.openRequested()
                    }
                }
            }
        }
    }
}
