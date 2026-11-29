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
    readonly property var segs: withOffsets(parse(source))
    // the text the segments spell, for cutting it into words (a seg's `o` is its offset in it)
    readonly property string plain: segs.map(s => s.t).join("")
    // word lookups (after the reveal): `words` is [{ a, b, tok }] as char ranges of `plain`, `lit` the one being looked at
    property bool lookup: false
    property var words: []
    property var lit: null
    signal wordEntered(var entry, Item seg)
    signal wordLeft(var entry)
    signal wordTapped(var entry, Item seg)
    readonly property bool hasRuby: segs.some(s => s.r !== "")
    readonly property real rubyPx: Typography.size(rubyRole)
    readonly property real rubyH: hasRuby ? rubyPx + 2 : 0

    function decode(s) {
        return s.replace(/&nbsp;/g, " ").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, "\"")
            .replace(/&#39;/g, "'").replace(/&amp;/g, "&");
    }
    function withOffsets(list) {
        let o = 0;
        return list.map(s => { const r = { t: s.t, r: s.r, b: s.b, o: o }; o += s.t.length; return r; });
    }
    function wordAt(seg) {
        if (!lookup)
            return null;
        for (const w of words) {
            if (seg.o < w.b && seg.o + seg.t.length > w.a)
                return w;
        }
        return null;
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

    // the sum of the laid-out groups (readings, tracking and weight included), so the hugged width never comes up
    // a few px short and wraps the last character onto its own line
    property real _natural: 0
    function measure() {
        let w = 0;
        for (let i = 0; i < segRep.count; i++) {
            const it = segRep.itemAt(i);
            if (it)
                w += it.implicitWidth;
        }
        _natural = w;
    }
    width: Math.min(maxWidth, Math.ceil(_natural) + 1)

    Repeater {
        id: segRep
        model: sent.segs
        onItemAdded: sent.measure()
        onItemRemoved: sent.measure()

        Item {
            id: seg

            required property var modelData
            readonly property bool lit: modelData.r !== "" && (sent.showRuby || hover.hovered)
            readonly property var entry: sent.wordAt(modelData)
            readonly property bool wordLit: entry !== null && sent.lit !== null && sent.lit.a === entry.a
            implicitWidth: Math.max(base.implicitWidth, modelData.r !== "" ? ruby.implicitWidth : 0)
            implicitHeight: sent.rubyH + base.implicitHeight
            width: implicitWidth
            height: implicitHeight
            onImplicitWidthChanged: sent.measure()

            // the hovered group lifts a faint pill, like a word in the reader. A word spans several segs: only its
            // ends overhang and round, so the pieces butt into one pill instead of overlapping into stripes.
            Rectangle {
                // from the word itself, not from wordLit, so the shape holds while the pill fades out
                readonly property bool head: seg.entry === null || seg.modelData.o <= seg.entry.a
                readonly property bool tail: seg.entry === null || seg.modelData.o + seg.modelData.t.length >= seg.entry.b
                anchors.fill: parent
                anchors.topMargin: -2
                anchors.bottomMargin: -2
                anchors.leftMargin: head ? -2 : 0
                anchors.rightMargin: tail ? -2 : 0
                topLeftRadius: head ? Motion.shapeExtraSmall : 0
                bottomLeftRadius: head ? Motion.shapeExtraSmall : 0
                topRightRadius: tail ? Motion.shapeExtraSmall : 0
                bottomRightRadius: tail ? Motion.shapeExtraSmall : 0
                color: Qt.alpha(sent.color, 0.1)
                opacity: (hover.hovered && seg.modelData.r !== "") || seg.wordLit ? 1 : 0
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
                enabled: seg.modelData.r !== "" || seg.entry !== null
                onHoveredChanged: {
                    if (seg.entry === null)
                        return;
                    if (hovered)
                        sent.wordEntered(seg.entry, seg);
                    else
                        sent.wordLeft(seg.entry);
                }
            }
            TapHandler {
                enabled: seg.entry !== null
                gesturePolicy: TapHandler.WithinBounds
                onTapped: sent.wordTapped(seg.entry, seg)
            }
        }
    }
}
