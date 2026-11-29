pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import qs
import qs.Components
import qs.Services

// A kanji's own entry, matching WordPopup's expressive editorial layout: full-bleed tonal top header with
// rounded-corner-masked bleeding glyph watermark, breadcrumb back bar, displayLarge glyph, meanings, stat pills,
// and a cookie9 ShapeBadge (JLPT or strokes), over connected tonal sections for readings, parts, and common words.
// WordPopup hosts it flush inside the card; a part opened from here keeps a trail back.
Item {
    id: pop
    clip: true

    property string ch: ""
    property bool shown: false
    property bool still: false
    signal closeRequested()

    // "loading" | "ready" | "none" | "offline"
    property string phase: "loading"
    property var info: null
    readonly property var k: info || ({})
    property var trail: []
    readonly property string activeChar: _last !== "" ? _last : ch
    readonly property real contentH: pageCol.implicitHeight

    readonly property bool hasReadings: (k.on || []).length > 0 || (k.kun || []).length > 0 || (k.share || []).length > 0
    readonly property bool hasParts: (k.parts || []).length > 0
    readonly property bool hasWords: (k.words || []).length > 0

    // Primary badge shown in the cookie9 seal: JLPT level preferred, else stroke count
    readonly property string sealText: k.jlpt ? ("N" + k.jlpt) : (k.strokes ? (k.strokes + "画") : "")
    readonly property bool hasSeal: phase === "ready" && sealText !== ""

    readonly property string breadcrumb: {
        if (trail.length === 0)
            return "Kanji";
        return "Kanji  ·  " + trail.concat([activeChar]).join(" › ");
    }

    function statNote(k) {
        const out = [];
        if (k.strokes && k.jlpt) out.push(k.strokes + "画");
        if (k.grade) out.push("Grade " + k.grade);
        if (k.freq) out.push("#" + k.freq);
        if (k.jouyou) out.push("常用");
        if (k.kentei) out.push("漢検 " + k.kentei);
        return out;
    }

    // `ch` is what the overlay asks for (a click on a headword glyph); a part opened from the card goes through
    // open(), which keeps the way back
    property string _last: ""
    onChChanged: {
        if (ch === "" || ch === _last)
            return;
        trail = [];
        load(ch);
    }
    function open(c, back) {
        if (c === _last)
            return;
        if (!back)
            trail = trail.concat([_last]);
        load(c);
    }
    function back() {
        if (trail.length === 0) {
            closeRequested();
            return;
        }
        const t = trail.slice();
        const prev = t.pop();
        trail = t;
        load(prev, true);
    }
    function load(c, quiet) {
        _last = c;
        phase = "loading";
        Lexicon.kanji(c, r => {
            if (c !== pop._last)
                return;
            if (r.error) {
                pop.phase = r.error === "yomitan-offline" ? "offline" : "none";
                return;
            }
            pop.info = r.kanji;
            pop.phase = "ready";
            swap.restart();
        });
    }
    onShownChanged: {
        if (!shown) {
            _last = "";
            trail = [];
            info = null;
        }
    }

    NumberAnimation {
        id: swap
        target: bodyCol
        property: "opacity"
        from: 0.25
        to: 1
        duration: Motion.medium1
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Motion.emphasizedDecelerate
    }

    SpringValue {
        id: sealPop
        target: pop.hasSeal && pop.shown ? 1 : 0.72
        instant: pop.still
        stiffness: 480
        ratio: 0.65
        epsilon: 0.005
        Component.onCompleted: value = target
    }

    Flickable {
        id: flick
        anchors.fill: parent
        contentWidth: width
        contentHeight: pageCol.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: pageCol
            width: flick.width
            spacing: 0

            // ================================================================
            // 1. FULL-BLEED EDITORIAL TOP HEADER
            // ================================================================
            Rectangle {
                id: headerBlock
                width: pageCol.width
                implicitHeight: headerCol.implicitHeight + 28
                topLeftRadius: Motion.shapeExtraLarge
                topRightRadius: Motion.shapeExtraLarge
                color: Colors.surface_container_highest

                // Oversized bleeding kanji watermark, masked to exact 28 px rounded top corners
                Item {
                    anchors.fill: parent
                    visible: pop.activeChar !== ""
                    layer.enabled: pop.shown && pop.activeChar !== ""
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: wmMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }
                    StyledText {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.rightMargin: -12
                        anchors.bottomMargin: -32
                        jp: true
                        emphasized: true
                        font.pixelSize: 136
                        color: Qt.alpha(Colors.on_surface, 0.06)
                        text: pop.activeChar
                    }
                }
                Rectangle {
                    id: wmMask
                    anchors.fill: parent
                    topLeftRadius: Motion.shapeExtraLarge
                    topRightRadius: Motion.shapeExtraLarge
                    visible: false
                    layer.enabled: true
                }

                ColumnLayout {
                    id: headerCol
                    x: 16
                    y: 12
                    width: parent.width - 32
                    spacing: 10

                    // Top breadcrumb bar
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        IconButton {
                            size: "xs"
                            icon: "arrow_back"
                            onClicked: pop.back()
                            Tooltip { text: pop.trail.length > 0 ? "Previous kanji" : "Back to word" }
                        }
                        StyledText {
                            Layout.fillWidth: true
                            jp: true
                            role: "labelLarge"
                            emphasized: true
                            color: Colors.on_surface_variant
                            elide: Text.ElideMiddle
                            text: pop.breadcrumb
                        }
                    }

                    // Hero glyph + meanings + cookie9 seal
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: 4
                        Layout.rightMargin: 4
                        spacing: 14

                        StyledText {
                            Layout.alignment: Qt.AlignVCenter
                            jp: true
                            emphasized: true
                            role: "displayLarge"
                            color: Colors.on_surface
                            text: pop.activeChar
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 6

                            StyledText {
                                Layout.fillWidth: true
                                visible: pop.phase === "ready" && text !== ""
                                role: "titleMedium"
                                emphasized: true
                                wrapMode: Text.Wrap
                                color: Colors.on_surface
                                text: (pop.k.meanings || []).join(", ")
                            }

                            Flow {
                                Layout.fillWidth: true
                                visible: pop.phase === "ready"
                                spacing: 4
                                Repeater {
                                    model: pop.k.char ? pop.statNote(pop.k) : []
                                    InfoPill {
                                        required property string modelData
                                        animate: !pop.still
                                        jp: true
                                        text: modelData
                                        container: Colors.surface_container
                                        content: Colors.on_surface_variant
                                    }
                                }
                            }
                        }

                        // Expressive cookie9 ShapeBadge for JLPT level or stroke count
                        ShapeBadge {
                            visible: pop.hasSeal
                            Layout.alignment: Qt.AlignVCenter
                            implicitWidth: 48
                            implicitHeight: 48
                            width: 48
                            height: 48
                            scale: sealPop.value
                            shapeRest: "cookie9"
                            shapeActive: "cookie9"
                            calmRest: false
                            color: pop.k.jlpt && pop.k.jlpt <= 2 ? Colors.tertiary_container
                                 : pop.k.jlpt ? Colors.secondary_container
                                 : Colors.primary_container
                            StyledText {
                                anchors.centerIn: parent
                                jp: true
                                role: "labelMedium"
                                emphasized: true
                                text: pop.sealText
                                color: pop.k.jlpt && pop.k.jlpt <= 2 ? Colors.on_tertiary_container
                                     : pop.k.jlpt ? Colors.on_secondary_container
                                     : Colors.on_primary_container
                                fadeColor: false
                            }
                        }
                    }
                }
            }

            // ================================================================
            // 2. PADDED BODY COLUMN (CONNECTED TONAL SECTIONS)
            // ================================================================
            Item {
                width: pageCol.width
                implicitHeight: bodyCol.implicitHeight + 28

                ColumnLayout {
                    id: bodyCol
                    x: 16
                    y: 14
                    width: parent.width - 32
                    spacing: 2

                    Collapse {
                        frameSpring: true
                        animate: !pop.still
                        open: pop.phase === "loading"
                        Layout.fillWidth: true
                        Item {
                            implicitHeight: 72
                            LoadingIndicator {
                                anchors.centerIn: parent
                                running: pop.shown && pop.phase === "loading"
                            }
                        }
                    }

                    Collapse {
                        frameSpring: true
                        animate: !pop.still
                        open: pop.phase === "none" || pop.phase === "offline"
                        Layout.fillWidth: true
                        Layout.topMargin: 8
                        Layout.bottomMargin: 8
                        StyledText {
                            horizontalAlignment: Text.AlignHCenter
                            color: Colors.on_surface_variant
                            text: pop.phase === "offline" ? "Open LibreWolf for kanji entries" : "No kanji entry for " + pop.activeChar
                        }
                    }

                    // ---- On'yomi / Kun'yomi ----
                    Collapse {
                        frameSpring: true
                        animate: !pop.still
                        open: pop.phase === "ready" && pop.hasReadings
                        Layout.fillWidth: true
                        Rectangle {
                            Appear {
                                frameSpring: true
                                shown: pop.phase === "ready"
                                delay: pop.still ? 0 : 0
                                lift: pop.still ? 0 : 10
                            }
                            implicitHeight: rd.implicitHeight + 24
                            topLeftRadius: Motion.shapeLargeIncreased
                            topRightRadius: Motion.shapeLargeIncreased
                            bottomLeftRadius: (!pop.hasParts && !pop.hasWords) ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall
                            bottomRightRadius: (!pop.hasParts && !pop.hasWords) ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall
                            color: Colors.surface

                            ColumnLayout {
                                id: rd
                                x: 14
                                y: 12
                                width: parent.width - 28
                                spacing: 8

                                Collapse {
                                    frameSpring: true
                                    animate: !pop.still
                                    open: (pop.k.on || []).length > 0
                                    Layout.fillWidth: true
                                    RowLayout {
                                        spacing: 10
                                        InfoPill {
                                            animate: !pop.still
                                            Layout.alignment: Qt.AlignTop
                                            text: "On"
                                            container: Colors.primary_container
                                            content: Colors.on_primary_container
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            Layout.alignment: Qt.AlignVCenter
                                            jp: true
                                            role: "bodyMedium"
                                            wrapMode: Text.Wrap
                                            color: Colors.on_surface
                                            text: (pop.k.on || []).join("、")
                                        }
                                    }
                                }

                                Collapse {
                                    frameSpring: true
                                    animate: !pop.still
                                    open: (pop.k.kun || []).length > 0 || (pop.k.share || []).length > 0
                                    Layout.fillWidth: true
                                    RowLayout {
                                        spacing: 10
                                        InfoPill {
                                            animate: !pop.still
                                            Layout.alignment: Qt.AlignTop
                                            text: "Kun"
                                            container: Colors.secondary_container
                                            content: Colors.on_secondary_container
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            Layout.alignment: Qt.AlignVCenter
                                            jp: true
                                            role: "bodyMedium"
                                            wrapMode: Text.Wrap
                                            color: Colors.on_surface
                                            // JPDB's readings carry how often each is used; KANJIDIC's are the plain list
                                            text: ((pop.k.share || []).length > 0 ? pop.k.share : (pop.k.kun || [])).join("、")
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---- Parts / Components (tap any kanji part to drill in) ----
                    Collapse {
                        frameSpring: true
                        animate: !pop.still
                        open: pop.phase === "ready" && pop.hasParts
                        Layout.fillWidth: true
                        Rectangle {
                            Appear {
                                frameSpring: true
                                shown: pop.phase === "ready"
                                delay: pop.still ? 0 : 50
                                lift: pop.still ? 0 : 10
                            }
                            implicitHeight: pt.implicitHeight + 24
                            topLeftRadius: !pop.hasReadings ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall
                            topRightRadius: !pop.hasReadings ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall
                            bottomLeftRadius: !pop.hasWords ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall
                            bottomRightRadius: !pop.hasWords ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall
                            color: Colors.surface

                            ColumnLayout {
                                id: pt
                                x: 14
                                y: 12
                                width: parent.width - 28
                                spacing: 8
                                StyledText {
                                    role: "labelMedium"
                                    emphasized: true
                                    preset: "eyebrow"
                                    color: Colors.primary
                                    text: "Components"
                                }
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Repeater {
                                        model: pop.k.parts || []
                                        Button {
                                            required property string modelData
                                            style: "tonal"
                                            size: "xs"
                                            enabled: /[㐀-鿿]/.test(modelData) && modelData !== pop.activeChar
                                            text: modelData
                                            onClicked: pop.open(modelData, false)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // ---- Common words with this kanji (mined words tinted by status) ----
                    Collapse {
                        frameSpring: true
                        animate: !pop.still
                        open: pop.phase === "ready" && pop.hasWords
                        Layout.fillWidth: true
                        Rectangle {
                            Appear {
                                frameSpring: true
                                shown: pop.phase === "ready"
                                delay: pop.still ? 0 : 100
                                lift: pop.still ? 0 : 10
                            }
                            implicitHeight: wd.implicitHeight + 24
                            topLeftRadius: (!pop.hasReadings && !pop.hasParts) ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall
                            topRightRadius: (!pop.hasReadings && !pop.hasParts) ? Motion.shapeLargeIncreased : Motion.shapeExtraSmall
                            bottomLeftRadius: Motion.shapeLargeIncreased
                            bottomRightRadius: Motion.shapeLargeIncreased
                            color: Colors.surface

                            ColumnLayout {
                                id: wd
                                x: 14
                                y: 12
                                width: parent.width - 28
                                spacing: 8
                                StyledText {
                                    role: "labelMedium"
                                    emphasized: true
                                    preset: "eyebrow"
                                    color: Colors.primary
                                    text: "Common words"
                                }
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Repeater {
                                        model: pop.k.words || []
                                        InfoPill {
                                            id: wp
                                            required property string modelData
                                            animate: !pop.still
                                            readonly property string st: {
                                                const m = (pop.k.mine || []).find(x => x.term === modelData);
                                                return m ? m.status : "";
                                            }
                                            jp: true
                                            text: modelData
                                            container: st === "known" ? Colors.primary_container
                                                     : st === "learning" ? Colors.secondary_container
                                                     : Colors.surface_container_high
                                            content: st === "known" ? Colors.on_primary_container
                                                   : st === "learning" ? Colors.on_secondary_container
                                                   : Colors.on_surface_variant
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
}
