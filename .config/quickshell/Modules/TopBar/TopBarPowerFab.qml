pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Detached M3 Expressive Toggle FAB for Power (46×46, matching floating island height):
// Plain rounded square (Motion.shapeLarge = 16 px) at rest, squeezes to shapeMedium (12 px) on press,
// and morphs to a full circle (height / 2) when PowerMenu is open (androidx ToggleFloatingActionButton).
// Shows a primary Badge dot when a kernel/system reboot is pending.
Item {
    id: fabWrap

    property var powerMenu: null
    property var quickActions: null
    readonly property bool isOpen: (!!powerMenu && powerMenu.menuVisible) || (!!quickActions && quickActions.expanded)

    implicitWidth: 46
    implicitHeight: 46
    width: 46
    height: 46

    Elevation {
        anchors.fill: btn
        radius: btn.radius
        level: btn.hovered ? 3 : 2
    }

    Clickable {
        id: btn
        anchors.fill: parent
        checkable: true
        checked: fabWrap.isOpen
        restRadius: Motion.shapeLarge
        pressedRadius: Motion.shapeMedium
        checkedRadius: height / 2
        color: checked ? Colors.error : Colors.error_container
        contentColor: checked ? Colors.on_error : Colors.on_error_container
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
                if (fabWrap.quickActions)
                    fabWrap.quickActions.toggle();
            } else if (fabWrap.powerMenu) {
                fabWrap.powerMenu.toggle();
            }
        }

        Tooltip {
            below: true
            hovered: btn.hovered && !btn.checked
            text: Power.rebootPending ? "Power · restart pending · right-click: quick actions" : "Power · right-click: quick actions"
        }

        Icon {
            id: glyph
            anchors.centerIn: parent
            size: fabWrap.isOpen ? 20 : 22
            name: "power_settings_new"
            filled: true
            color: btn.contentColor
            scale: iconSv.value
            SpringValue {
                id: iconSv
                target: btn.pressed ? 0.90 : btn.hovered ? 1.10 : 1.0
                stiffness: 800
                ratio: 0.6
                epsilon: 0.001
            }
        }

        Badge {
            x: glyph.x + glyph.width - 4
            y: glyph.y - 2
            color: Colors.primary
            transformOrigin: Item.Center
            scale: dotSv.value
            opacity: Math.max(0, Math.min(1, dotSv.value))
            visible: dotSv.value > 0.01
            SpringValue {
                id: dotSv
                target: Power.rebootPending ? 1 : 0
                stiffness: 800
                ratio: 0.6
            }
        }
    }
}
