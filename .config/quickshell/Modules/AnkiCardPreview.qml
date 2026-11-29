pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs
import qs.Components
import qs.Services

// Modal M3E card preview over the Anki browser (P or Preview button): full Review-width cinema framing
// reusing AnkiCardFace, starting on Front with Space/Enter flip, S sentence, F furigana, manual R/Shift+R
// audio, and Up/Down (or Prev/Next) stepping through the browser's current search results.
Item {
    id: sheet

    property bool open: false
    property var card: null
    property bool loading: false
    property int index: -1
    property int total: 0
    property bool canPrev: false
    property bool canNext: false
    property bool revealed: false
    property bool sentenceShown: false
    property bool furigana: false
    property bool live: true

    signal closeRequested()
    signal stepRequested(int delta)

    readonly property bool isKiku: card !== null && card.fields !== undefined
        && card.fields.Expression !== undefined && card.fields.MainDefinition !== undefined
    readonly property bool hasWordAudio: {
        if (!card)
            return false;
        if (isKiku)
            return face.wordAudio.length > 0;
        const a = card.audio ? (revealed ? card.audio.answer : card.audio.question) : [];
        return a && a.length > 0;
    }
    readonly property bool hasSentenceAudio: isKiku && face.sentenceAudio.length > 0

    function replayWord() {
        if (!card)
            return;
        if (isKiku && face.wordAudio.length > 0) {
            AnkiReview.play(face.wordAudio, "word");
            return;
        }
        if (card.audio) {
            const list = revealed ? card.audio.answer : card.audio.question;
            if (list && list.length > 0)
                AnkiReview.play(list, "all");
        }
    }
    function replaySentence() {
        if (!card)
            return;
        if (isKiku && face.sentenceAudio.length > 0)
            AnkiReview.play(face.sentenceAudio, "sentence");
        else
            replayWord();
    }

    function handleKey(ev) {
        const k = ev.key;
        if (k === Qt.Key_Escape || (k === Qt.Key_P && !ev.isAutoRepeat)) {
            closeRequested();
            return true;
        }
        if (k === Qt.Key_Up || k === Qt.Key_Left) {
            if (canPrev)
                stepRequested(-1);
            return true;
        }
        if (k === Qt.Key_Down || k === Qt.Key_Right) {
            if (canNext)
                stepRequested(1);
            return true;
        }
        if (ev.isAutoRepeat)
            return true;
        switch (k) {
        case Qt.Key_Space:
        case Qt.Key_Return:
        case Qt.Key_Enter:
            if (card)
                revealed = !revealed;
            return true;
        case Qt.Key_S:
            if (isKiku && !revealed)
                sentenceShown = !sentenceShown;
            return true;
        case Qt.Key_F:
            if (isKiku)
                furigana = !furigana;
            return true;
        case Qt.Key_R:
            if (ev.modifiers & Qt.ShiftModifier)
                replaySentence();
            else
                replayWord();
            return true;
        }
        return true;
    }

    property real _shownCardId: 0
    onCardChanged: {
        const cid = card ? card.cardId : 0;
        if (cid !== _shownCardId) {
            _shownCardId = cid;
            flick.contentY = 0;
            if (card)
                face.enter();
        }
    }
    onOpenChanged: {
        if (open)
            flick.contentY = 0;
        else
            AnkiReview.stopAudio();
    }

    SpringValue {
        id: anim
        target: sheet.open ? 1 : 0
        stiffness: sheet.open ? 440 : 720
        ratio: sheet.open ? 0.8 : 1
        epsilon: 0.002
        Component.onCompleted: value = target
    }

    readonly property real cardWidth: Math.min(880, Math.max(480, (parent ? parent.width : 1200) - 160))
    readonly property real maxCardH: Math.max(260, (parent ? parent.height : 800) - 220)

    implicitWidth: cardWidth
    implicitHeight: layoutCol.implicitHeight
    width: implicitWidth
    height: implicitHeight
    visible: anim.value > 0.005
    opacity: Math.min(1, anim.value * 1.4)
    scale: 0.94 + 0.06 * anim.value

    Column {
        id: layoutCol
        width: parent.width
        spacing: 14

        // ---- Top floating preview header pill ----
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(sheet.cardWidth, headRow.implicitWidth + 24)
            height: 52

            Elevation {
                anchors.fill: headPill
                radius: headPill.radius
                level: 3
            }
            Rectangle {
                id: headPill
                anchors.fill: parent
                radius: height / 2
                color: Colors.surface_container_high
                clip: true

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.AllButtons
                    onWheel: w => w.accepted = true
                }

                Row {
                    id: headRow
                    anchors.centerIn: parent
                    spacing: 10

                    ShapeBadge {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 34
                        height: 34
                        shapeRest: "cookie9"
                        shapeActive: "cookie9"
                        calmRest: false
                        color: Colors.primary_container
                        Icon {
                            anchors.centerIn: parent
                            name: "preview"
                            size: 18
                            color: Colors.on_primary_container
                            fadeColor: false
                        }
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "titleSmall"
                        emphasized: true
                        text: "Preview"
                        color: Colors.on_surface
                    }

                    InfoPill {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: sheet.index >= 0 && sheet.total > 0
                        text: (sheet.index + 1) + " / " + sheet.total
                        container: Colors.secondary_container
                        content: Colors.on_secondary_container
                    }

                    InfoPill {
                        anchors.verticalCenter: parent.verticalCenter
                        text: sheet.revealed ? "Back" : "Front"
                        container: sheet.revealed ? Colors.tertiary_container : Colors.primary_container
                        content: sheet.revealed ? Colors.on_tertiary_container : Colors.on_primary_container
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !!sheet.card && !!sheet.card.deck
                        width: Math.min(implicitWidth, 220)
                        elide: Text.ElideMiddle
                        role: "labelMedium"
                        jp: true
                        text: sheet.card ? (sheet.card.deck + (sheet.card.template ? " · " + sheet.card.template : "")) : ""
                        color: Colors.on_surface_variant
                    }

                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "close"
                        size: "xs"
                        onClicked: sheet.closeRequested()
                        Tooltip { text: "Close preview"; keys: "Esc"; below: true }
                    }
                }
            }
        }

        // ---- Full Review-width cinema card container ----
        Item {
            id: cardBox
            width: sheet.cardWidth
            height: Math.min(sheet.maxCardH, Math.max(220, sheet.card ? face.implicitHeight : 260))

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

            // Swallow clicks & wheel inside the card so the backdrop scrim never dismisses it
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onWheel: w => w.accepted = true
            }

            // Rounded clipping mask so the full-bleed AVIF hero banner stays inside 28 px corners
            Item {
                anchors.fill: parent
                layer.enabled: sheet.visible
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: cardMask
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }

                Flickable {
                    id: flick
                    anchors.fill: parent
                    contentWidth: width
                    contentHeight: face.implicitHeight
                    interactive: contentHeight > height
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    opacity: sheet.card !== null ? 1 : 0
                    visible: opacity > 0.01
                    Behavior on opacity { Fade {} }

                    AnkiCardFace {
                        id: face
                        width: flick.width
                        card: sheet.card
                        revealed: sheet.revealed
                        sentenceShown: sheet.sentenceShown
                        furigana: sheet.furigana
                        live: sheet.open && sheet.live
                        audioPlaying: AnkiReview.audioPlaying
                        audioKind: AnkiReview.audioKind
                        lookup: false
                        onToggleSentence: sheet.sentenceShown = !sheet.sentenceShown
                        onPlayAudio: (paths, kind) => AnkiReview.play(paths, kind)
                    }
                }
            }
            Rectangle {
                id: cardMask
                anchors.fill: parent
                radius: Motion.shapeExtraLarge
                visible: false
                layer.enabled: true
            }

            LoadingIndicator {
                anchors.centerIn: parent
                width: 48
                height: 48
                contained: true
                opacity: sheet.loading && sheet.card === null ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade {} }
            }
        }

        // ---- Bottom M3E floating dock: Primary flip button + 64 px companion Toolbar ----
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 12

            ConnectedButton {
                anchors.verticalCenter: parent.verticalCenter
                position: "only"
                tone: sheet.revealed ? "secondary" : "primary"
                implicitHeight: 64
                icon: "visibility"
                showCheck: false
                text: sheet.revealed ? "Show front" : "Show back"
                key: "Space"
                enabled: sheet.card !== null
                onClicked: sheet.revealed = !sheet.revealed
            }

            Toolbar {
                anchors.verticalCenter: parent.verticalCenter
                elevation: 3

                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "chevron_left"
                    size: "s"
                    enabled: sheet.canPrev
                    onClicked: sheet.stepRequested(-1)
                    Tooltip { text: "Previous card"; keys: "↑" }
                }
                IconButton {
                    anchors.verticalCenter: parent.verticalCenter
                    icon: "chevron_right"
                    size: "s"
                    enabled: sheet.canNext
                    onClicked: sheet.stepRequested(1)
                    Tooltip { text: "Next card"; keys: "↓" }
                }
                Collapse {
                    anchors.verticalCenter: parent.verticalCenter
                    horizontal: true
                    frameSpring: true
                    open: sheet.isKiku && !sheet.revealed
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "text_fields"
                        size: "s"
                        style: sheet.sentenceShown ? "tonal" : "standard"
                        onClicked: sheet.sentenceShown = !sheet.sentenceShown
                        Tooltip {
                            text: sheet.sentenceShown ? "Hide sentence" : "Show sentence"
                            keys: "S"
                        }
                    }
                }
                Collapse {
                    anchors.verticalCenter: parent.verticalCenter
                    horizontal: true
                    frameSpring: true
                    open: sheet.isKiku
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "translate"
                        size: "s"
                        style: sheet.furigana ? "tonal" : "standard"
                        onClicked: sheet.furigana = !sheet.furigana
                        Tooltip {
                            text: sheet.furigana ? "Hide furigana" : "Show furigana"
                            keys: "F"
                        }
                    }
                }
                Collapse {
                    anchors.verticalCenter: parent.verticalCenter
                    horizontal: true
                    frameSpring: true
                    open: sheet.hasWordAudio
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "volume_up"
                        size: "s"
                        style: AnkiReview.audioPlaying && (AnkiReview.audioKind === "word" || AnkiReview.audioKind === "all") ? "filled" : "standard"
                        onClicked: sheet.replayWord()
                        Tooltip { text: "Play word audio"; keys: "R" }
                    }
                }
                Collapse {
                    anchors.verticalCenter: parent.verticalCenter
                    horizontal: true
                    frameSpring: true
                    open: sheet.hasSentenceAudio
                    IconButton {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "record_voice_over"
                        size: "s"
                        style: AnkiReview.audioPlaying && AnkiReview.audioKind === "sentence" ? "filled" : "standard"
                        onClicked: sheet.replaySentence()
                        Tooltip { text: "Play sentence audio"; keys: "Shift+R" }
                    }
                }
            }
        }
    }
}
