pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services

// The calendar's event form, in the day pane in place of the agenda: a title, all day or a start and end time
// (stepped five minutes at a time, wheel too), when to remind (filter chips), how it repeats (a connected group)
// and one of three colours. Delete asks once (the button grows into an error pill); Enter saves, Esc cancels.
// A new event lands on the picked day; an edited one follows the picked day too, unless it is a series that keeps
// repeating, which keeps its first day.
ColumnLayout {
    id: form

    // the calendar's picked day, "yyyy-MM-dd"
    property string dayKey: Calendar.todayKey
    // "" = a new event
    property string editId: ""
    property string seriesDate: ""

    property string title: ""
    property bool allDay: false
    property int startMin: 9 * 60
    property int endMin: 10 * 60
    property var remind: [10]
    property string repeat: "none"
    property int colorIndex: 0

    property bool confirmDelete: false

    signal done()

    readonly property var remindChoices: [
        { m: 0, t: "At start" }, { m: 10, t: "10 min" }, { m: 30, t: "30 min" }, { m: 60, t: "1 h" }, { m: 1440, t: "1 day" }
    ]
    readonly property var repeatChoices: [
        { k: "none", t: "Never" }, { k: "daily", t: "Daily" }, { k: "weekly", t: "Weekly" }, { k: "monthly", t: "Monthly" }, { k: "yearly", t: "Yearly" }
    ]

    function hhmm(m) { return Calendar.pad(Math.floor(m / 60)) + ":" + Calendar.pad(m % 60); }

    // a fresh form on the picked day: the next whole hour today, else 09:00
    function openNew() {
        editId = "";
        seriesDate = "";
        title = "";
        allDay = false;
        const now = new Date();
        startMin = dayKey === Calendar.todayKey && now.getHours() < 23 ? (now.getHours() + 1) * 60 : 9 * 60;
        endMin = Math.min(startMin + 60, 23 * 60 + 55);
        remind = [10];
        repeat = "none";
        colorIndex = 0;
        confirmDelete = false;
        titleField.text = "";
        titleField.forceActiveFocus();
    }
    function openEdit(id) {
        const e = Calendar.byId(id);
        if (!e)
            return;
        editId = id;
        seriesDate = (e.repeat || "none") !== "none" ? e.date : "";
        title = e.title;
        allDay = !e.start;
        startMin = e.start ? Calendar.minutesOf(e.start) : 9 * 60;
        endMin = e.end ? Calendar.minutesOf(e.end) : Math.min(startMin + 60, 23 * 60 + 55);
        remind = (e.remind || []).slice();
        repeat = e.repeat || "none";
        colorIndex = e.color || 0;
        confirmDelete = false;
        titleField.text = e.title;
        titleField.forceActiveFocus();
    }

    // a series that still repeats keeps its first day; anything else lands on the picked day
    function save() {
        if (title.trim() === "")
            return;
        const fields = {
            title: title,
            date: seriesDate !== "" && repeat !== "none" ? seriesDate : dayKey,
            start: allDay ? "" : hhmm(startMin),
            end: allDay ? "" : hhmm(endMin),
            remind: remind,
            repeat: repeat,
            color: colorIndex
        };
        if (editId === "")
            Calendar.addEvent(fields);
        else
            Calendar.updateEvent(editId, fields);
        done();
    }
    function remove() {
        if (!confirmDelete) {
            confirmDelete = true;
            return;
        }
        Calendar.removeEvent(editId);
        done();
    }

    // moving the start carries the end along, so the length stays
    function setStart(m) {
        const s = Math.max(0, Math.min(23 * 60 + 50, m));
        endMin = Math.max(s + 5, Math.min(23 * 60 + 55, endMin + s - startMin));
        startMin = s;
    }
    function setEnd(m) { endMin = Math.max(startMin + 5, Math.min(23 * 60 + 55, m)); }
    function toggleRemind(m) {
        const i = remind.indexOf(m);
        remind = i >= 0 ? remind.filter(x => x !== m) : remind.concat([m]).sort((a, b) => a - b);
    }

    spacing: 0
    Keys.onEscapePressed: form.done()

    // the delete question goes back after a while
    Timer {
        running: form.confirmDelete
        interval: 4000
        onTriggered: form.confirmDelete = false
    }

    TextField {
        id: titleField
        Layout.fillWidth: true
        label: "Title"
        onEdited: t => form.title = t
        onAccepted: form.save()
    }

    // ---- when: a connected group, the time rows fold away on an all-day event ----
    Column {
        Layout.fillWidth: true
        Layout.topMargin: 12
        spacing: 2

        // the all-day row's lower corners round off once the time rows have folded
        SpringValue { id: dayCorner; target: form.allDay ? Motion.shapeLarge : Motion.shapeExtraSmall; stiffness: 800; ratio: 0.6; epsilon: 0.1 }

        Rectangle {
            width: parent.width
            height: 56
            topLeftRadius: Motion.shapeLarge
            topRightRadius: Motion.shapeLarge
            bottomLeftRadius: dayCorner.value
            bottomRightRadius: dayCorner.value
            color: Colors.surface

            Icon {
                id: dayIcon
                x: 16
                anchors.verticalCenter: parent.verticalCenter
                name: "schedule"
                size: 20
                color: Colors.on_surface_variant
            }
            StyledText {
                anchors.left: dayIcon.right
                anchors.leftMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                role: "bodyLarge"
                text: "All day"
            }
            Switch {
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                checked: form.allDay
                onToggled: form.allDay = !form.allDay
            }
            MouseArea {
                anchors.fill: parent
                z: -1
                onClicked: form.allDay = !form.allDay
            }
        }
        Collapse {
            width: parent.width
            open: !form.allDay
            gap: 2
            frameSpring: true

            Column {
                spacing: 2
                TimeRow {
                    label: "Starts"
                    minutes: form.startMin
                    last: false
                    onStep: m => form.setStart(m)
                }
                TimeRow {
                    label: "Ends"
                    minutes: form.endMin
                    last: true
                    onStep: m => form.setEnd(m)
                }
            }
        }
    }

    // ---- remind ----
    StyledText {
        Layout.topMargin: 16
        Layout.leftMargin: 4
        role: "labelLarge"
        color: Colors.on_surface_variant
        text: "Remind me"
    }
    Flow {
        Layout.fillWidth: true
        Layout.topMargin: 8
        spacing: 8
        Repeater {
            model: form.remindChoices
            delegate: Chip {
                required property var modelData
                kind: "filter"
                text: modelData.m === 0 && form.allDay ? "At 9:00" : modelData.t
                selected: form.remind.indexOf(modelData.m) >= 0
                onClicked: form.toggleRemind(modelData.m)
            }
        }
    }

    // ---- repeat ----
    StyledText {
        Layout.topMargin: 16
        Layout.leftMargin: 4
        role: "labelLarge"
        color: Colors.on_surface_variant
        text: "Repeat"
    }
    Row {
        id: repeatRow
        Layout.fillWidth: true
        Layout.topMargin: 8
        spacing: 2
        Repeater {
            model: form.repeatChoices
            delegate: ConnectedButton {
                required property var modelData
                required property int index
                width: (repeatRow.width - 2 * (form.repeatChoices.length - 1)) / form.repeatChoices.length
                implicitHeight: 40
                position: index === 0 ? "first" : index === form.repeatChoices.length - 1 ? "last" : "middle"
                selected: form.repeat === modelData.k
                showCheck: false
                text: modelData.t
                onClicked: form.repeat = modelData.k
            }
        }
    }

    // ---- colour ----
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 16
        Layout.leftMargin: 4
        spacing: 12
        StyledText {
            Layout.fillWidth: true
            role: "labelLarge"
            color: Colors.on_surface_variant
            text: "Colour"
        }
        Repeater {
            model: 3
            delegate: Clickable {
                id: swatch
                required property int index
                readonly property bool picked: form.colorIndex === index
                implicitWidth: 36
                implicitHeight: 36
                restRadius: picked ? Motion.shapeMedium : height / 2
                pressedRadius: Motion.shapeSmall
                color: Calendar.colorOf(index)
                contentColor: Calendar.onColorOf(index)
                onClicked: form.colorIndex = index
                SpringValue { id: checkPop; target: swatch.picked ? 1 : 0.4; stiffness: 800; ratio: 0.6; epsilon: 0.002 }
                Icon {
                    anchors.centerIn: parent
                    name: "check"
                    size: 18
                    color: swatch.contentColor
                    opacity: swatch.picked ? 1 : 0
                    scale: checkPop.value
                    Behavior on opacity { Fade {} }
                }
            }
        }
    }

    // ---- actions: delete on the leading edge (edits only), Cancel and Save on the trailing one ----
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 20
        spacing: 8

        // a quiet icon button whose first press grows into an error pill that asks
        Clickable {
            id: deleteBtn
            visible: form.editId !== ""
            implicitHeight: 40
            implicitWidth: delW.value
            clip: true
            restRadius: height / 2
            color: form.confirmDelete ? Colors.error_container : Colors.secondary_container
            contentColor: form.confirmDelete ? Colors.on_error_container : Colors.error
            onClicked: form.remove()
            SpringValue { id: delW; target: form.confirmDelete ? 12 + 20 + 8 + delLabel.implicitWidth + 16 : 40; stiffness: 800; ratio: 0.6; epsilon: 0.2 }

            Icon {
                x: 10
                anchors.verticalCenter: parent.verticalCenter
                name: "delete"
                size: 20
                color: deleteBtn.contentColor
            }
            StyledText {
                id: delLabel
                x: 10 + 20 + 8
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                emphasized: true
                color: deleteBtn.contentColor
                opacity: form.confirmDelete ? 1 : 0
                Behavior on opacity { Fade {} }
                text: form.seriesDate !== "" ? "Delete all?" : "Delete event?"
            }
        }
        Item { Layout.fillWidth: true }
        // while the delete pill asks, it is the question: Cancel folds away to give it the room
        Collapse {
            horizontal: true
            open: !form.confirmDelete
            gap: 0
            frameSpring: true
            Button {
                style: "text"
                text: "Cancel"
                onClicked: form.done()
            }
        }
        Button {
            style: "filled"
            icon: "check"
            text: "Save"
            enabled: form.title.trim() !== ""
            onClicked: form.save()
        }
    }

    // one row of the when-group: a label and a stepper for hours and minutes (five at a time); the wheel steps too
    component TimeRow: Rectangle {
        id: tr
        property string label
        property int minutes
        property bool last
        signal step(int m)

        width: parent ? parent.width : 0
        height: 56
        topLeftRadius: Motion.shapeExtraSmall
        topRightRadius: Motion.shapeExtraSmall
        bottomLeftRadius: last ? Motion.shapeLarge : Motion.shapeExtraSmall
        bottomRightRadius: bottomLeftRadius
        color: Colors.surface

        StyledText {
            x: 16 + 20 + 12
            anchors.verticalCenter: parent.verticalCenter
            role: "bodyLarge"
            text: tr.label
        }
        Row {
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4

            IconButton { icon: "remove"; style: "tonal"; size: "xs"; anchors.verticalCenter: parent.verticalCenter; Tooltip { text: "Previous hour" } onClicked: tr.step(tr.minutes - 60) }
            RollingDigits {
                anchors.verticalCenter: parent.verticalCenter
                role: "titleLarge"
                text: Calendar.pad(Math.floor(tr.minutes / 60))
                WheelSteps { onStep: n => tr.step(tr.minutes + n * 60) }
            }
            IconButton { icon: "add"; style: "tonal"; size: "xs"; anchors.verticalCenter: parent.verticalCenter; Tooltip { text: "Next hour" } onClicked: tr.step(tr.minutes + 60) }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                role: "titleLarge"
                emphasized: true
                text: ":"
            }
            IconButton { icon: "remove"; style: "tonal"; size: "xs"; anchors.verticalCenter: parent.verticalCenter; Tooltip { text: "Previous 5 min" } onClicked: tr.step(tr.minutes - 5) }
            RollingDigits {
                anchors.verticalCenter: parent.verticalCenter
                role: "titleLarge"
                text: Calendar.pad(tr.minutes % 60)
                WheelSteps { onStep: n => tr.step(tr.minutes + n * 5) }
            }
            IconButton { icon: "add"; style: "tonal"; size: "xs"; anchors.verticalCenter: parent.verticalCenter; Tooltip { text: "Next 5 min" } onClicked: tr.step(tr.minutes + 5) }
        }
    }
    // one step per wheel notch (touchpads add up to a notch); up = later
    component WheelSteps: WheelHandler {
        property real acc: 0
        target: null
        signal step(int n)
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: w => {
            acc += w.angleDelta.y;
            const n = Math.trunc(acc / 120);
            if (n !== 0) {
                acc -= n * 120;
                step(n);
            }
        }
    }
}
