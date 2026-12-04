pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.SystemTray
import Qt5Compat.GraphicalEffects
import qs
import qs.Components

// Rebuilt StatusNotifier tray for the Trailing Island:
// 36 px circular icon buttons (20 px icons, monochrome IME tinting, mandatory below: true tooltips)
// paired with TopBarTrayMenu (Android 16 M3E MenuGroup stack with in-place submenu drill-down).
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

    TopBarTrayMenu {
        id: menu
        screen: tray.barWindow ? tray.barWindow.screen : null
    }
}
