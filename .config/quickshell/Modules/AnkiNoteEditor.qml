pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs
import qs.Components
import qs.Services
import "../Components/AnkiText.js" as AnkiText

// The browser's side editor (Modules/AnkiBrowser.qml) for one note. Kiku notes put the fields that matter first:
// the word, its reading, the sentence, the meaning (MainDefinition shown as its senses, raw HTML behind a toggle),
// the hint and the source, with the picture and audio as previews and the card type as one choice; every other
// field folds under "More fields". Any other notetype lists all its fields in order.
// Edits stay local until Save (Ctrl+S); moving to another note saves them first (commit()), as desktop does.
// Under the fields: tags as input chips and the note's card actions (suspend, forget, delete).
Item {
    id: ed

    property real noteId: 0
    signal remineRequested(real noteId)
    signal previewRequested()
    // the worker's note payload ({noteId, model, fields:[{name, value}], tags, cards, pictures, fieldAudio})
    property var note: null
    property bool loading: false
    // field name -> edited value, and the edited tag list (null while untouched)
    property var edits: ({})
    property var tagEdits: null
    readonly property bool dirty: Object.keys(edits).length > 0 || tagEdits !== null
    // bumped on every load / revert: the field boxes are rebuilt with the stored text
    property int revision: 0
    property bool showMore: false
    property bool rawDefinition: false
    property bool deleteArmed: false
    property bool dueOpen: false
    readonly property int currentFlag: cards.length > 0 ? (cards[0].flag || 0) : 0
    readonly property var tagSuggestions: {
        if (!tagField.focused)
            return [];
        const needle = tagField.text.trim().toLowerCase();
        if (needle === "")
            return [];
        return (AnkiReview.allTags || [])
            .filter(t => ed.tags.indexOf(t) < 0 && t.toLowerCase().includes(needle))
            .slice(0, 8);
    }

    readonly property var fieldMap: {
        const m = {};
        if (note)
            note.fields.forEach(f => m[f.name] = f.value);
        return m;
    }
    readonly property bool isKiku: fieldMap.Expression !== undefined && fieldMap.MainDefinition !== undefined
    readonly property var keyNames: ["Expression", "ExpressionReading", "Sentence", "SentenceTranslation", "Hint", "MiscInfo"]
    // the card type flags and the fields shown elsewhere stay out of "More fields"
    readonly property var kindFlags: ["IsWordAndSentenceCard", "IsClickCard", "IsSentenceCard", "IsAudioCard"]
    readonly property var keyFields: note && isKiku ? keyNames.filter(n => fieldMap[n] !== undefined) : []
    readonly property var moreFields: {
        if (!note)
            return [];
        const names = note.fields.map(f => f.name);
        if (!isKiku)
            return names;
        return names.filter(n => keyNames.indexOf(n) < 0 && kindFlags.indexOf(n) < 0 && n !== "MainDefinition");
    }
    readonly property var cards: note ? note.cards : []
    readonly property bool anySuspended: cards.some(c => c.state === "suspended")
    readonly property string picture: {
        const ps = note ? note.pictures.filter(p => p.field === "Picture") : [];
        return ps.length > 0 ? "file://" + ps[0].path : "";
    }
    readonly property var wordAudio: note && note.fieldAudio.ExpressionAudio ? note.fieldAudio.ExpressionAudio : []
    readonly property var sentenceAudio: note && note.fieldAudio.SentenceAudio ? note.fieldAudio.SentenceAudio : []
    readonly property var tags: tagEdits !== null ? tagEdits : note ? note.tags : []

    function value(name) {
        return edits[name] !== undefined ? edits[name] : (fieldMap[name] || "");
    }
    function setValue(name, v) {
        const e = Object.assign({}, edits);
        if (v === (fieldMap[name] || ""))
            delete e[name];
        else
            e[name] = v;
        edits = e;
    }
    // the Kiku card type: which of the Is*Card flags is set ("" = a plain word card)
    readonly property string kind: {
        revision;
        for (const f of kindFlags)
            if (AnkiText.strip(value(f)) !== "")
                return f;
        return "";
    }
    function setKind(flag) {
        kindFlags.forEach(f => setValue(f, f === flag ? "x" : ""));
    }

    // ---- loading and saving ----
    property real _loadedId: 0
    onNoteIdChanged: {
        commit();
        load();
    }
    function load() {
        deleteArmed = false;
        dueOpen = false;
        if (noteId <= 0) {
            note = null;
            _loadedId = 0;
            return;
        }
        loading = true;
        const want = noteId;
        AnkiReview.request("note", { noteId: want }, d => {
            if (ed.noteId !== want)
                return;
            ed._show(d);
        }, msg => {
            ed.loading = false;
            // the note is gone (deleted elsewhere, or undone)
            ed.note = null;
            AnkiReview.error = msg;
        });
    }
    function _show(d) {
        note = d;
        _loadedId = d.noteId;
        edits = {};
        tagEdits = null;
        loading = false;
        revision++;
    }
    function save() {
        if (!dirty || !note)
            return;
        const args = { noteId: note.noteId, fields: edits };
        if (tagEdits !== null)
            args.tags = tagEdits;
        const want = note.noteId;
        AnkiReview.edit("update_note", args, d => {
            if (ed.noteId === want)
                ed._show(d);
        });
    }
    // saves what was typed into the note that was showing (before another note loads)
    function commit() {
        if (!dirty || _loadedId <= 0)
            return;
        const args = { noteId: _loadedId, fields: edits };
        if (tagEdits !== null)
            args.tags = tagEdits;
        AnkiReview.edit("update_note", args);
        edits = {};
        tagEdits = null;
    }
    function revert() {
        edits = {};
        tagEdits = null;
        revision++;
    }
    function addTag(t) {
        t = t.trim().replace(/\s+/g, "_");
        if (t === "" || tags.indexOf(t) >= 0)
            return;
        tagEdits = tags.concat([t]);
    }
    function removeTag(t) {
        tagEdits = tags.filter(x => x !== t);
    }
    function cardIds() { return cards.map(c => c.cardId); }
    function setFlag(n) {
        if (cards.length === 0)
            return;
        AnkiReview.edit("flag", { cardIds: cardIds(), flag: n }, () => ed.load());
    }
    function bury() {
        if (cards.length === 0)
            return;
        AnkiReview.edit("bury", { cardIds: cardIds() }, () => ed.load());
    }
    function setDue(days) {
        const t = days.trim();
        if (t === "" || cards.length === 0)
            return;
        AnkiReview.edit("set_due", { cardIds: cardIds(), days: t }, () => {
            ed.dueOpen = false;
            ed.load();
        });
    }
    function rebuildAjt() {
        if (!note)
            return;
        AnkiReview.rebuildFurigana(note.noteId, () => ed.load());
    }
    function toggleSuspend() {
        AnkiReview.edit(anySuspended ? "unsuspend" : "suspend", { cardIds: cardIds() }, () => ed.load());
    }
    function forget() {
        AnkiReview.edit("forget", { cardIds: cardIds() }, () => ed.load());
    }
    function remove() {
        if (!deleteArmed) {
            deleteArmed = true;
            disarm.restart();
            return;
        }
        deleteArmed = false;
        const id = note.noteId;
        edits = {};
        tagEdits = null;
        _loadedId = 0;
        AnkiReview.edit("delete", { noteIds: [id] });
    }
    Timer {
        id: disarm
        interval: 3000
        onTriggered: ed.deleteArmed = false
    }

    // ---- the surface ----
    Rectangle {
        anchors.fill: parent
        radius: Motion.shapeLargeIncreased
        color: Colors.surface_container_low
    }

    // nothing picked yet
    Column {
        anchors.centerIn: parent
        spacing: 12
        opacity: ed.note === null && !ed.loading ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }
        ShapeBadge {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 64
            height: 64
            shapeRest: "circle"
            shapeActive: "circle"
            calmRest: true
            color: Colors.surface_container_highest
            Icon {
                anchors.centerIn: parent
                name: "edit_note"
                size: 28
                color: Colors.on_surface_variant
            }
        }
        StyledText {
            anchors.horizontalCenter: parent.horizontalCenter
            role: "bodyLarge"
            text: "Pick a card to edit its note"
            color: Colors.on_surface_variant
        }
    }

    Flickable {
        id: flick
        anchors.fill: parent
        anchors.margins: 24
        anchors.bottomMargin: 24 + saveBar.height
        contentWidth: width
        contentHeight: body.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        opacity: ed.note !== null ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade {} }

        Column {
            id: body
            width: flick.width
            spacing: 0
            Appear {
                id: bodyIn
                lift: 10
                from: 0.98
                frameSpring: true
            }
            Connections {
                target: ed
                function on_LoadedIdChanged() { if (ed._loadedId > 0) bodyIn.replay(); }
            }

            // ---- header: the word, reading and pitch, audio, the picture ----
            Item {
                width: parent.width
                implicitHeight: Math.max(head.implicitHeight, picBox.visible ? picBox.height : 0)

                Column {
                    id: head
                    width: parent.width - (picBox.visible ? picBox.width + 20 : 0)
                    spacing: 10
                    StyledText {
                        width: parent.width
                        wrapMode: Text.Wrap
                        jp: true
                        role: "displaySmall"
                        emphasized: true
                        text: ed.note ? AnkiText.strip(ed.isKiku ? ed.value("Expression") : ed.value(ed.note.fields[0].name)) : ""
                    }
                    Row {
                        visible: ed.isKiku
                        spacing: 10
                        PitchGraph {
                            anchors.verticalCenter: parent.verticalCenter
                            reading: AnkiText.strip(ed.value("ExpressionReading"))
                            pos: {
                                const m = (ed.value("PitchPosition") || "").match(/\d+/);
                                return m ? parseInt(m[0]) : -1;
                            }
                            cell: 20
                            textSize: 16
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: ed.wordAudio.length > 0
                            icon: "volume_up"
                            size: "xs"
                            style: "tonal"
                            onClicked: AnkiReview.play(ed.wordAudio, "word")
                            Tooltip { text: "Play word audio" }
                        }
                    }
                    Flow {
                        width: parent.width
                        spacing: 4
                        InfoPill { text: ed.note ? ed.note.model : "" }
                        Repeater {
                            model: ed.cards
                            InfoPill {
                                required property var modelData
                                text: modelData.state + (modelData.state === "new" ? "" : " · " + modelData.dueText)
                                container: modelData.state === "suspended" ? Colors.error_container
                                    : modelData.state === "new" ? Colors.primary_container : Colors.surface_container_highest
                                content: modelData.state === "suspended" ? Colors.on_error_container
                                    : modelData.state === "new" ? Colors.on_primary_container : Colors.on_surface_variant
                            }
                        }
                        InfoPill {
                            visible: ed.cards.length > 0 && ed.cards[0].lapses > 0
                            text: ed.cards.length > 0 ? ed.cards[0].lapses + (ed.cards[0].lapses === 1 ? " lapse" : " lapses") : ""
                        }
                    }
                }

                // the mined frame: still until the pointer rests on it, then the clip plays
                Item {
                    id: picBox
                    visible: ed.picture !== ""
                    anchors.right: parent.right
                    width: 168
                    height: picH.value
                    SpringValue {
                        id: picH
                        target: Math.round(picBox.width * (pic.status === Image.Ready && pic.implicitWidth > 0
                            ? Math.min(1.2, pic.implicitHeight / pic.implicitWidth) : 0.5625))
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.2
                        Component.onCompleted: value = target
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: Motion.shapeLarge
                        color: Colors.surface_container_highest
                    }
                    Rectangle {
                        id: picMask
                        anchors.fill: parent
                        radius: Motion.shapeLarge
                        visible: false
                        layer.enabled: true
                    }
                    AnimatedImage {
                        id: pic
                        anchors.fill: parent
                        source: ed.picture
                        cache: false
                        fillMode: Image.PreserveAspectCrop
                        playing: picHover.hovered && status === Image.Ready
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { Fade {} }
                        layer.enabled: true
                        layer.effect: MultiEffect {
                            maskEnabled: true
                            maskSource: picMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                        }
                    }
                    HoverHandler { id: picHover }
                }
            }

            // ---- Kiku: the card type, then the fields that matter ----
            Collapse {
                width: parent.width
                frameSpring: true
                open: ed.isKiku
                gap: 20
                Column {
                    spacing: 8
                    StyledText {
                        role: "labelLarge"
                        text: "Card type"
                        color: Colors.on_surface_variant
                    }
                    Row {
                        spacing: 2
                        Repeater {
                            model: [{ f: "", t: "Word" }, { f: "IsClickCard", t: "Click" }, { f: "IsWordAndSentenceCard", t: "Word + sentence" },
                                    { f: "IsSentenceCard", t: "Sentence" }, { f: "IsAudioCard", t: "Audio" }]
                            ConnectedButton {
                                required property var modelData
                                required property int index
                                position: index === 0 ? "first" : index === 4 ? "last" : "middle"
                                text: modelData.t
                                selected: ed.kind === modelData.f
                                onClicked: ed.setKind(modelData.f)
                            }
                        }
                    }
                }
            }

            Repeater {
                model: ed.revision >= 0 ? ed.keyFields.slice(0, 3) : []
                FieldBox {
                    required property string modelData
                    name: modelData
                    width: body.width
                    audio: modelData === "Sentence" ? ed.sentenceAudio : []
                }
            }

            // the meaning: its senses, or the raw HTML to edit
            Collapse {
                width: parent.width
                frameSpring: true
                open: ed.isKiku
                gap: 16
                Column {
                    spacing: 8
                    Item {
                        width: parent.width
                        height: 32
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelLarge"
                            text: "Meaning"
                            color: Colors.on_surface_variant
                        }
                        Chip {
                            anchors.right: parent.right
                            kind: "filter"
                            text: "HTML"
                            selected: ed.rawDefinition
                            onClicked: ed.rawDefinition = !ed.rawDefinition
                        }
                    }
                    Collapse {
                        width: parent.width
                        frameSpring: true
                        open: !ed.rawDefinition
                        Rectangle {
                            implicitHeight: senses.implicitHeight + 32
                            radius: Motion.shapeLarge
                            color: Colors.surface_container_highest
                            Column {
                                id: senses
                                x: 16
                                y: 16
                                width: parent.width - 32
                                spacing: 10
                                Repeater {
                                    model: ed.isKiku ? AnkiText.parseSenses(ed.value("MainDefinition")) : []
                                    Row {
                                        id: sense
                                        required property var modelData
                                        required property int index
                                        width: senses.width
                                        spacing: 10
                                        Rectangle {
                                            width: 22
                                            height: 22
                                            radius: height / 2
                                            color: Colors.secondary_container
                                            StyledText {
                                                anchors.centerIn: parent
                                                role: "labelMedium"
                                                emphasized: true
                                                text: sense.index + 1
                                                color: Colors.on_secondary_container
                                            }
                                        }
                                        StyledText {
                                            width: sense.width - 32
                                            wrapMode: Text.Wrap
                                            role: "bodyLarge"
                                            text: sense.modelData.gloss.join("; ")
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Collapse {
                        width: parent.width
                        frameSpring: true
                        open: ed.rawDefinition
                        Loader {
                            active: ed.rawDefinition || item !== null
                            sourceComponent: FieldBox {
                                width: body.width
                                name: "MainDefinition"
                                showLabel: false
                                mono: true
                            }
                        }
                    }
                }
            }

            Repeater {
                model: ed.revision >= 0 ? ed.keyFields.slice(3) : []
                FieldBox {
                    required property string modelData
                    name: modelData
                    width: body.width
                }
            }

            // ---- every other field (all of them for a non-Kiku note) ----
            Item {
                visible: ed.isKiku
                width: parent.width
                height: 52
                Button {
                    anchors.bottom: parent.bottom
                    size: "xs"
                    style: "text"
                    icon: ed.showMore ? "expand_less" : "expand_more"
                    text: ed.showMore ? "Fewer fields" : "More fields (" + ed.moreFields.length + ")"
                    onClicked: ed.showMore = !ed.showMore
                }
            }
            Collapse {
                width: parent.width
                frameSpring: true
                open: !ed.isKiku || ed.showMore
                Column {
                    Repeater {
                        model: ed.revision >= 0 ? ed.moreFields : []
                        FieldBox {
                            required property string modelData
                            name: modelData
                            width: body.width
                            mono: /Definition|Glossary|Frequency|Furigana/.test(modelData) && ed.isKiku
                        }
                    }
                }
            }

            // ---- tags ----
            Item { width: 1; height: 20 }
            StyledText {
                role: "labelLarge"
                text: "Tags"
                color: Colors.on_surface_variant
            }
            Item { width: 1; height: 8 }
            Flow {
                width: parent.width
                spacing: 6
                Repeater {
                    model: ed.tags
                    Chip {
                        required property string modelData
                        kind: "input"
                        text: modelData
                        trailingIcon: "close"
                        onTrailingClicked: ed.removeTag(modelData)
                        Appear { lift: 4; frameSpring: true }
                    }
                }
                TextField {
                    id: tagField
                    compact: true
                    implicitWidth: 180
                    implicitHeight: 32
                    leadingIcon: "add"
                    label: "Add tag"
                    onAccepted: t => {
                        ed.addTag(t);
                        text = "";
                    }
                }
            }
            Collapse {
                width: parent.width
                frameSpring: true
                open: ed.tagSuggestions.length > 0
                gap: 8
                Flow {
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: ed.tagSuggestions
                        Chip {
                            required property string modelData
                            kind: "assist"
                            icon: "sell"
                            text: modelData
                            onClicked: {
                                ed.addTag(modelData);
                                tagField.text = "";
                            }
                        }
                    }
                }
            }

            // ---- flag selector ----
            Item { width: 1; height: 20 }
            Row {
                spacing: 10
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    text: "Flag"
                    color: Colors.on_surface_variant
                }
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    Repeater {
                        model: [
                            { n: 0, c: Colors.surface_container_highest, t: "None" },
                            { n: 1, c: Colors.error, t: "Red" },
                            { n: 2, c: Colors.tertiary, t: "Orange" },
                            { n: 3, c: Colors.primary, t: "Green" },
                            { n: 4, c: Colors.secondary, t: "Blue" }
                        ]
                        Clickable {
                            required property var modelData
                            readonly property bool active: ed.currentFlag === modelData.n
                            width: 32
                            height: 32
                            restRadius: height / 2
                            pressedRadius: Motion.shapeSmall
                            color: active ? Colors.secondary_container : Colors.surface_container_high
                            onClicked: ed.setFlag(modelData.n)
                            Icon {
                                visible: parent.modelData.n === 0
                                anchors.centerIn: parent
                                name: "block"
                                size: 16
                                color: parent.active ? Colors.on_secondary_container : Colors.on_surface_variant
                            }
                            Rectangle {
                                visible: parent.modelData.n > 0
                                anchors.centerIn: parent
                                width: parent.active ? 14 : 11
                                height: width
                                radius: Motion.shapeFull
                                color: parent.modelData.c
                            }
                            Tooltip { text: modelData.n === 0 ? "Clear flag" : modelData.t + " flag" }
                        }
                    }
                }
            }

            // ---- the note's cards ----
            Item { width: 1; height: 18 }
            Flow {
                width: parent.width
                spacing: 6
                Row {
                    spacing: 2
                    ConnectedButton {
                        position: "first"
                        implicitHeight: 40
                        icon: ed.anySuspended ? "play_arrow" : "pause"
                        showCheck: false
                        text: ed.anySuspended ? "Unsuspend" : "Suspend"
                        onClicked: ed.toggleSuspend()
                    }
                    ConnectedButton {
                        position: "middle"
                        implicitHeight: 40
                        icon: "visibility_off"
                        showCheck: false
                        text: "Bury"
                        onClicked: ed.bury()
                    }
                    ConnectedButton {
                        position: "middle"
                        implicitHeight: 40
                        icon: "event"
                        text: "Set due"
                        selected: ed.dueOpen
                        onClicked: {
                            ed.dueOpen = !ed.dueOpen;
                            if (ed.dueOpen)
                                dueField.forceActiveFocus();
                        }
                    }
                    ConnectedButton {
                        position: "middle"
                        implicitHeight: 40
                        icon: "restart_alt"
                        showCheck: false
                        text: "Forget"
                        onClicked: ed.forget()
                    }
                    ConnectedButton {
                        position: "last"
                        implicitHeight: 40
                        icon: "delete"
                        showCheck: false
                        text: ed.deleteArmed ? "Delete note?" : "Delete"
                        color: ed.deleteArmed ? Colors.error : Colors.secondary_container
                        contentColor: ed.deleteArmed ? Colors.on_error : Colors.on_secondary_container
                        onClicked: ed.remove()
                    }
                }
                Button {
                    visible: ed.cards.length > 0
                    size: "s"
                    style: "tonal"
                    icon: "preview"
                    text: "Preview"
                    onClicked: ed.previewRequested()
                }
                Button {
                    visible: ed.isKiku
                    size: "s"
                    style: "tonal"
                    icon: "movie_edit"
                    text: "Remine…"
                    onClicked: if (ed.note) ed.remineRequested(ed.note.noteId)
                }
                Button {
                    visible: ed.isKiku
                    size: "s"
                    style: "tonal"
                    icon: "wand_stars"
                    text: "AJT Rebuild"
                    onClicked: ed.rebuildAjt()
                }
            }
            Collapse {
                width: parent.width
                frameSpring: true
                open: ed.dueOpen
                gap: 10
                Row {
                    spacing: 8
                    TextField {
                        id: dueField
                        compact: true
                        implicitWidth: 200
                        leadingIcon: "event"
                        label: "Days (0, 1-7, 3!)"
                        onAccepted: t => {
                            ed.setDue(t);
                            text = "";
                        }
                    }
                    Button {
                        anchors.verticalCenter: parent.verticalCenter
                        size: "s"
                        style: "filled"
                        text: "Apply"
                        onClicked: {
                            ed.setDue(dueField.text);
                            dueField.text = "";
                        }
                    }
                }
            }
            Item { width: 1; height: 8 }
        }
    }

    // ---- save / revert: comes up while there are edits ----
    Item {
        id: saveBar
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: saveCollapse.height
        Collapse {
            id: saveCollapse
            width: parent.width
            frameSpring: true
            open: ed.dirty
            Item {
                implicitHeight: 72
                Row {
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 8
                    Button {
                        anchors.verticalCenter: parent.verticalCenter
                        size: "s"
                        style: "text"
                        text: "Revert"
                        onClicked: ed.revert()
                    }
                    ConnectedButton {
                        anchors.verticalCenter: parent.verticalCenter
                        position: "only"
                        tone: "primary"
                        implicitHeight: 40
                        icon: "save"
                        showCheck: false
                        text: "Save"
                        key: "Ctrl S"
                        onClicked: ed.save()
                    }
                }
            }
        }
    }

    // ---- one field: its name over a filled multi-line box ----
    component FieldBox: Column {
        id: fb
        property string name
        property var audio: []
        property bool showLabel: true
        // raw HTML reads better in the monospace face
        property bool mono: false
        readonly property bool changed: ed.edits[name] !== undefined
        topPadding: showLabel ? 16 : 0
        spacing: 6

        Row {
            visible: fb.showLabel
            spacing: 6
            height: 20
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                text: fb.name
                color: fb.changed ? Colors.primary : Colors.on_surface_variant
            }
            // a dot for a field with unsaved edits
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 6
                height: 6
                radius: Motion.shapeFull
                color: Colors.primary
                scale: dotScale.value
                visible: dotScale.value > 0.01
                SpringValue {
                    id: dotScale
                    target: fb.changed ? 1 : 0
                    stiffness: 800
                    ratio: 0.6
                    epsilon: 0.005
                    Component.onCompleted: value = target
                }
            }
        }
        Rectangle {
            id: box
            width: fb.width
            implicitHeight: Math.max(48, input.contentHeight + 26)
            radius: Motion.shapeLarge
            color: Colors.surface_container_highest
            StateLayer {
                hovered: boxHover.hovered
                focused: input.activeFocus
                tint: input.activeFocus ? Colors.primary : Colors.on_surface
            }
            HoverHandler {
                id: boxHover
                cursorShape: Qt.IBeamCursor
            }
            TapHandler {
                gesturePolicy: TapHandler.WithinBounds
                onTapped: input.forceActiveFocus()
            }
            TextEdit {
                id: input
                x: 16
                y: 13
                width: box.width - 32 - (fb.audio.length > 0 ? 40 : 0)
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                selectByMouse: true
                color: Colors.on_surface
                selectionColor: Colors.primary
                selectedTextColor: Colors.on_primary
                font.family: fb.mono ? Typography.familyMono : Typography.familyJp
                font.pixelSize: Typography.size(fb.mono ? "bodyMedium" : "bodyLarge")
                font.weight: Typography.weight(fb.mono ? "bodyMedium" : "bodyLarge")
                font.letterSpacing: Typography.tracking(fb.mono ? "bodyMedium" : "bodyLarge")
                // set (not bound) from the note, so typing never rewrites the text under the cursor; a revert or
                // a reload sets it again
                Component.onCompleted: text = ed.value(fb.name)
                Connections {
                    target: ed
                    function onRevisionChanged() { input.text = ed.value(fb.name); }
                }
                // only typing counts as an edit
                onTextChanged: if (activeFocus) ed.setValue(fb.name, text)
                // Esc is left to bubble up to the overlay, which takes focus back (focus = false here would drop
                // it on the window's root, where no key handler hears Esc again)
            }
            IconButton {
                visible: fb.audio.length > 0
                anchors.right: parent.right
                anchors.rightMargin: 4
                anchors.top: parent.top
                anchors.topMargin: 4
                icon: "volume_up"
                size: "xs"
                style: "tonal"
                onClicked: AnkiReview.play(fb.audio, "sentence")
                Tooltip { text: "Play sentence audio" }
            }
        }
    }
}
