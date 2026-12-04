import QtQuick
import qs
import qs.Components
import qs.Services

// The file chooser (xdg-desktop-portal FileChooser: a browser's "Save as" / "Open file") as a modal card over
// a scrim, drawn from Finder's own parts: the sidebar, the path chips and the list. Basic-dialog rules
// (docs/m3e/components.md "Dialogs"): surface_container_high, 28 corners, actions on the trailing edge with the
// confirming one last, Esc cancels, Enter confirms. The request is `Picker.req`, its folder-browsing tabs
// `Picker.set`; the answer goes out through `Picker.answer`.
//   open:       pick a file (several when `multiple`) or, with `directory`, folders; a double-click or
//               Enter on a file takes it.
//   save:       a name field over the list; picking a file there copies its name. A name that exists turns the
//               button into "Replace" (a second press goes ahead).
//   saveFiles:  the open folder takes all the files the app named.
// Filters (the app's, as globs) are pills under the list; the app's choices (combo boxes, switches) join them.
Item {
    id: card

    readonly property var req: Picker.req
    readonly property var set: Picker.set || Picker.old
    readonly property var tab: set ? set.current : null
    // the card on screen is kept while it folds away
    property var last: null
    readonly property var r: req || last
    onReqChanged: {
        if (req)
            last = req;
    }
    readonly property bool shown: req !== null

    readonly property string mode: r ? r.mode : "open"
    readonly property bool isSave: mode === "save"
    // the chosen thing is a folder: a folder picker, or the folder that takes the saved files
    readonly property bool foldersOnly: mode === "saveFiles" || (mode === "open" && !!r && r.directory)
    readonly property bool multiple: !!r && r.multiple
    property int filterIndex: 0
    property var choiceValues: ({})
    // the name is taken: the next press on the button replaces
    property bool confirming: false

    // the filter on show as regexps (a function, not a binding: the tab asks while the index is still changing)
    function patterns() {
        const fs = r ? r.filters : [];
        if (foldersOnly || filterIndex < 0 || filterIndex >= fs.length)
            return [];
        return fs[filterIndex].patterns.map(globRe);
    }
    // a shell glob as a regexp: * ? and [...] classes ([!...] negated; GTK sends "*.[pP][nN][gG]"), the rest literal
    function globRe(g) {
        let re = "";
        for (let i = 0; i < g.length; i++) {
            const c = g[i];
            const end = c === "[" ? g.indexOf("]", i + 2) : -1;
            if (c === "*") {
                re += ".*";
            } else if (c === "?") {
                re += ".";
            } else if (end > 0) {
                let body = g.slice(i + 1, end);
                if (body[0] === "!")
                    body = "^" + body.slice(1);
                re += "[" + body.replace(/\\/g, "\\\\") + "]";
                i = end;
            } else {
                re += c.replace(/[.+^${}()|\\\[\]]/g, "\\$&");
            }
        }
        return new RegExp("^" + re + "$", "i");
    }

    // ---- what the tabs ask of the chooser
    function matches(name) {
        const p = patterns();
        if (!p.length)
            return true;
        return p.some(re => re.test(name));
    }
    // the listing as the chooser shows it: folders always (to walk into), files only when they fit the filter
    // (none at all for a folder picker)
    function narrow(list) {
        if (foldersOnly)
            return list.filter(e => e.dir);
        const p = patterns();
        if (!p.length)
            return list;
        return list.filter(e => e.dir || p.some(re => re.test(e.name)));
    }
    function activate(e) {
        if (isSave) {
            nameField.text = e.name;
            card.commit();
        } else if (!foldersOnly) {
            card.finish([e.path]);
        }
    }

    onTabChanged: {
        if (tab)
            tab.picker = card;
    }
    onFilterIndexChanged: {
        if (tab)
            tab.refilter();
    }

    // a fresh request: its first filter and choice values, the suggested name
    onShownChanged: begin()
    Component.onCompleted: {
        begin();
        Qt.callLater(() => _born = true);
    }
    function begin() {
        if (!shown)
            return;
        confirming = false;
        filterIndex = Math.max(0, req.currentFilter);
        const v = {};
        req.choices.forEach(c => v[c.id] = c.initial);
        choiceValues = v;
        const base = req.file ? req.file.slice(req.file.lastIndexOf("/") + 1) : req.name;
        nameField.text = base || "";
        card.forceActiveFocus();
        if (isSave)
            nameField.forceActiveFocus();
    }

    // picking a file in the list while saving copies its name into the field
    Connections {
        target: card.tab
        function onCurrentChanged() {
            const t = card.tab;
            if (!card.isSave || !t.current)
                return;
            const e = t.entries.find(x => x.path === t.current);
            if (e && !e.dir && t.selection[e.path])
                nameField.text = e.name;
        }
        function onPathChanged() {
            card.confirming = false;
        }
    }

    // ---- the answer
    readonly property var chosen: {
        const t = tab;
        if (!t || !shown)
            return [];
        if (mode === "saveFiles")
            return t.isVirtual ? [] : [t.path];
        if (isSave)
            return [];
        const sel = t.entries.filter(e => t.selection[e.path] && (foldersOnly ? e.dir : !e.dir));
        if (foldersOnly && sel.length === 0 && !t.isVirtual)
            return [t.path];
        return sel.map(e => e.path);
    }
    readonly property string typedName: nameField.text.trim()
    readonly property bool nameOk: typedName !== "" && typedName.indexOf("/") < 0 && typedName !== "." && typedName !== ".."
    readonly property bool taken: isSave && tab && nameOk && tab.listing.some(e => e.name === typedName)
    readonly property bool canAccept: {
        if (!tab || !shown)
            return false;
        if (isSave)
            return nameOk && !tab.isVirtual;
        return chosen.length > 0 && (multiple || chosen.length === 1);
    }
    readonly property string acceptLabel: {
        if (confirming)
            return "Replace";
        if (r && r.accept)
            return r.accept.replace(/_/g, "");
        return mode === "save" ? "Save" : mode === "saveFiles" ? "Save here" : foldersOnly ? "Select" : "Open";
    }

    function finish(paths) {
        Picker.answer({ response: 0, paths: paths, filter: filterIndex, choices: choiceValues });
    }
    function cancel() {
        Picker.answer({ response: 1 });
    }
    function commit() {
        const t = tab;
        if (!t || !canAccept)
            return;
        if (!isSave) {
            // one folder selected in a file picker is walked into, not taken
            finish(chosen);
            return;
        }
        const hit = t.listing.find(e => e.name === typedName);
        if (hit && hit.dir) {
            t.go(hit.path, "in");
            nameField.text = "";
            return;
        }
        if (hit && !confirming) {
            confirming = true;
            return;
        }
        finish([t.path + "/" + typedName]);
    }

    // ---- keys
    // the view on show, for the keys (a row up or down, a page)
    readonly property var view: !tab || tab.view === "list" ? list : tab.view === "pictures" ? pics : grid
    function _move(i) {
        const t = tab;
        if (t && t.count > 0)
            t.select(Math.max(0, Math.min(t.count - 1, i)));
    }
    Keys.onPressed: e => card.handleKey(e)
    function handleKey(e) {
        const t = tab;
        if (!t || !shown)
            return;
        const ctrl = e.modifiers & Qt.ControlModifier, alt = e.modifiers & Qt.AltModifier, shift = e.modifiers & Qt.ShiftModifier;
        e.accepted = true;
        if (path.overflowOpen) {
            if (e.key === Qt.Key_Escape)
                path.overflowOpen = false;
            else
                e.accepted = false;
            return;
        }
        if (path.editing) {
            if (e.key === Qt.Key_Escape)
                path.cancel();
            else
                e.accepted = false;
            return;
        }
        if (t.renaming !== "") {
            e.accepted = false;
            return;
        }
        if (e.key === Qt.Key_Escape) {
            if (confirming)
                confirming = false;
            else
                card.cancel();
        } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
            // Enter on a folder in the list walks in; otherwise it confirms
            const cur = t.entryAt(t.currentIndex);
            if (!isSave && !foldersOnly && cur && cur.dir && t.selection[cur.path])
                t.open(t.currentIndex);
            else
                card.commit();
        } else if ((alt && e.key === Qt.Key_Left) || (ctrl && e.key === Qt.Key_BracketLeft))
            t.goBack();
        else if ((alt && e.key === Qt.Key_Right) || (ctrl && e.key === Qt.Key_BracketRight))
            t.goForward();
        else if (alt && e.key === Qt.Key_Up)
            t.goUp();
        else if (ctrl && e.key === Qt.Key_Down)
            t.open(t.currentIndex);
        else if (ctrl && e.key === Qt.Key_L)
            path.edit();
        else if (ctrl && e.key === Qt.Key_H)
            Places.set("hidden", !Places.prefs.hidden);
        else if (ctrl && shift && e.key === Qt.Key_N)
            t.newFolder();
        else if (ctrl && e.key === Qt.Key_A && multiple && !isSave)
            t.selectAll();
        else if (ctrl && e.key === Qt.Key_1)
            t.setView("grid");
        else if (ctrl && e.key === Qt.Key_2)
            t.setView("list");
        else if (ctrl && e.key === Qt.Key_4)
            t.setView("pictures");
        else if (e.key === Qt.Key_Down)
            _move(t.currentIndex < 0 ? 0 : view.vertical(t.currentIndex, 1));
        else if (e.key === Qt.Key_Up)
            _move(t.currentIndex < 0 ? 0 : view.vertical(t.currentIndex, -1));
        else if (e.key === Qt.Key_Right && t.view !== "list" && !nameField.focused)
            _move(t.currentIndex < 0 ? 0 : t.currentIndex + 1);
        else if (e.key === Qt.Key_Left && t.view !== "list" && !nameField.focused)
            _move(t.currentIndex < 0 ? 0 : t.currentIndex - 1);
        else if (e.key === Qt.Key_PageDown)
            _move(t.currentIndex + view.pageItems());
        else if (e.key === Qt.Key_PageUp)
            _move(t.currentIndex - view.pageItems());
        else if (e.key === Qt.Key_Home && !nameField.focused)
            _move(0);
        else if (e.key === Qt.Key_End && !nameField.focused)
            _move(t.count - 1);
        else if (e.key === Qt.Key_Backspace && !nameField.focused)
            t.goUp();
        else if (e.key === Qt.Key_Right && t.treeOn && !nameField.focused)
            t.discloseKey(true);
        else if (e.key === Qt.Key_Left && t.treeOn && !nameField.focused)
            t.discloseKey(false);
        else
            e.accepted = false;
    }

    // ---- look
    // the window is made when a request comes in, so the card starts out shown: hold the spring at 0 until
    // the card exists, else it begins at its target and the entrance never plays
    property bool _born: false
    SpringValue {
        id: openS
        target: card.shown && card._born ? 1 : 0
        stiffness: card.shown ? 380 : 700
        ratio: card.shown ? 0.8 : 1
        epsilon: 0.002
    }
    visible: card.shown || openS.value > 0.01
    focus: true

    Rectangle {
        anchors.fill: parent
        color: Colors.scrim
        opacity: 0.32 * Math.min(1, openS.value)
        // a choice is needed: a click out here does nothing
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onWheel: w => w.accepted = true
        }
    }

    Item {
        anchors.centerIn: parent
        width: body.width
        height: body.height
        scale: 0.92 + 0.08 * openS.value
        opacity: Math.max(0, Math.min(1, openS.value / 0.5))

        Elevation {
            anchors.fill: body
            radius: body.radius
            level: 3
        }
        Rectangle {
            id: body
            width: Math.min(1040, card.width - 96)
            height: Math.min(680, card.height - 96)
            radius: Motion.shapeExtraLarge
            color: Colors.surface_container_high
            clip: true

            MouseArea {
                anchors.fill: parent
                onWheel: w => w.accepted = true
                onPressed: card.forceActiveFocus()
            }

            Sidebar {
                id: side
                visible: !!card.tab
                tab: card.tab || dummyTab
                x: 16
                y: 16
                width: 216
                height: parent.height - 32
                radius: Motion.shapeLargeIncreased
                onGo: p => {
                    card.tab.go(p, "in");
                    card.forceActiveFocus();
                }
                onEditDone: card.forceActiveFocus()
            }

            Item {
                id: main
                x: side.x + side.width + 16
                y: 16
                width: parent.width - x - 24
                height: parent.height - 32

                // expressive mode header: cookie9 badge + what the app asked for
                Row {
                    id: headline
                    width: parent.width
                    spacing: 12
                    ShapeBadge {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 40
                        height: 40
                        shapeRest: "cookie9"
                        shapeActive: "cookie9"
                        calmRest: false
                        ownHover: false
                        color: card.confirming ? Colors.error_container : Colors.primary_container
                        Icon {
                            anchors.centerIn: parent
                            size: 20
                            name: card.confirming ? "warning" : card.isSave || card.mode === "saveFiles" ? "save" : card.foldersOnly ? "folder_open" : "description"
                            color: card.confirming ? Colors.on_error_container : Colors.on_primary_container
                        }
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 52
                        role: "headlineSmall"
                        preset: "editorial"
                        emphasized: true
                        elide: Text.ElideRight
                        text: card.r ? (card.r.title || (card.isSave ? "Save" : card.mode === "saveFiles" ? "Save files" : card.foldersOnly ? "Choose a folder" : "Open")) : ""
                    }
                }
                PathBar {
                    id: path
                    tab: card.tab || dummyTab
                    anchors.top: headline.bottom
                    anchors.topMargin: 8
                    x: -12
                    width: parent.width + 12 - views.width - 12
                    onGo: p => card.tab.go(p, "in")
                    onDone: card.forceActiveFocus()
                }
                // the view switcher, as in Finder's toolbar: tiles / rows / pictures, one connected group (the
                // pick is the folder's view in Finder too)
                Row {
                    id: views
                    anchors.right: parent.right
                    anchors.verticalCenter: path.verticalCenter
                    spacing: 2
                    Repeater {
                        model: [
                            { v: "grid", icon: "grid_view", label: "Grid view", keys: "Ctrl+1" },
                            { v: "list", icon: "view_list", label: "List view", keys: "Ctrl+2" },
                            { v: "pictures", icon: "photo_library", label: "Pictures view", keys: "Ctrl+4" }
                        ]
                        delegate: ConnectedButton {
                            required property var modelData
                            required property int index
                            anchors.verticalCenter: parent.verticalCenter
                            height: 40
                            implicitWidth: 48
                            position: index === 0 ? "first" : index === 2 ? "last" : "middle"
                            icon: modelData.icon
                            iconSize: 24
                            showCheck: false
                            iconFilled: selected
                            selected: !!card.tab && (modelData.v === "grid" ? ["grid", "videos", "music", "manga"].indexOf(card.tab.view) >= 0
                                                                            : card.tab.view === modelData.v)
                            onClicked: {
                                card.tab.setView(modelData.v);
                                card.forceActiveFocus();
                            }
                            Tooltip { text: modelData.label; keys: modelData.keys; below: true }
                        }
                    }
                }

                // the list pane, between the path and the footer
                Rectangle {
                    id: pane
                    anchors.top: path.bottom
                    anchors.topMargin: 8
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: foot.top
                    anchors.bottomMargin: 12
                    radius: Motion.shapeLargeIncreased
                    color: Colors.surface_container_low
                    clip: true

                    // the folder's view: tiles (also the media layouts), justified pictures or rows, crossfading
                    FileGrid {
                        id: grid
                        anchors.fill: parent
                        tab: card.tab || dummyTab
                        onPointerUsed: card.forceActiveFocus()
                        opacity: shown ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade { speed: "default" } }
                    }
                    PictureGrid {
                        id: pics
                        anchors.fill: parent
                        tab: card.tab || dummyTab
                        shown: tab.view === "pictures"
                        onPointerUsed: card.forceActiveFocus()
                        opacity: shown ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade { speed: "default" } }
                    }
                    FileList {
                        id: list
                        anchors.fill: parent
                        tab: card.tab || dummyTab
                        onPointerUsed: card.forceActiveFocus()
                        onSortBy: key => {
                            if (Places.prefs.sort === key)
                                Places.set("desc", !Places.prefs.desc);
                            else
                                Places.set("sort", key);
                        }
                        opacity: tab.view === "list" ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade { speed: "default" } }
                    }

                    // nothing here
                    StyledText {
                        anchors.centerIn: parent
                        role: "bodyLarge"
                        color: Colors.on_surface_variant
                        opacity: card.tab && !card.tab.loading && card.tab.count === 0 && card.tab.error === "" ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                        text: card.foldersOnly ? "No folders here" : "Nothing to pick here"
                    }
                }

                // the footer: name, the app's choices, filters, then the actions
                Column {
                    id: foot
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom

                    Collapse {
                        width: parent.width
                        open: card.isSave
                        gap: 0
                        frameSpring: true
                        TextField {
                            id: nameField
                            width: parent.width
                            label: "Name"
                            onAccepted: card.commit()
                            onEdited: card.confirming = false
                            input.Keys.onPressed: e => {
                                if (e.key === Qt.Key_Down || e.key === Qt.Key_Up || e.key === Qt.Key_PageDown || e.key === Qt.Key_PageUp
                                    || e.key === Qt.Key_Escape) {
                                    card.handleKey(e);
                                } else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                                    card.commit();
                                    e.accepted = true;
                                }
                            }
                        }
                    }
                    SpringValue {
                        id: saveGapS
                        target: card.isSave ? 12 : 0
                        stiffness: 800
                        ratio: 0.6
                    }
                    Item { width: 1; height: saveGapS.value }

                    // the app's choices
                    Collapse {
                        width: parent.width
                        open: !!card.r && card.r.choices.length > 0
                        frameSpring: true
                        Flow {
                            width: parent.width
                            spacing: 8
                            bottomPadding: 12
                            Repeater {
                                model: card.r ? card.r.choices : []
                                delegate: Row {
                                    id: ch
                                    required property var modelData
                                    spacing: 8
                                    height: 32
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        role: "labelLarge"
                                        color: Colors.on_surface_variant
                                        text: ch.modelData.label
                                    }
                                    // a yes / no
                                    Switch {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: ch.modelData.options.length === 0
                                        checked: card.choiceValues[ch.modelData.id] === "true"
                                        scale: 0.75
                                        onToggled: {
                                            const v = Object.assign({}, card.choiceValues);
                                            v[ch.modelData.id] = checked ? "false" : "true";
                                            card.choiceValues = v;
                                        }
                                    }
                                    Repeater {
                                        model: ch.modelData.options
                                        delegate: Chip {
                                            required property var modelData
                                            kind: "filter"
                                            text: modelData.label
                                            selected: card.choiceValues[ch.modelData.id] === modelData.id
                                            onClicked: {
                                                const v = Object.assign({}, card.choiceValues);
                                                v[ch.modelData.id] = modelData.id;
                                                card.choiceValues = v;
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // filters left, actions right
                    Item {
                        width: parent.width
                        height: 40

                        Flickable {
                            id: filters
                            anchors.left: parent.left
                            anchors.right: actions.left
                            anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            height: 32
                            contentWidth: filterRow.width
                            contentHeight: 32
                            clip: true
                            interactive: contentWidth > width
                            boundsBehavior: Flickable.StopAtBounds
                            Row {
                                id: filterRow
                                spacing: 8
                                Repeater {
                                    model: card.r && !card.foldersOnly && card.r.filters.length > 1 ? card.r.filters : []
                                    delegate: Chip {
                                        required property var modelData
                                        required property int index
                                        kind: "filter"
                                        text: modelData.name
                                        selected: card.filterIndex === index
                                        onClicked: {
                                            card.filterIndex = index;
                                            card.forceActiveFocus();
                                        }
                                    }
                                }
                            }
                        }
                        // a single filter is only a label
                        StyledText {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelLarge"
                            color: Colors.on_surface_variant
                            visible: !!card.r && !card.foldersOnly && card.r.filters.length === 1
                            text: visible ? card.r.filters[0].name : ""
                        }

                        Row {
                            id: actions
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            Button {
                                text: "Cancel"
                                style: "tonal"
                                onClicked: card.cancel()
                            }
                            Button {
                                id: accept
                                style: "filled"
                                icon: card.confirming ? "warning" : card.isSave || card.mode === "saveFiles" ? "save" : "check"
                                text: card.acceptLabel
                                enabled: card.canAccept
                                color: !enabled ? Qt.alpha(Colors.on_surface, Motion.disabledContainer) : card.confirming ? Colors.error : Colors.primary
                                contentColor: !enabled ? Qt.alpha(Colors.on_surface, Motion.disabledContent) : card.confirming ? Colors.on_error : Colors.on_primary
                                onClicked: card.commit()
                            }
                        }
                    }
                }
            }
        }
    }

    // stands in for the tab while the first one is made (the views need one to bind to)
    readonly property QtObject dummyTab: Tab {}
}
