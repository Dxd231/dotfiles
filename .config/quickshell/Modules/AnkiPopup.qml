pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Mining panel: how many cards have been mined today against the daily goal (a wavy ring that takes a
// second lap past it), the streak of goal-met days, a heatmap of cards per day, the latest words, and
// the review queue. The numbers come from the Anki singleton, which asks AnkiConnect.
BarPopup {
    id: win

    WlrLayershell.namespace: "quickshell:calendar_popup"
    panelWidth: 384
    spacing: 12
    followBody: true

    // ---- entrance: sections rise in one after another each time the panel opens ----
    property int stage: 0
    property string page: "home" // "home" | "stats"
    onIsOpenChanged: {
        if (isOpen) {
            Anki.refresh();
            stageTimer.restart();
        } else {
            stageTimer.stop();
            stage = 0;
            page = "home";
            pickedDay = "";
        }
    }
    Timer {
        id: stageTimer
        interval: 60
        repeat: true
        onTriggered: {
            if (win.stage < 5)
                win.stage++;
            else
                stop();
        }
    }

    readonly property real frac: Anki.minedToday / Math.max(1, Anki.todayGoal)
    readonly property color heroBg: Anki.goalMet ? Colors.tertiary_container : Colors.surface_container_highest
    readonly property color heroFg: Anki.goalMet ? Colors.on_tertiary_container : Colors.on_surface
    readonly property color heroSubFg: Anki.goalMet ? Qt.alpha(Colors.on_tertiary_container, 0.82) : Colors.on_surface_variant
    readonly property color heroPillBg: Anki.goalMet ? Colors.tertiary : Colors.primary_container
    readonly property color heroPillFg: Anki.goalMet ? Colors.on_tertiary : Colors.on_primary_container

    readonly property string caption: {
        if (!Anki.fresh && !Anki.online)
            return AnkiReview.enabled ? "Anki is starting" : "Open Anki to count cards";
        if (Anki.overGoal)
            return "+" + (Anki.minedToday - Anki.todayGoal) + " over, keep going";
        if (Anki.goalMet)
            return "Goal met";
        if (Anki.minedToday === 0)
            return "Mine your first card";
        if (Anki.toGo === 1)
            return "One more to go";
        return Anki.toGo + " to go";
    }

    // the day picked on the heatmap, for the busy / rest picker
    property string pickedDay: ""
    // the newest day that reached the goal: the only one the heatmap draws as a spinning star
    readonly property string lastGoalDay: {
        let best = "";
        for (const k in Anki.days)
            if (Anki.days[k] >= Anki.goalOn(k) && k > best)
                best = k;
        return best;
    }
    readonly property var dayCache: {
        Anki.days;
        Anki.goal;
        DayMarks.marks;
        lastGoalDay;
        return ({});
    }
    function dayInfo(key) {
        const cache = dayCache;
        return cache[key] || (cache[key] = dayInfoOf(key));
    }
    function dayInfoOf(key) {
        const n = Anki.days[key] || 0;
        if (n === 0)
            return { level: 0, label: "Nothing mined" };
        const r = n / Math.max(1, Anki.goalOn(key));
        return { level: r >= 1 ? 4 : r >= 0.6 ? 3 : r >= 0.3 ? 2 : 1, label: n + (n === 1 ? " card" : " cards") + " mined", star: key === lastGoalDay };
    }
    function when(w) {
        const k = w.day;
        if (k === Anki.todayKey)
            return "Today";
        return Qt.formatDate(Tasks.dateOf(k), "ddd d MMM");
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
            active: Anki.goalMet
            spinning: false
            color: Anki.overGoal
                ? Colors.tertiary_container
                : Anki.goalMet ? Colors.secondary_container : Colors.primary_container

            Icon {
                anchors.centerIn: parent
                size: 18
                name: "style"
                color: Anki.overGoal
                    ? Colors.on_tertiary_container
                    : Anki.goalMet ? Colors.on_secondary_container : Colors.on_primary_container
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
                text: "Anki"
            }
            StyledText {
                Layout.fillWidth: true
                role: "labelMedium"
                color: Anki.due > 0 ? Colors.tertiary : Colors.on_surface_variant
                text: {
                    if (!Anki.fresh && !Anki.online)
                        return AnkiReview.enabled ? "Starting..." : "Anki offline";
                    if (Anki.due > 0)
                        return Anki.due + " due" + (Anki.streak > 0 ? (" · " + Anki.streak + "d") : "");
                    return Anki.streak > 0 ? (Anki.streak + "d streak") : "All caught up";
                }
            }
        }

        // M3E connected 2-segment page switcher (100 Hz spring corners + ButtonGroup press physics)
        ButtonGroup {
            spacing: 2
            expandedRatio: 0.08
            minCompressRatio: 0.90

            Clickable {
                id: ankiTodayTab
                checkable: true
                checked: win.page === "home"
                implicitHeight: 34
                implicitWidth: ankiTodayTabRow.implicitWidth + 18
                color: checked ? Colors.secondary_container : Colors.surface_container_high
                contentColor: checked ? Colors.on_secondary_container : Colors.on_surface_variant
                SpringValue {
                    id: ankiTodayOuter
                    target: ankiTodayTab.pressed ? Motion.shapeSmall : 17
                    stiffness: 800; ratio: 0.6; epsilon: 0.05
                    instant: !win.isOpen
                }
                SpringValue {
                    id: ankiTodayInner
                    target: ankiTodayTab.pressed ? Motion.shapeExtraSmall : (ankiTodayTab.checked ? 17 : Motion.shapeSmall)
                    stiffness: 800; ratio: 0.6; epsilon: 0.05
                    instant: !win.isOpen
                }
                topLeftRadius: ankiTodayOuter.value
                bottomLeftRadius: ankiTodayOuter.value
                topRightRadius: ankiTodayInner.value
                bottomRightRadius: ankiTodayInner.value
                onClicked: {
                    UiCues.play("tap");
                    win.page = "home";
                }

                Row {
                    id: ankiTodayTabRow
                    anchors.centerIn: parent
                    spacing: 5
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 15
                        name: "home"
                        color: ankiTodayTab.contentColor
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        emphasized: true
                        color: ankiTodayTab.contentColor
                        text: "Home"
                    }
                }
            }

            Clickable {
                id: ankiStatsTab
                checkable: true
                checked: win.page === "stats"
                implicitHeight: 34
                implicitWidth: ankiStatsTabRow.implicitWidth + 18
                color: checked ? Colors.secondary_container : Colors.surface_container_high
                contentColor: checked ? Colors.on_secondary_container : Colors.on_surface_variant
                SpringValue {
                    id: ankiStatsInner
                    target: ankiStatsTab.pressed ? Motion.shapeExtraSmall : (ankiStatsTab.checked ? 17 : Motion.shapeSmall)
                    stiffness: 800; ratio: 0.6; epsilon: 0.05
                    instant: !win.isOpen
                }
                SpringValue {
                    id: ankiStatsOuter
                    target: ankiStatsTab.pressed ? Motion.shapeSmall : 17
                    stiffness: 800; ratio: 0.6; epsilon: 0.05
                    instant: !win.isOpen
                }
                topLeftRadius: ankiStatsInner.value
                bottomLeftRadius: ankiStatsInner.value
                topRightRadius: ankiStatsOuter.value
                bottomRightRadius: ankiStatsOuter.value
                onClicked: {
                    UiCues.play("tap");
                    win.page = "stats";
                }

                Row {
                    id: ankiStatsTabRow
                    anchors.centerIn: parent
                    spacing: 5
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 15
                        name: "trending_up"
                        color: ankiStatsTab.contentColor
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        emphasized: true
                        color: ankiStatsTab.contentColor
                        text: "Stats"
                    }
                }
            }
        }
    }

    // ---- shared-axis page deck (Home <-> Stats) ----
    Item {
        id: pageDeck
        Layout.fillWidth: true
        implicitHeight: deckHeight.value
        clip: true

        SpringValue {
            id: pageSlide
            target: win.page === "stats" ? 1 : 0
            instant: !win.isOpen
            stiffness: 460
            ratio: 0.86
            epsilon: 0.002
        }
        SpringValue {
            id: deckHeight
            target: win.page === "stats" ? statsPage.implicitHeight : homePage.implicitHeight
            instant: !win.isOpen
            stiffness: 460
            ratio: 0.90
            epsilon: 0.5
        }

        // ==== HOME PAGE ====
        ColumnLayout {
            id: homePage
            width: pageDeck.width
            x: -pageSlide.value * 32
            opacity: Math.max(0, 1 - pageSlide.value * 1.4)
            scale: 1 - 0.03 * pageSlide.value
            visible: pageSlide.value < 0.99
            enabled: win.page === "home"
            spacing: 12

            // ---- hero mining ring card (click to open Stats) ----
            Rectangle {
                id: heroCard
                Layout.fillWidth: true
                implicitHeight: 224
                radius: heroCorner.value
                color: win.heroBg
                Behavior on color { ColorFade {} }

                SpringValue {
                    id: ringSpring
                    target: win.stage >= 1 ? 1 : 0
                    stiffness: 380
                    ratio: 0.8
                    epsilon: 0.002
                }
                SpringValue {
                    id: heroCorner
                    target: heroMouse.pressed ? Motion.shapeLarge : heroMouse.containsMouse ? Motion.shapeExtraLarge : Motion.shapeLargeIncreased
                    stiffness: 620
                    ratio: 0.68
                }
                readonly property real appear: ringSpring.value
                opacity: Math.max(0, Math.min(1, appear * 1.6))
                scale: 0.88 + 0.12 * appear

                StateLayer {
                    tint: win.heroFg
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
                        win.page = "stats";
                    }
                }

                Tooltip {
                    text: "Open mining activity"
                    below: true
                }

                // top eyebrow & goal/overdrive pill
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
                        color: win.heroPillBg
                        Behavior on color { ColorFade {} }
                        Row {
                            id: eyebrowRow
                            anchors.centerIn: parent
                            spacing: 5
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                size: 14
                                name: Anki.overGoal ? "bolt" : Anki.goalMet ? "check" : "local_fire_department"
                                color: win.heroPillFg
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelMedium"
                                emphasized: true
                                preset: Anki.overGoal ? "live" : "badge"
                                active: Anki.goalMet
                                color: win.heroPillFg
                                text: Anki.overGoal ? "Overdrive" : Anki.goalMet ? "Goal met" : "Daily mining"
                            }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // spinning cookie9 overdrive medallion when past goal, otherwise compact goal pill
                    ShapeBadge {
                        visible: Anki.overGoal
                        width: 32
                        height: 32
                        shapeRest: "cookie9"
                        shapeActive: "cookie9"
                        calmRest: false
                        active: true
                        spinning: win.isOpen && Anki.overGoal
                        spinSpeed: 28
                        color: Colors.tertiary
                        StyledText {
                            anchors.centerIn: parent
                            role: "labelSmall"
                            emphasized: true
                            preset: "badge"
                            active: true
                            color: Colors.on_tertiary
                            text: "+" + (Anki.minedToday - Anki.todayGoal)
                        }
                    }

                    Rectangle {
                        visible: !Anki.overGoal
                        implicitHeight: 26
                        implicitWidth: goalPillText.implicitWidth + 18
                        radius: height / 2
                        color: Anki.goalMet ? Colors.tertiary : Colors.surface
                        Behavior on color { ColorFade {} }
                        StyledText {
                            id: goalPillText
                            anchors.centerIn: parent
                            role: "labelMedium"
                            emphasized: true
                            preset: "badge"
                            active: Anki.goalMet
                            color: Anki.goalMet ? Colors.on_tertiary : Colors.on_surface_variant
                            text: "Goal " + Anki.todayGoal
                        }
                    }
                }

                Item {
                    id: ringBox
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 12
                    width: 168
                    height: 168

                    WavyRing {
                        anchors.fill: parent
                        value: Math.min(1, win.frac) * Math.max(0, Math.min(1, heroCard.appear))
                        waving: Anki.online && win.isOpen
                        idleDrift: 1.2
                        quicken: true
                        pace: win.frac
                        overdrive: Anki.overGoal
                        overValue: Math.min(1, win.frac - 1)
                        overColor: Colors.on_tertiary_container
                        activeColor: Anki.goalMet ? Colors.tertiary : Colors.primary
                        trackColor: Anki.goalMet ? Qt.alpha(Colors.on_tertiary_container, 0.18) : Colors.secondary_container
                    }
                    ColumnLayout {
                        anchors.centerIn: parent
                        spacing: 0
                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 2
                            RollingDigits {
                                Layout.alignment: Qt.AlignBottom
                                role: Anki.minedToday >= 100 ? "displaySmall" : "displayMedium"
                                preset: "hero"
                                active: Anki.goalMet
                                color: win.heroFg
                                text: String(Anki.minedToday)
                            }
                            StyledText {
                                Layout.alignment: Qt.AlignBottom
                                Layout.bottomMargin: 6
                                role: "titleMedium"
                                emphasized: true
                                preset: "clock"
                                color: win.heroSubFg
                                text: "/" + Anki.todayGoal
                            }
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignHCenter
                            Layout.maximumWidth: 126
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            role: "labelMedium"
                            emphasized: true
                            preset: "eyebrow"
                            color: win.heroSubFg
                            text: win.caption
                        }
                    }
                }
            }

            // ---- streak and best bento tiles (click to open Stats) ----
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                SpringValue {
                    id: bentoSpring
                    target: win.stage >= 2 ? 1 : 0
                    stiffness: 380
                    ratio: 0.8
                    epsilon: 0.002
                }
                opacity: Math.max(0, Math.min(1, bentoSpring.value * 1.6))
                scale: 0.92 + 0.08 * bentoSpring.value

                Repeater {
                    model: [
                        { icon: "local_fire_department", label: "Streak", value: Anki.streak, first: true },
                        { icon: "bolt", label: "Best", value: Anki.best, first: false }
                    ]
                    delegate: Rectangle {
                        id: tile
                        required property var modelData
                        readonly property bool hotStreak: modelData.first && Anki.streak > 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: 66
                        color: hotStreak ? Colors.tertiary_container
                            : modelData.first ? Colors.surface_container_highest : Colors.primary_container
                        Behavior on color { ColorFade {} }
                        radius: Motion.shapeLarge

                        readonly property color fg: hotStreak ? Colors.on_tertiary_container
                            : modelData.first ? Colors.on_surface : Colors.on_primary_container
                        readonly property color subFg: hotStreak ? Qt.alpha(Colors.on_tertiary_container, 0.82)
                            : modelData.first ? Colors.on_surface_variant : Qt.alpha(Colors.on_primary_container, 0.82)

                        StateLayer {
                            tint: tile.fg
                            hovered: tileMouse.containsMouse
                            pressed: tileMouse.pressed
                            radius: tile.radius
                        }

                        MouseArea {
                            id: tileMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                UiCues.play("tap");
                                win.page = "stats";
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 12

                            ShapeBadge {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 44
                                shapeRest: tile.modelData.first ? "cookie4" : "clover4"
                                shapeActive: "sunny"
                                calmRest: false
                                active: tile.modelData.first && Anki.streak >= 7
                                spinning: tile.modelData.first && Anki.streak >= 7 && win.isOpen
                                spinSpeed: 16
                                color: tile.hotStreak ? Colors.tertiary
                                    : tile.modelData.first ? Colors.secondary_container : Colors.primary
                                Behavior on color { ColorFade {} }
                                Icon {
                                    anchors.centerIn: parent
                                    size: 22
                                    name: tile.modelData.icon
                                    color: tile.hotStreak ? Colors.on_tertiary
                                        : tile.modelData.first ? Colors.on_secondary_container : Colors.on_primary
                                }
                            }

                            ColumnLayout {
                                spacing: 0
                                RollingDigits {
                                    role: "headlineSmall"
                                    preset: "clock"
                                    active: tileMouse.containsMouse || tile.hotStreak
                                    color: tile.fg
                                    text: String(tile.modelData.value)
                                }
                                StyledText {
                                    role: "labelMedium"
                                    emphasized: true
                                    preset: "eyebrow"
                                    color: tile.subFg
                                    text: tile.modelData.first ? "Day streak" : "Best streak"
                                }
                            }
                        }
                    }
                }
            }

            // ---- latest words ----
            Collapse {
                open: Anki.words.length > 0
                frameSpring: true
                Layout.fillWidth: true
                ColumnLayout {
                    spacing: 2
                    SpringValue {
                        id: wordsSpring
                        target: win.stage >= 3 ? 1 : 0
                        stiffness: 380
                        ratio: 0.8
                        epsilon: 0.002
                    }
                    opacity: Math.max(0, Math.min(1, wordsSpring.value * 1.6))

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        Layout.rightMargin: 2
                        Layout.bottomMargin: 4
                        StyledText {
                            role: "labelLarge"
                            emphasized: true
                            preset: "eyebrow"
                            color: Colors.on_surface_variant
                            text: "Latest words"
                        }
                        Item { Layout.fillWidth: true }
                        Rectangle {
                            implicitHeight: 22
                            implicitWidth: wordCountLabel.implicitWidth + 14
                            radius: height / 2
                            color: Colors.secondary_container
                            StyledText {
                                id: wordCountLabel
                                anchors.centerIn: parent
                                role: "labelSmall"
                                emphasized: true
                                preset: "badge"
                                color: Colors.on_secondary_container
                                text: Anki.words.length + " recent"
                            }
                        }
                    }

                    Repeater {
                        model: Anki.words.slice(0, 4)
                        delegate: SegmentedItem {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property int lastIdx: Math.min(4, Anki.words.length) - 1
                            readonly property bool isToday: modelData.day === Anki.todayKey
                            Layout.fillWidth: true
                            Layout.preferredHeight: 60
                            first: index === 0
                            last: index === lastIdx
                            hovered: wordMouse.containsMouse
                            pressed: wordMouse.pressed
                            color: Colors.surface

                            StateLayer {
                                id: wordState
                                hovered: wordMouse.containsMouse
                                pressed: wordMouse.pressed
                                tint: Colors.on_surface
                            }
                            MouseArea {
                                id: wordMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    UiCues.play("tap");
                                    if (AnkiReview.enabled)
                                        AnkiReview.show("browse");
                                    else
                                        Anki.focusAnki();
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 14
                                anchors.rightMargin: 12
                                spacing: 10
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    StyledText {
                                        Layout.fillWidth: true
                                        jp: true
                                        role: "titleMedium"
                                        emphasized: true
                                        elide: Text.ElideRight
                                        text: row.modelData.expression + (row.modelData.reading && row.modelData.reading !== row.modelData.expression ? "  " + row.modelData.reading : "")
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        jp: true
                                        role: "bodySmall"
                                        color: Colors.on_surface_variant
                                        elide: Text.ElideRight
                                        text: row.modelData.sentence
                                    }
                                }
                                Rectangle {
                                    implicitHeight: 24
                                    Layout.preferredWidth: dayPillText.implicitWidth + 16
                                    radius: height / 2
                                    color: row.isToday ? Colors.primary_container : Colors.surface_container_highest
                                    StyledText {
                                        id: dayPillText
                                        anchors.centerIn: parent
                                        role: "labelSmall"
                                        emphasized: true
                                        preset: "badge"
                                        color: row.isToday ? Colors.on_primary_container : Colors.on_surface_variant
                                        text: win.when(row.modelData)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        } // end homePage

        // ==== STATS PAGE (opened via Stats tab or Hero/Streak tiles) ====
        ColumnLayout {
            id: statsPage
            width: pageDeck.width
            x: (1 - pageSlide.value) * 32
            opacity: Math.max(0, (pageSlide.value - 0.15) / 0.85)
            scale: 0.97 + 0.03 * pageSlide.value
            visible: pageSlide.value > 0.01
            enabled: win.page === "stats"
            spacing: 12

            // ---- cards per day heatmap card ----
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: heatCol.implicitHeight + 24
                radius: Motion.shapeLargeIncreased
                color: Colors.surface_container_highest

                ColumnLayout {
                    id: heatCol
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 12
                    spacing: 10

                    DayMarkPicker {
                        Layout.fillWidth: true
                        key: win.pickedDay !== "" ? win.pickedDay : Anki.todayKey
                    }
                    HeatmapGrid {
                        id: heat
                        Layout.alignment: Qt.AlignHCenter
                        weeks: 15
                        dayInfo: win.dayInfo
                        selectedKey: win.pickedDay
                        onDaySelected: key => win.pickedDay = win.pickedDay === key ? "" : key
                    }
                }
            }
        } // end statsPage
    } // end pageDeck

    // ---- review & goal action row ----
    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        SpringValue {
            id: dockSpring
            target: win.stage >= 4 ? 1 : 0
            stiffness: 380
            ratio: 0.8
            epsilon: 0.002
        }
        opacity: Math.max(0, Math.min(1, dockSpring.value * 1.6))

        Button {
            Layout.fillWidth: true
            icon: "play_arrow"
            style: "filled"
            size: "m"
            color: Anki.due > 0 || !Anki.online ? Colors.primary : Colors.tertiary_container
            contentColor: Anki.due > 0 || !Anki.online ? Colors.on_primary : Colors.on_tertiary_container
            text: !Anki.online ? (AnkiReview.enabled ? "Review" : "Open Anki") : Anki.due > 0 ? Anki.due + " due" : "All done"
            onClicked: {
                UiCues.play("tap");
                Anki.review();
            }
        }
        Collapse {
            horizontal: true
            frameSpring: true
            open: AnkiReview.enabled
            IconButton {
                icon: "search"
                style: "tonal"
                size: "m"
                widthMode: "narrow"
                onClicked: {
                    UiCues.play("tap");
                    AnkiReview.show("browse");
                }
                Tooltip { text: "Browse cards" }
            }
        }
        IconButton {
            icon: "remove"
            style: "tonal"
            size: "m"
            widthMode: "narrow"
            enabled: Anki.goal > 1
            onClicked: {
                UiCues.play("tap");
                Anki.setGoal(Anki.goal - 1);
            }
            Tooltip { text: "Lower daily goal" }
        }
        IconButton {
            icon: "add"
            style: "tonal"
            size: "m"
            widthMode: "narrow"
            onClicked: {
                UiCues.play("tap");
                Anki.setGoal(Anki.goal + 1);
            }
            Tooltip { text: "Raise daily goal" }
        }
    }

    IpcHandler {
        target: "ankipanel"
        function toggle(): void { win.toggle(); }
        function open(): void { win.show(); }
        function close(): void { win.hide(); }
    }
}
