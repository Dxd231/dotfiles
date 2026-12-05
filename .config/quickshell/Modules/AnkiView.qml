pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// The shell's own Anki review screen (Services/AnkiReview.qml holds the state; `qs ipc call ankireview toggle`,
// the mining panel's review button, Yomitan's guiDeckReview). A scrim over the screen, a floating toolbar on top
// (deck, the new / learning / due counts with the current card's queue lit, session progress, undo, close), one
// card in the middle (Modules/AnkiCardFace.qml) and the answer bar under it: Show answer, then Again / Good.
// The toolbar's Review / Browse pair (B) swaps the middle for the browser (Modules/AnkiBrowser.qml).
//
// Keys: Space / Enter show the answer, then Good; 1 Again; S the sentence on the front; R replays the audio;
// F every reading over the sentence; Z undo; B the browser; E edits this card's note; Esc closes. Held keys never
// repeat an answer. In the browser: arrows move, / searches, Ctrl+A picks all, Ctrl+S saves, Delete deletes,
// Esc leaves a field, then drops a multi-selection, then goes back to the review it came from (or closes).
PanelWindow {
    id: win

    // false while Lazy is still building this view (shell.qml), so it sees the open as a change
    property bool armed: true
    readonly property bool active: AnkiReview.open && armed
    readonly property var card: AnkiReview.card
    property bool revealed: false
    property bool sentenceShown: false
    property bool furigana: false
    property bool deckMenuOpen: false
    property bool flagPickerOpen: false
    property bool infoOpen: false
    property bool infoLoading: false
    property var cardInfoData: null
    property bool remineOpen: false
    property real remineNoteId: 0
    property bool previewOpen: false
    property bool previewLoading: false
    property var previewCardData: null
    property bool previewRevealed: false
    property bool previewSentenceShown: false
    property int _previewSeq: 0
    property bool shortcutsOpen: false
    property real cardId: 0

    function openPreview(cid) {
        if (!cid)
            return;
        shortcutsOpen = false;
        flagPickerOpen = false;
        deckMenuOpen = false;
        infoOpen = false;
        remineOpen = false;
        AnkiReview.stopAudio();
        previewOpen = true;
        previewLoading = true;
        previewRevealed = false;
        previewSentenceShown = false;
        scene.forceActiveFocus();
        const seq = ++_previewSeq;
        AnkiReview.cardPreview(cid, d => {
            if (seq !== win._previewSeq || !win.previewOpen)
                return;
            const edits = browser.editorEditsFor(d.noteId);
            if (edits)
                d = Object.assign({}, d, { fields: Object.assign({}, d.fields, edits) });
            win.previewCardData = d;
            win.previewLoading = false;
        }, () => {
            if (seq !== win._previewSeq)
                return;
            win.previewLoading = false;
        });
    }
    function closePreview() {
        previewOpen = false;
        previewLoading = false;
        AnkiReview.stopAudio();
    }
    function stepPreview(delta) {
        if (win.mode !== "browse")
            return;
        browser.step(delta, false);
        if (browser.current >= browser.items.length - 5)
            browser.more();
        if (browser.currentCardId > 0)
            openPreview(browser.currentCardId);
    }

    function openRemine(nid) {
        if (!nid)
            return;
        shortcutsOpen = false;
        flagPickerOpen = false;
        deckMenuOpen = false;
        infoOpen = false;
        closePreview();
        remineNoteId = nid;
        remineOpen = true;
        AnkiReview.remineInspect(nid);
        if (AnkiReview.batchUpgradeable < 0 && !AnkiReview.batchRunning)
            AnkiReview.batchScanUpgrades();
    }

    function openCardInfo() {
        if (!cardUp || !card)
            return;
        shortcutsOpen = false;
        flagPickerOpen = false;
        deckMenuOpen = false;
        infoOpen = true;
        infoLoading = true;
        cardInfoData = null;
        const cid = card.cardId;
        AnkiReview.cardInfo(cid, d => {
            if (win.infoOpen && win.card && win.card.cardId === cid) {
                win.cardInfoData = d;
                win.infoLoading = false;
            }
        }, () => {
            win.infoLoading = false;
        });
    }
    function copyWord() {
        if (!cardUp || !card)
            return;
        const f = card.fields || ({});
        const expr = isKiku(card) ? (f.Expression || "") : face.strip(f[Object.keys(f)[0]] || "");
        AnkiReview.copyText(expr, "word");
    }
    function copySentence() {
        if (!cardUp || !card)
            return;
        const sent = face.sentencePlain || face.strip((card.fields || ({})).Sentence || "");
        AnkiReview.copyText(sent, "sentence");
    }

    // what the middle shows: off | waiting | loading | browse | stats | card | done
    readonly property string mode: !AnkiReview.enabled ? "off"
        : AnkiReview.status === "waiting" ? "waiting"
        : AnkiReview.page === "browse" ? "browse"
        : AnkiReview.page === "stats" ? "stats"
        : !AnkiReview.ready ? "loading"
        : card ? "card" : AnkiReview.congrats ? "done" : "loading"
    readonly property bool cardUp: mode === "card"
    // the done screen counts down to the next learning step, which then comes straight in
    property double now: Date.now()
    Timer {
        running: win.active && win.mode === "done" && AnkiReview.nextLearnAt > 0
        interval: 1000
        repeat: true
        triggeredOnStart: true
        onTriggered: win.now = Date.now()
    }
    // the browser or stats page was opened from the review (B, E, T, the toolbar): Esc goes back there instead of closing
    property bool browseFromReview: false
    Connections {
        target: AnkiReview
        function onPageChanged() {
            win.browseFromReview = (AnkiReview.page === "browse" || AnkiReview.page === "stats") && win.active;
            win.deckMenuOpen = false;
            win.flagPickerOpen = false;
            win.infoOpen = false;
            win.closePreview();
        }
        function onBrowseRequest(query, noteId) {
            if (noteId > 0)
                browser.openNote(noteId);
            else if (query !== "")
                browser.openQuery(query);
        }
    }

    // the session ring: answered against answered + what is left
    readonly property real progress: AnkiReview.answered + AnkiReview.remaining > 0
        ? AnkiReview.answered / (AnkiReview.answered + AnkiReview.remaining) : 0

    property var targetScreen: Quickshell.screens[0]
    screen: targetScreen
    WlrLayershell.namespace: "quickshell:ankireview"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: "transparent"
    visible: active || scene.t > 0.01

    onActiveChanged: {
        if (active) {
            // the monitor it opens on stays put while it is open
            if (!visible)
                targetScreen = Quickshell.screens.find(s => s.name === Hyprland.focusedMonitor?.name) ?? Quickshell.screens[0];
            scene.forceActiveFocus();
            entered = false;
            firstFrames.n = 0;
            firstFrames.start();
        } else {
            firstFrames.stop();
            closeWord();
            deckMenuOpen = false;
            flagPickerOpen = false;
            infoOpen = false;
            closePreview();
            shortcutsOpen = false;
            entered = false;
            browseFromReview = false;
        }
    }
    // the first frame of a freshly mapped window stalls (80-190 ms: the scene and its shaders): the entrance waits
    // until two frames have been drawn, so the stall lands while nothing shows and the fade runs whole
    property bool entered: false
    FrameAnimation {
        id: firstFrames
        property int n: 0
        onTriggered: {
            if (++n >= 2) {
                stop();
                win.entered = true;
            }
        }
    }

    function isKiku(c) {
        return c !== null && c.fields.Expression !== undefined && c.fields.MainDefinition !== undefined;
    }
    function audioFor(c, back) {
        if (!c)
            return [];
        if (isKiku(c)) {
            // the click card says nothing on the front; the back plays the word, then the sentence
            if (!back)
                return [];
            const fa = c.fieldAudio;
            return (fa.ExpressionAudio || []).concat(fa.SentenceAudio || []);
        }
        return back ? c.audio.answer : c.audio.question;
    }
    // what the face shows. Every open fetches the card again: an unchanged copy is not handed on, so the face
    // doesn't rebuild its sentence and senses during the entrance
    property var shownCard: null
    // a new card resets the face; the same card fetched again (a note changed over AnkiConnect) keeps it
    onCardChanged: {
        const id = card ? card.cardId : 0;
        if (id === cardId) {
            if (card && JSON.stringify(card) !== JSON.stringify(shownCard))
                shownCard = card;
            return;
        }
        cardId = id;
        revealed = false;
        sentenceShown = false;
        if (card) {
            shownCard = card;
            face.enter();
            AnkiReview.play(audioFor(card, false));
        }
    }

    // ---- dictionary lookups in the sentence (the OCR card's pattern): rest on a word and its Yomitan card opens, a click keeps it ----
    property var toks: []
    property string _tokText: ""
    property var hoverEntry: null
    property var popTok: null
    property bool popOpen: false
    property bool popPinned: false
    property var _cand: null
    property var _pending: null
    property rect popAnchor: Qt.rect(0, 0, 0, 0)
    property Item _anchorSeg: null
    readonly property var litWord: popOpen ? _popEntry : hoverEntry
    property var _popEntry: null

    function retoken() {
        const text = revealed && cardUp ? face.sentencePlain : "";
        if (text === _tokText)
            return;
        _tokText = text;
        closeWord();
        toks = [];
        hoverEntry = null;
        if (text === "")
            return;
        Lexicon.segmentText(text, rows => {
            if (win._tokText !== text)
                return;
            const out = [];
            let pos = 0;
            for (const row of rows) {
                for (const t of row) {
                    const i = text.indexOf(t.s, pos);
                    if (i < 0)
                        continue;
                    pos = i + t.s.length;
                    if (t.k === "word" && t.sound !== true)
                        out.push({ tok: t, a: i, b: pos });
                }
            }
            win.toks = out;
        });
    }
    function wordEnter(e, seg) {
        hoverEntry = e;
        _anchorSeg = seg;
        closeTimer.stop();
        if (!popPinned) {
            _cand = e;
            openTimer.interval = popOpen ? 0 : 150;
            openTimer.restart();
        }
    }
    function wordLeave(e) {
        if (hoverEntry && hoverEntry.a === e.a)
            hoverEntry = null;
        openTimer.stop();
        if (!popPinned && popOpen)
            closeTimer.restart();
    }
    function wordTap(e, seg) {
        if (popPinned && popOpen && _popEntry && _popEntry.a === e.a) {
            closeWord();
            return;
        }
        _anchorSeg = seg;
        popPinned = true;
        showWord(e);
    }
    function showWord(e) {
        _pending = e;
        capTimer.restart();
        Lexicon.define(e.tok, () => {
            if (win._pending === e)
                win._commit(e);
        });
    }
    function _commit(e) {
        capTimer.stop();
        _pending = null;
        if (!_anchorSeg)
            return;
        const m = _anchorSeg.mapToItem(scene, 0, 0);
        popAnchor = Qt.rect(m.x, m.y, _anchorSeg.width, _anchorSeg.height);
        _popEntry = e;
        popTok = e.tok;
        popOpen = true;
    }
    function closeWord() {
        capTimer.stop();
        openTimer.stop();
        closeTimer.stop();
        _pending = null;
        _cand = null;
        popOpen = false;
        popPinned = false;
        _popEntry = null;
    }
    Timer {
        id: openTimer
        onTriggered: if (win._cand) win.showWord(win._cand)
    }
    Timer {
        id: closeTimer
        interval: 500
        onTriggered: if (!wordPopup.hovered) win.closeWord()
    }
    Timer {
        id: capTimer
        interval: 450
        onTriggered: if (win._pending) win._commit(win._pending)
    }
    onRevealedChanged: retoken()
    onModeChanged: retoken()
    onShownCardChanged: { closeWord(); retoken(); }

    function reveal() {
        if (!cardUp || revealed)
            return;
        revealed = true;
        AnkiReview.play(audioFor(card, true), "all");
    }
    function replay() {
        if (!cardUp)
            return;
        if (revealed && isKiku(card) && face.wordAudio.length > 0)
            AnkiReview.play(face.wordAudio, "word");
        else
            AnkiReview.play(audioFor(card, revealed), "all");
    }
    function replaySentence() {
        if (!cardUp || !revealed)
            return;
        if (face.sentenceAudio.length > 0)
            AnkiReview.play(face.sentenceAudio, "sentence");
        else
            AnkiReview.play(audioFor(card, true), "all");
    }
    property int _lastAnswerEase: 0
    function answer(ease) {
        if (!cardUp || !revealed || AnkiReview.busy)
            return;
        _lastAnswerEase = ease;
        (ease === 1 ? againBtn : goodBtn).flash();
        cardBox.fling(ease);
        AnkiReview.answer(ease);
    }

    // ================================================================ scene
    Item {
        id: scene
        anchors.fill: parent
        focus: true

        property real t: win.active && win.entered ? 1 : 0
        Behavior on t { Fade { speed: "default" } }
        opacity: Math.min(1, t * 1.4)

        Keys.onPressed: ev => {
            const k = ev.key;
            const ctrl = ev.modifiers & Qt.ControlModifier;
            ev.accepted = true;
            // something is being typed (the browser's search, a field): only what the field leaves gets here
            if (!scene.activeFocus) {
                if (k === Qt.Key_Escape)
                    scene.forceActiveFocus();
                else if (win.mode === "browse" && ((k === Qt.Key_S && ctrl)
                         || (browser.searchFocused && (k === Qt.Key_Up || k === Qt.Key_Down))))
                    browser.handleKey(ev);
                else
                    ev.accepted = false;
                return;
            }
            if (win.previewOpen) {
                if (previewSheet.handleKey(ev))
                    return;
            }
            if (win.infoOpen || win.shortcutsOpen || win.flagPickerOpen || win.remineOpen) {
                if (k === Qt.Key_Escape) {
                    win.infoOpen = false;
                    win.shortcutsOpen = false;
                    win.flagPickerOpen = false;
                    win.remineOpen = false;
                    return;
                }
                if (k === Qt.Key_M && win.remineOpen && !ev.isAutoRepeat) {
                    win.remineOpen = false;
                    return;
                }
                if (k === Qt.Key_I && win.infoOpen && !ev.isAutoRepeat) {
                    win.infoOpen = false;
                    return;
                }
                if (k === Qt.Key_Question && win.shortcutsOpen && !ev.isAutoRepeat) {
                    win.shortcutsOpen = false;
                    return;
                }
                return;
            }
            if (win.deckMenuOpen) {
                if (deckMenu.handleKey(ev))
                    return;
            }
            if (k === Qt.Key_Question && !ev.isAutoRepeat) {
                win.shortcutsOpen = !win.shortcutsOpen;
                return;
            }
            if (win.mode === "stats") {
                if (k === Qt.Key_Escape) {
                    if (win.browseFromReview)
                        AnkiReview.show("review");
                    else
                        AnkiReview.close();
                } else if (k === Qt.Key_T && !ev.isAutoRepeat) {
                    AnkiReview.show("review");
                } else if (k === Qt.Key_B && !ev.isAutoRepeat) {
                    AnkiReview.show("browse");
                } else if (k === Qt.Key_R && !ev.isAutoRepeat) {
                    AnkiReview.loadStats();
                } else {
                    ev.accepted = false;
                }
                return;
            }
            if (win.mode === "browse") {
                if (browser.handleKey(ev))
                    return;
                if (k === Qt.Key_Escape) {
                    if (win.browseFromReview)
                        AnkiReview.show("review");
                    else
                        AnkiReview.close();
                } else if (k === Qt.Key_B && !ev.isAutoRepeat) {
                    AnkiReview.show("review");
                } else if (k === Qt.Key_T && !ev.isAutoRepeat) {
                    AnkiReview.show("stats");
                } else if (k === Qt.Key_Z && !ctrl && !ev.isAutoRepeat) {
                    AnkiReview.undo();
                } else {
                    ev.accepted = false;
                }
                return;
            }
            if (k === Qt.Key_Escape) {
                if (win.popOpen)
                    win.closeWord();
                else
                    AnkiReview.close();
                return;
            }
            // a held key would answer card after card
            if (ev.isAutoRepeat)
                return;
            switch (k) {
            case Qt.Key_Space:
            case Qt.Key_Return:
            case Qt.Key_Enter:
                if (win.revealed)
                    win.answer(3);
                else
                    win.reveal();
                break;
            case Qt.Key_0:
                if (ctrl && win.cardUp)
                    AnkiReview.flagCard(0);
                else
                    ev.accepted = false;
                break;
            case Qt.Key_1:
                if (ctrl && win.cardUp)
                    AnkiReview.flagCard(1);
                else
                    win.answer(1);
                break;
            case Qt.Key_2:
                if (ctrl && win.cardUp)
                    AnkiReview.flagCard(2);
                else
                    ev.accepted = false;
                break;
            case Qt.Key_3:
                if (ctrl && win.cardUp)
                    AnkiReview.flagCard(3);
                else
                    ev.accepted = false;
                break;
            case Qt.Key_4:
                if (ctrl && win.cardUp)
                    AnkiReview.flagCard(4);
                else
                    ev.accepted = false;
                break;
            case Qt.Key_Minus:
                if (win.cardUp)
                    AnkiReview.buryCard();
                break;
            case Qt.Key_At:
                if (win.cardUp)
                    AnkiReview.suspendCard();
                break;
            case Qt.Key_I:
                if (win.cardUp)
                    win.openCardInfo();
                break;
            case Qt.Key_M:
                if (win.cardUp && win.card)
                    win.openRemine(win.card.noteId);
                break;
            case Qt.Key_C:
                if (ctrl && win.cardUp) {
                    if (ev.modifiers & Qt.ShiftModifier)
                        win.copySentence();
                    else
                        win.copyWord();
                } else {
                    ev.accepted = false;
                }
                break;
            case Qt.Key_S:
                if (win.cardUp && !win.revealed)
                    win.sentenceShown = !win.sentenceShown;
                break;
            case Qt.Key_R:
                if (ev.modifiers & Qt.ShiftModifier)
                    win.replaySentence();
                else
                    win.replay();
                break;
            case Qt.Key_F:
                win.furigana = !win.furigana;
                break;
            case Qt.Key_Z:
                AnkiReview.undo();
                break;
            case Qt.Key_B:
                AnkiReview.show("browse");
                break;
            case Qt.Key_T:
                AnkiReview.show("stats");
                break;
            case Qt.Key_E:
                if (win.cardUp)
                    AnkiReview.browse("", win.card.noteId);
                break;
            default:
                ev.accepted = false;
            }
        }

        // the scrim: takes every click, closes nothing (Esc and the close button do)
        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(Colors.scrim, 0.62)
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onWheel: w => w.accepted = true
            }
        }

        // the dictionary card for a sentence word, above the card
        WordPopup {
            id: wordPopup

            readonly property rect a: win.popAnchor
            readonly property real roomAbove: a.y - 20
            readonly property real roomBelow: scene.height - (a.y + a.height) - 20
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

            z: 20
            lookupOnly: true
            tok: win.popTok
            ctx: null
            shown: win.popOpen
            pinned: win.popPinned
            below: flip
            width: 420
            maxCardH: Math.max(260, chosenRoom)
            maxBodyH: Math.max(120, Math.min(420, chosenRoom - 260))
            x: Math.max(12, Math.min(a.x + a.width / 2 - width / 2, scene.width - width - 12))
            y: Math.max(12, Math.min(scene.height - height - 12, flip ? a.y + a.height + 8 : a.y - height - 8))

            onHoveredChanged: {
                if (hovered)
                    closeTimer.stop();
                else if (!win.popPinned && win.popOpen)
                    closeTimer.restart();
            }
            onPinToggled: {
                if (win.popPinned)
                    win.closeWord();
                else
                    win.popPinned = true;
            }
            onKanjiOpened: win.popPinned = true
            onAltsOpened: win.popPinned = true
            onCloseRequested: win.closeWord()
        }

        // ---- the top chrome (Android 16 M3E 64 px floating pills) ----
        Row {
            id: topArea
            anchors.horizontalCenter: parent.horizontalCenter
            y: 28 + (1 - scene.t) * -24
            spacing: 12

            // 1. Mode switch pill (Review / Browse / Stats)
            Toolbar {
                elevation: 3
                ToolbarModes {
                    modes: [
                        { key: "review", text: "Review", icon: "school" },
                        { key: "browse", text: "Browse", icon: "search" },
                        { key: "stats", text: "Stats", icon: "trending_up" }
                    ]
                    current: AnkiReview.page
                    onPicked: key => AnkiReview.show(key)
                }
            }

            // 2. Deck switcher & Queue Status pill (64 px, clip + left-pinned springing width)
            Item {
                id: statusPillWrap
                width: statusPill.width
                height: 64

                Elevation {
                    anchors.fill: statusPill
                    radius: statusPill.radius
                    level: 3
                }
                Rectangle {
                    id: statusPill
                    height: 64
                    width: Math.max(0, statusW.value)
                    radius: height / 2
                    color: Colors.surface_container
                    clip: true

                    SpringValue {
                        id: statusW
                        target: statusRow.implicitWidth + 16
                        stiffness: 500
                        ratio: 0.85
                        epsilon: 0.1
                        Component.onCompleted: value = target
                    }

                    Row {
                        id: statusRow
                        x: 8
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12

                        // Clickable deck switcher trigger
                        Clickable {
                            id: deckBtn
                            anchors.verticalCenter: parent.verticalCenter
                            implicitHeight: 48
                            implicitWidth: deckBtnRow.implicitWidth + 24
                            restRadius: height / 2
                            pressedRadius: Motion.shapeMedium
                            color: win.deckMenuOpen ? Colors.secondary_container : "transparent"
                            contentColor: win.deckMenuOpen ? Colors.on_secondary_container : Colors.on_surface
                            onClicked: {
                                if (!win.deckMenuOpen)
                                    AnkiReview.loadDecks();
                                win.deckMenuOpen = !win.deckMenuOpen;
                            }

                            Tooltip {
                                text: "Switch deck"
                                hovered: deckBtn.hovered && !win.deckMenuOpen
                                below: true
                            }

                            Row {
                                id: deckBtnRow
                                anchors.centerIn: parent
                                spacing: 8
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "style"
                                    size: 20
                                    color: win.deckMenuOpen ? Colors.on_secondary_container : Colors.primary
                                    fadeColor: false
                                }
                                SwapText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "titleSmall"
                                    emphasized: true
                                    jp: true
                                    color: deckBtn.contentColor
                                    value: AnkiReview.deck !== "" ? AnkiReview.deck : "Anki"
                                }
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "expand_more"
                                    size: 18
                                    color: deckBtn.contentColor
                                    fadeColor: false
                                    rotation: chevRot.value
                                    SpringValue {
                                        id: chevRot
                                        target: win.deckMenuOpen ? 180 : 0
                                        stiffness: 500
                                        ratio: 0.8
                                        Component.onCompleted: value = target
                                    }
                                }
                            }
                        }

                        // New / Learning / Due connected counts; active card's queue is lit
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            CountSeg {
                                position: "first"
                                value: AnkiReview.counts.new
                                label: "new"
                                accent: Colors.primary
                                container: Colors.primary_container
                                textOnContainer: Colors.on_primary_container
                                current: win.cardUp && win.card.queue === "new"
                            }
                            CountSeg {
                                position: "middle"
                                value: AnkiReview.counts.learn
                                label: "learning"
                                accent: Colors.error
                                container: Colors.error_container
                                textOnContainer: Colors.on_error_container
                                current: win.cardUp && win.card.queue === "learn"
                            }
                            CountSeg {
                                position: "last"
                                value: AnkiReview.counts.review
                                label: "due"
                                accent: Colors.tertiary
                                container: Colors.tertiary_container
                                textOnContainer: Colors.on_tertiary_container
                                current: win.cardUp && win.card.queue === "review"
                            }
                        }

                        // Session progress ring + answered count (trailing pad inside Row)
                        Row {
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            Item {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 32
                                height: 32
                                WavyRing {
                                    anchors.fill: parent
                                    value: win.progress
                                    thickness: 4
                                    amplitude: 1.5
                                    waves: 8
                                    gap: 18
                                    waving: AnkiReview.busy
                                    idleDrift: 0.6
                                }
                            }
                            RollingDigits {
                                anchors.verticalCenter: parent.verticalCenter
                                text: String(AnkiReview.answered)
                                role: "titleMedium"
                                preset: "clock"
                                color: Colors.on_surface_variant
                            }
                            Item { width: 4; height: 1 }
                        }
                    }
                }
            }
        }

        // Click-outside dismiss scrim for the Deck Switcher popover
        MouseArea {
            anchors.fill: parent
            z: 24
            visible: win.deckMenuOpen
            enabled: win.deckMenuOpen
            acceptedButtons: Qt.AllButtons
            onClicked: win.deckMenuOpen = false
        }

        // Deck Switcher popover anchored under the status pill
        AnkiDeckMenu {
            id: deckMenu
            z: 25
            open: win.deckMenuOpen
            x: Math.max(16, Math.min(topArea.x + statusPillWrap.x, scene.width - width - 16))
            y: topArea.y + topArea.height + 10
            onPicked: name => AnkiReview.setDeck(name)
            onCloseRequested: win.deckMenuOpen = false
        }

        // an op that failed (shown under the toolbar until the next one works)
        Collapse {
            id: errorLine
            anchors.top: topArea.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            frameSpring: true
            open: AnkiReview.error !== "" && win.mode !== "off"
            gap: 12
            Rectangle {
                implicitWidth: errText.implicitWidth + 32
                implicitHeight: 32
                radius: height / 2
                color: Colors.error_container
                StyledText {
                    id: errText
                    anchors.centerIn: parent
                    role: "labelLarge"
                    text: AnkiReview.error
                    color: Colors.on_error_container
                }
            }
        }

        // ---- the card ----
        Item {
            id: stage
            anchors.top: topArea.bottom
            anchors.bottom: answerArea.top
            anchors.topMargin: 24
            anchors.bottomMargin: 24
            anchors.left: parent.left
            anchors.right: parent.right

            Item {
                id: cardBox
                anchors.centerIn: parent
                width: Math.min(880, parent.width - 160)
                height: Math.min(parent.height, face.implicitHeight)
                opacity: win.cardUp ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade { speed: "default" } }
                scale: cardScale.value
                transform: Translate { x: cardX.value }

                property color flingTint: "transparent"

                function fling(ease) {
                    flingTint = ease === 3 ? Colors.primary_container : Colors.error_container;
                    flingFlash.jump(1);
                    flingFlash.target = 0;
                    cardX.target = ease === 3 ? 44 : -44;
                }

                SpringValue {
                    id: cardX
                    target: 0
                    stiffness: 420
                    ratio: 0.78
                    epsilon: 0.1
                }
                SpringValue {
                    id: flingFlash
                    target: 0
                    stiffness: 260
                    ratio: 0.9
                    epsilon: 0.005
                }
                SpringValue {
                    id: cardScale
                    target: win.cardUp ? 1 : 0.94
                    stiffness: 380
                    ratio: 0.8
                    epsilon: 0.001
                }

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

                // Rounded clipping mask so full-bleed top cinema banner and scrolled content stay inside 28 px corners
                Item {
                    anchors.fill: parent
                    layer.enabled: cardBox.visible
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: cardMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }

                    // a long back scrolls inside the card
                    Flickable {
                        id: flick
                        anchors.fill: parent
                        contentWidth: width
                        contentHeight: face.implicitHeight
                        interactive: contentHeight > height
                        onContentYChanged: win.closeWord()
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true
                        AnkiCardFace {
                            id: face
                            width: flick.width
                            card: win.shownCard
                            revealed: win.revealed
                            sentenceShown: win.sentenceShown
                            furigana: win.furigana
                            live: win.active
                            audioPlaying: AnkiReview.audioPlaying
                            audioKind: AnkiReview.audioKind
                            lookup: win.toks.length > 0
                            sentenceWords: win.toks
                            litWord: win.litWord
                            onWordEntered: (e, seg) => win.wordEnter(e, seg)
                            onWordLeft: e => win.wordLeave(e)
                            onWordTapped: (e, seg) => win.wordTap(e, seg)
                            onToggleSentence: win.sentenceShown = !win.sentenceShown
                            onPlayAudio: (paths, kind) => AnkiReview.play(paths, kind)
                        }
                    }

                    // Subtle flat tonal flash on Good / Again answer (no gradient)
                    Rectangle {
                        anchors.fill: parent
                        color: cardBox.flingTint
                        opacity: flingFlash.value * 0.24
                        visible: flingFlash.value > 0.01
                    }
                }
                Rectangle {
                    id: cardMask
                    anchors.fill: parent
                    radius: Motion.shapeExtraLarge
                    visible: false
                    layer.enabled: true
                }
                Connections {
                    target: win
                    function onCardIdChanged() {
                        flick.contentY = 0;
                        if (win._lastAnswerEase !== 0) {
                            cardX.jump(win._lastAnswerEase === 3 ? -18 : 18);
                            win._lastAnswerEase = 0;
                        }
                        cardX.target = 0;
                    }
                }
            }

            // ---- everything that is not a card ----
            EmptyState {
                shown: win.mode === "loading"
                LoadingIndicator {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 48
                    height: 48
                    contained: true
                }
            }
            EmptyState {
                shown: win.mode === "waiting"
                icon: "hourglass_bottom"
                title: AnkiReview.waitReason === "desktop" ? "Anki is open"
                    : AnkiReview.waitReason === "port" ? "Port 8765 is taken" : "The collection is locked"
                body: AnkiReview.waitReason === "port" ? "Something else is serving AnkiConnect. Reviews open here once it stops."
                    : "Close Anki desktop and the review opens here."
            }
            EmptyState {
                shown: win.mode === "off"
                icon: "cloud_off"
                title: "The Anki worker is off"
                body: "QS_ANKI_WORKER=0 is set. Start the shell without it to review here."
            }
            EmptyState {
                shown: win.mode === "done"
                hero: true
                icon: "done"
                title: "All done for now"
                body: AnkiReview.answered > 0
                    ? "Great session — your queue is clear."
                    : "Nothing due in this deck right now."
                secondaryActionText: AnkiReview.congrats && (AnkiReview.congrats.haveUserBuried || AnkiReview.congrats.haveSchedBuried)
                    ? "Unbury cards" : ""
                secondaryActionIcon: "visibility"
                onSecondaryAction: AnkiReview.unburyDeck("all")
                actionText: "Close"
                onAction: AnkiReview.close()

                middle: Column {
                    width: parent.width
                    spacing: 12

                    // Connected M3E session stat tiles (Reviewed · Retention · Pace)
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 4
                        visible: AnkiReview.answered > 0

                        readonly property bool hasRet: AnkiReview.accuracy >= 0
                        readonly property bool hasPace: AnkiReview.pacePerMin > 0

                        Rectangle {
                            width: 136
                            height: 74
                            color: Colors.surface_container_high
                            topLeftRadius: Motion.shapeLarge
                            bottomLeftRadius: Motion.shapeLarge
                            topRightRadius: (parent.hasRet || parent.hasPace) ? Motion.shapeExtraSmall : Motion.shapeLarge
                            bottomRightRadius: topRightRadius
                            Column {
                                anchors.centerIn: parent
                                spacing: 2
                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    role: "headlineSmall"
                                    emphasized: true
                                    preset: "hero"
                                    text: AnkiReview.answered
                                    color: Colors.on_surface
                                }
                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    role: "labelMedium"
                                    text: AnkiReview.answered === 1 ? "Card" : "Reviewed"
                                    color: Colors.on_surface_variant
                                }
                            }
                        }

                        Rectangle {
                            visible: parent.hasRet
                            width: 136
                            height: 74
                            color: Colors.surface_container_high
                            topLeftRadius: Motion.shapeExtraSmall
                            bottomLeftRadius: Motion.shapeExtraSmall
                            topRightRadius: parent.hasPace ? Motion.shapeExtraSmall : Motion.shapeLarge
                            bottomRightRadius: topRightRadius
                            Column {
                                anchors.centerIn: parent
                                spacing: 2
                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    role: "headlineSmall"
                                    emphasized: true
                                    preset: "hero"
                                    text: AnkiReview.accuracy + "%"
                                    color: AnkiReview.accuracy >= 80 ? Colors.primary : Colors.on_surface
                                }
                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    role: "labelMedium"
                                    text: "Retention"
                                    color: Colors.on_surface_variant
                                }
                            }
                        }

                        Rectangle {
                            visible: parent.hasPace
                            width: 136
                            height: 74
                            color: Colors.surface_container_high
                            topLeftRadius: Motion.shapeExtraSmall
                            bottomLeftRadius: Motion.shapeExtraSmall
                            topRightRadius: Motion.shapeLarge
                            bottomRightRadius: Motion.shapeLarge
                            Column {
                                anchors.centerIn: parent
                                spacing: 2
                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    role: "headlineSmall"
                                    emphasized: true
                                    preset: "hero"
                                    text: AnkiReview.pacePerMin + "/m"
                                    color: Colors.on_surface
                                }
                                StyledText {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    role: "labelMedium"
                                    text: "Pace"
                                    color: Colors.on_surface_variant
                                }
                            }
                        }
                    }

                    // Live learning-step countdown pill
                    Rectangle {
                        readonly property var c: AnkiReview.congrats
                        visible: !!c && c.learnRemaining > 0
                        anchors.horizontalCenter: parent.horizontalCenter
                        height: 36
                        width: learnRow.implicitWidth + 28
                        radius: Motion.shapeFull
                        color: Colors.tertiary_container

                        Row {
                            id: learnRow
                            anchors.centerIn: parent
                            spacing: 8
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: "schedule"
                                size: 18
                                color: Colors.on_tertiary_container
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "labelLarge"
                                emphasized: true
                                color: Colors.on_tertiary_container
                                text: {
                                    const c = AnkiReview.congrats;
                                    if (!c || c.learnRemaining <= 0)
                                        return "";
                                    const secs = AnkiReview.nextLearnAt > 0
                                        ? Math.max(0, Math.round((AnkiReview.nextLearnAt - win.now) / 1000))
                                        : c.secsUntilNextLearn;
                                    const min = Math.ceil(secs / 60);
                                    const when = secs < 60 ? secs + " s" : min >= 60 ? Math.round(min / 60) + " h" : min + " min";
                                    return c.learnRemaining + " learning " + (c.learnRemaining === 1 ? "card" : "cards") + " due in " + when;
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---- the browser ----
        // Appear only brings it in; this layer takes it out (fade + shrink, like the card) when Review comes back
        Item {
            id: browserLayer
            anchors.top: topArea.bottom
            anchors.topMargin: 24
            anchors.bottom: answerArea.top
            anchors.bottomMargin: 20
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(1440, parent.width - 160)
            opacity: browser.shown ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
            scale: browserScale.value
            SpringValue {
                id: browserScale
                target: browser.shown ? 1 : 0.96
                stiffness: 380
                ratio: 0.8
                epsilon: 0.001
            }

            AnkiBrowser {
                id: browser
                anchors.fill: parent
                shown: win.mode === "browse"
                Appear { shown: browser.shown; lift: 16; from: 0.96; frameSpring: true }
                onFocusBack: scene.forceActiveFocus()
                onRemineNote: nid => win.openRemine(nid)
                onPreviewCard: cid => win.openPreview(cid)
            }
        }

        // ---- the stats screen ----
        Item {
            id: statsLayer
            anchors.top: topArea.bottom
            anchors.topMargin: 24
            anchors.bottom: answerArea.top
            anchors.bottomMargin: 20
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(1160, parent.width - 120)
            opacity: statsPage.shown ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade { speed: "default" } }
            scale: statsScale.value
            SpringValue {
                id: statsScale
                target: statsPage.shown ? 1 : 0.96
                stiffness: 380
                ratio: 0.8
                epsilon: 0.001
            }

            AnkiStats {
                id: statsPage
                anchors.fill: parent
                shown: win.mode === "stats"
                Appear { shown: statsPage.shown; lift: 16; from: 0.96; frameSpring: true }
            }
        }

        // ---- the bottom dock (Answer pair + Companion 64 px icon-only action Toolbar) ----
        Row {
            id: answerArea
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 32 + (1 - scene.t) * -24
            spacing: 12

            // 1. Answer control (Show answer -> Again / Good), folds out when not reviewing a card
            Collapse {
                anchors.verticalCenter: parent.verticalCenter
                horizontal: true
                frameSpring: true
                open: win.cardUp

                Item {
                    implicitWidth: Math.max(showBtn.width, answers.width)
                    implicitHeight: 64

                    // 0 Show answer, 1 Again / Good
                    SpringValue {
                        id: swap
                        target: win.revealed ? 1 : 0
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.002
                    }
                    ConnectedButton {
                        id: showBtn
                        anchors.centerIn: parent
                        position: "only"
                        tone: "primary"
                        implicitHeight: 64
                        text: "Show answer"
                        key: "Space"
                        enabled: !win.revealed
                        opacity: win.revealed ? 0 : 1
                        scale: 1 - 0.15 * swap.value
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                        onClicked: win.reveal()
                    }
                    Row {
                        id: answers
                        anchors.centerIn: parent
                        spacing: 2
                        enabled: win.revealed
                        opacity: win.revealed ? 1 : 0
                        scale: 0.85 + 0.15 * swap.value
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                        AnswerButton {
                            id: againBtn
                            position: "first"
                            danger: true
                            label: "Again"
                            interval: win.cardUp ? win.card.next.again : ""
                            key: "1"
                            onClicked: win.answer(1)
                        }
                        AnswerButton {
                            id: goodBtn
                            position: "last"
                            primary: true
                            label: "Good"
                            interval: win.cardUp ? win.card.next.good : ""
                            key: "Space"
                            onClicked: win.answer(3)
                        }
                    }
                }
            }

            // 2. Companion 64 px icon-only M3E action Toolbar (with Tooltips + KeyCaps)
            Toolbar {
                id: actionBar
                anchors.verticalCenter: parent.verticalCenter
                elevation: 3

                // Review-only actions
                Collapse {
                    anchors.verticalCenter: parent.verticalCenter
                    horizontal: true
                    frameSpring: true
                    open: win.cardUp
                    Row {
                        spacing: 4
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "flag"
                            size: "s"
                            style: win.flagPickerOpen || (win.card && win.card.flag > 0) ? "tonal" : "standard"
                            onClicked: win.flagPickerOpen = !win.flagPickerOpen
                            Tooltip { text: "Flag card"; keys: "Ctrl+1..4" }
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "visibility_off"
                            size: "s"
                            enabled: !AnkiReview.busy
                            onClicked: AnkiReview.buryCard()
                            Tooltip { text: "Bury card"; keys: "-" }
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "pause_circle"
                            size: "s"
                            enabled: !AnkiReview.busy
                            onClicked: AnkiReview.suspendCard()
                            Tooltip { text: "Suspend card"; keys: "@" }
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "translate"
                            size: "s"
                            style: win.furigana ? "tonal" : "standard"
                            onClicked: win.furigana = !win.furigana
                            Tooltip { text: "Toggle furigana"; keys: "F" }
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "content_copy"
                            size: "s"
                            onClicked: win.copyWord()
                            Tooltip { text: "Copy word"; keys: "Ctrl+C" }
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "edit"
                            size: "s"
                            onClicked: if (win.card) AnkiReview.browse("", win.card.noteId)
                            Tooltip { text: "Edit note"; keys: "E" }
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "movie_edit"
                            size: "s"
                            style: win.remineOpen ? "tonal" : "standard"
                            onClicked: if (win.card) win.openRemine(win.card.noteId)
                            Tooltip { text: "Remine card"; keys: "M" }
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            icon: "info"
                            size: "s"
                            style: win.infoOpen ? "tonal" : "standard"
                            onClicked: win.openCardInfo()
                            Tooltip { text: "Card info"; keys: "I" }
                        }
                        Item { width: 8; height: 1 }
                    }
                }

                // Global actions
                Collapse {
                    anchors.verticalCenter: parent.verticalCenter
                    horizontal: true
                    frameSpring: true
                    open: AnkiReview.undoLabel !== ""
                    IconButton {
                        icon: "undo"
                        size: "s"
                        onClicked: AnkiReview.undo()
                        Tooltip {
                            text: AnkiReview.undoLabel !== "" ? "Undo " + AnkiReview.undoLabel : "Undo"
                            keys: "Z"
                        }
                    }
                }
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "keyboard"
                    size: "s"
                    style: win.shortcutsOpen ? "tonal" : "standard"
                    onClicked: win.shortcutsOpen = !win.shortcutsOpen
                    Tooltip { text: "Shortcuts"; keys: "?" }
                }
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "open_in_new"
                    size: "s"
                    enabled: AnkiReview.ready
                    onClicked: AnkiReview.handover()
                    Tooltip { text: "Open Anki Desktop" }
                }
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "close"
                    size: "s"
                    onClicked: AnkiReview.close()
                    Tooltip { text: "Close"; keys: "Esc" }
                }
            }
        }

        // Inline 4-color Flag picker pill floating above the action bar
        Item {
            id: flagPicker
            z: 28
            anchors.bottom: answerArea.top
            anchors.bottomMargin: 12
            x: Math.max(16, Math.min(answerArea.x + actionBar.x, scene.width - width - 16))
            width: flagRow.implicitWidth + 16
            height: 48
            visible: flagAnim.value > 0.01
            opacity: Math.min(1, flagAnim.value * 1.4)
            scale: 0.92 + 0.08 * flagAnim.value
            SpringValue {
                id: flagAnim
                target: win.flagPickerOpen && win.cardUp ? 1 : 0
                stiffness: 520
                ratio: 0.8
                epsilon: 0.002
                Component.onCompleted: value = target
            }

            Elevation { anchors.fill: flagPill; radius: flagPill.radius; level: 3 }
            Rectangle {
                id: flagPill
                anchors.fill: parent
                radius: height / 2
                color: Colors.surface_container_high
                clip: true

                Row {
                    id: flagRow
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 6

                    Repeater {
                        model: [
                            { n: 1, bg: Colors.error_container, fg: Colors.on_error_container, tip: "Red flag" },
                            { n: 2, bg: Colors.tertiary_container, fg: Colors.on_tertiary_container, tip: "Warm flag" },
                            { n: 3, bg: Colors.primary_container, fg: Colors.on_primary_container, tip: "Primary flag" },
                            { n: 4, bg: Colors.secondary_container, fg: Colors.on_secondary_container, tip: "Secondary flag" }
                        ]
                        Clickable {
                            id: fbtn
                            required property var modelData
                            readonly property bool active: win.card && win.card.flag === modelData.n
                            implicitWidth: 34
                            implicitHeight: 34
                            restRadius: height / 2
                            pressedRadius: Motion.shapeSmall
                            color: modelData.bg
                            contentColor: modelData.fg
                            onClicked: {
                                AnkiReview.flagCard(fbtn.active ? 0 : modelData.n);
                                win.flagPickerOpen = false;
                            }
                            Icon {
                                anchors.centerIn: parent
                                name: fbtn.active ? "check" : "flag"
                                size: 17
                                color: fbtn.contentColor
                                fadeColor: false
                            }
                            Tooltip { text: fbtn.modelData.tip; keys: "Ctrl+" + fbtn.modelData.n }
                        }
                    }

                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "close"
                        size: "xs"
                        onClicked: {
                            AnkiReview.flagCard(0);
                            win.flagPickerOpen = false;
                        }
                        Tooltip { text: "Clear flag"; keys: "Ctrl+0" }
                    }
                }
            }
        }

        // Transient in-overlay Action Toast pill (inverse_surface, above bottom dock)
        Item {
            id: actionToast
            z: 27
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: answerArea.top
            anchors.bottomMargin: win.flagPickerOpen ? 70 : 14
            width: Math.max(0, toastW.value)
            height: 40
            visible: toastAnim.value > 0.01
            opacity: Math.min(1, toastAnim.value * 1.4)
            transform: Translate { y: (1 - toastAnim.value) * 10 }

            SpringValue {
                id: toastAnim
                target: AnkiReview.toastMessage !== "" ? 1 : 0
                stiffness: 520
                ratio: 0.85
                epsilon: 0.002
                Component.onCompleted: value = target
            }
            SpringValue {
                id: toastW
                target: toastText.implicitWidth + 40
                stiffness: 520
                ratio: 0.85
                epsilon: 0.1
                Component.onCompleted: value = target
            }

            Elevation { anchors.fill: toastPill; radius: toastPill.radius; level: 3 }
            Rectangle {
                id: toastPill
                anchors.fill: parent
                radius: height / 2
                color: Colors.inverse_surface
                clip: true

                StyledText {
                    id: toastText
                    x: 20
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelLarge"
                    emphasized: true
                    text: AnkiReview.toastMessage
                    color: Colors.inverse_on_surface
                    fadeColor: false
                }
            }
        }

        // Click-outside dismiss scrim for modal sheets (Card Info / Shortcuts / Remine / Preview)
        MouseArea {
            anchors.fill: parent
            z: 29
            visible: win.infoOpen || win.shortcutsOpen || win.remineOpen || win.previewOpen
            enabled: win.infoOpen || win.shortcutsOpen || win.remineOpen || win.previewOpen
            acceptedButtons: Qt.AllButtons
            onClicked: {
                win.infoOpen = false;
                win.shortcutsOpen = false;
                win.remineOpen = false;
                win.closePreview();
            }
        }

        AnkiCardPreview {
            id: previewSheet
            z: 30
            anchors.centerIn: parent
            open: win.previewOpen
            card: win.previewCardData
            loading: win.previewLoading
            index: browser.current
            total: browser.total
            canPrev: browser.canPrevPreview
            canNext: browser.canNextPreview
            revealed: win.previewRevealed
            sentenceShown: win.previewSentenceShown
            furigana: win.furigana
            live: win.active
            onRevealedChanged: win.previewRevealed = revealed
            onSentenceShownChanged: win.previewSentenceShown = sentenceShown
            onFuriganaChanged: win.furigana = furigana
            onStepRequested: delta => win.stepPreview(delta)
            onCloseRequested: win.closePreview()
        }

        AnkiCardInfo {
            z: 30
            anchors.centerIn: parent
            open: win.infoOpen
            info: win.cardInfoData
            loading: win.infoLoading
            onCloseRequested: win.infoOpen = false
        }

        AnkiRemineSheet {
            z: 30
            anchors.centerIn: parent
            open: win.remineOpen
            noteId: win.remineNoteId
            onCloseRequested: win.remineOpen = false
        }

        AnkiShortcuts {
            z: 30
            anchors.centerIn: parent
            open: win.shortcutsOpen
            onCloseRequested: win.shortcutsOpen = false
        }
    }

    // ---- parts ----

    // one count in the toolbar's connected group; the lit one rounds fully and takes its colour's container
    component CountSeg: Rectangle {
        id: cs
        property int value
        property string label
        property string position: "middle"
        property color accent
        property color container
        property color textOnContainer
        property bool current: false

        readonly property real _outer: height / 2
        readonly property real _inner: innerR.value
        SpringValue {
            id: innerR
            target: cs.current ? cs.height / 2 : Motion.shapeSmall
            stiffness: 800
            ratio: 0.6
            epsilon: 0.05
        }
        implicitHeight: 40
        implicitWidth: Math.max(0, segW.value)
        SpringValue {
            id: segW
            target: segRow.implicitWidth + 28
            stiffness: 800
            ratio: 0.6
            epsilon: 0.1
        }
        topLeftRadius: position === "first" ? _outer : _inner
        bottomLeftRadius: position === "first" ? _outer : _inner
        topRightRadius: position === "last" ? _outer : _inner
        bottomRightRadius: position === "last" ? _outer : _inner
        color: current ? container : Colors.secondary_container
        Behavior on color { ColorFade {} }

        Row {
            id: segRow
            anchors.centerIn: parent
            spacing: 6
            RollingDigits {
                anchors.verticalCenter: parent.verticalCenter
                text: String(cs.value)
                role: "titleMedium"
                preset: "clock"
                color: cs.current ? cs.textOnContainer : cs.accent
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                role: "labelLarge"
                text: cs.label
                color: cs.current ? cs.textOnContainer : Colors.on_surface_variant
            }
        }
    }

    // Again / Good: one segment of a connected pair with the next interval under the label and the key beside it
    component AnswerButton: Clickable {
        id: ab
        property string label
        property string interval
        property string key
        property string position: "first"
        property bool primary: false
        property bool danger: false

        // a short press-in when the key answers (the pointer gets the pressed shape on its own)
        SpringValue {
            id: kick
            target: 1
            stiffness: 800
            ratio: 0.6
            epsilon: 0.001
        }
        function flash() {
            kick.jump(0.93);
            kick.target = 1;
        }
        scale: kick.value

        readonly property real _outer: height / 2
        readonly property real _inner: abInner.value
        SpringValue {
            id: abInner
            target: ab.pressed ? Motion.shapeExtraSmall : Motion.shapeSmall
            stiffness: 800
            ratio: 0.6
            epsilon: 0.05
        }
        implicitHeight: 64
        implicitWidth: Math.max(176, abRow.implicitWidth + 48)
        restRadius: _outer
        pressedRadius: _outer
        topLeftRadius: position === "first" ? _outer : _inner
        bottomLeftRadius: position === "first" ? _outer : _inner
        topRightRadius: position === "last" ? _outer : _inner
        bottomRightRadius: position === "last" ? _outer : _inner
        color: primary ? Colors.primary : danger ? Colors.error_container : Colors.secondary_container
        contentColor: primary ? Colors.on_primary : danger ? Colors.on_error_container : Colors.on_secondary_container

        Row {
            id: abRow
            anchors.centerIn: parent
            spacing: 14
            Column {
                anchors.verticalCenter: parent.verticalCenter
                StyledText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    role: "titleMedium"
                    emphasized: true
                    text: ab.label
                    color: ab.contentColor
                    fadeColor: false
                }
                SwapText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    role: "labelMedium"
                    value: ab.interval
                    color: Qt.alpha(ab.contentColor, 0.8)
                    fadeColor: false
                }
            }
            KeyCap {
                anchors.verticalCenter: parent.verticalCenter
                text: ab.key
                tint: ab.contentColor
            }
        }
    }

    // a centred message in place of the card (loading, waiting, done...), springing in when its turn comes
    component EmptyState: Item {
        id: es
        property bool shown: false
        property bool hero: false
        property string icon
        property string title
        property string body
        property string actionText
        property string secondaryActionText
        property string secondaryActionIcon
        signal action()
        signal secondaryAction()
        default property alias extra: extraBox.data
        property alias middle: middleBox.data

        anchors.centerIn: parent
        width: Math.min(560, parent.width - 80)
        height: esCol.implicitHeight + 80
        opacity: shown ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { Fade { speed: "default" } }

        // the same surface as the card, so the message reads on any wallpaper
        Item {
            anchors.fill: parent
            Appear { shown: es.shown; lift: 12; from: 0.94; frameSpring: true }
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
        }

        Column {
            id: esCol
            x: 40
            y: 40
            width: parent.width - 80
            spacing: 16
            Appear { shown: es.shown; lift: 12; frameSpring: true }

            Item {
                id: extraBox
                width: parent.width
                height: childrenRect.height
                visible: children.length > 0
            }
            // the done screen's hero is an expressive shape; the rest get a calm circle
            ShapeBadge {
                visible: es.icon !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                width: es.hero ? 112 : 72
                height: width
                shapeRest: es.hero ? "flower" : "circle"
                shapeActive: es.hero ? "flower" : "circle"
                calmRest: !es.hero
                color: es.hero ? Colors.primary_container : Colors.surface_container_highest
                Icon {
                    anchors.centerIn: parent
                    name: es.icon
                    size: es.hero ? 48 : 32
                    color: es.hero ? Colors.on_primary_container : Colors.on_surface_variant
                }
            }
            StyledText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                visible: es.title !== ""
                role: es.hero ? "headlineMedium" : "titleLarge"
                emphasized: true
                text: es.title
            }
            StyledText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                visible: es.body !== ""
                role: "bodyLarge"
                text: es.body
                color: Colors.on_surface_variant
            }
            Item {
                id: middleBox
                width: parent.width
                height: childrenRect.height
                visible: children.length > 0
            }
            Item {
                visible: es.actionText !== "" || es.secondaryActionText !== ""
                width: parent.width
                height: actRow.implicitHeight + 8
                Row {
                    id: actRow
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    spacing: 12
                    Button {
                        visible: es.secondaryActionText !== ""
                        size: "m"
                        style: "tonal"
                        icon: es.secondaryActionIcon
                        text: es.secondaryActionText
                        onClicked: es.secondaryAction()
                    }
                    Button {
                        visible: es.actionText !== ""
                        size: "m"
                        style: "filled"
                        text: es.actionText
                        onClicked: es.action()
                    }
                }
            }
        }
    }
}
