import QtQuick
import QtQuick.Layouts
import qs
import qs.Components
import qs.Services

// Modal Session Hub (Phase U2, Ctrl+Shift+S / FAB menu / Resume Banner "Pick…"):
// Inspect up to 5 rolling meaningful sessions, see live disk availability (missing/unmounted paths flagged
// and unchecked by default), cherry-pick individual tabs or whole windows, and restore into the current
// window or a new window.
Item {
    id: root

    property bool open: false
    signal closed()

    // Index into Sessions.history (or -1 if viewing a bannerSession not yet in history)
    property int sessionIndex: 0
    property var _overrideSession: null
    readonly property var sessionList: {
        const list = (Sessions.history || []).slice();
        if (_overrideSession && !list.some(s => s.id === _overrideSession.id))
            list.unshift(_overrideSession);
        return list;
    }
    readonly property var activeSession: sessionList.length > 0
        ? sessionList[Math.max(0, Math.min(sessionList.length - 1, sessionIndex))]
        : null

    // Cherry-pick selection map: { "w:t": true }
    property var selectedMap: ({})
    property int focusRow: 0

    // Flattened rows for the active session: [{ type: "win"|"tab", w, t, key, snap, winIdx, firstInWin, lastInWin, missing }]
    readonly property var flatRows: {
        const s = activeSession;
        const _ps = Sessions.pathStatus; // reactive dependency on validation results
        if (!s || !s.windows || !s.windows.length)
            return [];
        const out = [];
        const multiWin = s.windows.length > 1;
        for (let w = 0; w < s.windows.length; w++) {
            const win = s.windows[w];
            const tabs = win.tabs || [];
            if (multiWin)
                out.push({ type: "win", w: w, t: -1, key: "w:" + w, winIdx: w, tabCount: tabs.length });
            for (let t = 0; t < tabs.length; t++) {
                const snap = tabs[t];
                const missing = Sessions.isPathCheckedMissing(snap.path);
                out.push({
                    type: "tab",
                    w: w,
                    t: t,
                    key: w + ":" + t,
                    snap: snap,
                    active: t === (Number(win.active) || 0),
                    firstInWin: t === 0,
                    lastInWin: t === tabs.length - 1,
                    missing: missing
                });
            }
        }
        return out;
    }

    readonly property var selectableTabRows: flatRows.filter(r => r.type === "tab" && !r.missing)
    readonly property int selectedCount: {
        let n = 0;
        for (const r of selectableTabRows)
            if (selectedMap[r.key])
                n++;
        return n;
    }
    readonly property bool allSelected: selectableTabRows.length > 0 && selectedCount === selectableTabRows.length

    function show(preferredSession) {
        _overrideSession = preferredSession || null;
        sessionIndex = 0;
        if (preferredSession) {
            const idx = sessionList.findIndex(s => s.id === preferredSession.id);
            if (idx >= 0)
                sessionIndex = idx;
        }
        open = true;
        _selectCurrentSession();
        root.forceActiveFocus();
    }

    function close() {
        if (!open)
            return;
        open = false;
        _overrideSession = null;
        closed();
    }

    function _selectCurrentSession() {
        const s = activeSession;
        focusRow = 0;
        if (!s) {
            selectedMap = ({});
            return;
        }
        _initSelectionFor(s);
        Sessions.validateSession(s, () => _pruneMissingFromSelection());
    }

    function _initSelectionFor(s) {
        const next = {};
        if (s && Array.isArray(s.windows)) {
            for (let w = 0; w < s.windows.length; w++) {
                const tabs = s.windows[w].tabs || [];
                for (let t = 0; t < tabs.length; t++) {
                    if (!Sessions.isPathCheckedMissing(tabs[t].path))
                        next[w + ":" + t] = true;
                }
            }
        }
        selectedMap = next;
    }

    function _pruneMissingFromSelection() {
        const next = Object.assign({}, selectedMap);
        let changed = false;
        for (const r of flatRows) {
            if (r.type === "tab" && r.missing && next[r.key]) {
                delete next[r.key];
                changed = true;
            }
        }
        if (changed)
            selectedMap = next;
    }

    function toggleKey(key) {
        const r = flatRows.find(x => x.key === key);
        if (!r || r.type !== "tab" || r.missing)
            return;
        const next = Object.assign({}, selectedMap);
        if (next[key])
            delete next[key];
        else
            next[key] = true;
        selectedMap = next;
    }

    function toggleWindow(w) {
        const tabs = flatRows.filter(r => r.type === "tab" && r.w === w && !r.missing);
        if (tabs.length === 0)
            return;
        const allOn = tabs.every(r => !!selectedMap[r.key]);
        const next = Object.assign({}, selectedMap);
        for (const r of tabs) {
            if (allOn)
                delete next[r.key];
            else
                next[r.key] = true;
        }
        selectedMap = next;
    }

    function toggleAll() {
        const next = {};
        if (!allSelected) {
            for (const r of selectableTabRows)
                next[r.key] = true;
        }
        selectedMap = next;
    }

    function restoreSelected(mode) {
        if (!activeSession || selectedCount === 0)
            return;
        Sessions.restoreSession(activeSession, { mode: mode || "replace", selected: selectedMap });
        close();
    }

    function _folderIcon(snap) {
        if (!snap || !snap.path)
            return "folder";
        for (const f of Places.favorites)
            if (f.path === snap.path)
                return f.icon;
        if (snap.path === Places.recents) return "schedule";
        if (Tags.isTagPath(snap.path)) return "label";
        if (Nearby.isDevicePath(snap.path)) return "devices";
        if (snap.path === Places.home) return "home";
        return "folder";
    }

    function _windowAllSelected(w) {
        const tabs = flatRows.filter(r => r.type === "tab" && r.w === w && !r.missing);
        return tabs.length > 0 && tabs.every(r => !!selectedMap[r.key]);
    }

    function _shortParent(p) {
        if (!p || Sessions.isVirtualPath(p))
            return "";
        const i = p.lastIndexOf("/");
        let dir = i > 0 ? p.slice(0, i) : "/";
        if (Places.home && dir === Places.home)
            return ""; // direct child of ~ doesn't need a redundant "~" subtitle
        if (Places.home && dir.startsWith(Places.home + "/"))
            dir = "~" + dir.slice(Places.home.length);
        return dir;
    }

    function _metaText(snap) {
        if (!snap)
            return "";
        if (snap.query)
            return "“" + snap.query + "”";
        return "";
    }

    SpringValue {
        id: pop
        target: root.open ? 1 : 0
        stiffness: 420
        ratio: 0.84
        epsilon: 0.004
    }

    visible: pop.value > 0.01

    Keys.onPressed: e => {
        if (!root.open)
            return;
        if (e.key === Qt.Key_Escape) {
            root.close();
            e.accepted = true;
            return;
        }
        const tabIndices = [];
        for (let i = 0; i < flatRows.length; i++)
            if (flatRows[i].type === "tab")
                tabIndices.push(i);
        if (e.key === Qt.Key_Down && tabIndices.length > 0) {
            const cur = tabIndices.indexOf(focusRow);
            focusRow = tabIndices[(cur + 1) % tabIndices.length];
            e.accepted = true;
        } else if (e.key === Qt.Key_Up && tabIndices.length > 0) {
            const cur = tabIndices.indexOf(focusRow);
            focusRow = tabIndices[(cur <= 0 ? tabIndices.length : cur) - 1];
            e.accepted = true;
        } else if (e.key === Qt.Key_Space && focusRow >= 0 && focusRow < flatRows.length) {
            const r = flatRows[focusRow];
            if (r.type === "tab")
                toggleKey(r.key);
            e.accepted = true;
        } else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && selectedCount > 0) {
            restoreSelected((e.modifiers & Qt.ShiftModifier) ? "newWindow" : "replace");
            e.accepted = true;
        }
    }

    // Scrim + click-outside swallower (blocks events from reaching file grid below)
    Rectangle {
        anchors.fill: parent
        color: Colors.scrim
        opacity: 0.42 * pop.value
        MouseArea {
            anchors.fill: parent
            onClicked: root.close()
        }
    }

    Item {
        id: cardWrap
        anchors.centerIn: parent
        width: card.width
        height: card.height
        opacity: Math.min(1, pop.value * 1.15)
        scale: 0.94 + 0.06 * pop.value

        Elevation {
            anchors.fill: card
            radius: card.radius
            level: 3
        }

        Rectangle {
            id: card
            width: Math.min(root.width - 48, 540)
            height: Math.min(root.height - 64, Math.max(300, cardCol.implicitHeight + 44))
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_high
            clip: true

            // Swallower inside card
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
            }

        ColumnLayout {
            id: cardCol
            anchors.fill: parent
            anchors.margins: 22
            spacing: 16

            // ---- Header ----
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                ShapeBadge {
                    shapeRest: "cookie9"
                    calmRest: false
                    implicitWidth: 36
                    implicitHeight: 36
                    color: Colors.primary_container
                    Icon {
                        anchors.centerIn: parent
                        name: "history"
                        size: 18
                        color: Colors.on_primary_container
                    }
                }

                StyledText {
                    role: "titleLarge"
                    emphasized: true
                    color: Colors.on_surface
                    text: "Sessions"
                }

                Item { Layout.fillWidth: true }

                IconButton {
                    visible: root.activeSession !== null
                    icon: "delete"
                    size: "s"
                    style: "standard"
                    onClicked: {
                        const id = root.activeSession.id;
                        Sessions.deleteHistory(id);
                        if (root._overrideSession && root._overrideSession.id === id)
                            root._overrideSession = null;
                        root.sessionIndex = Math.max(0, Math.min(root.sessionIndex, root.sessionList.length - 1));
                        root._selectCurrentSession();
                    }
                    Tooltip { text: "Remove session" }
                }

                IconButton {
                    visible: root.sessionList.length > 1
                    icon: "delete_sweep"
                    size: "s"
                    style: "standard"
                    onClicked: {
                        Sessions.clearHistory();
                        root._overrideSession = null;
                        root.selectedMap = ({});
                    }
                    Tooltip { text: "Clear all sessions" }
                }

                IconButton {
                    icon: "close"
                    size: "s"
                    style: "standard"
                    onClicked: root.close()
                    Tooltip { text: "Close"; keys: "Esc" }
                }
            }

            // ---- Rolling Session Timeline Strip ----
            Item {
                id: stripWrap
                Layout.fillWidth: true
                implicitHeight: 36
                visible: root.sessionList.length > 1

                Flickable {
                    id: stripFlick
                    anchors.fill: parent
                    contentWidth: stripRow.implicitWidth
                    contentHeight: height
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    property int _rev: 0
                    readonly property Item activePill: {
                        _rev;
                        return stripRep.itemAt(root.sessionIndex);
                    }

                    SelectionFill {
                        z: 0
                        shown: stripFlick.activePill !== null
                        target: stripFlick.activePill
                            ? Qt.rect(stripFlick.activePill.x, stripFlick.activePill.y, stripFlick.activePill.width, stripFlick.activePill.height)
                            : Qt.rect(0, 0, 0, 0)
                        color: Colors.secondary_container
                        radius: Motion.shapeFull
                    }

                    Row {
                        id: stripRow
                        spacing: 6
                        height: parent.height

                        Repeater {
                            id: stripRep
                            model: root.sessionList
                            onItemAdded: stripFlick._rev++
                            onItemRemoved: stripFlick._rev++

                            delegate: Item {
                                id: sPill
                                required property var modelData
                                required property int index
                                readonly property bool active: root.sessionIndex === index
                                readonly property int tCount: Sessions.totalTabs(modelData)
                                readonly property int wCount: modelData.windows ? modelData.windows.length : 0
                                implicitHeight: 34
                                implicitWidth: sPillLbl.implicitWidth + 28
                                anchors.verticalCenter: parent.verticalCenter

                                Rectangle {
                                    anchors.fill: parent
                                    radius: Motion.shapeFull
                                    color: sPill.active ? "transparent" : Colors.surface_container
                                }
                                StateLayer {
                                    anchors.fill: parent
                                    radius: Motion.shapeFull
                                    hovered: sHov.hovered
                                    pressed: sTap.pressed
                                    color: sPill.active ? Colors.on_secondary_container : Colors.on_surface
                                }
                                HoverHandler { id: sHov }
                                TapHandler {
                                    id: sTap
                                    gesturePolicy: TapHandler.WithinBounds
                                    onTapped: {
                                        root.sessionIndex = sPill.index;
                                        root._selectCurrentSession();
                                    }
                                }

                                StyledText {
                                    id: sPillLbl
                                    anchors.centerIn: parent
                                    role: "labelLarge"
                                    emphasized: sPill.active
                                    color: sPill.active ? Colors.on_secondary_container : Colors.on_surface_variant
                                    text: Sessions.relativeTime(sPill.modelData.savedAt)
                                }

                                Tooltip {
                                    text: (sPill.wCount > 1 ? sPill.wCount + " windows, " : "") + (sPill.tCount === 1 ? "1 tab" : sPill.tCount + " tabs")
                                }
                            }
                        }
                    }
                }
            }

            // ---- Empty State ----
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 160
                visible: root.sessionList.length === 0

                Column {
                    anchors.centerIn: parent
                    spacing: 8
                    ShapeBadge {
                        anchors.horizontalCenter: parent.horizontalCenter
                        shapeRest: "softBurst"
                        calmRest: false
                        implicitWidth: 52
                        implicitHeight: 52
                        color: Colors.surface_container_highest
                        Icon {
                            anchors.centerIn: parent
                            name: "history"
                            size: 24
                            color: Colors.on_surface_variant
                        }
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "titleMedium"
                        emphasized: true
                        color: Colors.on_surface
                        text: "No saved sessions"
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "bodySmall"
                        color: Colors.on_surface_variant
                        text: "Multi-tab sessions are saved automatically on close."
                    }
                }
            }

            // ---- Segmented Cherry-Pick Tab List ----
            ListView {
                id: tabList
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: Math.min(380, Math.max(140, contentHeight))
                Layout.minimumHeight: 140
                Layout.maximumHeight: 380
                visible: root.sessionList.length > 0
                clip: true
                spacing: 2
                model: root.flatRows

                delegate: Item {
                    id: rowItem
                    required property var modelData
                    required property int index
                    readonly property bool isWin: modelData.type === "win"
                    readonly property bool missing: !isWin && !!modelData.missing
                    readonly property bool checked: !isWin && !missing && !!root.selectedMap[modelData.key]
                    readonly property bool firstInWin: !isWin && !!modelData.firstInWin
                    readonly property bool lastInWin: !isWin && !!modelData.lastInWin
                    readonly property int topGap: isWin && index > 0 ? 10 : 0
                    width: tabList.width
                    height: isWin ? (30 + topGap) : 52

                    // Quiet editorial window header
                    RowLayout {
                        visible: rowItem.isWin
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 6
                        anchors.rightMargin: 2
                        height: 30
                        spacing: 6

                        StyledText {
                            role: "labelMedium"
                            emphasized: true
                            color: Colors.on_surface_variant
                            text: "Window " + (rowItem.modelData.winIdx + 1)
                        }
                        Item { Layout.fillWidth: true }
                        Button {
                            text: root._windowAllSelected(rowItem.modelData.w) ? "None" : "All"
                            style: "text"
                            size: "xs"
                            onClicked: root.toggleWindow(rowItem.modelData.w)
                        }
                    }

                    // Connected M3E segmented tab row
                    Rectangle {
                        id: tabBg
                        visible: !rowItem.isWin
                        anchors.fill: parent
                        color: rowItem.missing
                            ? Colors.surface_container_low
                            : rowItem.checked ? Colors.surface_container_highest : Colors.surface_container
                        opacity: rowItem.missing ? 0.62 : 1.0

                        topLeftRadius: rowItem.firstInWin ? Motion.shapeLarge : Motion.shapeExtraSmall
                        topRightRadius: topLeftRadius
                        bottomLeftRadius: rowItem.lastInWin ? Motion.shapeLarge : Motion.shapeExtraSmall
                        bottomRightRadius: bottomLeftRadius

                        Behavior on color { ColorFade {} }

                        StateLayer {
                            anchors.fill: parent
                            topLeftRadius: parent.topLeftRadius
                            topRightRadius: parent.topRightRadius
                            bottomLeftRadius: parent.bottomLeftRadius
                            bottomRightRadius: parent.bottomRightRadius
                            hovered: !rowItem.missing && tHov.hovered
                            pressed: !rowItem.missing && tTap.pressed
                            color: Colors.on_surface
                        }

                        HoverHandler { id: tHov }
                        TapHandler {
                            id: tTap
                            gesturePolicy: TapHandler.WithinBounds
                            onTapped: {
                                root.focusRow = rowItem.index;
                                root.toggleKey(rowItem.modelData.key);
                            }
                        }

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 12
                            anchors.rightMargin: 14
                            spacing: 12

                            // Single leading icon well
                            Rectangle {
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: 34
                                implicitHeight: 34
                                radius: height / 2
                                color: rowItem.missing
                                    ? Colors.error_container
                                    : rowItem.checked ? Colors.secondary_container : Colors.surface_container_high
                                Behavior on color { ColorFade {} }

                                Icon {
                                    anchors.centerIn: parent
                                    size: 18
                                    name: rowItem.missing
                                        ? "warning"
                                        : (rowItem.isWin ? "folder" : root._folderIcon(rowItem.modelData.snap))
                                    color: rowItem.missing
                                        ? Colors.on_error_container
                                        : rowItem.checked ? Colors.on_secondary_container : Colors.on_surface_variant
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 1

                                StyledText {
                                    Layout.fillWidth: true
                                    role: "bodyLarge"
                                    emphasized: rowItem.checked
                                    color: rowItem.missing ? Colors.on_surface_variant : Colors.on_surface
                                    text: rowItem.isWin ? "" : (rowItem.modelData.snap.name || rowItem.modelData.snap.path)
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    role: "bodySmall"
                                    color: Colors.on_surface_variant
                                    text: rowItem.isWin ? "" : root._shortParent(rowItem.modelData.snap.path)
                                    visible: text !== ""
                                    elide: Text.ElideMiddle
                                }
                            }

                            // Optional filter query or Unavailable status
                            StyledText {
                                Layout.alignment: Qt.AlignVCenter
                                role: "labelSmall"
                                emphasized: rowItem.missing
                                color: rowItem.missing ? Colors.error : Colors.on_surface_variant
                                text: rowItem.isWin ? "" : (rowItem.missing ? "Unavailable" : root._metaText(rowItem.modelData.snap))
                                visible: text !== ""
                            }

                            // Clean trailing check indicator (hidden on unavailable rows)
                            Rectangle {
                                visible: !rowItem.missing
                                Layout.alignment: Qt.AlignVCenter
                                implicitWidth: 22
                                implicitHeight: 22
                                radius: height / 2
                                color: rowItem.checked ? Colors.primary : Colors.surface_container_high
                                Behavior on color { ColorFade {} }

                                Icon {
                                    anchors.centerIn: parent
                                    size: 14
                                    name: "check"
                                    color: Colors.on_primary
                                    opacity: rowItem.checked ? 1 : 0
                                    Behavior on opacity { Fade {} }
                                }
                            }
                        }
                    }
                }
            }

            // ---- Footer Actions ----
            RowLayout {
                Layout.fillWidth: true
                visible: root.sessionList.length > 0
                spacing: 8

                Button {
                    text: root.allSelected ? "Select none" : "Select all"
                    style: "text"
                    size: "xs"
                    enabled: root.selectableTabRows.length > 0
                    onClicked: root.toggleAll()
                }

                Item { Layout.fillWidth: true }

                Button {
                    text: "New window"
                    icon: "open_in_new"
                    style: "tonal"
                    size: "s"
                    enabled: root.selectedCount > 0
                    onClicked: root.restoreSelected("newWindow")
                }

                Button {
                    text: root.selectedCount > 0 && root.selectedCount < root.selectableTabRows.length
                        ? "Restore " + root.selectedCount
                        : "Restore"
                    icon: "check"
                    style: "filled"
                    size: "s"
                    enabled: root.selectedCount > 0
                    onClicked: root.restoreSelected("replace")
                }
            }
        }
        }
    }
}
