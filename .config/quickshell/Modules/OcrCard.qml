pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// What an OCR run is doing and found: a card at the bottom of the screen with the crop, the text
// (already on the clipboard and sent to the Texthooker UI), buttons to read the same crop with the
// other engine, and the last few results to copy again. It never takes keyboard focus, so a game
// keeps its input; it hides itself after a while unless the pointer is on it.
PanelWindow {
    id: win

    // false while Lazy is still building this view (shell.qml), so it sees the open as a change
    property bool armed: true
    readonly property bool wanted: armed && (Ocr.phase === "warming" || Ocr.phase === "running" || Ocr.phase === "done" || Ocr.phase === "error")
    readonly property bool historyOpen: Ocr.historyOpen
    property bool copied: false

    anchors { bottom: true; left: true; right: true }
    // room for the dictionary card above the text
    implicitHeight: 900
    exclusiveZone: -1
    color: "transparent"
    WlrLayershell.namespace: "quickshell:ocrcard"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    visible: wanted || card.appear > 0.01
    mask: Region {
        item: card
        Region { item: popMask }
    }

    // ---- dictionary lookups: the text is cut into words; resting on one opens its Yomitan card ----
    // opens ~150 ms after the pointer rests on a word, closes 500 ms after it leaves both word and card;
    // a click on a word (or the pin) keeps the card until a click elsewhere on the card
    property var toks: []
    property var hoverTok: null
    property var popTok: null
    property bool popOpen: false
    property bool popPinned: false
    property var _cand: null
    property var _pending: null
    property rect popAnchor: Qt.rect(0, 0, 0, 0)
    readonly property var lit: popOpen ? popTok : hoverTok

    property string _tokText: ""
    function retoken() {
        const text = Ocr.phase === "done" && Ocr.result ? Ocr.result.text : "";
        if (text === _tokText)
            return;
        _tokText = text;
        closeWord();
        toks = [];
        hoverTok = null;
        hoverEntry = null;
        if (text === "")
            return;
        Lexicon.segmentText(text, rows => {
            if (!Ocr.result || Ocr.result.text !== text)
                return;
            const out = [];
            let pos = 0;
            for (const row of rows) {
                for (const t of row) {
                    const i = text.indexOf(t.s, pos);
                    if (i < 0)
                        continue;
                    pos = i + t.s.length;
                    if (t.k === "word" && t.sound !== true)
                        out.push({ tok: t, a: i, b: pos });
                }
            }
            win.toks = out;
        });
    }
    function tokenAt(pos) {
        for (const e of toks) {
            if (pos >= e.a && pos < e.b)
                return e;
        }
        return null;
    }
    // the word under a point of the text box, if the point is on its glyphs
    function probe(p) {
        let hit = null;
        if (p && toks.length > 0) {
            let i = textEdit.positionAt(p.x, p.y);
            const r = textEdit.positionToRectangle(i);
            if (p.x < r.x)
                i--;
            const c = textEdit.positionToRectangle(Math.max(0, i));
            if (p.y >= c.y && p.y < c.y + c.height)
                hit = tokenAt(i);
        }
        if (hit === hoverEntry || (hit && hoverEntry && hit.a === hoverEntry.a))
            return;
        hoverEntry = hit;
        hoverTok = hit ? hit.tok : null;
        if (hit) {
            closeTimer.stop();
            if (!popPinned) {
                _cand = hit;
                openTimer.interval = popOpen ? 0 : 150;
                openTimer.restart();
            }
        } else {
            openTimer.stop();
            if (!popPinned && popOpen)
                closeTimer.restart();
        }
    }
    property var hoverEntry: null
    function showWord(e) {
        _pending = e;
        capTimer.restart();
        Lexicon.define(e.tok, () => {
            if (win._pending === e)
                win._commit(e);
        });
    }
    function _commit(e) {
        capTimer.stop();
        _pending = null;
        const r = textEdit.positionToRectangle(e.a);
        const m = textEdit.mapToItem(win.contentItem, r.x, r.y);
        popAnchor = Qt.rect(m.x, m.y, 0, r.height);
        popTok = e.tok;
        popOpen = true;
    }
    function closeWord() {
        capTimer.stop();
        openTimer.stop();
        closeTimer.stop();
        _pending = null;
        _cand = null;
        popOpen = false;
        popPinned = false;
    }
    Timer {
        id: openTimer
        onTriggered: if (win._cand) win.showWord(win._cand)
    }
    Timer {
        id: closeTimer
        interval: 500
        onTriggered: if (!popup.hovered) win.closeWord()
    }
    Timer {
        id: capTimer
        interval: 450
        onTriggered: if (win._pending) win._commit(win._pending)
    }
    Connections {
        target: Ocr
        function onResultChanged() { win.retoken(); }
        function onPhaseChanged() { win.retoken(); }
    }

    onWantedChanged: {
        copied = false;
        if (wanted) {
            hideTimer.restart();
        } else {
            hideTimer.stop();
            Ocr.historyOpen = false;
        }
    }
    Connections {
        target: Ocr
        function onPhaseChanged() {
            win.copied = false;
            if (Ocr.phase === "done" || Ocr.phase === "error")
                hideTimer.restart();
        }
    }
    Timer {
        id: hideTimer
        interval: 12000
        onTriggered: {
            if (hover.hovered || win.historyOpen || win.popOpen)
                restart();
            else
                Ocr.dismiss();
        }
    }

    Elevation {
        x: card.x
        y: card.y
        width: card.width
        height: card.height
        radius: card.radius
        level: hover.hovered ? 3 : 2
        opacity: card.opacity
        scale: card.scale
        transformOrigin: Item.Bottom
    }

    Rectangle {
        id: card
        width: 596
        // follows its content frame by frame: the parts inside already spring (Collapse, the history list),
        // and a second spring here lagged behind them, so rows spilled out while the list opened
        height: body.implicitHeight + 28
        anchors.horizontalCenter: parent.horizontalCenter
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_high
        SpringValue { id: appearS; target: win.wanted ? 1 : 0; stiffness: 380; ratio: 0.8 }
        readonly property real appear: appearS.value
        y: win.height - height - 28 + (1 - appear) * 40
        opacity: Math.max(0, Math.min(1, appear * 1.6))
        scale: 0.92 + 0.08 * appear
        transformOrigin: Item.Bottom

        HoverHandler { id: hover }
        TapHandler { onTapped: if (win.popPinned) win.closeWord() }

        ColumnLayout {
            id: body
            x: 14
            y: 14
            width: parent.width - 28
            spacing: 12

            // ---- state-reactive header slab: crop, status, speed/device pills, close ----
            Rectangle {
                id: headerSlab
                readonly property bool isErr: Ocr.phase === "error"
                readonly property bool isBusy: Ocr.phase === "warming" || Ocr.phase === "running"
                readonly property color fg: isErr ? Colors.on_error_container
                    : isBusy ? Colors.on_tertiary_container : Colors.on_primary_container
                Layout.fillWidth: true
                implicitHeight: headerRow.implicitHeight + 20
                radius: Motion.shapeLarge
                color: isErr ? Colors.error_container
                    : isBusy ? Colors.tertiary_container : Colors.primary_container
                Behavior on color { ColorFade {} }

                RowLayout {
                    id: headerRow
                    anchors.fill: parent
                    anchors.margins: 10
                    spacing: 12

                    ClippingRectangle {
                        id: thumb
                        readonly property var rect: Ocr.current ? Ocr.current.rect : null
                        // as wide as the crop is, so a tall strip isn't cut to a sliver
                        SpringValue {
                            id: thumbW
                            target: thumb.rect ? Math.max(44, Math.min(168, 60 * thumb.rect[2] / Math.max(1, thumb.rect[3]))) : 96
                            stiffness: 600
                            ratio: 0.85
                            Component.onCompleted: value = target
                        }
                        Layout.preferredWidth: Math.max(0, thumbW.value)
                        Layout.preferredHeight: 60
                        radius: Motion.shapeMedium
                        color: Colors.surface_container_highest
                        Image {
                            anchors.fill: parent
                            opacity: thumb.rect ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { Fade {} }
                            source: !!thumb.rect && Ocr.current ? "file://" + Ocr.current.path : ""
                            sourceClipRect: thumb.rect ? Qt.rect(thumb.rect[0], thumb.rect[1], thumb.rect[2], thumb.rect[3]) : Qt.rect(0, 0, 0, 0)
                            fillMode: Image.PreserveAspectFit
                            cache: false
                            asynchronous: true
                        }
                        LoadingIndicator {
                            anchors.centerIn: parent
                            width: 40
                            height: 40
                            opacity: headerSlab.isBusy ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { Fade {} }
                            running: visible && win.visible
                        }
                        Icon {
                            anchors.centerIn: parent
                            size: 24
                            opacity: !thumb.rect && !headerSlab.isBusy ? 1 : 0
                            visible: opacity > 0
                            Behavior on opacity { Fade {} }
                            name: headerSlab.isErr ? "error" : "crop_free"
                            color: headerSlab.isErr ? Colors.error : Colors.on_surface_variant
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 4
                        StyledText {
                            Layout.fillWidth: true
                            role: "titleMedium"
                            emphasized: true
                            preset: "editorial"
                            color: headerSlab.fg
                            text: Ocr.phase === "warming" ? "Loading " + Ocr.engineLabel(Ocr.current ? Ocr.current.engine : "paddle") + "…"
                                : Ocr.phase === "running" ? "Reading…"
                                : Ocr.phase === "error" ? "Could not read"
                                : Ocr.result && Ocr.result.text === "" ? "No text found" : "Copied"
                        }
                        StyledText {
                            Layout.fillWidth: true
                            visible: Ocr.phase === "warming"
                            role: "bodySmall"
                            color: headerSlab.fg
                            opacity: 0.82
                            elide: Text.ElideRight
                            text: "The first read after a while takes a few seconds"
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            visible: Ocr.phase === "done" && !!Ocr.result
                            InfoPill {
                                container: Colors.primary
                                content: Colors.on_primary
                                text: Ocr.result ? Ocr.engineLabel(Ocr.result.engine) : ""
                            }
                            InfoPill {
                                visible: !!Ocr.result && Ocr.result.ms > 0
                                container: Colors.surface_container_highest
                                content: Colors.on_surface
                                text: Ocr.result ? Ocr.result.ms + " ms" : ""
                            }
                            InfoPill {
                                readonly property string dev: !Ocr.result ? "" : (Ocr.result.engine === "manga" ? Ocr.mangaDevice : Ocr.paddleDevice)
                                visible: dev !== ""
                                container: Colors.secondary_container
                                content: Colors.on_secondary_container
                                text: dev.toUpperCase()
                            }
                            InfoPill {
                                visible: Ocr.hookerSent && !!Ocr.result && Ocr.result.text !== ""
                                container: Colors.tertiary_container
                                content: Colors.on_tertiary_container
                                text: "Texthooker"
                            }
                        }
                    }
                    IconButton {
                        Layout.alignment: Qt.AlignTop
                        icon: "close"
                        size: "xs"
                        onClicked: Ocr.dismiss()
                        Tooltip { text: "Dismiss" }
                    }
                }
            }

            // ---- the text ----
            Collapse {
                open: Ocr.phase === "done" && !!Ocr.result && Ocr.result.text !== ""
                frameSpring: true
                Layout.fillWidth: true
                Rectangle {
                    // whole lines only (at most four), so a line is never cut in half at the edge
                    implicitHeight: Math.max(64, Math.min(textEdit.contentHeight, 4 * textEdit.contentHeight / Math.max(1, textEdit.lineCount)) + 24)
                    radius: Motion.shapeLarge
                    color: Colors.surface
                    clip: true
                    Flickable {
                        id: textFlick
                        anchors.fill: parent
                        anchors.margins: 12
                        // the text wraps at the box's width and only scrolls vertically
                        contentWidth: width
                        contentHeight: textEdit.contentHeight
                        boundsBehavior: Flickable.StopAtBounds
                        flickableDirection: Flickable.VerticalFlick
                        clip: true
                        FontMetrics { id: fm; font: textEdit.font }
                        // the word under the pointer (or the open card) gets a crisp tonal pill behind it
                        Repeater {
                            model: win.lit ? textEdit.litRects(win.lit) : []
                            Rectangle {
                                required property var modelData
                                x: modelData.x - 3
                                y: modelData.y
                                width: modelData.w + 6
                                height: modelData.h
                                radius: Motion.shapeSmall
                                color: win.popOpen ? Colors.primary_container : Colors.secondary_container
                            }
                        }
                        TextEdit {
                            id: textEdit
                            // the rectangles a token covers: one per line it spans
                            function litRects(tok) {
                                const e = win.toks.find(t => t.tok === tok);
                                if (!e)
                                    return [];
                                const out = [];
                                for (let i = e.a; i < e.b; i++) {
                                    const r = positionToRectangle(i);
                                    const w = fm.advanceWidth(text.charAt(i));
                                    const last = out[out.length - 1];
                                    if (last && Math.abs(last.y - r.y) < 2)
                                        last.w = r.x + w - last.x;
                                    else
                                        out.push({ x: r.x, y: r.y, w: w, h: r.height });
                                }
                                return out;
                            }
                            width: textFlick.width
                            readOnly: true
                            selectByMouse: true
                            wrapMode: TextEdit.Wrap
                            color: Colors.on_surface
                            selectionColor: Colors.primary
                            selectedTextColor: Colors.on_primary
                            font.family: Typography.familyJp
                            font.pixelSize: Typography.size("titleLarge")
                            font.weight: Typography.weight("titleLarge", true)
                            text: Ocr.result ? Ocr.result.text : ""
                            HoverHandler {
                                onPointChanged: win.probe(point.position)
                                onHoveredChanged: if (!hovered) win.probe(null)
                            }
                            TapHandler {
                                onTapped: {
                                    if (win.hoverEntry) {
                                        win.popPinned = true;
                                        if (!win.popOpen || win.popTok !== win.hoverEntry.tok)
                                            win.showWord(win.hoverEntry);
                                    } else {
                                        win.closeWord();
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Collapse {
                open: Ocr.phase === "error"
                frameSpring: true
                Layout.fillWidth: true
                Rectangle {
                    implicitHeight: errText.implicitHeight + 24
                    radius: Motion.shapeLarge
                    color: Colors.error_container
                    StyledText {
                        id: errText
                        anchors.fill: parent
                        anchors.margins: 12
                        role: "bodyMedium"
                        color: Colors.on_error_container
                        wrapMode: Text.WordWrap
                        text: Ocr.errorText
                    }
                }
            }

            // ---- re-read with the other engine, copy again, history ----
            Collapse {
                open: Ocr.phase === "done" || Ocr.phase === "error"
                frameSpring: true
                Layout.fillWidth: true
                RowLayout {
                    spacing: 8
                    // which engine read it, and a re-read with the other: a single-select connected group
                    Row {
                        spacing: 2
                        Repeater {
                            model: [
                                { k: "manga", t: "Manga", i: "comic_bubble", p: "first" },
                                { k: "paddle", t: "General", i: "text_fields", p: "last" }
                            ]
                            ConnectedButton {
                                required property var modelData
                                position: modelData.p
                                text: modelData.t
                                icon: modelData.i
                                showCheck: false
                                selected: Ocr.current ? Ocr.current.engine === modelData.k : false
                                iconFilled: selected
                                enabled: !!Ocr.current && !Ocr.busy
                                onClicked: if (!selected) Ocr.rerun(modelData.k)
                            }
                        }
                    }
                    Item { Layout.fillWidth: true }
                    IconButton {
                        icon: "history"
                        style: "tonal"
                        size: "xs"
                        checkable: true
                        checked: win.historyOpen
                        enabled: Ocr.history.length > 0
                        onClicked: Ocr.historyOpen = !Ocr.historyOpen
                        Tooltip { text: win.historyOpen ? "Hide history" : "Recent reads" }
                    }
                    Collapse {
                        horizontal: true
                        open: Ocr.phase === "done" && !!Ocr.result && Ocr.result.text !== ""
                        frameSpring: true
                        Button {
                            size: "xs"
                            style: "filled"
                            icon: win.copied ? "check" : "content_copy"
                            text: win.copied ? "Copied" : "Copy"
                            onClicked: {
                                Ocr.copyText(Ocr.result.text);
                                win.copied = true;
                            }
                        }
                    }
                }
            }

            // ---- the last few results ----
            Item {
                id: historyWrap
                Layout.fillWidth: true
                Layout.preferredHeight: Math.max(0, historyWrap.shown)
                readonly property real shown: hSpring.value
                SpringValue {
                    id: hSpring
                    target: win.historyOpen ? historyList.implicitHeight : 0
                    stiffness: 380
                    ratio: 0.8
                    Component.onCompleted: value = target
                }
                visible: historyWrap.shown > 0.5 || win.historyOpen
                clip: true
                opacity: win.historyOpen ? 1 : 0
                Behavior on opacity { Fade {} }
                ColumnLayout {
                    id: historyList
                    width: parent.width
                    spacing: 2
                    Repeater {
                        id: histRep
                        model: Math.min(5, Ocr.history.length)
                        delegate: Rectangle {
                            id: hrow
                            required property int index
                            readonly property var h: Ocr.history[index]
                            readonly property bool isFirst: index === 0
                            readonly property bool isLast: index === histRep.count - 1
                            Layout.fillWidth: true
                            Layout.preferredHeight: 42
                            topLeftRadius: isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall
                            topRightRadius: isFirst ? Motion.shapeLarge : Motion.shapeExtraSmall
                            bottomLeftRadius: isLast ? Motion.shapeLarge : Motion.shapeExtraSmall
                            bottomRightRadius: isLast ? Motion.shapeLarge : Motion.shapeExtraSmall
                            color: rowHover.hovered ? Colors.surface_container_highest : Colors.surface
                            Behavior on color { ColorFade {} }
                            HoverHandler { id: rowHover }
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 12
                                anchors.rightMargin: 10
                                spacing: 8
                                StyledText {
                                    Layout.fillWidth: true
                                    jp: true
                                    role: "bodyLarge"
                                    emphasized: true
                                    color: Colors.on_surface
                                    elide: Text.ElideRight
                                    text: hrow.h ? hrow.h.text.replace(/\n/g, " ") : ""
                                }
                                InfoPill {
                                    visible: !!hrow.h
                                    container: hrow.h && hrow.h.engine === "manga" ? Colors.primary_container : Colors.secondary_container
                                    content: hrow.h && hrow.h.engine === "manga" ? Colors.on_primary_container : Colors.on_secondary_container
                                    text: hrow.h ? (hrow.h.engine === "manga" ? "Manga" : "General") : ""
                                }
                                StyledText {
                                    role: "labelSmall"
                                    color: Colors.on_surface_variant
                                    text: hrow.h ? Qt.formatTime(new Date(hrow.h.ts), "HH:mm") : ""
                                }
                                Icon {
                                    size: 18
                                    name: "content_copy"
                                    color: Colors.primary
                                    opacity: rowHover.hovered ? 1 : 0
                                    Behavior on opacity { Fade {} }
                                }
                            }
                            TapHandler {
                                onTapped: {
                                    if (hrow.h) {
                                        Ocr.copyText(hrow.h.text);
                                        if (Ocr.toast)
                                            Ocr.toast.showToast("Copied again");
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // what the pointer can reach of the dictionary card
    Item {
        id: popMask
        x: popup.x
        y: popup.y
        width: popup.visible ? popup.width : 0
        height: popup.visible ? popup.height : 0
    }
    WordPopup {
        id: popup

        readonly property rect a: win.popAnchor
        readonly property real roomAbove: a.y - 20
        readonly property real roomBelow: win.height - (a.y + a.height) - 20
        // a card that cannot fit above the word goes below it; locked once settled so expanding never flips away from the mouse
        property bool _flipLocked: false
        property bool _latchedFlip: false
        readonly property bool flip: _flipLocked ? _latchedFlip : (height > roomAbove && roomBelow > roomAbove)
        readonly property real chosenRoom: flip ? roomBelow : roomAbove
        onSettledChanged: {
            if (settled && shown && !_flipLocked) {
                _latchedFlip = height > roomAbove && roomBelow > roomAbove;
                _flipLocked = true;
            } else if (!settled) {
                _flipLocked = false;
            }
        }
        onShownChanged: if (!shown) _flipLocked = false

        lookupOnly: true
        tok: win.popTok
        ctx: null
        shown: win.popOpen
        pinned: win.popPinned
        below: flip
        width: 420
        maxCardH: Math.max(260, chosenRoom)
        maxBodyH: Math.max(120, Math.min(420, chosenRoom - 260))
        x: Math.max(12, Math.min(a.x - width / 2, win.width - width - 12))
        y: Math.max(12, Math.min(win.height - height - 12, flip ? a.y + a.height + 8 : a.y - height - 8))

        onHoveredChanged: {
            if (hovered)
                closeTimer.stop();
            else if (!win.popPinned && win.popOpen)
                closeTimer.restart();
        }
        onPinToggled: {
            if (win.popPinned)
                win.closeWord();
            else
                win.popPinned = true;
        }
        onKanjiOpened: win.popPinned = true
        onAltsOpened: win.popPinned = true
        onCloseRequested: win.closeWord()
    }
}
