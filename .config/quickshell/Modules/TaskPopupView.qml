pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Task panel opened from the bar chip. Left: your daily tasks (tick today with the check, hold the
// avatar to reorder) and a form to create or edit one. Right: the selected task's streak stats and
// a GitHub-style heatmap; click a day to tick it, right-click for a note, a count or a rest day.
BarPopup {
    id: win

    WlrLayershell.namespace: "quickshell:calendar_popup"
    panelWidth: 848
    spacing: 0

    // ---- state ----
    property string selectedId: ""
    readonly property var task: Tasks.byId(selectedId)
    readonly property bool doneToday: !!task && Tasks.isDone(task, Tasks.todayKey)
    property bool viewArchived: false
    readonly property var shownList: viewArchived ? Tasks.archivedList : Tasks.active
    property string page: "list"          // list | form
    property string editingId: ""
    // the form is the only page while there are no tasks
    readonly property bool showForm: page === "form" || (Tasks.count === 0 && !viewArchived)
    SpringValue {
        id: pageSv
        target: win.showForm ? 1 : 0
        stiffness: 380
        ratio: 0.8
    }
    // snaps while the panel is opening, so it never starts on the page it was left on
    onShowFormChanged: if (stage === 0) pageSv.value = pageSv.target
    readonly property real pageP: pageSv.value
    // heatmap window: how many 4-week steps back from the current week
    property int back: 0
    // the day picked on the heatmap: the list under it shows only that day
    property string dayPick: ""
    property bool confirmDelete: false
    // the row being dragged to a new place, by task id (rows are index-based)
    property string dragId: ""

    // form fields
    property var formDays: [true, true, true, true, true, true, true]
    property bool formRemind: false
    property var formReminds: []
    property int formSel: 0
    property int formTarget: 1
    property bool formNudge: true
    property bool formPomodoro: false
    readonly property bool formValid: nameField.text.trim().length > 0 && formDays.some(d => d)
    readonly property string selTime: formSel >= 0 && formSel < formReminds.length ? formReminds[formSel] : "08:00"
    readonly property int selHour: Number(selTime.split(":")[0])
    readonly property int selMinute: Number(selTime.split(":")[1])

    // day popover (right-click a heatmap day)
    // tips card, opened from the help button by the heatmap
    property bool helpOpen: false
    property real helpX: 0
    property real helpY: 0
    property bool dayOpen: false
    property string dayKey: ""
    property real dayX: 0
    property real dayY: 0
    property real daySize: 16
    readonly property bool dayCount: !!task && Tasks.targetOf(task) > 1

    // entrance
    property int stage: 0
    // right-hand content swaps with a 100 Hz spring slide when another task is picked
    SpringValue {
        id: swapSv
        target: 1
        stiffness: 420
        ratio: 0.82
    }
    readonly property real swapP: swapSv.value
    SpringValue { id: listHeaderSv; target: win.stage >= 1 ? 1 : 0; stiffness: 380; ratio: 0.8 }
    SpringValue { id: detailHeaderSv; target: win.stage >= 1 ? 1 : 0; stiffness: 380; ratio: 0.8 }
    SpringValue { id: statsRowSv; target: win.stage >= 2 ? 1 : 0; stiffness: 380; ratio: 0.8 }
    SpringValue { id: markBtnSv; target: win.stage >= 4 ? 1 : 0; stiffness: 380; ratio: 0.8 }

    // ---- selection ----
    function ensureSelection() {
        if (!shownList.some(t => t.id === selectedId))
            selectedId = shownList.length > 0 ? shownList[0].id : "";
    }
    function selectBy(delta) {
        const i = shownList.findIndex(t => t.id === selectedId);
        const j = Math.max(0, Math.min(shownList.length - 1, (i < 0 ? 0 : i + delta)));
        if (shownList[j])
            selectedId = shownList[j].id;
    }
    onSelectedIdChanged: {
        confirmDelete = false;
        dayPick = "";
        back = 0;
        helpOpen = false;
        closeDay();
        swapSv.jump(0);
        swapSv.target = 1;
    }
    onViewArchivedChanged: ensureSelection()
    Connections {
        target: Tasks
        function onListChanged() { win.ensureSelection(); }
    }
    Component.onCompleted: ensureSelection()

    onIsOpenChanged: {
        if (isOpen) {
            viewArchived = false;
            ensureSelection();
            page = "list";
            stageTimer.restart();
            if (Tasks.count === 0)
                openNew();
        } else {
            stageTimer.stop();
            stage = 0;
            confirmDelete = false;
            helpOpen = false;
            dayPick = "";
            closeDay();
        }
    }
    Timer {
        id: stageTimer
        interval: 70
        repeat: true
        onTriggered: {
            if (win.stage < 6)
                win.stage++;
            else
                stop();
        }
    }
    Timer {
        id: confirmTimer
        interval: 3000
        running: win.confirmDelete
        onTriggered: win.confirmDelete = false
    }

    // ---- form ----
    function pad(n) { return String(n).padStart(2, "0"); }
    function resetForm() {
        editingId = "";
        nameField.text = "";
        formDays = [true, true, true, true, true, true, true];
        formRemind = false;
        formReminds = [];
        formSel = 0;
        formTarget = 1;
        formNudge = true;
        formPomodoro = false;
    }
    function openNew() {
        resetForm();
        page = "form";
        Qt.callLater(() => nameField.forceActiveFocus());
    }
    function openEdit(t) {
        if (!t)
            return;
        resetForm();
        editingId = t.id;
        nameField.text = t.name;
        formDays = [0, 1, 2, 3, 4, 5, 6].map(d => t.days.indexOf(d) >= 0);
        formReminds = Tasks.remindsOf(t).slice();
        formRemind = formReminds.length > 0;
        formTarget = Tasks.targetOf(t);
        formNudge = !!t.nudge;
        formPomodoro = !!t.pomodoro;
        page = "form";
        Qt.callLater(() => nameField.forceActiveFocus());
    }
    function saveForm() {
        if (!formValid)
            return;
        const days = [0, 1, 2, 3, 4, 5, 6].filter(d => formDays[d]);
        const reminds = formRemind ? formReminds.slice().sort() : [];
        if (editingId) {
            Tasks.updateTask(editingId, { name: nameField.text.trim(), days: days, reminds: reminds, nudge: formNudge, target: formTarget, pomodoro: formPomodoro });
        } else {
            viewArchived = false;
            selectedId = Tasks.addTask(nameField.text, days, reminds, formNudge, formTarget, formPomodoro);
        }
        page = "list";
    }
    function setDays(arr) { formDays = [0, 1, 2, 3, 4, 5, 6].map(d => arr.indexOf(d) >= 0); }
    function sameDays(arr) { return [0, 1, 2, 3, 4, 5, 6].every(d => formDays[d] === (arr.indexOf(d) >= 0)); }
    function setSelTime(h, m) {
        const arr = formReminds.slice();
        arr[formSel] = pad((h + 24) % 24) + ":" + pad((m + 60) % 60);
        formReminds = arr;
    }
    function addTime() {
        const last = formReminds.length > 0 ? formReminds[formReminds.length - 1] : "07:00";
        const h = (Number(last.split(":")[0]) + 4) % 24;
        formReminds = formReminds.concat([pad(h) + ":" + last.split(":")[1]]);
        formSel = formReminds.length - 1;
    }
    function removeTime(i) {
        formReminds = formReminds.filter((_, k) => k !== i);
        formSel = Math.max(0, Math.min(formSel, formReminds.length - 1));
        if (formReminds.length === 0)
            formRemind = false;
    }
    function toggleRemind() {
        formRemind = !formRemind;
        if (formRemind && formReminds.length === 0) {
            formReminds = ["08:00"];
            formSel = 0;
        }
    }

    // ---- day popover ----
    function toggleHelp() {
        closeDay();
        if (helpOpen) {
            helpOpen = false;
            return;
        }
        const p = helpBtn.mapToItem(card, 0, 0);
        helpX = p.x + helpBtn.width;
        helpY = p.y + helpBtn.height;
        helpOpen = true;
    }
    function openDay(cell, x, y, size) {
        if (!task)
            return;
        helpOpen = false;
        const wasOpen = dayOpen;
        const p = heat.mapToItem(card, x, y);
        dayKey = cell.key;
        dayX = p.x;
        dayY = p.y;
        daySize = size;
        dayNote.text = Tasks.noteOf(task, cell.key);
        if (!wasOpen) {
            dayXSv.value = dayPop.targetX;
            dayYSv.value = dayPop.targetY;
        }
        dayOpen = true;
        dayFocus.restart();
    }
    // the note field can only take focus once the popover has started to show
    Timer {
        id: dayFocus
        interval: 70
        onTriggered: dayNote.forceActiveFocus()
    }
    function saveDay() {
        if (task && dayKey && dayNote.text.trim() !== Tasks.noteOf(task, dayKey))
            Tasks.setNote(task.id, dayKey, dayNote.text);
    }
    function closeDay() {
        if (dayOpen)
            saveDay();
        dayOpen = false;
    }

    // ---- milestone celebration (7 / 30 / 100 day streaks) ----
    property real partyP: 1
    NumberAnimation {
        id: partyAnim
        target: win
        property: "partyP"
        from: 0
        to: 1
        duration: 900
        easing.type: Easing.OutCubic
    }
    function markToday() {
        if (!task)
            return;
        const id = task.id, wasDone = doneToday;
        Tasks.toggleDone(id, Tasks.todayKey);
        const t = Tasks.byId(id);
        if (!wasDone && Tasks.isDone(t, Tasks.todayKey) && [7, 30, 100].indexOf(Tasks.streak(t)) >= 0) {
            UiCues.play("celebrate");
            partyAnim.restart();
        } else {
            UiCues.play(wasDone ? "toggle_off" : "toggle_on");
        }
    }
    // open on the next task still to do today (middle-click on the bar chip)
    function openPending() {
        const t = Tasks.dueToday.find(x => !Tasks.isDone(x, Tasks.todayKey)) || Tasks.active[0];
        if (t)
            selectedId = t.id;
        show();
    }
    function armDelete() {
        if (!task)
            return;
        if (!confirmDelete) {
            confirmDelete = true;
            return;
        }
        confirmDelete = false;
        Tasks.removeTask(task.id);
    }

    // ---- keyboard (list page, nothing being typed) ----
    readonly property bool keysOn: isOpen && !showForm && !dayOpen
    onKeysOnChanged: {
        if (keysOn)
            panel.forceActiveFocus();
    }
    Shortcut { sequence: "Up"; enabled: win.keysOn; onActivated: win.selectBy(-1) }
    Shortcut { sequence: "Down"; enabled: win.keysOn; onActivated: win.selectBy(1) }
    Shortcut { sequence: "Shift+Up"; enabled: win.keysOn && !win.viewArchived; onActivated: Tasks.move(win.selectedId, -1) }
    Shortcut { sequence: "Shift+Down"; enabled: win.keysOn && !win.viewArchived; onActivated: Tasks.move(win.selectedId, 1) }
    Shortcut { sequence: "Space"; enabled: win.keysOn && !win.viewArchived; onActivated: win.markToday() }
    Shortcut { sequence: "N"; enabled: win.keysOn; onActivated: win.openNew() }
    Shortcut { sequence: "E"; enabled: win.keysOn; onActivated: win.openEdit(win.task) }
    Shortcut { sequence: "A"; enabled: win.keysOn && !!win.task; onActivated: Tasks.archive(win.task.id, !win.task.archived) }
    Shortcut { sequence: "Delete"; enabled: win.keysOn; onActivated: win.armDelete() }
    Shortcut { sequence: "Left"; enabled: win.keysOn; onActivated: win.back += 1 }
    Shortcut { sequence: "Right"; enabled: win.keysOn && win.back > 0; onActivated: win.back -= 1 }
    // Escape steps back one level before the panel closes
    Shortcut {
        sequence: "Escape"
        enabled: win.isOpen && (win.dayOpen || win.helpOpen || (win.page === "form" && Tasks.count > 0))
        onActivated: {
            if (win.helpOpen)
                win.helpOpen = false;
            else if (win.dayOpen)
                win.closeDay();
            else
                win.page = "list";
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 664
        spacing: 16

        // ======================= left: list / form =======================
        Item {
            id: left
            Layout.preferredWidth: 320
            Layout.fillHeight: true

            MouseArea {
                anchors.fill: parent
                enabled: win.dayOpen || win.helpOpen
                visible: enabled
                z: 9
                onClicked: {
                    win.helpOpen = false;
                    win.closeDay();
                }
            }

            // ---- list page ----
            ColumnLayout {
                id: listPage
                anchors.fill: parent
                spacing: 12
                opacity: Math.max(0, Math.min(1, 1 - win.pageP * 1.6))
                visible: opacity > 0.02
                transform: Translate { x: -win.pageP * 50 }

                RowLayout {
                    id: listHeader
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    opacity: Math.max(0, Math.min(1, listHeaderSv.value * 1.6))
                    transform: Translate { y: (1 - listHeaderSv.value) * 12 }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        StyledText {
                            Layout.fillWidth: true
                            role: "headlineSmall"
                            emphasized: true
                            preset: "editorial"
                            text: win.viewArchived ? "Archived" : "Tasks"
                        }
                        // Bold progress summary pill
                        Rectangle {
                            id: summaryPill
                            readonly property bool allDone: !win.viewArchived && Tasks.dueCount > 0 && Tasks.pendingCount === 0
                            readonly property bool hasDue: !win.viewArchived && Tasks.dueCount > 0
                            implicitWidth: summaryPillRow.implicitWidth + 16
                            implicitHeight: 24
                            radius: height / 2
                            color: allDone ? Colors.tertiary_container
                                : hasDue ? Colors.primary_container
                                : Colors.surface_container_highest
                            Behavior on color { ColorFade {} }

                            Row {
                                id: summaryPillRow
                                anchors.centerIn: parent
                                spacing: 5
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    size: 13
                                    name: win.viewArchived ? "inventory_2"
                                        : summaryPill.allDone ? "verified"
                                        : summaryPill.hasDue ? "task_alt"
                                        : "event_available"
                                    color: summaryPill.allDone ? Colors.on_tertiary_container
                                        : summaryPill.hasDue ? Colors.on_primary_container
                                        : Colors.on_surface_variant
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelMedium"
                                    emphasized: true
                                    color: summaryPill.allDone ? Colors.on_tertiary_container
                                        : summaryPill.hasDue ? Colors.on_primary_container
                                        : Colors.on_surface_variant
                                    text: win.viewArchived
                                        ? (Tasks.archivedList.length === 0 ? "Nothing archived" : Tasks.archivedList.length + " hidden")
                                        : Tasks.dueCount === 0
                                            ? (Tasks.count === 0 ? "Build a streak" : "Nothing due today")
                                            : (Tasks.dueCount - Tasks.pendingCount) + " of " + Tasks.dueCount + " done today"
                                }
                            }
                        }
                    }
                    Button {
                        icon: "add"
                        text: "New"
                        style: "tonal"
                        onClicked: {
                            UiCues.play("tap");
                            win.openNew();
                        }
                    }
                }

                LinearProgress {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    value: Tasks.dueCount > 0 ? (Tasks.dueCount - Tasks.pendingCount) / Tasks.dueCount : 0
                    activeColor: Tasks.pendingCount === 0 && Tasks.dueCount > 0 ? Colors.tertiary : Colors.primary
                    opacity: listHeader.opacity
                }

                ListView {
                    id: list
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    // a row count, not the tasks: rows stay put (and keep their animations) while
                    // the data underneath them changes
                    model: win.shownList.length
                    readonly property real rowH: 68
                    readonly property int selIndex: win.shownList.findIndex(t => t.id === win.selectedId)

                    // selected row: its two edges ride separate 100 Hz SpringValues, so it stretches toward
                    // the row it moves to (parented to the content item so it scrolls with the rows)
                    Rectangle {
                        id: blob
                        parent: list.contentItem
                        readonly property real topT: Math.max(0, list.selIndex) * (list.rowH + 2)
                        property bool movingDown: true
                        property real lastTop: topT
                        onTopTChanged: {
                            movingDown = topT > lastTop;
                            lastTop = topT;
                            if (win.stage === 0) {
                                blobTopSv.value = topT;
                                blobBottomSv.value = topT + list.rowH;
                            }
                        }
                        Component.onCompleted: {
                            blobTopSv.value = topT;
                            blobBottomSv.value = topT + list.rowH;
                        }
                        SpringValue {
                            id: blobTopSv
                            target: blob.topT
                            stiffness: blob.movingDown ? 340 : 580
                            ratio: 0.84
                        }
                        SpringValue {
                            id: blobBottomSv
                            target: blob.topT + list.rowH
                            stiffness: blob.movingDown ? 580 : 340
                            ratio: 0.84
                        }
                        z: -1
                        y: blobTopSv.value
                        width: list.width
                        height: Math.max(8, blobBottomSv.value - blobTopSv.value)
                        radius: Motion.shapeLarge
                        color: Colors.secondary_container
                        visible: opacity > 0.01
                        opacity: Math.max(0, Math.min(1, win.stage / 3)) * (list.selIndex >= 0 ? 1 : 0)
                        Behavior on opacity { Fade {} }
                    }

                    // nothing archived
                    StyledText {
                        parent: list
                        anchors.centerIn: parent
                        opacity: win.viewArchived && Tasks.archivedList.length === 0 ? 1 : 0
                        visible: opacity > 0
                        Behavior on opacity { Fade {} }
                        role: "bodyMedium"
                        color: Colors.on_surface_variant
                        text: "Archived tasks keep their history\nand come back with one click."
                        horizontalAlignment: Text.AlignHCenter
                    }

                    delegate: Item {
                        id: row
                        required property int index
                        readonly property var t: win.shownList[index]
                        readonly property bool selected: !!t && t.id === win.selectedId
                        readonly property bool isDone: !!t && Tasks.isDone(t, Tasks.todayKey)
                        readonly property bool dragging: !!t && t.id === win.dragId
                        readonly property int streak: t ? Tasks.streak(t) : 0
                        readonly property bool isFirst: index === 0
                        readonly property bool isLast: index === win.shownList.length - 1
                        readonly property color contentColor: selected ? Colors.on_secondary_container : Colors.on_surface

                        // rises in when the panel opens; rows made later (a new task) rise in on their own
                        property bool born: false
                        readonly property bool shownNow: born || win.stage >= Math.min(index, 4) + 2
                        SpringValue {
                            id: rowAppearSv
                            target: row.shownNow ? 1 : 0
                            stiffness: 380
                            ratio: 0.8
                        }
                        SpringValue {
                            id: rowScaleSv
                            target: (0.94 + 0.06 * rowAppearSv.value) * (row.dragging ? 1.04 : 1)
                            stiffness: 520
                            ratio: 0.8
                        }
                        Component.onCompleted: if (win.stage >= 6) bornTimer.start()
                        Timer {
                            id: bornTimer
                            interval: 60
                            onTriggered: row.born = true
                        }
                        Connections {
                            target: win
                            function onStageChanged() { if (win.stage === 0) row.born = false; }
                        }
                        opacity: Math.max(0, Math.min(1, rowAppearSv.value * 1.6))
                        scale: rowScaleSv.value
                        z: dragging ? 3 : 0
                        transform: Translate { y: (1 - rowAppearSv.value) * 16 }

                        width: list.width
                        height: list.rowH

                        // Expressive connected card background (fades out when selected so gliding blob shows)
                        SegmentedItem {
                            anchors.fill: parent
                            first: row.isFirst
                            last: row.isLast
                            hovered: rowClick.containsMouse
                            pressed: rowClick.pressed
                            dragged: row.dragging
                            selected: row.selected
                            color: row.selected ? "transparent" : Colors.surface

                            StateLayer {
                                hovered: rowClick.containsMouse
                                pressed: rowClick.pressed
                                dragged: row.dragging
                                tint: row.contentColor
                            }
                        }

                        MouseArea {
                            id: rowClick
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (row.t) {
                                    UiCues.play("tap");
                                    win.selectedId = row.t.id;
                                }
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            spacing: 12

                            // hold the avatar to pick the row up, then drag it up or down
                            Item {
                                Layout.preferredWidth: 44
                                Layout.preferredHeight: 44
                                TaskAvatar {
                                    anchors.fill: parent
                                    task: row.t
                                    done: row.isDone
                                    badgeScale: row.dragging ? 1.12 : 1
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: !win.viewArchived
                                    pressAndHoldInterval: 320
                                    cursorShape: row.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                    onClicked: if (row.t) win.selectedId = row.t.id
                                    onPressAndHold: {
                                        if (!row.t)
                                            return;
                                        win.dragId = row.t.id;
                                        win.selectedId = row.t.id;
                                    }
                                    onPositionChanged: mouse => {
                                        if (!row.dragging)
                                            return;
                                        const y = mapToItem(list.contentItem, mouse.x, mouse.y).y;
                                        const to = Math.max(0, Math.min(win.shownList.length - 1, Math.floor(y / (list.rowH + 2))));
                                        const from = win.shownList.findIndex(t => t.id === win.dragId);
                                        if (from >= 0 && to !== from)
                                            Tasks.move(win.dragId, to > from ? 1 : -1);
                                    }
                                    onReleased: win.dragId = ""
                                    onCanceled: win.dragId = ""
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                StyledText {
                                    Layout.fillWidth: true
                                    role: "bodyLarge"
                                    emphasized: true
                                    color: row.contentColor
                                    elide: Text.ElideRight
                                    text: row.t ? row.t.name : ""
                                }
                                Row {
                                    spacing: 4
                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        size: 14
                                        name: "local_fire_department"
                                        color: row.streak > 0 ? Colors.tertiary : Colors.on_surface_variant
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "bodyMedium"
                                        color: row.selected ? Colors.on_secondary_container : Colors.on_surface_variant
                                        text: row.t && Tasks.targetOf(row.t) > 1 && !row.isDone
                                            ? Tasks.countOf(row.t, Tasks.todayKey) + "/" + Tasks.targetOf(row.t) + " today"
                                            : row.streak > 0 ? row.streak + (row.streak === 1 ? " day" : " days") : "No streak"
                                    }
                                    Collapse {
                                        horizontal: true
                                        frameSpring: true
                                        open: !!row.t && Tasks.remindsOf(row.t).length > 0
                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            size: 14
                                            name: "schedule"
                                            color: row.selected ? Colors.on_secondary_container : Colors.on_surface_variant
                                        }
                                    }
                                    Collapse {
                                        horizontal: true
                                        frameSpring: true
                                        open: !!row.t && Tasks.remindsOf(row.t).length > 0
                                        StyledText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "bodyMedium"
                                            color: row.selected ? Colors.on_secondary_container : Colors.on_surface_variant
                                            text: row.t && Tasks.remindsOf(row.t).length > 0 ? Tasks.remindsOf(row.t)[0] + (Tasks.remindsOf(row.t).length > 1 ? " +" + (Tasks.remindsOf(row.t).length - 1) : "") : ""
                                        }
                                    }
                                }
                            }
                            // today's check: expressive cookie9 medallion when done, calm circle when open
                            Collapse {
                                horizontal: true
                                frameSpring: true
                                open: !win.viewArchived
                                Item {
                                    implicitWidth: 38
                                    implicitHeight: 38
                                    SpringValue {
                                        id: checkPressSv
                                        target: checkMouse.pressed ? 0.88 : checkMouse.containsMouse ? 1.06 : 1.0
                                        stiffness: 600
                                        ratio: 0.75
                                    }
                                    ShapeBadge {
                                        anchors.centerIn: parent
                                        width: 36
                                        height: 36
                                        scale: checkPressSv.value
                                        shapeRest: "circle"
                                        shapeActive: "cookie9"
                                        active: row.isDone
                                        calmRest: true
                                        color: row.isDone ? Tasks.accentFor(row.t) : Colors.surface_container_highest
                                        Icon {
                                            anchors.centerIn: parent
                                            size: 18
                                            name: "check"
                                            color: row.isDone ? Tasks.onAccentFor(row.t) : Colors.on_surface_variant
                                        }
                                    }
                                    MouseArea {
                                        id: checkMouse
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (row.t) {
                                                UiCues.play(row.isDone ? "toggle_off" : "toggle_on");
                                                Tasks.toggleDone(row.t.id, Tasks.todayKey);
                                            }
                                        }
                                    }
                                    Tooltip {
                                        hovered: checkMouse.containsMouse
                                        text: row.isDone ? "Undo today" : "Mark done"
                                    }
                                }
                            }
                            Collapse {
                                horizontal: true
                                frameSpring: true
                                open: win.viewArchived
                                IconButton {
                                    icon: "unarchive"
                                    style: "tonal"
                                    onClicked: if (row.t) Tasks.archive(row.t.id, false)
                                    Tooltip { text: "Restore task" }
                                }
                            }
                        }
                    }
                }

                // footer: archive switch, weekly recap, shortcut hint
                RowLayout {
                    id: listFooter
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    spacing: 8
                    Collapse {
                        horizontal: true
                        frameSpring: true
                        open: Tasks.archivedList.length > 0 || win.viewArchived
                        Chip {
                            kind: "filter"
                            icon: "inventory_2"
                            text: win.viewArchived ? "Back to tasks" : "Archived (" + Tasks.archivedList.length + ")"
                            selected: win.viewArchived
                            onClicked: win.viewArchived = !win.viewArchived
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Icon {
                        size: 18
                        name: "notifications_active"
                        color: Tasks.weeklyRecap ? Colors.primary : Colors.on_surface_variant
                    }
                    StyledText {
                        role: "labelMedium"
                        color: Colors.on_surface_variant
                        text: "Sunday recap"
                    }
                    Switch {
                        showIcons: false
                        checked: Tasks.weeklyRecap
                        onToggled: {
                            UiCues.play(Tasks.weeklyRecap ? "toggle_off" : "toggle_on");
                            Tasks.setWeeklyRecap(!Tasks.weeklyRecap);
                        }
                    }
                }
            }

            // ---- form page ----
            ColumnLayout {
                id: formPage
                anchors.fill: parent
                spacing: 10
                opacity: Math.max(0, Math.min(1, win.pageP * 1.6 - 0.6))
                visible: win.showForm || opacity > 0.02
                transform: Translate { x: (1 - win.pageP) * 50 }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Collapse {
                        horizontal: true
                        frameSpring: true
                        open: Tasks.count > 0
                        IconButton {
                            icon: "arrow_back"
                            style: "tonal"
                            onClicked: win.page = "list"
                            Tooltip { text: "Back"; below: true }
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        Layout.leftMargin: Tasks.count > 0 ? 0 : 4
                        role: "headlineSmall"
                        emphasized: true
                        preset: "editorial"
                        text: win.editingId ? "Edit task" : (Tasks.count === 0 ? "Your first task" : "New task")
                    }
                }

                Flickable {
                    id: formScroll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: width
                    contentHeight: formFields.implicitHeight
                    boundsBehavior: Flickable.StopAtBounds
                    flickableDirection: Flickable.VerticalFlick

                    ColumnLayout {
                        id: formFields
                        width: formScroll.width
                        spacing: 10

                        TextField {
                            id: nameField
                            Layout.fillWidth: true
                            label: "Task name"
                            leadingIcon: "checklist"
                            onAccepted: win.saveForm()
                        }

                // repeat
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    StyledText {
                        Layout.fillWidth: true
                        role: "labelLarge"
                        color: Colors.on_surface_variant
                        text: "Repeat"
                    }
                    Chip {
                        kind: "filter"
                        text: "Every day"
                        selected: win.sameDays([0, 1, 2, 3, 4, 5, 6])
                        onClicked: win.setDays([0, 1, 2, 3, 4, 5, 6])
                    }
                    Chip {
                        kind: "filter"
                        text: "Weekdays"
                        selected: win.sameDays([1, 2, 3, 4, 5])
                        onClicked: win.setDays([1, 2, 3, 4, 5])
                    }
                }
                Row {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 6
                    Repeater {
                        model: ["S", "M", "T", "W", "T", "F", "S"]
                        delegate: Clickable {
                            id: dayBtn
                            required property string modelData
                            required property int index
                            readonly property bool on: win.formDays[index]
                            width: 38
                            height: 38
                            checked: on
                            restRadius: height / 2
                            checkedRadius: Motion.shapeMedium
                            pressedRadius: Motion.shapeSmall
                            color: on ? Colors.primary : Colors.surface_container_highest
                            contentColor: on ? Colors.on_primary : Colors.on_surface_variant
                            SpringValue {
                                id: dayBtnScaleSv
                                target: dayBtn.pressed ? 0.9 : dayBtn.hovered ? 1.06 : 1
                                stiffness: 600
                                ratio: 0.78
                            }
                            scale: dayBtnScaleSv.value
                            onClicked: win.formDays = win.formDays.map((d, i) => i === index ? !d : d)
                            StyledText {
                                anchors.centerIn: parent
                                role: "labelLarge"
                                emphasized: true
                                color: dayBtn.contentColor
                                text: dayBtn.modelData
                            }
                        }
                    }
                }

                // how many times a day it counts as done
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    spacing: 8
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        StyledText {
                            role: "labelLarge"
                            color: Colors.on_surface_variant
                            text: "Daily target"
                        }
                        StyledText {
                            role: "labelSmall"
                            color: Colors.on_surface_variant
                            text: win.formTarget === 1 ? "Just tick it" : "Tap a day to count up to " + win.formTarget
                        }
                    }
                    IconButton {
                        icon: "remove"; style: "tonal"; size: "xs"; enabled: win.formTarget > 1; onClicked: win.formTarget -= 1
                        Tooltip { text: "Decrease target" }
                    }
                    RollingDigits {
                        Layout.preferredWidth: implicitWidth + 6
                        role: "headlineSmall"
                        preset: "clock"
                        text: String(win.formTarget)
                    }
                    IconButton {
                        icon: "add"; style: "tonal"; size: "xs"; enabled: win.formTarget < 99; onClicked: win.formTarget += 1
                        Tooltip { text: "Increase target" }
                    }
                }

                // reminders: any number of times a day
                Rectangle {
                    Layout.fillWidth: true
                    SpringValue {
                        id: remindHeightSv
                        target: remindCol.implicitHeight + 24
                        stiffness: 400
                        ratio: 0.84
                    }
                    implicitHeight: remindHeightSv.value
                    radius: Motion.shapeLargeIncreased
                    color: Colors.surface_container_high
                    clip: true

                    ColumnLayout {
                        id: remindCol
                        x: 12
                        y: 12
                        width: parent.width - 24
                        spacing: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            Icon {
                                name: win.formRemind ? "notifications_active" : "alarm"
                                color: win.formRemind ? Colors.primary : Colors.on_surface_variant
                            }
                            StyledText {
                                Layout.fillWidth: true
                                role: "bodyLarge"
                                emphasized: true
                                text: "Remind me"
                            }
                            Switch {
                                checked: win.formRemind
                                onToggled: win.toggleRemind()
                            }
                        }

                        // time chips: pick one to edit it with the stepper below, or add another
                        Collapse {
                            Layout.fillWidth: true
                            frameSpring: true
                            open: win.formRemind
                            Flow {
                                width: parent.width
                                spacing: 6
                                Repeater {
                                    model: win.formReminds
                                    delegate: Chip {
                                        required property string modelData
                                        required property int index
                                        kind: "input"
                                        text: modelData
                                        selected: index === win.formSel
                                        trailingIcon: "close"
                                        onClicked: win.formSel = index
                                        onTrailingClicked: win.removeTime(index)
                                    }
                                }
                                Collapse {
                                    horizontal: true
                                    frameSpring: true
                                    open: win.formReminds.length < 4
                                    Chip {
                                        kind: "assist"
                                        icon: "add"
                                        text: "Add time"
                                        onClicked: win.addTime()
                                    }
                                }
                            }
                        }

                        Collapse {
                            Layout.fillWidth: true
                            frameSpring: true
                            open: win.formRemind && win.formReminds.length > 0
                            Item {
                                implicitHeight: 44
                                Row {
                                    anchors.centerIn: parent
                                    spacing: 6

                                    IconButton {
                                        icon: "remove"; style: "tonal"; size: "xs"; anchors.verticalCenter: parent.verticalCenter; onClicked: win.setSelTime(win.selHour - 1, win.selMinute)
                                        Tooltip { text: "Previous hour" }
                                    }
                                    RollingDigits {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "headlineMedium"
                                        preset: "clock"
                                        text: win.pad(win.selHour)
                                    }
                                    IconButton {
                                        icon: "add"; style: "tonal"; size: "xs"; anchors.verticalCenter: parent.verticalCenter; onClicked: win.setSelTime(win.selHour + 1, win.selMinute)
                                        Tooltip { text: "Next hour" }
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "headlineSmall"
                                        emphasized: true
                                        text: ":"
                                    }
                                    IconButton {
                                        icon: "remove"; style: "tonal"; size: "xs"; anchors.verticalCenter: parent.verticalCenter; onClicked: win.setSelTime(win.selHour, win.selMinute - 5)
                                        Tooltip { text: "Previous 5 min" }
                                    }
                                    RollingDigits {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "headlineMedium"
                                        preset: "clock"
                                        text: win.pad(win.selMinute)
                                    }
                                    IconButton {
                                        icon: "add"; style: "tonal"; size: "xs"; anchors.verticalCenter: parent.verticalCenter; onClicked: win.setSelTime(win.selHour, win.selMinute + 5)
                                        Tooltip { text: "Next 5 min" }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            Icon {
                                name: "local_fire_department"
                                color: win.formNudge ? Colors.tertiary : Colors.on_surface_variant
                            }
                            StyledText {
                                Layout.fillWidth: true
                                role: "bodyMedium"
                                wrapMode: Text.WordWrap
                                text: "Nudge at 9 PM if my streak is at risk"
                            }
                            Switch {
                                checked: win.formNudge
                                onToggled: win.formNudge = !win.formNudge
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            Icon {
                                name: "timer"
                                color: win.formPomodoro ? Colors.tertiary : Colors.on_surface_variant
                            }
                            StyledText {
                                Layout.fillWidth: true
                                role: "bodyMedium"
                                wrapMode: Text.WordWrap
                                text: "Use with the focus timer"
                            }
                            Switch {
                                checked: win.formPomodoro
                                onToggled: win.formPomodoro = !win.formPomodoro
                            }
                        }
                    }
                }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Item { Layout.fillWidth: true }
                    Button {
                        visible: Tasks.count > 0
                        style: "text"
                        text: "Cancel"
                        onClicked: win.page = "list"
                    }
                    Button {
                        icon: "check"
                        text: win.editingId ? "Save" : "Add task"
                        enabled: win.formValid
                        onClicked: win.saveForm()
                    }
                }
            }
        }

        // ======================= right: stats + heatmap =======================
        Rectangle {
            id: card
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: Motion.shapeLargeIncreased
            color: Colors.surface
            clip: true

            // nothing yet: a dim sample heatmap and a hint
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 16
                spacing: 16
                visible: !win.task
                opacity: win.task ? 0 : 1
                Behavior on opacity { Fade {} }

                Item { Layout.fillHeight: true }
                ShapeBadge {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 88
                    Layout.preferredHeight: 88
                    shapeRest: "cookie9"
                    spinning: !win.task && win.isOpen
                    color: Colors.tertiary_container
                    Icon { anchors.centerIn: parent; size: 36; name: "local_fire_department"; color: Colors.on_tertiary_container }
                }
                StyledText {
                    Layout.alignment: Qt.AlignHCenter
                    role: "titleMedium"
                    emphasized: true
                    text: "Your streaks will show up here"
                }
                HeatmapGrid {
                    Layout.alignment: Qt.AlignHCenter
                    weeks: 20
                    task: null
                }
                Item { Layout.fillHeight: true }
            }

            // the selected task
            ColumnLayout {
                id: detail
                anchors.fill: parent
                anchors.margins: 14
                spacing: 10
                visible: !!win.task
                opacity: !win.task ? 0 : Math.max(0, Math.min(1, win.swapP * 1.6))
                transform: Translate { y: (1 - win.swapP) * 22 }

                // Vivid color-blocked hero header slab (tertiary_container when done today, primary_container otherwise)
                Rectangle {
                    id: heroCard
                    readonly property color heroFg: win.doneToday ? Colors.on_tertiary_container : Colors.on_primary_container
                    readonly property color heroSub: Qt.alpha(heroFg, 0.78)
                    Layout.fillWidth: true
                    implicitHeight: heroCol.implicitHeight + 28
                    radius: Motion.shapeLargeIncreased
                    color: win.doneToday ? Colors.tertiary_container : Colors.primary_container
                    Behavior on color { ColorFade {} }
                    opacity: Math.max(0, Math.min(1, detailHeaderSv.value * 1.6))
                    transform: Translate { y: (1 - detailHeaderSv.value) * 12 }

                    ColumnLayout {
                        id: heroCol
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 12

                        // Top row: avatar + title/schedule + actions
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            Item {
                                Layout.preferredWidth: 56
                                Layout.preferredHeight: 56
                                TaskAvatar {
                                    id: bigAvatar
                                    anchors.fill: parent
                                    task: win.task
                                    done: win.doneToday
                                    // swells while a milestone celebration plays
                                    badgeScale: 1 + 0.25 * Math.sin(win.partyP * Math.PI)
                                }
                                // milestone burst
                                Repeater {
                                    model: 10
                                    delegate: MorphShape {
                                        required property int index
                                        readonly property real ang: index / 10 * Math.PI * 2
                                        readonly property real dist: 30 + 46 * win.partyP
                                        width: 10
                                        height: 10
                                        shape: index % 3 === 0 ? "sunny" : index % 3 === 1 ? "cookie9" : "cookie4"
                                        fromShape: shape
                                        color: index % 2 === 0 ? Colors.tertiary : Colors.primary
                                        x: 28 + Math.cos(ang) * dist - 5
                                        y: 28 + Math.sin(ang) * dist - 5
                                        scale: win.partyP >= 1 ? 0 : 1 - 0.6 * win.partyP
                                        opacity: win.partyP >= 1 ? 0 : 1 - win.partyP * win.partyP
                                        z: 5
                                    }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                StyledText {
                                    Layout.fillWidth: true
                                    role: "titleLarge"
                                    emphasized: true
                                    color: heroCard.heroFg
                                    elide: Text.ElideRight
                                    text: win.task ? win.task.name : ""
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    role: "bodyMedium"
                                    color: heroCard.heroSub
                                    elide: Text.ElideRight
                                    text: {
                                        if (!win.task)
                                            return "";
                                        let s = Tasks.daysLabel(win.task);
                                        if (Tasks.targetOf(win.task) > 1)
                                            s += " · " + Tasks.targetOf(win.task) + " a day";
                                        const r = Tasks.remindsOf(win.task);
                                        if (r.length > 0)
                                            s += " · " + r.join(", ");
                                        const n = Tasks.sessionsOf(win.task, Tasks.todayKey);
                                        if (n > 0)
                                            s += " · " + n + (n === 1 ? " session" : " sessions") + " today";
                                        return s;
                                    }
                                }
                            }
                            IconButton {
                                icon: "edit"
                                style: "tonal"
                                color: Qt.alpha(heroCard.heroFg, 0.14)
                                contentColor: heroCard.heroFg
                                onClicked: win.openEdit(win.task)
                                Tooltip { below: true; text: "Edit" }
                            }
                            IconButton {
                                icon: win.task && win.task.archived ? "unarchive" : "inventory_2"
                                style: "tonal"
                                color: Qt.alpha(heroCard.heroFg, 0.14)
                                contentColor: heroCard.heroFg
                                onClicked: if (win.task) Tasks.archive(win.task.id, !win.task.archived)
                                Tooltip { below: true; text: win.task && win.task.archived ? "Unarchive" : "Archive" }
                            }
                            // delete asks twice: for three seconds the button turns error-red and says so
                            IconButton {
                                id: deleteBtn
                                icon: "delete"
                                style: "tonal"
                                color: win.confirmDelete ? Colors.error : Qt.alpha(heroCard.heroFg, 0.14)
                                contentColor: win.confirmDelete ? Colors.on_error : heroCard.heroFg
                                onClicked: win.armDelete()
                                Tooltip {
                                    below: true
                                    hovered: deleteBtn.hovered || win.confirmDelete
                                    delay: win.confirmDelete ? 0 : 500
                                    text: win.confirmDelete ? "Click again to delete" : "Delete"
                                }
                            }
                        }

                        // Embedded sculpted stat pills inside the hero slab
                        RowLayout {
                            id: statsRow
                            Layout.fillWidth: true
                            spacing: 8
                            opacity: Math.max(0, Math.min(1, statsRowSv.value * 1.6))
                            transform: Translate { y: (1 - statsRowSv.value) * 10 }

                            Repeater {
                                model: win.task ? [
                                    { icon: "local_fire_department", shape: "cookie4", label: "Streak", value: Tasks.streak(win.task), suffix: " d", tone: 0 },
                                    { icon: "star", shape: "clover4", label: "Best", value: Tasks.bestStreak(win.task), suffix: " d", tone: 1 },
                                    { icon: "trending_up", shape: "circle", label: "30 days", value: Tasks.rate30(win.task), suffix: "%", tone: 2 }
                                ] : []
                                delegate: Rectangle {
                                    id: tile
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    implicitHeight: 56
                                    radius: Motion.shapeMedium
                                    color: Colors.surface_container_lowest

                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 8
                                        ShapeBadge {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 30
                                            height: 30
                                            shapeRest: tile.modelData.shape
                                            shapeActive: tile.modelData.shape
                                            spinning: tile.modelData.tone === 0 && tile.modelData.value > 0 && win.isOpen
                                            color: tile.modelData.tone === 0 ? Colors.tertiary_container : tile.modelData.tone === 1 ? Colors.primary_container : Colors.secondary_container
                                            Icon {
                                                anchors.centerIn: parent
                                                size: 16
                                                name: tile.modelData.icon
                                                color: tile.modelData.tone === 0 ? Colors.on_tertiary_container : tile.modelData.tone === 1 ? Colors.on_primary_container : Colors.on_secondary_container
                                            }
                                        }
                                        Column {
                                            anchors.verticalCenter: parent.verticalCenter
                                            spacing: 0
                                            Row {
                                                RollingDigits {
                                                    role: "titleMedium"
                                                    text: String(tile.modelData.value)
                                                }
                                                StyledText {
                                                    anchors.bottom: parent.bottom
                                                    anchors.bottomMargin: 1
                                                    role: "labelMedium"
                                                    color: Colors.on_surface_variant
                                                    text: tile.modelData.suffix
                                                }
                                            }
                                            StyledText {
                                                role: "labelSmall"
                                                color: Colors.on_surface_variant
                                                text: tile.modelData.label
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Grounded heatmap module card
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: heatCardCol.implicitHeight + 20
                    radius: Motion.shapeLargeIncreased
                    color: Colors.surface_container_highest

                    ColumnLayout {
                        id: heatCardCol
                        anchors.fill: parent
                        anchors.margins: 10
                        spacing: 8

                        // heatmap window controls
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            StyledText {
                                Layout.fillWidth: true
                                Layout.leftMargin: 4
                                role: "titleSmall"
                                emphasized: true
                                text: heat.cells.length > 0
                                    ? Qt.formatDate(heat.cells[0].date, "MMM yyyy") + "  –  " + Qt.formatDate(heat.cells[heat.cells.length - 1].date, "MMM yyyy")
                                    : ""
                            }
                            // the day picked on the heatmap, as on the immersion panel
                            Collapse {
                                horizontal: true
                                frameSpring: true
                                open: win.dayPick !== ""
                                Chip {
                                    id: dayChip
                                    kind: "input"
                                    icon: "check"
                                    trailingIcon: "close"
                                    text: win.dayPick !== "" ? Qt.formatDate(Tasks.dateOf(win.dayPick), "ddd d MMM") : ""
                                    onTrailingClicked: win.dayPick = ""
                                    onClicked: win.dayPick = ""
                                    Appear { shown: dayChip.visible; lift: 0; from: 0.7; frameSpring: true }
                                }
                            }
                            IconButton {
                                icon: "chevron_left"; style: "tonal"; size: "xs"; onClicked: win.back += 1
                                Tooltip { text: "Earlier" }
                            }
                            IconButton {
                                icon: "chevron_right"; style: "tonal"; size: "xs"; enabled: win.back > 0; onClicked: win.back -= 1
                                Tooltip { text: "Later" }
                            }
                            IconButton {
                                id: helpBtn
                                icon: "help"
                                size: "xs"
                                checkable: true
                                checked: win.helpOpen
                                onClicked: win.toggleHelp()
                                Tooltip { text: "Shortcuts & help" }
                            }
                        }

                        DayMarkPicker {
                            Layout.fillWidth: true
                            key: win.dayPick !== "" ? win.dayPick : Tasks.todayKey
                        }

                        HeatmapGrid {
                            id: heat
                            Layout.alignment: Qt.AlignHCenter
                            weeks: 20
                            task: win.task
                            endOffset: win.back * 4
                            // a click selects the day (the list under it ticks); right-click keeps its note / count / rest menu
                            selectMode: true
                            selectedKey: win.dayPick
                            onDaySelected: key => win.dayPick = win.dayPick === key ? "" : key
                            onDayMenu: (cell, x, y, size) => win.openDay(cell, x, y, size)
                            // the entrance wave plays as the panel finishes opening
                            Connections {
                                target: win
                                function onStageChanged() { if (win.stage === 3) heat.replay(); }
                            }
                            opacity: win.stage >= 3 ? 1 : 0
                            Behavior on opacity { Fade { speed: "default" } }
                        }
                    }
                }

                // the days, newest first, or the one picked above; each can be ticked here
                TaskDayList {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.minimumHeight: 0
                    task: win.task
                    heat: heat
                    selectedKey: win.dayPick
                    opacity: win.stage >= 3 ? 1 : 0
                    Behavior on opacity { Fade { speed: "default" } }
                }

                Collapse {
                    open: !!win.task && !win.task.archived
                    frameSpring: true
                    Layout.fillWidth: true
                    Button {
                        id: markBtn
                        size: "m"
                        style: win.doneToday ? "tonal" : "filled"
                        icon: win.doneToday ? "check" : "add_task"
                        text: !win.task ? "" : win.doneToday ? (Tasks.targetOf(win.task) > 1 ? "Done · " + Tasks.countOf(win.task, Tasks.todayKey) + " of " + Tasks.targetOf(win.task) : "Done today")
                            : Tasks.targetOf(win.task) > 1 ? "Add one · " + Tasks.countOf(win.task, Tasks.todayKey) + " of " + Tasks.targetOf(win.task) : "Mark today done"
                        color: win.doneToday ? Colors.secondary_container : Tasks.accentFor(win.task)
                        contentColor: win.doneToday ? Colors.on_secondary_container : Tasks.onAccentFor(win.task)
                        opacity: Math.max(0, Math.min(1, markBtnSv.value * 1.6))
                        scale: 0.9 + 0.1 * markBtnSv.value
                        onClicked: win.markToday()
                    }
                }
            }

            // ---- day popover: note, count and rest day for one heatmap day ----
            MouseArea {
                anchors.fill: parent
                enabled: win.dayOpen || win.helpOpen || (win.page === "form" && Tasks.count > 0)
                visible: enabled
                z: 9
                onClicked: {
                    if (win.helpOpen)
                        win.helpOpen = false;
                    else if (win.dayOpen)
                        win.closeDay();
                    else
                        win.page = "list";
                }
            }

            // ---- tips: only shown when asked for, so the panel stays clean ----
            Rectangle {
                id: helpCard
                readonly property var sections: [
                    { title: "Heatmap", icon: "grid_view", cols: 1, rows: [
                        { keys: ["Click"], text: "Pick a day, tick it in the list" },
                        { keys: ["Right-click"], text: "Note, count or rest day" },
                        { keys: ["Busy / Rest"], text: "Half goal or pause, for every tracker" }
                    ] },
                    { title: "Keyboard", icon: "keyboard", cols: 2, rows: [
                        { keys: ["↑", "↓"], text: "Select" },
                        { keys: ["Space"], text: "Tick today" },
                        { keys: ["N"], text: "New" },
                        { keys: ["E"], text: "Edit" },
                        { keys: ["A"], text: "Archive" },
                        { keys: ["Del"], text: "Remove" },
                        { keys: ["←", "→"], text: "Page" },
                        { keys: ["Esc"], text: "Close" }
                    ] },
                    { title: "Reorder", icon: "swap_vert", cols: 1, rows: [
                        { keys: ["Hold"], text: "Drag an avatar" },
                        { keys: ["Shift", "↑", "↓"], text: "Move selected" }
                    ] }
                ]
                z: 10
                width: 320
                height: helpCol.implicitHeight + 32
                radius: Motion.shapeLarge
                color: Colors.inverse_surface
                x: Math.max(8, Math.min(card.width - width - 8, win.helpX - width))
                y: Math.max(8, Math.min(win.helpY + 8, card.height - height - 8))
                transformOrigin: Item.TopRight
                opacity: win.helpOpen ? 1 : 0
                SpringValue {
                    id: helpScaleSv
                    target: win.helpOpen ? 1 : 0.6
                    stiffness: 520
                    ratio: 0.8
                }
                scale: helpScaleSv.value
                visible: opacity > 0.02
                Behavior on opacity { Fade {} }

                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    id: helpCol
                    x: 16
                    y: 16
                    width: parent.width - 32
                    spacing: 14

                    Repeater {
                        model: helpCard.sections
                        delegate: ColumnLayout {
                            id: sec
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 8

                            RowLayout {
                                spacing: 8
                                Icon { size: 18; name: sec.modelData.icon; color: Colors.inverse_primary }
                                StyledText {
                                    role: "labelLarge"
                                    emphasized: true
                                    color: Colors.inverse_primary
                                    text: sec.modelData.title
                                }
                            }

                            GridLayout {
                                Layout.fillWidth: true
                                columns: sec.modelData.cols
                                columnSpacing: 16
                                rowSpacing: 6

                                Repeater {
                                    model: sec.modelData.rows
                                    delegate: RowLayout {
                                        id: tip
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        spacing: 8

                                        // fixed-width key column so the labels line up
                                        Item {
                                            Layout.preferredWidth: sec.modelData.cols === 2 ? 60 : 92
                                            Layout.preferredHeight: 22
                                            Row {
                                                spacing: 4
                                                Repeater {
                                                    model: tip.modelData.keys
                                                    delegate: Rectangle {
                                                        id: cap
                                                        required property string modelData
                                                        width: capText.implicitWidth + 12
                                                        height: 22
                                                        radius: Motion.shapeSmall
                                                        color: Qt.alpha(Colors.inverse_on_surface, 0.14)
                                                        StyledText {
                                                            id: capText
                                                            anchors.centerIn: parent
                                                            role: "labelMedium"
                                                            emphasized: true
                                                            color: Colors.inverse_on_surface
                                                            text: cap.modelData
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            role: "bodySmall"
                                            color: Colors.inverse_on_surface
                                            elide: Text.ElideRight
                                            text: tip.modelData.text
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Rectangle {
                id: dayPop
                readonly property real pw: 252
                readonly property real ph: dayCol.implicitHeight + 24
                readonly property real targetX: Math.max(8, Math.min(card.width - pw - 8, win.dayX + win.daySize / 2 - pw / 2))
                readonly property real targetY: win.dayY + win.daySize + 10 + ph > card.height - 8 ? win.dayY - ph - 10 : win.dayY + win.daySize + 10
                SpringValue { id: dayScaleSv; target: win.dayOpen ? 1 : 0.6; stiffness: 440; ratio: 0.8 }
                SpringValue { id: dayXSv; target: dayPop.targetX; stiffness: 520; ratio: 0.82 }
                SpringValue { id: dayYSv; target: dayPop.targetY; stiffness: 520; ratio: 0.82 }
                z: 10
                width: pw
                height: ph
                radius: Motion.shapeLarge
                color: Colors.surface_container_highest
                x: dayXSv.value
                y: dayYSv.value
                transformOrigin: Item.Center
                opacity: win.dayOpen ? 1 : 0
                scale: dayScaleSv.value
                visible: win.dayOpen || opacity > 0.02
                Behavior on opacity { Fade {} }

                MouseArea { anchors.fill: parent }

                ColumnLayout {
                    id: dayCol
                    x: 12
                    y: 12
                    width: parent.width - 24
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        StyledText {
                            Layout.fillWidth: true
                            role: "titleMedium"
                            emphasized: true
                            text: win.dayKey ? Qt.formatDate(Tasks.dateOf(win.dayKey), "ddd, d MMM") : ""
                        }
                        IconButton {
                            icon: "close"; size: "xs"; onClicked: win.closeDay()
                            Tooltip { text: "Close" }
                        }
                    }

                    TextField {
                        id: dayNote
                        Layout.fillWidth: true
                        label: "Note"
                        leadingIcon: "edit_note"
                        onAccepted: win.closeDay()
                    }

                    // count tasks: step the day's count
                    Collapse {
                        open: win.dayCount
                        frameSpring: true
                        Layout.fillWidth: true
                        RowLayout {
                            spacing: 8
                            StyledText {
                                Layout.fillWidth: true
                                role: "bodyMedium"
                                text: "Count"
                            }
                            IconButton {
                                icon: "remove"
                                style: "tonal"
                                size: "xs"
                                enabled: !!win.task && Tasks.countOf(win.task, win.dayKey) > 0
                                onClicked: Tasks.setCount(win.task.id, win.dayKey, Tasks.countOf(win.task, win.dayKey) - 1)
                                Tooltip { text: "Decrease count" }
                            }
                            RollingDigits {
                                Layout.preferredWidth: implicitWidth + 4
                                role: "titleMedium"
                                text: win.task ? String(Tasks.countOf(win.task, win.dayKey)) : "0"
                            }
                            StyledText {
                                role: "bodyMedium"
                                color: Colors.on_surface_variant
                                text: win.task ? "of " + Tasks.targetOf(win.task) : ""
                            }
                            IconButton {
                                icon: "add"
                                style: "tonal"
                                size: "xs"
                                onClicked: Tasks.setCount(win.task.id, win.dayKey, Tasks.countOf(win.task, win.dayKey) + 1)
                                Tooltip { text: "Increase count" }
                            }
                        }
                    }

                    // a rest day keeps the streak alive (a few per month)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Icon {
                            name: "ac_unit"
                            color: win.task && Tasks.isSkipped(win.task, win.dayKey) ? Colors.tertiary : Colors.on_surface_variant
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            StyledText {
                                role: "bodyMedium"
                                emphasized: true
                                text: "Rest day"
                            }
                            StyledText {
                                role: "labelSmall"
                                color: Colors.on_surface_variant
                                text: win.task ? Tasks.freezesLeft(win.task, win.dayKey) + " of " + Tasks.freezesPerMonth + " left this month" : ""
                            }
                        }
                        Switch {
                            showIcons: false
                            enabled: !!win.task && win.dayOpen && Tasks.canSkip(win.task, win.dayKey)
                            checked: !!win.task && Tasks.isSkipped(win.task, win.dayKey)
                            onToggled: Tasks.setSkip(win.task.id, win.dayKey, !Tasks.isSkipped(win.task, win.dayKey))
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Button {
                            style: "text"
                            text: "Clear day"
                            onClicked: {
                                Tasks.clearDay(win.task.id, win.dayKey);
                                dayNote.text = "";
                                win.dayOpen = false;
                            }
                        }
                        Item { Layout.fillWidth: true }
                        Button {
                            style: "tonal"
                            text: "Done"
                            onClicked: win.closeDay()
                        }
                    }
                }
            }
        }
    }
}
