import QtQuick
import qs
import qs.Components
import qs.Services

// The toolbar's view menu: sort key and order as one connected group, then the show-hidden and
// folders-first toggles. A card that grows out of the floating toolbar; clicking anywhere else or Esc closes it.
Item {
    id: menu

    property bool open: false
    // the card's corner at this point (this item's coordinates): its top edge, or its bottom edge with `up`
    property point anchorPoint: Qt.point(0, 0)
    property bool up: false
    // centre the card on anchorPoint.x instead of ending there
    property bool centered: false
    signal closed()

    visible: card.opacity > 0.01

    // outside clicks close it and go no further
    MouseArea {
        anchors.fill: parent
        enabled: menu.open
        acceptedButtons: Qt.AllButtons
        onPressed: menu.closed()
    }

    Rectangle {
        id: card
        x: Math.max(8, Math.min(menu.width - width - 8, menu.centered ? menu.anchorPoint.x - width / 2 : menu.anchorPoint.x - width))
        y: menu.up ? menu.anchorPoint.y - height : menu.anchorPoint.y
        width: 264
        height: col.implicitHeight + 16
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container
        transformOrigin: menu.up ? Item.Bottom : Item.TopRight
        opacity: menu.open ? 1 : 0
        scale: sc.value
        Behavior on opacity { Fade {} }
        SpringValue {
            id: sc
            target: menu.open ? 1 : 0.9
            stiffness: 800
            ratio: 0.75
            epsilon: 0.001
        }
        // the card itself swallows clicks between its rows
        MouseArea { anchors.fill: parent }

        Column {
            id: col
            x: 8
            y: 8
            width: parent.width - 16
            spacing: 2

            Repeater {
                model: [
                    { key: "name", label: "Name" },
                    { key: "mtime", label: "Date modified" },
                    { key: "size", label: "Size" },
                    { key: "kind", label: "Kind" }
                ]
                delegate: Check {
                    required property var modelData
                    required property int index
                    width: col.width
                    position: index === 0 ? "first" : "middle"
                    text: modelData.label
                    active: Places.prefs.sort === modelData.key
                    onClicked: Places.set("sort", modelData.key)
                }
            }
            Check {
                width: col.width
                position: "last"
                text: "Descending"
                active: Places.prefs.desc
                onClicked: Places.set("desc", !Places.prefs.desc)
            }
            Item { width: 1; height: 6 }
            Check {
                width: col.width
                position: "first"
                text: "Show hidden files"
                key: "Ctrl H"
                active: Places.prefs.hidden
                onClicked: Places.set("hidden", !Places.prefs.hidden)
            }
            Check {
                width: col.width
                position: "last"
                text: "Folders first"
                active: Places.prefs.foldersFirst
                onClicked: Places.set("foldersFirst", !Places.prefs.foldersFirst)
            }
        }
    }

    // a menu row whose check shows when it is on (an invisible check keeps the labels lined up)
    component Check: MenuItem {
        property bool active: false
        icon: "check"
        iconColor: active ? Colors.primary : "transparent"
        Behavior on iconColor { ColorFade {} }
    }
}
