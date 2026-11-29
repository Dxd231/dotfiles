import QtQuick
import qs
import qs.Components

// Japanese set vertically (tategaki, Zen Maru): characters run top to bottom, columns right to left, at most
// `maxRows` characters a column and `maxCols` columns (the rest elides into "…"). Long marks, dashes, brackets and
// Latin turn sideways; 、。 move to the top right of their cell and small kana nudge up and right, as vertical
// text sets them. A new text fades out, swaps and rises in.
Item {
    id: tt

    property string text
    property string role: "displaySmall"
    property bool emphasized: true
    property color color: Colors.on_surface
    property int maxRows: 10
    property int maxCols: 2
    readonly property real cell: Math.round(Typography.size(role) * 1.14)
    readonly property real colGap: Math.round(cell * 0.3)

    readonly property var columns: {
        let chars = Array.from(held.trim());
        const room = maxRows * maxCols;
        if (chars.length > room)
            chars = chars.slice(0, room - 1).concat(["…"]);
        // balanced columns (11 characters: 6 + 5, not 10 + a lone one)
        const per = Math.ceil(chars.length / Math.max(1, Math.ceil(chars.length / maxRows)));
        const out = [];
        for (let i = 0; i < chars.length; i += per)
            out.push(chars.slice(i, i + per));
        return out;
    }
    implicitWidth: columns.length > 0 ? columns.length * cell + (columns.length - 1) * colGap : 0
    implicitHeight: columns.length > 0 ? Math.max(...columns.map(c => c.length)) * cell : 0

    readonly property string _sideways: "ー－―—〜～…‥-~_()（）「」『』[]【】〈〉《》｛｝{}<>＜＞=＝"
    readonly property string _corner: "、。，．"
    readonly property string _small: "ぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮヵヶ"
    function _turn(ch) { return _sideways.indexOf(ch) >= 0 || /[A-Za-z0-9]/.test(ch); }

    // the text on screen: a new one waits for the fade-out
    property string held: text
    property real _k: 1
    onTextChanged: {
        if (held === "") {
            held = text;
            return;
        }
        swap.restart();
    }
    SequentialAnimation {
        id: swap
        NumberAnimation { target: tt; property: "_k"; to: 0; duration: Motion.expressiveFastEffectsDuration; easing.type: Easing.OutCubic }
        ScriptAction { script: tt.held = tt.text }
        NumberAnimation { target: tt; property: "_k"; to: 1; duration: Motion.expressiveDefaultEffectsDuration; easing.type: Easing.OutCubic }
    }
    opacity: _k
    transform: Translate { y: 12 * (1 - tt._k) }

    Repeater {
        model: tt.columns
        Column {
            required property var modelData
            required property int index
            // the first column on the right
            x: tt.implicitWidth - (index + 1) * tt.cell - index * tt.colGap
            Repeater {
                model: modelData
                Item {
                    required property string modelData
                    width: tt.cell
                    height: tt.cell
                    StyledText {
                        anchors.centerIn: parent
                        role: tt.role
                        emphasized: tt.emphasized
                        jp: true
                        color: tt.color
                        text: modelData
                        rotation: tt._turn(modelData) ? 90 : 0
                        transform: Translate {
                            readonly property real k: tt._corner.indexOf(modelData) >= 0 ? 0.5 : tt._small.indexOf(modelData) >= 0 ? 0.1 : 0
                            x: tt.cell * k
                            y: -tt.cell * k
                        }
                    }
                }
            }
        }
    }
}
