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
    // those apps (Open with); a pick comes back as triggered("app:<id>"). A row with `runners: { primary, extra, chosen }`
    // opens the unified Run with runner groups (click = run once, trailing pin = always run with); `items` (groups of rows,
    // like `groups`) opens on that card (alone for More ▸, or below `runners` for Wine tools & launcher shortcuts).
    property var subEntry: null
    readonly property var subApps: subEntry && subEntry.apps ? subEntry.apps : []
    readonly property var subRunners: subEntry && subEntry.runners ? subEntry.runners : null
    readonly property bool hasRunners: !!(subRunners && subRunners.primary && subRunners.primary.length)
    readonly property var subItems: subEntry && subEntry.items ? subEntry.items : []
    property bool subOpen: false
    property real subY: 0
    property bool allApps: false
    property bool allProtons: false
    property string pinnedRunner: ""
    onOpenChanged: if (!open) { subOpen = false; allApps = false; allProtons = false; }
    function hasSub(entry) {
        return !!(entry.apps || entry.items || entry.runners);
    }
    function openSub(entry, row) {
        subLeave.stop();
        if (subOpen && subEntry === entry)
            return;
        subEntry = entry;
        allApps = false;
        allProtons = false;
        pinnedRunner = entry && entry.runners ? (entry.runners.chosen || "") : "";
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

    // ---- the side card (Open with, Run with, More): beside the menu (the other side when there is no room), level with its row
    Item {
        id: subCard
        readonly property real full: subCol.implicitHeight
        readonly property bool onLeft: card.x + card.width + 8 + width + 8 > menu.width
        width: menu.subItems.length || menu.hasRunners ? 300 : 260
        SpringValue {
            id: subH
            target: Math.min(subCard.full, menu.height - 16)
            stiffness: 380
            ratio: 0.8
            epsilon: 0.2
            instant: !subCard.visible
        }
        height: subH.value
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
                // Run with: group 0 = primary runners (newest GE-Proton, pinned runner, Wine, Bottles),
                // group 1 = older Proton builds behind "Other Protons (N)". Click row = run once, pin = always run with.
                Repeater {
                    model: menu.hasRunners ? [0, 1] : []
                    delegate: MenuGroup {
                        id: rg
                        required property int modelData
                        readonly property bool rest: modelData === 1
                        readonly property var rows: menu.subRunners ? (rest ? (menu.subRunners.extra || []) : (menu.subRunners.primary || [])) : []
                        readonly property bool hasExtra: !!(menu.subRunners && menu.subRunners.extra && menu.subRunners.extra.length)
                        readonly property bool hasBelow: (rest ? false : hasExtra) || menu.subItems.length > 0
                        width: subCol.width
                        visible: rows.length > 0
                        position: !rest ? (hasBelow ? "first" : "only") : (menu.subItems.length > 0 ? "middle" : "last")
                        MenuItem {
                            visible: rg.rest && !menu.allProtons
                            x: 4
                            width: rg.width - 8
                            grouped: true
                            position: "only"
                            text: "Other Protons (" + rg.rows.length + ")"
                            icon: "expand_more"
                            onClicked: menu.allProtons = true
                        }
                        Repeater {
                            model: rg.rest && !menu.allProtons ? [] : rg.rows
                            delegate: Clickable {
                                id: rRow
                                required property var modelData
                                required property int index
                                readonly property int n: rg.rows.length
                                readonly property string pos: n === 1 ? "only" : index === 0 ? "first" : index === n - 1 ? "last" : "middle"
                                readonly property bool isPinned: menu.pinnedRunner !== "" && menu.pinnedRunner === modelData.id
                                readonly property bool isDefault: isPinned || (menu.pinnedRunner === "" && !!modelData.isNewest)
                                readonly property string noteText: isPinned ? "Default" : isDefault ? "Auto" : ""
                                readonly property real _outer: Motion.shapeMedium
                                SpringValue {
                                    id: rInner
                                    target: rRow.isDefault ? rRow._outer : Motion.shapeExtraSmall
                                    stiffness: 800
                                    ratio: 0.6
                                    epsilon: 0.05
                                    instant: !rRow.animate
                                }
                                x: 4
                                width: rg.width - 8
                                implicitHeight: 44
                                height: 44
                                restRadius: _outer
                                pressedRadius: _outer
                                topLeftRadius: pos === "first" || pos === "only" ? _outer : Math.max(0, rInner.value)
                                topRightRadius: topLeftRadius
                                bottomLeftRadius: pos === "last" || pos === "only" ? _outer : Math.max(0, rInner.value)
                                bottomRightRadius: bottomLeftRadius
                                color: isDefault ? Colors.tertiary_container : "transparent"
                                contentColor: isDefault ? Colors.on_tertiary_container : Colors.on_surface
                                onClicked: {
                                    const id = "run:" + modelData.id;
                                    menu.closed();
                                    menu.triggered(id);
                                }
                                Icon {
                                    id: rIcon
                                    x: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: rRow.modelData.icon || "play_arrow"
                                    size: 20
                                    color: rRow.isDefault ? Colors.on_tertiary_container : Colors.on_surface_variant
                                    fadeColor: false
                                }
                                SwapText {
                                    id: rLabel
                                    x: 48
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(0, (rNote.visible ? rNote.x - 8 : pinBtn.x - 8) - x)
                                    elide: Text.ElideRight
                                    role: "labelLarge"
                                    value: rRow.modelData.name
                                    color: rRow.contentColor
                                    fadeColor: false
                                }
                                SwapText {
                                    id: rNote
                                    visible: rRow.noteText !== ""
                                    anchors.right: pinBtn.left
                                    anchors.rightMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelMedium"
                                    value: rRow.noteText
                                    color: rRow.isDefault ? Colors.on_tertiary_container : Colors.on_surface_variant
                                    fadeColor: false
                                }
                                IconButton {
                                    id: pinBtn
                                    anchors.right: parent.right
                                    anchors.rightMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    size: "xs"
                                    icon: "keep"
                                    iconSize: 18
                                    checkable: true
                                    checked: rRow.isPinned
                                    color: rRow.isPinned ? Colors.tertiary : "transparent"
                                    contentColor: rRow.isPinned ? Colors.on_tertiary : rRow.isDefault ? Colors.on_tertiary_container : Colors.on_surface_variant
                                    opacity: rRow.isPinned || rRow.hovered || hovered ? 1 : 0.55
                                    Behavior on opacity { Fade {} }
                                    onClicked: {
                                        const next = rRow.isPinned ? "" : rRow.modelData.id;
                                        menu.pinnedRunner = next;
                                        menu.triggered("runner:" + next);
                                    }
                                    Tooltip {
                                        text: rRow.isPinned ? "Unpin (use newest GE-Proton)" : "Always run with " + rRow.modelData.name
                                    }
                                }
                            }
                        }
                    }
                }
                // More (or Wine tools & launcher shortcuts below Run with): the entry's own groups, as on the menu
                Repeater {
                    id: itemRep
                    model: menu.subItems
                    delegate: MenuGroup {
                        id: ig
                        required property var modelData
                        required property int index
                        width: subCol.width
                        position: !menu.hasRunners && itemRep.count === 1 ? "only"
                                : !menu.hasRunners && index === 0 ? "first"
                                : index === itemRep.count - 1 ? "last" : "middle"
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
                                selected: !!modelData.selected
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
                    model: menu.subItems.length || menu.hasRunners ? [] : [0, 1]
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
