pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Bar chip for the wellbeing panel: a badge in a ring that fills towards the next break, and today's
// screen time beside it when hovered, open or due. The ring turns tertiary once a break is due, and the badge goes quiet while
// reminders are off. Click opens the panel.
BarChip {
    id: chip

    property var popup: null

    readonly property bool due: Wellbeing.due !== "" || Wellbeing.breaking
    readonly property bool off: Wellbeing.quiet
    readonly property int mins: Math.floor(Wellbeing.todayTotal / 60)
    // same look as the immersion chip: bold digits, a light unit
    readonly property bool hours: mins >= 60
    readonly property string digits: hours ? Math.floor(mins / 60) + ":" + String(mins % 60).padStart(2, "0") : String(mins)

    // just the ring at rest; the time slides out on hover, while the panel is open, or when a break is due
    readonly property bool expanded: hovered || checked || due

    checked: !!popup && popup.isOpen
    implicitWidth: expanded ? 4 + 24 + 6 + label.implicitWidth + 12 : 32
    clip: true
    Behavior on implicitWidth { Spring {} }
    onClicked: if (popup) popup.toggle()

    WavyRing {
        id: ring
        x: 4
        anchors.verticalCenter: parent.verticalCenter
        width: 24
        height: 24
        thickness: 2.5
        amplitude: 0.8
        waves: 8
        gap: 24
        value: chip.off ? 0 : Wellbeing.progress
        activeColor: chip.due ? Colors.tertiary : Colors.primary
        trackColor: chip.checked ? Colors.secondary : Colors.surface_container_highest
        opacity: chip.off ? 0.5 : 1
        Behavior on opacity { Fade {} }
        Icon {
            anchors.centerIn: parent
            size: 12
            name: chip.off ? "bedtime" : "visibility"
            color: chip.due ? Colors.tertiary : chip.contentColor
        }
    }

    Row {
        id: label
        x: 4 + 24 + 6
        anchors.verticalCenter: parent.verticalCenter
        spacing: 1
        opacity: chip.expanded ? 1 : 0
        Behavior on opacity { Fade {} }
        RollingDigits {
            anchors.verticalCenter: parent.verticalCenter
            pixelSize: 14
            weight: Font.Bold
            color: chip.contentColor
            text: chip.digits
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            role: "labelLarge"
            color: chip.contentColor
            text: chip.hours ? "h" : "m"
        }
    }
}
