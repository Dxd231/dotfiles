import QtQuick
import qs
import qs.Components
import qs.Services

// The M3E floating toolbar at the bottom of the content pane (docs/m3e.md "Floating toolbar"): a 64 px
// full-round pill, 8 px padding, icon buttons 4 px apart, groups a little further apart. Back/forward,
// the view switcher (a connected button group: grid / list / gallery / the media layouts menu), the sort menu and the preview pane. It slides away while the content scrolls down and comes back
// on the way up.
// With two or more items selected it turns into the selection bar: the vibrant colour (primary_container),
// close + the count, then copy, cut, trash, Add to Favorites (folders only) and the item menu. The width springs between the two layouts;
// both rows are pinned to the leading pad and the pill clips, so the growing pill reveals the new row.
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
    readonly property bool selecting: tab.selCount > 1
    signal menu()
    signal layouts()
    signal preview()
    // Add to Favorites (shown while the selection is all folders)
    signal pin()
    readonly property bool allFolders: selecting && !tab.inTrash && tab.entries.every(e => e.dir || !tab.isSelected(e.path))
    // the More button (its top centre, in this item's coordinates)
    signal more(point at)
    // the Tags button: the tag card opens up out of it (same coordinates)
    signal tags(point at)

    readonly property real _want: (selecting ? selRow.implicitWidth : row.implicitWidth) + 16
    implicitWidth: w.value
    implicitHeight: 64

    SpringValue {
        id: w
        target: bar._want
        stiffness: 500
        ratio: 0.85
    }
    SpringValue {
        id: slide
        target: bar.tucked && !bar.menuOpen && !bar.selecting ? 64 + 24 : 0
        stiffness: 380
        ratio: 0.8
    }
    transform: Translate { y: slide.value }

    Elevation {
        anchors.fill: pill
        level: 2
        radius: pill.radius
    }
    Rectangle {
        id: pill
        anchors.fill: parent
        radius: height / 2
        color: bar.selecting ? Colors.primary_container : Colors.surface_container
        Behavior on color { ColorFade { speed: "default" } }
        clip: true
        // the pill takes clicks so they don't fall through to the files under it
        MouseArea { anchors.fill: parent }

        Row {
            id: row
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            enabled: !bar.selecting
            opacity: bar.selecting ? 0 : 1
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            scale: bar.selecting ? 0.92 : 1
            Behavior on scale { Spring { speed: "fast" } }

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: "arrow_back"
                enabled: bar.tab.back.length > 0
                onClicked: bar.tab.goBack()
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: "arrow_forward"
                enabled: bar.tab.forward.length > 0
                onClicked: bar.tab.goForward()
            }
            Item { width: 8; height: 1 }
            // the view switcher: one connected button group (grid / list / gallery / the media layouts menu,
            // lit while one is on); the picked segment rounds fully and fills
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Repeater {
                    model: [
                        { v: "grid", icon: "grid_view" },
                        { v: "list", icon: "view_list" },
                        { v: "gallery", icon: "view_carousel" },
                        { v: "layouts", icon: "photo_library" }
                    ]
                    delegate: ConnectedButton {
                        required property var modelData
                        required property int index
                        anchors.verticalCenter: parent.verticalCenter
                        height: 40
                        implicitWidth: 48
                        position: index === 0 ? "first" : index === 3 ? "last" : "middle"
                        icon: modelData.icon
                        iconSize: 24
                        showCheck: false
                        iconFilled: selected
                        selected: modelData.v === "layouts" ? ["pictures", "videos", "music", "manga"].indexOf(bar.tab.view) >= 0 || bar.layoutOpen
                                                            : bar.tab.view === modelData.v
                        onClicked: modelData.v === "layouts" ? bar.layouts() : bar.tab.setView(modelData.v)
                    }
                }
            }
            Item { width: 8; height: 1 }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: "sort"
                checkable: true
                checked: bar.menuOpen
                onClicked: bar.menu()
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: "right_panel_open"
                checkable: true
                checked: bar.previewOpen
                enabled: bar.previewEnabled
                onClicked: bar.preview()
            }
        }

        // the selection bar
        Row {
            id: selRow
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4
            enabled: bar.selecting
            opacity: bar.selecting ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            scale: bar.selecting ? 1 : 0.92
            Behavior on scale { Spring { speed: "fast" } }

            Sel {
                icon: "close"
                onClicked: bar.tab.collapse()
            }
            Row {
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: 4
                rightPadding: 12
                RollingDigits {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleMedium"
                    color: Colors.on_primary_container
                    // keep the last count while the bar turns back
                    text: String(Math.max(2, bar.tab.selCount))
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleMedium"
                    color: Colors.on_primary_container
                    text: " selected"
                }
            }
            Sel {
                icon: "content_copy"
                onClicked: bar.tab.copySelected(false)
            }
            Sel {
                icon: "content_cut"
                visible: !bar.tab.inTrash
                onClicked: bar.tab.copySelected(true)
            }
            Sel {
                icon: bar.tab.inTrash ? "delete_forever" : "delete"
                onClicked: bar.tab.trashSelected()
            }
            Sel {
                icon: "bookmark_add"
                visible: bar.allFolders
                onClicked: bar.pin()
            }
            Sel {
                id: tagBtn
                icon: "label"
                visible: !bar.tab.inTrash
                onClicked: bar.tags(tagBtn.mapToItem(bar, tagBtn.width / 2, 0))
            }
            Sel {
                id: moreBtn
                icon: "more_vert"
                checkable: true
                checked: bar.moreOpen
                onClicked: bar.more(moreBtn.mapToItem(bar, moreBtn.width / 2, 0))
            }
        }
    }

    // an icon button on the vibrant bar
    component Sel: IconButton {
        anchors.verticalCenter: parent.verticalCenter
        contentColor: Colors.on_primary_container
    }
}
