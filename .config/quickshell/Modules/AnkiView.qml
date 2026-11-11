pragma ComponentBehavior: Bound
import QtQuick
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
    property real cardId: 0

    // what the middle shows: off | waiting | loading | browse | card | done
    readonly property string mode: !AnkiReview.enabled ? "off"
        : AnkiReview.status === "waiting" ? "waiting"
        : AnkiReview.page === "browse" ? "browse"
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
    // the browser was opened from the review (B, E, the toolbar): Esc goes back there instead of closing
    property bool browseFromReview: false
    Connections {
        target: AnkiReview
        function onPageChanged() { win.browseFromReview = AnkiReview.page === "browse" && win.active; }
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

    function reveal() {
        if (!cardUp || revealed)
            return;
        revealed = true;
        AnkiReview.play(audioFor(card, true));
    }
    function replay() {
        if (cardUp)
            AnkiReview.play(audioFor(card, revealed));
    }
    function answer(ease) {
        if (!cardUp || !revealed || AnkiReview.busy)
            return;
        (ease === 1 ? againBtn : goodBtn).flash();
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
                } else if (k === Qt.Key_Z && !ctrl && !ev.isAutoRepeat) {
                    AnkiReview.undo();
                } else {
                    ev.accepted = false;
                }
                return;
            }
            if (k === Qt.Key_Escape) {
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
            case Qt.Key_1:
                win.answer(1);
                break;
            case Qt.Key_S:
                if (win.cardUp && !win.revealed)
                    win.sentenceShown = !win.sentenceShown;
                break;
            case Qt.Key_R:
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

        // ---- the toolbar ----
        Item {
            id: topArea
            anchors.horizontalCenter: parent.horizontalCenter
            y: 28 + (1 - scene.t) * -24
            width: toolbar.width
            height: toolbar.height

            Elevation {
                anchors.fill: toolbar
                radius: toolbar.radius
                level: 3
            }
            Rectangle {
                id: toolbar
                height: 56
                width: Math.max(0, barW.value)
                SpringValue {
                    id: barW
                    target: tools.implicitWidth + 8 + 8
                    stiffness: 800
                    ratio: 0.6
                    epsilon: 0.1
                }
                radius: height / 2
                color: Colors.surface_container_high

                Row {
                    id: tools
                    x: 8
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 0

                    // review or browse
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        ConnectedButton {
                            position: "first"
                            implicitHeight: 40
                            icon: "school"
                            text: "Review"
                            selected: AnkiReview.page === "review"
                            onClicked: AnkiReview.show("review")
                        }
                        ConnectedButton {
                            position: "last"
                            implicitHeight: 40
                            icon: "search"
                            text: "Browse"
                            key: "B"
                            selected: AnkiReview.page === "browse"
                            onClicked: AnkiReview.show("browse")
                        }
                    }
                    Item { width: 16; height: 1 }

                    // the deck
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "style"
                            size: 20
                            color: Colors.primary
                        }
                        SwapText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleSmall"
                            emphasized: true
                            jp: true
                            value: AnkiReview.deck !== "" ? AnkiReview.deck : "Anki"
                        }
                    }
                    Item { width: 16; height: 1 }

                    // new / learning / due, connected; the queue the card came from is lit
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
                    Item { width: 16; height: 1 }

                    // this session: a ring and the number answered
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
                    Item { width: 8; height: 1 }
                    RollingDigits {
                        anchors.verticalCenter: parent.verticalCenter
                        text: String(AnkiReview.answered)
                        role: "titleMedium"
                        color: Colors.on_surface_variant
                    }
                    Item { width: 16; height: 1 }

                    Collapse {
                        anchors.verticalCenter: parent.verticalCenter
                        horizontal: true
                        frameSpring: true
                        open: AnkiReview.undoLabel !== ""
                        ConnectedButton {
                            position: "only"
                            implicitHeight: 40
                            icon: "undo"
                            text: "Undo"
                            key: "Z"
                            onClicked: AnkiReview.undo()
                        }
                    }
                    Item { width: 4; height: 1 }
                    // lend the collection to Anki desktop (add-on and notetype updates, deck options); it comes
                    // back on its own when desktop closes
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "open_in_new"
                        size: "s"
                        enabled: AnkiReview.ready
                        onClicked: AnkiReview.handover()
                    }
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "close"
                        size: "s"
                        onClicked: AnkiReview.close()
                    }
                }
            }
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
                readonly property real pad: 40
                anchors.centerIn: parent
                width: Math.min(880, parent.width - 160)
                height: Math.min(parent.height, face.implicitHeight + pad * 2)
                opacity: win.cardUp ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade { speed: "default" } }
                scale: cardScale.value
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
                // a long back scrolls inside the card
                Flickable {
                    id: flick
                    anchors.fill: parent
                    anchors.margins: cardBox.pad
                    contentWidth: width
                    contentHeight: face.implicitHeight
                    interactive: contentHeight > height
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
                        onToggleSentence: win.sentenceShown = !win.sentenceShown
                        onPlayAudio: paths => AnkiReview.play(paths)
                    }
                }
                Connections {
                    target: win
                    function onCardIdChanged() { flick.contentY = 0; }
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
                body: {
                    const c = AnkiReview.congrats;
                    if (!c)
                        return "";
                    const parts = [];
                    if (AnkiReview.answered > 0)
                        parts.push(AnkiReview.answered + (AnkiReview.answered === 1 ? " card" : " cards") + " this session.");
                    if (c.learnRemaining > 0) {
                        const secs = AnkiReview.nextLearnAt > 0 ? Math.max(0, Math.round((AnkiReview.nextLearnAt - win.now) / 1000))
                            : c.secsUntilNextLearn;
                        const min = Math.ceil(secs / 60);
                        parts.push(c.learnRemaining + " learning " + (c.learnRemaining === 1 ? "card comes" : "cards come")
                            + " back in " + (secs < 60 ? secs + " s" : min >= 60 ? Math.round(min / 60) + " h" : min + " min") + ".");
                    }
                    return parts.join(" ");
                }
                actionText: "Close"
                onAction: AnkiReview.close()
            }
        }

        // ---- the browser ----
        // Appear only brings it in; this layer takes it out (fade + shrink, like the card) when Review comes back
        Item {
            id: browserLayer
            anchors.top: topArea.bottom
            anchors.topMargin: 24
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 40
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
                visible: opacity > 0.01
                Appear { shown: browser.shown; lift: 16; from: 0.96; frameSpring: true }
                onFocusBack: scene.forceActiveFocus()
            }
        }

        // ---- the answer bar ----
        Item {
            id: answerArea
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 40 + (1 - scene.t) * -24
            width: Math.max(showBtn.width, answers.width)
            height: 64
            opacity: win.cardUp ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }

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
        color: current ? container : Colors.surface_container_highest
        Behavior on color { ColorFade {} }

        Row {
            id: segRow
            anchors.centerIn: parent
            spacing: 6
            RollingDigits {
                anchors.verticalCenter: parent.verticalCenter
                text: String(cs.value)
                role: "titleMedium"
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
        color: primary ? Colors.primary : Colors.secondary_container
        contentColor: primary ? Colors.on_primary : Colors.on_secondary_container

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
        signal action()
        default property alias extra: extraBox.data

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
                visible: es.actionText !== ""
                width: parent.width
                height: actBtn.height + 8
                Button {
                    id: actBtn
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    size: "m"
                    style: "filled"
                    text: es.actionText
                    onClicked: es.action()
                }
            }
        }
    }
}
