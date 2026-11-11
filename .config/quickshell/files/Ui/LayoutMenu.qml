import QtQuick
import qs
import qs.Components
import qs.Services

// The toolbar's layout menu: how this folder looks. Automatic follows what the folder is (Pictures and
// picture folders → picture rows, Videos → video frames, Music → album art, the manga roots and comic folders →
// covers with a Read button); the others pin one layout for this folder. A card that grows out of the floating
// toolbar like the view menu; a pick closes it, clicking anywhere else or Esc too.
Item {
    id: menu

    required property var tab
    property bool open: false
    property point anchorPoint: Qt.point(0, 0)
    property bool up: false
    property bool centered: false
    signal closed()

    visible: card.opacity > 0.01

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
        MouseArea { anchors.fill: parent }

        Column {
            id: col
            x: 8
            y: 8
            width: parent.width - 16
            spacing: 2

            Repeater {
                model: [
                    { key: "", label: "Automatic", icon: "auto_awesome" },
                    { key: "pictures", label: "Pictures", icon: "photo_library" },
                    { key: "videos", label: "Videos", icon: "movie" },
                    { key: "music", label: "Music", icon: "music_note" },
                    { key: "manga", label: "Manga covers", icon: "menu_book" }
                ]
                delegate: MenuItem {
                    required property var modelData
                    required property int index
                    readonly property bool active: menu.tab.chosenView === modelData.key
                    width: col.width
                    position: index === 0 ? "first" : index === 4 ? "last" : "middle"
                    text: modelData.label
                    // the layout it is (or would be) in Automatic, beside the first row
                    icon: active ? "check" : modelData.icon
                    iconColor: active ? Colors.primary : Colors.on_surface_variant
                    onClicked: {
                        menu.tab.setView(modelData.key);
                        menu.closed();
                    }
                }
            }
        }
    }
}
