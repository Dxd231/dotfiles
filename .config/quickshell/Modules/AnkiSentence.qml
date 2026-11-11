import QtQuick
import qs
import qs.Components

// A sentence in Anki's furigana syntax (Kiku's SentenceFurigana: "その 夢[ゆめ]の"), wrapped like text, in Zen
// Maru Gothic. Readings sit above their word and stay hidden (Kiku's hide-rt) until the pointer is on the word or
// `showRuby` is set (F). The <b> target word is drawn in `accent`. A plain Sentence (no brackets) works too.
// The width hugs a short sentence up to `maxWidth`, so a parent can centre it.
Flow {
    id: sent

    property string source
    property real maxWidth: 600
    // type-scale roles for the sentence and its readings
    property string role: "headlineSmall"
    property string rubyRole: "labelMedium"
    readonly property real fontPx: Typography.size(role)
    property bool showRuby: false
    property color color: Colors.on_surface
    property color accent: Colors.primary

    // [{ t: text, r: reading ("" for none), b: target word }], one item per ruby group or per plain character
    readonly property var segs: parse(source)
    readonly property bool hasRuby: segs.some(s => s.r !== "")
    readonly property real rubyPx: Typography.size(rubyRole)
    readonly property real rubyH: hasRuby ? rubyPx + 2 : 0

    function decode(s) {
        return s.replace(/&nbsp;/g, " ").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, "\"")
            .replace(/&#39;/g, "'").replace(/&amp;/g, "&");
    }
    function parse(src) {
        const out = [];
        let bold = false;
        const plain = (text) => {
            for (const ch of Array.from(decode(text)))
                out.push({ t: ch, r: "", b: bold });
        };
        for (const part of (src || "").replace(/<br\s*\/?>/gi, " ").split(/(<[^>]*>)/)) {
            if (part.startsWith("<")) {
                if (/^<b\b/i.test(part))
                    bold = true;
                else if (/^<\/b\b/i.test(part))
                    bold = false;
                continue;
            }
            // Anki's own rule: " ?base[reading]", the space before a group is only a separator
            const re = / ?([^ \[\]]+?)\[([^\]]*)\]/g;
            let last = 0, m;
            while ((m = re.exec(part)) !== null) {
                plain(part.slice(last, m.index));
                out.push({ t: decode(m[1]), r: decode(m[2]), b: bold });
                last = re.lastIndex;
            }
            plain(part.slice(last));
        }
        // a sentence that starts or ends on a separator space
        while (out.length > 0 && out[0].t.trim() === "")
            out.shift();
        while (out.length > 0 && out[out.length - 1].t.trim() === "")
            out.pop();
        return out;
    }

    TextMetrics {
        id: natural
        font.family: Typography.familyJp
        font.weight: Typography.weight(sent.role, true)
        font.pixelSize: sent.fontPx
        font.letterSpacing: Typography.tracking(sent.role, true)
        text: sent.segs.map(s => s.t).join("")
    }
    // a reading wider than its kanji widens the group (kana are about one em wide)
    readonly property real _rubyOver: segs.reduce((a, s) => a + Math.max(0, s.r.length * rubyPx - s.t.length * fontPx), 0)
    width: Math.min(maxWidth, Math.ceil(natural.advanceWidth + _rubyOver) + 4)

    Repeater {
        model: sent.segs

        Item {
            id: seg

            required property var modelData
            readonly property bool lit: modelData.r !== "" && (sent.showRuby || hover.hovered)
            implicitWidth: Math.max(base.implicitWidth, modelData.r !== "" ? ruby.implicitWidth : 0)
            implicitHeight: sent.rubyH + base.implicitHeight
            width: implicitWidth
            height: implicitHeight

            // the hovered group lifts a faint pill, like a word in the reader
            Rectangle {
                anchors.fill: parent
                anchors.margins: -2
                radius: Motion.shapeExtraSmall
                color: Qt.alpha(sent.color, 0.1)
                opacity: hover.hovered && seg.modelData.r !== "" ? 1 : 0
                Behavior on opacity { Fade {} }
            }
            StyledText {
                id: ruby
                visible: seg.modelData.r !== ""
                anchors.horizontalCenter: parent.horizontalCenter
                role: sent.rubyRole
                emphasized: true
                jp: true
                text: seg.modelData.r
                color: seg.modelData.b ? sent.accent : Qt.alpha(sent.color, 0.8)
                opacity: seg.lit ? 1 : 0
                y: seg.lit ? 0 : 3
                Behavior on opacity { Fade {} }
                Behavior on y { Fade {} }
            }
            StyledText {
                id: base
                y: sent.rubyH
                anchors.horizontalCenter: parent.horizontalCenter
                role: sent.role
                emphasized: true
                jp: true
                text: seg.modelData.t
                color: seg.modelData.b ? sent.accent : sent.color
            }
            HoverHandler {
                id: hover
                enabled: seg.modelData.r !== ""
            }
        }
    }
}
