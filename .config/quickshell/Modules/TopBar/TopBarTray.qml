pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.SystemTray
import Quickshell.Wayland
import Qt5Compat.GraphicalEffects
import qs
import qs.Components

// Rebuilt StatusNotifier tray for the Trailing Island:
// 36 px circular icon buttons (20 px icons, monochrome IME tinting, mandatory below: true tooltips)
// with M3E expressive standard menus (surface_container_low, tertiary_container checked state, 1 submenu level).
Item {
    id: tray

    required property var barWindow

    implicitHeight: 36
    height: 36
    SpringValue {
        id: trayW
        target: itemRepeater.count > 0 ? itemsRow.implicitWidth : 0
        stiffness: 380
        ratio: 0.8
    }
    implicitWidth: Math.max(0, trayW.value)
    width: implicitWidth
    opacity: itemRepeater.count > 0 ? 1 : 0
    scale: trayScale.value
    SpringValue {
        id: trayScale
        target: itemRepeater.count > 0 ? 1 : 0.85
        stiffness: 800
        ratio: 0.6
    }
    Behavior on opacity { Fade {} }
    visible: opacity > 0 || implicitWidth > 0.5
    clip: true

    Row {
        id: itemsRow
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        Repeater {
            id: itemRepeater
            model: SystemTray.items
            delegate: Clickable {
                id: trayBtn
                required property SystemTrayItem modelData
                required property int index

                Appear { delay: trayBtn.index * 36; lift: 4; frameSpring: true }

                readonly property bool menuOpen: menu.isOpen && menu.forItem === modelData
                readonly property bool tintIcon: {
                    // (null for a frame while an app's tray item goes away)
                    const id = modelData ? (modelData.id || modelData.icon || "").toLowerCase() : "";
                    return id.includes("fcitx") || id.includes("unikey");
                }

                width: 36
                height: 36
                restRadius: height / 2
                pressedRadius: Motion.shapeSmall
                checkable: true
                checked: menuOpen
                checkedRadius: Motion.shapeMedium
                color: checked ? Colors.secondary_container : Colors.surface_container_high
                contentColor: checked ? Colors.on_secondary_container : Colors.on_surface_variant
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton && modelData.hasMenu) {
                        if (menuOpen)
                            menu.close();
                        else
                            menu.openFor(modelData, trayBtn);
                    } else {
                        modelData.activate();
                    }
                }

                Image {
                    id: trayImg
                    anchors.centerIn: parent
                    width: 20
                    height: 20
                    sourceSize: Qt.size(20, 20)
                    source: trayBtn.modelData ? trayBtn.modelData.icon : ""
                    visible: !trayBtn.tintIcon
                }
                ColorOverlay {
                    anchors.fill: trayImg
                    source: trayImg
                    visible: trayBtn.tintIcon
                    color: Colors.primary
                }
                Tooltip {
                    below: true
                    hovered: trayBtn.hovered && !trayBtn.menuOpen
                    text: trayBtn.modelData ? trayBtn.modelData.tooltipTitle || trayBtn.modelData.title || trayBtn.modelData.id : ""
                }
            }
        }
    }

    // ---- M3E Expressive Context Menus ----
    TrayMenuPopup {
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
            anchor.rect.y = p.y + 6;
        }
        onIsOpenChanged: if (!isOpen) submenu.isOpen = false
    }

    TrayMenuPopup {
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

    component TrayMenuPopup: PopupWindow {
        id: popup
        property var menuHandle: null
        property Item target: null
        readonly property int shadowPad: 12
        property bool isOpen: false
        property int growFrom: Item.Top

        visible: isOpen || surface.opacity > 0
        color: "transparent"
        implicitWidth: 244 + shadowPad * 2
        implicitHeight: list.implicitHeight + 12 + shadowPad * 2

        QsMenuOpener {
            id: opener
            menu: popup.menuHandle
        }

        Elevation {
            anchors.fill: surface
            radius: surface.radius
            level: 3
            opacity: surface.opacity
            scale: surface.scale
            transformOrigin: popup.growFrom
        }
        Rectangle {
            id: surface
            anchors.fill: parent
            anchors.margins: popup.shadowPad
            radius: Motion.shapeLarge
            // Expressive standard menu container (androidx MenuTokens: surface_container_low)
            color: Colors.surface_container_low
            focus: popup.isOpen
            Keys.onEscapePressed: menu.close()
            transformOrigin: popup.growFrom
            SpringValue {
                id: scaleSv
                target: popup.isOpen ? 1 : 0.90
                stiffness: popup.isOpen ? 380 : 1000
                ratio: popup.isOpen ? 0.8 : 1.0
                epsilon: 0.002
            }
            opacity: popup.isOpen ? 1 : 0
            scale: scaleSv.value
            Behavior on opacity { Fade {} }

            Column {
                id: list
                x: 6
                y: 6
                width: parent.width - 12
                spacing: 2

                Repeater {
                    model: opener.children
                    delegate: TrayMenuEntry {
                        ownerPopup: popup
                        count: opener.children.values.length
                    }
                }
            }
        }
    }

    component TrayMenuEntry: Item {
        id: entry
        required property QsMenuEntry modelData
        required property int index
        required property var ownerPopup
        required property int count
        readonly property bool checkedEntry: modelData.buttonType !== QsMenuButtonType.None && modelData.checkState === Qt.Checked

        width: parent ? parent.width : 0
        height: modelData.isSeparator ? 8 : 42

        Appear {
            shown: entry.ownerPopup.isOpen
            delay: entry.index * 16
            lift: 6
            from: 0.96
            frameSpring: true
        }

        Clickable {
            id: rowBtn
            visible: !entry.modelData.isSeparator
            enabled: entry.modelData.enabled
            anchors.fill: parent
            restRadius: Motion.shapeExtraSmall
            pressedRadius: Motion.shapeSmall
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
                spacing: 10
                opacity: entry.modelData.enabled ? 1 : Motion.disabledContent

                Icon {
                    visible: entry.checkedEntry
                    name: "check"
                    size: 18
                    color: rowBtn.contentColor
                }
                Image {
                    visible: !entry.checkedEntry && entry.modelData.icon !== ""
                    source: entry.modelData.icon
                    sourceSize: Qt.size(18, 18)
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                }
                StyledText {
                    Layout.fillWidth: true
                    role: "bodyMedium"
                    color: rowBtn.contentColor
                    elide: Text.ElideRight
                    text: entry.modelData.text
                }
                Icon {
                    visible: entry.modelData.hasChildren
                    name: "arrow_right"
                    size: 18
                    color: Colors.on_surface_variant
                }
            }
        }
    }
}
