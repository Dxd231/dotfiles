pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// The browse page of the Anki overlay (Modules/AnkiView.qml, B / the toolbar's Browse / E on a card): one card
// with a search bar and filter chips on top, the matching cards as a connected list on the left and the picked
// note's editor (Modules/AnkiNoteEditor.qml) on the right. Searches use Anki's own syntax, combined with the chip.
// Ctrl-click toggles a row, Shift-click selects a range; with two or more rows picked a bulk bar comes up under the
// list (suspend, tag, untag, move, delete); Ctrl+A picks every match, also the ones not loaded yet. The worker leaves its hidden decks (Kaishi) out of every search.
Item {
    id: br

    property bool shown: false
    readonly property bool searchFocused: search.focused
    // a row was clicked: the keys go back to the overlay (out of the search field)
    signal focusBack()
    // the overlay asks for one note (E on a card, AnkiConnect guiEditNote / guiBrowse)
    function openNote(noteId) {
        search.text = "nid:" + noteId;
        filter = "";
        run(true);
    }
    function openQuery(q) {
        search.text = q;
        filter = "";
        run(true);
    }

    // ---- the search ----
    property string filter: ""
    property string order: "added"
    property bool reverse: true
    // read fresh on every search: a binding could still hold the old chip inside onFilterChanged
    function fullQuery() { return [filter, search.text.trim()].filter(s => s !== "").join(" "); }
    property var items: []
    property int total: 0
    property bool loading: false
    readonly property int pageSize: 100
    property int _seq: 0

    // fresh: a new search (back to the top, the first row picked); otherwise the same rows again after an edit,
    // and reloadEditor also reloads the editor's note when it stays picked (a bulk op may have changed it)
    function run(fresh, reloadEditor) {
        const seq = ++_seq;
        if (fresh)
            dropAll();
        const keep = fresh ? pageSize : Math.max(pageSize, items.length);
        loading = true;
        AnkiReview.request("search", { query: fullQuery(), order: order, reverse: reverse, offset: 0, limit: keep }, d => {
            if (seq !== br._seq)
                return;
            br.loading = false;
            br.total = d.total;
            const curId = !fresh && br.current >= 0 && br.current < br.items.length ? br.items[br.current].cardId : 0;
            const curNow = d.items.findIndex(it => it.cardId === curId);
            const prevIdx = br.current;
            const prevEdit = br.editId;
            br.current = -2;
            br.items = d.items;
            if (fresh) {
                list.positionViewAtBeginning();
                listIn.replay();
                br.pick(d.items.length > 0 ? 0 : -1);
            } else {
                // the picked rows that are still there stay picked
                const sel = {};
                d.items.forEach(it => { if (br.selected[it.cardId]) sel[it.cardId] = true; });
                // a whole-search pick also keeps the rows below the page, then asks which still match
                const all = Object.keys(br.selInfo).length > 0;
                if (all)
                    for (const k in br.selected)
                        if (br.selInfo[k])
                            sel[k] = true;
                br.selected = sel;
                if (all)
                    br.fetchAll(false);
                br.current = curNow;
                // the picked card is gone (deleted, or no longer matching): the row that took its place
                if (br.current < 0 && d.items.length > 0 && Object.keys(sel).length === 0)
                    br.pick(Math.min(Math.max(0, prevIdx), d.items.length - 1));
                else
                    br.syncEditor();
                if (reloadEditor && br.editId === prevEdit && !editor.dirty)
                    editor.load();
            }
        }, msg => {
            if (seq !== br._seq)
                return;
            br.loading = false;
            AnkiReview.error = msg;
        });
    }
    function more() {
        if (loading || items.length >= total)
            return;
        const seq = ++_seq;
        loading = true;
        AnkiReview.request("search", { query: fullQuery(), order: order, reverse: reverse, offset: items.length, limit: pageSize }, d => {
            if (seq !== br._seq)
                return;
            br.loading = false;
            br.total = d.total;
            br.items = br.items.concat(d.items);
        });
    }
    Timer {
        id: typing
        interval: 250
        onTriggered: br.run(true)
    }
    onFilterChanged: run(true)
    onShownChanged: {
        if (shown) {
            run(items.length === 0);
        } else {
            editor.commit();
        }
    }
    Connections {
        target: AnkiReview
        function onEdited(op) {
            if (!br.shown)
                return;
            // a bulk op may have touched the note in the editor (its own saves already reloaded it)
            br.run(false, op !== "update_note");
        }
        function onUndone(label) {
            if (br.shown)
                br.run(false, true);
        }
        function onCollectionChanged(what, noteIds) { if (br.shown) br.run(false); }
    }

    // ---- the selection: `selected` holds card ids; `current` is the row whose note the editor shows ----
    property var selected: ({})
    readonly property int selCount: Object.keys(selected).length
    property int current: -1
    property int anchorRow: -1
    // the note in the editor: set with the row, never bound to items[current] (a refresh would hand the editor
    // another note for a moment, and it saves on every switch)
    property real editId: 0
    function syncEditor() {
        editId = current >= 0 && current < items.length ? items[current].noteId : 0;
    }
    readonly property var selectedRows: items.filter(it => selected[it.cardId])
    // Ctrl+A picks every card the search matches, not just the loaded page: the worker hands their ids as
    // cardId -> [noteId, suspended] so the bulk ops reach the cards below the page too (empty otherwise)
    property var selInfo: ({})
    property int _allSeq: 0
    function dropAll() {
        _allSeq++;
        selInfo = ({});
    }
    // fresh: pick them all; otherwise keep only the picked ones that still match (after a bulk op)
    function fetchAll(fresh) {
        const seq = ++_allSeq;
        AnkiReview.request("search_ids", { query: fullQuery() }, d => {
            if (seq !== br._allSeq)
                return;
            const s = {};
            for (const k in d)
                if (fresh || br.selected[k])
                    s[k] = true;
            br.selInfo = d;
            br.selected = s;
        }, msg => AnkiReview.error = msg);
    }

    function pick(i) {
        dropAll();
        current = i;
        anchorRow = i;
        const s = {};
        if (i >= 0)
            s[items[i].cardId] = true;
        selected = s;
        syncEditor();
        if (i >= 0)
            list.positionViewAtIndex(i, ListView.Contain);
    }
    function clicked(i, mods) {
        if (mods & Qt.ShiftModifier && anchorRow >= 0) {
            dropAll();
            const s = {};
            for (let k = Math.min(anchorRow, i); k <= Math.max(anchorRow, i); k++)
                s[items[k].cardId] = true;
            selected = s;
            current = i;
            syncEditor();
        } else if (mods & Qt.ControlModifier) {
            const s = Object.assign({}, selected);
            const id = items[i].cardId;
            if (s[id])
                delete s[id];
            else
                s[id] = true;
            selected = s;
            current = i;
            anchorRow = i;
            syncEditor();
        } else {
            pick(i);
        }
    }
    function step(d, extend) {
        if (items.length === 0)
            return;
        const i = Math.max(0, Math.min(items.length - 1, current + d));
        if (extend) {
            clicked(i, Qt.ShiftModifier);
            list.positionViewAtIndex(i, ListView.Contain);
        } else {
            pick(i);
        }
    }
    function selectAll() {
        const s = {};
        items.forEach(it => s[it.cardId] = true);
        selected = s;
        dropAll();
        if (items.length < total)
            fetchAll(true);
    }

    // ---- bulk ops on the picked rows ----
    property string bulkMode: ""      // "" | "tag" | "untag" | "move"
    property bool deleteArmed: false
    readonly property bool anySuspended: selectedRows.some(r => r.state === "suspended")
        || Object.keys(selected).some(k => selInfo[k] && selInfo[k][1])
    function bulkIds() { return Object.keys(selected).map(Number); }
    function bulkNotes() {
        const notes = new Set(selectedRows.map(r => r.noteId));
        for (const k in selected)
            if (selInfo[k])
                notes.add(selInfo[k][0]);
        return [...notes];
    }
    function bulkSuspend() {
        AnkiReview.edit(anySuspended ? "unsuspend" : "suspend", { cardIds: bulkIds() });
    }
    function bulkApply(text) {
        const t = text.trim();
        if (t === "")
            return;
        if (bulkMode === "move")
            AnkiReview.edit("move", { cardIds: bulkIds(), deck: t });
        else
            AnkiReview.edit(bulkMode === "tag" ? "add_tags" : "remove_tags", { noteIds: bulkNotes(), tags: t });
        bulkMode = "";
    }
    function bulkDelete() {
        if (!deleteArmed) {
            deleteArmed = true;
            disarm.restart();
            return;
        }
        deleteArmed = false;
        const ids = bulkNotes();
        dropAll();
        selected = ({});
        AnkiReview.edit("delete", { noteIds: ids });
    }
    onSelCountChanged: {
        deleteArmed = false;
        if (selCount < 2)
            bulkMode = "";
    }
    Timer {
        id: disarm
        interval: 3000
        onTriggered: br.deleteArmed = false
    }

    // keys while nothing is being typed (the view passes them on); true when used
    function handleKey(ev) {
        const ctrl = ev.modifiers & Qt.ControlModifier;
        switch (ev.key) {
        case Qt.Key_Down:
            step(1, ev.modifiers & Qt.ShiftModifier);
            return true;
        case Qt.Key_Up:
            step(-1, ev.modifiers & Qt.ShiftModifier);
            return true;
        case Qt.Key_PageDown:
            step(10, false);
            return true;
        case Qt.Key_PageUp:
            step(-10, false);
            return true;
        case Qt.Key_Slash:
            search.forceActiveFocus();
            return true;
        case Qt.Key_F:
            if (!ctrl)
                return false;
            search.forceActiveFocus();
            return true;
        case Qt.Key_A:
            if (!ctrl)
                return false;
            selectAll();
            return true;
        case Qt.Key_S:
            if (!ctrl)
                return false;
            editor.save();
            return true;
        case Qt.Key_Delete:
            if (selCount > 1)
                bulkDelete();
            else if (editor.note)
                editor.remove();
            return true;
        case Qt.Key_Escape:
            // a multi-selection drops back to the one row first
            if (selCount > 1) {
                pick(current);
                return true;
            }
            return false;
        }
        return false;
    }
    function save() { editor.save(); }

    // ================================================================ the surface
    Elevation {
        anchors.fill: parent
        radius: Motion.shapeExtraLarge
        level: 3
    }
    Rectangle {
        anchors.fill: parent
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container
    }
    // the card takes every click (nothing reaches the scrim under it)
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onWheel: w => w.accepted = true
    }

    // ---- search and filters ----
    Row {
        id: top
        x: 24
        y: 24
        width: parent.width - 48
        spacing: 12
        TextField {
            id: search
            compact: true
            width: 320
            leadingIcon: "search"
            label: "Search cards"
            key: "/"
            onEdited: typing.restart()
            onAccepted: {
                typing.stop();
                br.run(true);
            }
            onCleared: br.run(true)
        }
        Flow {
            id: chips
            anchors.verticalCenter: parent.verticalCenter
            width: top.width - search.width - top.spacing
            spacing: 6
            Repeater {
                model: [{ k: "", t: "All" }, { k: "is:due", t: "Due" }, { k: "is:new", t: "New" }, { k: "is:learn", t: "Learning" },
                        { k: "is:suspended", t: "Suspended" }, { k: "tag:leech", t: "Leeches" }, { k: "added:7", t: "Added this week" },
                        { k: "-flag:0", t: "Flagged" }]
                Chip {
                    required property var modelData
                    kind: "filter"
                    text: modelData.t
                    selected: br.filter === modelData.k
                    onClicked: br.filter = modelData.k
                }
            }
        }
    }

    // ---- the list ----
    Item {
        id: listPane
        anchors.left: parent.left
        anchors.leftMargin: 24
        anchors.top: top.bottom
        anchors.topMargin: 16
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 24
        width: Math.round((parent.width - 48 - 20) * 0.5)

        // how many, and the order
        Item {
            id: listHead
            width: parent.width
            height: 40
            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                RollingDigits {
                    anchors.verticalCenter: parent.verticalCenter
                    text: String(br.total)
                    role: "titleMedium"
                    color: Colors.on_surface
                }
                SwapText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    value: (br.total === 1 ? "card" : "cards") + (br.selCount > 1 ? " · " + br.selCount + " picked" : "")
                    color: Colors.on_surface_variant
                }
                LoadingIndicator {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 24
                    height: 24
                    opacity: br.loading ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }
                }
            }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2
                Repeater {
                    model: [{ k: "added", t: "Added" }, { k: "due", t: "Due" }, { k: "interval", t: "Interval" }, { k: "lapses", t: "Lapses" }]
                    ConnectedButton {
                        required property var modelData
                        required property int index
                        position: index === 0 ? "first" : index === 3 ? "last" : "middle"
                        selected: br.order === modelData.k
                        showCheck: false
                        icon: selected ? (br.reverse ? "arrow_downward" : "arrow_upward") : ""
                        text: modelData.t
                        onClicked: {
                            // the picked order flips its direction
                            if (br.order === modelData.k)
                                br.reverse = !br.reverse;
                            else {
                                br.order = modelData.k;
                                br.reverse = modelData.k !== "due";
                            }
                            br.run(true);
                        }
                    }
                }
            }
        }

        ListView {
            id: list
            anchors.top: listHead.bottom
            anchors.topMargin: 12
            anchors.bottom: parent.bottom
            anchors.bottomMargin: bulkBar.height
            width: parent.width
            clip: true
            spacing: 2
            boundsBehavior: Flickable.StopAtBounds
            model: br.items
            cacheBuffer: 400
            Appear {
                id: listIn
                lift: 12
                from: 0.98
                frameSpring: true
            }
            onAtYEndChanged: if (atYEnd) br.more()
            delegate: CardRow {}
        }

        // nothing found
        Column {
            anchors.centerIn: list
            spacing: 8
            opacity: !br.loading && br.items.length === 0 ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                name: "search_off"
                size: 32
                color: Colors.on_surface_variant
            }
            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                role: "bodyLarge"
                text: "No cards match"
                color: Colors.on_surface_variant
            }
        }

        // ---- bulk actions, while two or more rows are picked ----
        Item {
            id: bulkBar
            anchors.bottom: parent.bottom
            width: parent.width
            height: bulkCollapse.height
            Collapse {
                id: bulkCollapse
                width: parent.width
                frameSpring: true
                open: br.selCount > 1
                Item {
                    implicitHeight: 64
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        height: 56
                        width: Math.min(parent.width, bulkRow.implicitWidth + 16 + 8)
                        radius: height / 2
                        color: Colors.surface_container_high
                        Row {
                            id: bulkRow
                            x: 16
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            ConnectedButton {
                                position: "first"
                                implicitHeight: 40
                                icon: br.anySuspended ? "play_arrow" : "pause"
                                showCheck: false
                                text: br.anySuspended ? "Unsuspend" : "Suspend"
                                onClicked: br.bulkSuspend()
                            }
                            ConnectedButton {
                                position: "middle"
                                implicitHeight: 40
                                icon: "sell"
                                text: "Tag"
                                selected: br.bulkMode === "tag"
                                onClicked: br.bulkMode = br.bulkMode === "tag" ? "" : "tag"
                            }
                            ConnectedButton {
                                position: "middle"
                                implicitHeight: 40
                                icon: "label_off"
                                text: "Untag"
                                selected: br.bulkMode === "untag"
                                onClicked: br.bulkMode = br.bulkMode === "untag" ? "" : "untag"
                            }
                            ConnectedButton {
                                position: "middle"
                                implicitHeight: 40
                                icon: "drive_file_move"
                                text: "Move"
                                selected: br.bulkMode === "move"
                                onClicked: br.bulkMode = br.bulkMode === "move" ? "" : "move"
                            }
                            ConnectedButton {
                                position: "last"
                                implicitHeight: 40
                                icon: "delete"
                                showCheck: false
                                text: br.deleteArmed ? "Delete " + br.bulkNotes().length + "?" : "Delete"
                                color: br.deleteArmed ? Colors.error : Colors.secondary_container
                                contentColor: br.deleteArmed ? Colors.on_error : Colors.on_secondary_container
                                onClicked: br.bulkDelete()
                            }
                            // the tag or deck to apply, for Tag / Untag / Move
                            Collapse {
                                anchors.verticalCenter: parent.verticalCenter
                                horizontal: true
                                frameSpring: true
                                open: br.bulkMode !== ""
                                gap: 8
                                TextField {
                                    id: bulkField
                                    compact: true
                                    implicitWidth: 180
                                    label: br.bulkMode === "move" ? "Deck" : "Tag"
                                    onAccepted: t => {
                                        br.bulkApply(t);
                                        text = "";
                                    }
                                }
                            }
                            Item { width: 4; height: 1 }
                            IconButton {
                                anchors.verticalCenter: parent.verticalCenter
                                icon: "close"
                                size: "s"
                                onClicked: br.pick(br.current)
                            }
                        }
                    }
                }
            }
        }
    }
    Connections {
        target: br
        function onBulkModeChanged() {
            if (br.bulkMode !== "") {
                bulkField.text = br.bulkMode === "move" ? (br.selectedRows.length > 0 ? br.selectedRows[0].deck : "") : "";
                bulkField.forceActiveFocus();
            }
        }
    }

    // ---- the editor ----
    AnkiNoteEditor {
        id: editor
        anchors.right: parent.right
        anchors.rightMargin: 24
        anchors.top: top.bottom
        anchors.topMargin: 16
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 24
        anchors.left: listPane.right
        anchors.leftMargin: 20
        noteId: br.editId
    }

    // ---- one row: word, reading, state and when it is due ----
    // Expressive list states (docs/m3e.md): 4 px inner / 16 px outer corners at rest, 12 hovered, 16 all round
    // when picked, in the secondary container
    component CardRow: Clickable {
        id: row
        required property var modelData
        required property int index
        readonly property bool picked: br.selected[modelData.cardId] === true
        readonly property bool first: index === 0
        readonly property bool last: index === br.items.length - 1

        width: ListView.view.width
        height: 56
        acceptedButtons: Qt.LeftButton
        SpringValue {
            id: inner
            target: row.picked || row.pressed ? Motion.shapeLarge : row.hovered ? Motion.shapeMedium : Motion.shapeExtraSmall
            stiffness: 800
            ratio: 0.6
            epsilon: 0.05
        }
        readonly property real _top: first ? Math.max(inner.value, Motion.shapeLarge) : inner.value
        readonly property real _bottom: last ? Math.max(inner.value, Motion.shapeLarge) : inner.value
        topLeftRadius: _top
        topRightRadius: _top
        bottomLeftRadius: _bottom
        bottomRightRadius: _bottom
        color: picked ? Colors.secondary_container : Colors.surface_container_high
        contentColor: picked ? Colors.on_secondary_container : Colors.on_surface
        onClicked: m => {
            br.clicked(row.index, m.modifiers);
            br.focusBack();
        }

        Row {
            x: 16
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - 32 - right_.width - 12
            spacing: 12
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, parent.width * 0.6)
                elide: Text.ElideRight
                jp: true
                role: "titleMedium"
                emphasized: true
                text: row.modelData.sort
                color: row.contentColor
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, parent.width * 0.4 - 12)
                elide: Text.ElideRight
                visible: row.modelData.reading !== "" && row.modelData.reading !== row.modelData.sort
                jp: true
                role: "bodyMedium"
                text: row.modelData.reading
                color: row.picked ? row.contentColor : Colors.on_surface_variant
            }
        }
        Row {
            id: right_
            anchors.right: parent.right
            anchors.rightMargin: 12
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6
            // a flag: its colour as a dot
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                visible: row.modelData.flag > 0
                width: 8
                height: 8
                radius: 4
                color: [Colors.error, Colors.tertiary, Colors.primary, Colors.secondary][(row.modelData.flag - 1) % 4]
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                visible: row.modelData.state !== "new" && row.modelData.state !== "suspended"
                role: "labelMedium"
                text: row.modelData.dueText
                color: /late/.test(row.modelData.dueText) ? Colors.error : row.picked ? row.contentColor : Colors.on_surface_variant
            }
            InfoPill {
                anchors.verticalCenter: parent.verticalCenter
                visible: row.modelData.state !== "review"
                animate: false
                text: row.modelData.state
                container: row.modelData.state === "suspended" ? Colors.error_container
                    : row.modelData.state === "new" ? Colors.primary_container
                    : row.modelData.state === "learning" || row.modelData.state === "relearning" ? Colors.tertiary_container
                    : Colors.surface_container_highest
                content: row.modelData.state === "suspended" ? Colors.on_error_container
                    : row.modelData.state === "new" ? Colors.on_primary_container
                    : row.modelData.state === "learning" || row.modelData.state === "relearning" ? Colors.on_tertiary_container
                    : Colors.on_surface_variant
            }
        }
    }
}
