pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Trailing Anki segment (last in Trackers connected ButtonGroup).
// Shows mined/goal; switches to tertiary_container "N due" when a learning step is waiting.
TopBarPill {
    id: pill

    property var popup: null
    readonly property bool due: AnkiReview.learnNotice

    segmentPosition: "last"
    icon: "style"
    iconFilled: true
    label: due ? Math.max(1, AnkiReview.learnDue) + " due" : Anki.minedToday + "/" + Anki.todayGoal
    labelEmphasized: due || Anki.goalMet
    tip: due ? "Anki review due" : "Anki"
    checked: !!popup && popup.isOpen

    badge: true
    badgeShape: "circle"
    badgeActiveShape: "cookie9"
    badgeActive: due || Anki.goalMet
    badgeColor: checked ? Qt.alpha(Colors.on_primary, 0.22)
        : due ? Qt.alpha(Colors.on_tertiary_container, 0.16)
        : Anki.goalMet ? Colors.secondary
        : Colors.primary_container
    badgeIconColor: checked ? Colors.on_primary
        : due ? Colors.on_tertiary_container
        : Anki.goalMet ? Colors.on_secondary
        : Colors.on_primary_container

    color: checked ? Colors.primary
        : due ? Colors.tertiary_container
        : Anki.goalMet ? Colors.secondary_container
        : Colors.surface_container_high
    contentColor: checked ? Colors.on_primary
        : due ? Colors.on_tertiary_container
        : Anki.goalMet ? Colors.on_secondary_container
        : Colors.on_surface

    onClicked: {
        if (due)
            Anki.review();
        else if (popup)
            popup.toggle();
    }
}
