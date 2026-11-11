pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// Bar chip for the mining panel: a cards badge and "3/10", the cards mined today against the daily goal.
// The badge turns tertiary (a check) once the goal is met and races past it. While something is being
// watched or read and nothing has been mined for a while, the badge perks up, and until the first card
// of the day the badge morphs slowly through a few shapes. When Anki
// is closed the last known count stays, faded. A learning step that came due while the review overlay was closed
// (AnkiReview.learnNotice) adds a tertiary "⏰ 2" pill at the end until it is reviewed; a click then reviews.
BarChip {
    id: chip

    property var popup: null

    // immersing, and no card mined for a quarter of an hour
    readonly property bool nudge: ((Immersion.liveOn && Immersion.liveCounted) || Immersion.readingNow) && !Anki.goalMet && Anki.minutesSinceMined > 15
    // M3E emphasis is for attention: the count turns bold when the goal is met or a card is overdue to mine
    readonly property bool loud: Anki.goalMet || nudge
    readonly property real labelW: digitsView.implicitWidth + unit.implicitWidth + 12
    readonly property bool ready: AnkiReview.learnNotice
    readonly property real readyW: ready ? readyPill.width + 4 : 0

    checked: !!popup && popup.isOpen
    implicitWidth: Math.max(0, widthSpring.value)
    SpringValue {
        id: widthSpring
        target: 2 + badge.width + chip.labelW + chip.readyW + 4
        stiffness: 380
        ratio: 0.8
    }
    clip: true
    opacity: Anki.online || Anki.minedToday > 0 ? 1 : 0.6
    Behavior on opacity { Fade {} }
    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
    // left opens the panel (reviews when a learning step is waiting), middle goes straight to the review screen
    onClicked: mouse => {
        if (mouse.button === Qt.MiddleButton || chip.ready)
            Anki.review();
        else if (popup)
            popup.toggle();
    }

    GoalBadge {
        id: badge
        x: 1
        anchors.verticalCenter: parent.verticalCenter
        ring: false
        // nothing mined yet today
        nudging: Anki.fresh && Anki.minedToday === 0
        calmRest: true
        hovered: chip.hovered
        shapeRest: "cookie9"
        shapeActive: "star4"
        active: chip.checked || chip.nudge || chip.ready
        // past the goal shows by colour only: a spin that lasts the rest of the day kept the bar rendering every
        // frame (user, 2026-11-08)
        color: Anki.goalMet ? Colors.tertiary : badge.nudging ? Colors.tertiary_container : chip.checked ? Colors.primary : Colors.primary_container

        Icon {
            anchors.centerIn: parent
            size: 16
            name: Anki.overGoal ? "bolt" : Anki.goalMet ? "check" : "style"
            color: Anki.goalMet ? Colors.on_tertiary : badge.nudging ? Colors.on_tertiary_container : chip.checked ? Colors.on_primary : Colors.on_primary_container
        }
    }

    Item {
        x: 2 + badge.width
        anchors.verticalCenter: parent.verticalCenter
        width: chip.labelW
        height: 20
        clip: true

        Row {
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 1
            RollingDigits {
                id: digitsView
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                emphasized: chip.loud
                color: chip.contentColor
                text: String(Anki.minedToday)
            }
            StyledText {
                id: unit
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                emphasized: chip.loud
                color: chip.contentColor
                opacity: 0.7
                text: "/" + Anki.todayGoal
            }
        }
    }

    // learning steps waiting
    Rectangle {
        id: readyPill
        x: 2 + badge.width + chip.labelW
        anchors.verticalCenter: parent.verticalCenter
        width: readyRow.implicitWidth + 8 + 10
        height: 24
        radius: Motion.shapeFull
        color: Colors.tertiary
        opacity: chip.ready ? 1 : 0
        scale: readyScale.value
        Behavior on opacity { Fade {} }
        SpringValue {
            id: readyScale
            target: chip.ready ? 1 : 0.6
            stiffness: 800
            ratio: 0.6
        }
        Row {
            id: readyRow
            x: 8
            anchors.verticalCenter: parent.verticalCenter
            spacing: 2
            Icon {
                anchors.verticalCenter: parent.verticalCenter
                size: 14
                name: "alarm"
                color: Colors.on_tertiary
            }
            RollingDigits {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelMedium"
                color: Colors.on_tertiary
                text: String(Math.max(1, AnkiReview.learnDue))
            }
        }
    }
}
