import QtQuick
import qs
import qs.Components
import qs.Services

// Word of the day card face, from the words recently mined into Anki (their notes already hold the meaning,
// pitch, frequency and sentence, so nothing here depends on Yomitan being up). Front: reading, the word, one
// meaning and its frequency. Tap flips it over (a spring turn) to the pitch contour and the example sentence;
// the header pill is a button that asks the host for another word (`reroll`).
// The day picks the word: the words are put in a day-seeded order, so mining a new card rarely changes today's
// pick, and `n` (the host's reroll count) steps along that order.
Item {
    id: root

    property int n: 0
    property bool flipped: false
    // the header pill was pressed: the host steps `n`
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
    readonly property var current: ranked.length > 0 ? ranked[n % ranked.length] : null
    readonly property bool hasWord: current !== null
    // the sentence's target word gets the accent colour
    readonly property string sentenceRich: hasWord && current.sentenceHtml
        ? current.sentenceHtml.replace(/<b>/g, '<b><font color="' + Colors.primary + '">').replace(/<\/b>/g, "</font></b>") : ""

    function flip() {
        if (hasWord)
            flipped = !flipped;
    }
    onNChanged: flipped = false
    onHasWordChanged: if (!hasWord) flipped = false

    // 0 = front, 1 = back; overshoots a little on the spring
    property real turn: flipped ? 1 : 0
    Behavior on turn { Spring { speed: "default" } }
    readonly property real angle: turn * 180
    readonly property bool backUp: Math.cos(angle * Math.PI / 180) < 0

    // ---- front ----
    Item {
        id: front
        anchors.fill: parent
        visible: !root.backUp
        transform: Rotation {
            origin.x: front.width / 2
            origin.y: front.height / 2
            axis { x: 0; y: 1; z: 0 }
            angle: root.angle
        }

        // the header is the reroll button: a tonal pill, the accent morphs and the icon turns on each new word
        Rectangle {
            id: rerollPill
            anchors { left: parent.left; top: parent.top; leftMargin: 18; topMargin: 18 }
            height: 44
            width: 10 + accent.width + 10 + label.implicitWidth + 8 + spinIcon.width + 14
            Behavior on width { Spring { speed: "fast" } }
            radius: Motion.shapeFull
            color: Qt.alpha(Colors.on_primary_container, 0.08)
            opacity: root.hasWord ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            scale: rerollArea.pressed ? 0.96 : 1
            Behavior on scale { Spring { speed: "fast" } }

            StateLayer {
                tint: Colors.on_primary_container
                hovered: rerollArea.containsMouse
                pressed: rerollArea.pressed
            }
            MorphShape {
                id: accent
                anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                width: 28
                height: 28
                fromShape: "cookie9"
                shape: "sunny"
                color: Colors.primary
                morph: root.n % 2
                Behavior on morph { Spring { speed: "default" } }
            }
            SwapText {
                id: label
                anchors { left: accent.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                role: "labelLarge"
                emphasized: true
                color: Colors.on_primary_container
                value: root.n === 0 ? "Word of the day" : "Another word"
            }
            Icon {
                id: spinIcon
                anchors { left: label.right; leftMargin: 8; verticalCenter: parent.verticalCenter }
                size: 20
                name: "refresh"
                color: Qt.alpha(Colors.on_primary_container, 0.7)
                rotation: turnSpring.value
            }
            // one full turn per reroll
            SpringValue {
                id: turnSpring
                target: root.n * 360
                stiffness: 800
                ratio: 0.6
            }
            MouseArea {
                id: rerollArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.reroll()
            }
        }
        Column {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 28 }
            spacing: 4
            opacity: root.hasWord ? 1 : 0
            Behavior on opacity { Fade {} }

            // the reading, with the frequency trailing it (kept out of the top-right corner, where the card's grip shows)
            Item {
                // not from the children's `visible`: that reads false while this line is hidden, and it would stay hidden
                readonly property bool hasReading: root.hasWord && root.current.reading !== root.current.expression
                readonly property bool hasFreq: root.hasWord && root.current.freq > 0
                width: parent.width
                height: Math.max(hasReading ? reading.implicitHeight : 0, hasFreq ? freq.height : 0)
                visible: hasReading || hasFreq

                SwapText {
                    id: reading
                    anchors { left: parent.left; right: parent.hasFreq ? freq.left : parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                    role: "labelLarge"
                    jp: true
                    elide: Text.ElideRight
                    color: Qt.alpha(Colors.on_primary_container, 0.7)
                    // a word that is only kana has no separate reading
                    value: root.hasWord && root.current.reading !== root.current.expression ? root.current.reading : ""
                }
                InfoPill {
                    id: freq
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    opacity: root.hasWord && root.current.freq > 0 ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity { Fade {} }
                    text: root.hasWord && root.current.freq > 0 ? "#" + root.current.freq.toLocaleString(Qt.locale(), "f", 0) : ""
                    container: root.hasWord && root.current.freq < 5000 ? Colors.primary : root.hasWord && root.current.freq < 20000 ? Colors.secondary : Colors.surface_container_highest
                    content: root.hasWord && root.current.freq < 5000 ? Colors.on_primary : root.hasWord && root.current.freq < 20000 ? Colors.on_secondary : Colors.on_surface_variant
                }
            }
            SwapText {
                width: parent.width
                role: "displaySmall"
                emphasized: true
                jp: true
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 20
                color: Colors.on_primary_container
                value: root.hasWord ? root.current.expression : ""
            }
            SwapText {
                width: parent.width
                visible: text !== ""
                role: "titleMedium"
                maximumLineCount: 2
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                color: Qt.alpha(Colors.on_primary_container, 0.85)
                value: root.hasWord ? root.current.meaning : ""
            }
        }

        // nothing mined yet (or Anki is not answering)
        StyledText {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 28 }
            opacity: root.hasWord ? 0 : 1
            visible: opacity > 0
            Behavior on opacity { Fade {} }
            role: "titleMedium"
            wrapMode: Text.Wrap
            color: Qt.alpha(Colors.on_primary_container, 0.85)
            text: Anki.online ? "Mine a word and it will show up here." : "Anki is not answering."
        }
    }

    // ---- back ----
    Item {
        id: back
        anchors.fill: parent
        visible: root.backUp
        transform: Rotation {
            origin.x: back.width / 2
            origin.y: back.height / 2
            axis { x: 0; y: 1; z: 0 }
            angle: root.angle - 180
        }

        Row {
            anchors { left: parent.left; top: parent.top; leftMargin: 28; topMargin: 24 }
            spacing: 12

            PitchGraph {
                id: graph
                reading: root.hasWord ? root.current.reading : ""
                pos: root.hasWord ? root.current.pitch : -1
                cell: Math.max(16, Math.min(24, 250 / (reading.length + 1)))
                color: Colors.primary
                dropColor: Colors.tertiary
            }
            InfoPill {
                anchors.verticalCenter: parent.verticalCenter
                visible: text !== ""
                jp: true
                text: graph.patternName
                container: Colors.primary
                content: Colors.on_primary
            }
        }

        Column {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 28 }
            spacing: 6

            SwapText {
                width: parent.width
                visible: text !== ""
                role: "bodyLarge"
                jp: true
                textFormat: Text.StyledText
                maximumLineCount: 3
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                color: Colors.on_primary_container
                value: root.sentenceRich
            }
            SwapText {
                width: parent.width
                visible: text !== ""
                role: "bodyMedium"
                maximumLineCount: 2
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                color: Qt.alpha(Colors.on_primary_container, 0.7)
                value: root.hasWord ? root.current.translation : ""
            }
        }
    }
}
