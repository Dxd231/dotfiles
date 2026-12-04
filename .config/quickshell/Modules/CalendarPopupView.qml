pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// The calendar panel (handle: CalendarPopup), two panes. Left, an M3 Expressive date picker: a primary circle that springs
// between days, today on a tonal circle, a month name that rolls, cells that pop in along the diagonal, up to three
// event dots under each day and days off in tertiary. Tapping the month name zooms out to the year's months, then to a
// page of twelve years; picking zooms back in, and the primary circle stretches into the picked pill on the way.
// The wheel flips pages; keys move the day (see onKey). Weeks can start on Monday and show ISO week numbers.
// Right, the picked day (CalendarAgenda: date, lunar date, day off, its events, the event form) and its weather
// (CalendarWeather, folded away while the form is up), or the settings sheet (CalendarSettings).
BarPopup {
    id: win

    WlrLayershell.namespace: "quickshell:calendar_popup"
    panelWidth: 760
    // the day pane's sections collapse in and out, so the panel follows the body instead of springing again
    followBody: true

    readonly property int leftWidth: 360

    property var today: new Date()
    property var selectedDate: new Date()
    // the month on show: set once (not bound to `today`, which ticks every second and would rebuild the grid)
    property var viewDate: { const n = new Date(); return new Date(n.getFullYear(), n.getMonth(), 1); }
    readonly property var gridCells: buildGrid(viewDate, Calendar.mondayStart)

    // 0 days, 1 the year's months, 2 a page of twelve years
    property int zoom: 0
    // the settings sheet is up in place of the day
    property bool settings: false

    // with week numbers on, the days shrink a little to make room for the column, so the pane keeps its width
    readonly property real cell: cellSv.value
    readonly property real weekW: weekSv.value
    readonly property int gap: 4
    readonly property int headH: 36
    readonly property real gridW: weekW + 7 * cell + 6 * gap
    readonly property real gridH: headH + 6 * cell + 5 * gap
    SpringValue { id: cellSv; target: Calendar.weekNumbers ? 40 : 44; stiffness: 700; ratio: 0.9; epsilon: 0.05 }
    SpringValue { id: weekSv; target: Calendar.weekNumbers ? 28 + 4 : 0; stiffness: 700; ratio: 0.9; epsilon: 0.05 }

    readonly property int selIndex: gridCells.findIndex(c => isSameDay(c.date, selectedDate))
    readonly property int todayIndex: gridCells.findIndex(c => isSameDay(c.date, today))
    // the first year on the twelve-year page
    readonly property int pageYear: Math.floor(viewDate.getFullYear() / 12) * 12
    // the clock part of the popup is "away from today" when the picker has moved off it
    readonly property bool offToday: zoom !== 0 || !isSameDay(selectedDate, today) || viewDate.getMonth() !== today.getMonth() || viewDate.getFullYear() !== today.getFullYear()

    // page change: direction of travel, pop-in progress per zoom level and the slide offset
    property int monthDir: 1
    property real monthPhase: 1
    property real monthsPhase: 1
    property real yearsPhase: 1
    readonly property real slide: slideSv.value
    property int _prevKey: pageKey(viewDate, zoom)

    function cellX(i) { return weekW + (i % 7) * (cell + gap); }
    function cellY(i) { return headH + Math.floor(i / 7) * (cell + gap); }
    // the zoomed-out grids: three columns, four rows, a pill in the middle of each slot
    readonly property real slotW: (gridW - 2 * gap) / 3
    readonly property real slotH: (gridH - 3 * gap) / 4
    readonly property real pillW: slotW - 8
    readonly property int pillH: 48
    function pillX(i) { return (i % 3) * (slotW + gap) + 4; }
    function pillY(i) { return Math.floor(i / 3) * (slotH + gap) + (slotH - pillH) / 2; }
    // overshooting ease for the per-cell pop
    function backOut(p) { const c1 = 2.2, c3 = c1 + 1; return 1 + c3 * Math.pow(p - 1, 3) + c1 * Math.pow(p - 1, 2); }

    function pageKey(vd, z) {
        return z === 0 ? vd.getFullYear() * 12 + vd.getMonth() : z === 1 ? vd.getFullYear() : Math.floor(vd.getFullYear() / 12);
    }
    function reset() {
        today = new Date();
        selectedDate = new Date();
        setZoom(0);
        viewDate = new Date(today.getFullYear(), today.getMonth(), 1);
    }
    // a page back or forward: a month, a year or twelve years
    function page(delta) {
        const step = zoom === 0 ? 1 : zoom === 1 ? 12 : 144;
        viewDate = new Date(viewDate.getFullYear(), viewDate.getMonth() + delta * step, 1);
    }
    function shiftMonth(delta) { page(delta); }
    function isSameDay(a, b) {
        return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate();
    }
    function buildGrid(vd, mondayStart) {
        const year = vd.getFullYear(), month = vd.getMonth();
        const first = (new Date(year, month, 1).getDay() + (mondayStart ? 6 : 0)) % 7;
        const cells = [];
        for (let i = 0; i < 42; i++) {
            const d = new Date(year, month, 1 - first + i);
            cells.push({ date: d, inMonth: d.getMonth() === month });
        }
        return cells;
    }
    // ISO 8601 week number: the week belongs to the year its Thursday falls in
    function isoWeek(d) {
        const t = new Date(d.getFullYear(), d.getMonth(), d.getDate() + 3 - (d.getDay() + 6) % 7);
        const jan4 = new Date(t.getFullYear(), 0, 4);
        return 1 + Math.round(((t - jan4) / 86400000 - 3 + (jan4.getDay() + 6) % 7) / 7);
    }

    // zooming out rolls the header up, zooming in rolls it down; the level coming in pops its cells in
    function setZoom(z) {
        if (z === zoom)
            return;
        monthDir = z > zoom ? 1 : -1;
        zoom = z;
        _prevKey = pageKey(viewDate, z);
        (z === 0 ? monthAnim : z === 1 ? monthsAnim : yearsAnim).restart();
    }
    function zoomOut() { setZoom(zoom === 2 ? 0 : zoom + 1); }
    function pickMonth(m) {
        viewDate = new Date(viewDate.getFullYear(), m, 1);
        setZoom(0);
    }
    function pickYear(y) {
        viewDate = new Date(y, viewDate.getMonth(), 1);
        setZoom(1);
    }

    // show a day (a reminder's "Open", IPC); the month follows
    function showDay(key) {
        const d = Calendar.dateOf(key);
        selectedDate = d;
        setZoom(0);
        closeSettings();
        viewDate = new Date(d.getFullYear(), d.getMonth(), 1);
    }
    // the event form on a day
    function newEvent(key) {
        showDay(key);
        agenda.newEvent();
    }
    function openSettings() {
        agenda.closeForm();
        settings = true;
    }
    function closeSettings() {
        if (!settings)
            return;
        settings = false;
        keys.forceActiveFocus();
    }

    // the picked day moves; the month follows when it leaves the page
    function pickDay(d) {
        selectedDate = d;
        if (d.getMonth() !== viewDate.getMonth() || d.getFullYear() !== viewDate.getFullYear())
            viewDate = new Date(d.getFullYear(), d.getMonth(), 1);
    }
    function moveDays(n) {
        pickDay(new Date(selectedDate.getFullYear(), selectedDate.getMonth(), selectedDate.getDate() + n));
    }
    // the same day a month or a year away, held to the end of a shorter month
    function moveMonths(n) {
        const y = selectedDate.getFullYear(), m = selectedDate.getMonth() + n;
        const last = new Date(y, m + 1, 0).getDate();
        pickDay(new Date(y, m, Math.min(selectedDate.getDate(), last)));
    }

    // Keys (after the first click into the panel, the layer is OnDemand):
    // ←→ a day, ↑↓ a week, PgUp/PgDn a month, Shift+PgUp/PgDn a year, T today, N a new event, Enter the first event,
    // Esc zooms back in, then closes the panel. Zoomed out, the arrows move the month or year and Enter picks it.
    function onKey(e) {
        if (agenda.editing || settings) {
            e.accepted = false;
            return;
        }
        const shift = (e.modifiers & Qt.ShiftModifier) !== 0;
        const k = e.key;
        let handled = true;
        if (zoom > 0) {
            const step = zoom === 1 ? 1 : 12;
            if (k === Qt.Key_Left || k === Qt.Key_Right || k === Qt.Key_Up || k === Qt.Key_Down) {
                const n = k === Qt.Key_Left ? -1 : k === Qt.Key_Right ? 1 : k === Qt.Key_Up ? -3 : 3;
                viewDate = new Date(viewDate.getFullYear(), viewDate.getMonth() + n * step, 1);
            } else if (k === Qt.Key_PageUp || k === Qt.Key_PageDown) {
                page(k === Qt.Key_PageUp ? -1 : 1);
            } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
                setZoom(zoom - 1);
            } else if (k === Qt.Key_Escape) {
                setZoom(0);
            } else if (k === Qt.Key_T) {
                reset();
            } else {
                handled = false;
            }
        } else if (k === Qt.Key_Left || k === Qt.Key_Right) {
            moveDays(k === Qt.Key_Left ? -1 : 1);
        } else if (k === Qt.Key_Up || k === Qt.Key_Down) {
            moveDays(k === Qt.Key_Up ? -7 : 7);
        } else if (k === Qt.Key_PageUp || k === Qt.Key_PageDown) {
            moveMonths((k === Qt.Key_PageUp ? -1 : 1) * (shift ? 12 : 1));
        } else if (k === Qt.Key_T) {
            reset();
        } else if (k === Qt.Key_N) {
            agenda.newEvent();
        } else if (k === Qt.Key_Return || k === Qt.Key_Enter) {
            agenda.openFirst();
        } else {
            handled = false;
        }
        e.accepted = handled;
    }

    onIsOpenChanged: {
        if (!isOpen) {
            settings = false;
            return;
        }
        reset();
        monthDir = 1;
        monthAnim.restart();
        Calendar.refreshIfStale();
        Qt.callLater(() => keys.forceActiveFocus());
    }

    // a new page: remember which way we went, pop the cells in and throw the grid sideways
    onViewDateChanged: {
        const key = pageKey(viewDate, zoom);
        if (key === _prevKey)
            return;
        monthDir = key > _prevKey ? 1 : -1;
        _prevKey = key;
        (zoom === 0 ? monthAnim : zoom === 1 ? monthsAnim : yearsAnim).restart();
        slideSv.jump(monthDir * 44);
        slideSv.target = 0;
    }
    // a week that starts on another day is a new grid: pop it in again
    Connections {
        target: Calendar
        function onMondayStartChanged() { monthAnim.restart(); }
    }
    // the grid's sideways throw on a page change (default spatial spring)
    SpringValue {
        id: slideSv
        stiffness: 380
        ratio: 0.8
        epsilon: 0.1
    }
    NumberAnimation { id: monthAnim; target: win; property: "monthPhase"; from: 0; to: 1; duration: 700 }
    NumberAnimation { id: monthsAnim; target: win; property: "monthsPhase"; from: 0; to: 1; duration: 600 }
    NumberAnimation { id: yearsAnim; target: win; property: "yearsPhase"; from: 0; to: 1; duration: 600 }

    // only keeps the today burst and the relative chip honest across midnight
    Timer {
        interval: 60000
        running: win.isOpen
        repeat: true
        onTriggered: win.today = new Date()
    }

    // the form or the settings sheet going away hands the keys back to the grid
    Connections {
        target: agenda
        function onEditingChanged() {
            if (!agenda.editing)
                keys.forceActiveFocus();
        }
    }

    // the panes take the panel's keys (an Esc they leave alone falls through to the panel, which closes)
    RowLayout {
        id: keys
        Layout.fillWidth: true
        spacing: 20
        focus: true
        Keys.onPressed: e => win.onKey(e)

        // ---- left pane: the month ----
        ColumnLayout {
            Layout.preferredWidth: win.leftWidth
            Layout.maximumWidth: win.leftWidth
            Layout.alignment: Qt.AlignTop
            spacing: 12

            // ---- month bar ----
            RowLayout {
                Layout.fillWidth: true
                spacing: 4

                // the month name (or the year, or the twelve years) as a button that zooms out: the name rolls up
                // or down with the direction of travel; the year beside it folds away once zoomed out. The pill
                // springs to its words, which sit on the left pad and are clipped, the arrow rides the live edge.
                Clickable {
                    id: monthRoll
                    readonly property string target: win.zoom === 0 ? Qt.formatDate(win.viewDate, "MMMM")
                        : win.zoom === 1 ? String(win.viewDate.getFullYear()) : win.pageYear + "–" + (win.pageYear + 11)
                    property string shown: target
                    readonly property real labelH: monthNow.implicitHeight

                    implicitHeight: 44
                    implicitWidth: headW.value
                    // never wider than what the buttons leave (the words clip rather than push the pane)
                    Layout.maximumWidth: win.leftWidth - 3 * 40 - 4 * 4
                    clip: true
                    color: Colors.surface_container_highest
                    contentColor: Colors.on_surface
                    restRadius: height / 2
                    pressedRadius: Motion.shapeMedium
                    onClicked: win.zoomOut()
                    SpringValue { id: headW; target: 16 + clipW.target + yearW.target + 4 + 20 + 12; stiffness: 800; ratio: 0.6; epsilon: 0.2 }

                    onTargetChanged: {
                        if (target === shown)
                            return;
                        monthNext.text = target;
                        monthShift.restart();
                    }

                    Row {
                        x: 16
                        anchors.verticalCenter: parent.verticalCenter
                        height: monthRoll.labelH

                        Item {
                            id: monthClip
                            height: monthRoll.labelH
                            clip: true
                            // wide enough for whichever label is on show, springing between widths
                            width: clipW.value
                            SpringValue { id: clipW; target: Math.max(monthNow.implicitWidth, monthShift.running ? monthNext.implicitWidth : 0); stiffness: 800; ratio: 0.6; epsilon: 0.2 }

                            StyledText {
                                id: monthNow
                                role: "titleLarge"
                                emphasized: true
                                preset: "editorial"
                                active: monthRoll.hovered || monthRoll.pressed
                                text: monthRoll.shown
                            }
                            StyledText {
                                id: monthNext
                                role: "titleLarge"
                                emphasized: true
                                preset: "editorial"
                                active: monthRoll.hovered || monthRoll.pressed
                                visible: monthShift.running
                                y: win.monthDir * monthRoll.labelH
                            }
                        }
                        Item {
                            height: monthRoll.labelH
                            width: yearW.value
                            clip: true
                            SpringValue { id: yearW; target: win.zoom === 0 ? 8 + yearText.implicitWidth : 0; stiffness: 800; ratio: 0.6; epsilon: 0.2 }
                            StyledText {
                                id: yearText
                                x: 8
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleMedium"
                                emphasized: true
                                preset: "badge"
                                color: Colors.primary
                                opacity: win.zoom === 0 ? 1 : 0
                                Behavior on opacity { Fade {} }
                                text: Qt.formatDate(win.viewDate, "yyyy")
                            }
                        }
                    }
                    // points down while there is a level further out, up on the last one (a tap comes back in)
                    Icon {
                        anchors.right: parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        name: "expand_more"
                        size: 20
                        color: Colors.primary
                        rotation: arrowTurn.value
                        SpringValue { id: arrowTurn; target: win.zoom === 2 ? 180 : 0; stiffness: 800; ratio: 0.6; epsilon: 0.1 }
                    }
                    ParallelAnimation {
                        id: monthShift
                        NumberAnimation { target: monthNow; property: "y"; from: 0; to: -win.monthDir * monthRoll.labelH; duration: Motion.expressiveFastSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveFastSpatial }
                        NumberAnimation { target: monthNext; property: "y"; from: win.monthDir * monthRoll.labelH; to: 0; duration: Motion.expressiveFastSpatialDuration; easing.type: Easing.BezierSpline; easing.bezierCurve: Motion.expressiveFastSpatial }
                        onFinished: {
                            monthRoll.shown = monthNext.text;
                            monthNow.y = 0;
                        }
                    }
                }
                Item { Layout.fillWidth: true }

                // pops in only while the picker is away from today, and takes no room while it is on it
                Collapse {
                    Layout.alignment: Qt.AlignVCenter
                    horizontal: true
                    open: win.offToday
                    gap: 0
                    frameSpring: true
                    IconButton {
                        icon: "today"
                        style: "tonal"
                        enabled: win.offToday
                        scale: todayPop.value
                        SpringValue { id: todayPop; target: win.offToday ? 1 : 0.4; stiffness: 380; ratio: 0.8; epsilon: 0.002 }
                        Tooltip { text: "Today"; below: true }
                        onClicked: win.reset()
                    }
                }
                IconButton { icon: "chevron_left"; style: "tonal"; Tooltip { text: "Previous"; below: true } onClicked: win.page(-1) }
                IconButton { icon: "chevron_right"; style: "tonal"; Tooltip { text: "Next"; below: true } onClicked: win.page(1) }
            }

            // ---- the grid: days, or the year's months, or twelve years ----
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: win.gridH + 16
                radius: Motion.shapeLargeIncreased
                color: Colors.surface_container_highest
                clip: true

                // the wheel flips pages, one per notch (a touchpad's small steps add up)
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.NoButton
                    property real acc: 0
                    onWheel: w => {
                        acc += w.angleDelta.y !== 0 ? w.angleDelta.y : w.angleDelta.x;
                        while (Math.abs(acc) >= 120) {
                            win.page(acc > 0 ? -1 : 1);
                            acc -= acc > 0 ? 120 : -120;
                        }
                    }
                }

                Item {
                    x: (parent.width - win.gridW) / 2
                    y: 8
                    width: win.gridW
                    height: win.gridH

                    // the selection: one primary shape that glides to the picked day, month or year, a circle the
                    // size of a day that stretches into a pill when zoomed out (fast spatial spring)
                    Rectangle {
                        id: blob
                        readonly property int idx: win.zoom === 0 ? Math.max(0, win.selIndex) : win.zoom === 1 ? win.viewDate.getMonth() : win.viewDate.getFullYear() - win.pageYear
                        width: blobW.value
                        height: blobH.value
                        radius: height / 2
                        color: Colors.primary
                        x: blobX.value + win.slide
                        y: blobY.value
                        scale: blobScale.value
                        SpringValue { id: blobX; target: win.zoom === 0 ? win.cellX(blob.idx) : win.pillX(blob.idx); stiffness: 800; ratio: 0.6; epsilon: 0.2 }
                        SpringValue { id: blobY; target: win.zoom === 0 ? win.cellY(blob.idx) : win.pillY(blob.idx); stiffness: 800; ratio: 0.6; epsilon: 0.2 }
                        SpringValue { id: blobW; target: win.zoom === 0 ? win.cell : win.pillW; stiffness: 800; ratio: 0.6; epsilon: 0.2 }
                        SpringValue { id: blobH; target: win.zoom === 0 ? win.cell : win.pillH; stiffness: 800; ratio: 0.6; epsilon: 0.2 }
                        SpringValue { id: blobScale; target: win.zoom !== 0 || win.selIndex >= 0 ? 1 : 0; stiffness: 380; ratio: 0.8 }
                    }

                    // ---- days ----
                    ZoomLayer {
                        level: 0

                        // the weekday letters (and the week column's head), still while the days slide
                        Row {
                            x: win.weekW
                            spacing: win.gap
                            Repeater {
                                model: Calendar.mondayStart ? ["M", "T", "W", "T", "F", "S", "S"] : ["S", "M", "T", "W", "T", "F", "S"]
                                delegate: StyledText {
                                    required property string modelData
                                    width: win.cell
                                    height: 32
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    role: "labelLarge"
                                    emphasized: true
                                    preset: "eyebrow"
                                    color: Colors.primary
                                    text: modelData
                                }
                            }
                        }
                        StyledText {
                            width: 28
                            height: 32
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            role: "labelSmall"
                            color: Colors.on_surface_variant
                            opacity: win.weekW / 32
                            visible: opacity > 0
                            text: "Wk"
                        }

                        Item {
                            anchors.fill: parent
                            transform: Translate { x: win.slide }

                            // ISO week numbers down the left, one per row
                            Repeater {
                                model: 6
                                delegate: StyledText {
                                    required property int index
                                    // the row's Monday names the week
                                    readonly property var monday: win.gridCells[index * 7 + (Calendar.mondayStart ? 0 : 1)].date
                                    y: win.cellY(index * 7)
                                    width: 28
                                    height: win.cell
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    role: "labelMedium"
                                    color: Colors.on_surface_variant
                                    opacity: (win.weekW / 32) * Math.min(1, win.monthPhase * 2.5)
                                    visible: opacity > 0
                                    text: win.isoWeek(monday)
                                }
                            }

                            Repeater {
                                model: win.gridCells
                                delegate: Clickable {
                                    id: day
                                    required property var modelData
                                    required property int index
                                    readonly property bool isToday: win.isSameDay(modelData.date, win.today)
                                    readonly property bool isSelected: index === win.selIndex
                                    readonly property string key: Calendar.keyOf(modelData.date)
                                    readonly property bool isHoliday: Calendar.holidayOn(key) !== null
                                    // up to three event colours (a day off's comes first)
                                    readonly property var dots: Calendar.dotsOn(key)
                                    // staggered along the diagonal, one progress value for the whole grid
                                    readonly property real delay: (index % 7 + Math.floor(index / 7)) / 11
                                    readonly property real p: Math.max(0, Math.min(1, (win.monthPhase - delay * 0.45) / 0.55))

                                    x: win.cellX(index)
                                    y: win.cellY(index)
                                    width: win.cell
                                    height: win.cell
                                    restRadius: width / 2
                                    pressedRadius: Motion.shapeMedium
                                    // today uses the sculpted cookie9 medallion below (fades/scales out as selection lands)
                                    color: Qt.alpha(Colors.secondary_container, 0)
                                    contentColor: isSelected ? Colors.on_primary : isToday ? Colors.on_secondary_container : isHoliday ? Colors.tertiary : Colors.on_surface
                                    scale: win.backOut(p)
                                    opacity: (modelData.inMonth ? 1 : Motion.disabledContent) * Math.min(1, p * 2.5)
                                    onClicked: win.pickDay(modelData.date)

                                    MorphShape {
                                        anchors.centerIn: parent
                                        width: day.width
                                        height: day.height
                                        shape: "cookie9"
                                        color: Colors.secondary_container
                                        visible: day.isToday && opacity > 0.01
                                        opacity: day.isToday && !day.isSelected ? 1 : 0
                                        SpringValue { id: todayS; target: day.isToday && !day.isSelected ? 1 : 0.72; stiffness: 800; ratio: 0.6; epsilon: 0.002 }
                                        scale: todayS.value
                                        Behavior on opacity { Fade {} }
                                    }

                                    StyledText {
                                        anchors.centerIn: parent
                                        role: day.isSelected || day.isToday ? "titleMedium" : "bodyLarge"
                                        emphasized: day.isSelected || day.isToday
                                        active: day.isSelected || day.isToday
                                        roundness: day.isSelected ? 100 : day.isToday ? 70 : 0
                                        color: day.contentColor
                                        text: day.modelData.date.getDate()
                                    }
                                    // the day's events as small dots under the number; on the selection they take its content colour
                                    Row {
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: parent.height - 9
                                        spacing: 3
                                        Repeater {
                                            model: day.dots
                                            delegate: Rectangle {
                                                required property int modelData
                                                width: 4
                                                height: 4
                                                radius: Motion.shapeFull
                                                color: day.isSelected ? Colors.on_primary : Calendar.colorOf(modelData)
                                                Behavior on color { ColorFade {} }
                                                Appear { from: 0.2; lift: 0; frameSpring: true; instant: win.monthPhase < 1 }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---- the year's months ----
                    ZoomLayer {
                        level: 1
                        Item {
                            anchors.fill: parent
                            transform: Translate { x: win.slide }
                            Repeater {
                                model: 12
                                delegate: ZoomPill {
                                    required property int index
                                    i: index
                                    phase: win.monthsPhase
                                    label: Qt.formatDate(new Date(2000, index, 1), "MMM")
                                    isSelected: index === win.viewDate.getMonth()
                                    isCurrent: index === win.today.getMonth() && win.viewDate.getFullYear() === win.today.getFullYear()
                                    onClicked: win.pickMonth(index)
                                }
                            }
                        }
                    }

                    // ---- twelve years ----
                    ZoomLayer {
                        level: 2
                        Item {
                            anchors.fill: parent
                            transform: Translate { x: win.slide }
                            Repeater {
                                model: 12
                                delegate: ZoomPill {
                                    required property int index
                                    i: index
                                    phase: win.yearsPhase
                                    label: String(win.pageYear + index)
                                    isSelected: win.pageYear + index === win.viewDate.getFullYear()
                                    isCurrent: win.pageYear + index === win.today.getFullYear()
                                    onClicked: win.pickYear(win.pageYear + index)
                                }
                            }
                        }
                    }
                }
            }

            CalendarUpcoming {
                Layout.fillWidth: true
                today: win.today
                selectedDate: win.selectedDate
                active: win.isOpen
                onDayPicked: key => win.showDay(key)
            }
        }

        // ---- right pane: the picked day, then its weather (now, forecast or recorded; folds away on days with nothing),
        // or the settings sheet. A fixed width, so a wide row inside can never push the panel past its edge ----
        ColumnLayout {
            readonly property real paneWidth: win.panelWidth - win.padding * 2 - win.leftWidth - 20
            Layout.preferredWidth: paneWidth
            Layout.maximumWidth: paneWidth
            Layout.alignment: Qt.AlignTop
            spacing: 0

            Collapse {
                open: !win.settings
                frameSpring: true

                CalendarAgenda {
                    id: agenda
                    date: win.selectedDate
                    today: win.today
                    active: win.isOpen && !win.settings
                    onSettingsRequested: win.openSettings()
                }
            }
            Collapse {
                open: win.settings
                frameSpring: true

                CalendarSettings {
                    active: win.isOpen && win.settings
                    onDone: win.closeSettings()
                }
            }
            Collapse {
                // the event form and the settings take the pane's height for themselves
                open: weather.kind !== "none" && !agenda.editing && !win.settings
                gap: 12
                frameSpring: true

                CalendarWeather {
                    id: weather
                    date: win.selectedDate
                    today: win.today
                    active: win.isOpen
                }
            }
        }
    }

    // one zoom level's grid: in front and still when it is the level on show; the others fade, the one further out
    // swelling past and the one further in shrinking away
    component ZoomLayer: Item {
        id: zl
        property int level
        readonly property bool current: win.zoom === level
        anchors.fill: parent
        opacity: current ? 1 : 0
        Behavior on opacity { Fade {} }
        visible: opacity > 0.01
        enabled: current
        scale: zlScale.value
        SpringValue { id: zlScale; target: zl.current ? 1 : zl.level < win.zoom ? 0.85 : 1.15; stiffness: 380; ratio: 0.8; epsilon: 0.002 }
    }

    // a month or a year when zoomed out: a pill in its slot, popping in along the diagonal; the current one on a
    // tonal pill like today
    component ZoomPill: Clickable {
        id: zp
        property int i
        property real phase: 1
        property string label
        property bool isSelected
        property bool isCurrent
        readonly property real p: Math.max(0, Math.min(1, (phase - ((i % 3) + Math.floor(i / 3)) / 5 * 0.45) / 0.55))

        x: win.pillX(i)
        y: win.pillY(i)
        width: win.pillW
        height: win.pillH
        restRadius: height / 2
        pressedRadius: Motion.shapeMedium
        color: isCurrent && !isSelected ? Colors.secondary_container : Qt.alpha(Colors.secondary_container, 0)
        contentColor: isSelected ? Colors.on_primary : isCurrent ? Colors.on_secondary_container : Colors.on_surface
        scale: win.backOut(p)
        opacity: Math.min(1, p * 2.5)

        StyledText {
            anchors.centerIn: parent
            role: "titleMedium"
            emphasized: zp.isSelected || zp.isCurrent
            active: zp.isSelected || zp.isCurrent
            roundness: zp.isSelected ? 100 : 40
            color: zp.contentColor
            text: zp.label
        }
    }
}
