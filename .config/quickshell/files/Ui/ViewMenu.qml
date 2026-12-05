import QtQuick
import qs
import qs.Components
import qs.Services

// The toolbar's view menu: sort key and order as one menu group, then the show-hidden and folders-first
// toggles as a second; chosen rows are `selected` (tertiary container + check). It grows out of the floating toolbar; clicking anywhere else or Esc closes it.
Item {
    id: menu

    property bool open: false
    // the card's corner at this point (this item's coordinates): its top edge, or its bottom edge with `up`
    property point anchorPoint: Qt.point(0, 0)
    property bool up: false
    // centre the card on anchorPoint.x instead of ending there
    property bool centered: false
    property bool inVault: false
    signal closed()
    signal helpRequested()
    signal vaultIdleSelected(string value)

    visible: card.opacity > 0.01

    // outside clicks close it and go no further
    MouseArea {
        anchors.fill: parent
        enabled: menu.open
        acceptedButtons: Qt.AllButtons
        onPressed: menu.closed()
    }

    // an androidx expressive menu: groups 2 px apart, each its own surface (MenuGroup); no card around them
    Item {
        id: card
        x: Math.max(8, Math.min(menu.width - width - 8, menu.centered ? menu.anchorPoint.x - width / 2 : menu.anchorPoint.x - width))
        y: menu.up ? menu.anchorPoint.y - height : menu.anchorPoint.y
        width: 264
        height: col.implicitHeight
        transformOrigin: menu.up ? Item.Bottom : Item.TopRight
        opacity: menu.open ? 1 : 0
        scale: sc.value
        Behavior on opacity { Fade {} }
        SpringValue {
            id: sc
            target: menu.open ? 1 : 0.9
            stiffness: 800
            ratio: 0.6
            epsilon: 0.001
        }
        // the card itself swallows clicks between its rows
        MouseArea { anchors.fill: parent }

        Column {
            id: col
            width: parent.width
            spacing: 2

            MenuGroup {
                width: col.width
                position: "first"
                Repeater {
                    model: [
                        { key: "name", label: "Name" },
                        { key: "mtime", label: "Date modified" },
                        { key: "size", label: "Size" },
                        { key: "kind", label: "Kind" }
                    ]
                    delegate: MenuItem {
                        required property var modelData
                        required property int index
                        x: 4
                        width: parent.width - 8
                        grouped: true
                        position: index === 0 ? "first" : "middle"
                        text: modelData.label
                        selected: Places.prefs.sort === modelData.key
                        onClicked: Places.set("sort", modelData.key)
                    }
                }
                MenuItem {
                    x: 4
                    width: parent.width - 8
                    grouped: true
                    position: "last"
                    text: "Descending"
                    selected: Places.prefs.desc
                    onClicked: Places.set("desc", !Places.prefs.desc)
                }
            }
            MenuGroup {
                width: col.width
                position: "middle"
                MenuItem {
                    x: 4
                    width: parent.width - 8
                    grouped: true
                    position: "first"
                    text: "Show hidden files"
                    key: "Ctrl H"
                    selected: Places.prefs.hidden
                    onClicked: Places.set("hidden", !Places.prefs.hidden)
                }
                MenuItem {
                    x: 4
                    width: parent.width - 8
                    grouped: true
                    position: "last"
                    text: "Folders first"
                    selected: Places.prefs.foldersFirst
                    onClicked: Places.set("foldersFirst", !Places.prefs.foldersFirst)
                }
            }
            MenuGroup {
                readonly property bool showVault: menu.inVault && Vault.state !== "missing" && Vault.state !== "none"
                visible: showVault
                width: col.width
                position: "middle"
                Repeater {
                    model: [
                        { value: "5m", label: "Auto-lock: 5 min" },
                        { value: "15m", label: "Auto-lock: 15 min" },
                        { value: "1h", label: "Auto-lock: 1 hour" },
                        { value: "", label: "Auto-lock: Never" }
                    ]
                    delegate: MenuItem {
                        required property var modelData
                        required property int index
                        x: 4
                        width: parent.width - 8
                        grouped: true
                        position: index === 0 ? "first" : index === 3 ? "last" : "middle"
                        icon: index === 0 ? "timer" : ""
                        text: modelData.label
                        selected: Vault.idle === modelData.value
                        onClicked: menu.vaultIdleSelected(modelData.value)
                    }
                }
            }
            MenuGroup {
                width: col.width
                position: "last"
                MenuItem {
                    x: 4
                    width: parent.width - 8
                    grouped: true
                    position: "only"
                    icon: "keyboard"
                    text: "Keyboard shortcuts"
                    key: "?"
                    onClicked: {
                        menu.closed();
                        menu.helpRequested();
                    }
                }
            }
        }
    }
}
