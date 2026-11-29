pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Trailing System Stats pill: rolling CPU · RAM readout + twin 4 px vertical pill meters.
// Right-click swaps memory percentage for gigabytes used; >=90% shifts into error_container.
TopBarPill {
    id: pill

    property var popup: null
    property bool memAbsolute: false
    readonly property bool critical: SystemStats.cpuPercent >= 90 || SystemStats.memPercent >= 90

    icon: "memory"
    label: Math.round(SystemStats.cpuPercent) + "% · "
        + (memAbsolute ? SystemStats.gb(SystemStats.memUsedKb) + " GB" : Math.round(SystemStats.memPercent) + "%")
    labelEmphasized: critical
    extraRight: 13
    tip: "System status · Right-click toggle GB"

    badge: true
    badgeShape: "circle"
    badgeActiveShape: "cookie9"
    badgeActive: critical
    badgeColor: checked ? Qt.alpha(Colors.on_primary, 0.22)
        : critical ? Colors.error
        : Colors.secondary_container
    badgeIconColor: checked ? Colors.on_primary
        : critical ? Colors.on_error
        : Colors.on_secondary_container

    checked: !!popup && popup.isOpen
    color: checked ? Colors.primary
        : critical ? Colors.error_container
        : Colors.surface_container_high
    contentColor: checked ? Colors.on_primary
        : critical ? Colors.on_error_container
        : Colors.on_surface

    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: mouse => {
        if (mouse.button === Qt.RightButton)
            memAbsolute = !memAbsolute;
        else if (popup)
            popup.toggle();
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: 11
        anchors.verticalCenter: parent.verticalCenter
        spacing: 3
        visible: pill.showLabel

        Rectangle {
            width: 4
            height: 18
            radius: Motion.shapeFull
            color: pill.checked ? Qt.alpha(Colors.on_primary, 0.28) : Colors.surface_container_highest
            SpringValue {
                id: cpuBar
                // whole pixels of the 18 px meter: a sub-pixel change each second ran this spring (and redrew the
                // whole bar) about half the time while idle, for a move nobody could see
                target: Math.round(18 * Math.max(0.18, Math.min(1, SystemStats.cpuPercent / 100))) / 18
                stiffness: 260
                ratio: 0.85
            }
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Math.max(4, parent.height * cpuBar.value)
                radius: Motion.shapeFull
                color: pill.checked ? Colors.on_primary
                    : SystemStats.cpuPercent >= 90 ? Colors.error
                    : Colors.primary
                Behavior on color { ColorFade {} }
            }
        }

        Rectangle {
            width: 4
            height: 18
            radius: Motion.shapeFull
            color: pill.checked ? Qt.alpha(Colors.on_primary, 0.28) : Colors.surface_container_highest
            SpringValue {
                id: memBar
                target: Math.round(18 * Math.max(0.18, Math.min(1, SystemStats.memPercent / 100))) / 18
                stiffness: 260
                ratio: 0.85
            }
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Math.max(4, parent.height * memBar.value)
                radius: Motion.shapeFull
                color: pill.checked ? Colors.on_primary
                    : SystemStats.memPercent >= 90 ? Colors.error
                    : Colors.tertiary
                Behavior on color { ColorFade {} }
            }
        }
    }
}
