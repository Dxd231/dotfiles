pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Subtitles from jimaku.cc for the video in mpv, opened from mpv with Alt+j (IPC jimakuPanel toggle).
// Shows what was fetched and why, every file Jimaku has for the episode (click one to swap, the block
// icon bans its author), and the controls to look again, fix the Jimaku entry or connect the API key.
BarPopup {
    id: win

    // same layer namespace as the calendar so Hyprland's existing layer rule styles it too
    WlrLayershell.namespace: "quickshell:calendar_popup"
    panelWidth: 440
    spacing: 14
    animateHeight: true

    // opened from mpv, not from a bar item: sit in the middle under the bar
    onIsOpenChanged: {
        if (isOpen) {
            margins.left = Math.max(0, Math.round(((screen ? screen.width : 1920) - implicitWidth) / 2));
            fixOpen = false;
            keyField.text = "";
            if (Jimaku.path !== "" && Jimaku.hasKey && Jimaku.current === null)
                Jimaku.fetch();
        }
    }

    property bool fixOpen: false

    // the badge glyph follows the state; every change pops the new one in on a 100 Hz spring
    readonly property string glyph: !haveFile ? "subtitles" : !Jimaku.hasKey ? "key" : busy ? "subtitles"
        : !cur ? "subtitles" : cur.state === "saved" ? "check" : cur.state === "none" ? "subtitles_off" : "error"
    SpringValue { id: popSv; target: 1; stiffness: 800; ratio: 0.6; epsilon: 0.002 }
    onGlyphChanged: {
        popSv.jump(0.2);
        popSv.target = 1;
    }
    // a subtitle landing gives the badge a little hop
    Connections {
        target: Jimaku
        function onStateChanged() {
            if (Jimaku.state === "saved") {
                badge.badgeScale = 1.22;
                settle.restart();
            }
        }
    }
    Timer {
        id: settle
        interval: 140
        onTriggered: badge.badgeScale = 1
    }

    // text that changes by sliding: the old line rises out, the new one comes up under it (100 Hz SpringValue)
    component SlideText: Item {
        id: st
        property string text
        property string role: "titleSmall"
        property bool jp: false
        property color color: Colors.on_surface
        property int elide: Text.ElideRight
        property string shownText: text
        property string oldText: ""
        implicitHeight: cur.implicitHeight
        clip: true
        SpringValue { id: slideSv; target: 1; stiffness: 380; ratio: 0.8; epsilon: 0.002 }
        onTextChanged: {
            if (text === shownText)
                return;
            oldText = shownText;
            shownText = text;
            slideSv.jump(0);
            slideSv.target = 1;
        }
        StyledText {
            width: parent.width
            y: -st.height * 0.6 * slideSv.value
            jp: st.jp
            role: st.role
            emphasized: true
            elide: st.elide
            color: st.color
            text: st.oldText
            opacity: Math.max(0, 1 - slideSv.value * 1.6)
        }
        StyledText {
            id: cur
            width: parent.width
            y: st.height * 0.6 * (1 - slideSv.value)
            jp: st.jp
            role: st.role
            emphasized: true
            elide: st.elide
            color: st.color
            text: st.shownText
            opacity: Math.min(1, slideSv.value * 1.6)
        }
    }

    // an mpv-only panel: focusing another window takes it down at once
    Connections {
        target: Lexicon
        function onOtherFocusedChanged() { if (Lexicon.otherFocused) win.hide(); }
    }

    IpcHandler {
        target: "jimakuPanel"
        function toggle(): void { win.toggle(); }
        function open(): void { win.show(); }
        function close(): void { win.hide(); }
    }

    readonly property var cur: Jimaku.current
    readonly property bool haveFile: Jimaku.path !== ""
    // read off the record itself: it can update a beat before Jimaku.searching does
    readonly property bool busy: Jimaku.searching || (cur !== null && cur.state === "searching")
    readonly property string entryName: cur && cur.entry ? (cur.entry.japanese || cur.entry.name) : ""

    readonly property string stateText: {
        if (!haveFile)
            return "Open a video in mpv";
        if (!Jimaku.hasKey)
            return "Connect Jimaku to fetch subtitles";
        if (busy)
            return "Finding subtitles…";
        if (!cur)
            return "Nothing fetched yet";
        if (cur.state === "saved")
            return "Saved · " + Jimaku.baseName(cur.saved);
        if (cur.state === "none")
            return "No usable subtitles on Jimaku" + (cur.nblocked > 0 ? " (" + cur.nblocked + " skipped)" : "");
        if (cur.state === "nokey")
            return "Jimaku needs a working API key";
        return cur.error || "Something went wrong";
    }
    readonly property bool bad: haveFile && !busy && Jimaku.hasKey && !!cur && cur.state !== "saved"
    readonly property bool saved: haveFile && !busy && !bad && !!cur && cur.state === "saved"
    readonly property color heroBg: bad ? Colors.error_container : saved ? Colors.primary_container : Colors.surface_container_highest
    readonly property color heroFg: bad ? Colors.on_error_container : saved ? Colors.on_primary_container : Colors.on_surface
    readonly property color heroMuted: bad ? Qt.alpha(Colors.on_error_container, 0.85) : saved ? Qt.alpha(Colors.on_primary_container, 0.82) : Colors.on_surface_variant

    function groupOf(name) {
        const m = String(name).match(/\[([^\]]+)\]|\(([^)]+)\)/);
        return m ? (m[1] || m[2]) : "";
    }
    function extOf(name) {
        const m = String(name).match(/\.([A-Za-z0-9]+)$/);
        return m ? m[1].toUpperCase() : "";
    }

    // ---- vivid hero slab: anime title, episode badge, status, saved-subtitle facts ----
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: heroCol.implicitHeight + 28
        radius: Motion.shapeLargeIncreased
        color: win.heroBg
        Behavior on color { ColorFade {} }
        Appear { shown: win.isOpen; frameSpring: true }

        ColumnLayout {
            id: heroCol
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
            spacing: 0

            RowLayout {
                Layout.fillWidth: true
                spacing: 14

                ShapeBadge {
                    id: badge
                    Layout.alignment: Qt.AlignVCenter
                    width: 60
                    height: 60
                    shapeRest: win.bad ? "boom" : "cookie4"
                    shapeActive: "sunny"
                    active: win.saved
                    busy: win.busy
                    color: win.bad ? Colors.error : win.saved ? Colors.primary : Colors.secondary_container
                    Icon {
                        anchors.centerIn: parent
                        size: 28
                        name: win.glyph
                        scale: popSv.value
                        rotation: (1 - popSv.value) * -50
                        color: win.bad ? Colors.on_error : win.saved ? Colors.on_primary : Colors.on_secondary_container
                    }
                }
                Connections {
                    target: win
                    function onBusyChanged() { if (!win.busy && win.haveFile) badge.finish(!win.bad); }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: 4

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        SlideText {
                            Layout.fillWidth: true
                            jp: true
                            role: "titleLarge"
                            color: win.heroFg
                            text: win.entryName !== "" ? win.entryName : (win.haveFile ? Mpv.title : "Jimaku")
                        }
                        Rectangle {
                            visible: win.cur !== null && win.cur.ep > 0
                            Layout.alignment: Qt.AlignVCenter
                            height: 24
                            width: epLbl.implicitWidth + 18
                            radius: height / 2
                            color: win.bad ? Colors.error : Colors.primary
                            StyledText {
                                id: epLbl
                                anchors.centerIn: parent
                                role: "labelMedium"
                                emphasized: true
                                preset: "badge"
                                color: win.bad ? Colors.on_error : Colors.on_primary
                                text: "Ep " + (win.cur ? win.cur.ep : "")
                            }
                        }
                    }
                    SlideText {
                        Layout.fillWidth: true
                        role: "labelLarge"
                        elide: Text.ElideMiddle
                        color: win.heroMuted
                        text: win.stateText
                    }
                }
            }

            // ---- facts about what was saved ----
            Collapse {
                open: win.cur !== null && win.cur.state === "saved"
                Layout.fillWidth: true
                gap: 12
                frameSpring: true
                Flow {
                    spacing: 6
                    ImmersionChip {
                        icon: "subtitles"
                        text: win.cur ? win.extOf(win.cur.chosen) : ""
                        tint: Colors.primary
                        ink: Colors.on_primary
                    }
                    ImmersionChip {
                        readonly property string cp: win.cur ? Lexicon.comprehension(win.cur.saved) : ""
                        visible: cp !== ""
                        icon: "translate"
                        ring: win.cur ? Lexicon.comprehensionParts(win.cur.saved) : null
                        text: cp
                        tint: Colors.secondary_container
                        ink: Colors.on_secondary_container
                    }
                    ImmersionChip {
                        visible: win.cur !== null && !!win.cur.converted
                        icon: "sync"
                        text: "Converted to SRT"
                        tint: Colors.surface
                        ink: Colors.on_surface
                    }
                    ImmersionChip {
                        visible: win.cur !== null && !!win.cur.cleaned
                        icon: "cleaning_services"
                        text: "Cleaned 中日 subs"
                        tint: Colors.tertiary_container
                        ink: Colors.on_tertiary_container
                    }
                }
            }
        }
    }

    // ---- API key ----
    Collapse {
        open: !Jimaku.hasKey
        Layout.fillWidth: true
        frameSpring: true
        ColumnLayout {
            spacing: 8
            Appear { shown: win.isOpen && !Jimaku.hasKey; frameSpring: true }
            StyledText {
                Layout.fillWidth: true
                role: "bodyMedium"
                wrapMode: Text.WordWrap
                color: Colors.on_surface_variant
                text: "Make a free account on jimaku.cc, create an API key on its account page and paste it here."
            }
            TextField {
                id: keyField
                Layout.fillWidth: true
                label: "API key"
                leadingIcon: "key"
                password: true
                onAccepted: t => { if (t.trim() !== "") Jimaku.setKey(t.trim()); }
            }
            Collapse {
                open: Jimaku.keyError !== ""
                Layout.fillWidth: true
                frameSpring: true
                StyledText {
                    role: "labelLarge"
                    color: Colors.error
                    text: Jimaku.keyError
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Button {
                    Layout.fillWidth: true
                    size: "s"
                    style: "tonal"
                    icon: "open_in_new"
                    text: "Open account page"
                    onClicked: Jimaku.openAccount()
                }
                Button {
                    Layout.fillWidth: true
                    size: "s"
                    icon: "check"
                    text: Jimaku.keyBusy ? "Checking…" : "Connect"
                    enabled: !Jimaku.keyBusy && keyField.text.trim() !== ""
                    onClicked: Jimaku.setKey(keyField.text.trim())
                }
            }
        }
    }

    // ---- every file Jimaku has for this episode: expressive connected cards ----
    Collapse {
        open: Jimaku.hasKey && Jimaku.candidates.length > 0
        Layout.fillWidth: true
        frameSpring: true
        Flickable {
            id: listView
            implicitHeight: Math.min(list.implicitHeight, 290)
            contentHeight: list.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Column {
                id: list
                width: listView.width
                spacing: 2
                Repeater {
                    model: Jimaku.candidates
                    delegate: Item {
                        id: slot
                        required property var modelData
                        required property int index
                        readonly property bool first: index === 0
                        readonly property bool last: index === Jimaku.candidates.length - 1
                        width: list.width
                        height: 60
                        // the rows come up one after another; the dimming of a banned one lives on the row itself
                        Appear { shown: win.isOpen; delay: 40 + Math.min(slot.index, 8) * 40; frameSpring: true }
                        Rectangle {
                            id: row
                            readonly property var modelData: slot.modelData
                            readonly property bool here: win.cur !== null && modelData.name === win.cur.chosen
                            readonly property string group: win.groupOf(modelData.name)
                            readonly property string ext: win.extOf(modelData.name)
                            readonly property color contentColor: here ? Colors.on_primary_container : Colors.on_surface

                            anchors.fill: parent
                            SpringValue {
                                id: innerR
                                target: row.here ? Motion.shapeLarge : rowTap.containsMouse ? Motion.shapeMedium : Motion.shapeExtraSmall
                                stiffness: 800
                                ratio: 0.6
                                epsilon: 0.1
                            }
                            topLeftRadius: slot.first ? Motion.shapeLarge : innerR.value
                            topRightRadius: topLeftRadius
                            bottomLeftRadius: slot.last ? Motion.shapeLarge : innerR.value
                            bottomRightRadius: bottomLeftRadius
                            color: here ? Colors.primary_container : Colors.surface
                            Behavior on color { ColorFade {} }
                            opacity: modelData.blocked ? 0.52 : 1

                            StateLayer {
                                hovered: rowTap.containsMouse && !row.modelData.blocked
                                pressed: rowTap.pressed && !row.modelData.blocked
                                color: row.contentColor
                            }
                            MouseArea {
                                id: rowTap
                                anchors.fill: parent
                                hoverEnabled: true
                                enabled: !row.modelData.blocked
                                cursorShape: Qt.PointingHandCursor
                                onClicked: Jimaku.pick(row.modelData)
                            }

                            Icon {
                                id: lead
                                anchors.left: parent.left
                                anchors.leftMargin: 14
                                anchors.verticalCenter: parent.verticalCenter
                                size: 20
                                name: row.modelData.blocked ? "block" : row.here ? "check" : "subtitles"
                                color: row.modelData.blocked ? Colors.error : row.contentColor
                            }
                            Column {
                                anchors.left: lead.right
                                anchors.leftMargin: 10
                                anchors.right: blockBtn.visible ? blockBtn.left : parent.right
                                anchors.rightMargin: blockBtn.visible ? 6 : 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4
                                StyledText {
                                    width: parent.width
                                    jp: true
                                    role: "bodyMedium"
                                    emphasized: true
                                    elide: Text.ElideMiddle
                                    color: row.contentColor
                                    text: row.modelData.name
                                }
                                Row {
                                    spacing: 6
                                    InfoPill {
                                        visible: row.here
                                        animate: false
                                        text: "In use"
                                        container: Colors.primary
                                        content: Colors.on_primary
                                    }
                                    InfoPill {
                                        visible: row.ext !== ""
                                        animate: false
                                        text: row.ext
                                        container: row.here ? Qt.alpha(Colors.on_primary_container, 0.14) : Colors.secondary_container
                                        content: row.here ? Colors.on_primary_container : Colors.on_secondary_container
                                    }
                                    InfoPill {
                                        visible: row.group !== "" && !row.modelData.blocked
                                        animate: false
                                        text: row.group.length > 16 ? row.group.slice(0, 15) + "…" : row.group
                                        container: row.here ? Qt.alpha(Colors.on_primary_container, 0.14) : Colors.surface_container_highest
                                        content: row.here ? Colors.on_primary_container : Colors.on_surface_variant
                                    }
                                    InfoPill {
                                        visible: row.modelData.cls === "bi" && !row.modelData.blocked
                                        animate: false
                                        text: "中日"
                                        container: Colors.tertiary_container
                                        content: Colors.on_tertiary_container
                                    }
                                    InfoPill {
                                        visible: !!row.modelData.blocked
                                        animate: false
                                        text: String(row.modelData.blocked)
                                        container: Colors.error_container
                                        content: Colors.on_error_container
                                    }
                                }
                            }
                            IconButton {
                                id: blockBtn
                                anchors.right: parent.right
                                anchors.rightMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                size: "xs"
                                icon: "person_off"
                                // only files named [Group] can be told apart by author
                                visible: row.group !== "" && !row.modelData.blocked
                                Tooltip { text: "Block author" }
                                onClicked: Jimaku.block(row.group)
                            }
                        }
                    }
                }
            }
        }
    }

    // ---- authors you blocked ----
    Collapse {
        open: Jimaku.blacklist.length > 0
        Layout.fillWidth: true
        frameSpring: true
        ColumnLayout {
            spacing: 6
            StyledText {
                role: "labelLarge"
                color: Colors.on_surface_variant
                text: "Blocked authors"
            }
            Flow {
                Layout.fillWidth: true
                spacing: 6
                Repeater {
                    model: Jimaku.blacklist
                    delegate: Chip {
                        required property string modelData
                        kind: "input"
                        text: modelData
                        trailingIcon: "close"
                        onClicked: Jimaku.unblock(modelData)
                        onTrailingClicked: Jimaku.unblock(modelData)
                    }
                }
            }
        }
    }

    // ---- actions ----
    Collapse {
        open: Jimaku.hasKey
        Layout.fillWidth: true
        frameSpring: true
        RowLayout {
            spacing: 8
            Button {
                Layout.fillWidth: true
                size: "s"
                icon: "refresh"
                text: "Search again"
                enabled: win.haveFile && !win.busy
                onClicked: Jimaku.fetch()
            }
            Button {
                Layout.fillWidth: true
                size: "s"
                style: "tonal"
                icon: "edit"
                text: "Fix entry"
                enabled: win.haveFile
                onClicked: {
                    win.fixOpen = !win.fixOpen;
                    if (win.fixOpen)
                        fixField.forceActiveFocus();
                }
            }
            IconButton {
                style: "tonal"
                icon: "open_in_new"
                enabled: win.entryName !== ""
                Tooltip { text: "Open on Jimaku" }
                onClicked: Jimaku.openEntry()
            }
        }
    }

    // ---- point this show at another Jimaku entry ----
    Collapse {
        open: win.fixOpen
        Layout.fillWidth: true
        frameSpring: true
        ColumnLayout {
            spacing: 8
            TextField {
                id: fixField
                Layout.fillWidth: true
                label: "Search Jimaku"
                leadingIcon: "search"
                onAccepted: t => { if (t.trim() !== "") Jimaku.searchEntry(t.trim()); }
            }
            Collapse {
                open: Jimaku.entrySearching
                frameSpring: true
                StyledText {
                    role: "labelLarge"
                    color: Colors.on_surface_variant
                    text: "Searching…"
                }
            }
            Column {
                Layout.fillWidth: true
                spacing: 2
                Repeater {
                    model: Jimaku.searchResults
                    delegate: Rectangle {
                        id: hit
                        required property var modelData
                        required property int index
                        readonly property bool first: index === 0
                        readonly property bool last: index === Jimaku.searchResults.length - 1
                        width: parent.width
                        height: 52
                        topLeftRadius: first ? Motion.shapeLarge : Motion.shapeExtraSmall
                        topRightRadius: topLeftRadius
                        bottomLeftRadius: last ? Motion.shapeLarge : Motion.shapeExtraSmall
                        bottomRightRadius: bottomLeftRadius
                        color: Colors.surface
                        StateLayer { hovered: hitTap.containsMouse; pressed: hitTap.pressed }
                        MouseArea {
                            id: hitTap
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                Jimaku.pinEntry(hit.modelData.id);
                                win.fixOpen = false;
                            }
                        }
                        Column {
                            anchors.left: parent.left
                            anchors.leftMargin: 14
                            anchors.right: parent.right
                            anchors.rightMargin: 14
                            anchors.verticalCenter: parent.verticalCenter
                            StyledText {
                                width: parent.width
                                jp: true
                                role: "bodyMedium"
                                emphasized: true
                                elide: Text.ElideRight
                                text: hit.modelData.japanese || hit.modelData.name
                            }
                            StyledText {
                                width: parent.width
                                role: "labelSmall"
                                elide: Text.ElideRight
                                color: Colors.on_surface_variant
                                text: hit.modelData.english || hit.modelData.name
                            }
                        }
                    }
                }
            }
        }
    }
}
