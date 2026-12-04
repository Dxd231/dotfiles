import QtQuick
import qs
import qs.Components
import qs.Services

// The M3E floating toolbar + detached FAB at the bottom of the content pane (androidx FloatingToolbarTokens.kt,
// HorizontalFloatingToolbarWithFabLayout, docs/m3e/layout.md "Toolbar + FAB"): a 64 px full-round pill,
// 8 px padding, icon buttons 4 px apart, groups split by space, plus a 56 px rounded-square FAB 8 px beside
// it (`ToolbarToFabGap = 8.dp`). Standard toolbar: surface_container_high + primary_container FAB (New folder /
// New tab). Selection bar (2+ selected): vibrant primary_container + on_primary_container icons (selected toggle
// buttons turn surface_container / on_surface per VibrantButtonSelectedContainerColor) + tertiary_container FAB
// (Put back in Trash, Get Info elsewhere). Both tuck away together on scroll.
Item {
    id: bar

    required property var tab
    property bool menuOpen: false
    property bool layoutOpen: false
    property bool previewOpen: false
    property bool previewEnabled: true
    // true while scrolled down; the window decides
    property bool tucked: false
    // the item menu is open from the More button
    property bool moreOpen: false
    // the M3E FabMenu is expanded above the FAB
    property bool fabMenuOpen: false
    readonly property bool selecting: tab.selCount > 1
    readonly property bool writable: !tab.isVirtual && !tab.inTrash
    readonly property var selectedEntries: tab.selCount > 0 ? tab.entries.filter(e => tab.isSelected(e.path)) : []
    readonly property bool canPasteHere: writable && Ops.clipCount > 0 && !(Ops.clipMode === "cut" && Ops.clipPaths.every(p => p.slice(0, p.lastIndexOf("/")) === tab.path || (tab.path === "/" && p.lastIndexOf("/") === 0)))
    readonly property bool canQuickMedia: tab.selCount > 0 && !tab.inTrash && !tab.scattered && (MediaTools.canQuickImage(selectedEntries) || MediaTools.canQuickVideo(selectedEntries))
    readonly property var fabSpec: {
        if (tab.selCount >= 1 && tab.inTrash)
            return { id: "restore", role: "tertiary", icon: "undo", tip: tab.selCount > 1 ? "Put back " + tab.selCount + " items" : "Put back", keys: "" };
        if (tab.selCount === 0 && tab.inTrash && tab.count > 0)
            return { id: "emptytrash", role: "error", icon: "delete_sweep", tip: "Empty Trash", keys: "" };
        if (tab.selCount >= 1 && tab.canExtract())
            return { id: "extract", role: selecting ? "tertiary" : "primary", icon: "unarchive", tip: tab.selCount > 1 ? "Extract " + tab.selCount + " archives" : "Extract", keys: "" };
        if (canQuickMedia)
            return { id: "quickactions", role: selecting ? "tertiary" : "primary", icon: "auto_awesome", tip: "Quick Actions", keys: "" };
        if (selecting) {
            if (!tab.inTrash && Nearby.devices && Nearby.devices.length > 0)
                return { id: "share", role: "tertiary", icon: "send", tip: "Send to device…", keys: "" };
            if (tab.canCompress())
                return { id: "compress", role: "tertiary", icon: "folder_zip", tip: "Compress " + tab.selCount + " items", keys: "" };
            return { id: "info", role: "tertiary", icon: "info", tip: "Get Info", keys: "Ctrl I" };
        }
        if (tab.selCount === 0 && tab.filtering && !tab.deepActive && !tab.isVirtual)
            return { id: "deepsearch", role: "secondary", icon: "search", tip: "Search subfolders", keys: "Enter" };
        if (tab.selCount === 0 && tab.filtering && tab.deepActive)
            return { id: "clearsearch", role: "secondary", icon: "search_off", tip: "Clear search", keys: "Esc" };
        if (tab.selCount === 0 && canPasteHere)
            return { id: "paste", role: "secondary", icon: "content_paste", tip: Ops.clipCount === 1 ? "Paste" : "Paste " + Ops.clipCount + " items", keys: "Ctrl V" };
        if (writable)
            return { id: "newfolder", role: "primary", icon: "create_new_folder", tip: "New folder", keys: "⇧Ctrl N" };
        return { id: "newtab", role: "primary", icon: "add", tip: "New tab", keys: "Ctrl T" };
    }
    signal menu()
    signal layouts()
    signal preview()
    // Add to Favorites (shown while the selection is all folders)
    signal pin()
    // Contextual FAB actions + right-click M3E FabMenu toggle (top-right of FAB in this item's coordinates)
    signal fabAction(string id)
    signal fabMenuToggle(point at)
    readonly property bool allFolders: selecting && !tab.inTrash && tab.entries.every(e => e.dir || !tab.isSelected(e.path))
    // the More button (its top centre, in this item's coordinates)
    signal more(point at)
    // the Tags button: the tag card opens up out of it (same coordinates)
    signal tags(point at)

    // available width inside the content pane (minus 16 px external padding on each side);
    // 0 means unconstrained. Tightens spacing/labels when narrow so the detached FAB never clips.
    property real maxWidth: 0
    readonly property bool compact: maxWidth > 0 && maxWidth < (selecting ? 520 : 484)
    readonly property real _pad: compact ? 6 : 8

    readonly property real _pillWant: (selecting ? selRow.implicitWidth : row.implicitWidth) + _pad * 2
    // pill + 8 px ToolbarToFabGap + 56 px FAB
    implicitWidth: w.value + 8 + fab.implicitWidth
    implicitHeight: 64
    transformOrigin: Item.Bottom
    scale: maxWidth > 0 && implicitWidth > maxWidth ? maxWidth / implicitWidth : 1

    SpringValue {
        id: w
        target: bar._pillWant
        stiffness: 500
        ratio: 0.85
    }
    SpringValue {
        id: slide
        target: bar.tucked && !bar.menuOpen && !bar.fabMenuOpen && !bar.selecting ? 64 + 24 : 0
        stiffness: 380
        ratio: 0.8
    }
    SpringValue {
        id: rowScale
        target: bar.selecting ? 0.92 : 1
        stiffness: 800
        ratio: 0.6
        epsilon: 0.002
    }
    SpringValue {
        id: selScale
        target: bar.selecting ? 1 : 0.92
        stiffness: 800
        ratio: 0.6
        epsilon: 0.002
    }
    transform: Translate { y: slide.value }

    Elevation {
        anchors.fill: pill
        level: 2
        radius: pill.radius
    }
    Rectangle {
        id: pill
        x: 0
        y: 0
        width: w.value
        height: 64
        radius: height / 2
        color: bar.selecting ? Colors.primary_container : Colors.surface_container_high
        Behavior on color { ColorFade { speed: "default" } }
        clip: true
        // the pill takes clicks so they don't fall through to the files under it
        MouseArea { anchors.fill: parent }

        Row {
            id: row
            x: bar._pad
            anchors.verticalCenter: parent.verticalCenter
            spacing: bar.compact ? 2 : 4
            enabled: !bar.selecting
            opacity: bar.selecting ? 0 : 1
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            scale: rowScale.value

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: "arrow_back"
                enabled: bar.tab.back.length > 0
                onClicked: bar.tab.goBack()
                Tooltip { text: "Back"; keys: "Alt ←" }
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: "arrow_forward"
                enabled: bar.tab.forward.length > 0
                onClicked: bar.tab.goForward()
                Tooltip { text: "Forward"; keys: "Alt →" }
            }
            Item { width: bar.compact ? 4 : 8; height: 1 }
            // the view switcher: one connected button group (grid / list / gallery / the media layouts menu,
            // lit while one is on); the picked segment rounds fully and fills
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Repeater {
                    model: [
                        { v: "grid", icon: "grid_view", tip: "Grid view", keys: "Ctrl 1" },
                        { v: "list", icon: "view_list", tip: "List view", keys: "Ctrl 2" },
                        { v: "gallery", icon: "view_carousel", tip: "Gallery view", keys: "Ctrl 3" },
                        { v: "layouts", icon: "photo_library", tip: "Media layouts", keys: "Ctrl 4" }
                    ]
                    delegate: ConnectedButton {
                        required property var modelData
                        required property int index
                        anchors.verticalCenter: parent.verticalCenter
                        height: 40
                        implicitWidth: bar.compact ? 40 : 48
                        position: index === 0 ? "first" : index === 3 ? "last" : "middle"
                        icon: modelData.icon
                        iconSize: 24
                        showCheck: false
                        iconFilled: selected
                        selected: modelData.v === "layouts" ? ["pictures", "videos", "music", "manga"].indexOf(bar.tab.view) >= 0 || bar.layoutOpen
                                                            : bar.tab.view === modelData.v
                        onClicked: modelData.v === "layouts" ? bar.layouts() : bar.tab.setView(modelData.v)
                        Tooltip { text: modelData.tip; keys: modelData.keys }
                    }
                }
            }
            Item { width: bar.compact ? 4 : 8; height: 1 }
            // toolbar toggle icon buttons stay round with tonal fill when checked (docs/m3e/layout.md)
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: "sort"
                checkable: true
                checked: bar.menuOpen
                checkedRadius: height / 2
                color: checked ? Colors.secondary_container : "transparent"
                contentColor: checked ? Colors.on_secondary_container : Colors.on_surface_variant
                onClicked: bar.menu()
                Tooltip { text: "Sort & view" }
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: "right_panel_open"
                checkable: true
                checked: bar.previewOpen
                checkedRadius: height / 2
                color: checked ? Colors.secondary_container : "transparent"
                contentColor: !enabled ? Qt.alpha(Colors.on_surface, Motion.disabledContent)
                            : checked ? Colors.on_secondary_container : Colors.on_surface_variant
                enabled: bar.previewEnabled
                onClicked: bar.preview()
                Tooltip { text: bar.previewOpen ? "Hide preview" : "Show preview"; keys: "⇧Ctrl P" }
            }
        }

        // the selection bar (androidx FloatingToolbarTokens vibrant: primary_container / on_primary_container)
        Row {
            id: selRow
            x: bar._pad
            anchors.verticalCenter: parent.verticalCenter
            spacing: bar.compact ? 2 : 4
            enabled: bar.selecting
            opacity: bar.selecting ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            scale: selScale.value

            Sel {
                icon: "close"
                tip: "Clear selection"
                keys: "Esc"
                onClicked: bar.tab.collapse()
            }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: 4
                rightPadding: bar.compact ? 4 : 12
                spacing: 8
                Item {
                    anchors.verticalCenter: parent.verticalCenter
                    readonly property bool wide: bar.tab.selCount >= 100
                    width: wide ? Math.max(36, selDigits.implicitWidth + 18) : 36
                    height: wide ? 32 : 36
                    ShapeBadge {
                        anchors.fill: parent
                        visible: !parent.wide
                        shapeRest: "cookie9"
                        shapeActive: "cookie9"
                        calmRest: false
                        ownHover: false
                        color: Colors.primary
                    }
                    Rectangle {
                        anchors.fill: parent
                        visible: parent.wide
                        radius: height / 2
                        color: Colors.primary
                    }
                    RollingDigits {
                        id: selDigits
                        anchors.centerIn: parent
                        role: "titleSmall"
                        preset: "clock"
                        emphasized: true
                        color: Colors.on_primary
                        // keep the last count while the bar turns back
                        text: String(Math.max(2, bar.tab.selCount))
                    }
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !bar.compact
                    role: "titleMedium"
                    preset: "badge"
                    emphasized: true
                    color: Colors.on_primary_container
                    text: "selected"
                }
            }
            Sel {
                icon: "content_copy"
                tip: "Copy"
                keys: "Ctrl C"
                onClicked: bar.tab.copySelected(false)
            }
            Sel {
                icon: "content_cut"
                tip: "Cut"
                keys: "Ctrl X"
                visible: !bar.tab.inTrash
                onClicked: bar.tab.copySelected(true)
            }
            Sel {
                icon: bar.tab.inTrash ? "delete_forever" : "delete"
                tip: bar.tab.inTrash ? "Delete permanently" : "Move to trash"
                keys: "Del"
                onClicked: bar.tab.trashSelected()
            }
            Sel {
                icon: "bookmark_add"
                tip: "Pin"
                keys: "⇧Ctrl T"
                visible: bar.allFolders
                onClicked: bar.pin()
            }
            Sel {
                id: tagBtn
                icon: "label"
                tip: "Tags"
                visible: !bar.tab.inTrash
                onClicked: bar.tags(tagBtn.mapToItem(bar, tagBtn.width / 2, 0))
            }
            Sel {
                id: moreBtn
                icon: "more_vert"
                tip: "More"
                checkable: true
                checked: bar.moreOpen
                onClicked: bar.more(moreBtn.mapToItem(bar, moreBtn.width / 2, 0))
            }
        }
    }

    // Detached contextual FAB 8 px beside the floating toolbar (androidx HorizontalFloatingToolbarWithFabLayout).
    // Left-click runs the primary contextual action; right-click (or Quick Actions) toggles the upward M3E FabMenu.
    Fab {
        id: fab
        x: pill.width + 8
        anchors.verticalCenter: pill.verticalCenter
        size: "s"
        role: bar.fabSpec.role
        icon: bar.fabSpec.icon
        checked: bar.fabMenuOpen
        checkedIcon: "close"
        checkedRole: bar.fabSpec.role === "error" ? "error" : "primary"
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => {
            const topRight = Qt.point(fab.x + fab.width, fab.y);
            if (mouse && mouse.button === Qt.RightButton)
                bar.fabMenuToggle(topRight);
            else if (bar.fabMenuOpen || bar.fabSpec.id === "quickactions")
                bar.fabMenuToggle(topRight);
            else
                bar.fabAction(bar.fabSpec.id);
        }
        Tooltip {
            hovered: fab.hovered && !bar.fabMenuOpen
            text: bar.fabSpec.tip
            keys: bar.fabSpec.keys
        }
    }

    // an icon button on the vibrant bar (androidx FloatingToolbarTokens vibrant button roles)
    component Sel: IconButton {
        id: sel
        property string tip: ""
        property string keys: ""
        anchors.verticalCenter: parent.verticalCenter
        checkedRadius: height / 2
        color: checkable && checked ? Colors.surface_container : "transparent"
        contentColor: checkable && checked ? Colors.on_surface : Colors.on_primary_container
        Tooltip { text: sel.tip; keys: sel.keys }
    }
}
