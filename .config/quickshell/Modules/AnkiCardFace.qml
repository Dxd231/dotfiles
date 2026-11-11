import QtQuick
import QtQuick.Effects
import qs
import qs.Components
import "../Components/AnkiText.js" as AnkiText

// One review card for Modules/AnkiView.qml, laid out natively from the note's fields (no HTML templates).
// Kiku notes (the mining notetype; every one is a click card): the front is the word alone, a click on it (or S)
// brings in the sentence for context, and the back adds the reading with its pitch contour, the sentence's word
// and sentence audio, the picture, the MainDefinition senses and where the card was mined from.
// Any other notetype gets a plain face: the first field on the front, the other filled fields on the back.
// Everything that opens or closes does it on a Collapse, so revealing grows the card instead of swapping it.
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

    signal toggleSentence()
    signal playAudio(var paths)

    readonly property var f: card ? card.fields : ({})
    readonly property bool isKiku: card !== null && f.Expression !== undefined && f.MainDefinition !== undefined
    readonly property var wordAudio: card && card.fieldAudio.ExpressionAudio ? card.fieldAudio.ExpressionAudio : []
    readonly property var sentenceAudio: card && card.fieldAudio.SentenceAudio ? card.fieldAudio.SentenceAudio : []
    readonly property string picture: {
        const ps = card ? card.pictures.filter(p => p.field === "Picture") : [];
        return ps.length > 0 ? "file://" + ps[0].path : "";
    }
    // "0, 3" lists more than one accent: the first is the common one
    readonly property int pitch: {
        const m = (f.PitchPosition || "").match(/\d+/);
        return m ? parseInt(m[0]) : -1;
    }
    readonly property var senses: isKiku ? parseSenses(f.MainDefinition || "") : []
    readonly property string source: isKiku ? strip(f.MiscInfo || "") : ""
    readonly property string freq: isKiku && /^\d+$/.test(f.FreqSort || "") && f.FreqSort !== "0" ? f.FreqSort : ""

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

    implicitHeight: col.implicitHeight

    Appear {
        id: appear
        lift: 16
        from: 0.96
        frameSpring: true
    }

    Column {
        id: col
        width: parent.width

        // ---- the word ----
        Item {
            width: parent.width
            implicitHeight: word.implicitHeight + 16
            Rectangle {
                id: wordPill
                anchors.centerIn: word
                width: word.contentWidth + 40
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
            gap: 20
            Item {
                implicitHeight: sentRow.implicitHeight
                Row {
                    id: sentRow
                    anchors.horizontalCenter: parent.horizontalCenter
                    AnkiSentence {
                        anchors.verticalCenter: parent.verticalCenter
                        maxWidth: face.width - 64
                        source: face.f.SentenceFurigana || face.f.Sentence || ""
                        showRuby: face.furigana
                    }
                    Collapse {
                        frameSpring: true
                        anchors.verticalCenter: parent.verticalCenter
                        horizontal: true
                        gap: 8
                        open: face.revealed && face.sentenceAudio.length > 0
                        IconButton {
                            icon: "volume_up"
                            size: "s"
                            style: "tonal"
                            onClicked: face.playAudio(face.sentenceAudio)
                        }
                    }
                }
            }
        }

        // ---- the back ----
        Collapse {
            frameSpring: true
            width: parent.width
            open: face.isKiku && face.revealed
            gap: 28
            Item {
                id: back
                readonly property real picW: face.picture !== "" ? Math.round(Math.min(320, width * 0.38)) : 0
                implicitHeight: Math.max(info.implicitHeight, pic.height)

                Column {
                    id: info
                    width: parent.width - (back.picW > 0 ? back.picW + 28 : 0)
                    spacing: 16

                    // reading, pitch contour, word audio, frequency
                    Row {
                        spacing: 12
                        PitchGraph {
                            anchors.verticalCenter: parent.verticalCenter
                            reading: face.f.ExpressionReading || ""
                            pos: face.pitch
                            cell: 26
                            textSize: 20
                        }
                        IconButton {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: face.wordAudio.length > 0
                            icon: "volume_up"
                            size: "s"
                            style: "tonal"
                            onClicked: face.playAudio(face.wordAudio)
                        }
                        InfoPill {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: face.freq !== ""
                            text: "#" + face.freq
                        }
                    }

                    // the senses, numbered when there are several
                    Repeater {
                        model: face.senses
                        Row {
                            id: sense
                            required property var modelData
                            required property int index
                            width: info.width
                            spacing: 12
                            Appear { delay: 60 + sense.index * 40; lift: 6; frameSpring: true }
                            Rectangle {
                                visible: face.senses.length > 1
                                width: 24
                                height: 24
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
                            Column {
                                width: sense.width - (face.senses.length > 1 ? 36 : 0)
                                spacing: 6
                                StyledText {
                                    width: parent.width
                                    wrapMode: Text.Wrap
                                    role: "titleMedium"
                                    text: sense.modelData.gloss.join("; ")
                                }
                                Flow {
                                    width: parent.width
                                    visible: sense.modelData.tags.length > 0
                                    spacing: 4
                                    Repeater {
                                        model: sense.modelData.tags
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

                // the mined frame, cropped to the corner scale (it is content, not decoration)
                Item {
                    id: pic
                    visible: back.picW > 0
                    anchors.right: parent.right
                    width: back.picW
                    height: picH.value
                    SpringValue {
                        id: picH
                        target: img.status === Image.Ready && img.implicitWidth > 0
                            ? Math.round(pic.width * Math.min(1.4, img.implicitHeight / img.implicitWidth)) : Math.round(pic.width * 0.5625)
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.1
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: Motion.shapeLargeIncreased
                        color: Colors.surface_container_highest
                    }
                    // the snapshot is a short animated AVIF clip (Kiku's mining): it plays while the back shows and
                    // starts over on each reveal. No frame cache: a 275-frame clip would keep ~80 MB of frames.
                    AnimatedImage {
                        id: img
                        anchors.fill: parent
                        source: face.picture
                        cache: false
                        fillMode: Image.PreserveAspectCrop
                        playing: face.revealed && face.live && status === Image.Ready
                        onPlayingChanged: if (playing && frameCount > 1) currentFrame = 0
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { Fade { speed: "default" } }
                        layer.enabled: true
                        layer.effect: MultiEffect {
                            maskEnabled: true
                            maskSource: picMask
                            maskThresholdMin: 0.5
                            maskSpreadAtMin: 1.0
                        }
                    }
                    Rectangle {
                        id: picMask
                        anchors.fill: parent
                        radius: Motion.shapeLargeIncreased
                        visible: false
                        layer.enabled: true
                    }
                }
            }
        }

        // where it was mined from
        Collapse {
            frameSpring: true
            width: parent.width
            open: face.isKiku && face.revealed && face.source !== ""
            gap: 24
            StyledText {
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideMiddle
                role: "labelLarge"
                text: face.source
                color: Colors.on_surface_variant
            }
        }

        // ---- any other notetype: its fields, plainly ----
        Collapse {
            frameSpring: true
            width: parent.width
            open: !face.isKiku && face.revealed && face.plainFields.length > 0
            gap: 24
            Column {
                spacing: 14
                Repeater {
                    model: face.plainFields
                    Column {
                        id: pf
                        required property var modelData
                        required property int index
                        width: parent.width
                        spacing: 2
                        Appear { delay: 40 + pf.index * 30; lift: 6; frameSpring: true }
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
                        }
                    }
                }
            }
        }
    }
}
