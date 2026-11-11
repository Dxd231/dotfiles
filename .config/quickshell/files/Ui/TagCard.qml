import QtQuick
import qs
import qs.Components
import qs.Services

// "Tags…" (from the item menu or the selection bar): Finder's tag popover as an M3E floating card. On top, the tags all the items share as input chips (× takes
// one off) with a compact field after them; below, every tag as a connected list (dot, name, a check when all
// items have it, a dash when some do). Typing filters the list, and a name that isn't a tag yet offers
// "Create “…”" first. Up/Down move the highlight, Enter toggles it (or creates), Backspace in an empty field
// takes the last chip off, Esc or a click outside closes. Each change is applied at once (with Undo).
// The card grows out of the point it was asked at, like the item menu.
Item {
    id: card

    property bool open: false
    property var tab: null
    // the items being tagged
    property var paths: []
    property point at: Qt.point(0, 0)
    property bool up: false
    signal closed()

    // the items as listed now (a tag change lists them again)
    readonly property var entries: tab ? tab.entries.filter(e => paths.indexOf(e.path) >= 0) : []
    readonly property var shared: Tags.sortTags(Tags.all.map(d => d.name).filter(n => Tags.state(entries, n) === "on"))
    readonly property string query: Tags.clean(field.text)
    readonly property var rows: {
        const q = field.text.trim().toLowerCase();
        const list = Tags.all.filter(d => q === "" || d.name.toLowerCase().indexOf(q) >= 0).map(d => ({ name: d.name, create: false }));
        if (query !== "" && !Tags.all.some(d => d.name.toLowerCase() === query.toLowerCase()))
            list.unshift({ name: query, create: true });
        return list;
    }
    property int hi: 0
    onRowsChanged: hi = Math.max(0, Math.min(hi, rows.length - 1))

    function show(t, ps, point, fromBar) {
        tab = t;
        paths = ps;
        at = point;
        up = fromBar === true;
        field.text = "";
        hi = 0;
        open = true;
        field.forceActiveFocus();
    }
    function close() {
        if (!open)
            return;
        open = false;
        closed();
    }
    function toggle(r) {
        if (!r)
            return;
        if (r.create) {
            Tags.edit(paths, [r.name], []);
            field.text = "";
        } else {
            Tags.toggle(entries, r.name);
        }
    }

    visible: box.opacity > 0.01

    // outside clicks close it and go no further
    MouseArea {
        anchors.fill: parent
        enabled: card.open
        acceptedButtons: Qt.AllButtons
        onPressed: card.close()
    }

    readonly property bool _left: !up && at.x + box.width + 8 > width
    readonly property bool _above: up || at.y + box.height + 8 > height

    Rectangle {
        id: box
        width: 320
        height: Math.min(card.height - 16, content.implicitHeight + 16)
        x: Math.max(8, Math.min(card.width - width - 8, card.up ? card.at.x - width / 2 : card._left ? card.at.x - width : card.at.x))
        y: Math.max(8, Math.min(card.height - height - 8, card._above ? card.at.y - height : card.at.y))
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container
        transformOrigin: card.up ? Item.Bottom : card._above ? (card._left ? Item.BottomRight : Item.BottomLeft) : (card._left ? Item.TopRight : Item.TopLeft)
        opacity: card.open ? 1 : 0
        Behavior on opacity { Fade {} }
        scale: sc.value
        SpringValue {
            id: sc
            target: card.open ? 1 : 0.85
            stiffness: 800
            ratio: 0.75
            epsilon: 0.001
        }
        Elevation {
            anchors.fill: parent
            z: -1
            level: 2
            radius: parent.radius
        }
        MouseArea { anchors.fill: parent }

        Column {
            id: content
            x: 8
            y: 8
            width: parent.width - 16
            spacing: 8

            // the shared tags as input chips, then the field, wrapping
            Rectangle {
                width: parent.width
                height: flow.implicitHeight + 16
                radius: Motion.shapeLarge
                color: Colors.surface_container_high
                Flow {
                    id: flow
                    x: 8
                    y: 8
                    width: parent.width - 16
                    spacing: 6
                    Repeater {
                        model: card.shared
                        delegate: TagChip {
                            required property string modelData
                            tag: modelData
                            kind: "input"
                            onRemoveClicked: Tags.edit(card.paths, [], [modelData])
                            onClicked: Tags.edit(card.paths, [], [modelData])
                        }
                    }
                    TextInput {
                        id: field
                        width: Math.max(96, flow.width - 4)
                        height: 32
                        verticalAlignment: TextInput.AlignVCenter
                        leftPadding: 4
                        font.family: Typography.family
                        font.pixelSize: Typography.size("bodyLarge")
                        font.weight: Typography.weight("bodyLarge", false)
                        color: Colors.on_surface
                        selectionColor: Colors.primary
                        selectedTextColor: Colors.on_primary
                        maximumLength: 64
                        clip: true
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            x: 4
                            role: "bodyLarge"
                            text: card.shared.length ? "Add a tag" : "Type a tag"
                            color: Colors.on_surface_variant
                            visible: field.text === ""
                        }
                        Keys.onPressed: e => {
                            if (e.key === Qt.Key_Escape) {
                                card.close();
                            } else if (e.key === Qt.Key_Down) {
                                card.hi = Math.min(card.rows.length - 1, card.hi + 1);
                            } else if (e.key === Qt.Key_Up) {
                                card.hi = Math.max(0, card.hi - 1);
                            } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                                card.toggle(card.rows[card.hi]);
                            } else if (e.key === Qt.Key_Backspace && field.text === "" && card.shared.length) {
                                Tags.edit(card.paths, [], [card.shared[card.shared.length - 1]]);
                            } else if (e.key === Qt.Key_Comma) {
                                // a comma ends a tag, as in a token field
                                if (card.query !== "")
                                    card.toggle({ name: card.query, create: !Tags.all.some(d => d.name === card.query) });
                            } else {
                                return;
                            }
                            e.accepted = true;
                        }
                    }
                }
            }

            // every tag, as a connected list
            Flickable {
                id: listFlick
                width: parent.width
                height: Math.min(contentHeight, 44 * 7 + 12)
                contentHeight: list.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                Behavior on height { Spring { speed: "fast" } }
                Column {
                    id: list
                    width: parent.width
                    spacing: 2
                    Repeater {
                        model: card.rows
                        delegate: Clickable {
                            id: tr
                            required property var modelData
                            required property int index
                            readonly property string st: modelData.create ? "off" : Tags.state(card.entries, modelData.name)
                            readonly property bool first: index === 0
                            readonly property bool last: index === card.rows.length - 1
                            readonly property bool lit: card.hi === index
                            readonly property real inner: pressed ? Motion.shapeSmall : hovered || lit ? Motion.shapeMedium : Motion.shapeExtraSmall
                            width: list.width
                            height: 44
                            restRadius: Motion.shapeMedium
                            pressedRadius: Motion.shapeMedium
                            topLeftRadius: first ? Motion.shapeMedium : inner
                            topRightRadius: topLeftRadius
                            bottomLeftRadius: last ? Motion.shapeMedium : inner
                            bottomRightRadius: bottomLeftRadius
                            color: lit ? Colors.secondary_container : Colors.surface_container_high
                            contentColor: lit ? Colors.on_secondary_container : Colors.on_surface
                            Behavior on color { ColorFade {} }
                            onClicked: {
                                card.hi = index;
                                card.toggle(modelData);
                                field.forceActiveFocus();
                            }
                            onHoveredChanged: if (hovered) card.hi = index
                            Item {
                                id: lead
                                x: 16
                                width: 20
                                height: 20
                                anchors.verticalCenter: parent.verticalCenter
                                Icon {
                                    anchors.centerIn: parent
                                    visible: tr.modelData.create
                                    name: "new_label"
                                    size: 20
                                    color: tr.contentColor
                                }
                                Rectangle {
                                    visible: !tr.modelData.create
                                    anchors.centerIn: parent
                                    readonly property color tint: Tags.colorOf(tr.modelData.name)
                                    width: 12
                                    height: 12
                                    radius: 6
                                    color: tint.a === 0 ? "transparent" : tint
                                    border.width: tint.a === 0 ? 1.5 : 0
                                    border.color: tr.contentColor
                                }
                            }
                            StyledText {
                                anchors.left: lead.right
                                anchors.leftMargin: 12
                                anchors.right: mark.left
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                elide: Text.ElideRight
                                text: tr.modelData.create ? "Create “" + tr.modelData.name + "”" : tr.modelData.name
                                color: tr.contentColor
                            }
                            Icon {
                                id: mark
                                anchors.right: parent.right
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                name: tr.st === "some" ? "remove" : "check"
                                size: 20
                                color: tr.contentColor
                                opacity: tr.st === "off" ? 0 : 1
                                scale: tr.st === "off" ? 0.4 : 1
                                Behavior on opacity { Fade {} }
                                Behavior on scale { Spring { speed: "fast" } }
                            }
                        }
                    }
                }
            }
            StyledText {
                visible: card.rows.length === 0
                x: 16
                height: 36
                verticalAlignment: Text.AlignVCenter
                role: "bodyMedium"
                text: "A tag name can't hold a comma"
                color: Colors.on_surface_variant
            }
        }
    }
}
