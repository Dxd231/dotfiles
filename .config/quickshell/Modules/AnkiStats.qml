pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import qs
import qs.Components
import qs.Services

// Expressive M3E Anki Statistics page hosted inside AnkiView (3rd top-bar mode: Review | Browse | Stats, key T).
// Phase S2: Scope/Range pill controls, Today + Streak + Volume hero bento, and interactive full-year HeatmapGrid.
// Subsequent phases (S3-S5) append Retention & Maturity, Future Due & Review History, and FSRS & Hourly cards below.
Item {
    id: root

    property bool shown: false
    property bool still: false
    // Optional override for offscreen previews; defaults to live AnkiReview.statsData
    property var statsOverride: null
    readonly property var d: statsOverride !== null ? statsOverride : AnkiReview.statsData
    readonly property bool loading: statsOverride === null && AnkiReview.statsLoading
    readonly property string errMsg: statsOverride === null ? AnkiReview.statsError : ""

    property string selectedDay: ""
    property int selectedFutureIdx: -1
    property int selectedHistoryIdx: -1
    property int selectedHourIdx: -1
    property string historyMode: "reviews"   // "reviews" | "time"

    onDChanged: {
        selectedFutureIdx = -1;
        selectedHistoryIdx = -1;
        selectedHourIdx = -1;
    }

    onShownChanged: {
        if (shown && statsOverride === null)
            AnkiReview.loadStats();
    }

    // ---- formatting helpers ----
    function fmtDuration(sec) {
        const s = Math.max(0, Math.round(Number(sec) || 0));
        if (s < 60)
            return s + "s";
        const m = Math.floor(s / 60);
        const remS = s % 60;
        if (m < 60)
            return remS > 0 ? (m + "m " + remS + "s") : (m + "m");
        const h = Math.floor(m / 60);
        const remM = m % 60;
        return remM > 0 ? (h + "h " + remM + "m") : (h + "h");
    }
    function fmtNum(n) {
        const v = Math.round(Number(n) || 0);
        return v.toString().replace(/\B(?=(\d{3})+(?!\d))/g, ",");
    }
    function fmtPct(p) {
        if (p === undefined || p === null || p < 0)
            return "—";
        return (Math.round(p * 10) / 10) + "%";
    }
    function heatmapInfo(key) {
        const hm = d && d.heatmap ? d.heatmap : null;
        if (!hm || !hm.days)
            return { level: 0, label: "" };
        const entry = hm.days[key];
        if (!entry || !entry.reviews)
            return { level: 0, label: "" };
        const c = entry.reviews;
        let lvl = 1;
        if (c >= (hm.p90 || 40)) lvl = 4;
        else if (c >= (hm.p75 || 20)) lvl = 3;
        else if (c >= (hm.p50 || 10)) lvl = 2;
        return {
            level: lvl,
            label: c + " rev · " + fmtDuration(entry.timeSec),
            star: c >= (hm.p90 || 40) && c >= 20
        };
    }
    readonly property string selectedDaySummary: {
        if (!d || !d.heatmap || !d.heatmap.days)
            return "";
        let k = selectedDay;
        if (k === "") {
            if (d.heatmap.days[Tasks.todayKey] && d.heatmap.days[Tasks.todayKey].reviews > 0) {
                k = Tasks.todayKey;
            } else {
                const keys = Object.keys(d.heatmap.days).sort();
                k = keys.length > 0 ? keys[keys.length - 1] : Tasks.todayKey;
            }
        }
        const entry = d.heatmap.days[k];
        if (!entry || !entry.reviews)
            return k + "  ·  No reviews";
        const tot = (entry.again || 0) + (entry.good || 0);
        const pct = tot > 0 ? Math.round((entry.good || 0) * 100 / tot) + "% good" : "";
        return k + "  ·  " + entry.reviews + " reviews  ·  " + fmtDuration(entry.timeSec) + (pct ? "  ·  " + pct : "");
    }

    // ---- outer M3E container surface (matches AnkiBrowser) ----
    Elevation {
        anchors.fill: parent
        radius: Motion.shapeExtraLarge
        level: 2
    }
    Rectangle {
        id: cardBg
        anchors.fill: parent
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container
        clip: true

        // Swallow clicks so the backdrop scrim doesn't catch taps on the stats surface
        MouseArea {
            anchors.fill: parent
        }

        // ---- loading / error states ----
        Column {
            anchors.centerIn: parent
            spacing: 14
            visible: !root.d && (root.loading || root.errMsg !== "")

            LoadingIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                running: root.shown && root.loading && !root.d
                visible: root.loading && !root.d
            }
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "titleMedium"
                color: root.errMsg !== "" ? Colors.error : Colors.on_surface_variant
                text: root.errMsg !== "" ? root.errMsg : "Crunching review history…"
            }
            Button {
                anchors.horizontalCenter: parent.horizontalCenter
                visible: root.errMsg !== ""
                style: "tonal"
                icon: "refresh"
                text: "Retry"
                onClicked: AnkiReview.loadStats()
            }
        }

        // ---- main scrollable editorial canvas ----
        Flickable {
            id: flick
            anchors.fill: parent
            contentWidth: width
            contentHeight: mainCol.implicitHeight + 112
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            visible: root.d !== null

            ScrollBar.vertical: ScrollBar {
                policy: ScrollBar.AsNeeded
            }

            ColumnLayout {
                id: mainCol
                readonly property real maxW: Math.min(1080, flick.width - 56)
                width: maxW
                anchors.horizontalCenter: parent.horizontalCenter
                y: 24
                spacing: 16

            // ================================================================
            // 1. HEADER & SCOPE / RANGE CONTROLS
            // ================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    RowLayout {
                        spacing: 10
                        StyledText {
                            role: "headlineMedium"
                            emphasized: true
                            color: Colors.on_surface
                            text: "Statistics"
                        }
                        InfoPill {
                            animate: !root.still
                            jp: true
                            text: root.d && root.d.meta ? root.d.meta.deckName : ""
                            container: Colors.secondary_container
                            content: Colors.on_secondary_container
                        }
                        LoadingIndicator {
                            implicitWidth: 24
                            implicitHeight: 24
                            running: root.shown && root.loading && root.d !== null
                            visible: root.loading && root.d !== null
                        }
                    }
                    StyledText {
                        role: "bodySmall"
                        color: Colors.on_surface_variant
                        text: root.d && root.d.streak
                            ? (root.fmtNum(root.d.streak.totalReviews) + " reviews across "
                               + root.d.streak.daysStudied + " active days  ·  "
                               + root.fmtDuration(root.d.streak.totalTimeSec) + " studied")
                            : ""
                    }
                }

                // Scope selector: Deck | Collection
                Row {
                    spacing: 2
                    ConnectedButton {
                        position: "first"
                        implicitHeight: 36
                        icon: "style"
                        text: "Deck"
                        selected: AnkiReview.statsScope === "deck"
                        onClicked: AnkiReview.loadStats("deck", AnkiReview.statsRange)
                    }
                    ConnectedButton {
                        position: "last"
                        implicitHeight: 36
                        icon: "apps"
                        text: "All"
                        selected: AnkiReview.statsScope === "collection"
                        onClicked: AnkiReview.loadStats("collection", AnkiReview.statsRange)
                    }
                }

                // Time range selector: 1M | 3M | 1Y | All
                Row {
                    spacing: 2
                    Repeater {
                        model: [
                            { key: "1m", label: "1M", pos: "first" },
                            { key: "3m", label: "3M", pos: "middle" },
                            { key: "1y", label: "1Y", pos: "middle" },
                            { key: "all", label: "All", pos: "last" }
                        ]
                        ConnectedButton {
                            required property var modelData
                            position: modelData.pos
                            implicitHeight: 36
                            showCheck: false
                            text: modelData.label
                            selected: AnkiReview.statsRange === modelData.key
                            onClicked: AnkiReview.loadStats(AnkiReview.statsScope, modelData.key)
                        }
                    }
                }

                IconButton {
                    size: "s"
                    icon: "refresh"
                    onClicked: AnkiReview.loadStats()
                    Tooltip { text: "Refresh stats" }
                }
            }

            // ================================================================
            // 2. EXPRESSIVE HERO BENTO (TODAY + STREAK + RANGE VOLUME)
            // ================================================================
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                // ---- Card A: Today Hero (primary_container) ----
                Rectangle {
                    id: todayCard
                    Layout.fillWidth: true
                    Layout.preferredWidth: 360
                    implicitHeight: 164
                    radius: Motion.shapeExtraLarge
                    color: Colors.primary_container

                    Appear {
                        frameSpring: true
                        shown: root.shown && root.d !== null
                        delay: root.still ? 0 : 0
                        lift: root.still ? 0 : 14
                    }

                    // Subtle rounded-masked bleeding watermark
                    Item {
                        anchors.fill: parent
                        layer.enabled: root.shown
                        layer.effect: MultiEffect {
                            maskEnabled: true
                            maskSource: todayMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                        }
                        Icon {
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.rightMargin: -18
                            anchors.bottomMargin: -22
                            name: "trending_up"
                            size: 136
                            color: Qt.alpha(Colors.on_primary_container, 0.08)
                            fadeColor: false
                        }
                    }
                    Rectangle {
                        id: todayMask
                        anchors.fill: parent
                        radius: todayCard.radius
                        visible: false
                        layer.enabled: true
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 22
                        spacing: 14

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 4

                            StyledText {
                                role: "labelLarge"
                                emphasized: true
                                preset: "eyebrow"
                                color: Qt.alpha(Colors.on_primary_container, 0.78)
                                text: "TODAY"
                            }

                            Row {
                                spacing: 8
                                StyledText {
                                    role: "displayMedium"
                                    emphasized: true
                                    preset: "hero"
                                    color: Colors.on_primary_container
                                    text: root.d ? root.fmtNum(root.d.today.reviews) : "0"
                                }
                                StyledText {
                                    anchors.baseline: parent.children[0].baseline
                                    role: "titleMedium"
                                    color: Qt.alpha(Colors.on_primary_container, 0.80)
                                    text: "reviews"
                                }
                            }

                            Item { Layout.fillHeight: true }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6
                                InfoPill {
                                    animate: !root.still
                                    text: root.d ? root.fmtDuration(root.d.today.timeSec) : "0s"
                                    container: Qt.alpha(Colors.on_primary_container, 0.12)
                                    content: Colors.on_primary_container
                                }
                                InfoPill {
                                    animate: !root.still
                                    visible: root.d && root.d.today.avgSec > 0
                                    text: root.d ? (root.d.today.avgSec + "s / card") : ""
                                    container: Qt.alpha(Colors.on_primary_container, 0.12)
                                    content: Colors.on_primary_container
                                }
                                InfoPill {
                                    animate: !root.still
                                    visible: root.d && root.d.today.newLearned > 0
                                    text: root.d ? ("+" + root.d.today.newLearned + " new") : ""
                                    container: Qt.alpha(Colors.on_primary_container, 0.12)
                                    content: Colors.on_primary_container
                                }
                            }
                        }

                        // Today's retention cookie9 medallion
                        ShapeBadge {
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 74
                            implicitHeight: 74
                            width: 74
                            height: 74
                            shapeRest: "cookie9"
                            shapeActive: "cookie9"
                            calmRest: false
                            color: Colors.primary
                            Column {
                                anchors.centerIn: parent
                                spacing: 0
                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    role: "titleMedium"
                                    emphasized: true
                                    preset: "clock"
                                    color: Colors.on_primary
                                    fadeColor: false
                                    text: root.d ? root.fmtPct(root.d.today.retention) : "—"
                                }
                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    role: "labelSmall"
                                    color: Qt.alpha(Colors.on_primary, 0.82)
                                    fadeColor: false
                                    text: "pass"
                                }
                            }
                        }
                    }
                }

                // ---- Card B: Streak Hero (tertiary_container) ----
                Rectangle {
                    id: streakCard
                    Layout.fillWidth: true
                    Layout.preferredWidth: 320
                    implicitHeight: 164
                    radius: Motion.shapeExtraLarge
                    color: Colors.tertiary_container

                    Appear {
                        frameSpring: true
                        shown: root.shown && root.d !== null
                        delay: root.still ? 0 : 45
                        lift: root.still ? 0 : 14
                    }

                    RowLayout {
                        anchors.fill: parent
                        anchors.margins: 22
                        spacing: 14

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            spacing: 4

                            StyledText {
                                role: "labelLarge"
                                emphasized: true
                                preset: "eyebrow"
                                color: Qt.alpha(Colors.on_tertiary_container, 0.78)
                                text: "STREAK"
                            }

                            Row {
                                spacing: 8
                                StyledText {
                                    role: "displayMedium"
                                    emphasized: true
                                    preset: "hero"
                                    color: Colors.on_tertiary_container
                                    text: root.d ? String(root.d.streak.current) : "0"
                                }
                                StyledText {
                                    anchors.baseline: parent.children[0].baseline
                                    role: "titleMedium"
                                    color: Qt.alpha(Colors.on_tertiary_container, 0.80)
                                    text: root.d && root.d.streak.current === 1 ? "day" : "days"
                                }
                            }

                            Item { Layout.fillHeight: true }

                            Flow {
                                Layout.fillWidth: true
                                spacing: 6
                                InfoPill {
                                    animate: !root.still
                                    text: root.d ? ("Best " + root.d.streak.longest + "d") : ""
                                    container: Qt.alpha(Colors.on_tertiary_container, 0.12)
                                    content: Colors.on_tertiary_container
                                }
                                InfoPill {
                                    animate: !root.still
                                    text: root.d ? (root.d.streak.avgReviewsPerDay + " / day") : ""
                                    container: Qt.alpha(Colors.on_tertiary_container, 0.12)
                                    content: Colors.on_tertiary_container
                                }
                            }
                        }

                        ShapeBadge {
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 64
                            implicitHeight: 64
                            width: 64
                            height: 64
                            shapeRest: "cookie9"
                            shapeActive: "cookie9"
                            calmRest: false
                            color: Colors.tertiary
                            Icon {
                                anchors.centerIn: parent
                                name: "local_fire_department"
                                size: 30
                                color: Colors.on_tertiary
                                fadeColor: false
                            }
                        }
                    }
                }

                // ---- Card C: Collection / Range Snapshot (surface_container_high) ----
                Rectangle {
                    id: volCard
                    Layout.fillWidth: true
                    Layout.preferredWidth: 320
                    implicitHeight: 164
                    radius: Motion.shapeExtraLarge
                    color: Colors.surface_container_high

                    Appear {
                        frameSpring: true
                        shown: root.shown && root.d !== null
                        delay: root.still ? 0 : 90
                        lift: root.still ? 0 : 14
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: 22
                        spacing: 4

                        StyledText {
                            role: "labelLarge"
                            emphasized: true
                            preset: "eyebrow"
                            color: Colors.on_surface_variant
                            text: "PACE & MATURITY"
                        }

                        Row {
                            spacing: 8
                            StyledText {
                                role: "displayMedium"
                                emphasized: true
                                preset: "hero"
                                color: Colors.on_surface
                                text: root.d ? root.fmtNum(root.d.cards.mature + root.d.cards.young) : "0"
                            }
                            StyledText {
                                anchors.baseline: parent.children[0].baseline
                                role: "titleMedium"
                                color: Colors.on_surface_variant
                                text: "active"
                            }
                        }

                        Item { Layout.fillHeight: true }

                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            InfoPill {
                                animate: !root.still
                                text: root.d ? ("Avg ivl " + root.d.cards.avgIvl + "d") : ""
                                container: Colors.surface_container_highest
                                content: Colors.on_surface
                            }
                            InfoPill {
                                animate: !root.still
                                text: root.d ? (root.d.cards.mature + " mature") : ""
                                container: Colors.secondary_container
                                content: Colors.on_secondary_container
                            }
                            InfoPill {
                                animate: !root.still
                                visible: root.d && root.d.meta && root.d.meta.overdue > 0
                                text: root.d && root.d.meta ? (root.d.meta.overdue + " overdue") : ""
                                container: Colors.error_container
                                content: Colors.on_error_container
                            }
                        }
                    }
                }
            }

            // ================================================================
            // 3. INTERACTIVE REVIEW HEATMAP CARD (FULL YEAR)
            // ================================================================
            Rectangle {
                id: heatmapCard
                Layout.fillWidth: true
                implicitHeight: hmCol.implicitHeight + 40
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_high

                Appear {
                    frameSpring: true
                    shown: root.shown && root.d !== null
                    delay: root.still ? 0 : 130
                    lift: root.still ? 0 : 16
                }

                ColumnLayout {
                    id: hmCol
                    x: 22
                    y: 20
                    width: parent.width - 44
                    spacing: 14

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Icon {
                            name: "calendar_today"
                            size: 20
                            color: Colors.primary
                        }
                        StyledText {
                            role: "titleMedium"
                            emphasized: true
                            color: Colors.on_surface
                            text: "Review Activity"
                        }

                        // Selected day readout pill
                        Rectangle {
                            visible: root.selectedDaySummary !== ""
                            height: 28
                            implicitWidth: selTxt.implicitWidth + 20
                            radius: height / 2
                            color: Colors.surface_container_highest
                            SwapText {
                                id: selTxt
                                anchors.centerIn: parent
                                role: "labelMedium"
                                emphasized: true
                                color: Colors.on_surface
                                value: root.selectedDaySummary
                            }
                        }

                        Item { Layout.fillWidth: true }
                    }

                    // Full-width 52-week HeatmapGrid (fits inside 1036 px content width with zero layout churn)
                    Item {
                        Layout.fillWidth: true
                        implicitHeight: hmGrid.implicitHeight

                        HeatmapGrid {
                            id: hmGrid
                            anchors.horizontalCenter: parent.horizontalCenter
                            weeks: 52
                            cell: 14
                            gap: 4
                            accent: Colors.primary
                            selectMode: true
                            selectedKey: root.selectedDay
                            dayInfo: key => root.heatmapInfo(key)
                            onDaySelected: key => {
                                root.selectedDay = (root.selectedDay === key) ? "" : key;
                            }
                        }
                    }
                }
            }

            // ================================================================
            // 4. TRUE RETENTION & CARD MATURITY (2-column bento row)
            // ================================================================
            RowLayout {
                id: retMatRow
                Layout.fillWidth: true
                spacing: 14

                // ---- Card A: True Retention & Answer Buttons ----
                Rectangle {
                    id: retCard
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    implicitHeight: retCol.implicitHeight + 40
                    radius: Motion.shapeExtraLarge
                    color: Colors.surface_container_high

                    Appear {
                        frameSpring: true
                        shown: root.shown && root.d !== null
                        delay: root.still ? 0 : 170
                        lift: root.still ? 0 : 16
                    }

                    readonly property var ret: root.d && root.d.retention ? root.d.retention : null
                    readonly property var btns: ret && ret.buttons ? ret.buttons : null
                    readonly property real desiredRet: root.d && root.d.fsrs && root.d.fsrs.desiredRetention > 0
                        ? (root.d.fsrs.desiredRetention <= 1 ? root.d.fsrs.desiredRetention * 100 : root.d.fsrs.desiredRetention) : 0
                    readonly property string rangeLabel: {
                        const r = root.d && root.d.meta ? root.d.meta.range : "1m";
                        return r === "1m" ? "1 Month" : r === "3m" ? "3 Months" : r === "1y" ? "1 Year" : "All Time";
                    }

                    ColumnLayout {
                        id: retCol
                        x: 22
                        y: 20
                        width: parent.width - 44
                        spacing: 14

                        // Header
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Icon {
                                name: "check_circle"
                                size: 20
                                color: Colors.primary
                            }
                            StyledText {
                                role: "titleMedium"
                                emphasized: true
                                color: Colors.on_surface
                                text: "True Retention"
                            }
                            Item { Layout.fillWidth: true }
                            InfoPill {
                                visible: retCard.desiredRet > 0
                                animate: !root.still
                                text: "Target " + Math.round(retCard.desiredRet) + "%"
                                container: Colors.tertiary_container
                                content: Colors.on_tertiary_container
                            }
                        }

                        // 4 connected retention tiles: Today | 7d | 30d | Range
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4

                            Repeater {
                                model: [
                                    { label: "Today", data: retCard.ret ? retCard.ret.today : null, accent: false },
                                    { label: "7 Days", data: retCard.ret ? retCard.ret.week : null, accent: false },
                                    { label: "30 Days", data: retCard.ret ? retCard.ret.month : null, accent: false },
                                    { label: retCard.rangeLabel, data: retCard.ret ? retCard.ret.range : null, accent: true }
                                ]

                                delegate: Rectangle {
                                    id: rTile
                                    required property var modelData
                                    required property int index
                                    readonly property bool isFirst: index === 0
                                    readonly property bool isLast: index === 3
                                    readonly property var rd: modelData.data
                                    readonly property real pct: rd && rd.pct !== undefined ? rd.pct : -1
                                    readonly property int tot: rd && rd.total ? rd.total : 0
                                    readonly property real yPct: rd && rd.youngPct !== undefined ? rd.youngPct : -1
                                    readonly property real mPct: rd && rd.maturePct !== undefined ? rd.maturePct : -1

                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    implicitHeight: rTileCol.implicitHeight + 22
                                    topLeftRadius: isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall
                                    bottomLeftRadius: isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall
                                    topRightRadius: isLast ? Motion.shapeLarge : Motion.shapeExtraSmall
                                    bottomRightRadius: isLast ? Motion.shapeLarge : Motion.shapeExtraSmall
                                    color: modelData.accent ? Colors.secondary_container : Colors.surface_container_highest

                                    ColumnLayout {
                                        id: rTileCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        spacing: 3

                                        StyledText {
                                            role: "labelSmall"
                                            emphasized: true
                                            color: rTile.modelData.accent
                                                ? Colors.on_secondary_container
                                                : Colors.on_surface_variant
                                            text: rTile.modelData.label
                                        }
                                        StyledText {
                                            role: "headlineSmall"
                                            emphasized: true
                                            color: rTile.modelData.accent
                                                ? Colors.on_secondary_container
                                                : Colors.on_surface
                                            text: root.fmtPct(rTile.pct)
                                        }
                                        StyledText {
                                            role: "labelSmall"
                                            color: rTile.modelData.accent
                                                ? Colors.on_secondary_container
                                                : Colors.on_surface_variant
                                            opacity: 0.82
                                            text: {
                                                if (rTile.tot <= 0)
                                                    return "0 rev";
                                                const parts = [];
                                                if (rTile.yPct >= 0) parts.push("Y " + Math.round(rTile.yPct) + "%");
                                                if (rTile.mPct >= 0) parts.push("M " + Math.round(rTile.mPct) + "%");
                                                return parts.length > 0 ? parts.join(" · ") : (root.fmtNum(rTile.tot) + " rev");
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Answer Buttons breakdown
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                StyledText {
                                    role: "labelMedium"
                                    emphasized: true
                                    color: Colors.on_surface_variant
                                    text: "Answer Buttons"
                                }
                                Item { Layout.fillWidth: true }
                                StyledText {
                                    role: "labelMedium"
                                    emphasized: true
                                    color: Colors.on_surface
                                    text: retCard.btns && retCard.btns.total > 0
                                        ? (root.fmtPct(retCard.btns.passPct) + " pass  ·  " + root.fmtNum(retCard.btns.total) + " rev")
                                        : "No reviews in range"
                                }
                            }

                            // Proportional connected bar (Again / Hard / Good / Easy)
                            Item {
                                id: btnBar
                                Layout.fillWidth: true
                                implicitHeight: 16
                                readonly property var segs: {
                                    const b = retCard.btns;
                                    if (!b || !b.total)
                                        return [];
                                    const out = [];
                                    if (b.again > 0) out.push({ key: "Again", count: b.again, fill: Colors.error, cBg: Colors.error_container, cFg: Colors.on_error_container });
                                    if (b.hard > 0) out.push({ key: "Hard", count: b.hard, fill: Colors.secondary, cBg: Colors.secondary_container, cFg: Colors.on_secondary_container });
                                    if (b.good > 0) out.push({ key: "Good", count: b.good, fill: Colors.primary, cBg: Colors.primary_container, cFg: Colors.on_primary_container });
                                    if (b.easy > 0) out.push({ key: "Easy", count: b.easy, fill: Colors.tertiary, cBg: Colors.tertiary_container, cFg: Colors.on_tertiary_container });
                                    return out;
                                }
                                readonly property int total: retCard.btns ? (retCard.btns.total || 0) : 0

                                Rectangle {
                                    anchors.fill: parent
                                    radius: height / 2
                                    color: Colors.surface_container_highest
                                    visible: btnBar.segs.length === 0
                                }

                                Row {
                                    anchors.fill: parent
                                    spacing: 4
                                    visible: btnBar.segs.length > 0

                                    Repeater {
                                        model: btnBar.segs
                                        delegate: Rectangle {
                                            required property var modelData
                                            required property int index
                                            readonly property real avail: Math.max(0, btnBar.width - (btnBar.segs.length - 1) * 4)
                                            readonly property real targetW: btnBar.total > 0
                                                ? Math.max(8, avail * (modelData.count / btnBar.total)) : 0
                                            SpringValue {
                                                id: bSegW
                                                target: parent.targetW
                                                stiffness: 320
                                                ratio: 0.85
                                            }
                                            width: root.still ? targetW : bSegW.value
                                            height: btnBar.height
                                            topLeftRadius: index === 0 ? height / 2 : 4
                                            bottomLeftRadius: index === 0 ? height / 2 : 4
                                            topRightRadius: index === btnBar.segs.length - 1 ? height / 2 : 4
                                            bottomRightRadius: index === btnBar.segs.length - 1 ? height / 2 : 4
                                            color: modelData.fill
                                        }
                                    }
                                }
                            }

                            // Answer legend pills
                            Flow {
                                Layout.fillWidth: true
                                spacing: 6
                                visible: btnBar.segs.length > 0

                                Repeater {
                                    model: btnBar.segs
                                    delegate: InfoPill {
                                        required property var modelData
                                        animate: !root.still
                                        container: modelData.cBg
                                        content: modelData.cFg
                                        text: modelData.key + "  " + root.fmtNum(modelData.count)
                                            + " (" + Math.round(modelData.count * 100 / Math.max(1, btnBar.total)) + "%)"
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- Card B: Card Counts & Maturity ----
                Rectangle {
                    id: matCard
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.fillHeight: true
                    implicitHeight: matCol.implicitHeight + 40
                    radius: Motion.shapeExtraLarge
                    color: Colors.surface_container_high

                    Appear {
                        frameSpring: true
                        shown: root.shown && root.d !== null
                        delay: root.still ? 0 : 210
                        lift: root.still ? 0 : 16
                    }

                    readonly property var c: root.d && root.d.cards ? root.d.cards : null
                    readonly property int totalCards: c ? (c.total || 0) : 0

                    ColumnLayout {
                        id: matCol
                        x: 22
                        y: 20
                        width: parent.width - 44
                        spacing: 14

                        // Header
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Icon {
                                name: "style"
                                size: 20
                                color: Colors.tertiary
                            }
                            StyledText {
                                role: "titleMedium"
                                emphasized: true
                                color: Colors.on_surface
                                text: "Card Maturity"
                            }
                            Item { Layout.fillWidth: true }
                            InfoPill {
                                animate: !root.still
                                text: root.fmtNum(matCard.totalCards) + " cards"
                                container: Colors.surface_container_highest
                                content: Colors.on_surface
                            }
                        }

                        // Multi-segment maturity bar
                        Item {
                            id: matBar
                            Layout.fillWidth: true
                            implicitHeight: 16
                            readonly property var segs: {
                                const cc = matCard.c;
                                if (!cc || !cc.total)
                                    return [];
                                const out = [];
                                if (cc.mature > 0) out.push({ count: cc.mature, fill: Colors.tertiary });
                                if (cc.young > 0) out.push({ count: cc.young, fill: Colors.secondary });
                                if (cc.learning > 0) out.push({ count: cc.learning, fill: Colors.error });
                                if (cc.new > 0) out.push({ count: cc.new, fill: Colors.primary });
                                const other = (cc.suspended || 0) + (cc.buried || 0);
                                if (other > 0) out.push({ count: other, fill: Colors.outline });
                                return out;
                            }

                            Rectangle {
                                anchors.fill: parent
                                radius: height / 2
                                color: Colors.surface_container_highest
                                visible: matBar.segs.length === 0
                            }

                            Row {
                                anchors.fill: parent
                                spacing: 4
                                visible: matBar.segs.length > 0

                                Repeater {
                                    model: matBar.segs
                                    delegate: Rectangle {
                                        required property var modelData
                                        required property int index
                                        readonly property real avail: Math.max(0, matBar.width - (matBar.segs.length - 1) * 4)
                                        readonly property real targetW: matCard.totalCards > 0
                                            ? Math.max(8, avail * (modelData.count / matCard.totalCards)) : 0
                                        SpringValue {
                                            id: mSegW
                                            target: parent.targetW
                                            stiffness: 320
                                            ratio: 0.85
                                        }
                                        width: root.still ? targetW : mSegW.value
                                        height: matBar.height
                                        topLeftRadius: index === 0 ? height / 2 : 4
                                        bottomLeftRadius: index === 0 ? height / 2 : 4
                                        topRightRadius: index === matBar.segs.length - 1 ? height / 2 : 4
                                        bottomRightRadius: index === matBar.segs.length - 1 ? height / 2 : 4
                                        color: modelData.fill
                                    }
                                }
                            }
                        }

                        // 2x3 tonal breakdown grid
                        GridLayout {
                            Layout.fillWidth: true
                            columns: 3
                            rowSpacing: 6
                            columnSpacing: 6

                            Repeater {
                                model: [
                                    { label: "Mature", count: matCard.c ? (matCard.c.mature || 0) : 0, dot: Colors.tertiary, hi: true },
                                    { label: "Young", count: matCard.c ? (matCard.c.young || 0) : 0, dot: Colors.secondary, hi: false },
                                    { label: "Learning", count: matCard.c ? (matCard.c.learning || 0) : 0, dot: Colors.error, hi: false },
                                    { label: "New", count: matCard.c ? (matCard.c.new || 0) : 0, dot: Colors.primary, hi: false },
                                    { label: "Suspended", count: matCard.c ? (matCard.c.suspended || 0) : 0, dot: Colors.outline, hi: false },
                                    { label: "Buried", count: matCard.c ? (matCard.c.buried || 0) : 0, dot: Colors.outline_variant, hi: false }
                                ]

                                delegate: Rectangle {
                                    id: mTile
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    implicitHeight: mTileCol.implicitHeight + 18
                                    radius: Motion.shapeMedium
                                    color: modelData.hi ? Colors.tertiary_container : Colors.surface_container_highest

                                    ColumnLayout {
                                        id: mTileCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.leftMargin: 12
                                        anchors.rightMargin: 12
                                        spacing: 2

                                        RowLayout {
                                            spacing: 6
                                            Rectangle {
                                                width: 8
                                                height: 8
                                                radius: Motion.shapeFull
                                                color: mTile.modelData.hi ? Colors.on_tertiary_container : mTile.modelData.dot
                                            }
                                            StyledText {
                                                role: "labelSmall"
                                                emphasized: true
                                                color: mTile.modelData.hi ? Colors.on_tertiary_container : Colors.on_surface_variant
                                                text: mTile.modelData.label
                                            }
                                        }

                                        RowLayout {
                                            spacing: 6
                                            StyledText {
                                                role: "titleLarge"
                                                emphasized: true
                                                color: mTile.modelData.hi ? Colors.on_tertiary_container : Colors.on_surface
                                                text: root.fmtNum(mTile.modelData.count)
                                            }
                                            StyledText {
                                                Layout.alignment: Qt.AlignBottom
                                                Layout.bottomMargin: 2
                                                role: "labelSmall"
                                                color: mTile.modelData.hi ? Colors.on_tertiary_container : Colors.on_surface_variant
                                                opacity: 0.8
                                                text: matCard.totalCards > 0
                                                    ? (Math.round(mTile.modelData.count * 100 / matCard.totalCards) + "%")
                                                    : "0%"
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Interval footer pills
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            InfoPill {
                                animate: !root.still
                                text: "Avg ivl " + (matCard.c && matCard.c.avgIvl ? Math.round(matCard.c.avgIvl) + "d" : "—")
                                container: Colors.secondary_container
                                content: Colors.on_secondary_container
                            }
                            InfoPill {
                                animate: !root.still
                                text: "Max ivl " + (matCard.c && matCard.c.maxIvl ? root.fmtNum(matCard.c.maxIvl) + "d" : "—")
                                container: Colors.surface_container_highest
                                content: Colors.on_surface_variant
                            }
                        }
                    }
                }
            }

            // ================================================================
            // 5. FUTURE DUE FORECAST (interactive stacked bar chart)
            // ================================================================
            Rectangle {
                id: futureCard
                Layout.fillWidth: true
                implicitHeight: futureCol.implicitHeight + 40
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_high

                Appear {
                    frameSpring: true
                    shown: root.shown && root.d !== null
                    delay: root.still ? 0 : 250
                    lift: root.still ? 0 : 16
                }

                readonly property var items: root.d && root.d.futureDue ? root.d.futureDue : []
                readonly property int maxVal: {
                    let m = 1;
                    for (let i = 0; i < items.length; i++)
                        if ((items[i].total || 0) > m) m = items[i].total;
                    return m;
                }
                readonly property int totalForecast: items.length > 0 ? (items[items.length - 1].cumulative || 0) : 0
                readonly property string readout: {
                    if (items.length === 0)
                        return "No upcoming reviews";
                    if (root.selectedFutureIdx >= 0 && root.selectedFutureIdx < items.length) {
                        const it = items[root.selectedFutureIdx];
                        return it.label + "  ·  " + root.fmtNum(it.total) + " due ("
                            + root.fmtNum(it.young) + " young, " + root.fmtNum(it.mature) + " mature)  ·  "
                            + root.fmtNum(it.cumulative) + " cum";
                    }
                    const avg = Math.round(totalForecast / Math.max(1, items.length));
                    return "Next " + items.length + "d  ·  " + root.fmtNum(totalForecast) + " total  ·  " + avg + " / day";
                }

                ColumnLayout {
                    id: futureCol
                    x: 22
                    y: 20
                    width: parent.width - 44
                    spacing: 14

                    // Header row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Icon {
                            name: "schedule"
                            size: 20
                            color: Colors.secondary
                        }
                        StyledText {
                            role: "titleMedium"
                            emphasized: true
                            color: Colors.on_surface
                            text: "Future Due"
                        }
                        Rectangle {
                            height: 28
                            implicitWidth: fReadTxt.implicitWidth + 20
                            radius: height / 2
                            color: Colors.surface_container_highest
                            SwapText {
                                id: fReadTxt
                                anchors.centerIn: parent
                                role: "labelMedium"
                                emphasized: true
                                color: Colors.on_surface
                                value: futureCard.readout
                            }
                        }
                        Item { Layout.fillWidth: true }

                        // Legend
                        Row {
                            spacing: 12
                            Row {
                                spacing: 5
                                Rectangle { width: 8; height: 8; radius: Motion.shapeFull; color: Colors.primary; anchors.verticalCenter: parent.verticalCenter }
                                StyledText { role: "labelSmall"; color: Colors.on_surface_variant; text: "Mature" }
                            }
                            Row {
                                spacing: 5
                                Rectangle { width: 8; height: 8; radius: Motion.shapeFull; color: Colors.secondary; anchors.verticalCenter: parent.verticalCenter }
                                StyledText { role: "labelSmall"; color: Colors.on_surface_variant; text: "Young" }
                            }
                        }
                    }

                    // Stacked bar chart canvas
                    Item {
                        id: fChart
                        Layout.fillWidth: true
                        implicitHeight: 148
                        readonly property real axisW: 36
                        readonly property real plotW: Math.max(1, width - axisW)
                        readonly property real plotH: height - 22

                        // Y-axis reference ticks (max & 50%)
                        Repeater {
                            model: [
                                { frac: 1.0, val: futureCard.maxVal },
                                { frac: 0.5, val: Math.round(futureCard.maxVal / 2) }
                            ]
                            delegate: Item {
                                required property var modelData
                                x: 0
                                y: Math.round(fChart.plotH * (1 - modelData.frac))
                                width: fChart.width
                                height: 1

                                StyledText {
                                    x: 0
                                    y: -7
                                    width: fChart.axisW - 8
                                    horizontalAlignment: Text.AlignRight
                                    role: "labelSmall"
                                    color: Colors.on_surface_variant
                                    opacity: 0.7
                                    text: root.fmtNum(parent.modelData.val)
                                }
                                Rectangle {
                                    x: fChart.axisW
                                    width: fChart.plotW
                                    height: 1
                                    color: Colors.surface_container_highest
                                }
                            }
                        }

                        // Baseline
                        Rectangle {
                            x: fChart.axisW
                            y: fChart.plotH
                            width: fChart.plotW
                            height: 2
                            radius: 1
                            color: Colors.surface_container_highest
                        }

                        // Bars
                        Item {
                            id: fBars
                            x: fChart.axisW
                            y: 0
                            width: fChart.plotW
                            height: fChart.plotH
                            readonly property int n: Math.max(1, futureCard.items.length)
                            readonly property real stepW: width / n
                            readonly property real gap: n > 60 ? 2 : (n > 35 ? 3 : 5)

                            Repeater {
                                model: futureCard.items
                                delegate: Item {
                                    id: fBarItem
                                    required property var modelData
                                    required property int index
                                    readonly property bool isSel: root.selectedFutureIdx === index
                                    readonly property bool hasSel: root.selectedFutureIdx >= 0
                                    readonly property real barW: Math.max(2, fBars.stepW - fBars.gap)
                                    readonly property real totH: futureCard.maxVal > 0
                                        ? Math.round((modelData.total || 0) / futureCard.maxVal * (fBars.height - 6)) : 0
                                    readonly property real matH: (modelData.total || 0) > 0
                                        ? Math.round((modelData.mature || 0) / modelData.total * totH) : 0
                                    readonly property real yngH: Math.max(0, totH - matH)

                                    x: Math.round(index * fBars.stepW)
                                    y: 0
                                    width: fBars.stepW
                                    height: fBars.height

                                    // Selected column subtle tonal backdrop
                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.rightMargin: fBars.gap
                                        radius: Motion.shapeSmall
                                        color: Colors.surface_container_highest
                                        opacity: fBarItem.isSel ? 0.75 : (fHover.hovered ? 0.35 : 0)
                                    }

                                    SpringValue {
                                        id: fMatAnim
                                        target: fBarItem.matH
                                        stiffness: 320
                                        ratio: 0.85
                                    }
                                    SpringValue {
                                        id: fYngAnim
                                        target: fBarItem.yngH
                                        stiffness: 320
                                        ratio: 0.85
                                    }

                                    // Stacked capsule column
                                    Item {
                                        x: 0
                                        width: fBarItem.barW
                                        height: fBars.height
                                        opacity: fBarItem.hasSel ? (fBarItem.isSel ? 1.0 : (fHover.hovered ? 0.85 : 0.45)) : (fHover.hovered ? 1.0 : 0.9)

                                        // Mature (bottom)
                                        Rectangle {
                                            readonly property real h: root.still ? fBarItem.matH : fMatAnim.value
                                            x: 0
                                            y: fBars.height - h
                                            width: parent.width
                                            height: Math.max(0, h)
                                            topLeftRadius: fBarItem.yngH > 0 ? 2 : Math.min(6, width / 2)
                                            topRightRadius: fBarItem.yngH > 0 ? 2 : Math.min(6, width / 2)
                                            bottomLeftRadius: 2
                                            bottomRightRadius: 2
                                            color: Colors.primary
                                            visible: h > 0.5
                                        }
                                        // Young (top)
                                        Rectangle {
                                            readonly property real mh: root.still ? fBarItem.matH : fMatAnim.value
                                            readonly property real yh: root.still ? fBarItem.yngH : fYngAnim.value
                                            x: 0
                                            y: fBars.height - mh - yh - (mh > 0.5 && yh > 0.5 ? 2 : 0)
                                            width: parent.width
                                            height: Math.max(0, yh)
                                            topLeftRadius: Math.min(6, width / 2)
                                            topRightRadius: Math.min(6, width / 2)
                                            bottomLeftRadius: mh > 0.5 ? 2 : 2
                                            bottomRightRadius: mh > 0.5 ? 2 : 2
                                            color: Colors.secondary
                                            visible: yh > 0.5
                                        }
                                    }

                                    HoverHandler {
                                        id: fHover
                                        cursorShape: Qt.PointingHandCursor
                                    }
                                    TapHandler {
                                        gesturePolicy: TapHandler.WithinBounds
                                        onTapped: root.selectedFutureIdx = (root.selectedFutureIdx === fBarItem.index) ? -1 : fBarItem.index
                                    }
                                }
                            }
                        }

                        // X-axis sparse labels (~6 ticks)
                        Repeater {
                            model: {
                                const n = futureCard.items.length;
                                if (n === 0) return [];
                                const ticks = 6;
                                const out = [];
                                for (let t = 0; t <= ticks; t++) {
                                    const idx = Math.min(n - 1, Math.round(t * (n - 1) / ticks));
                                    if (out.length === 0 || out[out.length - 1].idx !== idx)
                                        out.push({ idx: idx, label: futureCard.items[idx].label });
                                }
                                return out;
                            }
                            delegate: StyledText {
                                required property var modelData
                                readonly property real cx: fChart.axisW + (modelData.idx + 0.5) * (fChart.plotW / Math.max(1, futureCard.items.length))
                                x: Math.max(fChart.axisW, Math.min(fChart.width - implicitWidth, cx - implicitWidth / 2))
                                y: fChart.plotH + 6
                                role: "labelSmall"
                                color: Colors.on_surface_variant
                                opacity: 0.78
                                text: modelData.label
                            }
                        }
                    }
                }
            }

            // ================================================================
            // 6. REVIEW HISTORY (interactive Reviews / Time toggle bar chart)
            // ================================================================
            Rectangle {
                id: historyCard
                Layout.fillWidth: true
                implicitHeight: historyCol.implicitHeight + 40
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_high

                Appear {
                    frameSpring: true
                    shown: root.shown && root.d !== null
                    delay: root.still ? 0 : 290
                    lift: root.still ? 0 : 16
                }

                readonly property var items: root.d && root.d.history ? root.d.history : []
                readonly property bool timeMode: root.historyMode === "time"
                readonly property real maxVal: {
                    let m = 1;
                    for (let i = 0; i < items.length; i++) {
                        const v = timeMode ? (items[i].timeSec || 0) : (items[i].total || 0);
                        if (v > m) m = v;
                    }
                    return m;
                }
                readonly property string readout: {
                    if (items.length === 0)
                        return "No history in range";
                    if (root.selectedHistoryIdx >= 0 && root.selectedHistoryIdx < items.length) {
                        const it = items[root.selectedHistoryIdx];
                        const span = it.startKey === it.endKey ? it.endKey : (it.startKey.slice(5) + " – " + it.endKey.slice(5));
                        if (timeMode)
                            return span + "  ·  " + root.fmtDuration(it.timeSec) + "  ·  " + root.fmtNum(it.total) + " rev";
                        const passStr = it.passPct >= 0 ? ("  ·  " + root.fmtPct(it.passPct) + " pass") : "";
                        return span + "  ·  " + root.fmtNum(it.total) + " rev ("
                            + root.fmtNum(it.review) + " rev, " + root.fmtNum(it.learn) + " learn, "
                            + root.fmtNum(it.relearn) + " relearn)" + passStr;
                    }
                    let sumRev = 0, sumSec = 0;
                    for (let i = 0; i < items.length; i++) {
                        sumRev += (items[i].total || 0);
                        sumSec += (items[i].timeSec || 0);
                    }
                    return timeMode
                        ? (root.fmtDuration(sumSec) + " total  ·  " + root.fmtNum(sumRev) + " rev")
                        : (root.fmtNum(sumRev) + " reviews  ·  " + root.fmtDuration(sumSec));
                }

                ColumnLayout {
                    id: historyCol
                    x: 22
                    y: 20
                    width: parent.width - 44
                    spacing: 14

                    // Header row
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Icon {
                            name: "history"
                            size: 20
                            color: Colors.primary
                        }
                        StyledText {
                            role: "titleMedium"
                            emphasized: true
                            color: Colors.on_surface
                            text: "Review History"
                        }
                        Rectangle {
                            height: 28
                            implicitWidth: hReadTxt.implicitWidth + 20
                            radius: height / 2
                            color: Colors.surface_container_highest
                            SwapText {
                                id: hReadTxt
                                anchors.centerIn: parent
                                role: "labelMedium"
                                emphasized: true
                                color: Colors.on_surface
                                value: historyCard.readout
                            }
                        }
                        Item { Layout.fillWidth: true }

                        // Legend
                        Row {
                            spacing: 10
                            visible: !historyCard.timeMode
                            Row {
                                spacing: 5
                                Rectangle { width: 8; height: 8; radius: Motion.shapeFull; color: Colors.primary; anchors.verticalCenter: parent.verticalCenter }
                                StyledText { role: "labelSmall"; color: Colors.on_surface_variant; text: "Review" }
                            }
                            Row {
                                spacing: 5
                                Rectangle { width: 8; height: 8; radius: Motion.shapeFull; color: Colors.tertiary; anchors.verticalCenter: parent.verticalCenter }
                                StyledText { role: "labelSmall"; color: Colors.on_surface_variant; text: "Learn" }
                            }
                            Row {
                                spacing: 5
                                Rectangle { width: 8; height: 8; radius: Motion.shapeFull; color: Colors.error; anchors.verticalCenter: parent.verticalCenter }
                                StyledText { role: "labelSmall"; color: Colors.on_surface_variant; text: "Relearn" }
                            }
                        }

                        // Reviews | Time connected toggle
                        Row {
                            spacing: 2
                            ConnectedButton {
                                implicitHeight: 30
                                text: "Reviews"
                                position: "first"
                                showCheck: false
                                selected: !historyCard.timeMode
                                onClicked: root.historyMode = "reviews"
                            }
                            ConnectedButton {
                                implicitHeight: 30
                                text: "Time"
                                position: "last"
                                showCheck: false
                                selected: historyCard.timeMode
                                onClicked: root.historyMode = "time"
                            }
                        }
                    }

                    // Bar chart canvas
                    Item {
                        id: hChart
                        Layout.fillWidth: true
                        implicitHeight: 148
                        readonly property real axisW: 44
                        readonly property real plotW: Math.max(1, width - axisW)
                        readonly property real plotH: height - 22

                        // Y-axis reference ticks
                        Repeater {
                            model: [
                                { frac: 1.0, val: historyCard.maxVal },
                                { frac: 0.5, val: Math.round(historyCard.maxVal / 2) }
                            ]
                            delegate: Item {
                                required property var modelData
                                x: 0
                                y: Math.round(hChart.plotH * (1 - modelData.frac))
                                width: hChart.width
                                height: 1

                                StyledText {
                                    x: 0
                                    y: -7
                                    width: hChart.axisW - 8
                                    horizontalAlignment: Text.AlignRight
                                    role: "labelSmall"
                                    color: Colors.on_surface_variant
                                    opacity: 0.7
                                    text: historyCard.timeMode
                                        ? root.fmtDuration(parent.modelData.val)
                                        : root.fmtNum(parent.modelData.val)
                                }
                                Rectangle {
                                    x: hChart.axisW
                                    width: hChart.plotW
                                    height: 1
                                    color: Colors.surface_container_highest
                                }
                            }
                        }

                        // Baseline
                        Rectangle {
                            x: hChart.axisW
                            y: hChart.plotH
                            width: hChart.plotW
                            height: 2
                            radius: 1
                            color: Colors.surface_container_highest
                        }

                        // Bars
                        Item {
                            id: hBars
                            x: hChart.axisW
                            y: 0
                            width: hChart.plotW
                            height: hChart.plotH
                            readonly property int n: Math.max(1, historyCard.items.length)
                            readonly property real stepW: width / n
                            readonly property real gap: n > 34 ? 4 : 6

                            Repeater {
                                model: historyCard.items
                                delegate: Item {
                                    id: hBarItem
                                    required property var modelData
                                    required property int index
                                    readonly property bool isSel: root.selectedHistoryIdx === index
                                    readonly property bool hasSel: root.selectedHistoryIdx >= 0
                                    readonly property real barW: Math.max(3, hBars.stepW - hBars.gap)
                                    readonly property real totalH: {
                                        if (historyCard.maxVal <= 0) return 0;
                                        const v = historyCard.timeMode ? (modelData.timeSec || 0) : (modelData.total || 0);
                                        return Math.round(v / historyCard.maxVal * (hBars.height - 6));
                                    }
                                    readonly property real revH: (!historyCard.timeMode && (modelData.total || 0) > 0)
                                        ? Math.round((modelData.review || 0) / modelData.total * totalH) : 0
                                    readonly property real lrnH: (!historyCard.timeMode && (modelData.total || 0) > 0)
                                        ? Math.round((modelData.learn || 0) / modelData.total * totalH) : 0
                                    readonly property real relH: !historyCard.timeMode
                                        ? Math.max(0, totalH - revH - lrnH) : 0

                                    x: Math.round(index * hBars.stepW)
                                    y: 0
                                    width: hBars.stepW
                                    height: hBars.height

                                    Rectangle {
                                        anchors.fill: parent
                                        anchors.rightMargin: hBars.gap
                                        radius: Motion.shapeSmall
                                        color: Colors.surface_container_highest
                                        opacity: hBarItem.isSel ? 0.75 : (hHover.hovered ? 0.35 : 0)
                                    }

                                    SpringValue { id: hTotAnim; target: hBarItem.totalH; stiffness: 320; ratio: 0.85 }
                                    SpringValue { id: hRevAnim; target: hBarItem.revH; stiffness: 320; ratio: 0.85 }
                                    SpringValue { id: hLrnAnim; target: hBarItem.lrnH; stiffness: 320; ratio: 0.85 }
                                    SpringValue { id: hRelAnim; target: hBarItem.relH; stiffness: 320; ratio: 0.85 }

                                    Item {
                                        x: 0
                                        width: hBarItem.barW
                                        height: hBars.height
                                        opacity: hBarItem.hasSel ? (hBarItem.isSel ? 1.0 : (hHover.hovered ? 0.85 : 0.45)) : (hHover.hovered ? 1.0 : 0.9)

                                        // Time mode single capsule
                                        Rectangle {
                                            readonly property real th: root.still ? hBarItem.totalH : hTotAnim.value
                                            visible: historyCard.timeMode && th > 0.5
                                            x: 0
                                            y: hBars.height - th
                                            width: parent.width
                                            height: Math.max(0, th)
                                            topLeftRadius: Math.min(6, width / 2)
                                            topRightRadius: Math.min(6, width / 2)
                                            bottomLeftRadius: 2
                                            bottomRightRadius: 2
                                            color: Colors.tertiary
                                        }

                                        // Reviews mode stacked: Review (bottom) -> Learn (mid) -> Relearn (top)
                                        Rectangle {
                                            readonly property real rh: root.still ? hBarItem.revH : hRevAnim.value
                                            visible: !historyCard.timeMode && rh > 0.5
                                            x: 0
                                            y: hBars.height - rh
                                            width: parent.width
                                            height: Math.max(0, rh)
                                            topLeftRadius: (hBarItem.lrnH > 0 || hBarItem.relH > 0) ? 2 : Math.min(6, width / 2)
                                            topRightRadius: (hBarItem.lrnH > 0 || hBarItem.relH > 0) ? 2 : Math.min(6, width / 2)
                                            bottomLeftRadius: 2
                                            bottomRightRadius: 2
                                            color: Colors.primary
                                        }
                                        Rectangle {
                                            readonly property real rh: root.still ? hBarItem.revH : hRevAnim.value
                                            readonly property real lh: root.still ? hBarItem.lrnH : hLrnAnim.value
                                            visible: !historyCard.timeMode && lh > 0.5
                                            x: 0
                                            y: hBars.height - rh - lh - (rh > 0.5 ? 2 : 0)
                                            width: parent.width
                                            height: Math.max(0, lh)
                                            topLeftRadius: hBarItem.relH > 0 ? 2 : Math.min(6, width / 2)
                                            topRightRadius: hBarItem.relH > 0 ? 2 : Math.min(6, width / 2)
                                            bottomLeftRadius: 2
                                            bottomRightRadius: 2
                                            color: Colors.tertiary
                                        }
                                        Rectangle {
                                            readonly property real rh: root.still ? hBarItem.revH : hRevAnim.value
                                            readonly property real lh: root.still ? hBarItem.lrnH : hLrnAnim.value
                                            readonly property real eh: root.still ? hBarItem.relH : hRelAnim.value
                                            visible: !historyCard.timeMode && eh > 0.5
                                            x: 0
                                            y: hBars.height - rh - lh - eh - (rh > 0.5 ? 2 : 0) - (lh > 0.5 ? 2 : 0)
                                            width: parent.width
                                            height: Math.max(0, eh)
                                            topLeftRadius: Math.min(6, width / 2)
                                            topRightRadius: Math.min(6, width / 2)
                                            bottomLeftRadius: 2
                                            bottomRightRadius: 2
                                            color: Colors.error
                                        }
                                    }

                                    HoverHandler {
                                        id: hHover
                                        cursorShape: Qt.PointingHandCursor
                                    }
                                    TapHandler {
                                        gesturePolicy: TapHandler.WithinBounds
                                        onTapped: root.selectedHistoryIdx = (root.selectedHistoryIdx === hBarItem.index) ? -1 : hBarItem.index
                                    }
                                }
                            }
                        }

                        // X-axis sparse labels (~6 ticks)
                        Repeater {
                            model: {
                                const n = historyCard.items.length;
                                if (n === 0) return [];
                                const ticks = 6;
                                const out = [];
                                for (let t = 0; t <= ticks; t++) {
                                    const idx = Math.min(n - 1, Math.round(t * (n - 1) / ticks));
                                    if (out.length === 0 || out[out.length - 1].idx !== idx)
                                        out.push({ idx: idx, label: historyCard.items[idx].label });
                                }
                                return out;
                            }
                            delegate: StyledText {
                                required property var modelData
                                readonly property real cx: hChart.axisW + (modelData.idx + 0.5) * (hChart.plotW / Math.max(1, historyCard.items.length))
                                x: Math.max(hChart.axisW, Math.min(hChart.width - implicitWidth, cx - implicitWidth / 2))
                                y: hChart.plotH + 6
                                role: "labelSmall"
                                color: Colors.on_surface_variant
                                opacity: 0.78
                                text: modelData.label
                            }
                        }
                    }
                }
            }

            // ================================================================
            // 7. FSRS MEMORY STATE (Stability & Difficulty histograms)
            // ================================================================
            Rectangle {
                id: fsrsCard
                readonly property var f: root.d && root.d.fsrs ? root.d.fsrs : null
                visible: f !== null && f.enabled === true
                Layout.fillWidth: true
                implicitHeight: fsrsCol.implicitHeight + 40
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_high

                Appear {
                    frameSpring: true
                    shown: root.shown && fsrsCard.visible
                    delay: root.still ? 0 : 330
                    lift: root.still ? 0 : 16
                }

                readonly property var stabBuckets: f && f.stabilityBuckets ? f.stabilityBuckets : []
                readonly property var diffBuckets: f && f.difficultyBuckets ? f.difficultyBuckets : []
                readonly property int maxStab: {
                    let m = 1;
                    for (let i = 0; i < stabBuckets.length; i++)
                        if ((stabBuckets[i].count || 0) > m) m = stabBuckets[i].count;
                    return m;
                }
                readonly property int maxDiff: {
                    let m = 1;
                    for (let i = 0; i < diffBuckets.length; i++)
                        if ((diffBuckets[i].count || 0) > m) m = diffBuckets[i].count;
                    return m;
                }
                readonly property real drPct: f && f.desiredRetention > 0
                    ? (f.desiredRetention <= 1 ? f.desiredRetention * 100 : f.desiredRetention) : 0

                ColumnLayout {
                    id: fsrsCol
                    x: 22
                    y: 20
                    width: parent.width - 44
                    spacing: 14

                    // Header + summary pills
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Icon {
                            name: "auto_awesome"
                            size: 20
                            color: Colors.tertiary
                        }
                        StyledText {
                            role: "titleMedium"
                            emphasized: true
                            color: Colors.on_surface
                            text: "FSRS Memory State"
                        }
                        Item { Layout.fillWidth: true }

                        Row {
                            spacing: 6
                            InfoPill {
                                animate: !root.still
                                text: "Avg S " + (fsrsCard.f ? fsrsCard.f.avgStability : 0) + "d"
                                container: Colors.tertiary_container
                                content: Colors.on_tertiary_container
                            }
                            InfoPill {
                                animate: !root.still
                                text: "Med S " + (fsrsCard.f ? fsrsCard.f.medianStability : 0) + "d"
                                container: Colors.secondary_container
                                content: Colors.on_secondary_container
                            }
                            InfoPill {
                                animate: !root.still
                                text: "Avg D " + (fsrsCard.f ? fsrsCard.f.avgDifficulty : 0)
                                container: Colors.surface_container_highest
                                content: Colors.on_surface
                            }
                            InfoPill {
                                visible: fsrsCard.drPct > 0
                                animate: !root.still
                                text: "Target " + Math.round(fsrsCard.drPct) + "%"
                                container: Colors.primary_container
                                content: Colors.on_primary_container
                            }
                        }
                    }

                    // Side-by-side Stability & Difficulty histograms
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 16

                        // ---- Stability ----
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: 176
                            radius: Motion.shapeLarge
                            color: Colors.surface_container_highest

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 10

                                RowLayout {
                                    Layout.fillWidth: true
                                    StyledText {
                                        role: "labelLarge"
                                        emphasized: true
                                        color: Colors.on_surface
                                        text: "Stability"
                                    }
                                    Item { Layout.fillWidth: true }
                                    StyledText {
                                        role: "labelSmall"
                                        color: Colors.on_surface_variant
                                        text: "days until 90% recall"
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    spacing: 8

                                    Repeater {
                                        model: fsrsCard.stabBuckets
                                        delegate: Item {
                                            id: sBar
                                            required property var modelData
                                            required property int index
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            readonly property real targetH: fsrsCard.maxStab > 0
                                                ? Math.round((modelData.count || 0) / fsrsCard.maxStab * Math.max(1, height - 38)) : 0
                                            SpringValue { id: sAnim; target: sBar.targetH; stiffness: 320; ratio: 0.85 }
                                            readonly property real bh: root.still ? targetH : sAnim.value

                                            StyledText {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                y: Math.max(0, sBar.height - 20 - sBar.bh - implicitHeight - 3)
                                                role: "labelSmall"
                                                emphasized: true
                                                color: Colors.on_surface_variant
                                                text: sBar.modelData.count > 0 ? root.fmtNum(sBar.modelData.count) : ""
                                            }
                                            Rectangle {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                width: Math.min(44, parent.width - 4)
                                                y: sBar.height - 20 - sBar.bh
                                                height: Math.max(sBar.modelData.count > 0 ? 4 : 0, sBar.bh)
                                                topLeftRadius: 6
                                                topRightRadius: 6
                                                bottomLeftRadius: 3
                                                bottomRightRadius: 3
                                                color: sBar.index >= 3 ? Colors.tertiary : Colors.secondary
                                            }
                                            StyledText {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                anchors.bottom: parent.bottom
                                                role: "labelSmall"
                                                color: Colors.on_surface_variant
                                                text: sBar.modelData.label
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // ---- Difficulty ----
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: 176
                            radius: Motion.shapeLarge
                            color: Colors.surface_container_highest

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 14
                                spacing: 10

                                RowLayout {
                                    Layout.fillWidth: true
                                    StyledText {
                                        role: "labelLarge"
                                        emphasized: true
                                        color: Colors.on_surface
                                        text: "Difficulty"
                                    }
                                    Item { Layout.fillWidth: true }
                                    StyledText {
                                        role: "labelSmall"
                                        color: Colors.on_surface_variant
                                        text: "1 easy – 10 hard"
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    spacing: 6

                                    Repeater {
                                        model: fsrsCard.diffBuckets
                                        delegate: Item {
                                            id: dBar
                                            required property var modelData
                                            required property int index
                                            Layout.fillWidth: true
                                            Layout.fillHeight: true
                                            readonly property real targetH: fsrsCard.maxDiff > 0
                                                ? Math.round((modelData.count || 0) / fsrsCard.maxDiff * Math.max(1, height - 38)) : 0
                                            SpringValue { id: dAnim; target: dBar.targetH; stiffness: 320; ratio: 0.85 }
                                            readonly property real bh: root.still ? targetH : dAnim.value

                                            StyledText {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                y: Math.max(0, dBar.height - 20 - dBar.bh - implicitHeight - 3)
                                                role: "labelSmall"
                                                color: Colors.on_surface_variant
                                                text: dBar.modelData.count > 0 ? root.fmtNum(dBar.modelData.count) : ""
                                            }
                                            Rectangle {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                width: Math.min(28, parent.width - 2)
                                                y: dBar.height - 20 - dBar.bh
                                                height: Math.max(dBar.modelData.count > 0 ? 4 : 0, dBar.bh)
                                                topLeftRadius: 6
                                                topRightRadius: 6
                                                bottomLeftRadius: 3
                                                bottomRightRadius: 3
                                                color: dBar.index >= 7 ? Colors.error
                                                    : (dBar.index <= 2 ? Colors.tertiary : Colors.primary)
                                            }
                                            StyledText {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                anchors.bottom: parent.bottom
                                                role: "labelSmall"
                                                color: Colors.on_surface_variant
                                                text: dBar.modelData.label
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ================================================================
            // 8. HOURLY ACCURACY (24-hour interactive volume + retention chart)
            // ================================================================
            Rectangle {
                id: hourlyCard
                Layout.fillWidth: true
                implicitHeight: hourlyCol.implicitHeight + 40
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_high

                Appear {
                    frameSpring: true
                    shown: root.shown && root.d !== null
                    delay: root.still ? 0 : 370
                    lift: root.still ? 0 : 16
                }

                readonly property var items: root.d && root.d.hourly ? root.d.hourly : []
                readonly property int maxVol: {
                    let m = 1;
                    for (let i = 0; i < items.length; i++)
                        if ((items[i].reviews || 0) > m) m = items[i].reviews;
                    return m;
                }
                function fmtHour(h) {
                    return (h < 10 ? "0" : "") + h + ":00";
                }
                readonly property string readout: {
                    if (items.length === 0)
                        return "No hourly data";
                    if (root.selectedHourIdx >= 0 && root.selectedHourIdx < items.length) {
                        const it = items[root.selectedHourIdx];
                        if (!it.reviews)
                            return fmtHour(it.hour) + "  ·  No reviews";
                        const pctStr = it.pct >= 0 ? (root.fmtPct(it.pct) + " pass  ·  ") : "";
                        return fmtHour(it.hour) + "  ·  " + pctStr + root.fmtNum(it.reviews) + " reviews";
                    }
                    let peakIdx = -1, peakVol = 0, bestIdx = -1, bestPct = -1;
                    for (let i = 0; i < items.length; i++) {
                        if ((items[i].reviews || 0) > peakVol) {
                            peakVol = items[i].reviews;
                            peakIdx = i;
                        }
                        if ((items[i].totalReview || 0) >= 5 && (items[i].pct || 0) > bestPct) {
                            bestPct = items[i].pct;
                            bestIdx = i;
                        }
                    }
                    if (peakIdx < 0)
                        return "No reviews in range";
                    let out = "Peak " + fmtHour(peakIdx) + " (" + root.fmtNum(peakVol) + " rev)";
                    if (bestIdx >= 0)
                        out += "  ·  Best " + fmtHour(bestIdx) + " (" + root.fmtPct(bestPct) + ")";
                    return out;
                }

                ColumnLayout {
                    id: hourlyCol
                    x: 22
                    y: 20
                    width: parent.width - 44
                    spacing: 14

                    // Header
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10

                        Icon {
                            name: "timer"
                            size: 20
                            color: Colors.primary
                        }
                        StyledText {
                            role: "titleMedium"
                            emphasized: true
                            color: Colors.on_surface
                            text: "Hourly Accuracy"
                        }
                        Rectangle {
                            height: 28
                            implicitWidth: hrReadTxt.implicitWidth + 20
                            radius: height / 2
                            color: Colors.surface_container_highest
                            SwapText {
                                id: hrReadTxt
                                anchors.centerIn: parent
                                role: "labelMedium"
                                emphasized: true
                                color: Colors.on_surface
                                value: hourlyCard.readout
                            }
                        }
                        Item { Layout.fillWidth: true }

                        Row {
                            spacing: 12
                            Row {
                                spacing: 5
                                Rectangle { width: 8; height: 8; radius: Motion.shapeFull; color: Colors.primary; anchors.verticalCenter: parent.verticalCenter }
                                StyledText { role: "labelSmall"; color: Colors.on_surface_variant; text: "Accuracy %" }
                            }
                            Row {
                                spacing: 5
                                Rectangle { width: 8; height: 8; radius: Motion.shapeFull; color: Colors.surface_container_highest; anchors.verticalCenter: parent.verticalCenter }
                                StyledText { role: "labelSmall"; color: Colors.on_surface_variant; text: "Volume" }
                            }
                        }
                    }

                    // 24-hour chart canvas
                    Item {
                        id: hrChart
                        Layout.fillWidth: true
                        implicitHeight: 144
                        readonly property real axisW: 36
                        readonly property real plotW: Math.max(1, width - axisW)
                        readonly property real plotH: height - 22

                        // 100% and 50% reference ticks
                        Repeater {
                            model: [
                                { frac: 1.0, lbl: "100%" },
                                { frac: 0.5, lbl: "50%" }
                            ]
                            delegate: Item {
                                required property var modelData
                                x: 0
                                y: Math.round(hrChart.plotH * (1 - modelData.frac))
                                width: hrChart.width
                                height: 1

                                StyledText {
                                    x: 0
                                    y: -7
                                    width: hrChart.axisW - 6
                                    horizontalAlignment: Text.AlignRight
                                    role: "labelSmall"
                                    color: Colors.on_surface_variant
                                    opacity: 0.7
                                    text: parent.modelData.lbl
                                }
                                Rectangle {
                                    x: hrChart.axisW
                                    width: hrChart.plotW
                                    height: 1
                                    color: Colors.surface_container_highest
                                }
                            }
                        }

                        // Baseline
                        Rectangle {
                            x: hrChart.axisW
                            y: hrChart.plotH
                            width: hrChart.plotW
                            height: 2
                            radius: 1
                            color: Colors.surface_container_highest
                        }

                        // 24 hourly columns
                        Item {
                            id: hrBars
                            x: hrChart.axisW
                            y: 0
                            width: hrChart.plotW
                            height: hrChart.plotH
                            readonly property real stepW: width / 24
                            readonly property real gap: 6

                            Repeater {
                                model: hourlyCard.items
                                delegate: Item {
                                    id: hrItem
                                    required property var modelData
                                    required property int index
                                    readonly property bool isSel: root.selectedHourIdx === index
                                    readonly property bool hasSel: root.selectedHourIdx >= 0
                                    readonly property real barW: Math.max(6, hrBars.stepW - hrBars.gap)
                                    readonly property real volH: hourlyCard.maxVol > 0
                                        ? Math.round((modelData.reviews || 0) / hourlyCard.maxVol * (hrBars.height - 6)) : 0
                                    readonly property real accH: (modelData.pct !== undefined && modelData.pct >= 0)
                                        ? Math.round(modelData.pct / 100 * (hrBars.height - 6)) : 0

                                    x: Math.round(index * hrBars.stepW)
                                    y: 0
                                    width: hrBars.stepW
                                    height: hrBars.height

                                    SpringValue { id: volAnim; target: hrItem.volH; stiffness: 320; ratio: 0.85 }
                                    SpringValue { id: accAnim; target: hrItem.accH; stiffness: 320; ratio: 0.85 }

                                    Item {
                                        x: 0
                                        width: hrItem.barW
                                        height: hrBars.height
                                        opacity: hrItem.hasSel ? (hrItem.isSel ? 1.0 : (hrHover.hovered ? 0.85 : 0.45)) : (hrHover.hovered ? 1.0 : 0.9)

                                        // Background volume bar
                                        Rectangle {
                                            readonly property real vh: root.still ? hrItem.volH : volAnim.value
                                            visible: vh > 0.5
                                            x: 0
                                            y: hrBars.height - vh
                                            width: parent.width
                                            height: Math.max(0, vh)
                                            topLeftRadius: Math.min(6, width / 2)
                                            topRightRadius: Math.min(6, width / 2)
                                            bottomLeftRadius: 2
                                            bottomRightRadius: 2
                                            color: Colors.surface_container_highest
                                        }

                                        // Foreground accuracy capsule (slim inner bar)
                                        Rectangle {
                                            readonly property real ah: root.still ? hrItem.accH : accAnim.value
                                            visible: ah > 0.5
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            width: Math.max(4, Math.round(parent.width * 0.48))
                                            y: hrBars.height - ah
                                            height: Math.max(0, ah)
                                            topLeftRadius: width / 2
                                            topRightRadius: width / 2
                                            bottomLeftRadius: 2
                                            bottomRightRadius: 2
                                            color: hrItem.modelData.pct >= 85 ? Colors.primary
                                                : (hrItem.modelData.pct >= 75 ? Colors.secondary : Colors.error)
                                        }
                                    }

                                    HoverHandler {
                                        id: hrHover
                                        cursorShape: Qt.PointingHandCursor
                                    }
                                    TapHandler {
                                        gesturePolicy: TapHandler.WithinBounds
                                        onTapped: root.selectedHourIdx = (root.selectedHourIdx === hrItem.index) ? -1 : hrItem.index
                                    }
                                }
                            }
                        }

                        // X-axis labels every 3 hours (00, 03, 06, ..., 21, 23)
                        Repeater {
                            model: [0, 3, 6, 9, 12, 15, 18, 21, 23]
                            delegate: StyledText {
                                required property int modelData
                                readonly property real cx: hrChart.axisW + (modelData + 0.5) * (hrChart.plotW / 24)
                                x: Math.max(hrChart.axisW, Math.min(hrChart.width - implicitWidth, cx - implicitWidth / 2))
                                y: hrChart.plotH + 6
                                role: "labelSmall"
                                color: Colors.on_surface_variant
                                opacity: 0.78
                                text: (modelData < 10 ? "0" : "") + modelData
                            }
                        }
                    }
                }
            }
        }
    }
    }
}
