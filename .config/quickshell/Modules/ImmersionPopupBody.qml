pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Inner layout for the Anime & Manga immersion companion popup.
// Kept in its own component so BarPopup wraps it with scroll clamping while offscreen tests render the exact tree.
ColumnLayout {
    id: root

    property bool isOpen: false
    property int stage: 0
    property var shelf: null
    property string page: "home" // "home" | "stats"
    property string pickedDay: ""
    property string listTab: "recent"
    signal requestHide()

    onIsOpenChanged: {
        if (!isOpen) {
            page = "home";
            pickedDay = "";
        }
    }

    spacing: 10

    readonly property var insights: Immersion.insights || ({})
    readonly property real progress: insights.progress || 0
    readonly property string tier: Immersion.rhythmTier
    readonly property bool isOverdrive: tier === "overdrive"
    readonly property bool inRhythm: tier === "rhythm" || isOverdrive
    readonly property bool isLive: (Immersion.liveOn && Immersion.liveCounted) || Immersion.kavitaNow
    readonly property bool isReadingLive: Immersion.kavitaNow && !(Immersion.liveOn && Immersion.liveCounted)

    // Anime vs Manga split for today (excludes ttu books)
    readonly property var todaySplit: {
        let anime = 0;
        let manga = 0;
        const rows = Immersion.recent || [];
        const tk = Immersion.todayKey;
        for (let i = 0; i < rows.length; i++) {
            const r = rows[i];
            if (r.day !== tk || !r.counted || r.src === "ttu")
                continue;
            if (r.src === "kavita")
                manga += r.minutes || 0;
            else
                anime += r.minutes || 0;
        }
        return { anime: Math.round(anime), manga: Math.round(manga) };
    }

    readonly property color heroBg: inRhythm ? Colors.tertiary_container : Colors.surface_container_highest
    readonly property color heroFg: inRhythm ? Colors.on_tertiary_container : Colors.on_surface
    readonly property color heroSubFg: inRhythm ? Qt.alpha(Colors.on_tertiary_container, 0.82) : Colors.on_surface_variant
    readonly property color heroPillBg: inRhythm ? Colors.tertiary : isLive ? Colors.primary : Colors.primary_container
    readonly property color heroPillFg: inRhythm ? Colors.on_tertiary : isLive ? Colors.on_primary : Colors.on_primary_container

    readonly property string eyebrowIcon: isLive
        ? (isReadingLive ? "menu_book" : "live_tv")
        : isOverdrive ? "bolt"
        : inRhythm ? "check"
        : "auto_awesome"

    readonly property string eyebrowText: isLive
        ? (isReadingLive ? "Reading" : "Watching")
        : isOverdrive ? "In the zone"
        : inRhythm ? "In rhythm"
        : tier === "started" ? "Showed up"
        : "Your rhythm"

    readonly property string modePillText: {
        const t = Immersion.fmt(Immersion.rhythmTarget);
        if (Immersion.rhythmMode === "gentle")
            return "Gentle · " + t;
        if (Immersion.rhythmMode === "fixed")
            return "Custom · " + t;
        return "Adaptive · ~" + t;
    }

    readonly property int weekMinutes: insights.weekMinutes || 0
    readonly property int weekActiveDays: insights.weekActiveDays || 0
    readonly property int flowWeeks: insights.flowWeeks || 0
    readonly property int monthActiveDays: insights.monthActiveDays || 0
    readonly property var rec: Immersion.currentRec
    readonly property var resumeItem: (Immersion.unfinishedRotation || []).length > 0 ? Immersion.unfinishedRotation[0] : null

    // the newest day that reached the goal: the only one the heatmap draws as a spinning star (as in Anki and Hydration)
    readonly property string lastGoalDay: {
        void Immersion.todayMinutes;
        void Immersion.rhythmMode;
        void Immersion.goal;
        void DayMarks.marks;
        const keys = Object.keys(Immersion.days || {});
        if (keys.indexOf(Immersion.todayKey) < 0)
            keys.push(Immersion.todayKey);
        let best = "";
        for (const k of keys)
            if (k > best && Immersion.rhythmLevelOf(Immersion.dayMinutes(k), k) >= 4)
                best = k;
        return best;
    }
    readonly property var dayInfo: {
        void Immersion.days;
        void Immersion.todayMinutes;
        void Immersion.rhythmMode;
        void Immersion.goal;
        const goalDay = lastGoalDay;
        return key => {
            const mins = Immersion.dayMinutes(key);
            const lvl = Immersion.rhythmLevelOf(mins, key);
            return {
                level: lvl,
                label: mins > 0 ? Immersion.fmt(mins) : "No immersion",
                star: key === goalDay
            };
        };
    }

    readonly property var _coverByKey: {
        const map = {};
        const list = Immersion.seriesList || [];
        for (let i = 0; i < list.length; i++) {
            const s = list[i];
            if (s && s.key && s.cover)
                map[s.key] = s.cover;
        }
        return map;
    }

    // Top 5 recent Anime & Manga rows on the Stats page (strictly excludes ttu books)
    readonly property var visibleRecent: {
        const rows = Immersion.recent || [];
        const out = [];
        for (let i = 0; i < rows.length && out.length < 5; i++) {
            const r = rows[i];
            if (!r || r.src === "ttu")
                continue;
            if (root.pickedDay !== "" && r.day !== root.pickedDay)
                continue;
            out.push(r);
        }
        return out;
    }

    // Top 5 recently active Anime & Manga series on the Stats page (strictly excludes ttu books)
    readonly property var visibleSeries: {
        const list = Immersion.seriesList || [];
        const out = [];
        for (let i = 0; i < list.length && out.length < 5; i++) {
            const s = list[i];
            if (!s || s.kind === "book" || !(s.last > 0))
                continue;
            out.push(s);
        }
        return out;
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
            active: root.inRhythm || root.isOverdrive
            spinning: false
            color: root.isOverdrive
                ? Colors.tertiary_container
                : root.inRhythm ? Colors.secondary_container : Colors.primary_container

            Icon {
                anchors.centerIn: parent
                size: 18
                name: Immersion.kavitaNow ? "menu_book" : "live_tv"
                color: root.isOverdrive
                    ? Colors.on_tertiary_container
                    : root.inRhythm ? Colors.on_secondary_container : Colors.on_primary_container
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
                text: "Immersion"
            }
            StyledText {
                Layout.fillWidth: true
                role: "labelMedium"
                color: root.isLive ? Colors.tertiary : Colors.on_surface_variant
                text: root.isLive
                    ? ("Live · " + Immersion.fmt(Immersion.todayMinutes))
                    : (Immersion.fmt(root.weekMinutes) + " · " + root.weekActiveDays + "/7d")
            }
        }

        // M3E connected 2-segment page switcher (100 Hz spring corners + ButtonGroup press physics)
        ButtonGroup {
            spacing: 2
            expandedRatio: 0.08
            minCompressRatio: 0.90

            Clickable {
                id: immTodayTab
                checkable: true
                checked: root.page === "home"
                implicitHeight: 34
                implicitWidth: immTodayTabRow.implicitWidth + 18
                color: checked ? Colors.secondary_container : Colors.surface_container_high
                contentColor: checked ? Colors.on_secondary_container : Colors.on_surface_variant
                SpringValue {
                    id: immTodayOuter
                    target: immTodayTab.pressed ? Motion.shapeSmall : 17
                    stiffness: 800; ratio: 0.6; epsilon: 0.05
                    instant: !root.isOpen
                }
                SpringValue {
                    id: immTodayInner
                    target: immTodayTab.pressed ? Motion.shapeExtraSmall : (immTodayTab.checked ? 17 : Motion.shapeSmall)
                    stiffness: 800; ratio: 0.6; epsilon: 0.05
                    instant: !root.isOpen
                }
                topLeftRadius: immTodayOuter.value
                bottomLeftRadius: immTodayOuter.value
                topRightRadius: immTodayInner.value
                bottomRightRadius: immTodayInner.value
                onClicked: {
                    UiCues.play("tap");
                    root.page = "home";
                }

                Row {
                    id: immTodayTabRow
                    anchors.centerIn: parent
                    spacing: 5
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 15
                        name: "home"
                        color: immTodayTab.contentColor
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        emphasized: true
                        color: immTodayTab.contentColor
                        text: "Home"
                    }
                }
            }

            Clickable {
                id: immStatsTab
                checkable: true
                checked: root.page === "stats"
                implicitHeight: 34
                implicitWidth: immStatsTabRow.implicitWidth + 18
                color: checked ? Colors.secondary_container : Colors.surface_container_high
                contentColor: checked ? Colors.on_secondary_container : Colors.on_surface_variant
                SpringValue {
                    id: immStatsInner
                    target: immStatsTab.pressed ? Motion.shapeExtraSmall : (immStatsTab.checked ? 17 : Motion.shapeSmall)
                    stiffness: 800; ratio: 0.6; epsilon: 0.05
                    instant: !root.isOpen
                }
                SpringValue {
                    id: immStatsOuter
                    target: immStatsTab.pressed ? Motion.shapeSmall : 17
                    stiffness: 800; ratio: 0.6; epsilon: 0.05
                    instant: !root.isOpen
                }
                topLeftRadius: immStatsInner.value
                bottomLeftRadius: immStatsInner.value
                topRightRadius: immStatsOuter.value
                bottomRightRadius: immStatsOuter.value
                onClicked: {
                    UiCues.play("tap");
                    root.page = "stats";
                }

                Row {
                    id: immStatsTabRow
                    anchors.centerIn: parent
                    spacing: 5
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 15
                        name: "trending_up"
                        color: immStatsTab.contentColor
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        emphasized: true
                        color: immStatsTab.contentColor
                        text: "Stats"
                    }
                }
            }
        }
    }

    // ==== SHARED-AXIS PAGE DECK (Home <-> Stats) ====
    Item {
        id: pageDeck
        Layout.fillWidth: true
        implicitHeight: deckHeight.value
        clip: true

        SpringValue {
            id: pageSlide
            target: root.page === "stats" ? 1 : 0
            instant: !root.isOpen
            stiffness: 460
            ratio: 0.86
            epsilon: 0.002
        }
        SpringValue {
            id: deckHeight
            target: root.page === "stats" ? statsPage.implicitHeight : homePage.implicitHeight
            instant: !root.isOpen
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
        enabled: root.page === "home"
        spacing: 10

    // ---- 1. Adaptive Hero Rhythm Card (click to open Stats) ----
    Rectangle {
        id: heroCard
        Layout.fillWidth: true
        implicitHeight: heroCol.implicitHeight + 24
        radius: heroCorner.value
        color: root.heroBg
        Behavior on color { ColorFade {} }

        SpringValue {
            id: heroSpring
            target: root.stage >= 1 ? 1 : 0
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
        readonly property real appear: heroSpring.value
        opacity: Math.max(0, Math.min(1, appear * 1.6))
        scale: 0.90 + 0.10 * appear

        StateLayer {
            tint: root.heroFg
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
                root.page = "stats";
            }
        }

        Tooltip {
            text: "Activity & history"
            below: true
        }

        ColumnLayout {
            id: heroCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: 14
            anchors.rightMargin: 14
            anchors.topMargin: 12
            spacing: 8

            // Top eyebrow + rhythm mode pill / overdrive medallion
            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                Rectangle {
                    implicitHeight: 26
                    implicitWidth: eyebrowRow.implicitWidth + 18
                    radius: height / 2
                    color: root.heroPillBg
                    Behavior on color { ColorFade {} }

                    Row {
                        id: eyebrowRow
                        anchors.centerIn: parent
                        spacing: 5
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            size: 14
                            name: root.eyebrowIcon
                            color: root.heroPillFg
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            emphasized: true
                            preset: root.isLive || root.isOverdrive ? "live" : "badge"
                            active: root.isLive || root.inRhythm
                            color: root.heroPillFg
                            text: root.eyebrowText
                        }
                    }
                }

                Item { Layout.fillWidth: true }

                // Spinning cookie9 overdrive medallion when past 1.5x rhythm target
                Item {
                    visible: root.isOverdrive
                    width: 32
                    height: 32

                    ShapeBadge {
                        anchors.fill: parent
                        shapeRest: "cookie9"
                        shapeActive: "cookie9"
                        calmRest: false
                        active: true
                        spinning: root.isOpen && root.isOverdrive
                        spinSpeed: 26
                        ownHover: false
                        hovered: overMouse.containsMouse
                        color: Colors.tertiary

                        StyledText {
                            anchors.centerIn: parent
                            role: "labelSmall"
                            emphasized: true
                            preset: "badge"
                            active: true
                            color: Colors.on_tertiary
                            text: "+" + Immersion.fmt(Math.max(1, Immersion.todayMinutes - Immersion.rhythmTarget))
                        }
                    }
                    MouseArea {
                        id: overMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            UiCues.play("tap");
                            Immersion.cycleRhythmMode();
                        }
                    }
                    Tooltip {
                        text: "Switch mode"
                        below: true
                    }
                }

                // Clickable rhythm mode pill when not in overdrive
                Rectangle {
                    visible: !root.isOverdrive
                    implicitHeight: 26
                    implicitWidth: modePillText.implicitWidth + 18
                    radius: height / 2
                    color: root.inRhythm ? Colors.tertiary : Colors.surface
                    Behavior on color { ColorFade {} }

                    StateLayer {
                        hovered: modeMouse.containsMouse
                        pressed: modeMouse.pressed
                        tint: root.inRhythm ? Colors.on_tertiary : Colors.on_surface
                        radius: parent.radius
                    }
                    MouseArea {
                        id: modeMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            UiCues.play("tap");
                            Immersion.cycleRhythmMode();
                        }
                    }
                    StyledText {
                        id: modePillText
                        anchors.centerIn: parent
                        role: "labelMedium"
                        emphasized: true
                        preset: "badge"
                        active: modeMouse.containsMouse || root.inRhythm
                        color: root.inRhythm ? Colors.on_tertiary : Colors.on_surface_variant
                        text: root.modePillText
                    }
                    Tooltip {
                        text: "Switch rhythm mode"
                        below: true
                    }
                }
            }

            // Center WavyRing + today's time
            Item {
                id: ringBox
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 148
                Layout.preferredHeight: 148

                WavyRing {
                    anchors.fill: parent
                    value: Math.min(1, root.progress) * Math.max(0, Math.min(1, heroCard.appear))
                    waving: (root.isLive || root.inRhythm) && root.isOpen
                    idleDrift: 0.9
                    quicken: true
                    pace: root.progress
                    overdrive: root.isOverdrive
                    overValue: Math.min(1, root.progress - 1)
                    overColor: Colors.on_tertiary_container
                    activeColor: root.inRhythm ? Colors.tertiary : Colors.primary
                    trackColor: root.inRhythm ? Qt.alpha(Colors.on_tertiary_container, 0.18) : Colors.secondary_container
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 1

                    RollingDigits {
                        Layout.alignment: Qt.AlignHCenter
                        role: Immersion.fmt(Immersion.todayMinutes).length >= 5 ? "headlineSmall" : "headlineLarge"
                        preset: Immersion.fmt(Immersion.todayMinutes).length >= 5 ? "clock" : "hero"
                        active: root.isLive || root.inRhythm
                        color: root.heroFg
                        text: Immersion.fmt(Immersion.todayMinutes)
                    }
                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        role: "labelMedium"
                        emphasized: true
                        preset: "eyebrow"
                        color: root.heroSubFg
                        text: Immersion.todayMinutes > 0
                            ? "of " + Immersion.fmt(Immersion.rhythmTarget)
                            : (root.insights.isWeekend ? "Weekend pace" : "Weekday pace")
                    }
                }
            }

            // Contextual personal encouragement
            StyledText {
                Layout.fillWidth: true
                Layout.leftMargin: 6
                Layout.rightMargin: 6
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                maximumLineCount: 2
                elide: Text.ElideRight
                jp: true
                role: "bodySmall"
                emphasized: true
                color: root.heroSubFg
                text: root.insights.encouragement || "A quiet episode is enough today"
            }

            // Subtle Anime / Manga split pill (only when both have time today)
            Rectangle {
                visible: root.todaySplit.anime > 0 && root.todaySplit.manga > 0
                Layout.alignment: Qt.AlignHCenter
                implicitHeight: 22
                implicitWidth: splitText.implicitWidth + 16
                radius: height / 2
                color: root.inRhythm ? Colors.tertiary : Colors.surface

                StyledText {
                    id: splitText
                    anchors.centerIn: parent
                    role: "labelSmall"
                    emphasized: true
                    preset: "badge"
                    color: root.inRhythm ? Colors.on_tertiary : Colors.on_surface_variant
                    text: "Anime " + Immersion.fmt(root.todaySplit.anime) + " · Manga " + Immersion.fmt(root.todaySplit.manga)
                }
            }
        }
    }

    // ---- 2. Weekly Pulse Bento Tiles ----
    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        SpringValue {
            id: bentoSpring
            target: root.stage >= 2 ? 1 : 0
            stiffness: 380
            ratio: 0.8
            epsilon: 0.002
        }
        opacity: Math.max(0, Math.min(1, bentoSpring.value * 1.6))
        scale: 0.92 + 0.08 * bentoSpring.value

        // Left tile: This week
        Rectangle {
            id: weekTile
            readonly property bool strongWeek: root.weekActiveDays >= 3
            Layout.fillWidth: true
            Layout.preferredHeight: 64
            radius: Motion.shapeLarge
            color: strongWeek ? Colors.tertiary_container : Colors.surface_container_highest
            Behavior on color { ColorFade {} }

            readonly property color fg: strongWeek ? Colors.on_tertiary_container : Colors.on_surface
            readonly property color subFg: strongWeek ? Qt.alpha(Colors.on_tertiary_container, 0.82) : Colors.on_surface_variant

            StateLayer {
                tint: weekTile.fg
                hovered: weekMouse.containsMouse
                pressed: weekMouse.pressed
                radius: weekTile.radius
            }
            MouseArea {
                id: weekMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    UiCues.play("tap");
                    root.page = "stats";
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 11

                ShapeBadge {
                    Layout.preferredWidth: 42
                    Layout.preferredHeight: 42
                    shapeRest: "cookie4"
                    shapeActive: "sunny"
                    calmRest: false
                    active: root.weekActiveDays >= 5
                    spinning: root.weekActiveDays >= 5 && root.isOpen
                    spinSpeed: 16
                    color: weekTile.strongWeek ? Colors.tertiary : Colors.secondary_container
                    Behavior on color { ColorFade {} }

                    Icon {
                        anchors.centerIn: parent
                        size: 20
                        name: "calendar_today"
                        color: weekTile.strongWeek ? Colors.on_tertiary : Colors.on_secondary_container
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    RollingDigits {
                        role: "titleLarge"
                        preset: "clock"
                        active: weekMouse.containsMouse || weekTile.strongWeek
                        color: weekTile.fg
                        text: Immersion.fmt(root.weekMinutes)
                    }
                    StyledText {
                        role: "labelMedium"
                        emphasized: true
                        preset: "eyebrow"
                        color: weekTile.subFg
                        text: root.weekActiveDays + "/7 days"
                    }
                }
            }
        }

        // Right tile: Weekly flow
        Rectangle {
            id: flowTile
            Layout.fillWidth: true
            Layout.preferredHeight: 64
            radius: Motion.shapeLarge
            color: Colors.primary_container
            Behavior on color { ColorFade {} }

            StateLayer {
                tint: Colors.on_primary_container
                hovered: flowMouse.containsMouse
                pressed: flowMouse.pressed
                radius: flowTile.radius
            }
            MouseArea {
                id: flowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    UiCues.play("tap");
                    root.page = "stats";
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 11

                ShapeBadge {
                    Layout.preferredWidth: 42
                    Layout.preferredHeight: 42
                    shapeRest: "clover4"
                    shapeActive: "sunny"
                    calmRest: false
                    active: root.flowWeeks >= 4
                    spinning: root.flowWeeks >= 4 && root.isOpen
                    spinSpeed: 16
                    color: Colors.primary
                    Behavior on color { ColorFade {} }

                    Icon {
                        anchors.centerIn: parent
                        size: 20
                        name: "local_fire_department"
                        color: Colors.on_primary
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0

                    RollingDigits {
                        role: "titleLarge"
                        preset: "clock"
                        active: flowMouse.containsMouse || root.flowWeeks >= 4
                        color: Colors.on_primary_container
                        text: root.flowWeeks + (root.flowWeeks === 1 ? " wk" : " wks")
                    }
                    StyledText {
                        role: "labelMedium"
                        emphasized: true
                        preset: "eyebrow"
                        color: Qt.alpha(Colors.on_primary_container, 0.82)
                        text: root.monthActiveDays + "d this mo"
                    }
                }
            }
        }
    }

    // ---- 3. Continue Watching — Unfinished Rotation Strip ----
    Collapse {
        id: continueCollapse
        Layout.fillWidth: true
        open: Immersion.unfinishedRotation.length > 0
        frameSpring: true

        ColumnLayout {
            id: strip
            width: parent.width
            spacing: 8

            property int hoveredTile: -1

            SpringValue {
                id: continueSpring
                target: root.stage >= 3 ? 1 : 0
                stiffness: 380
                ratio: 0.8
                epsilon: 0.002
            }
            opacity: Math.max(0, Math.min(1, continueSpring.value * 1.6))
            scale: 0.92 + 0.08 * continueSpring.value

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                StyledText {
                    role: "labelLarge"
                    emphasized: true
                    preset: "eyebrow"
                    color: Colors.on_surface_variant
                    text: "Continue watching"
                }

                Item { Layout.fillWidth: true }

                Rectangle {
                    implicitHeight: 22
                    implicitWidth: activeCountText.implicitWidth + 14
                    radius: height / 2
                    color: Colors.secondary_container

                    StyledText {
                        id: activeCountText
                        anchors.centerIn: parent
                        role: "labelSmall"
                        emphasized: true
                        preset: "badge"
                        color: Colors.on_secondary_container
                        text: Immersion.unfinishedRotation.length + " active"
                    }
                }
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: 152
                spacing: 8

                Repeater {
                    model: Immersion.unfinishedRotation

                    delegate: Item {
                        id: tile
                        required property var modelData
                        required property int index

                        readonly property bool isManga: !!modelData.isManga
                        readonly property bool nearFinish: !!modelData.nearFinish
                        readonly property bool tileHover: tileMouse.containsMouse
                        readonly property bool tilePress: tileMouse.pressed
                        readonly property color accent: nearFinish ? Colors.tertiary : isManga ? Colors.secondary : Colors.primary
                        readonly property color textOnAccent: nearFinish ? Colors.on_tertiary : isManga ? Colors.on_secondary : Colors.on_primary
                        readonly property color container: nearFinish ? Colors.tertiary_container : isManga ? Colors.secondary_container : Colors.primary_container
                        readonly property color content: nearFinish ? Colors.on_tertiary_container : isManga ? Colors.on_secondary_container : Colors.on_primary_container

                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        opacity: strip.hoveredTile !== -1 && strip.hoveredTile !== index ? 0.65 : 1.0
                        Behavior on opacity { Fade {} }

                        SpringValue {
                            id: cornerSpring
                            target: tile.tilePress ? Motion.shapeMedium : tile.tileHover ? Motion.shapeExtraLarge : Motion.shapeLarge
                            stiffness: 620
                            ratio: 0.68
                        }
                        SpringValue {
                            id: zoomSpring
                            target: tile.tilePress ? 1.03 : tile.tileHover ? 1.08 : 1.0
                            stiffness: 520
                            ratio: 0.72
                        }
                        SpringValue {
                            id: pressSpring
                            target: tile.tilePress ? 0.96 : 1.0
                            stiffness: 800
                            ratio: 0.7
                        }
                        SpringValue {
                            id: medallionSpring
                            target: tile.tilePress ? 0.9 : tile.tileHover ? 1.0 : 0.45
                            stiffness: 650
                            ratio: 0.58
                        }

                        scale: pressSpring.value

                        ClippingRectangle {
                            anchors.fill: parent
                            radius: cornerSpring.value
                            color: tile.container

                            // Full-bleed cover artwork with spring zoom-on-hover
                            Image {
                                id: poster
                                anchors.fill: parent
                                source: tile.modelData.cover ? "file://" + tile.modelData.cover : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true
                                sourceSize: Qt.size(280, 380)
                                scale: zoomSpring.value
                                opacity: status === Image.Ready ? 1 : 0
                                Behavior on opacity { Fade {} }
                            }

                            // Expressive fallback when no cover file is loaded
                            Item {
                                anchors.fill: parent
                                visible: poster.status !== Image.Ready

                                MorphShape {
                                    anchors { right: parent.right; top: parent.top; rightMargin: -22; topMargin: -22 }
                                    width: 88
                                    height: 88
                                    shape: "cookie9"
                                    fromShape: "cookie9"
                                    color: Qt.alpha(tile.accent, 0.2)
                                }
                                Icon {
                                    anchors.centerIn: parent
                                    anchors.verticalCenterOffset: -22
                                    size: 28
                                    name: tile.isManga ? "menu_book" : "live_tv"
                                    color: Qt.alpha(tile.content, 0.7)
                                    scale: zoomSpring.value
                                }
                            }

                            // Subtle tonal accent wash on hover
                            Rectangle {
                                anchors.fill: parent
                                color: Qt.alpha(tile.accent, tile.tileHover ? 0.14 : 0)
                                Behavior on color { ColorFade {} }
                            }

                            StateLayer {
                                tint: Colors.on_surface
                                hovered: tile.tileHover
                                pressed: tile.tilePress
                            }

                            // Top-left solid badge pill (e.g. "1 left", "Ep 11", "Vol 3")
                            Rectangle {
                                anchors { left: parent.left; top: parent.top; leftMargin: 7; topMargin: 7 }
                                height: 20
                                width: Math.min(parent.width - 14, badgeTxt.implicitWidth + 12)
                                radius: height / 2
                                color: tile.accent
                                clip: true

                                StyledText {
                                    id: badgeTxt
                                    anchors { left: parent.left; right: parent.right; leftMargin: 6; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                    horizontalAlignment: Text.AlignHCenter
                                    role: "labelSmall"
                                    emphasized: true
                                    preset: "badge"
                                    active: tile.tileHover
                                    elide: Text.ElideRight
                                    color: tile.textOnAccent
                                    text: tile.modelData.badge || ""
                                }
                            }

                            // Pop-in spinning ShapeBadge play medallion on hover
                            ShapeBadge {
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.verticalCenterOffset: -18
                                width: 36
                                height: 36
                                shapeRest: "cookie9"
                                shapeActive: "sunny"
                                calmRest: false
                                ownHover: false
                                active: tile.tileHover
                                spinning: tile.tileHover && root.isOpen
                                spinSpeed: 28
                                color: tile.accent
                                scale: medallionSpring.value
                                opacity: tile.tileHover ? 1 : 0
                                visible: opacity > 0.01
                                Behavior on opacity { Fade { speed: "fast" } }

                                Icon {
                                    anchors.centerIn: parent
                                    size: 18
                                    name: tile.isManga ? "menu_book" : "play_arrow"
                                    color: tile.textOnAccent
                                }
                            }

                            // Bottom flat tonal scrim (no gradient) for razor-sharp JP typography
                            Rectangle {
                                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                                height: scrimCol.implicitHeight + 14
                                color: Qt.alpha(Colors.surface_container_lowest, 0.84)

                                ColumnLayout {
                                    id: scrimCol
                                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 8; rightMargin: 8; bottomMargin: 7 }
                                    spacing: 3

                                    StyledText {
                                        Layout.fillWidth: true
                                        jp: true
                                        role: "labelMedium"
                                        emphasized: true
                                        maximumLineCount: 1
                                        elide: Text.ElideRight
                                        color: Colors.on_surface
                                        text: tile.modelData.title || ""
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        role: "labelSmall"
                                        emphasized: true
                                        maximumLineCount: 1
                                        elide: Text.ElideRight
                                        color: tile.nearFinish ? Colors.tertiary : Colors.on_surface_variant
                                        text: tile.modelData.sublabel || ""
                                    }

                                    WavyProgress {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 7
                                        thickness: 3.5
                                        amplitude: 1.4
                                        wavelength: 16
                                        showStop: false
                                        value: Math.max(0, Math.min(1, tile.modelData.fraction || 0))
                                        waving: tile.tileHover && root.isOpen
                                        activeColor: tile.accent
                                        trackColor: Qt.alpha(Colors.on_surface, 0.24)
                                    }
                                }
                            }
                        }

                        MouseArea {
                            id: tileMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onContainsMouseChanged: {
                                if (containsMouse)
                                    strip.hoveredTile = tile.index;
                                else if (strip.hoveredTile === tile.index)
                                    strip.hoveredTile = -1;
                            }
                            onClicked: {
                                if (tile.isManga) {
                                    if (tile.modelData.mangaVol !== undefined && tile.modelData.mangaVol !== null)
                                        Manga.show(tile.modelData.mangaVol);
                                    else if (tile.modelData.url)
                                        AniList.openUrl(tile.modelData.url);
                                } else if (tile.modelData.path) {
                                    Mpv.resume(tile.modelData.path);
                                }
                                root.requestHide();
                            }
                        }

                        Tooltip {
                            text: (tile.isManga ? "Read " : "Resume ") + (tile.modelData.title || "")
                        }
                    }
                }
            }
        }
    }

    // ---- 4. Taste-Aware "You might like" Discovery Card ----
    Collapse {
        id: recCollapse
        Layout.fillWidth: true
        open: !!root.rec
        frameSpring: true

        ColumnLayout {
            width: parent.width
            spacing: 8

            SpringValue {
                id: recSpring
                target: root.stage >= 4 ? 1 : 0
                stiffness: 380
                ratio: 0.8
                epsilon: 0.002
            }
            opacity: Math.max(0, Math.min(1, recSpring.value * 1.6))
            scale: 0.92 + 0.08 * recSpring.value

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                StyledText {
                    role: "labelLarge"
                    emphasized: true
                    preset: "eyebrow"
                    color: Colors.on_surface_variant
                    text: "You might like"
                }

                Item { Layout.fillWidth: true }

                StyledText {
                    visible: recCard.recSources !== ""
                    role: "labelSmall"
                    color: Colors.on_surface_variant
                    text: recCard.recSources
                }

                StyledText {
                    visible: (Immersion.rankedRecs || []).length > 1
                    role: "labelSmall"
                    emphasized: true
                    preset: "badge"
                    color: Colors.on_surface_variant
                    text: ((Immersion.recIndex % Math.max(1, (Immersion.rankedRecs || []).length)) + 1)
                        + " / " + (Immersion.rankedRecs || []).length
                }
            }

            Rectangle {
                id: recCard
                Layout.fillWidth: true
                implicitHeight: Math.max(116, recRow.implicitHeight + 20)
                radius: recCorner.value
                color: Colors.surface_container_highest
                Behavior on color { ColorFade {} }

                readonly property bool hovered: recMouse.containsMouse
                readonly property bool pressed: recMouse.pressed
                readonly property bool recHearted: {
                    AnimeRecs.favorites;
                    return !!(root.rec && root.rec.id && AnimeRecs.favoriteOf("al:" + root.rec.id));
                }
                readonly property string recSources: {
                    const s = root.rec && root.rec.sources ? root.rec.sources : [];
                    const out = [];
                    for (let i = 0; i < s.length; i++) {
                        const k = String(s[i] || "").toLowerCase();
                        if (k === "anilist" && out.indexOf("AniList") < 0)
                            out.push("AniList");
                        else if (k === "mal" && out.indexOf("MAL") < 0)
                            out.push("MAL");
                    }
                    return out.join(" · ");
                }

                SpringValue {
                    id: recCorner
                    target: recCard.pressed ? Motion.shapeMedium : recCard.hovered ? Motion.shapeLargeIncreased : Motion.shapeLarge
                    stiffness: 620
                    ratio: 0.68
                }
                SpringValue {
                    id: recZoom
                    target: recCard.pressed ? 1.03 : recCard.hovered ? 1.07 : 1.0
                    stiffness: 520
                    ratio: 0.72
                }

                StateLayer {
                    tint: Colors.on_surface
                    hovered: recCard.hovered
                    pressed: recCard.pressed
                    radius: recCard.radius
                }

                MouseArea {
                    id: recMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        if (root.rec && root.rec.siteUrl)
                            AniList.openUrl(root.rec.siteUrl);
                        root.requestHide();
                    }
                }

                RowLayout {
                    id: recRow
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: 10; rightMargin: 10 }
                    spacing: 12

                    // Poster thumbnail with spring zoom on card hover
                    ClippingRectangle {
                        Layout.preferredWidth: 66
                        Layout.preferredHeight: 96
                        Layout.alignment: Qt.AlignVCenter
                        radius: Motion.shapeMedium
                        color: Colors.primary_container

                        Image {
                            id: recPoster
                            anchors.fill: parent
                            source: {
                                const c = root.rec && root.rec.cover ? String(root.rec.cover) : "";
                                if (!c)
                                    return "";
                                return (c.startsWith("http") || c.startsWith("file://")) ? c : ("file://" + c);
                            }
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            smooth: true
                            sourceSize: Qt.size(160, 224)
                            scale: recZoom.value
                            opacity: status === Image.Ready ? 1 : 0
                            Behavior on opacity { Fade {} }
                        }

                        Item {
                            anchors.fill: parent
                            visible: recPoster.status !== Image.Ready

                            MorphShape {
                                anchors { right: parent.right; top: parent.top; rightMargin: -14; topMargin: -14 }
                                width: 52
                                height: 52
                                shape: "cookie9"
                                fromShape: "cookie9"
                                color: Qt.alpha(Colors.primary, 0.22)
                            }
                            Icon {
                                anchors.centerIn: parent
                                size: 22
                                name: "auto_awesome"
                                color: Colors.on_primary_container
                            }
                        }
                    }

                    // Metadata & quick actions
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 3

                        // Editorial metadata eyebrow (never overflows)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 5

                            Icon {
                                Layout.alignment: Qt.AlignVCenter
                                size: 13
                                name: "auto_awesome"
                                color: Colors.primary
                            }
                            StyledText {
                                Layout.alignment: Qt.AlignVCenter
                                role: "labelSmall"
                                emphasized: true
                                color: Colors.primary
                                text: "For you"
                            }

                            StyledText {
                                visible: !!(root.rec && root.rec.score > 0)
                                Layout.alignment: Qt.AlignVCenter
                                role: "labelSmall"
                                color: Colors.on_surface_variant
                                text: "·"
                            }
                            Icon {
                                visible: !!(root.rec && root.rec.score > 0)
                                Layout.alignment: Qt.AlignVCenter
                                size: 12
                                name: "star"
                                filled: true
                                color: Colors.tertiary
                            }
                            StyledText {
                                visible: !!(root.rec && root.rec.score > 0)
                                Layout.alignment: Qt.AlignVCenter
                                role: "labelSmall"
                                emphasized: true
                                color: Colors.tertiary
                                text: root.rec && root.rec.score ? (root.rec.score + "%") : ""
                            }

                            StyledText {
                                visible: !!(root.rec && root.rec.planning)
                                Layout.alignment: Qt.AlignVCenter
                                role: "labelSmall"
                                color: Colors.on_surface_variant
                                text: "·"
                            }
                            Icon {
                                visible: !!(root.rec && root.rec.planning)
                                Layout.alignment: Qt.AlignVCenter
                                size: 12
                                name: "bookmark"
                                filled: true
                                color: Colors.secondary
                            }
                            StyledText {
                                visible: !!(root.rec && root.rec.planning)
                                Layout.alignment: Qt.AlignVCenter
                                role: "labelSmall"
                                emphasized: true
                                color: Colors.secondary
                                text: "Planning"
                            }

                            Item { Layout.fillWidth: true }
                        }

                        SwapText {
                            Layout.fillWidth: true
                            role: "titleSmall"
                            emphasized: true
                            jp: true
                            maximumLineCount: 1
                            elide: Text.ElideRight
                            color: Colors.on_surface
                            value: root.rec ? (root.rec.title || root.rec.romaji || "") : ""
                        }

                        SwapText {
                            Layout.fillWidth: true
                            role: "bodySmall"
                            jp: true
                            maximumLineCount: 2
                            wrapMode: Text.Wrap
                            elide: Text.ElideRight
                            color: Colors.on_surface_variant
                            value: root.rec ? (root.rec.reason || "") : ""
                        }

                        // Dedicated M3E ButtonGroup for card actions
                        ButtonGroup {
                            Layout.topMargin: 4
                            spacing: 6

                            IconButton {
                                size: "xs"
                                style: "tonal"
                                checkable: true
                                checked: recCard.recHearted
                                icon: "favorite"
                                iconSize: 16
                                onClicked: {
                                    UiCues.play("tap");
                                    if (root.rec && root.rec.id)
                                        AnimeRecs.toggleFavorite("al:" + root.rec.id);
                                }
                                Tooltip { text: recCard.recHearted ? "Remove favorite" : "Favorite" }
                            }

                            IconButton {
                                size: "xs"
                                style: "tonal"
                                icon: "visibility"
                                iconSize: 16
                                onClicked: {
                                    UiCues.play("dismiss");
                                    if (root.rec && root.rec.id)
                                        Immersion.markRecWatched(root.rec.id);
                                }
                                Tooltip { text: AniList.connected ? "Watched · AniList" : "Watched" }
                            }

                            IconButton {
                                size: "xs"
                                style: "tonal"
                                icon: "casino"
                                iconSize: 16
                                onClicked: {
                                    UiCues.play("tap");
                                    Immersion.nextRec();
                                }
                                Tooltip { text: "Next suggestion" }
                            }

                            IconButton {
                                size: "xs"
                                style: "standard"
                                icon: "close"
                                iconSize: 16
                                onClicked: {
                                    UiCues.play("dismiss");
                                    if (root.rec && root.rec.id)
                                        Immersion.dismissRec(root.rec.id);
                                }
                                Tooltip { text: "Not my vibe" }
                            }
                        }
                    }
                }
            }
        }
    }
    } // end homePage

    // ==== STATS PAGE (opened via Stats tab or Hero/Weekly tiles) ====
    ColumnLayout {
        id: statsPage
        width: pageDeck.width
        x: (1 - pageSlide.value) * 32
        opacity: Math.max(0, (pageSlide.value - 0.15) / 0.85)
        scale: 0.97 + 0.03 * pageSlide.value
        visible: pageSlide.value > 0.01
        enabled: root.page === "stats"
        spacing: 10

    // ---- 5a. Activity Heatmap ----
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: heatCol.implicitHeight + 24
        radius: Motion.shapeLargeIncreased
        color: Colors.surface_container_highest

        ColumnLayout {
            id: heatCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
            spacing: 10

            DayMarkPicker {
                Layout.fillWidth: true
                key: root.pickedDay !== "" ? root.pickedDay : Immersion.todayKey
            }

            HeatmapGrid {
                id: heat
                Layout.alignment: Qt.AlignHCenter
                weeks: 15
                dayInfo: root.dayInfo
                selectedKey: root.pickedDay
                onDaySelected: key => {
                    root.pickedDay = root.pickedDay === key ? "" : key;
                    root.listTab = "recent";
                }
            }
        }
    }

    // ---- 5b. Compact Recent | Series List (Anime & Manga only) ----
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            Row {
                spacing: 2
                ConnectedButton {
                    position: "first"
                    text: "Recent"
                    selected: root.listTab === "recent"
                    onClicked: {
                        UiCues.play("tap");
                        root.listTab = "recent";
                    }
                }
                ConnectedButton {
                    position: "last"
                    text: "Series"
                    selected: root.listTab === "series"
                    onClicked: {
                        UiCues.play("tap");
                        root.listTab = "series";
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Clear picked day filter pill
            Rectangle {
                visible: root.pickedDay !== "" && root.listTab === "recent"
                implicitHeight: 26
                implicitWidth: clearDayRow.implicitWidth + 16
                radius: height / 2
                color: Colors.tertiary_container

                StateLayer {
                    tint: Colors.on_tertiary_container
                    hovered: clearDayMouse.containsMouse
                    pressed: clearDayMouse.pressed
                    radius: parent.radius
                }
                MouseArea {
                    id: clearDayMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.pickedDay = ""
                }
                Row {
                    id: clearDayRow
                    anchors.centerIn: parent
                    spacing: 4
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelSmall"
                        emphasized: true
                        color: Colors.on_tertiary_container
                        text: root.pickedDay !== "" ? Qt.formatDate(Tasks.dateOf(root.pickedDay), "d MMM") : ""
                    }
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        size: 13
                        name: "close"
                        color: Colors.on_tertiary_container
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 2

            readonly property var items: root.listTab === "recent" ? root.visibleRecent : root.visibleSeries

            Repeater {
                model: parent.items

                delegate: SegmentedItem {
                    id: listRow
                    required property var modelData
                    required property int index

                    readonly property bool isRecent: root.listTab === "recent"
                    readonly property int totalCount: isRecent ? root.visibleRecent.length : root.visibleSeries.length
                    readonly property bool isFirst: index === 0
                    readonly property bool isLast: index === totalCount - 1
                    readonly property bool isManga: isRecent ? (modelData.src === "kavita") : (modelData.kind === "manga")
                    readonly property bool counted: modelData.counted !== false
                    readonly property string rowKey: modelData.key || ""
                    readonly property string coverPath: modelData.cover || (rowKey && root._coverByKey[rowKey] ? root._coverByKey[rowKey] : "")
                    readonly property string rowTitle: isRecent ? (modelData.title || "") : (modelData.name || modelData.title || "")
                    readonly property string rowSub: {
                        if (isRecent) {
                            const dayLabel = modelData.day === Immersion.todayKey
                                ? "Today"
                                : (modelData.day ? Qt.formatDate(Tasks.dateOf(modelData.day), "d MMM") : "");
                            return [modelData.detail || "", dayLabel].filter(s => s !== "").join(" · ");
                        }
                        const bits = [isManga ? "Manga" : "Anime"];
                        if (modelData.episodes > 0)
                            bits.push(modelData.episodes + (isManga ? " vols" : " eps"));
                        return bits.join(" · ");
                    }
                    readonly property int rowMins: Math.max(1, Math.round(Number(modelData.minutes) || 0))

                    Layout.fillWidth: true
                    Layout.preferredHeight: 52
                    first: isFirst
                    last: isLast
                    hovered: rowHover.hovered
                    color: Colors.surface

                    HoverHandler { id: rowHover }

                    RowLayout {
                        anchors { fill: parent; leftMargin: 10; rightMargin: 8 }
                        spacing: 10

                        // Cover thumbnail or semantic icon
                        ClippingRectangle {
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 36
                            radius: Motion.shapeSmall
                            color: listRow.isManga ? Colors.secondary_container : Colors.primary_container
                            opacity: listRow.counted ? 1 : 0.48
                            Behavior on opacity { Fade {} }

                            Image {
                                id: rowThumb
                                anchors.fill: parent
                                source: listRow.coverPath ? "file://" + listRow.coverPath : ""
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true
                                sourceSize: Qt.size(96, 96)
                                opacity: status === Image.Ready ? 1 : 0
                                Behavior on opacity { Fade {} }
                            }
                            Icon {
                                anchors.centerIn: parent
                                visible: rowThumb.status !== Image.Ready
                                size: 18
                                name: listRow.isManga ? "menu_book" : "live_tv"
                                color: listRow.isManga ? Colors.on_secondary_container : Colors.on_primary_container
                            }
                        }

                        // Title + metadata
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            opacity: listRow.counted ? 1 : 0.55
                            Behavior on opacity { Fade {} }

                            StyledText {
                                Layout.fillWidth: true
                                jp: true
                                role: "titleSmall"
                                emphasized: true
                                maximumLineCount: 1
                                elide: Text.ElideRight
                                color: Colors.on_surface
                                text: listRow.rowTitle
                            }
                            StyledText {
                                Layout.fillWidth: true
                                role: "labelSmall"
                                maximumLineCount: 1
                                elide: Text.ElideRight
                                color: Colors.on_surface_variant
                                text: listRow.rowSub
                            }
                        }

                        // Duration pill
                        Rectangle {
                            implicitHeight: 24
                            implicitWidth: minsTxt.implicitWidth + 14
                            radius: height / 2
                            color: listRow.counted ? Colors.secondary_container : Colors.surface_container_highest
                            Behavior on color { ColorFade {} }

                            StyledText {
                                id: minsTxt
                                anchors.centerIn: parent
                                role: "labelSmall"
                                emphasized: true
                                preset: "badge"
                                color: listRow.counted ? Colors.on_secondary_container : Colors.on_surface_variant
                                text: Immersion.fmt(listRow.rowMins)
                            }
                        }

                        // Counted toggle button
                        IconButton {
                            visible: listRow.rowKey !== ""
                            size: "xs"
                            style: "standard"
                            icon: listRow.counted ? "visibility" : "visibility_off"
                            iconSize: 16
                            onClicked: {
                                UiCues.play(listRow.counted ? "toggle_off" : "toggle_on");
                                Immersion.setCounted(listRow.rowKey, !listRow.counted);
                            }
                            Tooltip {
                                text: listRow.counted
                                    ? "Exclude from immersion"
                                    : "Count toward immersion"
                            }
                        }
                    }
                }
            }

            // Empty state when a picked day has no anime/manga sessions
            Rectangle {
                visible: parent.items.length === 0
                Layout.fillWidth: true
                Layout.preferredHeight: 46
                radius: Motion.shapeLargeIncreased
                color: Colors.surface

                StyledText {
                    anchors.centerIn: parent
                    role: "bodySmall"
                    color: Colors.on_surface_variant
                    text: root.pickedDay !== ""
                        ? "No anime or manga logged on this day"
                        : "No anime or manga logged yet"
                }
            }
        }
    }
    } // end statsPage
    } // end pageDeck

    // ---- 6. Streamlined Action Row ----
    RowLayout {
        Layout.fillWidth: true
        spacing: 8

        SpringValue {
            id: dockSpring
            target: root.stage >= 5 ? 1 : 0
            stiffness: 380
            ratio: 0.8
            epsilon: 0.002
        }
        opacity: Math.max(0, Math.min(1, dockSpring.value * 1.6))

        Button {
            Layout.fillWidth: true
            icon: root.resumeItem ? (root.resumeItem.isManga ? "menu_book" : "play_arrow") : "video_library"
            style: "filled"
            size: "m"
            color: Colors.primary
            contentColor: Colors.on_primary
            text: root.resumeItem ? "Resume" : "Open Shelf"
            onClicked: {
                UiCues.play("tap");
                const item = root.resumeItem;
                if (item) {
                    if (item.isManga) {
                        if (item.mangaVol !== undefined && item.mangaVol !== null)
                            Manga.show(item.mangaVol);
                        else if (item.url)
                            AniList.openUrl(item.url);
                    } else if (item.path) {
                        Mpv.resume(item.path);
                    }
                } else if (root.shelf) {
                    root.shelf.open = true;
                }
                root.requestHide();
            }
        }

        IconButton {
            visible: !!root.shelf
            icon: "video_library"
            style: "tonal"
            size: "m"
            widthMode: "narrow"
            onClicked: {
                UiCues.play("tap");
                if (root.shelf)
                    root.shelf.open = true;
                root.requestHide();
            }
            Tooltip { text: "Open media shelf" }
        }

        IconButton {
            icon: "auto_awesome"
            style: "tonal"
            size: "m"
            widthMode: "narrow"
            onClicked: {
                UiCues.play("tap");
                Immersion.cycleRhythmMode();
            }
            Tooltip { text: "Switch rhythm mode (" + root.modePillText + ")" }
        }

        Collapse {
            horizontal: true
            frameSpring: true
            open: Immersion.rhythmMode === "fixed"

            Row {
                spacing: 6

                IconButton {
                    icon: "remove"
                    style: "tonal"
                    size: "m"
                    widthMode: "narrow"
                    enabled: Immersion.goal > 10
                    onClicked: {
                        UiCues.play("tap");
                        Immersion.setGoal(Math.max(10, Immersion.goal - 5));
                    }
                    Tooltip { text: "Lower goal" }
                }

                IconButton {
                    icon: "add"
                    style: "tonal"
                    size: "m"
                    widthMode: "narrow"
                    onClicked: {
                        UiCues.play("tap");
                        Immersion.setGoal(Immersion.goal + 5);
                    }
                    Tooltip { text: "Raise goal" }
                }
            }
        }
    }
}
