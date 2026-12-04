import QtQuick
import Quickshell.Widgets
import qs
import qs.Components

// Quote of the day — unplated Android 16 / M3E Expressive sculptural 48 px tertiary_container pill card.
// Displays a Japanese proverb (with furigana pill and English gloss) or an online ZenQuotes line, backed
// by an oversized bleeding cookie9<->sunny stencil watermark, a single interactive solid tertiary source/reroll
// pill, and a chunky 6 px pull-quote bar. All motion runs on 100 Hz SpringValue.
Item {
    id: root

    property var quote: ({ en: "" })
    property int bump: 0
    property bool fetching: false
    signal reroll()

    // what is on screen; trails `quote` by the fade-out so lines never pop independently
    property var shown: ({ en: "" })
    readonly property bool hasJp: !!(shown && shown.jp)
    readonly property bool hasAuthor: !!(shown && shown.author)
    readonly property string sourceLabel: fetching ? "Fetching…" : hasJp ? "Proverb" : hasAuthor ? "ZenQuotes" : "Daily quote"
    readonly property string watermarkGlyph: hasJp ? (Array.from(shown.jp)[0] || "") : "“"

    function same(a, b) { return !!a && !!b && a.jp === b.jp && a.en === b.en && a.author === b.author; }
    Component.onCompleted: shown = quote
    onQuoteChanged: {
        if (same(quote, shown)) {
            swap.stop();
            block.k = 1;
            blockSlide.jump(0);
            blockSlide.target = 0;
            return;
        }
        swap.restart();
    }
    onBumpChanged: {
        wmPop.jump(0.84);
        wmPop.target = 1;
    }

    SequentialAnimation {
        id: swap
        NumberAnimation { target: block; property: "k"; to: 0; duration: 110; easing.type: Easing.InQuad }
        ScriptAction {
            script: {
                root.shown = root.quote;
                blockSlide.jump(12);
                blockSlide.target = 0;
                wmPop.jump(0.84);
                wmPop.target = 1;
            }
        }
        NumberAnimation { target: block; property: "k"; to: 1; duration: 240; easing.type: Easing.OutCubic }
    }

    SpringValue {
        id: wmPop
        target: 1
        stiffness: 340
        ratio: 0.65
    }
    SpringValue {
        id: wmMorph
        target: root.bump % 2
        stiffness: 420
        ratio: 0.72
    }
    SpringValue {
        id: blockSlide
        target: 0
        stiffness: 420
        ratio: 0.72
    }
    SpringValue {
        id: pillW
        target: Math.min(root.width - 80, 8 + pillShape.width + 8 + labelText.implicitWidth + 8 + spinIcon.width + 14)
        stiffness: 560
        ratio: 0.78
    }
    SpringValue {
        id: pillScale
        target: pillArea.pressed ? 0.95 : pillArea.containsMouse ? 1.03 : 1.0
        stiffness: 700
        ratio: 0.68
    }
    SpringValue {
        id: spinSpring
        target: root.bump * 360
        stiffness: 650
        ratio: 0.62
    }

    Elevation {
        anchors.fill: plate
        radius: Motion.shapeExtraExtraLarge
        level: 3
    }

    ClippingRectangle {
        id: plate
        anchors.fill: parent
        radius: Motion.shapeExtraExtraLarge
        color: Colors.tertiary_container

        // Oversized bleeding sculptural morphing watermark (bottom-right)
        Item {
            id: watermark
            anchors { right: parent.right; bottom: parent.bottom; rightMargin: -40; bottomMargin: -46 }
            width: 204
            height: 204
            scale: wmPop.value
            transformOrigin: Item.Center

            MorphShape {
                anchors.fill: parent
                fromShape: "cookie9"
                shape: "sunny"
                color: Qt.alpha(Colors.on_tertiary_container, 0.11)
                morph: wmMorph.value
            }

            // Cutout stencil glyph inside the morphing watermark (first Kanji for JP proverbs, quote mark for EN)
            StyledText {
                anchors.centerIn: parent
                anchors.verticalCenterOffset: root.hasJp ? -4 : 12
                anchors.horizontalCenterOffset: root.hasJp ? -2 : -8
                text: root.watermarkGlyph
                jp: root.hasJp
                emphasized: true
                font.pixelSize: root.hasJp ? 108 : 172
                color: Qt.alpha(Colors.tertiary_container, root.hasJp ? 0.72 : 0.80)
            }
        }

        // Vivid top-left source & reroll pill (single clean interactive pill, plain Rectangle so StateLayer matches radius cleanly)
        Rectangle {
            id: sourcePill
            anchors { left: parent.left; top: parent.top; leftMargin: 20; topMargin: 20 }
            height: 38
            width: pillW.value
            radius: height / 2
            color: Colors.tertiary
            clip: true
            scale: pillScale.value

            StateLayer {
                tint: Colors.on_tertiary
                hovered: pillArea.containsMouse
                pressed: pillArea.pressed
            }

            MorphShape {
                id: pillShape
                anchors { left: parent.left; leftMargin: 8; verticalCenter: parent.verticalCenter }
                width: 22
                height: 22
                fromShape: "cookie9"
                shape: "sunny"
                color: Colors.on_tertiary
                morph: wmMorph.value
            }

            Item {
                anchors { left: pillShape.right; leftMargin: 8; right: spinIcon.left; rightMargin: 8; top: parent.top; bottom: parent.bottom }
                clip: true

                SwapText {
                    id: labelText
                    anchors { left: parent.left; verticalCenter: parent.verticalCenter }
                    role: "labelLarge"
                    emphasized: true
                    color: Colors.on_tertiary
                    value: root.sourceLabel
                }
            }

            Icon {
                id: spinIcon
                anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                size: 18
                name: "refresh"
                color: Colors.on_tertiary
                rotation: spinSpring.value + fetchSpin.angle

                Item {
                    id: fetchSpin
                    property real angle: 0
                    RotationAnimation on angle {
                        running: root.fetching && root.visible
                        from: 0
                        to: 360
                        duration: 900
                        loops: Animation.Infinite
                        // the fetch is done: finish the turn instead of stopping at whatever angle it had
                        onRunningChanged: {
                            if (running)
                                spinOut.stop();
                            else if (fetchSpin.angle > 0)
                                spinOut.restart();
                        }
                    }
                    NumberAnimation {
                        id: spinOut
                        target: fetchSpin
                        property: "angle"
                        to: 360
                        duration: Motion.short4
                        easing.type: Easing.OutCubic
                    }
                }
            }

            MouseArea {
                id: pillArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.reroll()
            }
        }

        // Bottom-left editorial pull-quote block
        Item {
            id: block
            property real k: 1
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 24; rightMargin: 24; bottomMargin: 22 }
            height: quoteCol.implicitHeight
            opacity: k
            transform: Translate { y: blockSlide.value }

            // Chunky 6 px M3E pull-quote accent bar
            Rectangle {
                id: accentBar
                anchors { left: parent.left; top: quoteCol.top; bottom: quoteCol.bottom; topMargin: 3; bottomMargin: 3 }
                width: 6
                radius: Motion.shapeFull
                color: Colors.tertiary
            }

            Column {
                id: quoteCol
                anchors { left: accentBar.right; leftMargin: 14; right: parent.right; bottom: parent.bottom }
                spacing: 5

                // Reading pill above Japanese proverbs
                Rectangle {
                    visible: root.hasJp && !!root.shown.reading
                    height: 24
                    width: Math.min(parent.width, 10 + readingText.implicitWidth + 10)
                    radius: height / 2
                    color: Qt.alpha(Colors.on_tertiary_container, 0.14)
                    clip: true

                    StyledText {
                        id: readingText
                        anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                        width: Math.min(implicitWidth, parent.width - 20)
                        role: "labelMedium"
                        emphasized: true
                        jp: true
                        elide: Text.ElideRight
                        color: Colors.on_tertiary_container
                        text: parent.visible ? root.shown.reading : ""
                    }
                }

                StyledText {
                    width: parent.width
                    visible: root.hasJp
                    text: root.hasJp ? root.shown.jp : ""
                    role: "headlineMedium"
                    emphasized: true
                    jp: true
                    color: Colors.on_tertiary_container
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }

                StyledText {
                    width: parent.width
                    text: root.shown && root.shown.en ? root.shown.en : ""
                    role: root.hasJp ? "titleMedium"
                        : text.length > 125 ? "titleMedium"
                        : text.length > 72 ? "titleLarge"
                        : "headlineSmall"
                    emphasized: !root.hasJp
                    maximumLineCount: root.hasJp ? 2 : text.length > 125 ? 5 : 4
                    elide: Text.ElideRight
                    color: root.hasJp ? Qt.alpha(Colors.on_tertiary_container, 0.88) : Colors.on_tertiary_container
                    wrapMode: Text.Wrap
                }

                // Online quotes carry their author, and ZenQuotes asks for a link back
                StyledText {
                    width: parent.width
                    visible: root.hasAuthor
                    text: root.hasAuthor ? "— " + root.shown.author + " · zenquotes.io" : ""
                    role: "labelMedium"
                    emphasized: true
                    color: Qt.alpha(Colors.on_tertiary_container, 0.76)
                    elide: Text.ElideRight
                }
            }
        }
    }
}
