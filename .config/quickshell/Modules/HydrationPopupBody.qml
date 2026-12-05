pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services

// Inner two-page (Today <-> Stats shared-axis spring) layout for the Hydration tracker popup.
ColumnLayout {
    id: body

    property bool isOpen: false
    property int stage: 0
    property string page: "today" // "today" | "stats"
    property string pickedDay: ""
    property string _lastPickedDay: ""
    onPickedDayChanged: if (pickedDay !== "") _lastPickedDay = pickedDay

    readonly property string editDay: pickedDay !== "" ? pickedDay : _lastPickedDay
    readonly property int editCount: {
        Hydration.days;
        return editDay !== "" ? Hydration.countOn(editDay) : 0;
    }
    readonly property int editGoal: {
        Hydration.goal;
        DayMarks.marks;
        return editDay !== "" ? Hydration.goalOn(editDay) : Hydration.goal;
    }
    readonly property bool editMet: editDay !== "" && editCount >= editGoal

    spacing: 12

    readonly property var dayCache: {
        Hydration.days;
        Hydration.goal;
        DayMarks.marks;
        Hydration.lastGoalDay;
        return ({});
    }
    function dayInfo(key) {
        const cache = dayCache;
        return cache[key] || (cache[key] = Hydration.dayInfo(key));
    }
    readonly property int weekMaxCount: {
        let m = Math.max(1, Hydration.goal);
        const list = Hydration.weekDays || [];
        for (let i = 0; i < list.length; i++)
            if (list[i].count > m)
                m = list[i].count;
        return m;
    }

    readonly property bool isDue: Hydration.reminderDue
    readonly property color heroBg: Hydration.goalMet
        ? Colors.secondary_container
        : body.isDue ? Colors.tertiary_container : Colors.primary_container
    readonly property color heroFg: Hydration.goalMet
        ? Colors.on_secondary_container
        : body.isDue ? Colors.on_tertiary_container : Colors.on_primary_container
    readonly property color heroSubFg: Qt.alpha(heroFg, 0.80)
    readonly property color heroPillBg: Hydration.goalMet
        ? Colors.secondary
        : body.isDue ? Colors.tertiary : Colors.primary
    readonly property color heroPillFg: Hydration.goalMet
        ? Colors.on_secondary
        : body.isDue ? Colors.on_tertiary : Colors.on_primary

    readonly property string headerSub: {
        if (Hydration.goalMet)
            return "Daily goal reached";
        if (!Hydration.reminderEnabled)
            return "Reminders off";
        if (Hydration.quiet)
            return "Quiet mode";
        if (Hydration.reminderDue)
            return "Time for a glass";
        if (Hydration.nextReminderMin > 0)
            return "Next in " + Hydration.nextReminderMin + "m";
        return "Every " + Hydration.reminderIntervalMin + "m";
    }

    readonly property string heroCaption: {
        if (Hydration.overGoal)
            return "+" + (Hydration.todayCount - Hydration.todayGoal) + " over goal";
        if (Hydration.goalMet)
            return "Goal met";
        if (Hydration.todayCount === 0)
            return "Log your first glass";
        if (Hydration.toGo === 1)
            return "1 glass to go";
        return Hydration.toGo + " glasses to go";
    }

    // ---- header: icon badge + title + Today | Stats connected switcher ----
    RowLayout {
        Layout.fillWidth: true
        spacing: 10

        ShapeBadge {
            width: 36
            height: 36
            shapeRest: "cookie9"
            shapeActive: "star4"
            active: Hydration.goalMet
            spinning: false
            color: Hydration.goalMet
                ? Colors.secondary_container
                : body.isDue ? Colors.tertiary_container : Colors.primary_container

            Icon {
                anchors.centerIn: parent
                size: 18
                name: "water_drop"
                color: Hydration.goalMet
                    ? Colors.on_secondary_container
                    : body.isDue ? Colors.on_tertiary_container : Colors.on_primary_container
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            spacing: 0

            StyledText {
                Layout.fillWidth: true
                role: "titleMedium"
                emphasized: true
                color: Colors.on_surface
                text: "Hydration"
            }
            StyledText {
                Layout.fillWidth: true
                role: "labelMedium"
                color: body.isDue ? Colors.tertiary : Colors.on_surface_variant
                text: body.headerSub
            }
        }

        // M3E connected 2-segment page switcher (100 Hz spring corners + ButtonGroup press physics)
        ButtonGroup {
            spacing: 2
            expandedRatio: 0.08
            minCompressRatio: 0.90

            Clickable {
                id: todayTab
                checkable: true
                checked: body.page === "today"
                implicitHeight: 34
                implicitWidth: todayTabRow.implicitWidth + 18
                color: checked ? Colors.secondary_container : Colors.surface_container_high
                contentColor: checked ? Colors.on_secondary_container : Colors.on_surface_variant
                SpringValue {
                    id: todayTabOuter
                    target: todayTab.pressed ? Motion.shapeSmall : 17
                    stiffness: 800; ratio: 0.6; epsilon: 0.05
                    instant: !body.isOpen
                }
                SpringValue {
                    id: todayTabInner
                    target: todayTab.pressed ? Motion.shapeExtraSmall : (todayTab.checked ? 17 : Motion.shapeSmall)
                    stiffness: 800; ratio: 0.6; epsilon: 0.05
                    instant: !body.isOpen
                }
                topLeftRadius: todayTabOuter.value
                bottomLeftRadius: todayTabOuter.value
                topRightRadius: todayTabInner.value
                bottomRightRadius: todayTabInner.value
                onClicked: {
                    UiCues.play("tap");
                    body.page = "today";
                }

                Row {
                    id: todayTabRow
                    anchors.centerIn: parent
                    spacing: 5
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 15
                        name: "today"
                        color: todayTab.contentColor
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        emphasized: true
                        color: todayTab.contentColor
                        text: "Today"
                    }
                }
            }

            Clickable {
                id: statsTab
                checkable: true
                checked: body.page === "stats"
                implicitHeight: 34
                implicitWidth: statsTabRow.implicitWidth + 18
                color: checked ? Colors.secondary_container : Colors.surface_container_high
                contentColor: checked ? Colors.on_secondary_container : Colors.on_surface_variant
                SpringValue {
                    id: statsTabInner
                    target: statsTab.pressed ? Motion.shapeExtraSmall : (statsTab.checked ? 17 : Motion.shapeSmall)
                    stiffness: 800; ratio: 0.6; epsilon: 0.05
                    instant: !body.isOpen
                }
                SpringValue {
                    id: statsTabOuter
                    target: statsTab.pressed ? Motion.shapeSmall : 17
                    stiffness: 800; ratio: 0.6; epsilon: 0.05
                    instant: !body.isOpen
                }
                topLeftRadius: statsTabInner.value
                bottomLeftRadius: statsTabInner.value
                topRightRadius: statsTabOuter.value
                bottomRightRadius: statsTabOuter.value
                onClicked: {
                    UiCues.play("tap");
                    body.page = "stats";
                }

                Row {
                    id: statsTabRow
                    anchors.centerIn: parent
                    spacing: 5
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 15
                        name: "trending_up"
                        color: statsTab.contentColor
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        emphasized: true
                        color: statsTab.contentColor
                        text: "Stats"
                    }
                }
            }
        }
    }

    // ---- shared-axis page deck (Today <-> Stats) ----
    Item {
        id: pageDeck
        Layout.fillWidth: true
        implicitHeight: deckHeight.value
        clip: true

        SpringValue {
            id: pageSlide
            target: body.page === "stats" ? 1 : 0
            instant: !body.isOpen
            stiffness: 460
            ratio: 0.86
            epsilon: 0.002
        }
        SpringValue {
            id: deckHeight
            target: body.page === "stats" ? statsPage.implicitHeight : todayPage.implicitHeight
            instant: !body.isOpen
            stiffness: 460
            ratio: 0.90
            epsilon: 0.5
        }

        // ==== TODAY PAGE ====
        ColumnLayout {
            id: todayPage
            width: pageDeck.width
            x: -pageSlide.value * 32
            opacity: Math.max(0, 1 - pageSlide.value * 1.4)
            scale: 1 - 0.03 * pageSlide.value
            visible: pageSlide.value < 0.99
            enabled: body.page === "today"
            spacing: 12

            // ---- hero hydration ring card (click to open Stats) ----
            Rectangle {
                id: heroCard
                Layout.fillWidth: true
                implicitHeight: 224
                radius: heroCorner.value
                color: body.heroBg
                Behavior on color { ColorFade {} }

                SpringValue {
                    id: ringSpring
                    target: body.stage >= 1 ? 1 : 0
                    stiffness: 380
                    ratio: 0.8
                    epsilon: 0.002
                }
                SpringValue {
                    id: heroCorner
                    target: heroMouse.pressed
                        ? Motion.shapeLarge
                        : heroMouse.containsMouse ? Motion.shapeExtraLarge : Motion.shapeLargeIncreased
                    stiffness: 620
                    ratio: 0.68
                }
                readonly property real appear: ringSpring.value
                opacity: Math.max(0, Math.min(1, appear * 1.6))
                scale: 0.88 + 0.12 * appear

                StateLayer {
                    tint: body.heroFg
                    hovered: heroMouse.containsMouse
                    pressed: heroMouse.pressed
                    radius: heroCard.radius
                }

                MouseArea {
                    id: heroMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        UiCues.play("tap");
                        body.page = "stats";
                    }
                }

                Tooltip {
                    text: "View hydration stats"
                    below: true
                }

                // top eyebrow pill & goal / overdrive medallion
                RowLayout {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    anchors.topMargin: 12
                    spacing: 8

                    Rectangle {
                        implicitHeight: 26
                        implicitWidth: eyebrowRow.implicitWidth + 18
                        radius: height / 2
                        color: body.heroPillBg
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
                                        : body.isDue ? "notifications" : "water_drop"
                                color: body.heroPillFg
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelMedium"
                                emphasized: true
                                preset: Hydration.overGoal ? "live" : "badge"
                                active: Hydration.goalMet
                                color: body.heroPillFg
                                text: Hydration.overGoal
                                    ? "Overdrive"
                                    : Hydration.goalMet
                                        ? "Goal met"
                                        : body.isDue ? "Drink water" : "Daily hydration"
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    ShapeBadge {
                        visible: Hydration.overGoal
                        width: 32
                        height: 32
                        shapeRest: "cookie9"
                        shapeActive: "cookie9"
                        calmRest: false
                        active: true
                        spinning: body.isOpen && Hydration.overGoal
                        spinSpeed: 28
                        color: Colors.secondary

                        StyledText {
                            anchors.centerIn: parent
                            role: "labelSmall"
                            emphasized: true
                            preset: "badge"
                            active: true
                            color: Colors.on_secondary
                            text: "+" + (Hydration.todayCount - Hydration.todayGoal)
                        }
                    }

                    Rectangle {
                        visible: !Hydration.overGoal
                        implicitHeight: 26
                        implicitWidth: goalPillText.implicitWidth + 18
                        radius: height / 2
                        color: Hydration.goalMet ? Colors.secondary : Colors.surface
                        Behavior on color { ColorFade {} }

                        StyledText {
                            id: goalPillText
                            anchors.centerIn: parent
                            role: "labelMedium"
                            emphasized: true
                            preset: "badge"
                            active: Hydration.goalMet
                            color: Hydration.goalMet ? Colors.on_secondary : Colors.on_surface_variant
                            text: "Goal " + Hydration.todayGoal
                        }
                    }
                }

                // wavy goal ring & central counter
                Item {
                    id: ringBox
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 12
                    width: 168
                    height: 168

                    WavyRing {
                        anchors.fill: parent
                        value: Hydration.progress * Math.max(0, Math.min(1, heroCard.appear))
                        waving: body.isOpen && (Hydration.todayCount > 0 || body.isDue)
                        idleDrift: 1.2
                        quicken: true
                        pace: Hydration.todayCount / Math.max(1, Hydration.todayGoal)
                        overdrive: Hydration.overGoal
                        overValue: Hydration.overProgress
                        overColor: Colors.tertiary
                        activeColor: Hydration.goalMet
                            ? Colors.secondary
                            : body.isDue ? Colors.tertiary : Colors.primary
                        trackColor: Qt.alpha(body.heroFg, 0.16)
                    }

                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 0

                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 3

                            RollingDigits {
                                Layout.alignment: Qt.AlignBottom
                                role: "displayMedium"
                                preset: "hero"
                                active: Hydration.goalMet
                                color: body.heroFg
                                text: String(Hydration.todayCount)
                            }
                            StyledText {
                                Layout.alignment: Qt.AlignBottom
                                Layout.bottomMargin: 8
                                role: "titleMedium"
                                emphasized: true
                                color: body.heroSubFg
                                text: "/" + Hydration.todayGoal
                            }
                        }

                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            role: "labelMedium"
                            emphasized: true
                            color: body.heroSubFg
                            text: body.heroCaption
                        }
                    }
                }
            }

            // ---- quick-log M3E ButtonGroup (+1 glass, -1, Undo) ----
            Item {
                Layout.fillWidth: true
                implicitHeight: actionGroup.implicitHeight

                SpringValue {
                    id: actionSpring
                    target: body.stage >= 2 ? 1 : 0
                    stiffness: 420
                    ratio: 0.82
                    epsilon: 0.002
                }
                opacity: Math.max(0, Math.min(1, actionSpring.value * 1.6))
                transform: Translate { y: (1 - actionSpring.value) * 10 }

                ButtonGroup {
                    id: actionGroup
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 8

                    Clickable {
                        id: addBtn
                        implicitWidth: Math.max(120, Math.round(todayPage.width - 72 * 2 - actionGroup.spacing * 2))
                        implicitHeight: 56
                        color: Colors.primary
                        contentColor: Colors.on_primary
                        restRadius: 28
                        pressedRadius: 14
                        onClicked: {
                            UiCues.play("tap");
                            Hydration.add(1);
                        }

                        Row {
                            anchors.centerIn: parent
                            spacing: 8
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 22
                                name: "add"
                                color: addBtn.contentColor
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleMedium"
                                emphasized: true
                                color: addBtn.contentColor
                                text: "Add glass"
                            }
                        }
                    }

                    IconButton {
                        icon: "remove"
                        size: "m"
                        widthMode: "wide"
                        style: "tonal"
                        enabled: Hydration.todayCount > 0
                        onClicked: {
                            UiCues.play("tap");
                            Hydration.remove(1);
                        }
                        Tooltip { text: "Remove 1 glass" }
                    }

                    IconButton {
                        icon: "undo"
                        size: "m"
                        widthMode: "wide"
                        style: "tonal"
                        enabled: Hydration.todayLogs.length > 0
                        onClicked: {
                            UiCues.play("tap");
                            Hydration.undo();
                        }
                        Tooltip { text: "Undo last drink" }
                    }
                }
            }

            // ---- reminder due strip (only when a reminder is currently due) ----
            Rectangle {
                visible: body.isDue
                Layout.fillWidth: true
                implicitHeight: dueRow.implicitHeight + 16
                radius: Motion.shapeLarge
                color: Colors.tertiary_container

                RowLayout {
                    id: dueRow
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 10
                    anchors.topMargin: 8
                    anchors.bottomMargin: 8
                    spacing: 8

                    Icon {
                        size: 18
                        name: "schedule"
                        color: Colors.on_tertiary_container
                    }
                    StyledText {
                        Layout.fillWidth: true
                        role: "labelLarge"
                        emphasized: true
                        color: Colors.on_tertiary_container
                        text: "Hydration reminder due"
                    }
                    Button {
                        text: "Snooze 15m"
                        size: "xs"
                        style: "filled"
                        color: Colors.tertiary
                        contentColor: Colors.on_tertiary
                        onClicked: {
                            UiCues.play("tap");
                            Hydration.snooze(15);
                        }
                    }
                }
            }

            // ---- today's timestamped log card ----
            Rectangle {
                id: logCard
                Layout.fillWidth: true
                implicitHeight: logCol.implicitHeight + 24
                radius: Motion.shapeLargeIncreased
                color: Colors.surface_container_high

                SpringValue {
                    id: logSpring
                    target: body.stage >= 3 ? 1 : 0
                    stiffness: 420
                    ratio: 0.84
                    epsilon: 0.002
                }
                opacity: Math.max(0, Math.min(1, logSpring.value * 1.6))
                transform: Translate { y: (1 - logSpring.value) * 12 }

                ColumnLayout {
                    id: logCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        StyledText {
                            role: "labelLarge"
                            emphasized: true
                            color: Colors.on_surface
                            text: "Today's log"
                        }

                        Item { Layout.fillWidth: true }

                        Rectangle {
                            implicitHeight: 24
                            implicitWidth: countBadgeText.implicitWidth + 16
                            radius: height / 2
                            color: Colors.surface_container_highest

                            StyledText {
                                id: countBadgeText
                                anchors.centerIn: parent
                                role: "labelSmall"
                                emphasized: true
                                color: Colors.on_surface_variant
                                text: Hydration.glassLabel(Hydration.todayCount)
                            }
                        }
                    }

                    // empty state
                    RowLayout {
                        visible: Hydration.todayLogs.length === 0
                        Layout.fillWidth: true
                        Layout.topMargin: 8
                        Layout.bottomMargin: 8
                        spacing: 8

                        Item { Layout.fillWidth: true }
                        Icon {
                            size: 18
                            name: "water_drop"
                            color: Colors.on_surface_variant
                        }
                        StyledText {
                            role: "bodyMedium"
                            color: Colors.on_surface_variant
                            text: "No glasses logged yet"
                        }
                        Item { Layout.fillWidth: true }
                    }

                    // scrollable entry list (newest first)
                    Flickable {
                        visible: Hydration.todayLogs.length > 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(178, entriesCol.implicitHeight)
                        contentWidth: width
                        contentHeight: entriesCol.implicitHeight
                        clip: contentHeight > height
                        boundsBehavior: Flickable.StopAtBounds
                        flickableDirection: Flickable.VerticalFlick

                        ColumnLayout {
                            id: entriesCol
                            width: parent.width
                            spacing: 6

                            Repeater {
                                model: Hydration.todayLogs
                                delegate: Rectangle {
                                    id: entryRow
                                    required property var modelData
                                    Layout.fillWidth: true
                                    implicitHeight: 40
                                    radius: Motion.shapeMedium
                                    color: Colors.surface_container_highest

                                    RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: 8
                                        anchors.rightMargin: 4
                                        spacing: 10

                                        ShapeBadge {
                                            width: 26
                                            height: 26
                                            shapeRest: "cookie9"
                                            shapeActive: "cookie9"
                                            color: Colors.primary_container

                                            Icon {
                                                anchors.centerIn: parent
                                                size: 14
                                                name: "water_drop"
                                                color: Colors.on_primary_container
                                            }
                                        }

                                        StyledText {
                                            Layout.fillWidth: true
                                            role: "bodyMedium"
                                            emphasized: true
                                            color: Colors.on_surface
                                            text: "+" + Hydration.glassLabel(entryRow.modelData.amount || 1)
                                        }

                                        StyledText {
                                            role: "labelMedium"
                                            color: Colors.on_surface_variant
                                            text: Hydration.formatTime(entryRow.modelData.at)
                                        }

                                        IconButton {
                                            icon: "delete"
                                            size: "xs"
                                            style: "standard"
                                            onClicked: {
                                                UiCues.play("tap");
                                                Hydration.deleteEntry(entryRow.modelData.id);
                                            }
                                            Tooltip { text: "Remove entry" }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ==== STATS PAGE ====
        ColumnLayout {
            id: statsPage
            width: pageDeck.width
            x: (1 - pageSlide.value) * 32
            opacity: Math.max(0, (pageSlide.value - 0.3) / 0.7)
            scale: 0.97 + 0.03 * pageSlide.value
            visible: pageSlide.value > 0.01
            enabled: body.page === "stats"
            spacing: 10

            // ---- summary stat pair: Streak & 7-day average ----
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                // Streak tile
                Rectangle {
                    id: streakTile
                    readonly property bool hot: Hydration.streak > 0
                    readonly property color fg: hot ? Colors.on_tertiary_container : Colors.on_surface
                    readonly property color subFg: hot ? Qt.alpha(Colors.on_tertiary_container, 0.78) : Colors.on_surface_variant
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 72
                    radius: Motion.shapeLargeIncreased
                    color: hot ? Colors.tertiary_container : Colors.surface_container_high
                    Behavior on color { ColorFade {} }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        ShapeBadge {
                            width: 36
                            height: 36
                            shapeRest: "cookie9"
                            shapeActive: "star4"
                            active: streakTile.hot
                            spinning: false
                            color: streakTile.hot ? Colors.tertiary : Colors.surface_container_highest

                            Icon {
                                anchors.centerIn: parent
                                size: 18
                                name: "local_fire_department"
                                color: streakTile.hot ? Colors.on_tertiary : Colors.on_surface_variant
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 0

                            RowLayout {
                                spacing: 4
                                RollingDigits {
                                    role: "headlineSmall"
                                    preset: "clock"
                                    active: streakTile.hot
                                    color: streakTile.fg
                                    text: String(Hydration.streak)
                                }
                                StyledText {
                                    Layout.alignment: Qt.AlignBottom
                                    Layout.bottomMargin: 3
                                    role: "labelMedium"
                                    emphasized: true
                                    color: streakTile.subFg
                                    text: Hydration.streak === 1 ? "day" : "days"
                                }
                            }
                            StyledText {
                                Layout.fillWidth: true
                                role: "labelSmall"
                                emphasized: true
                                color: streakTile.subFg
                                elide: Text.ElideRight
                                text: "Streak · Best " + Hydration.best
                            }
                        }
                    }
                }

                // 7-day average tile
                Rectangle {
                    id: avgTile
                    readonly property bool onPace: Hydration.weekAverage >= Hydration.goal
                    readonly property color fg: onPace ? Colors.on_secondary_container : Colors.on_surface
                    readonly property color subFg: onPace ? Qt.alpha(Colors.on_secondary_container, 0.78) : Colors.on_surface_variant
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    implicitHeight: 72
                    radius: Motion.shapeLargeIncreased
                    color: onPace ? Colors.secondary_container : Colors.surface_container_high
                    Behavior on color { ColorFade {} }

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 10

                        ShapeBadge {
                            width: 36
                            height: 36
                            shapeRest: "cookie9"
                            shapeActive: "cookie9"
                            spinning: false
                            color: avgTile.onPace ? Colors.secondary : Colors.primary_container

                            Icon {
                                anchors.centerIn: parent
                                size: 18
                                name: "water_drop"
                                color: avgTile.onPace ? Colors.on_secondary : Colors.on_primary_container
                            }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 0

                            RowLayout {
                                spacing: 3
                                RollingDigits {
                                    role: "headlineSmall"
                                    preset: "clock"
                                    active: avgTile.onPace
                                    color: avgTile.fg
                                    text: Hydration.weekAverage.toFixed(1)
                                }
                                StyledText {
                                    Layout.alignment: Qt.AlignBottom
                                    Layout.bottomMargin: 3
                                    role: "labelMedium"
                                    emphasized: true
                                    color: avgTile.subFg
                                    text: "/d"
                                }
                            }
                            StyledText {
                                Layout.fillWidth: true
                                role: "labelSmall"
                                emphasized: true
                                color: avgTile.subFg
                                elide: Text.ElideRight
                                text: "7-day average"
                            }
                        }
                    }
                }
            }

            // ---- weekly flow bar chart card (100 Hz SpringValue bars) ----
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: weekCol.implicitHeight + 22
                radius: Motion.shapeLargeIncreased
                color: Colors.surface_container_high

                ColumnLayout {
                    id: weekCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.topMargin: 10
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        StyledText {
                            role: "labelLarge"
                            emphasized: true
                            color: Colors.on_surface
                            text: "Weekly flow"
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            implicitHeight: 22
                            implicitWidth: weekGoalTxt.implicitWidth + 14
                            radius: height / 2
                            color: Colors.surface_container_highest
                            StyledText {
                                id: weekGoalTxt
                                anchors.centerIn: parent
                                role: "labelSmall"
                                emphasized: true
                                color: Colors.on_surface_variant
                                text: "Goal " + Hydration.goal
                            }
                        }
                    }

                    Item {
                        id: chartBox
                        Layout.fillWidth: true
                        implicitHeight: 104

                        // subtle goal line aligned with the 64 px bar tracks
                        Rectangle {
                            readonly property real trackTop: 20
                            readonly property real trackH: 62
                            readonly property real frac: Math.min(1, Hydration.goal / Math.max(1, body.weekMaxCount))
                            x: 2
                            width: parent.width - 4
                            y: trackTop + Math.round(trackH * (1 - frac))
                            height: 2
                            radius: 1
                            color: Qt.alpha(Colors.on_surface_variant, 0.22)
                        }

                        RowLayout {
                            anchors.fill: parent
                            spacing: 4

                            Repeater {
                                model: Hydration.weekDays
                                delegate: Item {
                                    id: dayCol
                                    required property var modelData
                                    required property int index
                                    readonly property bool isPicked: body.pickedDay === modelData.key
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    Layout.fillHeight: true

                                    ColumnLayout {
                                        anchors.fill: parent
                                        spacing: 4

                                        StyledText {
                                            Layout.alignment: Qt.AlignHCenter
                                            role: "labelSmall"
                                            emphasized: dayCol.isPicked || dayCol.modelData.met || dayCol.modelData.isToday
                                            color: dayCol.isPicked
                                                ? Colors.tertiary
                                                : dayCol.modelData.met
                                                    ? Colors.secondary
                                                    : dayCol.modelData.isToday ? Colors.primary : Colors.on_surface_variant
                                            text: dayCol.modelData.count > 0 ? String(dayCol.modelData.count) : "·"
                                        }

                                        Rectangle {
                                            id: barTrack
                                            Layout.alignment: Qt.AlignHCenter
                                            implicitWidth: 24
                                            implicitHeight: 62
                                            radius: 12
                                            color: dayCol.isPicked ? Colors.tertiary_container : Colors.surface_container_highest
                                            Behavior on color { ColorFade {} }
                                            clip: true

                                            SpringValue {
                                                id: barH
                                                readonly property real ratioFrac: Math.min(1, dayCol.modelData.count / Math.max(1, body.weekMaxCount))
                                                target: (body.isOpen && body.page === "stats" && dayCol.modelData.count > 0)
                                                    ? Math.max(10, Math.round(barTrack.height * ratioFrac))
                                                    : 0
                                                instant: !body.isOpen
                                                stiffness: 360 + dayCol.index * 24
                                                ratio: 0.78
                                                epsilon: 0.4
                                            }

                                            Rectangle {
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.bottom: parent.bottom
                                                height: Math.max(0, barH.value)
                                                radius: 12
                                                color: dayCol.isPicked
                                                    ? Colors.tertiary
                                                    : dayCol.modelData.met
                                                        ? Colors.secondary
                                                        : dayCol.modelData.isToday
                                                            ? Colors.primary
                                                            : Colors.primary_container
                                                Behavior on color { ColorFade {} }
                                            }

                                            StateLayer {
                                                tint: dayCol.isPicked ? Colors.on_tertiary_container : Colors.on_surface
                                                hovered: dayMouse.containsMouse
                                                pressed: dayMouse.pressed
                                                radius: barTrack.radius
                                            }
                                        }

                                        Rectangle {
                                            Layout.alignment: Qt.AlignHCenter
                                            implicitHeight: 18
                                            implicitWidth: Math.max(28, dayLbl.implicitWidth + 10)
                                            radius: height / 2
                                            color: dayCol.isPicked
                                                ? Colors.tertiary_container
                                                : dayCol.modelData.isToday ? Colors.primary_container : "transparent"
                                            Behavior on color { ColorFade {} }

                                            StyledText {
                                                id: dayLbl
                                                anchors.centerIn: parent
                                                role: "labelSmall"
                                                emphasized: dayCol.isPicked || dayCol.modelData.isToday
                                                color: dayCol.isPicked
                                                    ? Colors.on_tertiary_container
                                                    : dayCol.modelData.isToday
                                                        ? Colors.on_primary_container
                                                        : Colors.on_surface_variant
                                                text: dayCol.modelData.label.slice(0, 3)
                                            }
                                        }
                                    }

                                    MouseArea {
                                        id: dayMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            UiCues.play("tap");
                                            body.pickedDay = dayCol.isPicked ? "" : dayCol.modelData.key;
                                        }
                                    }

                                    Tooltip {
                                        text: (dayCol.modelData.isToday
                                            ? "Today"
                                            : Qt.formatDate(Tasks.dateOf(dayCol.modelData.key), "ddd, d MMM"))
                                            + " (" + Hydration.glassLabel(dayCol.modelData.count) + ")"
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ---- history heatmap + busy/rest day mark picker ----
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: heatCol.implicitHeight + 20
                radius: Motion.shapeLargeIncreased
                color: Colors.surface_container_high

                ColumnLayout {
                    id: heatCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.topMargin: 10
                    spacing: 8

                    // Inline past-day / picked-day glass editor (springs open when a day is selected)
                    Collapse {
                        Layout.fillWidth: true
                        frameSpring: true
                        open: body.pickedDay !== ""

                        Rectangle {
                            id: dayEditorCard
                            readonly property color fg: body.editMet ? Colors.on_secondary_container : Colors.on_surface
                            readonly property color subFg: body.editMet
                                ? Qt.alpha(Colors.on_secondary_container, 0.80)
                                : Colors.on_surface_variant
                            width: parent ? parent.width : 0
                            implicitHeight: dayEditorCol.implicitHeight + 20
                            radius: Motion.shapeLarge
                            color: body.editMet ? Colors.secondary_container : Colors.surface_container_highest
                            Behavior on color { ColorFade {} }

                            ColumnLayout {
                                id: dayEditorCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 10
                                spacing: 8

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6

                                    ShapeBadge {
                                        width: 28
                                        height: 28
                                        shapeRest: "cookie9"
                                        shapeActive: "star4"
                                        active: body.editMet
                                        spinning: false
                                        color: body.editMet ? Colors.secondary : Colors.primary_container

                                        Icon {
                                            anchors.centerIn: parent
                                            size: 14
                                            name: body.editMet ? "check" : "water_drop"
                                            color: body.editMet ? Colors.on_secondary : Colors.on_primary_container
                                        }
                                    }

                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 0

                                        StyledText {
                                            Layout.fillWidth: true
                                            role: "labelLarge"
                                            emphasized: true
                                            color: dayEditorCard.fg
                                            elide: Text.ElideRight
                                            text: body.editDay === Hydration.todayKey
                                                ? "Today"
                                                : body.editDay !== ""
                                                    ? Qt.formatDate(Tasks.dateOf(body.editDay), "ddd, d MMM")
                                                    : ""
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            role: "labelSmall"
                                            color: dayEditorCard.subFg
                                            elide: Text.ElideRight
                                            text: body.editMet
                                                ? "Goal met · " + body.editCount + "/" + body.editGoal
                                                : body.editCount + " / " + body.editGoal + " glasses"
                                        }
                                    }

                                    Row {
                                        spacing: 4

                                        IconButton {
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "remove"
                                            size: "xs"
                                            style: "tonal"
                                            color: body.editMet ? Colors.surface_container_high : Colors.secondary_container
                                            contentColor: body.editMet ? Colors.on_surface : Colors.on_secondary_container
                                            enabled: body.editCount > 0
                                            onClicked: Hydration.removeOnDay(body.editDay, 1)
                                            Tooltip { text: "Remove 1 glass" }
                                        }

                                        Rectangle {
                                            anchors.verticalCenter: parent.verticalCenter
                                            implicitWidth: Math.max(36, editCountDigits.implicitWidth + 14)
                                            implicitHeight: 32
                                            radius: height / 2
                                            color: body.editMet ? Colors.secondary : Colors.surface_container_high
                                            Behavior on color { ColorFade {} }

                                            RollingDigits {
                                                id: editCountDigits
                                                anchors.centerIn: parent
                                                role: "titleSmall"
                                                preset: "clock"
                                                active: body.editMet
                                                color: body.editMet ? Colors.on_secondary : Colors.on_surface
                                                text: String(body.editCount)
                                            }
                                        }

                                        IconButton {
                                            anchors.verticalCenter: parent.verticalCenter
                                            icon: "add"
                                            size: "xs"
                                            style: "tonal"
                                            color: body.editMet ? Colors.surface_container_high : Colors.secondary_container
                                            contentColor: body.editMet ? Colors.on_surface : Colors.on_secondary_container
                                            enabled: body.editCount < 50
                                            onClicked: Hydration.addOnDay(body.editDay, 1)
                                            Tooltip { text: "Add 1 glass" }
                                        }
                                    }

                                    IconButton {
                                        icon: "close"
                                        size: "xs"
                                        style: "standard"
                                        contentColor: dayEditorCard.fg
                                        onClicked: {
                                            UiCues.play("tap");
                                            body.pickedDay = "";
                                        }
                                        Tooltip { text: "Close day editor" }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    visible: !body.editMet || body.editCount > 0

                                    Button {
                                        visible: !body.editMet
                                        size: "xs"
                                        style: "filled"
                                        icon: "check"
                                        text: "Meet goal (" + body.editGoal + ")"
                                        onClicked: Hydration.meetGoalOnDay(body.editDay)
                                    }

                                    Button {
                                        visible: body.editCount > 0
                                        size: "xs"
                                        style: "tonal"
                                        color: body.editMet ? Colors.surface_container_high : Colors.secondary_container
                                        contentColor: body.editMet ? Colors.on_surface : Colors.on_secondary_container
                                        icon: "delete"
                                        text: "Clear"
                                        onClicked: Hydration.setDayCount(body.editDay, 0)
                                    }

                                    Item { Layout.fillWidth: true }
                                }
                            }
                        }
                    }

                    DayMarkPicker {
                        Layout.fillWidth: true
                        key: body.pickedDay !== "" ? body.pickedDay : Hydration.todayKey
                    }

                    HeatmapGrid {
                        id: heat
                        Layout.alignment: Qt.AlignHCenter
                        weeks: 15
                        accent: Colors.secondary
                        dayInfo: body.dayInfo
                        selectedKey: body.pickedDay
                        onDaySelected: key => body.pickedDay = body.pickedDay === key ? "" : key
                    }
                }
            }

            // ---- goal & reminder settings card ----
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: settingsCol.implicitHeight + 22
                radius: Motion.shapeLargeIncreased
                color: Colors.surface_container_high

                ColumnLayout {
                    id: settingsCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    anchors.topMargin: 11
                    spacing: 10

                    // Daily goal stepper
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Icon {
                            size: 18
                            name: "water_drop"
                            color: Colors.primary
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 0

                            StyledText {
                                Layout.fillWidth: true
                                role: "labelLarge"
                                emphasized: true
                                color: Colors.on_surface
                                text: "Daily goal"
                            }
                            StyledText {
                                Layout.fillWidth: true
                                role: "labelSmall"
                                color: Colors.on_surface_variant
                                elide: Text.ElideRight
                                text: DayMarks.isBusy(Hydration.todayKey)
                                    ? "Busy day · today halved to " + Hydration.todayGoal
                                    : "Glasses per day"
                            }
                        }

                        Row {
                            spacing: 6

                            IconButton {
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "remove"
                                size: "xs"
                                style: "tonal"
                                enabled: Hydration.goal > 1
                                onClicked: {
                                    UiCues.play("tap");
                                    Hydration.setGoal(Hydration.goal - 1);
                                }
                                Tooltip { text: "Lower daily goal" }
                            }

                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                implicitWidth: Math.max(40, goalNum.implicitWidth + 16)
                                implicitHeight: 32
                                radius: height / 2
                                color: Colors.surface_container_highest

                                RollingDigits {
                                    id: goalNum
                                    anchors.centerIn: parent
                                    role: "titleSmall"
                                    preset: "clock"
                                    color: Colors.on_surface
                                    text: String(Hydration.goal)
                                }
                            }

                            IconButton {
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "add"
                                size: "xs"
                                style: "tonal"
                                enabled: Hydration.goal < 30
                                onClicked: {
                                    UiCues.play("tap");
                                    Hydration.setGoal(Hydration.goal + 1);
                                }
                                Tooltip { text: "Raise daily goal" }
                            }
                        }
                    }

                    // Reminder toggle
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Icon {
                            size: 18
                            name: Hydration.reminderEnabled ? "notifications" : "notifications_off"
                            color: Hydration.reminderEnabled ? Colors.primary : Colors.on_surface_variant
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 0

                            StyledText {
                                Layout.fillWidth: true
                                role: "labelLarge"
                                emphasized: true
                                color: Colors.on_surface
                                text: "Reminders"
                            }
                            StyledText {
                                Layout.fillWidth: true
                                role: "labelSmall"
                                color: Colors.on_surface_variant
                                elide: Text.ElideRight
                                text: !Hydration.reminderEnabled
                                    ? "Off"
                                    : Hydration.quiet
                                        ? "Paused in quiet mode"
                                        : "Every " + Hydration.reminderIntervalMin + " min"
                            }
                        }

                        Switch {
                            checked: Hydration.reminderEnabled
                            onToggled: {
                                UiCues.play("tap");
                                Hydration.setReminderEnabled(!Hydration.reminderEnabled);
                            }
                        }
                    }

                    // Connected 4-segment interval selector
                    Collapse {
                        Layout.fillWidth: true
                        frameSpring: true
                        open: Hydration.reminderEnabled

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 2

                            Repeater {
                                model: Hydration.intervalPresets
                                delegate: ConnectedButton {
                                    required property int modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    position: index === 0
                                        ? "first"
                                        : index === Hydration.intervalPresets.length - 1 ? "last" : "middle"
                                    text: modelData + "m"
                                    showCheck: false
                                    selected: Hydration.reminderIntervalMin === modelData
                                    onClicked: {
                                        UiCues.play("tap");
                                        Hydration.setReminderInterval(modelData);
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
