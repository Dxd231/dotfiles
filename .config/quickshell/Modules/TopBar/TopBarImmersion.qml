pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Trailing Immersion segment (middle in Trackers connected ButtonGroup).
// Calm, encouraging M3E tonal shifts for live mpv/manga immersion and daily rhythm.
TopBarPill {
    id: pill

    property var popup: null
    readonly property bool live: (Immersion.liveOn && Immersion.liveCounted) || Immersion.kavitaNow
    readonly property bool inRhythm: Immersion.rhythmTier === "rhythm" || Immersion.rhythmTier === "overdrive"
    readonly property bool overdrive: Immersion.rhythmTier === "overdrive"

    segmentPosition: "middle"
    icon: overdrive ? "bolt"
        : inRhythm ? "check"
        : Immersion.kavitaNow ? "menu_book"
        : "live_tv"
    iconFilled: true
    label: Immersion.fmt(Immersion.todayMinutes)
    labelEmphasized: live || inRhythm
    tip: "Immersion"
    checked: !!popup && popup.isOpen

    badge: true
    badgeShape: "circle"
    badgeActiveShape: "cookie9"
    badgeActive: live || inRhythm
    badgeColor: checked ? Qt.alpha(Colors.on_primary, 0.22)
        : inRhythm ? Colors.secondary
        : live ? Colors.primary
        : Colors.secondary_container
    badgeIconColor: checked ? Colors.on_primary
        : inRhythm ? Colors.on_secondary
        : live ? Colors.on_primary
        : Colors.on_secondary_container

    color: checked ? Colors.primary
        : inRhythm ? Colors.secondary_container
        : live ? Colors.primary_container
        : Colors.surface_container_high
    contentColor: checked ? Colors.on_primary
        : inRhythm ? Colors.on_secondary_container
        : live ? Colors.on_primary_container
        : Colors.on_surface

    onHoveredChanged: if (hovered && popup) popup.prewarm()
    onClicked: if (popup) popup.toggle()
}
