import QtQuick
import qs
import qs.Components
import qs.Services
import "Format.js" as Format

// Finder's preview pane (Shift+Cmd+P) as an M3 supporting pane (docs/m3e.md "Supporting pane"): a fixed
// 360 px card on the content's trailing side (expanded windows only), the sidebar's colour, so the two frame
// the folder. The selected item (or the open folder when nothing is) as a big preview, its name (titleLarge)
// and kind · size as supporting text, then its facts as two-line list items. The window
// springs this card's width open and shut; the body keeps its full width pinned left and is uncovered.
Rectangle {
    id: pane

    required property var tab
    required property var peek
    // the body's own width (the card itself springs between 0 and this): M3's fixed supporting pane
    readonly property real bodyWidth: 360

    readonly property var f: peek.ready ? peek.facts : null
    readonly property bool gone: !!f && !f.exists

    color: Colors.surface_container
    radius: Motion.shapeExtraLarge
    clip: true

    function _row(label, value) {
        return value === "" || value === undefined || value === null ? null : { label: label, value: String(value) };
    }
    // Finder's Information list, only the rows that apply
    readonly property var rows: {
        if (!f || gone)
            return [];
        const out = [
            _row("Kind", Format.kindName(f.kind) + (f.link ? " (link)" : "")),
            f.dir ? _row("Items", f.count === 1 ? "1 item" : f.count + " items") : _row("Size", Format.size(f.size)),
            f.width ? _row("Dimensions", f.width + " × " + f.height) : null,
            _row("Created", f.created ? Format.date(f.created) : ""),
            _row("Modified", Format.date(f.mtime)),
            _row("Permissions", f.mode + (f.writable ? "" : "  ·  read only")),
            _row("Owner", f.owner),
            f.target ? _row("Points to", f.target.replace(Places.home, "~")) : null,
            _row("Where", f.path.slice(0, f.path.lastIndexOf("/")).replace(Places.home, "~") || "/")
        ];
        return out.filter(r => r !== null);
    }

    // the card takes clicks so they don't fall through
    MouseArea { anchors.fill: parent }

    Flickable {
        id: flick
        width: pane.bodyWidth
        height: parent.height
        contentHeight: col.implicitHeight + 32
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
            id: col
            x: 16
            y: 16
            width: pane.bodyWidth - 32
            spacing: 16

            // the item itself, on a well one corner step down from the card
            Rectangle {
                width: parent.width
                height: Math.round(width * 0.8)
                radius: Motion.shapeLargeIncreased
                color: Colors.surface_container_high
                FilePreview {
                    id: preview
                    anchors.fill: parent
                    anchors.margins: 12
                    path: pane.peek.path
                    kind: pane.f ? pane.f.kind : pane.peek.kind
                    ready: pane.peek.ready
                    missing: pane.gone
                    thumb: pane.peek.ready ? pane.peek.thumb : ""
                    text: pane.f && pane.f.text !== undefined ? pane.f.text : null
                    more: !!pane.f && !!pane.f.more
                    entries: pane.f && pane.f.entries ? pane.f.entries : []
                    count: pane.f && pane.f.count ? pane.f.count : 0
                    // a folder: its first items as thumbnails
                    dirView: Component {
                        FolderPeek {
                            items: pane.f && pane.f.items ? pane.f.items : []
                            count: pane.f && pane.f.count ? pane.f.count : 0
                            minCell: 88
                        }
                    }
                    glyphSize: 40
                    picRadius: Motion.shapeLarge
                    active: pane.width > 0
                }
            }

            // name and what it is, lifting in with the preview
            Column {
                width: parent.width
                spacing: 4
                opacity: preview.swap
                transform: Translate { y: (1 - preview.swap) * 6 }
                StyledText {
                    width: parent.width
                    role: "titleLarge"
                    color: Colors.on_surface
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    text: pane.peek.path === "" ? pane.tab.name : pane.peek.path === pane.tab.path ? pane.tab.name : pane.peek.path.slice(pane.peek.path.lastIndexOf("/") + 1)
                }
                StyledText {
                    width: parent.width
                    role: "bodyMedium"
                    color: pane.gone ? Colors.error : Colors.on_surface_variant
                    text: !pane.f ? (pane.peek.path === "" ? "Select a file to preview it" : " ") : pane.gone ? "Moved or deleted"
                        : Format.kindName(pane.f.kind) + "  ·  " + (pane.f.dir ? (pane.f.count === 1 ? "1 item" : pane.f.count + " items") : Format.size(pane.f.size))
                }
            }

            // Information: M3 two-line list items (72 high, 16 side padding; the fact as the bodyLarge headline in
            // on_surface, its value as bodyMedium supporting text in on_surface_variant, as Android's About
            // screens), under a titleSmall primary subheader
            Column {
                x: -16
                width: parent.width + 32
                visible: pane.rows.length > 0
                opacity: preview.swap
                StyledText {
                    x: 16
                    height: 48
                    verticalAlignment: Text.AlignVCenter
                    role: "titleSmall"
                    emphasized: true
                    color: Colors.primary
                    text: "Information"
                }
                Repeater {
                    model: pane.rows
                    delegate: Item {
                        id: row
                        required property var modelData
                        width: parent.width
                        height: Math.max(72, lines.implicitHeight + 16)
                        Column {
                            id: lines
                            x: 16
                            width: parent.width - 32
                            anchors.verticalCenter: parent.verticalCenter
                            StyledText {
                                width: parent.width
                                role: "bodyLarge"
                                color: Colors.on_surface
                                text: row.modelData.label
                            }
                            StyledText {
                                width: parent.width
                                role: "bodyMedium"
                                color: Colors.on_surface_variant
                                wrapMode: Text.WrapAnywhere
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                text: row.modelData.value
                            }
                        }
                    }
                }
            }
        }
    }
}
