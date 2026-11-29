import QtQuick
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Word of the day — unplated Android 16 / M3E Expressive 3D-flipping flashcard from words mined into Anki.
// Front: sculptural 48 px primary_container card with oversized bleeding kanji watermark, vivid paired-role
// header pill + tactile morphing refresh button (with Tooltip), furigana pill, 46 px Zen Maru Gothic headword,
// meaning, and a hanko-style ShapeBadge frequency seal. Tap 3D-flips (100 Hz SpringValue) to a contrasting
// secondary_container study back with a dark pitch-accent stage and accented context sentence well.
Item {
    id: root

    property int n: 0
    property bool flipped: false
    // optional override for offscreen visual testing; null uses live Anki.words
    property var previewWord: null
    // the refresh control was pressed: the host steps `n`
    signal reroll()

    function hash(s) {
        let h = 2166136261;
        for (let i = 0; i < s.length; i++) {
            h ^= s.charCodeAt(i);
            h = Math.imul(h, 16777619);
        }
        return h >>> 0;
    }
    readonly property var ranked: Anki.words.filter(w => w.expression !== "")
        .map(w => ({ w: w, k: hash(Anki.todayKey + "|" + w.expression) }))
        .sort((a, b) => a.k - b.k).map(x => x.w)
    readonly property var current: previewWord ? previewWord : (ranked.length > 0 ? ranked[n % ranked.length] : null)
    readonly property bool hasWord: Boolean(current)
    readonly property string watermarkGlyph: hasWord ? Array.from(current.expression)[0] || "" : ""
    readonly property int freqRank: hasWord && current.freq > 0 ? current.freq : 0
    readonly property string freqCompact: {
        if (freqRank <= 0)
            return "";
        if (freqRank < 1000)
            return "#" + freqRank;
        if (freqRank < 10000)
            return "#" + (freqRank / 1000).toFixed(1) + "k";
        return "#" + Math.round(freqRank / 1000) + "k";
    }
    // highlight the target word inside the context sentence
    readonly property string sentenceRich: hasWord && current.sentenceHtml
        ? current.sentenceHtml.replace(/<b>/g, '<b><font color="' + Colors.primary + '">').replace(/<\/b>/g, "</font></b>") : ""

    function flip() {
        if (hasWord)
            flipped = !flipped;
    }
    onNChanged: {
        flipped = false;
        wmPop.jump(0.84);
        wmPop.target = 1;
        sealPop.jump(0.72);
        sealPop.target = 1;
    }
    onHasWordChanged: if (!hasWord) flipped = false

    // 0 = front, 1 = back; 100 Hz SpringValue with tactile physical overshoot
    SpringValue {
        id: turnSpring
        target: root.flipped ? 1 : 0
        stiffness: 380
        ratio: 0.72
    }
    readonly property real turn: turnSpring.value
    readonly property real angle: turn * 180
    readonly property bool backUp: Math.cos(angle * Math.PI / 180) < 0
    readonly property real flipScale: 1 - 0.045 * Math.sin(Math.max(0, Math.min(1, turn)) * Math.PI)

    SpringValue {
        id: wmPop
        target: 1
        stiffness: 360
        ratio: 0.68
    }
    SpringValue {
        id: sealPop
        target: 1
        stiffness: 480
        ratio: 0.60
    }
    SpringValue {
        id: badgeMorph
        target: root.n % 2
        stiffness: 420
        ratio: 0.72
    }
    SpringValue {
        id: headerW
        target: Math.min(root.width - 80, 8 + accent.width + 8 + labelText.implicitWidth + 8 + spinIcon.width + 14)
        stiffness: 560
        ratio: 0.78
    }
    SpringValue {
        id: spinSpring
        target: root.n * 360
        stiffness: 650
        ratio: 0.62
    }
    SpringValue {
        id: pillScale
        target: titleArea.pressed ? 0.95 : titleArea.containsMouse ? 1.03 : 1.0
        stiffness: 700
        ratio: 0.68
    }

    // ---- front (primary_container sculptural flashcard) ----
    Item {
        id: front
        anchors.fill: parent
        visible: !root.backUp
        scale: root.flipScale
        transform: Rotation {
            origin.x: front.width / 2
            origin.y: front.height / 2
            axis { x: 0; y: 1; z: 0 }
            angle: root.angle
        }

        Elevation {
            anchors.fill: frontPlate
            radius: Motion.shapeExtraExtraLarge
            level: 3
        }

        ClippingRectangle {
            id: frontPlate
            anchors.fill: parent
            radius: Motion.shapeExtraExtraLarge
            color: Colors.primary_container

            // Oversized bleeding Kanji watermark
            StyledText {
                anchors { right: parent.right; bottom: parent.bottom; rightMargin: -14; bottomMargin: -40 }
                visible: root.hasWord
                text: root.watermarkGlyph
                jp: true
                emphasized: true
                font.pixelSize: 204
                color: Qt.alpha(Colors.on_primary_container, 0.10)
                scale: wmPop.value
                transformOrigin: Item.Center
            }

            // Top-left interactive reroll pill (single clean action: click to roll the next word)
            Rectangle {
                id: titlePill
                anchors { left: parent.left; top: parent.top; leftMargin: 20; topMargin: 20 }
                height: 38
                width: headerW.value
                radius: height / 2
                color: Colors.primary
                clip: true
                scale: pillScale.value
                opacity: root.hasWord ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade {} }

                StateLayer {
                    tint: Colors.on_primary
                    hovered: titleArea.containsMouse
                    pressed: titleArea.pressed
                }
                MorphShape {
                    id: accent
                    anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                    width: 22
                    height: 22
                    fromShape: "cookie9"
                    shape: "sunny"
                    color: Colors.on_primary
                    morph: badgeMorph.value
                }
                Item {
                    anchors { left: accent.right; leftMargin: 8; right: spinIcon.left; rightMargin: 8; top: parent.top; bottom: parent.bottom }
                    clip: true

                    SwapText {
                        id: labelText
                        anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                        role: "labelLarge"
                        emphasized: true
                        color: Colors.on_primary
                        value: root.n === 0 ? "Word of the day" : "Another word"
                    }
                }
                Icon {
                    id: spinIcon
                    anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    size: 18
                    name: "refresh"
                    color: Colors.on_primary
                    rotation: spinSpring.value
                }
                MouseArea {
                    id: titleArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.reroll()
                }
            }

            // Hanko-style ShapeBadge frequency seal anchored bottom-right (clears top-right drag grip)
            ShapeBadge {
                id: freqSeal
                anchors { right: parent.right; bottom: parent.bottom; rightMargin: 20; bottomMargin: 20 }
                width: 64
                height: 64
                calmRest: false
                ownHover: false
                shapeRest: root.freqRank < 5000 ? "cookie9" : root.freqRank < 20000 ? "clover4" : "squircle"
                shapeActive: "sunny"
                color: root.freqRank < 5000 ? Colors.tertiary
                    : root.freqRank < 20000 ? Colors.secondary
                    : Qt.alpha(Colors.on_primary_container, 0.16)
                opacity: root.freqRank > 0 ? 1 : 0
                visible: opacity > 0.01
                Behavior on opacity { Fade {} }
                scale: sealPop.value

                StyledText {
                    anchors.centerIn: parent
                    role: "labelMedium"
                    emphasized: true
                    color: root.freqRank < 5000 ? Colors.on_tertiary
                        : root.freqRank < 20000 ? Colors.on_secondary
                        : Colors.on_primary_container
                    text: root.freqCompact
                }
            }

            // Bottom-left editorial word stack
            Column {
                anchors {
                    left: parent.left
                    right: root.freqRank > 0 ? freqSeal.left : parent.right
                    bottom: parent.bottom
                    leftMargin: 24
                    rightMargin: root.freqRank > 0 ? 14 : 24
                    bottomMargin: 22
                }
                spacing: 4
                opacity: root.hasWord ? 1 : 0
                Behavior on opacity { Fade {} }

                // Furigana reading pill (hidden when the word is already pure kana)
                Rectangle {
                    readonly property bool hasReading: root.hasWord && root.current.reading !== root.current.expression
                    visible: hasReading
                    height: 24
                    width: Math.min(parent.width, 10 + readingText.implicitWidth + 10)
                    radius: height / 2
                    color: Qt.alpha(Colors.on_primary_container, 0.14)
                    clip: true

                    SwapText {
                        id: readingText
                        anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                        width: Math.min(implicitWidth, parent.width - 20)
                        role: "labelMedium"
                        emphasized: true
                        jp: true
                        elide: Text.ElideRight
                        color: Colors.on_primary_container
                        value: parent.hasReading ? root.current.reading : ""
                    }
                }

                // Oversized bold Zen Maru Gothic hero headword
                SwapText {
                    width: parent.width
                    role: "displaySmall"
                    font.pixelSize: 44
                    emphasized: true
                    jp: true
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 24
                    color: Colors.on_primary_container
                    value: root.hasWord ? root.current.expression : ""
                }

                // Clean concise meaning
                SwapText {
                    width: parent.width
                    visible: text !== ""
                    role: "titleMedium"
                    maximumLineCount: 2
                    wrapMode: Text.Wrap
                    elide: Text.ElideRight
                    color: Qt.alpha(Colors.on_primary_container, 0.88)
                    value: root.hasWord ? root.current.meaning : ""
                }
            }

            // Empty / offline fallback
            StyledText {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 26 }
                opacity: root.hasWord ? 0 : 1
                visible: opacity > 0.01
                Behavior on opacity { Fade {} }
                role: "titleMedium"
                wrapMode: Text.Wrap
                color: Qt.alpha(Colors.on_primary_container, 0.85)
                text: Anki.online ? "Mine a word and it will show up here." : "Anki is not answering."
            }
        }
    }

    // ---- back (two-tone secondary_container study card) ----
    Item {
        id: back
        anchors.fill: parent
        visible: root.backUp
        scale: root.flipScale
        transform: Rotation {
            origin.x: back.width / 2
            origin.y: back.height / 2
            axis { x: 0; y: 1; z: 0 }
            angle: root.angle - 180
        }

        Elevation {
            anchors.fill: backPlate
            radius: Motion.shapeExtraExtraLarge
            level: 3
        }

        ClippingRectangle {
            id: backPlate
            anchors.fill: parent
            radius: Motion.shapeExtraExtraLarge
            color: Colors.secondary_container

            // Top full-width pitch-accent stage (nested one step down: shapeExtraLarge)
            Rectangle {
                id: pitchStage
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 18; rightMargin: 18; topMargin: 18 }
                height: 74
                radius: Motion.shapeExtraLarge
                color: Colors.surface_container_lowest

                PitchGraph {
                    id: graph
                    anchors { left: parent.left; leftMargin: 18; verticalCenter: parent.verticalCenter }
                    visible: known
                    reading: root.hasWord ? root.current.reading : ""
                    pos: root.hasWord ? root.current.pitch : -1
                    cell: Math.max(15, Math.min(22, 236 / (reading.length + 1)))
                    color: Colors.primary
                    dropColor: Colors.tertiary
                }
                // Fallback when pitch is unknown: show reading cleanly
                StyledText {
                    anchors { left: parent.left; leftMargin: 18; right: pitchPill.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    visible: !graph.known && root.hasWord
                    role: "titleLarge"
                    emphasized: true
                    jp: true
                    elide: Text.ElideRight
                    color: Colors.on_surface
                    text: root.hasWord ? (root.current.reading || root.current.expression) : ""
                }
                InfoPill {
                    id: pitchPill
                    anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                    visible: graph.patternName !== ""
                    jp: true
                    text: graph.patternName
                    container: Colors.primary
                    content: Colors.on_primary
                }
            }

            // Bottom context-sentence well (nested shapeExtraLarge tonal bento)
            ClippingRectangle {
                id: studyPanel
                anchors { left: parent.left; right: parent.right; top: pitchStage.bottom; bottom: parent.bottom; leftMargin: 18; rightMargin: 18; topMargin: 10; bottomMargin: 18 }
                radius: Motion.shapeExtraLarge
                color: Qt.alpha(Colors.on_secondary_container, 0.11)

                // Subtle pattern / kanji watermark tucked inside the bottom-right corner
                StyledText {
                    anchors { right: parent.right; bottom: parent.bottom; rightMargin: -6; bottomMargin: -20 }
                    visible: root.hasWord
                    text: graph.patternName !== "" ? graph.patternName : root.watermarkGlyph
                    jp: true
                    emphasized: true
                    font.pixelSize: 88
                    color: Qt.alpha(Colors.on_secondary_container, 0.08)
                }

                // Top headword pill + meaning reminder
                Row {
                    id: wordHeader
                    anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 14; rightMargin: 14; topMargin: 12 }
                    spacing: 8
                    visible: root.hasWord

                    Rectangle {
                        id: headChip
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(156, headChipText.implicitWidth + 18)
                        height: 24
                        radius: height / 2
                        color: Colors.secondary

                        StyledText {
                            id: headChipText
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width - 14)
                            role: "labelMedium"
                            emphasized: true
                            jp: true
                            elide: Text.ElideRight
                            color: Colors.on_secondary
                            text: root.hasWord ? root.current.expression : ""
                        }
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, parent.width - headChip.width - 8)
                        role: "labelMedium"
                        emphasized: true
                        elide: Text.ElideRight
                        color: Qt.alpha(Colors.on_secondary_container, 0.80)
                        text: root.hasWord ? root.current.meaning : ""
                    }
                }

                // Context sentence with chunky 5 px M3E accent bar
                Item {
                    anchors { left: parent.left; right: parent.right; top: wordHeader.bottom; bottom: parent.bottom; leftMargin: 14; rightMargin: 14; topMargin: 8; bottomMargin: 12 }

                    Rectangle {
                        id: sentenceBar
                        anchors { left: parent.left; top: sentenceCol.top; bottom: sentenceCol.bottom; topMargin: 2; bottomMargin: 2 }
                        width: 5
                        radius: Motion.shapeFull
                        color: Colors.secondary
                        visible: root.sentenceRich !== ""
                    }

                    Column {
                        id: sentenceCol
                        anchors {
                            left: root.sentenceRich !== "" ? sentenceBar.right : parent.left
                            leftMargin: root.sentenceRich !== "" ? 12 : 0
                            right: parent.right
                            verticalCenter: parent.verticalCenter
                        }
                        spacing: 4

                        SwapText {
                            width: parent.width
                            visible: text !== ""
                            role: "bodyLarge"
                            emphasized: true
                            jp: true
                            textFormat: Text.StyledText
                            maximumLineCount: 2
                            wrapMode: Text.Wrap
                            elide: Text.ElideRight
                            color: Colors.on_secondary_container
                            value: root.sentenceRich
                        }
                        SwapText {
                            width: parent.width
                            visible: text !== ""
                            role: "bodySmall"
                            maximumLineCount: 2
                            wrapMode: Text.Wrap
                            elide: Text.ElideRight
                            color: Qt.alpha(Colors.on_secondary_container, 0.78)
                            value: root.hasWord ? root.current.translation : ""
                        }
                        StyledText {
                            width: parent.width
                            visible: root.sentenceRich === "" && root.hasWord
                            role: "bodyMedium"
                            color: Qt.alpha(Colors.on_secondary_container, 0.75)
                            text: "No example sentence on this card."
                        }
                    }
                }
            }
        }
    }
}
