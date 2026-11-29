import QtQuick
import qs
import qs.Components
import qs.Services
import "Format.js" as Format

// Finder's preview pane (Shift+Cmd+P) as an M3 supporting pane (docs/m3e/components.md "Supporting pane"): a fixed
// 360 px card on the content's trailing side (expanded windows only), the sidebar's colour, so the two frame
// the folder. The selected item (or the open folder when nothing is) as a big preview, its name (titleLarge)
// and kind · size as supporting text, then its facts as two-line list items. The window
// springs this card's width open and shut; the body keeps its full width pinned left and is uncovered.
Rectangle {
    id: pane

    required property var tab
    required property var peek
    signal quickAction(string action, string path)
    // the body's own width (the card itself springs between 0 and this): M3's fixed supporting pane
    readonly property real bodyWidth: 360

    readonly property var f: peek.ready ? peek.facts : null
    readonly property bool gone: !!f && !f.exists
    readonly property var quickActions: {
        if (!f || gone || f.dir || !tab || tab.inTrash || tab.scattered)
            return [];
        if (f.kind === "image") {
            const out = [];
            if (MediaTools.hasRembg)
                out.push({ id: "img_rmbg", label: "Remove BG", icon: "auto_awesome", hero: true });
            if (MediaTools.hasMagick) {
                out.push({ id: "img_convert", label: "Convert…", icon: "transform", hero: !MediaTools.hasRembg });
                out.push({ id: "img_rot_right", label: "Rotate", icon: "rotate_right" });
                out.push({ id: "img_optimize", label: "Optimize", icon: "compress" });
                out.push({ id: "img_pdf", label: "PDF", icon: "picture_as_pdf" });
            }
            return out;
        }
        if (f.kind === "video" && MediaTools.hasFfmpeg) {
            return [
                { id: "vid_convert", label: "Convert…", icon: "movie", hero: true },
                { id: "vid_trim", label: "Trim…", icon: "content_cut" },
                { id: "vid_gif", label: "GIF…", icon: "gif" },
                { id: "vid_audio", label: "Audio", icon: "music_note" }
            ];
        }
        return [];
    }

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

        ScrollBar {
            view: flick
            bottomInset: 12
        }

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
                spacing: 8
                opacity: preview.swap
                transform: Translate { y: (1 - preview.swap) * 6 }
                StyledText {
                    width: parent.width
                    role: "titleLarge"
                    preset: "editorial"
                    emphasized: true
                    color: Colors.on_surface
                    wrapMode: Text.WrapAnywhere
                    maximumLineCount: 3
                    elide: Text.ElideRight
                    text: pane.peek.path === "" ? pane.tab.name : pane.peek.path === pane.tab.path ? pane.tab.name : pane.peek.path.slice(pane.peek.path.lastIndexOf("/") + 1)
                }
                Row {
                    visible: !!pane.f && !pane.gone
                    spacing: 8
                    Rectangle {
                        height: 28
                        width: kindPillText.implicitWidth + 24
                        radius: height / 2
                        color: Colors.primary_container
                        StyledText {
                            id: kindPillText
                            anchors.centerIn: parent
                            role: "labelMedium"
                            preset: "badge"
                            emphasized: true
                            color: Colors.on_primary_container
                            text: pane.f ? Format.kindName(pane.f.kind) : ""
                        }
                    }
                    Rectangle {
                        height: 28
                        width: sizePillText.implicitWidth + 24
                        radius: height / 2
                        color: Colors.secondary_container
                        StyledText {
                            id: sizePillText
                            anchors.centerIn: parent
                            role: "labelMedium"
                            preset: "clock"
                            emphasized: true
                            color: Colors.on_secondary_container
                            text: !pane.f ? "" : pane.f.dir ? (pane.f.count === 1 ? "1 item" : pane.f.count + " items") : Format.size(pane.f.size)
                        }
                    }
                }
                StyledText {
                    visible: !pane.f || pane.gone
                    width: parent.width
                    role: "bodyMedium"
                    color: pane.gone ? Colors.error : Colors.on_surface_variant
                    text: !pane.f ? (pane.peek.path === "" ? "Select a file to preview it" : " ") : "Moved or deleted"
                }
            }

            // Quick Actions: M3E expressive pill strip for images & videos (like macOS Finder Preview Pane)
            Column {
                width: parent.width
                visible: pane.quickActions.length > 0
                opacity: preview.swap
                spacing: 8
                StyledText {
                    x: 4
                    height: 28
                    verticalAlignment: Text.AlignVCenter
                    role: "titleSmall"
                    preset: "eyebrow"
                    emphasized: true
                    color: Colors.primary
                    text: "Quick Actions"
                }
                Flow {
                    width: parent.width
                    spacing: 8
                    Repeater {
                        model: pane.quickActions
                        delegate: Clickable {
                            id: qaBtn
                            required property var modelData
                            readonly property bool hero: !!modelData.hero
                            readonly property color fg: hero ? Colors.on_primary_container : Colors.on_secondary_container
                            height: 36
                            width: qaRow.implicitWidth + 28
                            restRadius: height / 2
                            pressedRadius: Motion.shapeSmall
                            color: hero ? Colors.primary_container : Colors.secondary_container
                            contentColor: fg
                            scale: pressed ? 0.96 : 1
                            Behavior on scale { Spring { speed: "fast" } }
                            onClicked: if (pane.f) pane.quickAction(qaBtn.modelData.id, pane.f.path)
                            Row {
                                id: qaRow
                                anchors.centerIn: parent
                                spacing: 6
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: qaBtn.modelData.icon
                                    size: 18
                                    color: qaBtn.fg
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelLarge"
                                    emphasized: qaBtn.hero
                                    color: qaBtn.fg
                                    text: qaBtn.modelData.label
                                }
                            }
                        }
                    }
                }
            }

            // Information: M3E connected list cards under a titleSmall primary subheader
            Column {
                x: 0
                width: parent.width
                visible: pane.rows.length > 0
                opacity: preview.swap
                spacing: 4
                StyledText {
                    x: 4
                    height: 32
                    verticalAlignment: Text.AlignVCenter
                    role: "titleSmall"
                    preset: "eyebrow"
                    emphasized: true
                    color: Colors.primary
                    text: "Information"
                }
                Column {
                    width: parent.width
                    spacing: 2
                    Repeater {
                        model: pane.rows
                        delegate: Rectangle {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property bool first: index === 0
                            readonly property bool last: index === pane.rows.length - 1
                            width: parent.width
                            height: Math.max(56, lines.implicitHeight + 16)
                            color: Colors.surface_container_high
                            topLeftRadius: first ? Motion.shapeLarge : Motion.shapeExtraSmall
                            topRightRadius: first ? Motion.shapeLarge : Motion.shapeExtraSmall
                            bottomLeftRadius: last ? Motion.shapeLarge : Motion.shapeExtraSmall
                            bottomRightRadius: last ? Motion.shapeLarge : Motion.shapeExtraSmall
                            Column {
                                id: lines
                                x: 14
                                width: parent.width - 28
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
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
}
