pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// The Hyprland shortcut cheat sheet (SUPER + /): an Android 16 / M3E two-pane modal sheet over a scrim.
// Left pane: expanded Navigation Rail with categories and counts. Right pane: 56 px M3E Search Bar,
// interactive modifier filter chips (Super / Shift / Ctrl / Alt), and two-column expressive rows.
// Data comes from Services/Keybinds (live `hyprctl binds -j`).
Scope {
    id: root

    property bool isOpen: false
    readonly property alias cardItem: card
    property int tabIndex: 0
    // the tab on screen: follows tabIndex during a page switch
    property int shownTab: 0
    property int slideDir: 1
    property string query: ""
    // active modifier filter chips (e.g. ["Super", "Shift"])
    property var activeMods: []
    // keyboard-focused row index in shownRows (-1 = none)
    property int focusedRow: -1

    readonly property var tabs: Keybinds.tabs
    readonly property var currentTab: tabs.length > 0 ? tabs[Math.min(tabIndex, tabs.length - 1)] : null
    readonly property bool searching: query.trim() !== ""
    readonly property bool hasModFilters: activeMods.length > 0
    readonly property bool filtering: searching || hasModFilters

    readonly property var searchWords: {
        const q = query.trim().toLowerCase();
        return q === "" ? [] : q.split(/\s+/).filter(w => w.length > 0);
    }

    function hasMod(mod) {
        return activeMods.indexOf(mod) >= 0;
    }
    function toggleMod(mod) {
        const next = activeMods.slice();
        const i = next.indexOf(mod);
        if (i >= 0)
            next.splice(i, 1);
        else
            next.push(mod);
        activeMods = next;
    }
    function clearMods() {
        activeMods = [];
    }
    function rowMatchesMods(r) {
        if (activeMods.length === 0)
            return true;
        return r.combos.some(c => activeMods.every(m => c.indexOf(m) >= 0));
    }

    function tabIndexOf(name) {
        for (let i = 0; i < tabs.length; i++)
            if (tabs[i].name === name)
                return i;
        return 0;
    }
    function tabIconOf(name) {
        const idx = tabIndexOf(name);
        return idx >= 0 && idx < tabs.length ? (tabs[idx].icon || "keyboard") : "keyboard";
    }
    function escapeHtml(s) {
        return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    }
    function highlightText(raw, accentColor) {
        if (!searching || searchWords.length === 0)
            return raw;
        const escaped = searchWords
            .slice()
            .sort((a, b) => b.length - a.length)
            .map(w => w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
        if (escaped.length === 0)
            return escapeHtml(raw);
        const re = new RegExp("(" + escaped.join("|") + ")", "gi");
        const parts = raw.split(re);
        let out = "";
        for (let i = 0; i < parts.length; i++) {
            const part = escapeHtml(parts[i]);
            out += (i % 2 === 1) ? ("<b><u><font color=\"" + accentColor + "\">" + part + "</font></u></b>") : part;
        }
        return out;
    }
    function keyMatches(capText) {
        if (hasMod(capText))
            return true;
        if (!searching || searchWords.length === 0)
            return false;
        const low = capText.toLowerCase();
        return searchWords.some(w => low.indexOf(w) >= 0);
    }

    readonly property var shownRows: {
        if (tabs.length === 0)
            return [];
        if (searching) {
            const words = searchWords;
            const out = [];
            for (const t of tabs)
                for (const r of t.rows)
                    if (words.every(w => r.search.indexOf(w) >= 0) && rowMatchesMods(r))
                        out.push(r);
            return out;
        }
        const base = tabs[Math.min(shownTab, tabs.length - 1)].rows;
        return hasModFilters ? base.filter(r => rowMatchesMods(r)) : base;
    }

    // 100 Hz frame-time spring for keyboard scrolling
    property bool kbScrollActive: false
    SpringValue {
        id: scrollSpring
        stiffness: 700
        ratio: 0.9
        epsilon: 0.5
        onValueChanged: {
            if (root.kbScrollActive)
                flick.contentY = Math.max(0, Math.min(flick.maxY, value));
        }
        onMovingChanged: {
            if (!moving)
                root.kbScrollActive = false;
        }
    }
    function resetScroll() {
        kbScrollActive = false;
        flick.contentY = 0;
        scrollSpring.jump(0);
    }
    function scrollBy(delta) {
        const maxY = flick.maxY;
        if (maxY <= 0)
            return;
        const base = kbScrollActive ? scrollSpring.target : flick.contentY;
        const next = Math.max(0, Math.min(maxY, base + delta));
        if (!kbScrollActive)
            scrollSpring.jump(flick.contentY);
        kbScrollActive = true;
        scrollSpring.target = next;
    }
    function scrollTo(targetY) {
        const maxY = flick.maxY;
        if (maxY <= 0)
            return;
        const next = Math.max(0, Math.min(maxY, targetY));
        if (!kbScrollActive)
            scrollSpring.jump(flick.contentY);
        kbScrollActive = true;
        scrollSpring.target = next;
    }
    onQueryChanged: {
        focusedRow = -1;
        resetScroll();
    }
    onActiveModsChanged: {
        focusedRow = -1;
        resetScroll();
    }

    function moveFocus(delta) {
        const count = shownRows.length;
        if (count === 0)
            return;
        if (focusedRow < 0)
            focusedRow = delta > 0 ? 0 : count - 1;
        else
            focusedRow = Math.max(0, Math.min(count - 1, focusedRow + delta));
        ensureFocusedVisible();
    }
    function ensureFocusedVisible() {
        const count = shownRows.length;
        if (focusedRow < 0 || focusedRow >= count)
            return;
        const half = Math.ceil(count / 2);
        const colIdx = focusedRow < half ? 0 : 1;
        const localIdx = colIdx === 0 ? focusedRow : focusedRow - half;
        const colItem = colRep.itemAt(colIdx);
        if (!colItem)
            return;
        const rowItem = colItem.rowItemAt(localIdx);
        if (!rowItem)
            return;
        const top = rowItem.y;
        const bot = top + rowItem.height;
        const pad = 16;
        if (top < flick.contentY + pad)
            scrollTo(Math.max(0, top - pad));
        else if (bot > flick.contentY + flick.height - pad)
            scrollTo(Math.min(flick.maxY, bot - flick.height + pad));
    }

    function open() {
        isOpen = true;
    }
    function close() {
        isOpen = false;
    }
    function selectTab(i) {
        if (tabs.length === 0)
            return;
        const n = (i + tabs.length) % tabs.length;
        if (searching)
            clearSearch();
        if (n === tabIndex)
            return;
        slideDir = n > tabIndex ? 1 : -1;
        tabIndex = n;
    }
    function clearSearch() {
        query = "";
        searchInput.text = "";
    }

    onIsOpenChanged: {
        if (!isOpen)
            return;
        Keybinds.refresh();
        clearSearch();
        clearMods();
        focusedRow = -1;
        tabIndex = 0;
        shownTab = 0;
        bodySpring.jump(1);
        resetScroll();
        card.forceActiveFocus();
    }
    onTabIndexChanged: {
        focusedRow = -1;
        shownTab = tabIndex;
        resetScroll();
        if (isOpen) {
            bodySpring.jump(0);
            bodySpring.target = 1;
        } else {
            bodySpring.jump(1);
        }
    }

    IpcHandler {
        target: "keybinds"

        function toggle(): void {
            root.isOpen = !root.isOpen;
        }
        function open(): void {
            root.isOpen = true;
        }
        function close(): void {
            root.isOpen = false;
        }
        // what the panel parsed: tab names with their row counts, and how many binds hyprctl reported
        function dump(): string {
            return JSON.stringify({ binds: Keybinds.bindCount, tabs: Keybinds.tabs.map(t => ({ name: t.name, rows: t.rows.length, clashes: t.rows.filter(r => r.clash).map(r => r.action) })) });
        }
    }

    PanelWindow {
        id: win
        WlrLayershell.namespace: "quickshell:keybinds"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.isOpen ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        visible: root.isOpen || openSpring.value > 0.002

        // 100 Hz expressive spatial spring for sheet open/close
        SpringValue {
            id: openSpring
            target: root.isOpen ? 1 : 0
            stiffness: root.isOpen ? 500 : 850
            ratio: root.isOpen ? 0.82 : 1.0
            epsilon: 0.002
        }

        Item {
            id: stage
            anchors.fill: parent
            readonly property real openT: Math.max(0, openSpring.value)

            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Colors.scrim, 0.36)
                opacity: Math.max(0, Math.min(1, stage.openT))
            }
            MouseArea {
                anchors.fill: parent
                onClicked: root.close()
            }

            Elevation {
                anchors.fill: card
                radius: card.radius
                level: 3
                opacity: card.opacity
                scale: card.scale
            }

            // ---- Android 16 two-pane modal sheet ----
            Rectangle {
                id: card
                anchors.centerIn: parent
                width: Math.min(1080, stage.width - 64)
                height: Math.min(760, stage.height - 96)
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_low
                opacity: Math.max(0, Math.min(1, stage.openT * 1.4))
                scale: 0.94 + 0.06 * stage.openT
                focus: root.isOpen

                // swallow clicks so they don't reach the scrim
                MouseArea { anchors.fill: parent }

                Keys.onPressed: event => {
                    const n = root.tabs.length;
                    const typing = searchInput.activeFocus && searchInput.text.length > 0;
                    if (event.key === Qt.Key_Escape) {
                        if (root.searching || searchInput.activeFocus) {
                            root.clearSearch();
                            card.forceActiveFocus();
                        } else if (root.hasModFilters) {
                            root.clearMods();
                        } else {
                            root.close();
                        }
                    } else if (event.key === Qt.Key_Tab || (event.key === Qt.Key_Right && !typing)) {
                        root.selectTab(root.tabIndex + 1);
                    } else if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Left && !typing)) {
                        root.selectTab(root.tabIndex - 1);
                    } else if (event.key === Qt.Key_Down) {
                        root.moveFocus(1);
                    } else if (event.key === Qt.Key_Up) {
                        root.moveFocus(-1);
                    } else if (event.key === Qt.Key_PageDown) {
                        root.scrollBy(Math.max(200, Math.round(flick.height * 0.85)));
                    } else if (event.key === Qt.Key_PageUp) {
                        root.scrollBy(-Math.max(200, Math.round(flick.height * 0.85)));
                    } else if (!searchInput.activeFocus && event.key === Qt.Key_Home) {
                        root.focusedRow = root.shownRows.length > 0 ? 0 : -1;
                        root.scrollTo(0);
                    } else if (!searchInput.activeFocus && event.key === Qt.Key_End) {
                        root.focusedRow = root.shownRows.length - 1;
                        root.scrollTo(flick.maxY);
                    } else if (!searchInput.activeFocus && event.key >= Qt.Key_1 && event.key < Qt.Key_1 + Math.min(n, 9)) {
                        root.selectTab(event.key - Qt.Key_1);
                    } else if (!searchInput.activeFocus && event.key === Qt.Key_Slash) {
                        searchInput.forceActiveFocus();
                    } else if (!searchInput.activeFocus && event.text.length === 1 && event.text.charCodeAt(0) > 32 && !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))) {
                        // any other character starts a search
                        searchInput.forceActiveFocus();
                        searchInput.text = event.text;
                        searchInput.cursorPosition = searchInput.text.length;
                        root.query = searchInput.text;
                    } else {
                        return;
                    }
                    event.accepted = true;
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    spacing: 16

                    // ---- Left pane: Android 16 Expanded Navigation Rail ----
                    Rectangle {
                        id: rail
                        Layout.preferredWidth: 232
                        Layout.fillHeight: true
                        radius: Motion.shapeLargeIncreased
                        color: Colors.surface_container

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: 14
                            spacing: 16

                            // Clean stateful header (no random cycling abstract shapes)
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.leftMargin: 4
                                Layout.rightMargin: 4
                                Layout.topMargin: 2
                                spacing: 12

                                Rectangle {
                                    implicitWidth: 44
                                    implicitHeight: 44
                                    radius: Motion.shapeLarge
                                    color: root.filtering ? Colors.primary_container : Colors.secondary_container
                                    Behavior on color { ColorFade {} }

                                    Icon {
                                        anchors.centerIn: parent
                                        name: root.searching ? "search" : "keyboard"
                                        size: 22
                                        filled: true
                                        color: root.filtering ? Colors.on_primary_container : Colors.on_secondary_container
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    StyledText {
                                        role: "titleLarge"
                                        emphasized: true
                                        preset: "editorial"
                                        text: "Shortcuts"
                                    }
                                    StyledText {
                                        role: "labelMedium"
                                        color: Colors.on_surface_variant
                                        text: Keybinds.loaded ? Keybinds.bindCount + " binds" : "Reading…"
                                    }
                                }
                            }

                            // Category navigation list with 100 Hz gliding pill indicator
                            Item {
                                id: railList
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                opacity: root.searching ? 0.55 : 1
                                Behavior on opacity { Fade {} }

                                readonly property Item activeItem: root.tabIndex >= 0 && root.tabIndex < railRep.count
                                    ? railRep.itemAt(root.tabIndex)
                                    : null

                                SpringValue {
                                    id: railPillY
                                    instant: !root.isOpen
                                    target: railList.activeItem ? railList.activeItem.y : 0
                                    stiffness: 700
                                    ratio: 0.78
                                    epsilon: 0.5
                                }

                                // Gliding active indicator pill
                                Rectangle {
                                    x: 0
                                    y: railPillY.value
                                    width: parent.width
                                    height: 48
                                    radius: Motion.shapeFull
                                    color: Colors.secondary_container
                                    opacity: root.searching || !railList.activeItem ? 0 : 1
                                    Behavior on opacity { Fade {} }
                                }

                                Column {
                                    id: railCol
                                    width: parent.width
                                    spacing: 4

                                    Repeater {
                                        id: railRep
                                        model: root.tabs
                                        delegate: Item {
                                            id: navItem
                                            required property var modelData
                                            required property int index
                                            readonly property bool selected: !root.searching && root.tabIndex === index
                                            readonly property int filteredCount: root.hasModFilters
                                                ? modelData.rows.filter(r => root.rowMatchesMods(r)).length
                                                : modelData.rows.length
                                            width: railCol.width
                                            height: 48

                                            HoverHandler {
                                                id: navHover
                                                cursorShape: Qt.PointingHandCursor
                                            }
                                            TapHandler {
                                                id: navTap
                                                gesturePolicy: TapHandler.WithinBounds
                                                onTapped: root.selectTab(navItem.index)
                                            }

                                            Rectangle {
                                                anchors.fill: parent
                                                radius: Motion.shapeFull
                                                color: "transparent"
                                                clip: true
                                                StateLayer {
                                                    hovered: navHover.hovered
                                                    pressed: navTap.pressed
                                                    tint: navItem.selected ? Colors.on_secondary_container : Colors.on_surface
                                                }
                                            }

                                            RowLayout {
                                                anchors.fill: parent
                                                anchors.leftMargin: 16
                                                anchors.rightMargin: 12
                                                spacing: 12

                                                Icon {
                                                    name: navItem.modelData.icon || "keyboard"
                                                    size: 20
                                                    filled: navItem.selected
                                                    color: navItem.selected
                                                        ? Colors.on_secondary_container
                                                        : (navHover.hovered ? Colors.on_surface : Colors.on_surface_variant)
                                                    Behavior on color { ColorFade {} }
                                                }
                                                StyledText {
                                                    Layout.fillWidth: true
                                                    role: "labelLarge"
                                                    emphasized: navItem.selected
                                                    elide: Text.ElideRight
                                                    color: navItem.selected
                                                        ? Colors.on_secondary_container
                                                        : (navHover.hovered ? Colors.on_surface : Colors.on_surface_variant)
                                                    text: navItem.modelData.name
                                                }
                                                Rectangle {
                                                    implicitHeight: 22
                                                    implicitWidth: Math.max(24, navCountText.implicitWidth + 12)
                                                    radius: Motion.shapeFull
                                                    color: navItem.selected ? Colors.primary : Colors.surface_container_high
                                                    Behavior on color { ColorFade {} }

                                                    StyledText {
                                                        id: navCountText
                                                        anchors.centerIn: parent
                                                        role: "labelSmall"
                                                        emphasized: true
                                                        preset: "clock"
                                                        color: navItem.selected ? Colors.on_primary : Colors.on_surface_variant
                                                        text: navItem.filteredCount
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Subtle rail footer hint
                            RowLayout {
                                Layout.leftMargin: 8
                                Layout.bottomMargin: 2
                                spacing: 6
                                KeyCap { text: "1–" + Math.max(1, Math.min(9, root.tabs.length)) }
                                StyledText {
                                    role: "labelSmall"
                                    color: Colors.on_surface_variant
                                    text: "Jump category"
                                }
                            }
                        }
                    }

                    // ---- Right pane: Search Bar + Modifier Chips + Shortcuts ----
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.topMargin: 4
                        Layout.rightMargin: 4
                        Layout.bottomMargin: 4
                        spacing: 12

                        // Top row: Android 16 56 px full-round Search Bar + Close IconButton
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            Rectangle {
                                id: searchBar
                                Layout.fillWidth: true
                                implicitHeight: 56
                                radius: Motion.shapeFull
                                color: Colors.surface_container_high
                                Behavior on color { ColorFade {} }

                                HoverHandler {
                                    id: searchHover
                                    cursorShape: Qt.IBeamCursor
                                }
                                TapHandler {
                                    onTapped: searchInput.forceActiveFocus()
                                }
                                StateLayer {
                                    hovered: searchHover.hovered
                                    focused: searchInput.activeFocus
                                    tint: searchInput.activeFocus ? Colors.primary : Colors.on_surface
                                }

                                Icon {
                                    x: 18
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "search"
                                    size: 24
                                    color: searchInput.activeFocus ? Colors.primary : Colors.on_surface_variant
                                    Behavior on color { ColorFade {} }
                                }

                                StyledText {
                                    x: 54
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "bodyLarge"
                                    color: Colors.on_surface_variant
                                    text: "Search shortcuts or keys…"
                                    opacity: searchInput.text.length > 0 ? 0 : 1
                                    Behavior on opacity { Fade {} }
                                }

                                TextInput {
                                    id: searchInput
                                    anchors.left: parent.left
                                    anchors.leftMargin: 54
                                    anchors.right: searchTrailing.left
                                    anchors.rightMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: Colors.on_surface
                                    selectionColor: Colors.primary
                                    selectedTextColor: Colors.on_primary
                                    font.family: Typography.family
                                    font.pixelSize: Typography.size("bodyLarge")
                                    font.variableAxes: Typography.axes(Typography.size("bodyLarge"))
                                    font.weight: Typography.weight("bodyLarge")
                                    clip: true
                                    onTextEdited: root.query = text
                                }

                                Item {
                                    id: searchTrailing
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    anchors.right: parent.right
                                    readonly property bool hasText: searchInput.text.length > 0
                                    readonly property bool showCap: !hasText && !searchInput.activeFocus
                                    readonly property real capInset: Math.max(8, (searchBar.height - slashCap.implicitHeight) / 2)
                                    readonly property real btnInset: (searchBar.height - clearSearchBtn.implicitHeight) / 2
                                    width: showCap ? (capInset + slashCap.implicitWidth + 6) : (btnInset + clearSearchBtn.implicitWidth + 4)

                                    KeyCap {
                                        id: slashCap
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.right: parent.right
                                        anchors.rightMargin: searchTrailing.capInset
                                        text: "/"
                                        opacity: searchTrailing.showCap ? 1 : 0
                                        scale: 0.7 + 0.3 * opacity
                                        visible: opacity > 0.01
                                        Behavior on opacity { Fade {} }
                                    }
                                    IconButton {
                                        id: clearSearchBtn
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.right: parent.right
                                        anchors.rightMargin: searchTrailing.btnInset
                                        size: "s"
                                        icon: "close"
                                        contentColor: Colors.on_surface_variant
                                        opacity: searchTrailing.hasText ? 1 : 0
                                        scale: 0.6 + 0.4 * opacity
                                        visible: opacity > 0.01
                                        Behavior on opacity { Fade {} }
                                        Tooltip { text: "Clear search"; keys: "Esc"; below: true }
                                        onClicked: {
                                            root.clearSearch();
                                            card.forceActiveFocus();
                                        }
                                    }
                                }
                            }

                            IconButton {
                                size: "m"
                                style: "tonal"
                                icon: "close"
                                onClicked: root.close()
                                Tooltip { text: "Close"; keys: "Esc"; below: true }
                            }
                        }

                        // Interactive modifier filter chips + active result count pill
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Repeater {
                                model: ["Super", "Shift", "Ctrl", "Alt"]
                                delegate: Chip {
                                    required property string modelData
                                    kind: "filter"
                                    icon: modelData === "Super" ? "keyboard_command_key" : ""
                                    text: modelData
                                    selected: root.hasMod(modelData)
                                    color: selected ? Colors.secondary_container : Colors.surface_container_high
                                    onClicked: root.toggleMod(modelData)
                                }
                            }

                            Chip {
                                visible: root.hasModFilters
                                kind: "assist"
                                icon: "close"
                                text: "Clear"
                                color: Colors.surface_container_high
                                onClicked: root.clearMods()
                            }

                            Item { Layout.fillWidth: true }

                            // Springing count pill: left-pinned + clipped so width never spills
                            Rectangle {
                                id: countPill
                                implicitHeight: 28
                                implicitWidth: Math.max(0, countW.value)
                                radius: Motion.shapeFull
                                clip: true
                                color: root.filtering ? Colors.primary_container : Colors.surface_container_high
                                Behavior on color { ColorFade {} }

                                SpringValue {
                                    id: countW
                                    target: countLabel.implicitWidth + 24
                                    stiffness: 800
                                    ratio: 0.72
                                    epsilon: 0.5
                                    instant: !root.isOpen
                                }

                                SwapText {
                                    id: countLabel
                                    anchors.left: parent.left
                                    anchors.leftMargin: 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelMedium"
                                    emphasized: true
                                    color: root.filtering ? Colors.on_primary_container : Colors.on_surface_variant
                                    value: root.filtering
                                        ? root.shownRows.length + (root.shownRows.length === 1 ? " match" : " matches")
                                        : (root.currentTab ? root.currentTab.name + " · " : "") + root.shownRows.length
                                }
                            }
                        }

                        // ---- shortcuts list (two columns, expressive SegmentedItem rows, 100 Hz swap) ----
                        Item {
                            id: body
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true

                            SpringValue {
                                id: bodySpring
                                target: 1
                                stiffness: 520
                                ratio: 0.84
                                epsilon: 0.002
                                Component.onCompleted: jump(1)
                            }
                            opacity: Math.max(0, Math.min(1, bodySpring.value * 1.35))
                            readonly property real shift: root.slideDir * 24 * (1 - bodySpring.value)

                            Flickable {
                                id: flick
                                anchors.fill: parent
                                readonly property real maxY: Math.max(0, contentHeight - height)
                                contentWidth: width
                                contentHeight: cols.implicitHeight
                                boundsBehavior: Flickable.StopAtBounds
                                transform: Translate { x: body.shift }
                                onMovementStarted: {
                                    root.kbScrollActive = false;
                                    scrollSpring.jump(contentY);
                                }

                                RowLayout {
                                    id: cols
                                    width: flick.width
                                    spacing: 12

                                    Repeater {
                                        id: colRep
                                        model: 2
                                        delegate: ColumnLayout {
                                            id: col
                                            required property int index
                                            readonly property int half: Math.ceil(root.shownRows.length / 2)
                                            readonly property var mine: col.index === 0 ? root.shownRows.slice(0, half) : root.shownRows.slice(half)
                                            function rowItemAt(i) { return rowRep.itemAt(i); }

                                            Layout.fillWidth: true
                                            Layout.preferredWidth: 1
                                            Layout.alignment: Qt.AlignTop
                                            spacing: 2

                                            Repeater {
                                                id: rowRep
                                                model: col.mine
                                                delegate: SegmentedItem {
                                                    id: item
                                                    required property var modelData
                                                    required property int index
                                                    readonly property int globalIndex: col.index === 0 ? item.index : col.half + item.index
                                                    readonly property bool isFocused: root.focusedRow === globalIndex
                                                    Layout.fillWidth: true
                                                    first: index === 0
                                                    last: index === col.mine.length - 1
                                                    hovered: rowHover.hovered
                                                    focused: isFocused
                                                    pressed: rowTap.pressed
                                                    color: isFocused ? Colors.secondary_container : Colors.surface_container
                                                    implicitHeight: Math.max(52, Math.max(labelCol.implicitHeight, keys.implicitHeight) + 20)

                                                    Appear {
                                                        delay: Math.min(item.index, 10) * 16 + col.index * 36
                                                        lift: 8
                                                        from: 0.97
                                                    }

                                                    HoverHandler {
                                                        id: rowHover
                                                        cursorShape: Qt.PointingHandCursor
                                                    }
                                                    TapHandler {
                                                        id: rowTap
                                                        gesturePolicy: TapHandler.WithinBounds
                                                        onTapped: root.focusedRow = (root.focusedRow === item.globalIndex ? -1 : item.globalIndex)
                                                    }
                                                    StateLayer {
                                                        hovered: rowHover.hovered
                                                        pressed: rowTap.pressed
                                                        tint: item.isFocused ? Colors.on_secondary_container : Colors.on_surface
                                                    }

                                                    RowLayout {
                                                        anchors.fill: parent
                                                        anchors.leftMargin: 16
                                                        anchors.rightMargin: 12
                                                        spacing: 12

                                                        ColumnLayout {
                                                            id: labelCol
                                                            Layout.preferredWidth: item.width * 0.42
                                                            Layout.maximumWidth: item.width * 0.42
                                                            Layout.alignment: Qt.AlignVCenter
                                                            spacing: 4

                                                            StyledText {
                                                                id: label
                                                                Layout.fillWidth: true
                                                                role: "bodyMedium"
                                                                emphasized: true
                                                                color: item.isFocused ? Colors.on_secondary_container : Colors.on_surface
                                                                wrapMode: Text.WordWrap
                                                                maximumLineCount: 2
                                                                elide: Text.ElideRight
                                                                textFormat: root.searching ? Text.StyledText : Text.PlainText
                                                                text: root.searching
                                                                    ? root.highlightText(item.modelData.action, Colors.primary)
                                                                    : item.modelData.action
                                                            }
                                                            Rectangle {
                                                                visible: root.searching
                                                                implicitHeight: 20
                                                                implicitWidth: badgeRow.implicitWidth + 14
                                                                radius: Motion.shapeFull
                                                                color: item.isFocused ? Colors.primary_container : Colors.secondary_container

                                                                Row {
                                                                    id: badgeRow
                                                                    anchors.centerIn: parent
                                                                    spacing: 4
                                                                    Icon {
                                                                        anchors.verticalCenter: parent.verticalCenter
                                                                        name: root.tabIconOf(item.modelData.tab)
                                                                        size: 12
                                                                        color: item.isFocused ? Colors.on_primary_container : Colors.on_secondary_container
                                                                    }
                                                                    StyledText {
                                                                        anchors.verticalCenter: parent.verticalCenter
                                                                        role: "labelSmall"
                                                                        emphasized: true
                                                                        preset: "badge"
                                                                        color: item.isFocused ? Colors.on_primary_container : Colors.on_secondary_container
                                                                        text: item.modelData.tab
                                                                    }
                                                                }
                                                            }
                                                        }

                                                        Flow {
                                                            id: keys
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            spacing: 8

                                                            Repeater {
                                                                model: item.modelData.combos
                                                                delegate: Row {
                                                                    id: combo
                                                                    required property var modelData
                                                                    required property int index
                                                                    spacing: 4

                                                                    StyledText {
                                                                        visible: combo.index > 0
                                                                        anchors.verticalCenter: parent.verticalCenter
                                                                        role: "labelSmall"
                                                                        emphasized: true
                                                                        color: item.isFocused ? Colors.on_secondary_container : Colors.on_surface_variant
                                                                        text: "or"
                                                                    }
                                                                    Repeater {
                                                                        model: combo.modelData
                                                                        delegate: Rectangle {
                                                                            id: cap
                                                                            required property string modelData
                                                                            required property int index
                                                                            readonly property bool isSuper: cap.modelData === "Super"
                                                                            readonly property bool isTrigger: index === combo.modelData.length - 1
                                                                            readonly property bool matched: root.keyMatches(cap.modelData)
                                                                            readonly property color fgColor: cap.isTrigger
                                                                                ? Colors.on_primary
                                                                                : (cap.matched
                                                                                    ? Colors.on_tertiary
                                                                                    : (!!item && item.isFocused ? Colors.on_surface : Colors.on_surface_variant))
                                                                            implicitHeight: 28
                                                                            implicitWidth: isSuper ? 28 : Math.max(28, capLabel.implicitWidth + 16)
                                                                            radius: Motion.shapeSmall
                                                                            color: isTrigger
                                                                                ? Colors.primary
                                                                                : (matched
                                                                                    ? Colors.tertiary
                                                                                    : (!!item && item.isFocused ? Colors.surface_container_high : Colors.surface_container_highest))
                                                                            Behavior on color { ColorFade {} }

                                                                            Icon {
                                                                                visible: cap.isSuper
                                                                                anchors.centerIn: parent
                                                                                name: "keyboard_command_key"
                                                                                size: 16
                                                                                color: cap.fgColor
                                                                                fadeColor: false
                                                                            }
                                                                            StyledText {
                                                                                id: capLabel
                                                                                visible: !cap.isSuper
                                                                                anchors.centerIn: parent
                                                                                role: "labelLarge"
                                                                                emphasized: true
                                                                                color: cap.fgColor
                                                                                text: cap.modelData
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }

                                                        Rectangle {
                                                            visible: item.modelData.clash
                                                            Layout.alignment: Qt.AlignVCenter
                                                            implicitWidth: clashLabel.implicitWidth + 16
                                                            implicitHeight: 20
                                                            radius: Motion.shapeFull
                                                            color: Colors.error_container
                                                            StyledText {
                                                                id: clashLabel
                                                                anchors.centerIn: parent
                                                                role: "labelSmall"
                                                                emphasized: true
                                                                preset: "badge"
                                                                color: Colors.on_error_container
                                                                text: "Conflict"
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Interactive M3E overlay pill scrollbar: hidden until hovered/dragged
                            Item {
                                id: scrollBar
                                visible: flick.maxY > 1
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                anchors.right: parent.right
                                width: 20
                                z: 50

                                readonly property real topInset: 6
                                readonly property real bottomInset: 6
                                readonly property real trackH: Math.max(1, height - topInset - bottomInset)
                                readonly property real thumbH: Math.max(36, Math.min(trackH, trackH * (flick.height / Math.max(1, flick.contentHeight))))
                                readonly property real progress: flick.maxY > 0 ? Math.max(0, Math.min(1, flick.contentY / flick.maxY)) : 0
                                readonly property real thumbY: topInset + progress * Math.max(0, trackH - thumbH)
                                readonly property bool hovered: sbHit.containsMouse
                                readonly property bool dragging: sbHit.pressed
                                readonly property bool active: flick.maxY > 1 && (hovered || dragging)

                                SpringValue {
                                    id: sbThick
                                    stiffness: 600
                                    ratio: 0.75
                                    epsilon: 0.05
                                    target: scrollBar.dragging || scrollBar.hovered ? 8 : 4
                                }

                                Rectangle {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 3
                                    y: scrollBar.thumbY
                                    width: sbThick.value
                                    height: scrollBar.thumbH
                                    radius: width / 2
                                    color: scrollBar.dragging
                                        ? Colors.primary
                                        : Qt.alpha(Colors.on_surface_variant, 0.72)
                                    Behavior on color { ColorFade {} }

                                    opacity: scrollBar.active ? 1 : 0
                                    visible: opacity > 0.01
                                    Behavior on opacity { Fade {} }
                                }

                                MouseArea {
                                    id: sbHit
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    preventStealing: true
                                    acceptedButtons: Qt.LeftButton
                                    cursorShape: flick.maxY > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor

                                    property real dragOffset: 0

                                    function jumpTo(my) {
                                        const avail = Math.max(1, scrollBar.trackH - scrollBar.thumbH);
                                        const ny = Math.max(0, Math.min(avail, my - scrollBar.topInset - dragOffset));
                                        const targetY = (ny / avail) * flick.maxY;
                                        root.kbScrollActive = false;
                                        flick.contentY = targetY;
                                        scrollSpring.jump(targetY);
                                    }

                                    onPressed: m => {
                                        if (flick.maxY <= 1)
                                            return;
                                        if (m.y >= scrollBar.thumbY && m.y <= scrollBar.thumbY + scrollBar.thumbH) {
                                            dragOffset = m.y - scrollBar.thumbY;
                                        } else {
                                            dragOffset = scrollBar.thumbH / 2;
                                            jumpTo(m.y);
                                        }
                                    }
                                    onPositionChanged: m => {
                                        if (pressed && flick.maxY > 1)
                                            jumpTo(m.y);
                                    }
                                }
                            }

                            // Empty state
                            ColumnLayout {
                                anchors.centerIn: parent
                                spacing: 12
                                opacity: Keybinds.loaded && root.shownRows.length === 0 ? 1 : 0
                                visible: opacity > 0.01
                                Behavior on opacity { Fade {} }

                                Rectangle {
                                    Layout.alignment: Qt.AlignHCenter
                                    implicitWidth: 72
                                    implicitHeight: 72
                                    radius: Motion.shapeExtraLarge
                                    color: Colors.secondary_container
                                    Icon {
                                        anchors.centerIn: parent
                                        name: "search"
                                        size: 32
                                        color: Colors.on_secondary_container
                                    }
                                }
                                StyledText {
                                    Layout.alignment: Qt.AlignHCenter
                                    role: "titleMedium"
                                    emphasized: true
                                    color: Colors.on_surface_variant
                                    text: "No shortcuts match"
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
