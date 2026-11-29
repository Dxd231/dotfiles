import QtQuick
import QtQuick.Effects
import qs
import qs.Components
import "../Components/AnkiText.js" as AnkiText

// One review card for Modules/AnkiView.qml, laid out natively from the note's fields (no HTML templates).
// Kiku notes: the front is the bold word alone (click or S brings in the sentence); the back expands a
// full-bleed cinema top banner for the mined animated AVIF clip (flat tonal overlay badges — zero gradients,
// zero auras), followed by a tonal reading/pitch/audio bar and numbered M3E tonal sense blocks.
// Any other notetype gets a clean tonal face.
Item {
    id: face

    property var card: null
    property bool revealed: false
    // the click card's sentence on the front
    property bool sentenceShown: false
    // every reading over the sentence (F), not just the hovered word's
    property bool furigana: false
    // the overlay is open: the snapshot clip only plays then
    property bool live: true

    // active audio playback feedback (bound to AnkiReview.audioPlaying / audioKind)
    property bool audioPlaying: false
    property string audioKind: ""

    // word lookups in the sentence (AnkiView owns the cut and the card)
    property bool lookup: false
    property var sentenceWords: []
    property var litWord: null
    readonly property string sentencePlain: sentenceItem.plain
    signal toggleSentence()
    signal wordEntered(var entry, Item seg)
    signal wordLeft(var entry)
    signal wordTapped(var entry, Item seg)
    signal playAudio(var paths, string kind)

    readonly property var f: card ? card.fields : ({})
    readonly property bool isKiku: card !== null && f.Expression !== undefined && f.MainDefinition !== undefined
    readonly property var wordAudio: card && card.fieldAudio && card.fieldAudio.ExpressionAudio ? card.fieldAudio.ExpressionAudio : []
    readonly property var sentenceAudio: card && card.fieldAudio && card.fieldAudio.SentenceAudio ? card.fieldAudio.SentenceAudio : []
    readonly property string picture: {
        const ps = card && card.pictures ? card.pictures.filter(p => p.field === "Picture") : [];
        return ps.length > 0 ? "file://" + ps[0].path : "";
    }
    readonly property bool hasHero: isKiku && revealed && picture !== ""
    readonly property int flag: card ? (card.flag || 0) : 0
    // "0, 3" lists more than one accent: the first is the common one
    readonly property int pitch: {
        const m = (f.PitchPosition || "").match(/\d+/);
        return m ? parseInt(m[0]) : -1;
    }
    readonly property var senses: isKiku ? parseSenses(f.MainDefinition || "") : []
    readonly property string source: isKiku ? strip(f.MiscInfo || "") : ""
    readonly property string freq: isKiku && /^\d+$/.test(f.FreqSort || "") && f.FreqSort !== "0" ? f.FreqSort : ""

    function flagBg(n) {
        switch (n) {
        case 1: return Colors.error_container;
        case 2: return Colors.tertiary_container;
        case 3: return Colors.primary_container;
        default: return Colors.secondary_container;
        }
    }
    function flagFg(n) {
        switch (n) {
        case 1: return Colors.on_error_container;
        case 2: return Colors.on_tertiary_container;
        case 3: return Colors.on_primary_container;
        default: return Colors.on_secondary_container;
        }
    }

    // the card's own entrance, for a new card (the view calls it)
    function enter() { appear.replay(); }

    function strip(h) { return AnkiText.strip(h); }
    function parseSenses(html) { return AnkiText.parseSenses(html); }
    // the plain face's back: every filled field but the first, the flags and the audio-only ones
    readonly property var plainFields: {
        if (!card || isKiku)
            return [];
        const keys = Object.keys(f);
        return keys.slice(1).map(k => ({ name: k, value: strip(f[k]) })).filter(x => x.value !== "" && x.value.length > 1);
    }

    implicitHeight: rootCol.implicitHeight

    Appear {
        id: appear
        lift: 16
        from: 0.96
        frameSpring: true
    }

    Column {
        id: rootCol
        width: parent.width

        // ================================================================
        // 1. FULL-BLEED CINEMA TOP HERO BANNER (revealed Kiku with snapshot)
        // ================================================================
        Collapse {
            id: heroCollapse
            frameSpring: true
            width: parent.width
            open: face.hasHero

            Item {
                id: heroBox
                width: rootCol.width
                implicitHeight: Math.round(Math.min(340, Math.max(200, rootCol.width * 0.42)))

                // Flat tonal placeholder while decoding
                Rectangle {
                    anchors.fill: parent
                    topLeftRadius: Motion.shapeExtraLarge
                    topRightRadius: Motion.shapeExtraLarge
                    color: Colors.surface_container_highest
                }

                // Animated AVIF clip (no frame cache: avoids ~80 MB retention on long clips)
                AnimatedImage {
                    id: heroImg
                    anchors.fill: parent
                    source: face.picture
                    cache: false
                    fillMode: Image.PreserveAspectCrop
                    playing: face.hasHero && face.live && status === Image.Ready
                    onPlayingChanged: if (playing && frameCount > 1) currentFrame = 0
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { Fade { speed: "default" } }
                    layer.enabled: true
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: heroMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }
                }
                Rectangle {
                    id: heroMask
                    anchors.fill: parent
                    topLeftRadius: Motion.shapeExtraLarge
                    topRightRadius: Motion.shapeExtraLarge
                    visible: false
                    layer.enabled: true
                }

                // Top-left: expressive cookie9 ShapeBadge for frequency rank
                ShapeBadge {
                    visible: face.freq !== ""
                    x: 18
                    y: 18
                    width: 56
                    height: 56
                    shapeRest: "cookie9"
                    shapeActive: "cookie9"
                    calmRest: false
                    color: Colors.tertiary_container
                    StyledText {
                        anchors.centerIn: parent
                        role: "labelSmall"
                        emphasized: true
                        text: "#" + face.freq
                        color: Colors.on_tertiary_container
                        fadeColor: false
                    }
                }

                // Top-right: flat tonal Flag badge
                Rectangle {
                    visible: face.flag > 0
                    anchors.right: parent.right
                    anchors.rightMargin: 18
                    y: 18
                    height: 32
                    width: heroFlagRow.implicitWidth + 24
                    radius: height / 2
                    color: face.flagBg(face.flag)

                    Row {
                        id: heroFlagRow
                        anchors.centerIn: parent
                        spacing: 6
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "flag"
                            size: 16
                            color: face.flagFg(face.flag)
                            fadeColor: false
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelMedium"
                            emphasized: true
                            text: "Flag " + face.flag
                            color: face.flagFg(face.flag)
                            fadeColor: false
                        }
                    }
                }

                // Bottom-left: flat high-contrast source pill (no gradient scrim)
                Rectangle {
                    visible: face.source !== ""
                    x: 18
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 16
                    height: 30
                    width: Math.min(parent.width - 36, heroSrcRow.implicitWidth + 24)
                    radius: height / 2
                    color: Qt.alpha(Colors.surface_container_lowest, 0.92)

                    Row {
                        id: heroSrcRow
                        anchors.centerIn: parent
                        spacing: 6
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "movie"
                            size: 15
                            color: Colors.primary
                            fadeColor: false
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, heroBox.width - 88)
                            elide: Text.ElideMiddle
                            role: "labelMedium"
                            emphasized: true
                            text: face.source
                            color: Colors.on_surface
                            fadeColor: false
                        }
                    }
                }
            }
        }

        // ================================================================
        // 2. PADDED CONTENT COLUMN
        // ================================================================
        Item {
            width: rootCol.width
            implicitHeight: bodyCol.implicitHeight + topPad + 36
            readonly property real topPad: face.hasHero ? 24 : 36

            Column {
                id: bodyCol
                x: 40
                y: parent.topPad
                width: parent.width - 80

                // Fallback Flag pill when unrevealed or card has no hero image
                Collapse {
                    frameSpring: true
                    width: parent.width
                    open: face.flag > 0 && !face.hasHero
                    Item {
                        width: bodyCol.width
                        implicitHeight: 36
                        Rectangle {
                            anchors.horizontalCenter: parent.horizontalCenter
                            height: 28
                            width: topFlagRow.implicitWidth + 22
                            radius: height / 2
                            color: face.flagBg(face.flag)
                            Row {
                                id: topFlagRow
                                anchors.centerIn: parent
                                spacing: 6
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "flag"
                                    size: 15
                                    color: face.flagFg(face.flag)
                                    fadeColor: false
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelMedium"
                                    emphasized: true
                                    text: "Flag " + face.flag
                                    color: face.flagFg(face.flag)
                                    fadeColor: false
                                }
                            }
                        }
                    }
                }

                // ---- the word ----
                Item {
                    width: parent.width
                    implicitHeight: word.implicitHeight + 12
                    Rectangle {
                        id: wordPill
                        anchors.centerIn: word
                        width: Math.min(parent.width, word.contentWidth + 40)
                        height: word.contentHeight + 12
                        radius: Motion.shapeLarge
                        color: Qt.alpha(Colors.on_surface, 0.08)
                        opacity: wordHover.hovered && face.isKiku && !face.revealed ? 1 : 0
                        Behavior on opacity { Fade {} }
                    }
                    StyledText {
                        id: word
                        anchors.centerIn: parent
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        jp: true
                        text: face.isKiku ? (face.f.Expression || "") : face.strip(face.card ? face.f[Object.keys(face.f)[0]] : "")
                        role: face.isKiku || text.length < 12 ? "displayLarge" : "displaySmall"
                        emphasized: true
                        lineHeightMode: Text.ProportionalHeight
                        lineHeight: 1.1
                    }
                    HoverHandler {
                        id: wordHover
                        enabled: face.isKiku && !face.revealed
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        enabled: face.isKiku && !face.revealed
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: face.toggleSentence()
                    }
                }

                // the hint the miner left (Kiku shows it on the front)
                Collapse {
                    frameSpring: true
                    width: parent.width
                    open: face.isKiku && face.strip(face.f.Hint) !== ""
                    gap: 4
                    StyledText {
                        width: bodyCol.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        jp: true
                        role: "bodyLarge"
                        text: face.strip(face.f.Hint)
                        color: Colors.on_surface_variant
                    }
                }

                // ---- the sentence: on a click on the front, always on the back ----
                Collapse {
                    frameSpring: true
                    width: parent.width
                    open: face.isKiku && (face.sentenceShown || face.revealed)
                    gap: 18
                    Item {
                        width: bodyCol.width
                        implicitHeight: sentenceItem.implicitHeight
                        AnkiSentence {
                            id: sentenceItem
                            anchors.horizontalCenter: parent.horizontalCenter
                            lookup: face.lookup
                            words: face.sentenceWords
                            lit: face.litWord
                            onWordEntered: (e, seg) => face.wordEntered(e, seg)
                            onWordLeft: e => face.wordLeft(e)
                            onWordTapped: (e, seg) => face.wordTapped(e, seg)
                            maxWidth: bodyCol.width
                            source: face.f.SentenceFurigana || face.f.Sentence || ""
                            showRuby: face.furigana
                        }
                    }
                }

                // ---- the revealed Kiku back ----
                Collapse {
                    frameSpring: true
                    width: parent.width
                    open: face.isKiku && face.revealed
                    gap: 24

                    Column {
                        width: bodyCol.width
                        spacing: 14

                        // Reading + Pitch Contour + Audio Controls tonal capsule
                        Rectangle {
                            width: parent.width
                            implicitHeight: Math.max(58, metaBar.implicitHeight + 20)
                            radius: Motion.shapeLarge
                            color: Colors.surface_container_high

                            Item {
                                id: metaBar
                                anchors.fill: parent
                                anchors.leftMargin: 20
                                anchors.rightMargin: 14
                                implicitHeight: Math.max(pitchBox.implicitHeight, audioControls.implicitHeight)

                                PitchGraph {
                                    id: pitchBox
                                    anchors.left: parent.left
                                    anchors.verticalCenter: parent.verticalCenter
                                    reading: face.f.ExpressionReading || ""
                                    pos: face.pitch
                                    cell: 26
                                    textSize: 20
                                }

                                Row {
                                    id: audioControls
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8

                                    // Fallback cookie9 frequency badge when card has no hero banner
                                    ShapeBadge {
                                        visible: face.freq !== "" && !face.hasHero
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 44
                                        height: 44
                                        shapeRest: "cookie9"
                                        shapeActive: "cookie9"
                                        calmRest: false
                                        color: Colors.tertiary_container
                                        StyledText {
                                            anchors.centerIn: parent
                                            role: "labelSmall"
                                            emphasized: true
                                            text: "#" + face.freq
                                            color: Colors.on_tertiary_container
                                            fadeColor: false
                                        }
                                    }

                                    IconButton {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: face.wordAudio.length > 0
                                        icon: "volume_up"
                                        size: "s"
                                        style: face.audioPlaying && (face.audioKind === "word" || face.audioKind === "all") ? "filled" : "tonal"
                                        onClicked: face.playAudio(face.wordAudio, "word")
                                        Tooltip {
                                            text: "Word audio"
                                            keys: "R"
                                        }
                                    }

                                    IconButton {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: face.sentenceAudio.length > 0
                                        icon: "record_voice_over"
                                        size: "s"
                                        style: face.audioPlaying && face.audioKind === "sentence" ? "filled" : "tonal"
                                        onClicked: face.playAudio(face.sentenceAudio, "sentence")
                                        Tooltip {
                                            text: "Sentence audio"
                                            keys: "Shift+R"
                                        }
                                    }
                                }
                            }
                        }

                        // Numbered M3E tonal sense cards
                        Repeater {
                            model: face.senses
                            Rectangle {
                                id: senseCard
                                required property var modelData
                                required property int index

                                width: bodyCol.width
                                implicitHeight: senseRow.implicitHeight + 28
                                radius: Motion.shapeLarge
                                color: Colors.surface_container_high

                                Appear { delay: 50 + senseCard.index * 35; lift: 8; frameSpring: true }

                                Row {
                                    id: senseRow
                                    x: 18
                                    y: 14
                                    width: parent.width - 36
                                    spacing: 14

                                    Rectangle {
                                        visible: face.senses.length > 1
                                        width: 28
                                        height: 28
                                        radius: height / 2
                                        color: senseCard.index === 0 ? Colors.primary_container : Colors.secondary_container
                                        StyledText {
                                            anchors.centerIn: parent
                                            role: "labelMedium"
                                            emphasized: true
                                            preset: "clock"
                                            text: String(senseCard.index + 1)
                                            color: senseCard.index === 0 ? Colors.on_primary_container : Colors.on_secondary_container
                                            fadeColor: false
                                        }
                                    }

                                    Column {
                                        width: senseRow.width - (face.senses.length > 1 ? 42 : 0)
                                        spacing: 8
                                        StyledText {
                                            width: parent.width
                                            wrapMode: Text.Wrap
                                            role: "titleMedium"
                                            emphasized: senseCard.index === 0
                                            text: senseCard.modelData.gloss.join("; ")
                                            color: Colors.on_surface
                                        }
                                        Flow {
                                            width: parent.width
                                            visible: senseCard.modelData.tags.length > 0
                                            spacing: 6
                                            Repeater {
                                                model: senseCard.modelData.tags
                                                InfoPill {
                                                    required property string modelData
                                                    text: modelData
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Source fallback when card has no hero image
                        StyledText {
                            visible: face.source !== "" && !face.hasHero
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            elide: Text.ElideMiddle
                            role: "labelLarge"
                            text: face.source
                            color: Colors.on_surface_variant
                        }
                    }
                }

                // ---- any other notetype: clean tonal blocks ----
                Collapse {
                    frameSpring: true
                    width: parent.width
                    open: !face.isKiku && face.revealed && face.plainFields.length > 0
                    gap: 24
                    Column {
                        width: bodyCol.width
                        spacing: 10
                        Repeater {
                            model: face.plainFields
                            Rectangle {
                                id: pf
                                required property var modelData
                                required property int index
                                width: bodyCol.width
                                implicitHeight: pfCol.implicitHeight + 24
                                radius: Motion.shapeLarge
                                color: Colors.surface_container_high
                                Appear { delay: 40 + pf.index * 30; lift: 6; frameSpring: true }
                                Column {
                                    id: pfCol
                                    x: 18
                                    y: 12
                                    width: parent.width - 36
                                    spacing: 4
                                    StyledText {
                                        role: "labelMedium"
                                        emphasized: true
                                        text: pf.modelData.name
                                        color: Colors.on_surface_variant
                                    }
                                    StyledText {
                                        width: parent.width
                                        wrapMode: Text.Wrap
                                        jp: true
                                        role: "bodyLarge"
                                        text: pf.modelData.value
                                        color: Colors.on_surface
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
