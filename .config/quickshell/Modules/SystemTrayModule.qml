pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Wayland
import Qt5Compat.GraphicalEffects
import qs
import qs.Components

// Status notifier tray + M3 Expressive context menus (one submenu level).
Rectangle {
    id: tray

    required property var barWindow

    implicitHeight: 32
    // the pill opens as the first icon turns up and closes after the last one leaves, the icons springing
    // the width in between
    readonly property real _w: trayW.value
    SpringValue {
        id: trayW
        target: itemRepeater.count > 0 ? items.implicitWidth + 4 : 0
        stiffness: 380
        ratio: 0.8
    }
    implicitWidth: Math.max(0, _w)
    radius: Motion.shapeLarge
    color: Colors.surface_container_high
    opacity: itemRepeater.count > 0 ? 1 : 0
    scale: trayScale.value
    SpringValue {
        id: trayScale
        target: itemRepeater.count > 0 ? 1 : 0.8
        stiffness: 800
        ratio: 0.6
    }
    Behavior on opacity { Fade {} }
    visible: opacity > 0 || _w > 0.5
    clip: true

    Row {
        id: items
        anchors.centerIn: parent
        spacing: 0

        Repeater {
            id: itemRepeater
            model: SystemTray.items
            delegate: Clickable {
                id: trayItem
                required property SystemTrayItem modelData
                required property int index
                Appear { delay: trayItem.index * 40; lift: 4 }
                readonly property bool menuOpen: menu.isOpen && menu.forItem === modelData
                readonly property bool tintIcon: {
                    const id = (modelData.id || modelData.icon || "").toLowerCase();
                    return id.includes("fcitx") || id.includes("unikey");
                }

                width: 28
                height: 28
                pressedRadius: Motion.shapeSmall
                checkable: true
                checked: menuOpen
                checkedRadius: Motion.shapeSmall
                color: checked ? Colors.secondary_container : "transparent"
                scale: itemScale.value
                SpringValue {
                    id: itemScale
                    target: trayItem.pressed ? 0.88 : trayItem.hovered ? 1.12 : 1
                    stiffness: 800
                    ratio: 0.6
                }
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton && modelData.hasMenu) {
                        if (menuOpen)
                            menu.close();
                        else
                            menu.openFor(modelData, trayItem);
                    } else {
                        modelData.activate();
                    }
                }

                Image {
                    id: trayIcon
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    sourceSize: Qt.size(20, 20)
                    source: trayItem.modelData.icon
                    visible: !trayItem.tintIcon
                }
                // input-method icons ship monochrome; tint them to the theme
                ColorOverlay {
                    anchors.fill: trayIcon
                    source: trayIcon
                    visible: trayItem.tintIcon
                    color: Colors.primary
                }
            }
        }
    }

    // ---------------------------------------------------------------- menus
    MenuPopup {
        id: menu
        property SystemTrayItem forItem: null
        anchor.window: tray.barWindow
        menuHandle: forItem ? forItem.menu : null

        function openFor(item, anchorItem) {
            submenu.isOpen = false;
            forItem = item;
            target = anchorItem;
            anchor.updateAnchor();
            isOpen = true;
        }
        function close() {
            isOpen = false;
            submenu.isOpen = false;
        }
        anchor.onAnchoring: {
            if (!target)
                return;
            const p = target.mapToItem(null, target.width / 2, target.height);
            anchor.rect.x = p.x - implicitWidth / 2;
            anchor.rect.y = p.y + 4;
        }
        onIsOpenChanged: if (!isOpen) submenu.isOpen = false
    }

    MenuPopup {
        id: submenu
        growFrom: Item.TopLeft
        anchor.window: menu
        anchor.onAnchoring: {
            if (!target)
                return;
            const p = target.mapToItem(null, target.width, 0);
            anchor.rect.x = p.x - shadowPad + 4;
            anchor.rect.y = p.y - shadowPad - 4;
        }
    }

    // full-screen catcher so clicking anywhere else dismisses the menus
    PanelWindow {
        visible: menu.isOpen
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell:tray_menu_dismiss"
        exclusiveZone: -1
        color: "transparent"
        anchors { top: true; bottom: true; left: true; right: true }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onClicked: menu.close()
        }
    }

    component MenuPopup: PopupWindow {
        id: popup
        property var menuHandle: null
        property Item target: null
        readonly property int shadowPad: 12
        property bool isOpen: false
        property int growFrom: Item.Top

        // stays mapped while the exit plays
        visible: isOpen || surface.opacity > 0
        color: "transparent"
        implicitWidth: 240 + shadowPad * 2
        implicitHeight: list.implicitHeight + 8 + shadowPad * 2

        QsMenuOpener {
            id: opener
            menu: popup.menuHandle
        }

        Elevation {
            anchors.fill: surface
            radius: surface.radius
            level: 2
            opacity: surface.opacity
            scale: surface.scale
            transformOrigin: popup.growFrom
        }
        Rectangle {
            id: surface
            anchors.fill: parent
            anchors.margins: popup.shadowPad
            radius: Motion.shapeLarge
            color: Colors.surface_container_low
            focus: popup.isOpen
            Keys.onEscapePressed: menu.close()
            transformOrigin: popup.growFrom
            opacity: 0
            scale: 0.9

            states: State {
                name: "open"
                when: popup.isOpen
                PropertyChanges { surface.opacity: 1; surface.scale: 1 }
            }
            transitions: [
                Transition {
                    to: "open"
                    Spring { property: "scale"; speed: "default" }
                    Fade { property: "opacity"; speed: "default" }
                },
                Transition {
                    from: "open"
                    NumberAnimation { property: "scale"; duration: Motion.short4; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.emphasizedAccelerate }
                    NumberAnimation { property: "opacity"; duration: Motion.short3; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.standardAccelerate }
                }
            ]

            Column {
                id: list
                x: 4
                y: 4
                width: parent.width - 8
                spacing: 0

                Repeater {
                    model: opener.children
                    delegate: MenuEntry {
                        ownerPopup: popup
                        count: opener.children.values.length
                    }
                }
            }
        }
    }

    component MenuEntry: Item {
        id: entry
        required property QsMenuEntry modelData
        required property int index
        required property var ownerPopup
        required property int count
        readonly property bool checkedEntry: modelData.buttonType !== QsMenuButtonType.None && modelData.checkState === Qt.Checked

        width: parent ? parent.width : 0
        // separators become an M3 Expressive group gap rather than a rule
        height: modelData.isSeparator ? 8 : 44

        Appear {
            shown: entry.ownerPopup.isOpen
            delay: entry.index * 18
            lift: 6
            from: 0.96
        }

        Clickable {
            id: row
            visible: !entry.modelData.isSeparator
            enabled: entry.modelData.enabled
            anchors.fill: parent
            // segmented-menu item shape: 4px, with 12px outer corners on the first/last item
            restRadius: Motion.shapeExtraSmall
            topLeftRadius: entry.index === 0 ? Motion.shapeMedium : radius
            topRightRadius: entry.index === 0 ? Motion.shapeMedium : radius
            bottomLeftRadius: entry.index === entry.count - 1 ? Motion.shapeMedium : radius
            bottomRightRadius: entry.index === entry.count - 1 ? Motion.shapeMedium : radius
            color: entry.checkedEntry ? Colors.tertiary_container : "transparent"
            contentColor: entry.checkedEntry ? Colors.on_tertiary_container : Colors.on_surface
            onClicked: {
                if (entry.modelData.hasChildren) {
                    submenu.menuHandle = entry.modelData;
                    submenu.target = entry;
                    submenu.anchor.updateAnchor();
                    submenu.isOpen = true;
                } else {
                    entry.modelData.triggered();
                    menu.close();
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 12
                opacity: entry.modelData.enabled ? 1 : Motion.disabledContent

                Icon {
                    visible: entry.checkedEntry
                    name: "check"
                    size: 20
                    color: row.contentColor
                }
                Image {
                    visible: !entry.checkedEntry && entry.modelData.icon !== ""
                    source: entry.modelData.icon
                    sourceSize: Qt.size(20, 20)
                    Layout.preferredWidth: 20
                    Layout.preferredHeight: 20
                }
                StyledText {
                    Layout.fillWidth: true
                    role: "bodyLarge"
                    color: row.contentColor
                    elide: Text.ElideRight
                    text: entry.modelData.text
                }
                Icon {
                    visible: entry.modelData.hasChildren
                    name: "arrow_right"
                    size: 20
                    color: Colors.on_surface_variant
                }
            }
        }
    }
}
