pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.Components
import qs.Services

// What the pointer finds on a page: over a bubble, a card beside it holds the bubble's text cut into words;
// over a word, the dictionary card. It fills the reader and only draws its two cards, so the pages under it
// keep the pointer. The pages call enter/leave; the reader calls closeAll when the view moves.
Item {
    id: root

    // ---- the bubble ----
    property var shownCur: null          // { key, text, rect } of the bubble the card is for
    property var rows: []                // its words: [[token]]
    property bool open: false
    property int bubbleN: 0
    readonly property int unknown: {
        let n = 0;
        for (const row of rows)
            for (const t of row)
                if (t.k === "word" && Lexicon.statusOf(t) === "unknown")
                    n++;
        return n;
    }
    property bool editing: false
    readonly property var meta: shownCur && shownCur.meta ? shownCur.meta : null
    property string _hover: ""
    property var _cand: null
    property var _seg: ({})              // key -> rows, so a bubble seen again is instant
    readonly property bool cardHovered: cardHover.hovered

    function enter(key, text, rect, meta) {
        if (editing || (Manga.reader && Manga.reader.libOpen))
            return;
        _hover = key;
        closeTimer.stop();
        if (open && shownCur && shownCur.key === key) {
            _cand = null;
            openTimer.stop();
            return;
        }
        _cand = { key: key, text: text, rect: rect, meta: meta };
        openTimer.interval = open ? 160 : 120;
        openTimer.restart();
    }
    function leave(key) {
        if (editing || _hover !== key)
            return;
        _hover = "";
        openTimer.stop();
        _cand = null;
        if (open)
            closeTimer.restart();
    }
    function closeAll() {
        editing = false;
        openTimer.stop();
        closeTimer.stop();
        _cand = null;
        _hover = "";
        closeWord();
        open = false;
    }
    Timer {
        id: openTimer
        interval: 120
        onTriggered: {
            const c = root._cand;
            root._cand = null;
            if (!c)
                return;
            const have = root._seg[c.key + "|" + c.text];
            if (have)
                root._commit(c, have);
            else
                Lexicon.segmentText(c.text, rows => {
                    root._seg[c.key + "|" + c.text] = rows;
                    // the pointer may have moved on while the words were cut
                    if (root._hover === c.key)
                        root._commit(c, rows);
                });
        }
    }
    Timer {
        id: closeTimer
        interval: 500
        onTriggered: {
            if (root.editing || root.cardHovered || root.popOpen || root._whover !== null || root._hover !== "")
                return;
            root.open = false;
        }
    }
    function _commit(c, rows) {
        const apply = () => {
            root.bubbleN++;
            root.shownCur = c;
            root.rows = rows;
            root.open = true;
        };
        if (open && shownCur && shownCur.key !== c.key) {
            closeWord(true);
            swap.apply = apply;
            swap.restart();
        } else {
            swap.apply = null;
            apply();
        }
    }
    SequentialAnimation {
        id: swap
        property var apply: null
        NumberAnimation { target: content; property: "opacity"; to: 0; duration: 80 }
        ScriptAction { script: if (swap.apply) swap.apply() }
        NumberAnimation { target: content; property: "opacity"; to: 1; duration: 120 }
    }

    // ---- editing the bubble's text (right-click) ----
    function edit(key, text, rect, meta) {
        openTimer.stop();
        closeTimer.stop();
        closeWord(true);
        _cand = null;
        _hover = key;
        const c = { key: key, text: text, rect: rect, meta: meta };
        const have = _seg[key + "|" + text];
        const go = rows => { root.bubbleN++; root.shownCur = c; root.rows = rows; root.open = true; root.editing = true; };
        if (open && shownCur && shownCur.key === key)
            editing = true;
        else if (have)
            go(have);
        else
            go([]);
        if (!have)
            Lexicon.segmentText(text, rows => { _seg[key + "|" + text] = rows; if (root.shownCur && root.shownCur.key === key && root.shownCur.text === text) root.rows = rows; });
    }
    function cancelEdit() {
        editing = false;
        parent.forceActiveFocus();
        closeTimer.restart();
    }
    // the stored bubble changed: the card shows the new text and meta without waiting for the page to reload
    function _changed(text, patch) {
        const c = shownCur;
        if (!c)
            return;
        const m = Object.assign({}, c.meta, patch);
        root.shownCur = { key: c.key, text: text, rect: c.rect, meta: m };
        const have = _seg[c.key + "|" + text];
        if (have)
            root.rows = have;
        else
            Lexicon.segmentText(text, rows => { _seg[c.key + "|" + text] = rows; if (root.shownCur && root.shownCur.key === c.key && root.shownCur.text === text) root.rows = rows; });
    }
    function saveEdit(text) {
        const m = meta;
        const t = text.trim();
        if (!m || t === "")
            return;
        const same = t === m.ocr;
        Manga.request({ op: "ocr_edit", vol: m.vol, idx: m.idx, i: m.i, text: same ? null : t });
        _changed(t, { edited: !same });
        cancelEdit();
    }
    function restoreEdit() {
        const m = meta;
        if (!m)
            return;
        Manga.request({ op: "ocr_edit", vol: m.vol, idx: m.idx, i: m.i, text: null });
        _changed(m.ocr, { edited: false });
        cancelEdit();
    }
    function toggleHidden() {
        const m = meta;
        if (!m)
            return;
        Manga.request({ op: "ocr_edit", vol: m.vol, idx: m.idx, i: m.i, hidden: !m.hidden });
        _changed(shownCur.text, { hidden: !m.hidden });
        editing = false;
        parent.forceActiveFocus();
        if (!m.hidden && !(Manga.reader && Manga.reader.showHidden))
            closeAll();
        else
            closeTimer.restart();
    }

    // what mining needs from the page: the bubbles in reading order (hidden and empty ones left out), the one
    // shown at `mline`, and where the picture comes from
    function mangaCtx() {
        const m = meta, c = shownCur;
        if (!m || !c)
            return {};
        const list = m.blocks.filter(b => b.hidden !== true && b.text && b.text.trim() !== "").slice().sort((x, y) => x.order - y.order);
        let line = list.findIndex(b => b.i === m.i);
        const texts = list.map(b => b.i === m.i ? c.text : b.text);
        const boxes = list.map(b => b.box);
        if (line < 0) {
            texts.push(c.text);
            boxes.push(m.block.box);
            line = texts.length - 1;
        }
        const v = Manga.reader && Manga.reader.vol ? Manga.reader.vol : null;
        return { kind: "manga", vol: m.vol, idx: m.idx, bi: m.i, mlines: texts, mboxes: boxes, mline: line, mpath: m.path, mw: m.w, mh: m.h,
                 mtitle: v ? v.series + " " + v.title : "", mpage: m.idx + 1 };
    }

    // the context of the i-th token of a row of the shown bubble
    function wordCtx(row, i) {
        const j = row.map(t => t.s);
        return Object.assign({ prefix: j.slice(0, i).join(""), suffix: j.slice(i + 1).join(""),
                 flat: shownCur ? shownCur.text : "", start: -1, toks: row, index: i }, mangaCtx());
    }

    // ---- the word ----
    property var popTok: null
    property rect popAnchor: Qt.rect(0, 0, 0, 0)
    property var popCtx: null
    property bool popOpen: false
    property bool popPinned: false
    property var _whover: null
    property var _wcand: null
    property var _pending: null

    function wordEnter(tok, rect, ctx) {
        _whover = tok;
        closeTimer.stop();
        if (!popOpen) {
            Lexicon.focusTok = tok;
            Lexicon.focusCtx = ctx;
        }
        if (popPinned)
            return;
        wordClose.stop();
        if (popOpen && popTok && popTok.key === tok.key) {
            _wcand = null;
            wordOpen.stop();
            return;
        }
        _wcand = { tok: tok, rect: rect, ctx: ctx };
        wordOpen.interval = popOpen ? 300 : 250;
        wordOpen.restart();
    }
    function wordLeave(tok) {
        if (_whover && tok && _whover.key !== tok.key)
            return;
        _whover = null;
        wordOpen.stop();
        _wcand = null;
        if (!popOpen && !_pending)
            Lexicon.focusTok = null;
        if (popOpen && !popPinned) {
            if (!popup.hovered)
                wordClose.restart();
        } else if (!popOpen)
            closeTimer.restart();
    }
    function wordClick(tok, rect, ctx) {
        if (popOpen && popPinned && popTok && popTok.key === tok.key) {
            closeWord();
            return;
        }
        wordOpen.stop();
        wordClose.stop();
        _show({ tok: tok, rect: rect, ctx: ctx });
        popPinned = true;
    }
    function closeWord(keepCard) {
        capTimer.stop();
        wordOpen.stop();
        wordClose.stop();
        _pending = null;
        _wcand = null;
        popOpen = false;
        popPinned = false;
        Lexicon.focusTok = null;
        if (open && keepCard !== true)
            closeTimer.restart();
    }
    // the card appears once its entry is in, so it is placed for its final size
    function _show(c) {
        _pending = c;
        capTimer.restart();
        Lexicon.define(c.tok, () => {
            if (root._pending === c)
                root._apply(c);
        });
    }
    function _apply(c) {
        capTimer.stop();
        _pending = null;
        const go = () => {
            root.popTok = c.tok;
            root.popAnchor = c.rect;
            root.popCtx = c.ctx;
            Lexicon.recheck(c.tok);
            Lexicon.focusTok = c.tok;
            Lexicon.focusCtx = c.ctx;
            root.popOpen = true;
        };
        // another word: the card goes and comes back, so it is placed again for its new entry
        if (popOpen && popTok && popTok.key !== c.tok.key && popup.visible)
            popup.swapTo(go);
        else
            go();
    }
    Timer {
        id: wordOpen
        interval: 120
        onTriggered: if (root._wcand) { const c = root._wcand; root._wcand = null; root._show(c); }
    }
    Timer {
        id: wordClose
        interval: 500
        onTriggered: if (!popup.hovered) root.closeWord()
    }
    Timer {
        id: capTimer
        interval: 450
        onTriggered: if (root._pending) root._apply(root._pending)
    }

    // keys of the study set (Alt+k, Alt+i, Alt+n, Alt+f), on the word under the pointer
    function known() { if (Lexicon.focusTok) Lexicon.mark(Lexicon.focusTok, "known"); }
    function ignore() { if (Lexicon.focusTok) Lexicon.mark(Lexicon.focusTok, "ignored"); }
    function mine() { if (Lexicon.focusTok) Lexicon.mine(Lexicon.focusTok, Lexicon.focusCtx); }
    function name() { if (Lexicon.focusTok) Lexicon.setName(Lexicon.focusTok, Lexicon.focusTok.status === "name" ? 0 : 1); }

    // ---- the card beside the bubble ----
    Elevation {
        anchors.fill: card
        radius: card.radius
        level: 3
        visible: card.visible
        opacity: card.opacity
        scale: card.scale
    }
    Rectangle {
        id: card
        readonly property var r: root.shownCur ? root.shownCur.rect : Qt.rect(0, 0, 0, 0)
        readonly property real fontPx: 26
        readonly property real textLen: root.shownCur ? root.shownCur.text.length : 0
        readonly property real targetW: Math.round(Math.max(root.editing ? 380 : 280, Math.min(460, textLen * fontPx * 1.05 + 40)))
        SpringValue {
            id: cardW
            target: card.targetW
            stiffness: 420
            ratio: 0.85
            epsilon: 0.5
            instant: !card.placed
        }
        width: cardW.value
        height: (root.editing ? editor.implicitHeight : content.implicitHeight) + 44
        readonly property real roomRight: root.width - (r.x + r.width) - 16
        readonly property real roomLeft: r.x - 16
        readonly property bool onRight: roomRight >= targetW + 12 || roomRight >= roomLeft
        readonly property bool fits: Math.max(roomRight, roomLeft) >= targetW + 12
        // beside the bubble on the roomier side; when neither side has room, above or below it
        readonly property real tx: fits ? (onRight ? r.x + r.width + 12 : r.x - targetW - 12) : r.x + r.width / 2 - targetW / 2
        readonly property real ty: fits ? r.y + r.height / 2 - height / 2 : (r.y > root.height / 2 ? r.y - height - 12 : r.y + r.height + 12)
        property bool placed: false
        SpringValue {
            id: cardX
            target: Math.max(16, Math.min(root.width - card.targetW - 16, card.tx))
            stiffness: 420
            ratio: 0.85
            epsilon: 0.5
            instant: !card.placed
        }
        SpringValue {
            id: cardY
            target: Math.max(16, Math.min(root.height - card.height - 16, card.ty))
            stiffness: 420
            ratio: 0.85
            epsilon: 0.5
            instant: !card.placed
        }
        SpringValue {
            id: cardS
            target: root.open ? 1.0 : 0.94
            stiffness: 650
            ratio: 0.82
            epsilon: 0.002
        }
        x: cardX.value
        y: cardY.value
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_high
        visible: opacity > 0.01
        opacity: root.open ? 1 : 0
        Behavior on opacity { Fade {} }
        scale: cardS.value
        // the first placement after it was hidden jumps; moves between bubbles glide
        Connections {
            target: root
            function onOpenChanged() { if (!root.open) card.placed = false; else Qt.callLater(() => card.placed = true); }
        }
        // the card keeps every click: a press that reaches the page under it would turn the page
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }
        ShapeBadge {
            x: -14
            y: -14
            width: 44
            height: 44
            shapeRest: "cookie9"
            shapeActive: "sunny"
            active: root.bubbleN % 2 === 1
            color: root.unknown > 0 ? Colors.tertiary : Colors.primary
            badgeScale: root.open ? 1 : 0
            RollingDigits {
                anchors.centerIn: parent
                visible: root.unknown > 0
                text: root.unknown.toString()
                role: "titleLarge"
                preset: "clock"
                color: Colors.on_tertiary
            }
            Icon {
                anchors.centerIn: parent
                visible: root.unknown === 0
                name: "check"
                size: 22
                color: Colors.on_primary
            }
        }
        HoverHandler {
            id: cardHover
            onHoveredChanged: {
                if (hovered)
                    closeTimer.stop();
                else if (root.open && !root.popOpen)
                    closeTimer.restart();
            }
        }
        // edited label and the edit button, top right
        Row {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 6
            opacity: root.open && !root.editing ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            InfoPill {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.meta !== null && (root.meta.edited || root.meta.hidden)
                text: root.meta && root.meta.hidden ? "Hidden" : "Edited"
                container: root.meta && root.meta.hidden ? Colors.error_container : Colors.secondary_container
                content: root.meta && root.meta.hidden ? Colors.on_error_container : Colors.on_secondary_container
            }
            IconButton {
                size: "xs"
                style: "tonal"
                icon: "edit"
                onClicked: if (root.shownCur) root.edit(root.shownCur.key, root.shownCur.text, root.shownCur.rect, root.shownCur.meta)
                Tooltip { text: "Edit OCR text" }
            }
        }
        Column {
            id: editor
            x: 18
            y: 26
            width: card.width - 36
            spacing: 10
            opacity: root.editing ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            SpringValue {
                id: editH
                target: Math.max(84, field.contentHeight + 24)
                stiffness: 700
                ratio: 0.90
                epsilon: 0.5
            }
            Rectangle {
                width: parent.width
                height: editH.value
                radius: Motion.shapeLarge
                color: Colors.surface_container_highest
                TextEdit {
                    id: field
                    anchors.fill: parent
                    anchors.margins: 12
                    wrapMode: TextEdit.Wrap
                    font.family: Typography.familyJp
                    font.pixelSize: Typography.size("titleLarge")
                    font.weight: Typography.weight("titleLarge", true)
                    color: Colors.on_surface
                    selectionColor: Colors.primary
                    selectedTextColor: Colors.on_primary
                    selectByMouse: true
                    Connections {
                        target: root
                        function onEditingChanged() {
                            if (root.editing) {
                                field.text = root.shownCur ? root.shownCur.text : "";
                                field.forceActiveFocus();
                                field.cursorPosition = field.length;
                            }
                        }
                    }
                    Keys.onPressed: ev => {
                        if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && (ev.modifiers & Qt.ControlModifier)) {
                            root.saveEdit(field.text);
                            ev.accepted = true;
                        }
                    }
                }
            }
            Flow {
                width: parent.width
                spacing: 6
                Button { size: "xs"; text: "Save"; icon: "check"; onClicked: root.saveEdit(field.text) }
                Button { size: "xs"; style: "text"; text: "Cancel"; onClicked: root.cancelEdit() }
                Button {
                    size: "xs"
                    style: "tonal"
                    text: "Restore"
                    icon: "undo"
                    visible: root.meta !== null && root.meta.edited
                    onClicked: root.restoreEdit()
                }
                Button {
                    size: "xs"
                    style: "tonal"
                    text: root.meta && root.meta.hidden ? "Show bubble" : "Hide bubble"
                    icon: root.meta && root.meta.hidden ? "visibility" : "visibility_off"
                    onClicked: root.toggleHidden()
                }
            }
        }
        Column {
            id: content
            x: 18
            y: 26
            width: card.width - 36
            spacing: 6
            opacity: root.editing ? 0 : 1
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            Repeater {
                model: root.rows

                Flow {
                    id: line

                    required property var modelData
                    width: content.width
                    spacing: 0
                    Repeater {
                        model: line.modelData

                        LexWord {
                            id: lw

                            required property var modelData
                            required property int index
                            tok: modelData
                            fontPx: card.fontPx
                            active: root.popOpen && root.popTok !== null && root.popTok.key === modelData.key
                            function ctx() { return root.wordCtx(line.modelData, index); }
                            onPointerIn: where => root.wordEnter(modelData, where, ctx())
                            onPointerOut: root.wordLeave(modelData)
                            onClicked: where => root.wordClick(modelData, where, ctx())
                        }
                    }
                }
            }
        }
    }
    // ---- the dictionary card ----
    MouseArea {
        x: popup.x
        y: popup.y
        width: popup.visible ? popup.width : 0
        height: popup.visible ? popup.height : 0
        acceptedButtons: Qt.AllButtons
    }
    WordPopup {
        id: popup

        readonly property rect a: root.popAnchor
        readonly property real roomAbove: a.y - 20
        readonly property real roomBelow: root.height - (a.y + a.height) - 20
        // above the word when the whole card fits there, else on the roomier side; locked once settled so expanding never flips away from the mouse
        property bool _flipLocked: false
        property bool _latchedFlip: false
        readonly property bool flip: _flipLocked ? _latchedFlip : (height > roomAbove && roomBelow > roomAbove)
        readonly property real chosenRoom: flip ? roomBelow : roomAbove
        onSettledChanged: {
            if (settled && shown && !_flipLocked) {
                _latchedFlip = height > roomAbove && roomBelow > roomAbove;
                _flipLocked = true;
            } else if (!settled) {
                _flipLocked = false;
            }
        }
        onShownChanged: if (!shown) _flipLocked = false

        canMine: true
        tok: root.popTok
        ctx: root.popCtx
        shown: root.popOpen
        pinned: root.popPinned
        below: flip
        width: 420
        maxCardH: Math.max(260, chosenRoom)
        maxBodyH: Math.max(120, Math.min(420, chosenRoom - 260))
        x: Math.max(12, Math.min(a.x - width / 2 + a.width / 2, root.width - width - 12))
        y: Math.max(12, Math.min(root.height - height - 12, flip ? a.y + a.height + 8 : a.y - height - 8))

        onHoveredChanged: {
            if (hovered) {
                wordClose.stop();
                closeTimer.stop();
            } else if (!root.popPinned && root.popOpen)
                wordClose.restart();
        }
        onPinToggled: {
            if (root.popPinned)
                root.closeWord();
            else
                root.popPinned = true;
        }
        onKanjiOpened: root.popPinned = true
        onAltsOpened: root.popPinned = true
        onPicked: s => Lexicon.mark(popup.tok, s)
        onCloseRequested: root.closeWord()
        // another entry was chosen: the bubble is cut again and the card follows the word once the cut is in
        onRetargetRequested: surface => root._retarget = surface
    }

    property string _retarget: ""
    Connections {
        target: Lexicon
        function onReparsed(sf) {
            // cached cuts holding the word are stale, in every bubble
            for (const k of Object.keys(root._seg))
                if (k.indexOf(sf) >= 0)
                    delete root._seg[k];
            const c = root.shownCur;
            if (!c || !root.open)
                return;
            const retarget = root._retarget === sf && root.popOpen;
            root._retarget = "";
            Lexicon.segmentText(c.text, rows => {
                // the pointer may have moved to another bubble or text while the words were cut
                const cur = root.shownCur;
                if (!cur || cur.key !== c.key || cur.text !== c.text)
                    return;
                root._seg[c.key + "|" + c.text] = rows;
                root.rows = rows;
                if (!retarget)
                    return;
                for (const row of rows) {
                    const i = row.findIndex(t => t.k === "word" && t.s === sf);
                    if (i < 0)
                        continue;
                    const ctx = root.wordCtx(row, i);
                    root.popCtx = ctx;
                    root.popTok = row[i];
                    Lexicon.focusTok = row[i];
                    Lexicon.focusCtx = ctx;
                    return;
                }
                root.closeWord();
            });
        }
    }
}
