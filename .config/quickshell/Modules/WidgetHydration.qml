pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services

// Desktop hydration widget — Android 16 M3E Expressive color-blocked card with a 140 px WavyRing hero,
// live glass counter, streak/reminder status, and inline +1 / -1 quick-log controls. Continuous motion
// gates strictly on `seen` (supplied by DesktopWidgets) so hidden widgets under tiled windows cost 0% CPU.
Item {
    id: root

    property bool seen: true

    readonly property bool isDue: Hydration.reminderDue
    readonly property color cardBg: Hydration.goalMet
        ? Colors.secondary_container
        : root.isDue ? Colors.tertiary_container : Colors.primary_container
    readonly property color cardFg: Hydration.goalMet
        ? Colors.on_secondary_container
        : root.isDue ? Colors.on_tertiary_container : Colors.on_primary_container
    readonly property color cardSubFg: Qt.alpha(cardFg, 0.78)
    readonly property color pillBg: Hydration.goalMet
        ? Colors.secondary
        : root.isDue ? Colors.tertiary : Colors.primary
    readonly property color pillFg: Hydration.goalMet
        ? Colors.on_secondary
        : root.isDue ? Colors.on_tertiary : Colors.on_primary

    readonly property string headlineText: {
        if (Hydration.overGoal)
            return "+" + (Hydration.todayCount - Hydration.todayGoal) + " over goal";
        if (Hydration.goalMet)
            return "Daily goal met";
        if (Hydration.todayCount === 0)
            return "Log first glass";
        if (Hydration.toGo === 1)
            return "1 glass to go";
        return Hydration.toGo + " glasses to go";
    }

    readonly property string metaText: {
        const parts = [];
        if (Hydration.streak > 0)
            parts.push(Hydration.streak + "d streak");
        if (Hydration.goalMet)
            parts.push("Goal " + Hydration.todayGoal);
        else if (!Hydration.reminderEnabled)
            parts.push("Reminders off");
        else if (Hydration.quiet)
            parts.push("Quiet mode");
        else if (Hydration.reminderDue)
            parts.push("Reminder due");
        else if (Hydration.nextReminderMin > 0)
            parts.push("Next in " + Hydration.nextReminderMin + "m");
        else
            parts.push("Every " + Hydration.reminderIntervalMin + "m");
        return parts.join(" · ");
    }

    // subtle 100 Hz spring pulse on the sculptural watermark whenever today's count changes
    SpringValue {
        id: popSpring
        target: 1
        stiffness: 420
        ratio: 0.62
        epsilon: 0.002
    }
    Connections {
        target: Hydration
        function onTodayCountChanged() {
            if (root.seen) {
                popSpring.jump(0.86);
                popSpring.target = 1;
            }
        }
    }

    Elevation {
        anchors.fill: plate
        radius: Motion.shapeExtraLargeIncreased
        level: 3
    }

    Rectangle {
        id: plate
        anchors.fill: parent
        radius: Motion.shapeExtraLargeIncreased
        color: root.cardBg
        clip: true
        Behavior on color { ColorFade {} }

        // Sculptural cookie9 / star4 watermark (lower-right, flat alpha, clear of rounded corner)
        MorphShape {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.rightMargin: 12
            anchors.bottomMargin: 12
            width: 112
            height: 112
            shape: Hydration.goalMet ? "star4" : "cookie9"
            fromShape: "cookie9"
            color: Qt.alpha(root.cardFg, 0.08)
            scale: popSpring.value
            transformOrigin: Item.Center
        }

        // ---- Left hero: 140 px WavyRing + oversized display counter ----
        Item {
            id: ringBox
            anchors.left: parent.left
            anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            width: 144
            height: 144

            WavyRing {
                anchors.fill: parent
                value: Hydration.progress
                waving: root.seen && (Hydration.todayCount > 0 || root.isDue)
                idleDrift: 1.0
                quicken: true
                pace: Hydration.todayCount / Math.max(1, Hydration.todayGoal)
                overdrive: Hydration.overGoal
                overValue: Hydration.overProgress
                overColor: Colors.tertiary
                activeColor: root.pillBg
                trackColor: Qt.alpha(root.cardFg, 0.16)
            }

            ColumnLayout {
                anchors.centerIn: parent
                spacing: 0

                RowLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 2

                    RollingDigits {
                        Layout.alignment: Qt.AlignBottom
                        role: "displaySmall"
                        preset: "hero"
                        active: Hydration.goalMet
                        color: root.cardFg
                        text: String(Hydration.todayCount)
                    }
                    StyledText {
                        Layout.alignment: Qt.AlignBottom
                        Layout.bottomMargin: 6
                        role: "titleSmall"
                        emphasized: true
                        color: root.cardSubFg
                        text: "/" + Hydration.todayGoal
                    }
                }

                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    role: "labelSmall"
                    emphasized: true
                    color: root.cardSubFg
                    text: Hydration.todayCount === 1 ? "glass" : "glasses"
                }
            }
        }

        // ---- Right column: eyebrow pill (clear of 52x52 top-right grip), status, +1/-1 dock ----
        ColumnLayout {
            anchors.left: ringBox.right
            anchors.leftMargin: 14
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.top: parent.top
            anchors.topMargin: 16
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 16
            spacing: 0

            // Top eyebrow pill (kept clear of top-right 52x52 DesktopCard drag grip)
            Rectangle {
                Layout.rightMargin: 40
                implicitHeight: 26
                implicitWidth: eyebrowRow.implicitWidth + 16
                radius: height / 2
                color: root.pillBg
                Behavior on color { ColorFade {} }

                Row {
                    id: eyebrowRow
                    anchors.centerIn: parent
                    spacing: 5
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 14
                        name: Hydration.overGoal
                            ? "bolt"
                            : Hydration.goalMet
                                ? "check"
                                : root.isDue ? "notifications" : "water_drop"
                        color: root.pillFg
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelMedium"
                        emphasized: true
                        preset: Hydration.overGoal ? "live" : "badge"
                        active: Hydration.goalMet
                        color: root.pillFg
                        text: Hydration.overGoal
                            ? "Overdrive"
                            : Hydration.goalMet
                                ? "Goal met"
                                : root.isDue ? "Drink" : "Hydration"
                    }
                }
            }

            Item { Layout.fillHeight: true }

            // Headline + compact streak/reminder metadata
            StyledText {
                Layout.fillWidth: true
                role: "titleMedium"
                emphasized: true
                color: root.cardFg
                elide: Text.ElideRight
                text: root.headlineText
            }

            StyledText {
                Layout.fillWidth: true
                Layout.topMargin: 2
                role: "labelMedium"
                color: root.cardSubFg
                elide: Text.ElideRight
                text: root.metaText
            }

            Item { Layout.fillHeight: true }

            // Inline tactile +1 / -1 quick-log dock
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    id: addPill
                    Layout.fillWidth: true
                    implicitHeight: 42
                    radius: addRadius.value
                    color: root.pillBg
                    Behavior on color { ColorFade {} }
                    scale: addScale.value

                    SpringValue {
                        id: addRadius
                        target: addMouse.pressed ? Motion.shapeMedium : 21
                        stiffness: 700
                        ratio: 0.68
                    }
                    SpringValue {
                        id: addScale
                        target: addMouse.pressed ? 0.95 : addMouse.containsMouse ? 1.02 : 1.0
                        stiffness: 700
                        ratio: 0.68
                    }

                    StateLayer {
                        tint: root.pillFg
                        hovered: addMouse.containsMouse
                        pressed: addMouse.pressed
                        radius: addPill.radius
                    }

                    MouseArea {
                        id: addMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            UiCues.play("tap");
                            Hydration.add(1);
                        }
                    }

                    Row {
                        anchors.centerIn: parent
                        spacing: 5
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 18
                            name: "add"
                            color: root.pillFg
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelLarge"
                            emphasized: true
                            color: root.pillFg
                            text: "Glass"
                        }
                    }
                }

                IconButton {
                    icon: "remove"
                    size: "s"
                    style: "tonal"
                    enabled: Hydration.todayCount > 0
                    onClicked: {
                        UiCues.play("tap");
                        Hydration.remove(1);
                    }
                    Tooltip { text: "Remove 1 glass" }
                }
            }
        }
    }
}
