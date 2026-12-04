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

    color: IdleInhibit.active ? Colors.primary_container : Colors.surface_container_high
    contentColor: IdleInhibit.active ? Colors.on_primary_container : Colors.on_surface

    suppressTipWhenChecked: false
    tip: IdleInhibit.active ? "Keep awake on" : "Keep awake"
    onClicked: IdleInhibit.advanceMode()
}
