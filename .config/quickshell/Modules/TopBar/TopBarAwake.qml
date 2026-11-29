pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Trailing Keep Awake segment (last in Quick Toggles connected ButtonGroup).
// Cycles 5/15/30/60 min, indefinite, off via IdleInhibit.advanceMode().
TopBarPill {
    id: pill

    segmentPosition: "last"
    icon: IdleInhibit.active ? "coffee" : "bedtime"
    iconFilled: true
    label: IdleInhibit.timed ? IdleInhibit.remainingText : ""
    labelEmphasized: IdleInhibit.active
    checked: IdleInhibit.active

    badge: true
    badgeSize: 24
    badgeShape: "circle"
    badgeActiveShape: "cookie9"
    badgeActive: IdleInhibit.active
    badgeColor: IdleInhibit.active ? Colors.tertiary : Colors.surface_container_highest
    badgeIconColor: IdleInhibit.active ? Colors.on_tertiary : Colors.on_surface_variant

    color: IdleInhibit.active ? Colors.tertiary_container : Colors.surface_container_high
    contentColor: IdleInhibit.active ? Colors.on_tertiary_container : Colors.on_surface

    suppressTipWhenChecked: false
    tip: IdleInhibit.active ? "Keep awake · On" : "Keep awake"
    onClicked: IdleInhibit.advanceMode()
}
