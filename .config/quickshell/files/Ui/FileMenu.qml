import QtQuick
import Quickshell
import qs
import qs.Components

// The item menu (right-click, Shift+F10 / the Menu key, or the selection bar's More): an androidx expressive
// menu, each group its own MenuGroup surface 2 px apart, no card around them (docs/m3e/components.md "Menus"). The window builds `groups`
// (only what applies: unavailable actions are left out) and gets `triggered(id)` back. The card grows out of
// the point it was asked at, flipping to the other side when it would leave the window; clicking anywhere
// else or Esc closes it.
Item {
    id: menu

    property bool open: false
    // [[{ id, text, icon, key, tone }]]; a group led by { id: "tagrow", entries } starts with the row of tag colours (with `pick`: a colour picker)
    property var groups: []
    // where it opens (this item's coordinates): the card's corner goes here
    property point at: Qt.point(0, 0)
    // grow upward from `at` (from the toolbar), centred on it
    property bool up: false
    signal triggered(string id)
    signal closed()

    // a row with `apps: [{ id, name, icon, isDefault, recommended }]` opens a second card beside this one with
    // those apps (Open with); a pick comes back as triggered("app:<id>"). A row with `items` (groups of rows,
    // like `groups`) opens them on that card instead (More ▸: the rarer actions); a pick is triggered(id).
    property var subEntry: null
    readonly property var subApps: subEntry && subEntry.apps ? subEntry.apps : []
    readonly property var subItems: subEntry && subEntry.items ? subEntry.items : []
    property bool subOpen: false
    property real subY: 0
    property bool allApps: false
    onOpenChanged: if (!open) { subOpen = false; allApps = false; }
    function hasSub(entry) {
        return !!(entry.apps || entry.items);
    }
    function openSub(entry, row) {
        subLeave.stop();
        if (subOpen && subEntry === entry)
            return;
        subEntry = entry;
        allApps = false;
        subY = row.mapToItem(menu, 0, 0).y;
        subOpen = true;
    }
    // hover: resting on the row opens the card; resting on another row closes it, late enough that a pointer
    // crossing a row on its way to the card doesn't lose it
    property var _hoverEntry: null
    property Item _hoverRow: null
    function rowHovered(entry, row, on) {
        if (!on) {
            if (hasSub(entry))
                subHover.stop();
            return;
        }
        if (hasSub(entry)) {
            _hoverEntry = entry;
            _hoverRow = row;
            subHover.restart();
            subLeave.stop();
        } else if (subOpen) {
            subLeave.restart();
        }
    }
    Timer {
        id: subHover
        interval: 200
        onTriggered: if (menu.open && menu._hoverRow) menu.openSub(menu._hoverEntry, menu._hoverRow)
    }
    Timer {
        id: subLeave
        interval: 350
        onTriggered: menu.subOpen = false
    }

    visible: card.opacity > 0.01

    // outside clicks close it and go no further
    MouseArea {
        anchors.fill: parent
        enabled: menu.open
        acceptedButtons: Qt.AllButtons
        onPressed: menu.closed()
    }

    // the side it grows to, fixed when it opens so a resize doesn't flip it mid-way
    readonly property bool _left: !up && at.x + card.width + 8 > width
    readonly property bool _above: up || at.y + card.height + 8 > height

    Item {
        id: card
        width: 300
        height: col.implicitHeight
        x: Math.max(8, Math.min(menu.width - width - 8, menu.up ? menu.at.x - width / 2 : menu._left ? menu.at.x - width : menu.at.x))
        y: Math.max(8, Math.min(menu.height - height - 8, menu._above ? menu.at.y - height : menu.at.y))
        transformOrigin: menu.up ? Item.Bottom : menu._above ? (menu._left ? Item.BottomRight : Item.BottomLeft) : (menu._left ? Item.TopRight : Item.TopLeft)
        opacity: menu.open ? 1 : 0
        Behavior on opacity { Fade {} }
        scale: sc.value
        SpringValue {
            id: sc
            target: menu.open ? 1 : 0.85
            stiffness: 800
            ratio: 0.75
            epsilon: 0.001
        }

        // the groups swallow clicks in the 2 px between them
        MouseArea { anchors.fill: parent }

        Column {
            id: col
            width: parent.width
            spacing: 2
            Repeater {
                id: groupRep
                model: menu.groups
                delegate: MenuGroup {
                    id: group
                    required property var modelData
                    required property int index
                    // a group led by { id: "tagrow", entries }: the row of tag colours, then its rows
                    readonly property bool isTags: modelData.length > 0 && modelData[0].id === "tagrow"
                    readonly property var items: isTags ? modelData.slice(1) : modelData
                    readonly property real rowWidth: width - 8
                    width: col.width
                    position: groupRep.count === 1 ? "only" : index === 0 ? "first" : index === groupRep.count - 1 ? "last" : "middle"
                    // the colour tags as dots: a click puts one on (or, when all have it, takes it off)
                    Loader {
                        active: group.isTags
                        visible: active
                        x: 4
                        width: group.rowWidth
                        sourceComponent: TagRow {
                            entries: group.modelData[0].entries || []
                            pick: group.modelData[0].pick === undefined ? null : group.modelData[0].pick
                            // a row inside a group has no fill of its own (as MenuItem { grouped })
                            color: "transparent"
                            bottomLeftRadius: group.items.length ? Motion.shapeExtraSmall : Motion.shapeMedium
                            bottomRightRadius: bottomLeftRadius
                            onPicked: name => {
                                const picker = group.modelData[0].pick !== undefined;
                                menu.closed();
                                menu.triggered((picker ? "tagcolor:" : "tag:") + name);
                            }
                        }
                    }
                    Repeater {
                        model: group.items
                        delegate: MenuItem {
                            id: mi
                            required property var modelData
                            required property int index
                            readonly property int n: group.items.length
                            x: 4
                            width: group.rowWidth
                            grouped: true
                            position: n === 1 && !group.isTags ? "only" : index === 0 && !group.isTags ? "first" : index === n - 1 ? "last" : "middle"
                            text: modelData.text
                            icon: modelData.icon || ""
                            key: modelData.key || ""
                            tone: modelData.tone || "normal"
                            submenu: menu.hasSub(modelData)
                            onHoveredChanged: menu.rowHovered(modelData, mi, hovered)
                            onClicked: {
                                if (menu.hasSub(modelData)) {
                                    subHover.stop();
                                    menu.openSub(modelData, mi);
                                    return;
                                }
                                const id = modelData.id;
                                menu.closed();
                                menu.triggered(id);
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- the side card (Open with, More): beside the menu (the other side when there is no room), level with its row
    Item {
        id: subCard
        readonly property real full: subCol.implicitHeight
        readonly property bool onLeft: card.x + card.width + 8 + width + 8 > menu.width
        width: menu.subItems.length ? 300 : 260
        height: Math.min(full, menu.height - 16)
        x: onLeft ? card.x - width - 8 : card.x + card.width + 8
        y: Math.max(8, Math.min(menu.height - height - 8, menu.subY))
        transformOrigin: onLeft ? Item.TopRight : Item.TopLeft
        opacity: menu.open && menu.subOpen ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }
        scale: ssc.value
        SpringValue {
            id: ssc
            target: menu.open && menu.subOpen ? 1 : 0.85
            stiffness: 800
            ratio: 0.75
            epsilon: 0.001
        }
        Behavior on height { Spring {} }

        MouseArea { anchors.fill: parent }
        HoverHandler {
            onHoveredChanged: if (hovered) subLeave.stop()
        }

        Flickable {
            anchors.fill: parent
            contentHeight: subCol.implicitHeight
            clip: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: subCol
                width: parent.width
                spacing: 2
                // More: the entry's own groups, as on the menu
                Repeater {
                    id: itemRep
                    model: menu.subItems
                    delegate: MenuGroup {
                        id: ig
                        required property var modelData
                        required property int index
                        width: subCol.width
                        position: itemRep.count === 1 ? "only" : index === 0 ? "first" : index === itemRep.count - 1 ? "last" : "middle"
                        Repeater {
                            model: ig.modelData
                            delegate: MenuItem {
                                required property var modelData
                                required property int index
                                readonly property int n: ig.modelData.length
                                x: 4
                                width: ig.width - 8
                                grouped: true
                                position: n === 1 ? "only" : index === 0 ? "first" : index === n - 1 ? "last" : "middle"
                                text: modelData.text
                                icon: modelData.icon || ""
                                key: modelData.key || ""
                                note: modelData.note || ""
                                tone: modelData.tone || "normal"
                                onClicked: {
                                    const id = modelData.id;
                                    menu.closed();
                                    menu.triggered(id);
                                }
                            }
                        }
                    }
                }
                Repeater {
                    model: menu.subItems.length ? [] : [0, 1]
                    delegate: MenuGroup {
                        id: sg
                        required property int modelData
                        // group 0: the default and the recommended apps, group 1: the rest
                        readonly property var rows: menu.subApps.filter(a => (modelData === 0) === !!a.recommended)
                        readonly property bool rest: modelData === 1
                        // first/last only when the other group is there too
                        readonly property bool both: menu.subApps.some(a => !!a.recommended) && menu.subApps.some(a => !a.recommended)
                        width: subCol.width
                        position: !both ? "only" : rest ? "last" : "first"
                        visible: rows.length > 0
                        // the rest sits behind "Other apps" so a long list doesn't bury the likely ones
                        MenuItem {
                            visible: sg.rest && !menu.allApps
                            x: 4
                            width: sg.width - 8
                            grouped: true
                            position: "only"
                            text: "Other apps (" + sg.rows.length + ")"
                            icon: "apps"
                            onClicked: menu.allApps = true
                        }
                        Repeater {
                            model: sg.rest && !menu.allApps ? [] : sg.rows
                            delegate: MenuItem {
                                required property var modelData
                                required property int index
                                x: 4
                                width: sg.width - 8
                                grouped: true
                                position: sg.rows.length === 1 ? "only" : index === 0 ? "first" : index === sg.rows.length - 1 ? "last" : "middle"
                                text: modelData.name
                                note: modelData.isDefault ? "Default" : ""
                                elide: Text.ElideRight
                                icon: "apps"
                                iconSource: AppIcons.url(modelData.icon)
                                onClicked: {
                                    const id = modelData.id;
                                    menu.closed();
                                    menu.triggered("app:" + id);
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
