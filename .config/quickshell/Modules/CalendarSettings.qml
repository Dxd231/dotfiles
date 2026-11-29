pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services

// The calendar's settings sheet, in the day pane in place of the day (the tune button in its header): how the grid
// lays out weeks (Monday start, ISO week numbers), the subscribed calendars (colour, reminders, remove; add one by
// name and link, the sync button spins only while a fetch runs) and the panel's keys as keycaps.
// A calendar's link is a secret: only its host shows.
ColumnLayout {
    id: root

    // the sheet is up: the rows replay their entrance
    property bool active: false
    // the add-a-calendar fields are open
    property bool adding: false
    property string addError: ""
    // the calendar whose remove button is asking ("" = none)
    property string confirmId: ""

    signal done()

    onActiveChanged: if (!active) {
        adding = false;
        addError = "";
        confirmId = "";
    }

    function hostOf(url) {
        const m = /^\w+:\/\/([^\/?#:]+)/.exec(url || "");
        return m ? m[1] : "";
    }
    function feedOf(s) { return Calendar.feeds[s.id] || null; }
    // the quieter line under a calendar's name: where it comes from and how many events, or what went wrong
    function detailOf(s) {
        const f = feedOf(s);
        if (!f || !f.fetchedAt)
            return Calendar.fetching ? "Fetching…" : f && f.error === "libs" ? "Needs the ICS libraries" : f && f.error ? f.error : "Not fetched yet";
        if (f.error)
            return f.error === "libs" ? "Needs the ICS libraries" : f.error;
        const n = (f.events || []).length;
        return hostOf(s.url) + " · " + n + (n === 1 ? " event" : " events");
    }

    function startAdding() {
        adding = true;
        addError = "";
        nameField.text = "";
        urlField.text = "";
        Qt.callLater(() => nameField.forceActiveFocus());
    }
    function add() {
        const url = urlField.text.trim();
        if (url === "")
            return;
        const id = Calendar.addSub(nameField.text, url);
        if (id === "") {
            addError = "Needs an https:// or webcal:// link";
            return;
        }
        adding = false;
        addError = "";
    }
    function remove(id) {
        if (confirmId !== id) {
            confirmId = id;
            return;
        }
        confirmId = "";
        Calendar.removeSub(id);
    }

    spacing: 0
    Keys.onEscapePressed: {
        if (adding)
            adding = false;
        else
            done();
    }

    // the remove question goes back after a while
    Timer {
        running: root.confirmId !== ""
        interval: 4000
        onTriggered: root.confirmId = ""
    }

    // ---- header: back to the day ----
    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: 48
        spacing: 8

        IconButton {
            Layout.alignment: Qt.AlignVCenter
            icon: "arrow_back"
            Tooltip { text: "Back"; below: true }
            onClicked: root.done()
        }
        StyledText {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            role: "titleLarge"
            emphasized: true
            elide: Text.ElideRight
            text: "Calendar settings"
        }
    }

    // ---- the grid ----
    SectionHead {
        text: "Grid"
    }
    Column {
        Layout.fillWidth: true
        spacing: 2

        SwitchRow {
            first: true
            icon: "calendar_today"
            text: "Weeks start on Monday"
            checked: Calendar.mondayStart
            onToggle: Calendar.setPref("mondayStart", !Calendar.mondayStart)
        }
        SwitchRow {
            last: true
            icon: "tag"
            text: "Week numbers"
            checked: Calendar.weekNumbers
            onToggle: Calendar.setPref("weekNumbers", !Calendar.weekNumbers)
        }
    }

    // ---- subscribed calendars ----
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 16
        spacing: 8

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            role: "labelLarge"
            emphasized: true
            color: Colors.primary
            text: "Subscribed calendars"
        }
        // fetch them all again; spins only while a fetch runs, then finishes its turn
        IconButton {
            id: syncBtn
            icon: "sync"
            enabled: Calendar.subs.length > 0
            iconRotation: -spin
            property real spin: 0
            NumberAnimation on spin {
                id: spinAnim
                running: Calendar.fetching
                loops: Animation.Infinite
                from: 0
                to: 360
                duration: 1000
            }
            NumberAnimation {
                id: spinOut
                target: syncBtn
                property: "spin"
                to: 360
                duration: 300
                easing.type: Easing.OutCubic
            }
            Connections {
                target: Calendar
                function onFetchingChanged() {
                    if (!Calendar.fetching && syncBtn.spin > 0) {
                        spinOut.from = syncBtn.spin;
                        spinOut.restart();
                    }
                }
            }
            Tooltip { text: "Sync calendars" }
            onClicked: Calendar.refreshFeeds(true)
        }
    }

    // the feeds can't be read without the ICS libraries
    Collapse {
        open: !Calendar.libs && Calendar.subs.length > 0
        gap: 8
        frameSpring: true

        Rectangle {
            implicitHeight: libsText.implicitHeight + 24
            radius: Motion.shapeLarge
            color: Colors.error_container

            Icon {
                id: libsIcon
                x: 16
                y: 12
                name: "error"
                size: 20
                color: Colors.on_error_container
            }
            StyledText {
                id: libsText
                anchors.left: libsIcon.right
                anchors.leftMargin: 12
                anchors.right: parent.right
                anchors.rightMargin: 16
                y: 12
                role: "bodyMedium"
                color: Colors.on_error_container
                wrapMode: Text.Wrap
                text: "Needs python-icalendar, python-recurring-ical-events and python-x-wr-timezone"
            }
        }
    }

    Column {
        Layout.fillWidth: true
        Layout.topMargin: 8
        spacing: 2

        Rectangle {
            visible: Calendar.subs.length === 0
            width: parent.width
            height: 56
            radius: Motion.shapeLarge
            color: Colors.surface
            Appear { shown: root.active && Calendar.subs.length === 0; frameSpring: true }

            Row {
                x: 16
                anchors.verticalCenter: parent.verticalCenter
                spacing: 12
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "link"
                    size: 20
                    color: Colors.on_surface_variant
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    color: Colors.on_surface_variant
                    text: "No calendars yet"
                }
            }
        }

        Repeater {
            model: Calendar.subs
            delegate: Rectangle {
                id: row
                required property var modelData
                required property int index
                readonly property bool asking: root.confirmId === modelData.id
                readonly property var feed: root.feedOf(modelData)
                readonly property bool failed: !!(feed && feed.error)

                width: parent.width
                height: 64
                topLeftRadius: index === 0 ? Motion.shapeLarge : Motion.shapeExtraSmall
                topRightRadius: topLeftRadius
                bottomLeftRadius: index === Calendar.subs.length - 1 ? Motion.shapeLarge : Motion.shapeExtraSmall
                bottomRightRadius: bottomLeftRadius
                color: Colors.surface
                Appear { shown: root.active; delay: row.index * 30; frameSpring: true }

                // its colour; a tap moves to the next of the three
                Clickable {
                    id: swatch
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    width: 40
                    height: 40
                    restRadius: width / 2
                    contentColor: Calendar.colorOf(row.modelData.color)
                    onClicked: Calendar.updateSub(row.modelData.id, { color: ((row.modelData.color || 0) + 1) % 3 })
                    Rectangle {
                        anchors.centerIn: parent
                        width: 16
                        height: 16
                        radius: Motion.shapeFull
                        color: swatch.contentColor
                    }
                }
                Column {
                    anchors.left: swatch.right
                    anchors.leftMargin: 8
                    anchors.right: trailing.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    StyledText {
                        width: parent.width
                        role: "bodyLarge"
                        elide: Text.ElideRight
                        text: row.modelData.name
                    }
                    SwapText {
                        width: parent.width
                        role: "bodySmall"
                        color: row.failed ? Colors.error : Colors.on_surface_variant
                        elide: Text.ElideRight
                        value: root.detailOf(row.modelData)
                    }
                }
                Row {
                    id: trailing
                    anchors.right: parent.right
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8

                    // reminders 10 min before its events; folds away while remove asks, to give it the room
                    Collapse {
                        anchors.verticalCenter: parent.verticalCenter
                        horizontal: true
                        open: !row.asking
                        frameSpring: true
                        Row {
                            spacing: 6
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "notifications"
                                filled: !!row.modelData.notify
                                size: 18
                                color: row.modelData.notify ? Colors.primary : Colors.on_surface_variant
                            }
                            Switch {
                                anchors.verticalCenter: parent.verticalCenter
                                checked: !!row.modelData.notify
                                onToggled: Calendar.updateSub(row.modelData.id, { notify: !row.modelData.notify })
                            }
                        }
                    }
                    // a quiet icon button whose first press grows into an error pill that asks
                    Clickable {
                        id: removeBtn
                        anchors.verticalCenter: parent.verticalCenter
                        width: removeW.value
                        height: 40
                        clip: true
                        restRadius: height / 2
                        color: row.asking ? Colors.error_container : Qt.alpha(Colors.error_container, 0)
                        contentColor: row.asking ? Colors.on_error_container : Colors.on_surface_variant
                        onClicked: root.remove(row.modelData.id)
                        SpringValue { id: removeW; target: row.asking ? 10 + 20 + 8 + removeLabel.implicitWidth + 16 : 40; stiffness: 800; ratio: 0.6; epsilon: 0.2 }

                        Icon {
                            x: 10
                            anchors.verticalCenter: parent.verticalCenter
                            name: "delete"
                            size: 20
                            color: removeBtn.contentColor
                        }
                        StyledText {
                            id: removeLabel
                            x: 10 + 20 + 8
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelLarge"
                            emphasized: true
                            color: removeBtn.contentColor
                            opacity: row.asking ? 1 : 0
                            Behavior on opacity { Fade {} }
                            text: "Remove?"
                        }
                    }
                }
            }
        }
    }

    // ---- add one: a button that opens into a name and a link ----
    Collapse {
        open: !root.adding
        gap: 12
        frameSpring: true
        Item {
            implicitHeight: addBtn.implicitHeight
            Button {
                id: addBtn
                style: "tonal"
                icon: "add"
                text: "Add calendar"
                onClicked: root.startAdding()
            }
        }
    }
    Collapse {
        open: root.adding
        gap: 12
        frameSpring: true

        Column {
            spacing: 8
            TextField {
                id: nameField
                width: parent.width
                label: "Name"
                onAccepted: urlField.forceActiveFocus()
            }
            TextField {
                id: urlField
                width: parent.width
                label: "Link (https or webcal)"
                leadingIcon: "link"
                onEdited: root.addError = ""
                onAccepted: root.add()
            }
            Collapse {
                width: parent.width
                open: root.addError !== ""
                frameSpring: true
                StyledText {
                    leftPadding: 16
                    role: "bodySmall"
                    color: Colors.error
                    text: root.addError
                }
            }
            Item {
                width: parent.width
                height: addRow.implicitHeight
                Row {
                    id: addRow
                    anchors.right: parent.right
                    spacing: 8
                    Button {
                        style: "text"
                        text: "Cancel"
                        onClicked: root.adding = false
                    }
                    Button {
                        style: "filled"
                        icon: "check"
                        text: "Add"
                        enabled: urlField.text.trim() !== ""
                        onClicked: root.add()
                    }
                }
            }
        }
    }

    // ---- keys: what the panel answers to, once clicked into ----
    SectionHead {
        text: "Keys"
    }
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: keyFlow.implicitHeight + 24
        radius: Motion.shapeLarge
        color: Colors.surface_container_highest

        Flow {
            id: keyFlow
            x: 16
            y: 12
            width: parent.width - 32
            spacing: 12
            Repeater {
                model: [
                    { k: ["←", "→"], t: "Day" }, { k: ["↑", "↓"], t: "Week" }, { k: ["PgUp", "PgDn"], t: "Month" },
                    { k: ["Shift", "PgUp"], t: "Year" }, { k: ["T"], t: "Today" }, { k: ["N"], t: "New event" },
                    { k: ["↵"], t: "Open" }, { k: ["Esc"], t: "Back" }
                ]
                delegate: Row {
                    id: keyItem
                    required property var modelData
                    spacing: 4
                    Repeater {
                        model: keyItem.modelData.k
                        delegate: KeyCap {
                            required property string modelData
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData
                        }
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        leftPadding: 2
                        role: "labelMedium"
                        color: Colors.on_surface_variant
                        text: keyItem.modelData.t
                    }
                }
            }
        }
    }

    // a section's name over its group
    component SectionHead: StyledText {
        Layout.fillWidth: true
        Layout.topMargin: 16
        Layout.bottomMargin: 8
        Layout.leftMargin: 4
        role: "labelLarge"
        emphasized: true
        color: Colors.primary
    }

    // a row of a connected group with a switch at the end; the whole row toggles it
    component SwitchRow: Rectangle {
        id: sr
        property bool first: false
        property bool last: false
        property string icon
        property string text
        property bool checked
        signal toggle()

        width: parent ? parent.width : 0
        height: 56
        topLeftRadius: first ? Motion.shapeLarge : Motion.shapeExtraSmall
        topRightRadius: topLeftRadius
        bottomLeftRadius: last ? Motion.shapeLarge : Motion.shapeExtraSmall
        bottomRightRadius: bottomLeftRadius
        color: Colors.surface

        StateLayer {
            hovered: srTap.containsMouse
            pressed: srTap.pressed
        }
        MouseArea {
            id: srTap
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: sr.toggle()
        }
        Icon {
            id: srIcon
            x: 16
            anchors.verticalCenter: parent.verticalCenter
            name: sr.icon
            size: 20
            color: Colors.on_surface_variant
        }
        StyledText {
            anchors.left: srIcon.right
            anchors.leftMargin: 12
            anchors.right: srSwitch.left
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            role: "bodyLarge"
            elide: Text.ElideRight
            text: sr.text
        }
        Switch {
            id: srSwitch
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            checked: sr.checked
            onToggled: sr.toggle()
        }
    }
}
