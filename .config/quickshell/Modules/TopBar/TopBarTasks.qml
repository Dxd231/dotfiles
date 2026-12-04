pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Trailing Tasks segment (first in Trackers connected ButtonGroup).
// Shows single pending task name or "N left"; folds to a celebratory check icon when all done.
// Left: TaskPopup (prewarmed on hover) · Middle: openPending() · Right: quick tick / TaskQuickMenu.
TopBarPill {
    id: pill

    property var popup: null
    property var quickMenu: null

    readonly property var pending: Tasks.dueToday.filter(t => !Tasks.isDone(t, Tasks.todayKey))
    readonly property bool allDone: Tasks.dueCount > 0 && pending.length === 0
    readonly property string taskName: pending.length === 1 ? pending[0].name : ""

    segmentPosition: "first"
    icon: allDone ? "task_alt" : "checklist"
    iconFilled: true
    label: pending.length === 1 ? (taskName.length > 22 ? taskName.slice(0, 21) + "…" : taskName)
        : pending.length > 1 ? pending.length + " left" : ""
    labelEmphasized: pending.length > 0
    tip: allDone ? "All tasks done" : "Tasks"

    badge: true
    badgeShape: "circle"
    badgeActiveShape: "cookie9"
    badgeActive: allDone
    badgeColor: checked ? Qt.alpha(Colors.on_primary, 0.22)
        : allDone ? Colors.secondary
        : Colors.primary_container
    badgeIconColor: checked ? Colors.on_primary
        : allDone ? Colors.on_secondary
        : Colors.on_primary_container

    checked: !!popup && popup.isOpen
    color: checked ? Colors.primary
        : allDone ? Colors.secondary_container
        : Colors.surface_container_high
    contentColor: checked ? Colors.on_primary
        : allDone ? Colors.on_secondary_container
        : Colors.on_surface

    onHoveredChanged: if (hovered && popup) popup.prewarm()
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    onClicked: mouse => {
        if (mouse.button === Qt.RightButton) {
            if (Tasks.count === 1 && Tasks.dueCount === 1)
                Tasks.toggleDone(Tasks.active[0].id, Tasks.todayKey);
            else if (Tasks.count > 0 && quickMenu)
                quickMenu.toggle();
            else if (popup)
                popup.toggle();
        } else if (mouse.button === Qt.MiddleButton) {
            if (popup)
                popup.openPending();
        } else if (popup) {
            popup.toggle();
        }
    }

    Connections {
        target: Tasks
        function onFired() { ring.kick(); }
    }
    Wiggle {
        id: ring
        amplitude: 24
    }
    Binding {
        target: pill.glyphItem
        property: "rotation"
        value: ring.value
    }
}
