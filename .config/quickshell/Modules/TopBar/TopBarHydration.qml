pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Hydration segment in the Trailing Trackers connected ButtonGroup.
// Shows today's glasses/goal; switches to tertiary_container when a reminder is due, secondary_container when goal met.
// Left: toggle HydrationPopup (prewarms on hover) · Right: instant +1 glass · Middle: undo last glass.
TopBarPill {
    id: pill

    property var popup: null
    readonly property bool due: Hydration.reminderDue && !Hydration.goalMet

    segmentPosition: "middle"
    icon: "water_drop"
    iconFilled: true
    label: Hydration.todayCount + "/" + Hydration.todayGoal
    labelEmphasized: due || Hydration.goalMet
    tip: due ? "Time to drink" : "Hydration"
    checked: !!popup && popup.isOpen

    badge: true
    badgeShape: "circle"
    badgeActiveShape: "cookie9"
    badgeActive: due || Hydration.goalMet
    badgeColor: checked ? Qt.alpha(Colors.on_primary, 0.22)
        : due ? Qt.alpha(Colors.on_tertiary_container, 0.16)
        : Hydration.goalMet ? Colors.secondary
        : Colors.primary_container
    badgeIconColor: checked ? Colors.on_primary
        : due ? Colors.on_tertiary_container
        : Hydration.goalMet ? Colors.on_secondary
        : Colors.on_primary_container

    color: checked ? Colors.primary
        : due ? Colors.tertiary_container
        : Hydration.goalMet ? Colors.secondary_container
        : Colors.surface_container_high
    contentColor: checked ? Colors.on_primary
        : due ? Colors.on_tertiary_container
        : Hydration.goalMet ? Colors.on_secondary_container
        : Colors.on_surface

    onHoveredChanged: if (hovered && popup) popup.prewarm()
    acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
    onClicked: mouse => {
        if (mouse.button === Qt.RightButton) {
            Hydration.add(1);
            ring.kick();
        } else if (mouse.button === Qt.MiddleButton) {
            Hydration.undo();
        } else if (popup) {
            popup.toggle();
        }
    }

    Connections {
        target: Hydration
        function onReminderFired() { ring.kick(); }
    }

    Wiggle {
        id: ring
        amplitude: 22
    }

    Binding {
        target: pill.glyphItem
        property: "rotation"
        value: ring.value
    }
}
