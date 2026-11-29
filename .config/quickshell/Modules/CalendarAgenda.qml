pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services

// The calendar's right pane for the picked day: the date (the number rolls, the words cross-fade), how far it is
// from today and its lunar date as two pills, a tertiary banner on a day off, and the day's events as a connected
// list (own events, subscribed calendars), all day first. Its height springs as the day changes.
// The header's add button (and a tap on an own event, or Enter on the grid) swaps the list for CalendarEventForm;
// its tune button asks the panel for the settings sheet; a tap on a subscribed
// calendar's event opens its details in the row.
ColumnLayout {
    id: root

    // the calendar's picked day and today, as local dates
    property var date: new Date()
    property var today: new Date()
    // the panel is up: the rows replay their entrance on every open
    property bool active: false
    // the event form is up in place of the list
    property bool editing: false
    // the subscribed calendar row showing its details ("" = none)
    property string expandedOcc: ""

    function newEvent() {
        expandedOcc = "";
        editing = true;
        form.openNew();
    }
    function editEvent(id) {
        expandedOcc = "";
        editing = true;
        form.openEdit(id);
    }
    function closeForm() { editing = false; }
    // Enter on the grid: the day's first event (own ones open in the form, a subscribed one shows its details)
    function openFirst() {
        const e = items[0];
        if (!e)
            return;
        if (e.kind === "feed")
            expandedOcc = expandedOcc === e.occ ? "" : e.occ;
        else
            editEvent(e.id);
    }

    // the header's settings button
    signal settingsRequested()
    onActiveChanged: if (!active) {
        editing = false;
        expandedOcc = "";
    }
    onKeyChanged: expandedOcc = ""

    spacing: 0

    readonly property string key: Calendar.keyOf(date)
    readonly property var holiday: Calendar.holidayOn(key)
    // the banner says the day off, so it isn't a row too
    readonly property var items: Calendar.eventsOn(key).filter(e => e.kind !== "holiday")
    // the last day off shown, so the banner keeps its words while it folds away
    property var lastHoliday: null
    readonly property var shownHoliday: holiday || lastHoliday
    onHolidayChanged: if (holiday) lastHoliday = holiday

    readonly property var repeatWords: ({ daily: "Every day", weekly: "Every week", monthly: "Every month", yearly: "Every year" })

    function relativeDay(target) {
        const t = new Date(today.getFullYear(), today.getMonth(), today.getDate());
        const d = new Date(target.getFullYear(), target.getMonth(), target.getDate());
        const n = Math.round((d - t) / 86400000);
        return n === 0 ? "Today" : n === 1 ? "Tomorrow" : n === -1 ? "Yesterday" : n > 1 ? `In ${n} days` : `${-n} days ago`;
    }
    function isoWeek(d) {
        const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
        const dayNum = t.getUTCDay() || 7;
        t.setUTCDate(t.getUTCDate() + 4 - dayNum);
        const yearStart = new Date(Date.UTC(t.getUTCFullYear(), 0, 1));
        return Math.ceil((((t - yearStart) / 86400000) + 1) / 7);
    }
    function dayOfYear(d) {
        const start = new Date(d.getFullYear(), 0, 0);
        return Math.floor((new Date(d.getFullYear(), d.getMonth(), d.getDate()) - start) / 86400000);
    }
    function daysInYear(y) {
        return (y % 4 === 0 && (y % 100 !== 0 || y % 400 === 0)) ? 366 : 365;
    }
    readonly property string weekdayFull: Qt.formatDate(date, "dddd")
    readonly property string yearMeta: "W" + isoWeek(date) + " · " + dayOfYear(date) + "/" + daysInYear(date.getFullYear())
    // the quieter line under a row's title
    function detailOf(e) {
        if (e.kind === "feed")
            return [e.location, e.source].filter(x => !!x).join(" · ");
        return repeatWords[e.repeat] || "";
    }

    readonly property bool isHoliday: holiday !== null
    readonly property bool isToday: Calendar.keyOf(date) === Calendar.keyOf(today)
    readonly property color heroBg: isHoliday ? Colors.tertiary_container : Colors.surface_container_highest
    readonly property color heroFg: isHoliday ? Colors.on_tertiary_container : Colors.on_surface
    readonly property color heroMuted: isHoliday ? Qt.alpha(Colors.on_tertiary_container, 0.8) : Colors.on_surface_variant

    // ---- editorial hero slab: date numeral, weekday/month, actions, relative & lunar pills, holiday banner ----
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: heroCol.implicitHeight + 28
        radius: Motion.shapeLargeIncreased
        color: root.heroBg
        Behavior on color { ColorFade {} }

        ColumnLayout {
            id: heroCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                // Sculpted date numeral badge
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: Math.max(54, dayNum.implicitWidth + 20)
                    implicitHeight: 54
                    radius: Motion.shapeLarge
                    color: root.isHoliday ? Colors.tertiary : root.isToday ? Colors.primary : Colors.primary_container
                    Behavior on color { ColorFade {} }

                    RollingDigits {
                        id: dayNum
                        anchors.centerIn: parent
                        role: "headlineMedium"
                        emphasized: true
                        preset: "clock"
                        active: root.isToday || root.isHoliday
                        color: root.isHoliday ? Colors.on_tertiary : root.isToday ? Colors.on_primary : Colors.on_primary_container
                        text: String(root.date.getDate())
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 0
                    // Expressive Google Sans Flex split-axis weekday (chunky wide prefix + thin condensed tail)
                    Row {
                        Layout.fillWidth: true
                        spacing: 0
                        clip: true
                        SwapText {
                            role: "headlineSmall"
                            emphasized: true
                            widthAxis: 118
                            roundness: 100
                            weightAxis: 860
                            gradeAxis: 70
                            color: root.heroFg
                            value: root.weekdayFull.slice(0, 3)
                        }
                        SwapText {
                            role: "headlineSmall"
                            emphasized: false
                            widthAxis: 76
                            roundness: 25
                            weightAxis: 340
                            gradeAxis: 0
                            color: root.heroMuted
                            value: root.weekdayFull.slice(3)
                        }
                    }
                    SwapText {
                        Layout.fillWidth: true
                        role: "bodyMedium"
                        color: root.heroMuted
                        elide: Text.ElideRight
                        value: Qt.formatDate(root.date, "MMMM yyyy")
                    }
                }
                // the settings sheet (grid and subscribed calendars); steps aside while the form is up
                Collapse {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.fillWidth: false
                    horizontal: true
                    open: !root.editing
                    frameSpring: true
                    IconButton {
                        icon: "tune"
                        Tooltip { text: "Calendar settings"; below: true }
                        onClicked: root.settingsRequested()
                    }
                }
                // new event; turns into a close while the form is up
                IconButton {
                    Layout.alignment: Qt.AlignVCenter
                    icon: "add"
                    style: root.editing ? "standard" : "filled"
                    size: "m"
                    iconRotation: addTurn.value
                    SpringValue { id: addTurn; target: root.editing ? 45 : 0; stiffness: 800; ratio: 0.6; epsilon: 0.1 }
                    Tooltip { text: root.editing ? "Close" : "New event"; below: true }
                    onClicked: root.editing ? root.closeForm() : root.newEvent()
                }
            }

            // ---- how far it is, lunar date, and ISO week / day-of-year ----
            Flow {
                Layout.fillWidth: true
                Layout.topMargin: 12
                spacing: 8

                // the pills spring to their words' width; the words sit on the left pad and the pill clips them, so no frame spills
                Rectangle {
                    id: relPill
                    height: 30
                    width: relW.value
                    radius: height / 2
                    color: root.isHoliday ? Colors.tertiary : root.isToday ? Colors.primary_container : Colors.secondary_container
                    Behavior on color { ColorFade {} }
                    clip: true
                    scale: relPop.value
                    SpringValue { id: relW; target: relLabel.implicitWidth + 28; stiffness: 800; ratio: 0.6; epsilon: 0.2 }
                    // a pop on every new pick
                    SpringValue { id: relPop; target: 1; stiffness: 800; ratio: 0.6; epsilon: 0.002 }

                    SwapText {
                        id: relLabel
                        anchors.left: parent.left
                        anchors.leftMargin: 14
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        emphasized: true
                        preset: "badge"
                        active: root.isToday || root.isHoliday
                        color: root.isHoliday ? Colors.on_tertiary : root.isToday ? Colors.on_primary_container : Colors.on_secondary_container
                        value: root.relativeDay(root.date)
                        onValueChanged: {
                            relPop.jump(0.85);
                            relPop.target = 1;
                        }
                    }
                }
                Rectangle {
                    height: 30
                    width: lunarW.value
                    radius: height / 2
                    color: root.isHoliday ? Qt.alpha(Colors.on_tertiary_container, 0.14) : Colors.surface
                    Behavior on color { ColorFade {} }
                    clip: true
                    SpringValue { id: lunarW; target: 12 + 16 + 6 + lunarLabel.implicitWidth + 14; stiffness: 800; ratio: 0.6; epsilon: 0.2 }

                    Icon {
                        id: lunarIcon
                        x: 12
                        anchors.verticalCenter: parent.verticalCenter
                        name: "dark_mode"
                        size: 16
                        color: root.heroMuted
                    }
                    SwapText {
                        id: lunarLabel
                        x: 12 + 16 + 6
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelMedium"
                        emphasized: true
                        color: root.heroFg
                        value: "Âm lịch " + Calendar.lunarLabel(root.date)
                    }
                }
                Rectangle {
                    height: 30
                    width: metaW.value
                    radius: height / 2
                    color: root.isHoliday ? Qt.alpha(Colors.on_tertiary_container, 0.14) : Colors.surface
                    Behavior on color { ColorFade {} }
                    clip: true
                    SpringValue { id: metaW; target: metaLabel.implicitWidth + 24; stiffness: 800; ratio: 0.6; epsilon: 0.2 }

                    SwapText {
                        id: metaLabel
                        anchors.left: parent.left
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelMedium"
                        emphasized: true
                        preset: "badge"
                        color: root.heroMuted
                        value: root.yearMeta
                    }
                }
            }

            // ---- statutory day off banner integrated in the hero slab ----
            Collapse {
                Layout.fillWidth: true
                open: root.isHoliday
                gap: 12
                frameSpring: true

                Rectangle {
                    implicitHeight: 56
                    radius: Motion.shapeLarge
                    color: Qt.alpha(Colors.on_tertiary_container, 0.12)

                    ShapeBadge {
                        id: partyBadge
                        x: 10
                        anchors.verticalCenter: parent.verticalCenter
                        width: 40
                        height: 40
                        shapeRest: "cookie9"
                        shapeActive: "sunny"
                        active: root.isHoliday
                        color: Colors.tertiary
                        Icon {
                            anchors.centerIn: parent
                            name: "celebration"
                            size: 20
                            color: Colors.on_tertiary
                        }
                    }
                    Column {
                        anchors.left: partyBadge.right
                        anchors.leftMargin: 10
                        anchors.right: offPill.left
                        anchors.rightMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        SwapText {
                            width: parent.width
                            role: "titleSmall"
                            emphasized: true
                            color: Colors.on_tertiary_container
                            elide: Text.ElideRight
                            value: root.shownHoliday ? root.shownHoliday.name : ""
                        }
                        SwapText {
                            width: parent.width
                            role: "bodySmall"
                            color: Qt.alpha(Colors.on_tertiary_container, 0.85)
                            elide: Text.ElideRight
                            value: !root.shownHoliday ? "" : root.shownHoliday.extra ? "Announced day off" : root.shownHoliday.en
                        }
                    }
                    Rectangle {
                        id: offPill
                        anchors.right: parent.right
                        anchors.rightMargin: 10
                        anchors.verticalCenter: parent.verticalCenter
                        height: 24
                        width: offTag.implicitWidth + 20
                        radius: height / 2
                        color: Colors.tertiary
                        StyledText {
                            id: offTag
                            anchors.centerIn: parent
                            role: "labelMedium"
                            emphasized: true
                            color: Colors.on_tertiary
                            text: "Day off"
                        }
                    }
                }
            }
        }
    }

    // ---- the event form, in place of the list ----
    Collapse {
        open: root.editing
        gap: 12
        frameSpring: true

        CalendarEventForm {
            id: form
            dayKey: root.key
            onDone: root.closeForm()
        }
    }

    // ---- the day's events: a connected list, or a quiet "Nothing planned" ----
    Collapse {
        open: !root.editing
        gap: 12
        frameSpring: true

    Item {
        implicitHeight: listH.value
        clip: true
        SpringValue { id: listH; target: list.implicitHeight; stiffness: 700; ratio: 0.9; epsilon: 0.2 }

        Column {
            id: list
            width: parent.width
            spacing: 2

            Rectangle {
                visible: root.items.length === 0
                width: parent.width
                height: 60
                radius: Motion.shapeLarge
                color: Colors.surface
                Appear { shown: root.active && root.items.length === 0; frameSpring: true }

                Row {
                    x: 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 10
                    ShapeBadge {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 36
                        height: 36
                        shapeRest: "clover4"
                        shapeActive: "clover4"
                        color: Colors.secondary_container
                        Icon {
                            anchors.centerIn: parent
                            name: "event_available"
                            size: 18
                            color: Colors.on_secondary_container
                        }
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "labelLarge"
                        emphasized: true
                        color: Colors.on_surface_variant
                        text: "Nothing planned"
                    }
                }
                Chip {
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    kind: "assist"
                    icon: "add"
                    text: "Add event"
                    onClicked: root.newEvent()
                }
            }

            Repeater {
                model: root.items
                delegate: SegmentedItem {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property string detail: root.detailOf(modelData)
                    readonly property bool isFeed: modelData.kind === "feed"
                    readonly property bool expanded: isFeed && root.expandedOcc === modelData.occ

                    first: index === 0
                    last: index === root.items.length - 1
                    hovered: tap.containsMouse
                    pressed: tap.pressed
                    selected: row.expanded

                    width: list.width
                    height: rowH.value
                    clip: true
                    SpringValue { id: rowH; target: row.expanded ? 56 + more.implicitHeight + 12 : 56; stiffness: 700; ratio: 0.9; epsilon: 0.2 }
                    color: Colors.surface
                    Appear { shown: root.active; delay: row.index * 30; frameSpring: true }

                    StateLayer {
                        hovered: tap.containsMouse
                        pressed: tap.pressed
                    }
                    // own events open in the form, a subscribed calendar's show their details here
                    MouseArea {
                        id: tap
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            if (row.isFeed)
                                root.expandedOcc = row.expanded ? "" : row.modelData.occ;
                            else
                                root.editEvent(row.modelData.id);
                        }
                    }

                    // bold color-bar accent
                    Rectangle {
                        id: swatch
                        x: 10
                        y: 12
                        width: 5
                        height: 32
                        radius: Motion.shapeFull
                        color: Calendar.colorOf(row.modelData.color)
                    }
                    // solid time pill
                    Rectangle {
                        id: timePill
                        anchors.left: swatch.right
                        anchors.leftMargin: 10
                        anchors.verticalCenter: swatch.verticalCenter
                        width: Math.max(58, timeLbl.implicitWidth + 16)
                        height: 26
                        radius: height / 2
                        color: Calendar.containerOf(row.modelData.color)

                        StyledText {
                            id: timeLbl
                            anchors.centerIn: parent
                            role: "labelMedium"
                            emphasized: true
                            color: Calendar.onContainerOf(row.modelData.color)
                            text: row.modelData.allDay ? "All day" : row.modelData.start
                        }
                    }
                    Column {
                        anchors.left: timePill.right
                        anchors.leftMargin: 10
                        anchors.right: kindIcon.visible ? kindIcon.left : parent.right
                        anchors.rightMargin: 12
                        anchors.verticalCenter: swatch.verticalCenter
                        StyledText {
                            id: titleText
                            width: parent.width
                            role: "titleSmall"
                            emphasized: true
                            elide: Text.ElideRight
                            text: row.modelData.title
                        }
                        StyledText {
                            visible: row.detail !== "" || (!row.modelData.allDay && row.modelData.end !== "")
                            width: parent.width
                            role: "bodySmall"
                            color: Colors.on_surface_variant
                            elide: Text.ElideRight
                            text: {
                                const parts = [];
                                if (!row.modelData.allDay && row.modelData.end !== "")
                                    parts.push("until " + row.modelData.end);
                                if (row.detail !== "")
                                    parts.push(row.detail);
                                return parts.join(" · ");
                            }
                        }
                    }
                    // a subscribed calendar's event (the chevron turns while its details show), or an own one that repeats
                    Icon {
                        id: kindIcon
                        visible: row.isFeed || (row.modelData.repeat || "none") !== "none"
                        anchors.right: parent.right
                        anchors.rightMargin: 16
                        anchors.verticalCenter: swatch.verticalCenter
                        name: row.isFeed ? "expand_more" : "repeat"
                        size: 20
                        color: Colors.on_surface_variant
                        rotation: turn.value
                        SpringValue { id: turn; target: row.expanded ? 180 : 0; stiffness: 800; ratio: 0.6; epsilon: 0.1 }
                    }

                    // a subscribed calendar's event, read-only: the whole title, when, where and which calendar
                    Column {
                        id: more
                        x: 16 + 44 + 12
                        y: 56
                        width: parent.width - x - 16
                        spacing: 6
                        opacity: row.expanded ? 1 : 0
                        Behavior on opacity { Fade {} }

                        StyledText {
                            visible: titleText.truncated
                            width: parent.width
                            role: "bodyMedium"
                            wrapMode: Text.Wrap
                            text: row.modelData.title
                        }
                        DetailLine {
                            icon: "schedule"
                            text: row.modelData.allDay ? "All day" : row.modelData.start + (row.modelData.end ? " – " + row.modelData.end : "")
                        }
                        DetailLine {
                            visible: (row.modelData.location || "") !== ""
                            icon: "location_on"
                            text: row.modelData.location || ""
                        }
                        DetailLine {
                            icon: "link"
                            text: (row.modelData.source || "Subscribed calendar") + " · read-only"
                        }
                    }
                }
            }
        }
    }
    }

    // a fact in a subscribed event's details: a small icon and words that wrap
    component DetailLine: Row {
        property string icon
        property string text
        width: parent ? parent.width : 0
        spacing: 8
        Icon {
            id: dlIcon
            name: parent.icon
            size: 18
            color: Colors.on_surface_variant
        }
        StyledText {
            width: parent.width - dlIcon.width - 8
            role: "bodyMedium"
            color: Colors.on_surface_variant
            wrapMode: Text.Wrap
            text: parent.text
        }
    }
}
