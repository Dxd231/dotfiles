import QtQuick
import qs
import qs.Components

// Quote of the day card face: a Japanese saying (with reading) and its English line, on a tertiary container.
// `quote` is one entry of quotes.json ({ jp?, reading?, en }); `bump` drives the accent shape's morph.
// A new quote swaps the whole text block at once (fade out, re-lay out, fade in), so lines never pop on their own.
Item {
    id: root

    property var quote: ({ en: "" })
    property int bump: 0

    // what is on screen; trails `quote` by the fade-out
    // (set, not bound: a binding would jump to the new quote before the fade-out)
    property var shown: ({ en: "" })
    readonly property bool hasJp: !!(shown && shown.jp)

    function same(a, b) { return !!a && !!b && a.jp === b.jp && a.en === b.en && a.author === b.author; }
    Component.onCompleted: shown = quote
    onQuoteChanged: {
        if (same(quote, shown)) {
            swap.stop();
            block.k = 1;
            return;
        }
        // a second change mid-fade just retargets: the fade carries on from where it is
        swap.restart();
    }
    SequentialAnimation {
        id: swap
        NumberAnimation { target: block; property: "k"; to: 0; duration: 120; easing.type: Easing.InQuad }
        ScriptAction { script: root.shown = root.quote }
        NumberAnimation { target: block; property: "k"; to: 1; duration: 280; easing.type: Easing.OutCubic }
    }

    MorphShape {
        id: accent
        anchors { left: parent.left; top: parent.top; leftMargin: 28; topMargin: 26 }
        width: 40
        height: 40
        fromShape: "cookie9"
        shape: "sunny"
        color: Colors.tertiary
        morph: root.bump % 2
        Behavior on morph { Spring { speed: "default" } }
    }

    Column {
        id: block
        property real k: 1
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 28 }
        spacing: 6
        opacity: k
        transform: Translate { y: (1 - block.k) * 6 }

        StyledText {
            width: parent.width
            visible: root.hasJp
            text: root.hasJp ? root.shown.jp : ""
            role: "headlineLarge"
            emphasized: true
            jp: true
            color: Colors.on_tertiary_container
            wrapMode: Text.Wrap
        }
        StyledText {
            width: parent.width
            visible: root.hasJp && !!root.shown.reading
            text: visible ? root.shown.reading : ""
            role: "bodyMedium"
            jp: true
            color: Qt.alpha(Colors.on_tertiary_container, 0.7)
            wrapMode: Text.Wrap
        }
        StyledText {
            width: parent.width
            text: root.shown && root.shown.en ? root.shown.en : ""
            role: root.hasJp || text.length > 80 ? "titleMedium" : "titleLarge"
            emphasized: !root.hasJp
            maximumLineCount: 4
            elide: Text.ElideRight
            color: root.hasJp ? Qt.alpha(Colors.on_tertiary_container, 0.85) : Colors.on_tertiary_container
            wrapMode: Text.Wrap
        }
        // online quotes carry their author, and ZenQuotes asks for a link back
        StyledText {
            width: parent.width
            visible: text !== ""
            text: root.shown && root.shown.author ? "— " + root.shown.author + " · zenquotes.io" : ""
            role: "labelMedium"
            color: Qt.alpha(Colors.on_tertiary_container, 0.7)
            elide: Text.ElideRight
        }
    }
}
