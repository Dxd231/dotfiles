pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Detached M3 Expressive Toggle FAB for the App Launcher (56×56, androidx HorizontalFloatingToolbarWithFabLayout):
// Plain rounded square (Motion.shapeLarge = 16 px) at rest in primary_container / on_primary_container,
// squeezes to shapeMedium (12 px) on press, and morphs to a full circle in primary / on_primary when open.
Item {
    id: fabWrap

    property var launcher: null
    readonly property bool isOpen: !!launcher && launcher.isOpenLauncher
    readonly property bool hovered: btn.hovered

    implicitWidth: 56
    implicitHeight: 56
    width: 56
    height: 56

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
        color: checked ? Colors.primary : Colors.primary_container
        contentColor: checked ? Colors.on_primary : Colors.on_primary_container
        onHoveredChanged: {
            if (hovered && fabWrap.launcher && fabWrap.launcher.prewarm)
                fabWrap.launcher.prewarm()
        }
        onClicked: {
            UiCues.play(fabWrap.isOpen ? "dismiss" : "bloom")
            if (fabWrap.launcher)
                fabWrap.launcher.isOpenLauncher = !fabWrap.launcher.isOpenLauncher
            else
                Quickshell.execDetached(["qs", "ipc", "call", "launcher", "toggle"])
        }

        Tooltip {
            hovered: btn.hovered && !btn.checked
            text: "Launcher"
            keys: "Super+Space"
        }

        Icon {
            id: glyph
            anchors.centerIn: parent
            size: fabWrap.isOpen ? 20 : 24
            name: fabWrap.isOpen ? "close" : "apps"
            filled: true
            color: btn.contentColor
            scale: iconSv.value
            SpringValue {
                id: iconSv
                target: btn.pressed ? 0.90 : btn.hovered ? 1.08 : 1.0
                stiffness: 800
                ratio: 0.6
                epsilon: 0.001
            }
        }
    }
}
