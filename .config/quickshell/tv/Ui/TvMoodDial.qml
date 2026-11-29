pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// S2: Time-aware Vibe Mood Dial — full-bleed atmospheric M3E cinema spotlight (TvState.sheet === "vibe", hotkey V).
// Blurred art backdrop of the dealt pick, floating translucent mood dock with gliding SelectionFill & morphing ShapeBadge,
// editorial hero with aspect-aware art showcase + Play/Details/Reroll, and frosted runner-up cards below.
Item {
    id: root
    anchors.fill: parent
    readonly property bool open: TvState.sheet === "vibe"

    property int moodIndex: 0
    // zone: "moods" | "actions" | "runners"
    property string zone: "actions"
    property int actionIndex: 0   // 0=Play, 1=Details, 2=Reroll
    property int runnerIndex: 0
    property bool pressing: false
    property Item _before: null

    property var seenKeys: []
    property var deal: ({ pick: null, reason: "", runnersUp: [] })

    readonly property var pick: deal ? deal.pick : null
    readonly property var pickKind: TvWatchlist.kindMeta(pick)
    readonly property bool pickWide: !!pick && (pick.kind === "youtube" || pick.backdropWide === true)
    readonly property string pickArt: pick ? (pick.backdrop || pick.thumb || pick.poster || "") : ""
    readonly property string pickCardArt: pick ? (pickWide ? (pick.thumb || pick.backdrop || "") : (pick.poster || pick.thumb || "")) : ""

    // Dual-layer cross-fade state for blurred backdrop and hero artwork (no blank flash on reroll)
    property int _bgSlot: 0
    property string _bgSrcA: ""
    property string _bgSrcB: ""
    property int _artSlot: 0
    property string _artSrcA: ""
    property string _artSrcB: ""

    function _queueBg(url) {
        if (!root.visible) {
            _bgSrcA = "";
            _bgSrcB = "";
            return;
        }
        const cur = _bgSlot === 0 ? _bgSrcA : _bgSrcB;
        if (url === cur) return;
        if (!url) {
            if (_bgSlot === 0) _bgSrcB = ""; else _bgSrcA = "";
            _bgSlot = 1 - _bgSlot;
            return;
        }
        if (_bgSlot === 0) {
            _bgSrcB = url;
            if (bgSrcB.status === Image.Ready) _bgSlot = 1;
        } else {
            _bgSrcA = url;
            if (bgSrcA.status === Image.Ready) _bgSlot = 0;
        }
    }

    function _queueArt(url) {
        if (!root.visible) {
            _artSrcA = "";
            _artSrcB = "";
            return;
        }
        const cur = _artSlot === 0 ? _artSrcA : _artSrcB;
        if (url === cur) return;
        if (!url) {
            if (_artSlot === 0) _artSrcB = ""; else _artSrcA = "";
            _artSlot = 1 - _artSlot;
            return;
        }
        if (_artSlot === 0) {
            _artSrcB = url;
            if (artImgB.status === Image.Ready) _artSlot = 1;
        } else {
            _artSrcA = url;
            if (artImgA.status === Image.Ready) _artSlot = 0;
        }
    }

    onPickArtChanged: _queueBg(pickArt)
    onPickCardArtChanged: _queueArt(pickCardArt)
    onVisibleChanged: {
        _queueBg(pickArt);
        _queueArt(pickCardArt);
    }

    function _roll(resetSeen) {
        if (resetSeen)
            seenKeys = [];
        const m = TvWatchlist.moods[moodIndex];
        if (!m) return;
        let res = TvWatchlist.pickForMood(m.id, seenKeys);
        if (!res.pick && seenKeys.length > 0) {
            seenKeys = [];
            res = TvWatchlist.pickForMood(m.id, []);
        }
        deal = res;
        if (res.pick)
            seenKeys = seenKeys.concat([res.pick.key]).slice(-16);
        spinK.jump(spinK.value + 180);
        spinK.target = spinK.value + 180;
        cardPop.jump(0.94);
        cardPop.target = 1.0;
    }

    function _promoteRunner(idx) {
        const list = (deal && deal.runnersUp) ? deal.runnersUp.slice() : [];
        const ru = list[idx];
        if (!ru || !ru.item) return;
        const oldPick = deal.pick;
        const oldReason = deal.reason;
        if (oldPick) {
            list[idx] = { item: oldPick, reason: oldReason || TvWatchlist.vibeMeta.fallbackReason };
        } else {
            list.splice(idx, 1);
        }
        deal = { pick: ru.item, reason: ru.reason || TvWatchlist.vibeMeta.fallbackReason, runnersUp: list };
        if (ru.item.key && seenKeys.indexOf(ru.item.key) < 0)
            seenKeys = seenKeys.concat([ru.item.key]).slice(-16);
        cardPop.jump(0.94);
        cardPop.target = 1.0;
        root.zone = "actions";
        root.actionIndex = 0;
        TvState.playCue("select");
    }

    onOpenChanged: {
        if (open) {
            _before = Window.activeFocusItem;
            moodIndex = TvWatchlist.vibeMeta.defaultMoodIndex;
            zone = "actions";
            actionIndex = 0;
            pressing = false;
            _roll(true);
            keys.forceActiveFocus();
            Qt.callLater(() => moodFill.settle());
        } else {
            pressing = false;
            if (keys.activeFocus) {
                if (_before && _before.visible)
                    _before.forceActiveFocus();
                _before = null;
            }
        }
    }

    // Dedicated keyboard / TV remote focus trap while open (canonical TV sheet pattern: TvPower / TvHelp)
    Item {
        id: keys
        focus: false
        Keys.onPressed: event => {
            if (!root.open)
                return;
            TvState.keysDrive();
            switch (event.key) {
            case Qt.Key_Up: TvState.sheetKey("up"); break;
            case Qt.Key_Down: TvState.sheetKey("down"); break;
            case Qt.Key_Left: TvState.sheetKey("left"); break;
            case Qt.Key_Right: TvState.sheetKey("right"); break;
            case Qt.Key_R:
                if (!event.isAutoRepeat)
                    TvState.sheetKey("reroll");
                break;
            case Qt.Key_V:
                if (!event.isAutoRepeat) {
                    TvState.playCue("back");
                    TvState.closeSheet();
                }
                break;
            case Qt.Key_Return:
            case Qt.Key_Enter:
            case Qt.Key_Space:
            case Qt.Key_Select:
                if (!event.isAutoRepeat)
                    root.pressing = true;
                break;
            case Qt.Key_Escape:
            case Qt.Key_Back:
            case Qt.Key_Backspace:
                if (!event.isAutoRepeat) {
                    TvState.playCue("back");
                    TvState.sheetKey("back");
                }
                break;
            case Qt.Key_HomePage:
                TvState.home();
                break;
            }
            // nothing leaks to the home or mpv below
            event.accepted = true;
        }
        Keys.onReleased: event => {
            event.accepted = true;
            if (event.isAutoRepeat || !root.pressing)
                return;
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space || event.key === Qt.Key_Select) {
                root.pressing = false;
                TvState.sheetKey("ok");
            }
        }
    }

    SpringValue {
        id: showK
        target: root.open ? 1 : 0
        stiffness: root.open ? 320 : 580
        ratio: 0.88
        epsilon: 0.002
    }
    SpringValue {
        id: spinK
        target: 0
        stiffness: 240
        ratio: 0.65
    }
    SpringValue {
        id: cardPop
        target: 1.0
        stiffness: 340
        ratio: 0.78
    }

    Connections {
        target: TvState
        function onVibeKey(name) {
            if (name === "up") {
                if (root.zone === "runners") root.zone = "actions";
                else if (root.zone === "actions") root.zone = "moods";
                TvState.playCue("move");
            } else if (name === "down") {
                if (root.zone === "moods") root.zone = "actions";
                else if (root.zone === "actions" && root.deal.runnersUp && root.deal.runnersUp.length > 0) {
                    root.zone = "runners";
                    root.runnerIndex = 0;
                }
                TvState.playCue("move");
            } else if (name === "left" || name === "right") {
                const d = name === "right" ? 1 : -1;
                if (root.zone === "moods") {
                    const next = Math.max(0, Math.min(TvWatchlist.moods.length - 1, root.moodIndex + d));
                    if (next !== root.moodIndex) {
                        root.moodIndex = next;
                        root._roll(true);
                        TvState.playCue("move");
                    }
                } else if (root.zone === "actions") {
                    root.actionIndex = Math.max(0, Math.min(2, root.actionIndex + d));
                    TvState.playCue("move");
                } else if (root.zone === "runners") {
                    const maxR = Math.max(0, (root.deal.runnersUp || []).length - 1);
                    root.runnerIndex = Math.max(0, Math.min(maxR, root.runnerIndex + d));
                    TvState.playCue("move");
                }
            } else if (name === "reroll") {
                root._roll(false);
                TvState.playCue("select");
            } else if (name === "ok") {
                if (root.zone === "moods") {
                    root._roll(false);
                    TvState.playCue("select");
                } else if (root.zone === "actions") {
                    if (root.actionIndex === 2) {
                        root._roll(false);
                        TvState.playCue("select");
                    } else if (root.pick) {
                        const it = root.pick;
                        TvState.closeSheet();
                        TvState.playCue("open");
                        if (root.actionIndex === 0) TvState.act(it, null);
                        else TvState.openDetails(it);
                    }
                } else if (root.zone === "runners") {
                    root._promoteRunner(root.runnerIndex);
                }
            }
        }
    }

    opacity: showK.value
    visible: showK.value > 0.002
    enabled: open

    // Full-bleed atmospheric backdrop from the dealt pick
    Rectangle { anchors.fill: parent; color: Colors.surface }

    Image {
        id: bgSrcA
        anchors.fill: parent
        visible: false
        source: root._bgSrcA
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: 480
        asynchronous: true
        onStatusChanged: if ((status === Image.Ready || status === Image.Error) && root._bgSlot === 1 && root._bgSrcA === root.pickArt) root._bgSlot = 0
    }
    Image {
        id: bgSrcB
        anchors.fill: parent
        visible: false
        source: root._bgSrcB
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: 480
        asynchronous: true
        onStatusChanged: if ((status === Image.Ready || status === Image.Error) && root._bgSlot === 0 && root._bgSrcB === root.pickArt) root._bgSlot = 1
    }
    MultiEffect {
        anchors.fill: parent
        source: bgSrcA
        blurEnabled: true
        blur: 1.0
        blurMax: 56
        autoPaddingEnabled: false
        saturation: 0.25
        brightness: -0.22
        opacity: root._bgSlot === 0 && bgSrcA.status === Image.Ready ? 0.72 : 0
        visible: opacity > 0.002
        Behavior on opacity { Fade { speed: "slow" } }
    }
    MultiEffect {
        anchors.fill: parent
        source: bgSrcB
        blurEnabled: true
        blur: 1.0
        blurMax: 56
        autoPaddingEnabled: false
        saturation: 0.25
        brightness: -0.22
        opacity: root._bgSlot === 1 && bgSrcB.status === Image.Ready ? 0.72 : 0
        visible: opacity > 0.002
        Behavior on opacity { Fade { speed: "slow" } }
    }
    // Solid M3E tonal scrim over mood backdrop
    Rectangle {
        anchors.fill: parent
        color: Qt.alpha(Colors.surface, 0.78)
    }

    // Swallower + mouse-first wheel (120-unit accumulator: vertical = up/down, Shift/horizontal = left/right) & right-click Back
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property int _wheelX: 0
        property int _wheelY: 0
        onClicked: mouse => { if (mouse.button === Qt.RightButton) TvState.closeSheet(); }
        onWheel: wheel => {
            TvState.keysDrive();
            const horiz = (wheel.modifiers & Qt.ShiftModifier) || Math.abs(wheel.angleDelta.x) > Math.abs(wheel.angleDelta.y);
            if (horiz) {
                _wheelY = 0;
                _wheelX += (wheel.modifiers & Qt.ShiftModifier) ? wheel.angleDelta.y : wheel.angleDelta.x;
                while (_wheelX >= 120) { _wheelX -= 120; TvState.sheetKey("left"); }
                while (_wheelX <= -120) { _wheelX += 120; TvState.sheetKey("right"); }
            } else {
                _wheelX = 0;
                _wheelY += wheel.angleDelta.y;
                while (_wheelY >= 120) { _wheelY -= 120; TvState.sheetKey("up"); }
                while (_wheelY <= -120) { _wheelY += 120; TvState.sheetKey("down"); }
            }
        }
    }

    // ---- Top bar: Time-aware Vibe title + Gliding M3E Mood Dock + Close ----
    Item {
        id: topBar
        x: TvMetrics.safeX
        y: TvMetrics.safeTop + 8
        width: parent.width - 2 * TvMetrics.safeX
        height: 68

        Appear { shown: root.open; delay: 0; lift: -16; from: 1; frameSpring: true }

        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 14
            ShapeBadge {
                width: 46; height: 46
                shapeRest: "softBurst"
                calmRest: false
                color: TvState.accentContainer
                anchors.verticalCenter: parent.verticalCenter
                Icon {
                    anchors.centerIn: parent
                    name: TvWatchlist.vibeMeta.icon
                    size: 24
                    color: TvState.textOnAccentContainer
                }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                StyledText {
                    role: "headlineSmall"
                    preset: "editorial"
                    emphasized: true
                    color: Colors.on_surface
                    text: TvWatchlist.vibeMeta.title
                }
                SwapText {
                    role: "labelMedium"
                    color: Colors.on_surface_variant
                    value: TvWatchlist.moods[root.moodIndex] ? TvWatchlist.moods[root.moodIndex].sub : ""
                }
            }
        }

        // Centered M3E tonal mood dock with gliding SelectionFill
        Item {
            anchors.centerIn: parent
            height: 64
            width: moodRow.implicitWidth + 14

            Elevation {
                anchors.fill: parent
                radius: height / 2
                level: root.zone === "moods" ? 3 : 1
            }

            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: root.zone === "moods" ? Colors.surface_container_high : Qt.alpha(Colors.surface_container, 0.88)
                Behavior on color { ColorFade {} }

                SpringValue {
                    id: dockLift
                    target: root.zone === "moods" ? (root.pressing ? 1.02 : 1.08) : 1
                    stiffness: 800
                    ratio: 0.6
                    epsilon: 0.0005
                }

                SelectionFill {
                    id: moodFill
                    radius: height / 2
                    shown: root.visible && !!moodRow.selected
                    color: root.zone === "moods" ? TvState.accent : TvState.accentContainer
                    Behavior on color { ColorFade {} }
                    target: moodRow.selected
                        ? Qt.rect(moodRow.x + moodRow.selected.x, moodRow.y + moodRow.selected.y, moodRow.selected.width, moodRow.selected.height)
                        : Qt.rect(0, 0, 0, 0)
                    transform: Scale {
                        origin.x: moodFill.width / 2
                        origin.y: moodFill.height / 2
                        xScale: dockLift.value
                        yScale: dockLift.value
                    }
                    Elevation {
                        anchors.fill: parent
                        radius: height / 2
                        level: root.zone === "moods" ? 3 : 0
                    }
                    StateLayer {
                        tint: root.zone === "moods" ? TvState.textOnAccent : TvState.textOnAccentContainer
                        focused: root.zone === "moods"
                    }
                }

                Row {
                    id: moodRow
                    readonly property Item selected: {
                        moodRep.count;
                        return moodRep.itemAt(root.moodIndex);
                    }
                    x: 7
                    y: 7
                    height: parent.height - 14
                    spacing: 6

                    Repeater {
                        id: moodRep
                        model: TvWatchlist.moods
                        delegate: Item {
                            id: mp
                            required property var modelData
                            required property int index
                            readonly property bool selected: root.moodIndex === index
                            readonly property color _fg: selected
                                ? (root.zone === "moods" ? TvState.textOnAccent : TvState.textOnAccentContainer)
                                : Colors.on_surface
                            height: moodRow.height
                            width: mpInner.implicitWidth + 32

                            StateLayer {
                                tint: Colors.on_surface
                                hovered: mpHover.hovered && !mp.selected
                                radius: height / 2
                            }

                            Row {
                                id: mpInner
                                anchors.centerIn: parent
                                spacing: 10

                                ShapeBadge {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 32; height: 32
                                    shapeRest: "circle"
                                    shapeActive: mp.modelData.shape
                                    active: mp.selected
                                    calmRest: false
                                    ownHover: false
                                    color: mp.selected ? Qt.alpha(mp._fg, 0.16) : Colors.surface_container_highest
                                    Behavior on color { ColorFade {} }
                                    turn: mp.selected ? spinK.value : 0
                                    Icon {
                                        anchors.centerIn: parent
                                        name: mp.modelData.icon
                                        size: 18
                                        color: mp.selected ? mp._fg : TvState.accent
                                        Behavior on color { ColorFade {} }
                                    }
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "titleSmall"
                                    preset: "badge"
                                    emphasized: mp.selected
                                    active: mp.selected
                                    color: mp._fg
                                    Behavior on color { ColorFade {} }
                                    text: mp.modelData.label
                                }
                            }

                            HoverHandler {
                                id: mpHover
                                cursorShape: Qt.PointingHandCursor
                            }
                            TapHandler {
                                gesturePolicy: TapHandler.WithinBounds
                                onTapped: {
                                    root.moodIndex = mp.index;
                                    root.zone = "actions";
                                    root._roll(true);
                                    TvState.playCue("select");
                                }
                            }
                        }
                    }
                }
            }
        }

        TvBarButton {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            icon: "close"
            onClicked: TvState.closeSheet()
        }
    }

    // ---- Center Editorial Hero Stage ----
    Item {
        id: heroStage
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: TvMetrics.safeX
        anchors.rightMargin: TvMetrics.safeX
        anchors.top: topBar.bottom
        anchors.bottom: runnerShelf.visible ? runnerShelf.top : parent.bottom
        anchors.topMargin: 16
        anchors.bottomMargin: runnerShelf.visible ? 16 : 44

        Appear { shown: root.open; delay: 50; lift: 20; frameSpring: true }

        Item {
            id: heroInner
            anchors.fill: parent
            scale: cardPop.value

            // Left editorial typography + action pills
            Column {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(820, parent.width - artFrame.width - 80)
                spacing: 18
                visible: !!root.pick

                // Why-this-pick pill + media-kind chip
                Row {
                    spacing: 10

                    Rectangle {
                        height: 38
                        width: whyW.value
                        radius: height / 2
                        color: TvState.accentContainer
                        clip: true

                        SpringValue {
                            id: whyW
                            target: whyRow.implicitWidth + 28
                            stiffness: 520
                            ratio: 0.82
                            epsilon: 0.5
                        }

                        Row {
                            id: whyRow
                            x: 14
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            Icon {
                                name: TvWatchlist.moods[root.moodIndex] ? TvWatchlist.moods[root.moodIndex].icon : "auto_awesome"
                                size: 18
                                color: TvState.textOnAccentContainer
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            SwapText {
                                role: "labelLarge"
                                emphasized: true
                                color: TvState.textOnAccentContainer
                                value: root.deal.reason || TvWatchlist.vibeMeta.fallbackReason
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                    }

                    Rectangle {
                        height: 38
                        width: kindW.value
                        radius: height / 2
                        color: Colors.surface_container_highest
                        clip: true

                        SpringValue {
                            id: kindW
                            target: kindRow.implicitWidth + 24
                            stiffness: 520
                            ratio: 0.82
                            epsilon: 0.5
                        }

                        Row {
                            id: kindRow
                            x: 12
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 6
                            Icon {
                                name: root.pickKind.icon
                                size: 16
                                color: Colors.on_surface_variant
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            SwapText {
                                role: "labelLarge"
                                emphasized: true
                                color: Colors.on_surface_variant
                                value: root.pickKind.label
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                    }
                }

                SwapText {
                    width: parent.width
                    role: "displayMedium"
                    emphasized: true
                    jp: root.pick ? !!root.pick.jp : false
                    color: Colors.on_surface
                    value: root.pick ? root.pick.title : ""
                    maximumLineCount: 2
                    wrapMode: Text.WordWrap
                    elide: Text.ElideRight
                }

                SwapText {
                    width: parent.width
                    role: "titleLarge"
                    color: Qt.alpha(Colors.on_surface, 0.78)
                    value: root.pick ? ((root.pick.meta || []).join(" · ") || root.pick.detail || "") : ""
                    elide: Text.ElideRight
                }

                WavyProgress {
                    visible: !!root.pick && (root.pick.progress || 0) > 0
                    width: Math.min(360, parent.width)
                    value: root.pick ? Math.max(0, Math.min(1, root.pick.progress || 0)) : 0
                    activeColor: TvState.accent
                    trackColor: Qt.alpha(Colors.on_surface, 0.22)
                }

                // Action pills: ONE filled primary (Play), TWO tonal (Details, Reroll) + R keycap hint
                Row {
                    spacing: 18
                    topPadding: 10

                    TvPill {
                        text: root.pick ? (root.pick.primary || "Play") : "Play"
                        icon: root.pick ? (root.pick.primaryIcon || "play_arrow") : "play_arrow"
                        filled: true
                        focused: root.zone === "actions" && root.actionIndex === 0
                        pressed: root.pressing && focused
                        onHovered: if (TvState.pointerMode) { root.zone = "actions"; root.actionIndex = 0; }
                        onClicked: {
                            if (!root.pick) return;
                            const it = root.pick;
                            TvState.closeSheet();
                            TvState.act(it, null);
                        }
                    }
                    TvPill {
                        text: "Details"
                        icon: "info"
                        filled: false
                        focused: root.zone === "actions" && root.actionIndex === 1
                        pressed: root.pressing && focused
                        onHovered: if (TvState.pointerMode) { root.zone = "actions"; root.actionIndex = 1; }
                        onClicked: {
                            if (!root.pick) return;
                            const it = root.pick;
                            TvState.closeSheet();
                            TvState.openDetails(it);
                        }
                    }
                    Row {
                        spacing: 10
                        anchors.verticalCenter: parent.verticalCenter

                        TvPill {
                            text: "Reroll"
                            icon: "refresh"
                            filled: false
                            focused: root.zone === "actions" && root.actionIndex === 2
                            pressed: root.pressing && focused
                            onHovered: if (TvState.pointerMode) { root.zone = "actions"; root.actionIndex = 2; }
                            onClicked: {
                                root._roll(false);
                                TvState.playCue("select");
                            }
                        }
                        KeyCap {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "R"
                            large: true
                            tint: Colors.on_surface_variant
                        }
                    }
                }
            }

            // Right aspect-aware artwork showcase (16:9 cinema frame OR 2:3 tall poster; borderless M3E elevation)
            Item {
                id: artFrame
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: artW.value
                height: artH.value
                visible: !!root.pick

                SpringValue {
                    id: artW
                    target: root.pickWide ? 580 : 290
                    stiffness: 340
                    ratio: 0.82
                    epsilon: 0.5
                }
                SpringValue {
                    id: artH
                    target: root.pickWide ? 326 : 435
                    stiffness: 340
                    ratio: 0.82
                    epsilon: 0.5
                }

                Elevation { anchors.fill: parent; radius: Motion.shapeExtraLargeIncreased; level: 3 }
                ClippingRectangle {
                    anchors.fill: parent
                    radius: Motion.shapeExtraLargeIncreased
                    color: Colors.surface_container_high
                    Image {
                        id: artImgA
                        anchors.fill: parent
                        source: root._artSrcA
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                        opacity: root._artSlot === 0 && status === Image.Ready ? 1 : 0
                        Behavior on opacity { Fade { speed: "fast" } }
                        onStatusChanged: if ((status === Image.Ready || status === Image.Error) && root._artSlot === 1 && root._artSrcA === root.pickCardArt) root._artSlot = 0
                    }
                    Image {
                        id: artImgB
                        anchors.fill: parent
                        source: root._artSrcB
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                        opacity: root._artSlot === 1 && status === Image.Ready ? 1 : 0
                        Behavior on opacity { Fade { speed: "fast" } }
                        onStatusChanged: if ((status === Image.Ready || status === Image.Error) && root._artSlot === 0 && root._artSrcB === root.pickCardArt) root._artSlot = 1
                    }
                }
            }

            StyledText {
                anchors.centerIn: parent
                visible: !root.pick
                role: "headlineSmall"
                color: Colors.on_surface_variant
                text: "No playable items found for this mood yet"
            }
        }
    }

    // ---- Bottom Runner-up Shelf ----
    Column {
        id: runnerShelf
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.leftMargin: TvMetrics.safeX
        anchors.rightMargin: TvMetrics.safeX
        anchors.bottomMargin: 44
        spacing: 16
        visible: (root.deal.runnersUp || []).length > 0

        Appear { shown: root.open; delay: 100; lift: 24; from: 1; frameSpring: true }

        StyledText {
            role: "titleMedium"
            preset: "eyebrow"
            emphasized: true
            color: Qt.alpha(Colors.on_surface, 0.72)
            text: "Also fits this vibe"
        }

        Row {
            width: parent.width
            spacing: 20

            Repeater {
                model: root.deal.runnersUp || []
                delegate: Item {
                    id: rc
                    required property var modelData
                    required property int index
                    readonly property bool focused: root.zone === "runners" && root.runnerIndex === index
                    readonly property var kind: TvWatchlist.kindMeta(rc.modelData.item)
                    width: (parent.width - 2 * 20) / 3
                    height: 164

                    SpringValue {
                        id: rcScale
                        target: rc.focused ? (root.pressing ? 1.01 : 1.05) : 1.0
                        stiffness: 720
                        ratio: 0.68
                    }
                    SpringValue {
                        id: rcRad
                        target: rc.focused ? Motion.shapeExtraLargeIncreased : Motion.shapeLarge
                        stiffness: 520
                        ratio: 0.76
                        epsilon: 0.1
                    }
                    SpringValue {
                        id: rcImgZoom
                        target: rc.focused ? 1.06 : 1.0
                        stiffness: 260
                        ratio: 0.85
                        epsilon: 0.001
                    }

                    Item {
                        anchors.fill: parent
                        scale: rcScale.value
                        opacity: root.zone === "runners" && !rc.focused ? 0.62 : 1.0
                        Behavior on opacity { Fade {} }

                        Elevation {
                            anchors.fill: parent
                            radius: rcRad.value
                            level: rc.focused ? 3 : 1
                        }

                        ClippingRectangle {
                            anchors.fill: parent
                            radius: rcRad.value
                            color: Colors.surface_container_high

                            // Full-bleed cinema artwork with subtle focus zoom
                            Image {
                                anchors.fill: parent
                                source: rc.modelData.item.backdrop || rc.modelData.item.thumb || rc.modelData.item.poster || ""
                                fillMode: Image.PreserveAspectCrop
                                sourceSize.width: 640
                                asynchronous: true
                                smooth: true
                                scale: rcImgZoom.value
                            }

                            // Solid M3E dark scrim for legible floating pills and title
                            Rectangle {
                                anchors.fill: parent
                                color: Qt.alpha(Colors.surface_container_lowest, 0.56)
                            }

                            // Flat tonal accent tint on focus
                            Rectangle {
                                anchors.fill: parent
                                color: Qt.alpha(TvState.accentContainer, rc.focused ? 0.24 : 0.0)
                                Behavior on color { ColorFade {} }
                            }

                            // Top-left floating reason pill
                            Rectangle {
                                anchors.left: parent.left
                                anchors.top: parent.top
                                anchors.margins: 14
                                height: 28
                                width: Math.max(0, Math.min(parent.width - kindChip.width - 36, rTag.implicitWidth + 22))
                                radius: height / 2
                                color: rc.focused ? TvState.accent : Qt.alpha(Colors.surface_container_lowest, 0.76)
                                Behavior on color { ColorFade {} }
                                clip: true

                                StyledText {
                                    id: rTag
                                    x: 11
                                    width: Math.max(0, parent.width - 22)
                                    anchors.verticalCenter: parent.verticalCenter
                                    elide: Text.ElideRight
                                    role: "labelMedium"
                                    preset: "badge"
                                    emphasized: true
                                    color: rc.focused ? TvState.textOnAccent : Colors.on_surface
                                    Behavior on color { ColorFade {} }
                                    text: rc.modelData.reason || ""
                                }
                            }

                            // Top-right frosted media-kind badge
                            Rectangle {
                                id: kindChip
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 14
                                height: 28
                                width: kindChipRow.implicitWidth + 18
                                radius: height / 2
                                color: Qt.alpha(Colors.surface_container_lowest, 0.72)

                                Row {
                                    id: kindChipRow
                                    anchors.centerIn: parent
                                    spacing: 5
                                    Icon {
                                        name: rc.kind.icon
                                        size: 14
                                        color: Colors.on_surface
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    StyledText {
                                        role: "labelSmall"
                                        preset: "badge"
                                        emphasized: true
                                        color: Colors.on_surface
                                        text: rc.kind.label
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                            }

                            // Bottom overlaid title
                            StyledText {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                anchors.leftMargin: 16
                                anchors.rightMargin: 16
                                anchors.bottomMargin: 14
                                role: "titleMedium"
                                emphasized: true
                                jp: !!rc.modelData.item.jp
                                color: Colors.on_surface
                                text: rc.modelData.item.title || ""
                                maximumLineCount: 2
                                wrapMode: Text.WordWrap
                                elide: Text.ElideRight
                            }

                            StateLayer {
                                tint: Colors.on_surface
                                hovered: rcHover.hovered
                                focused: rc.focused
                                radius: rcRad.value
                            }
                        }
                    }

                    HoverHandler {
                        id: rcHover
                        cursorShape: Qt.PointingHandCursor
                        onHoveredChanged: if (hovered && TvState.pointerMode) { root.zone = "runners"; root.runnerIndex = rc.index; }
                    }
                    TapHandler {
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: root._promoteRunner(rc.index)
                    }
                }
            }
        }
    }
}
