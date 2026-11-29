import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// TV's cheat sheet (TvState.sheet "help", plan tv-tabs-own-character.md C1): every key and mouse move TV knows, in a
// right side sheet over the dimmed screen (a playing video pauses under it, Ui/TvPlayer). Opened by ? or F1, by OK
// held 0.8 s (a remote with only arrows, OK and Back) or IPC `tv help`; Back or the same key closes it. It opens on
// the screen the keys were on (the tab and its group, marked "This screen"); the tab pills browse the others.
// Rows: the keys as caps ("or" between choices, "/" between a pair), what they do, and the mouse's way on the
// right as a tonal chip. Up/Down (the wheel) move the focus row by row and the list scrolls to keep it in view;
// Left/Right (Shift + wheel, a click on a pill) change the tab, the rows sliding in from that side. Hover only tints
// a row (the wheel drives the focus here); a click focuses it.
Item {
    id: help

    anchors.fill: parent

    readonly property bool up: TvState.sheet === "help"

    SpringValue {
        id: k
        target: help.up ? 1 : 0
        stiffness: help.up ? 380 : 600
        ratio: help.up ? 0.85 : 1
        epsilon: 0.002
    }
    visible: k.value > 0.002

    // ---- what it says. A row: k = the key choices (each a list of caps pressed together; "~word" is a plain word),
    // sep = what goes between the choices ("or", or "/" for a pair like previous / next), t = what it does,
    // m = the mouse's way ("" = none) ----
    readonly property var tabs: [
        { key: "browse", label: "Browse", groups: [
            { key: "move", label: "Rows and cards", rows: [
                { k: [["↑"], ["↓"]], sep: "/", t: "Row above / below", m: "Wheel" },
                { k: [["←"], ["→"]], sep: "/", t: "Card to the left / right", m: "Shift + wheel" },
                { k: [["Enter"], ["Space"]], t: "Open the focused card", m: "Click" },
                { k: [["Esc"], ["@backspace"]], t: "Back: to the first row, then out of the hero", m: "Right click" },
                { k: [], t: "Focus a card (the row stays still under the mouse)", m: "Hover" },
                { k: [], t: "Page a row a screen at a time", m: "Click ‹ ›" }
            ] },
            { key: "tabs", label: "Tabs", rows: [
                { k: [["Tab"], ["Shift", "Tab"]], sep: "/", t: "Next / previous tab", m: "Click a tab" },
                { k: [["↑"]], t: "From the top row: up into the tabs" },
                { k: [["/"]], t: "Search YouTube (on the YouTube tab)", m: "Click search" }
            ] }
        ] },
        { key: "pages", label: "Pages", groups: [
            { key: "details", label: "Details page", rows: [
                { k: [["←"], ["→"]], sep: "/", t: "Between the action pills" },
                { k: [["↓"], ["↑"]], sep: "/", t: "Into the description, comments and list, and back up", m: "Wheel" },
                { k: [["Enter"]], t: "Play, resume, like, save or pick an episode", m: "Click" },
                { k: [["Esc"]], t: "Back to where you were", m: "Right click" }
            ] },
            { key: "anime", label: "Anime page", rows: [
                { k: [["↓"], ["↑"]], sep: "/", t: "Down to Seasons, Episodes and Related, and back up", m: "Wheel" },
                { k: [["←"], ["→"]], sep: "/", t: "On Seasons: switch the season at once", m: "Click a season" },
                { k: [["Enter"]], t: "Resume, mark watched, play an episode or open a related show", m: "Click" },
                { k: [["Esc"]], t: "Back to where you were", m: "Right click" }
            ] },
            { key: "music", label: "Music now playing", rows: [
                { k: [["←"], ["→"]], sep: "/", t: "Between the pills; on the seek bar: 10 s back / ahead" },
                { k: [["↑"], ["↓"]], sep: "/", t: "Up to the seek bar, then the lyrics or the queue", m: "Wheel" },
                { k: [["Enter"]], t: "Play a queued song, or jump to a lyrics line", m: "Click" },
                { k: [["@play_pause"], ["@skip_next"]], t: "Spotify from anywhere in TV (unless a video is in the corner)" },
                { k: [["Esc"]], t: "Back", m: "Right click" }
            ] },
            { key: "search", label: "Search", rows: [
                { k: [["Enter"]], t: "Type, then Enter searches Spotify and YouTube" },
                { k: [["↓"]], t: "From the field down to the results" },
                { k: [["@backspace"]], t: "On an empty field: leave the search" },
                { k: [], t: "Open a result", m: "Click" }
            ] },
            { key: "channel", label: "Channel page", rows: [
                { k: [["↑"], ["↓"]], sep: "/", t: "Subscribe, the tab chips, then the videos", m: "Wheel" },
                { k: [["Enter"]], t: "Subscribe, switch the tab, open a video", m: "Click" },
                { k: [["Esc"]], t: "Back", m: "Right click" }
            ] }
        ] },
        { key: "player", label: "Player", groups: [
            { key: "hidden", label: "Controls hidden", rows: [
                { k: [["←"], ["→"]], sep: "/", t: "Skip 10 s back / ahead" },
                { k: [["Enter"]], t: "Pause or play (the skip pill when it shows)", m: "Click the video" },
                { k: [["↑"], ["↓"]], t: "Bring the controls", m: "Move" },
                { k: [["Esc"]], t: "Back: the video waits, paused, in Now playing", m: "Right click" }
            ] },
            { key: "controls", label: "Controls shown", rows: [
                { k: [["←"], ["→"]], sep: "/", t: "Scrub on the bar (hold to go faster); Enter jumps there" },
                { k: [["↓"]], t: "To the buttons; again: the More videos shelf", m: "Wheel" },
                { k: [["↑"]], t: "To the skip pill and the channel" },
                { k: [["Esc"]], t: "Hide the controls, or drop a scrub" }
            ] },
            { key: "shortcuts", label: "Shortcuts", rows: [
                { k: [["K"], ["@play_pause"]], t: "Pause or play" },
                { k: [["J"], ["L"]], sep: "/", t: "10 s back / ahead" },
                { k: [["Shift", "←"], ["Shift", "→"]], sep: "/", t: "Chapter back / ahead (or media previous / next)" },
                { k: [["C"]], t: "Captions on or off" }
            ] },
            { key: "upnext", label: "More videos shelf", rows: [
                { k: [["←"], ["→"]], sep: "/", t: "Through the cards", m: "Drag" },
                { k: [["↑"]], t: "Up to the tabs: Channel · Chapters · Recommended · Subscriptions · About · Comments" },
                { k: [["Enter"]], t: "Play the card, seek the chapter, or open the tab", m: "Click" },
                { k: [["Esc"]], t: "Back to the controls" }
            ] },
            { key: "panel", label: "About and comments", rows: [
                { k: [["↑"], ["↓"]], sep: "/", t: "Through the description and the comments", m: "Wheel" },
                { k: [["Enter"]], t: "Open the description or a thread", m: "Click" },
                { k: [["←"], ["Esc"]], t: "Close the panel", m: "Click the video" }
            ] },
            { key: "end", label: "End screen", rows: [
                { k: [["Enter"]], t: "Play the focused one now", m: "Click" },
                { k: [["Esc"]], t: "Stop the countdown; again: leave" },
                { k: [["←"], ["→"]], sep: "/", t: "The pills, then the cards", m: "Drag" },
                { k: [["↓"]], t: "Down to More to watch" }
            ] },
            { key: "sheet", label: "Settings sheet", rows: [
                { k: [["↑"], ["↓"]], sep: "/", t: "Through the settings", m: "Wheel" },
                { k: [["Enter"]], t: "Pick, or open a page", m: "Click" },
                { k: [["←"], ["→"]], sep: "/", t: "Change a value (subtitle size, style)" },
                { k: [["Esc"]], t: "A page back, then close", m: "Click outside" }
            ] }
        ] },
        { key: "anime", label: "Anime", groups: [
            { key: "aplayer", label: "Anime player", rows: [
                { k: [["Enter"]], t: "On the skip pill: skip the opening, ending or recap" },
                { k: [["↓"]], t: "From the buttons: the Episodes shelf" },
                { k: [], t: "A word's card; click again to put it away", m: "Click a word" }
            ] },
            { key: "episodes", label: "Episodes shelf", rows: [
                { k: [["←"], ["→"]], sep: "/", t: "Through the episodes or chapters", m: "Drag" },
                { k: [["↑"]], t: "Up to the seasons and chapters; ← → switches" },
                { k: [["Enter"]], t: "Play the episode, or seek the chapter", m: "Click" },
                { k: [["Esc"]], t: "Back to the controls" }
            ] },
            { key: "walk", label: "Word walk", rows: [
                { k: [["↑"]], t: "Controls hidden: pause on the first unknown word" },
                { k: [["←"], ["→"]], sep: "/", t: "Word to word; past the end: the next line" },
                { k: [["↑"]], t: "In the walk: the line before" },
                { k: [["↓"], ["Enter"]], t: "Into the word card" },
                { k: [["M"]], t: "Mine the word into Anki" },
                { k: [["1"], ["2"], ["3"], ["4"]], sep: "/", t: "Unknown / learning / known / ignored" },
                { k: [["Esc"]], t: "Out of the card; again: play on" }
            ] },
            { key: "card", label: "In the word card", rows: [
                { k: [["←"], ["→"]], sep: "/", t: "Between the status buttons" },
                { k: [["↓"], ["↑"]], sep: "/", t: "Mine, Replace, the meanings, the glossary" },
                { k: [["Enter"]], t: "Press it (Mine asks to confirm)" }
            ] }
        ] },
        { key: "anywhere", label: "Anywhere", groups: [
            { key: "system", label: "TV", rows: [
                { k: [["?"], ["F1"], ["~hold", "Enter"]], t: "This cheat sheet (the same key closes it)", m: "Quick settings → Keys and mouse" },
                { k: [["Super", "Esc"], ["@home"]], t: "Home" },
                { k: [["Q"], ["Menu"]], t: "Quick settings (outside the player)", m: "Click the gear" },
                { k: [["V"]], t: "Open the Vibe mood dial (R inside to reroll)" },
                { k: [["Esc"]], t: "While a video plays: it keeps playing in the corner" },
                { k: [["P"]], t: "Corner video: back to full screen", m: "Click it" },
                { k: [["Space"], ["@play_pause"]], t: "Corner video: pause / play" },
                { k: [], t: "Corner song: open it; right click pauses", m: "Click it" },
                { k: [["Ctrl", "Alt", "Del"]], t: "Power menu: Desktop, sleep, restart" },
                { k: [["Super", "Shift", "T"]], t: "Switch to the desktop" },
                { k: [["Vol +"], ["Vol −"], ["Mute"]], sep: "/", t: "Volume" }
            ] },
            { key: "sheets", label: "Sheets and menus", rows: [
                { k: [["↑"], ["↓"]], sep: "/", t: "Through the list", m: "Wheel" },
                { k: [["Enter"]], t: "Pick", m: "Click" },
                { k: [["←"], ["→"]], sep: "/", t: "Change a value (the volume)" },
                { k: [["Esc"]], t: "Close", m: "Right click" }
            ] }
        ] }
    ]

    // ---- where the keys were when it opened: [tab, group] ----
    function where() {
        const at = TvState.helpAt;
        if (TvState.playerOpen && at !== "") {
            const p = TvState.playing;
            const anime = !!p && !!p.item && p.item.kind !== "youtube";
            switch (at) {
            case "shelf": return anime ? ["anime", "episodes"] : ["player", "upnext"];
            case "panel": return ["player", "panel"];
            case "end": return ["player", "end"];
            case "sheet": return ["player", "sheet"];
            case "walk": return ["anime", "walk"];
            case "card": return ["anime", "card"];
            case "controls": return anime ? ["anime", "aplayer"] : ["player", "controls"];
            }
            return anime ? ["anime", "aplayer"] : ["player", "hidden"];
        }
        const pg = TvState.page;
        if (pg && (pg.kind === "details" || pg.kind === "anime" || pg.kind === "search" || pg.kind === "channel"))
            return ["pages", pg.kind];
        return ["browse", TvState.zone === "tabs" ? "tabs" : "move"];
    }
    property string hereTab: ""
    property string hereGroup: ""
    property int tab: 0
    property int index: 0
    onTabChanged: if (up) TvState.playCue("move")
    onIndexChanged: if (up) TvState.playCue("move")
    // -1 / +1: the side the rows slide in from on a tab change
    property int dir: 1

    // the open tab's rows, flat: a group's label rides on its first row
    readonly property var rows: {
        const t = tabs[tab], r = [];
        for (const g of t.groups)
            g.rows.forEach((row, i) => r.push(Object.assign({ group: g.key, label: i === 0 ? g.label : "",
                last: i === g.rows.length - 1, here: t.key === hereTab && g.key === hereGroup }, row)));
        return r;
    }
    function groupStart(key) {
        const i = rows.findIndex(r => r.group === key);
        return Math.max(0, i);
    }
    function setTab(t) {
        t = Math.max(0, Math.min(tabs.length - 1, t));
        if (t === tab)
            return;
        dir = t > tab ? 1 : -1;
        tab = t;
        index = tabs[t].key === hereTab ? groupStart(hereGroup) : 0;
        swap.jump(0);
        swap.target = 1;
        Qt.callLater(snapScroll);
    }
    // straight to the focused row, no glide (instant keeps the target's binding; jump() would cut it)
    function snapScroll() {
        scroll.instant = true;
        scroll.instant = false;
    }

    onUpChanged: {
        if (up) {
            const w = where();
            hereTab = w[0];
            hereGroup = w[1];
            tab = Math.max(0, tabs.findIndex(t => t.key === hereTab));
            index = groupStart(hereGroup);
            swap.jump(1);
            Qt.callLater(snapScroll);
            _before = Window.activeFocusItem;
            keys.forceActiveFocus();
        } else if (keys.activeFocus) {
            if (_before && _before.visible)
                _before.forceActiveFocus();
            _before = null;
        }
    }

    Connections {
        target: TvState
        function onHelpKey(name) {
            if (name === "up")
                help.index = Math.max(0, help.index - 1);
            else if (name === "down")
                help.index = Math.min(help.rows.length - 1, help.index + 1);
            else if (name === "left" || name === "right")
                help.setTab(help.tab + (name === "right" ? 1 : -1));
        }
    }

    // the keys: taken on open, handed back on close (an OK still held from opening it does nothing here)
    property Item _before: null
    Item {
        id: keys
        Keys.onPressed: event => {
            event.accepted = true;
            if (!help.up)
                return;
            TvState.keysDrive();
            switch (event.key) {
            case Qt.Key_Up: TvState.sheetKey("up"); break;
            case Qt.Key_Down: TvState.sheetKey("down"); break;
            case Qt.Key_Left: TvState.sheetKey("left"); break;
            case Qt.Key_Right: TvState.sheetKey("right"); break;
            case Qt.Key_Tab: TvState.sheetKey(event.modifiers & Qt.ShiftModifier ? "left" : "right"); break;
            case Qt.Key_Backtab: TvState.sheetKey("left"); break;
            case Qt.Key_Escape:
            case Qt.Key_Back:
            case Qt.Key_Backspace:
            case Qt.Key_Question:
            case Qt.Key_F1:
                if (!event.isAutoRepeat) {
                    TvState.playCue("back");
                    TvState.sheetKey("back");
                }
                break;
            case Qt.Key_HomePage: TvState.home(); break;
            }
        }
        Keys.onReleased: event => event.accepted = true
    }

    // the scrim; a click on it closes the sheet
    Rectangle {
        anchors.fill: parent
        color: Colors.scrim
        opacity: 0.4 * k.value
    }
    MouseArea {
        anchors.fill: parent
        enabled: help.up
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onClicked: {
            TvState.playCue("back");
            TvState.closeSheet();
        }
        onWheel: wheel => wheel.accepted = true
    }

    // ensure gen_icons.py includes every @icon used by Cap below
    readonly property var _capIcons: (["play_pause", "skip_next", "home", "backspace"])

    // a key's cap: a tonal key face, the label bold (or a Material Symbol for "@name")
    component Cap: Rectangle {
        id: cap
        property string text
        readonly property bool word: text.startsWith("~")
        readonly property bool isIcon: text.startsWith("@")
        readonly property string iconName: isIcon ? text.slice(1) : ""
        implicitHeight: 40
        implicitWidth: word ? capText.implicitWidth
            : isIcon ? implicitHeight
            : Math.max(implicitHeight, capText.implicitWidth + 24)
        radius: Motion.shapeSmall
        color: word ? "transparent" : Colors.surface_container_highest
        Icon {
            visible: cap.isIcon
            anchors.centerIn: parent
            name: cap.iconName
            size: 20
            color: Colors.on_surface
        }
        StyledText {
            id: capText
            visible: !cap.isIcon
            anchors.centerIn: parent
            role: cap.word ? "labelLarge" : "titleSmall"
            emphasized: !cap.word
            color: cap.word ? Colors.on_surface_variant : Colors.on_surface
            text: cap.word ? cap.text.slice(1) : cap.text
        }
    }

    // ---- the sheet ----
    Item {
        id: sheet
        width: 720
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.margins: 24
        x: parent.width - width - 24 + 48 * (1 - k.value)
        opacity: Math.min(1, k.value * 1.6)

        Elevation {
            anchors.fill: parent
            level: 3
            radius: bg.radius
        }
        Rectangle {
            id: bg
            anchors.fill: parent
            radius: Motion.shapeExtraExtraLarge
            color: Colors.surface_container
        }
        // a wheel notch = a row (Shift or a sideways swipe = a tab); right click closes
        property real _wy: 0
        property real _wx: 0
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.RightButton | Qt.BackButton
            onClicked: {
            TvState.playCue("back");
            TvState.closeSheet();
        }
            onWheel: wheel => {
                TvState.keysDrive();
                const sideways = !!(wheel.modifiers & Qt.ShiftModifier) || Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y);
                if (sideways) {
                    sheet._wx += wheel.angleDelta.x !== 0 ? wheel.angleDelta.x : wheel.angleDelta.y;
                    while (Math.abs(sheet._wx) >= 120) {
                        TvState.sheetKey(sheet._wx < 0 ? "right" : "left");
                        sheet._wx -= 120 * Math.sign(sheet._wx);
                    }
                } else {
                    sheet._wy += wheel.angleDelta.y;
                    while (Math.abs(sheet._wy) >= 120) {
                        TvState.sheetKey(sheet._wy < 0 ? "down" : "up");
                        sheet._wy -= 120 * Math.sign(sheet._wy);
                    }
                }
            }
        }

        StyledText {
            id: title
            x: 40
            y: 40
            role: "headlineSmall"
            preset: "editorial"
            emphasized: true
            text: "Keys and mouse"
        }

        // the screens: the open one takes the tab's accent; a dot marks the one the keys were on
        Row {
            id: tabRow
            x: 40
            y: title.y + title.height + 24
            spacing: 8
            Repeater {
                model: help.tabs
                Item {
                    id: tabPill
                    required property var modelData
                    required property int index
                    readonly property bool sel: help.tab === index
                    readonly property bool here: modelData.key === help.hereTab
                    readonly property color _fg: sel ? TvState.onAccent : Colors.on_surface
                    width: tabLine.implicitWidth + 2 * 24
                    height: 48
                    Rectangle {
                        anchors.fill: parent
                        radius: height / 2
                        color: tabPill.sel ? TvState.accent : Colors.surface_container_high
                        Behavior on color { ColorFade {} }
                        StateLayer {
                            tint: tabPill._fg
                            hovered: tabHover.hovered
                            pressed: tabTap.pressed
                        }
                    }
                    Row {
                        id: tabLine
                        x: 24
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Rectangle {
                            visible: tabPill.here
                            anchors.verticalCenter: parent.verticalCenter
                            width: 8
                            height: 8
                            radius: width / 2
                            color: tabPill.sel ? TvState.onAccent : TvState.accent
                            Behavior on color { ColorFade {} }
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleMedium"
                            preset: "badge"
                            emphasized: tabPill.sel
                            active: tabPill.sel
                            color: tabPill._fg
                            text: tabPill.modelData.label
                        }
                    }
                    HoverHandler {
                        id: tabHover
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        id: tabTap
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: help.setTab(tabPill.index)
                    }
                }
            }
        }

        // the focused row stays a third of the way down
        readonly property real _want: {
            rep.count;
            const it = rep.itemAt(help.index);
            if (!it)
                return 0;
            return Math.max(0, Math.min(list.height - view.height, it.y + it.head - view.height / 3));
        }
        SpringValue {
            id: scroll
            target: sheet._want
            stiffness: 380
            ratio: 0.85
            epsilon: 0.3
        }
        // a tab change: the rows slide in from that side
        SpringValue {
            id: swap
            target: 1
            stiffness: 420
            ratio: 0.9
            epsilon: 0.002
        }

        ClippingRectangle {
            id: view
            x: 24
            y: tabRow.y + tabRow.height + 24
            width: parent.width - 48
            height: footer.y - y - 16
            radius: Motion.shapeLarge
            color: "transparent"

            Column {
                id: list
                y: -scroll.value
                x: 48 * help.dir * (1 - swap.value)
                opacity: swap.value
                width: parent.width
                spacing: TvMetrics.listGap

                Repeater {
                    id: rep
                    model: help.rows
                    delegate: Item {
                        id: row
                        required property var modelData
                        required property int index
                        readonly property bool focused: help.index === index
                        readonly property bool first: modelData.label !== ""
                        readonly property bool last: modelData.last
                        readonly property int head: first ? (index > 0 ? 16 : 0) + 48 : 0
                        width: list.width
                        height: head + plate.height

                        // the group's label; "This screen" on the group the keys were on
                        Row {
                            visible: row.first
                            x: 16
                            y: row.head - 48 + 8
                            height: 32
                            spacing: 12
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleSmall"
                                preset: "eyebrow"
                                emphasized: true
                                color: row.modelData.here ? TvState.accent : Colors.on_surface_variant
                                text: row.modelData.label
                            }
                            Rectangle {
                                visible: row.modelData.here
                                anchors.verticalCenter: parent.verticalCenter
                                width: hereText.implicitWidth + 24
                                height: 28
                                radius: height / 2
                                color: TvState.accentContainer
                                StyledText {
                                    id: hereText
                                    anchors.centerIn: parent
                                    role: "labelLarge"
                                    preset: "badge"
                                    emphasized: true
                                    color: TvState.onAccentContainer
                                    text: "This screen"
                                }
                            }
                        }

                        Item {
                            id: plate
                            y: row.head
                            width: parent.width
                            height: Math.max(TvMetrics.listRowH, Math.max(caps.height, says.implicitHeight, mouse.height) + 28)

                            SpringValue {
                                id: rc
                                target: row.focused ? 1 : 0
                                stiffness: 800
                                ratio: 0.8
                                epsilon: 0.002
                            }
                            readonly property real _in: Motion.shapeExtraSmall + (Motion.shapeLarge - Motion.shapeExtraSmall) * rc.value
                            // focused = M3E accentContainer fill with its own content colour; the key caps keep
                            // their own dark plate, which stands out cleanly on it
                            readonly property bool _lit: row.focused && help.up
                            readonly property color _fg: _lit ? TvState.onAccentContainer : Colors.on_surface
                            Rectangle {
                                anchors.fill: parent
                                topLeftRadius: row.first ? Motion.shapeLarge : plate._in
                                topRightRadius: row.first ? Motion.shapeLarge : plate._in
                                bottomLeftRadius: row.last ? Motion.shapeLarge : plate._in
                                bottomRightRadius: row.last ? Motion.shapeLarge : plate._in
                                color: plate._lit ? TvState.accentContainer : Colors.surface_container_high
                                Behavior on color { ColorFade {} }
                                StateLayer {
                                    tint: plate._fg
                                    focused: row.focused && help.up
                                    hovered: rowHover.hovered
                                }
                            }

                            // the keys: the choices, "or" (or "/") between them
                            Flow {
                                id: caps
                                x: 20
                                width: 184
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 8
                                Repeater {
                                    model: row.modelData.k
                                    delegate: Row {
                                        id: combo
                                        required property var modelData
                                        required property int index
                                        spacing: 4
                                        StyledText {
                                            visible: combo.index > 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            rightPadding: 4
                                            role: "labelLarge"
                                            color: plate._lit ? Qt.alpha(plate._fg, 0.8) : Colors.on_surface_variant
                                            text: row.modelData.sep || "or"
                                        }
                                        Repeater {
                                            model: combo.modelData
                                            delegate: Cap {
                                                required property string modelData
                                                text: modelData
                                            }
                                        }
                                    }
                                }
                            }

                            StyledText {
                                id: says
                                x: 218
                                width: (mouse.visible ? mouse.x - 16 : parent.width - 24) - x
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleMedium"
                                wrapMode: Text.Wrap
                                color: plate._fg
                                text: row.modelData.t
                            }

                            // the mouse's way
                            Rectangle {
                                id: mouse
                                visible: !!row.modelData.m
                                anchors.right: parent.right
                                anchors.rightMargin: 20
                                anchors.verticalCenter: parent.verticalCenter
                                width: mouseLine.implicitWidth + 2 * 16
                                height: 40
                                radius: height / 2
                                color: Colors.secondary_container
                                Row {
                                    id: mouseLine
                                    x: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8
                                    Icon {
                                        anchors.verticalCenter: parent.verticalCenter
                                        name: "mouse"
                                        size: 20
                                        color: Colors.on_secondary_container
                                    }
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelLarge"
                                        emphasized: true
                                        color: Colors.on_secondary_container
                                        text: row.modelData.m || ""
                                    }
                                }
                            }

                            HoverHandler { id: rowHover }
                            TapHandler {
                                gesturePolicy: TapHandler.WithinBounds
                                onTapped: help.index = row.index
                            }
                        }
                    }
                }
            }
        }

        // how to work this sheet
        Row {
            id: footer
            x: 40
            y: parent.height - height - 32
            height: 40
            spacing: 24
            Repeater {
                model: [{ k: ["←", "→"], t: "Screens" }, { k: ["↑", "↓"], t: "Scroll" }, { k: ["Esc"], t: "Close" }]
                delegate: Row {
                    id: hint
                    required property var modelData
                    spacing: 6
                    Repeater {
                        model: hint.modelData.k
                        delegate: Cap {
                            required property string modelData
                            text: modelData
                        }
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        leftPadding: 4
                        role: "labelLarge"
                        color: Colors.on_surface_variant
                        text: hint.modelData.t
                    }
                }
            }
        }
    }
}
