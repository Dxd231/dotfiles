pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Region picker for OCR. The focused monitor is frozen (the picture is what gets read), dimmed, and a
// rounded window of it stays bright where you select. Works with the mouse, and entirely from the
// keyboard for fullscreen games: arrows move the box, Alt+arrows resize it, Tab cycles presets
// (last region, dialogue strip, right-hand column, whole screen), Enter reads, R repeats the last
// region at once. The tips sit behind the "?" button.
PanelWindow {
    id: win

    // false while Lazy is still building this view (shell.qml), so it sees the open as a change
    property bool armed: true
    readonly property bool active: Ocr.phase === "selecting" && armed
    // the window has no size yet the moment it is shown, the screen always does
    readonly property real sw: win.screen ? win.screen.width : win.width
    readonly property real sh: win.screen ? win.screen.height : win.height
    // the selection, in logical pixels (targets; the shown box springs after them)
    property real selX: 0
    property real selY: 0
    property real selW: 0
    property real selH: 0
    property bool hasSel: false
    property string choice: "auto"       // auto | manga | paddle
    property bool helpOpen: false
    property bool dragging: false
    property int presetIndex: -1
    // dialogue-box awareness: a box the user hasn't moved yet may still jump to a detected block
    property bool touched: false
    property bool blocksOn: true
    property bool wantDialogue: false
    property int hoverBlock: -1
    property int blockIndex: -1
    readonly property real imgScale: frozenImg.sourceSize.width > 0 && win.width > 0 ? frozenImg.sourceSize.width / win.width : 1
    readonly property string autoEngine: Ocr.pick(selW, selH)
    readonly property string engineNow: choice === "auto" ? autoEngine : choice

    screen: Quickshell.screens.find(s => s.name === Ocr.monitor) ?? Quickshell.screens[0]
    WlrLayershell.namespace: "quickshell:ocr"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    anchors { top: true; bottom: true; left: true; right: true }
    exclusiveZone: -1
    color: "transparent"
    visible: active || scene.opacity > 0.01

    // ---- the box ----
    function setRect(x, y, w, h) {
        w = Math.max(24, Math.min(win.sw, w));
        h = Math.max(24, Math.min(win.sh, h));
        selX = Math.max(0, Math.min(win.sw - w, x));
        selY = Math.max(0, Math.min(win.sh - h, y));
        selW = w;
        selH = h;
        hasSel = true;
    }
    function presets() {
        const W = win.sw, H = win.sh;
        const out = [];
        const mine = Ocr.windowRegion ? Ocr.windowRegion : Ocr.lastRegion;
        if (mine)
            out.push(mine);
        out.push({ x: W * 0.1, y: H * 0.66, w: W * 0.8, h: H * 0.27 });   // dialogue strip
        out.push({ x: W * 0.58, y: H * 0.06, w: W * 0.36, h: H * 0.88 });  // a column of vertical text
        out.push({ x: 0, y: 0, w: W, h: H });                               // everything
        return out;
    }
    function blockAt(x, y) {
        let best = -1, area = 1e12;
        Ocr.blocks.forEach((b, i) => {
            if (x >= b.x && x <= b.x + b.w && y >= b.y && y <= b.y + b.h && b.w * b.h < area) {
                best = i;
                area = b.w * b.h;
            }
        });
        return best;
    }
    function selectBlock(i) {
        const b = Ocr.blocks[i];
        if (!b)
            return;
        blockIndex = i;
        presetIndex = -1;
        touched = true;
        setRect(b.x, b.y, b.w, b.h);
    }
    function dialogueIndex() { return Ocr.blocks.findIndex(b => b.dialogue); }
    // D: the detected dialogue box (asking for detection first if it has not run)
    function jumpDialogue() {
        const i = dialogueIndex();
        if (i >= 0) {
            selectBlock(i);
        } else if (Ocr.detecting) {
            wantDialogue = true;
        } else if (Ocr.blocks.length === 0) {
            wantDialogue = true;
            Ocr.detect();
        }
    }
    function stepBlock(dir) {
        if (Ocr.blocks.length === 0) {
            if (!Ocr.detecting)
                Ocr.detect();
            return;
        }
        const n = Ocr.blocks.length;
        selectBlock(((blockIndex < 0 ? (dir > 0 ? -1 : 0) : blockIndex) + dir + n) % n);
    }
    Connections {
        target: Ocr
        function onBlocksChanged() {
            win.hoverBlock = -1;
            win.blockIndex = -1;
            if (!win.active || Ocr.blocks.length === 0)
                return;
            const i = win.dialogueIndex();
            // an untouched box with nothing remembered for this window snaps to the dialogue box
            if (i >= 0 && (win.wantDialogue || (!win.touched && !Ocr.windowRegion)))
                win.selectBlock(i);
            win.wantDialogue = false;
        }
    }
    function cyclePreset(dir) {
        const list = presets();
        presetIndex = (presetIndex + dir + list.length) % list.length;
        const p = list[presetIndex];
        setRect(p.x, p.y, p.w, p.h);
    }
    function confirm() {
        if (!hasSel)
            return;
        Ocr.confirm({ x: selX, y: selY, w: selW, h: selH }, imgScale, choice);
    }
    onActiveChanged: {
        if (active) {
            choice = "auto";
            helpOpen = false;
            dragging = false;
            touched = false;
            blocksOn = true;
            wantDialogue = false;
            hoverBlock = -1;
            blockIndex = -1;
            presetIndex = -1;
            cyclePreset(1);
            keys.forceActiveFocus();
        }
    }

    // ---- the picture ----
    Item {
        id: scene
        anchors.fill: parent
        opacity: win.active ? 1 : 0
        Behavior on opacity { Fade { speed: "fast" } }

        Image {
            id: frozenImg
            anchors.fill: parent
            source: Ocr.frozen !== "" && (win.active || scene.opacity > 0.01) ? "file://" + Ocr.frozen : ""
            cache: false
            fillMode: Image.Stretch
        }
        Rectangle {
            anchors.fill: parent
            color: "black"
            opacity: 0.55
        }

        // detected text blocks: soft tints (no outlines); the hovered or chosen one is brighter
        Repeater {
            model: win.blocksOn ? Ocr.blocks.length : 0
            delegate: Rectangle {
                id: blk
                required property int index
                readonly property var b: Ocr.blocks[index]
                readonly property bool lit: win.hoverBlock === index || win.blockIndex === index
                x: b ? b.x : 0
                y: b ? b.y : 0
                width: b ? b.w : 0
                height: b ? b.h : 0
                radius: Motion.shapeMedium
                color: Qt.alpha(Colors.primary, lit ? 0.3 : 0.14)
                Behavior on color { ColorFade {} }
                // the blocks come up one after another, left to right in reading order
                property bool bornOn: false
                SpringValue { id: bornS; target: blk.bornOn ? 1 : 0; stiffness: 380; ratio: 0.8 }
                SpringValue { id: blkScaleS; target: blk.lit ? 1.015 : 1; stiffness: 700; ratio: 0.8; Component.onCompleted: value = 1 }
                Timer {
                    interval: 30 + Math.min(blk.index, 20) * 25
                    running: true
                    onTriggered: blk.bornOn = true
                }
                opacity: Math.max(0, Math.min(1, bornS.value * 1.6))
                scale: blkScaleS.value * (0.9 + 0.1 * bornS.value)
                Rectangle {
                    visible: !!blk.b && blk.b.dialogue
                    x: 8
                    y: -height / 2
                    height: 22
                    width: dlgText.implicitWidth + 18
                    radius: Motion.shapeMedium
                    color: Colors.primary
                    StyledText {
                        id: dlgText
                        anchors.centerIn: parent
                        role: "labelMedium"
                        emphasized: true
                        preset: "badge"
                        color: Colors.on_primary
                        text: "Dialogue"
                    }
                }
            }
        }

        // the bright window: the same picture, clipped to the rounded selection
        ClippingRectangle {
            id: box
            x: win.dx
            y: win.dy
            width: win.dw
            height: win.dh
            radius: Motion.shapeLargeIncreased
            color: "transparent"
            opacity: win.hasSel ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { Fade {} }
            Image {
                x: -box.x
                y: -box.y
                width: win.sw
                height: win.sh
                source: frozenImg.source
                cache: false
                fillMode: Image.Stretch
            }
            Rectangle {
                anchors.fill: parent
                color: Qt.alpha(Colors.primary, 0.1)
            }
        }
        // corner dots
        Repeater {
            model: 4
            delegate: Rectangle {
                required property int index
                width: 16
                height: 16
                radius: Motion.shapeSmall
                color: Colors.primary
                visible: scale > 0.01
                x: win.dx + (index % 2) * win.dw - 8
                y: win.dy + Math.floor(index / 2) * win.dh - 8
                SpringValue { id: cornerS; target: win.hasSel ? (win.dragging ? 1.25 : 1) : 0; stiffness: 700; ratio: 0.75 }
                scale: Math.max(0, cornerS.value)
            }
        }
        // size readout
        Rectangle {
            opacity: win.hasSel ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { Fade {} }
            x: win.dx + 10
            y: Math.max(8, win.dy - height - 8)
            height: 26
            width: sizeText.implicitWidth + 24
            radius: Motion.shapeMedium
            color: Colors.inverse_surface
            StyledText {
                id: sizeText
                anchors.centerIn: parent
                color: Colors.inverse_on_surface
                role: "labelMedium"
                emphasized: true
                preset: "clock"
                text: Math.round(win.selW * win.imgScale) + " × " + Math.round(win.selH * win.imgScale) + "  ·  " + (win.engineNow === "manga" ? "Manga" : "General")
            }
        }
    }

    // the shown box follows the target on a 100 Hz spring, except while the mouse is dragging it
    SpringValue { id: dxS; target: win.selX; stiffness: 700; ratio: 0.85 }
    SpringValue { id: dyS; target: win.selY; stiffness: 700; ratio: 0.85 }
    SpringValue { id: dwS; target: win.selW; stiffness: 700; ratio: 0.85 }
    SpringValue { id: dhS; target: win.selH; stiffness: 700; ratio: 0.85 }
    onDraggingChanged: {
        if (!dragging) {
            dxS.value = selX;
            dyS.value = selY;
            dwS.value = selW;
            dhS.value = selH;
            pill.snap();
        }
    }
    readonly property real dx: win.dragging ? selX : dxS.value
    readonly property real dy: win.dragging ? selY : dyS.value
    readonly property real dw: win.dragging ? selW : dwS.value
    readonly property real dh: win.dragging ? selH : dhS.value

    // ---- mouse: drag a new box, move it, or pull a corner ----
    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: win.active
        hoverEnabled: true
        cursorShape: Qt.CrossCursor
        property string mode: ""
        property real px: 0
        property real py: 0
        property var start: ({ x: 0, y: 0, w: 0, h: 0 })
        property var before: ({ x: 0, y: 0, w: 0, h: 0 })

        function corner(x, y) {
            const cs = [[win.selX, win.selY], [win.selX + win.selW, win.selY], [win.selX, win.selY + win.selH], [win.selX + win.selW, win.selY + win.selH]];
            for (let i = 0; i < 4; i++) {
                if (Math.hypot(x - cs[i][0], y - cs[i][1]) <= 18)
                    return i;
            }
            return -1;
        }
        property bool moved: false
        onPressed: m => {
            win.helpOpen = false;
            moved = false;
            win.dragging = true;
            px = m.x;
            py = m.y;
            before = { x: win.selX, y: win.selY, w: win.selW, h: win.selH };
            const c = win.hasSel ? corner(m.x, m.y) : -1;
            if (c >= 0) {
                mode = "c" + c;
                start = before;
            } else if (win.hasSel && m.x >= win.selX && m.x <= win.selX + win.selW && m.y >= win.selY && m.y <= win.selY + win.selH) {
                mode = "move";
                start = before;
            } else {
                mode = "new";
                win.selX = m.x;
                win.selY = m.y;
                win.selW = 1;
                win.selH = 1;
                win.hasSel = true;
                start = { x: m.x, y: m.y, w: 1, h: 1 };
            }
            win.presetIndex = -1;
        }
        onPositionChanged: m => {
            if (!pressed) {
                win.hoverBlock = win.blocksOn ? win.blockAt(m.x, m.y) : -1;
                return;
            }
            const dx = m.x - px, dy = m.y - py;
            if (Math.abs(dx) + Math.abs(dy) > 4)
                moved = true;
            win.touched = true;
            if (mode === "move") {
                win.setRect(start.x + dx, start.y + dy, start.w, start.h);
            } else if (mode === "new") {
                win.selX = Math.max(0, Math.min(px, m.x));
                win.selY = Math.max(0, Math.min(py, m.y));
                win.selW = Math.min(win.sw, Math.max(px, m.x)) - win.selX;
                win.selH = Math.min(win.sh, Math.max(py, m.y)) - win.selY;
            } else if (mode.charAt(0) === "c") {
                const c = Number(mode.charAt(1));
                const left = c % 2 === 0, top = c < 2;
                const fixedX = left ? start.x + start.w : start.x;
                const fixedY = top ? start.y + start.h : start.y;
                const nx = Math.max(0, Math.min(win.sw, (left ? start.x : start.x + start.w) + dx));
                const ny = Math.max(0, Math.min(win.sh, (top ? start.y : start.y + start.h) + dy));
                win.selX = Math.min(nx, fixedX);
                win.selY = Math.min(ny, fixedY);
                win.selW = Math.abs(nx - fixedX);
                win.selH = Math.abs(ny - fixedY);
            }
        }
        onReleased: m => {
            win.dragging = false;
            // a plain click on a detected block takes the whole block
            if (!moved && win.blocksOn) {
                const i = win.blockAt(m.x, m.y);
                if (i >= 0) {
                    win.setRect(before.w >= 12 ? before.x : win.sw * 0.1, before.w >= 12 ? before.y : win.sh * 0.66,
                                before.w >= 12 ? before.w : win.sw * 0.8, before.w >= 12 ? before.h : win.sh * 0.27);
                    win.selectBlock(i);
                    return;
                }
            }
            // a click or a sliver is not a selection: put the old box back
            if (win.selW < 12 || win.selH < 12)
                win.setRect(before.w >= 12 ? before.x : win.sw * 0.1, before.w >= 12 ? before.y : win.sh * 0.66,
                            before.w >= 12 ? before.w : win.sw * 0.8, before.w >= 12 ? before.h : win.sh * 0.27);
        }
        onDoubleClicked: win.confirm()
    }

    // ---- keyboard ----
    Item {
        id: keys
        anchors.fill: parent
        focus: win.active
        Keys.onPressed: e => {
            const step = (e.modifiers & Qt.ControlModifier) ? 50 : (e.modifiers & Qt.ShiftModifier) ? 1 : 10;
            const resize = (e.modifiers & Qt.AltModifier) !== 0;
            e.accepted = true;
            if (e.key === Qt.Key_Left || e.key === Qt.Key_Right || e.key === Qt.Key_Up || e.key === Qt.Key_Down || e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab)
                win.touched = true;
            switch (e.key) {
            case Qt.Key_Escape:
                if (win.helpOpen)
                    win.helpOpen = false;
                else
                    Ocr.cancel();
                break;
            case Qt.Key_Return:
            case Qt.Key_Enter:
                win.confirm();
                break;
            case Qt.Key_Left:
                resize ? win.setRect(win.selX, win.selY, win.selW - step, win.selH) : win.setRect(win.selX - step, win.selY, win.selW, win.selH);
                win.presetIndex = -1;
                break;
            case Qt.Key_Right:
                resize ? win.setRect(win.selX, win.selY, win.selW + step, win.selH) : win.setRect(win.selX + step, win.selY, win.selW, win.selH);
                win.presetIndex = -1;
                break;
            case Qt.Key_Up:
                resize ? win.setRect(win.selX, win.selY, win.selW, win.selH - step) : win.setRect(win.selX, win.selY - step, win.selW, win.selH);
                win.presetIndex = -1;
                break;
            case Qt.Key_Down:
                resize ? win.setRect(win.selX, win.selY, win.selW, win.selH + step) : win.setRect(win.selX, win.selY + step, win.selW, win.selH);
                win.presetIndex = -1;
                break;
            case Qt.Key_Tab:
                win.cyclePreset(1);
                break;
            case Qt.Key_Backtab:
                win.cyclePreset(-1);
                break;
            case Qt.Key_M:
                win.choice = "manga";
                break;
            case Qt.Key_G:
                win.choice = "paddle";
                break;
            case Qt.Key_A:
                win.choice = "auto";
                break;
            case Qt.Key_R:
                if (Ocr.lastRegion) {
                    win.setRect(Ocr.lastRegion.x, Ocr.lastRegion.y, Ocr.lastRegion.w, Ocr.lastRegion.h);
                    win.confirm();
                }
                break;
            case Qt.Key_D:
                win.jumpDialogue();
                break;
            case Qt.Key_BracketLeft:
                win.stepBlock(-1);
                break;
            case Qt.Key_BracketRight:
                win.stepBlock(1);
                break;
            case Qt.Key_B:
                win.blocksOn = !win.blocksOn;
                if (win.blocksOn && Ocr.blocks.length === 0 && !Ocr.detecting)
                    Ocr.detect();
                break;
            case Qt.Key_H:
            case Qt.Key_Question:
                win.helpOpen = !win.helpOpen;
                break;
            default:
                e.accepted = false;
            }
        }
    }

    // ---- the controls (Android 16 layout, docs/m3e/layout.md "Toolbar + FAB"), beside the box ----
    // the engine as a labelled mode switch on top; under it an icon-only toolbar (text blocks, dialogue box,
    // help) with Read as the FAB. Every icon has a tooltip with its key; Esc cancels.
    Item {
        id: pill
        readonly property bool on: win.active && win.hasSel
        width: Math.max(modesBar.width, toolsRow.width)
        height: 64 + 12 + 64
        readonly property real below: win.dy + win.dh + 14
        readonly property real targetX: Math.max(12, Math.min(win.sw - width - 12, win.dx + win.dw / 2 - width / 2))
        readonly property real targetY: below + height > win.sh - 12 ? Math.max(12, win.dy - height - 14) : below
        SpringValue { id: pillXS; target: pill.targetX; stiffness: 700; ratio: 0.85 }
        SpringValue { id: pillYS; target: pill.targetY; stiffness: 700; ratio: 0.85 }
        function snap() { pillXS.value = targetX; pillYS.value = targetY; }
        x: win.dragging ? targetX : pillXS.value
        y: win.dragging ? targetY : pillYS.value

        Toolbar {
            id: modesBar
            anchors.horizontalCenter: parent.horizontalCenter
            shown: pill.on
            ToolbarModes {
                anchors.verticalCenter: parent.verticalCenter
                current: win.choice
                modes: [{ key: "auto", text: "Auto", icon: "wand_stars" }, { key: "manga", text: "Manga", icon: "comic_bubble" },
                    { key: "paddle", text: "General", icon: "text_fields" }]
                onPicked: k => win.choice = k
            }
        }

        Row {
            id: toolsRow
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            spacing: 8
            Toolbar {
                anchors.verticalCenter: parent.verticalCenter
                withFab: true
                shown: pill.on
                // the text blocks: a loading indicator while they are being found
                Item {
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    width: 40
                    height: 40
                    IconButton {
                        anchors.centerIn: parent
                        opacity: Ocr.detecting ? 0 : 1
                        Behavior on opacity { Fade {} }
                        icon: "select_all"
                        checkable: true
                        checked: win.blocksOn
                        style: checked ? "tonal" : "standard"
                        checkedRadius: height / 2
                        onClicked: {
                            win.blocksOn = !win.blocksOn;
                            if (win.blocksOn && Ocr.blocks.length === 0 && !Ocr.detecting)
                                Ocr.detect();
                        }
                        Tooltip { text: win.blocksOn ? "Hide text blocks" : "Show text blocks"; keys: "B" }
                    }
                    LoadingIndicator {
                        anchors.centerIn: parent
                        implicitWidth: 32
                        implicitHeight: 32
                        opacity: Ocr.detecting ? 1 : 0
                        Behavior on opacity { Fade {} }
                        visible: opacity > 0.01
                        running: visible
                    }
                }
                IconButton {
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    icon: "chat_bubble"
                    onClicked: win.jumpDialogue()
                    Tooltip { text: "Dialogue box"; keys: "D" }
                }
                IconButton {
                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                    icon: "help"
                    checkable: true
                    checked: win.helpOpen
                    style: checked ? "tonal" : "standard"
                    checkedRadius: height / 2
                    onClicked: win.helpOpen = !win.helpOpen
                    Tooltip { text: "Keys"; keys: "H" }
                }
            }
            Fab {
                anchors.verticalCenter: parent.verticalCenter
                shown: pill.on
                icon: "document_scanner"
                onClicked: win.confirm()
                Tooltip { text: "Read text"; keys: "Enter" }
            }
        }
    }

    // ---- tips, only when asked for ----
    Rectangle {
        id: helpCard
        readonly property var rows: [
            { keys: ["←", "↑", "↓", "→"], text: "Move the box" },
            { keys: ["Shift"], text: "1 px steps" },
            { keys: ["Ctrl"], text: "50 px steps" },
            { keys: ["Alt", "arrows"], text: "Resize the box" },
            { keys: ["Tab"], text: "Next preset" },
            { keys: ["Enter"], text: "Read" },
            { keys: ["R"], text: "Same region again" },
            { keys: ["D"], text: "Dialogue box" },
            { keys: ["[", "]"], text: "Previous / next block" },
            { keys: ["B"], text: "Show / hide blocks" },
            { keys: ["A", "M", "G"], text: "Auto / manga / general" },
            { keys: ["Esc"], text: "Cancel" }
        ]
        width: 292
        height: helpCol.implicitHeight + 28
        radius: Motion.shapeLarge
        color: Colors.inverse_surface
        x: Math.max(12, Math.min(win.sw - width - 12, pill.x + pill.width - width))
        y: Math.max(12, pill.y - height - 10)
        transformOrigin: Item.BottomRight
        opacity: win.helpOpen && win.active ? 1 : 0
        SpringValue { id: helpS; target: win.helpOpen && win.active ? 1 : 0.6; stiffness: 700; ratio: 0.78 }
        scale: helpS.value
        visible: opacity > 0.02
        Behavior on opacity { Fade {} }

        ColumnLayout {
            id: helpCol
            x: 16
            y: 14
            width: parent.width - 32
            spacing: 6
            Repeater {
                model: helpCard.rows
                delegate: RowLayout {
                    id: hrow
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 8
                    Row {
                        Layout.preferredWidth: 108
                        spacing: 4
                        Repeater {
                            model: hrow.modelData.keys
                            delegate: Rectangle {
                                id: cap
                                required property string modelData
                                width: capText.implicitWidth + 12
                                height: 22
                                radius: Motion.shapeSmall
                                color: Qt.alpha(Colors.inverse_on_surface, 0.14)
                                StyledText {
                                    id: capText
                                    anchors.centerIn: parent
                                    role: "labelMedium"
                                    emphasized: true
                                    color: Colors.inverse_on_surface
                                    text: cap.modelData
                                }
                            }
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        role: "bodySmall"
                        color: Colors.inverse_on_surface
                        elide: Text.ElideRight
                        text: hrow.modelData.text
                    }
                }
            }
        }
    }
}
