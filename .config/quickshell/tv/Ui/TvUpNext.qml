import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The player page's "Up next" strip: a row of 16:9 cards over the video, just above m3e-mpv's control card. It
// shows while the player is paused with the control card up, and at the end of a file. The cards are the queue
// still to play (the next episodes, the playlist's next videos), else a lone YouTube video's "More from <channel>".
// Keys: Down (while it shows) takes the keys into the strip (a Shortcut, so mpv never sees that Down); Left/Right
// move, Enter plays, Up/Esc/Back give the keys back to the player.
// With `tabs` (the YouTube player: About, Comments) the title becomes a row of tab pills: the strip's own tab first
// (selected), then the others; Up from the cards goes to the tabs, OK on one of the others raises `tabPicked`, Down
// goes back to the cards. With tabs and no cards, the shelf is the tab row alone. At the end of a file with nothing queued, the
// first card counts down (a wavy ring, `autoSec`) and plays unless a key or the pointer interrupts.
// With `tabSel` ≥ 0 (the anime player: a franchise's parts) the tabs are choices instead: no own pill, the selected
// one (`tabSel`) on the secondary container; Left/Right on them raise `tabPicked` at once (the strip swaps to that
// part), OK/Down go to the cards. `home` (≥ 0): the card the strip opens on (the playing episode).
// Cards may carry numeral (stands in until the art loads), progress (0..1), watched (a check), playing (a pill).
// Focus is the rows' TV focus: scale 1.1, level-3 lift, corners 16 → 28.
Item {
    id: un

    // [{ title, sub, art, glyph }]; pick(i) plays one
    property var items: []
    property string label: "Up next"
    // the control card's top edge (the strip sits above it), or the bottom when the card is down
    property real above: height
    // the player is paused with its control card up / it reached the end of the last file
    property bool paused: false
    property bool ended: false
    property bool active: true
    // [{ label, icon }]: the tabs after the strip's own (TvPlayer opens the YouTube player's panel for them)
    property var tabs: []
    property int tabSel: -1
    readonly property bool _choice: tabSel >= 0
    property int home: -1
    signal tabPicked(int index)
    signal pick(int index)
    // the keys go back to the player
    signal leave
    // keep the control card up while the keys are here
    signal keepCard

    readonly property bool shown: active && (items.length > 0 || tabs.length > 0) && (ended || keys)
    property bool keys: false
    // "cards" | "tabs": where the keys are while `keys`; tab = the focused tab (0 = the strip's own)
    property string zone: "cards"
    property int tab: 0
    // Down (a Shortcut) takes the keys in; a view that routes its own keys (TvYtView) calls enter() itself
    property bool downKey: true
    property int index: 0
    readonly property int autoSec: 10

    readonly property real _cardW: 304
    readonly property real _cardH: 171
    readonly property real _captionH: 68
    readonly property real _gap: 24
    readonly property real _tabH: 48
    readonly property real _labelH: tabs.length > 0 ? _tabH + 20 : Typography.lineHeight("titleLarge") + 16

    visible: show.value > 0.01

    // ---- the pointer scrolls the strip freely (drag, wheel); the next key focuses the card it shows ----
    readonly property real _step: _cardW + _gap
    readonly property int _visCols: Math.max(2, Math.floor((strip.width - TvMetrics.safeX + _gap) / _step))
    readonly property int _maxCol: Math.max(0, items.length - _visCols)
    readonly property real _maxScroll: _maxCol * _step
    property int _firstCol: 0
    property bool _free: false
    property real _freeX: 0
    function _clampX(v) {
        return Math.max(0, Math.min(_maxScroll, v));
    }
    function _syncCol() {
        let c = _firstCol;
        if (index > c + _visCols - 2)
            c = index - (_visCols - 2);
        if (index < c + 1)
            c = index - 1;
        _firstCol = Math.max(0, Math.min(_maxCol, c));
    }
    onIndexChanged: _syncCol()
    on_MaxColChanged: _syncCol()
    function _scrollBy(dx) {
        countdown.stop();
        if (!_free) {
            _freeX = scroll.value;
            _free = true;
        }
        _freeX = _clampX(_freeX + dx);
        keepCard();
    }
    // after a pointer scroll, the keys start from the card at the left of the strip
    function _adopt() {
        if (!_free)
            return;
        _free = false;
        _firstCol = Math.max(0, Math.min(_maxCol, Math.round(_freeX / _step)));
        index = Math.max(_firstCol, Math.min(items.length - 1, _firstCol + (_firstCol > 0 ? 1 : 0)));
    }

    function enter() {
        if (!active || items.length === 0 && tabs.length === 0)
            return;
        if (_free) {
            _adopt();
        } else {
            _firstCol = 0;
            if (home >= 0)
                index = home;
        }
        index = Math.max(0, Math.min(items.length - 1, index));
        _syncCol();
        // no cards: the keys land on the first tab after the strip's own
        zone = items.length > 0 ? "cards" : "tabs";
        tab = _choice ? tabSel : items.length > 0 ? 0 : 1;
        keys = true;
        countdown.stop();
        strip.forceActiveFocus();
        keepCard();
    }
    function exit() {
        keys = false;
        countdown.stop();
        leave();
    }
    // IPC keys (the phone remote later): up | down | left | right | ok | back
    function key(name) {
        countdown.stop();
        if (zone === "tabs" && _choice) {
            if (name === "left" || name === "right") {
                const t = Math.max(0, Math.min(tabs.length - 1, tab + (name === "right" ? 1 : -1)));
                if (t !== tab) {
                    tab = t;
                    if (!tabs[t].action)
                        _swap(t);
                }
            } else if (name === "ok" && tabs[tab] && tabs[tab].action) {
                _pickTab(tab);
            } else if ((name === "down" || name === "ok") && items.length > 0) {
                zone = "cards";
            } else if (name === "up" || name === "back") {
                exit();
            }
            keepCard();
            return;
        }
        if (zone === "tabs") {
            if (name === "left" || name === "right")
                tab = Math.max(items.length > 0 ? 0 : 1, Math.min(tabs.length, tab + (name === "right" ? 1 : -1)));
            else if (name === "ok" && tab > 0)
                _pickTab(tab);
            else if ((name === "down" || name === "ok") && items.length > 0)
                zone = "cards";
            else if (name === "up" || name === "back")
                exit();
            keepCard();
            return;
        }
        if (name === "up" && tabs.length > 0) {
            zone = "tabs";
            tab = _choice ? tabSel : 0;
            keepCard();
            return;
        }
        if (name === "left" || name === "right") {
            if (_free) {
                _adopt();
                keepCard();
                return;
            }
            index = Math.max(0, Math.min(items.length - 1, index + (name === "right" ? 1 : -1)));
            keepCard();
        } else if (name === "ok") {
            _play(index);
        } else if (name === "up" || name === "back") {
            exit();
        }
    }
    // a choice tab: the strip swaps to it and opens on its home card
    function _swap(i) {
        _free = false;
        _firstCol = 0;
        tabPicked(i);
        index = Math.max(0, Math.min(items.length - 1, Math.max(0, home)));
        _syncCol();
    }
    function _pickTab(i) {
        countdown.stop();
        keys = false;
        leave();
        tabPicked(i);
    }
    function _play(i) {
        countdown.stop();
        // (picked before the keys leave: closing resets what the cards stand for, the anime shelf's part)
        if (i >= 0 && i < items.length)
            pick(i);
        keys = false;
        leave();
    }
    onItemsChanged: {
        _free = false;
        if (index >= items.length)
            index = Math.max(0, Math.min(items.length - 1, Math.max(0, home)));
        _syncCol();
        if (items.length === 0 && zone === "cards" && keys) {
            zone = "tabs";
            tab = _choice ? tabSel : 1;
        }
    }
    onHomeChanged: if (keys && zone === "tabs" && home >= 0 && home < items.length) {
        index = home;
        _syncCol();
    }
    onShownChanged: if (!shown) {
        keys = false;
        _free = false;
        countdown.stop();
    } else if (!keys && home >= 0) {
        index = home;
    }

    // ---- the end of the last file: count down to the first card ----
    property real _count: 0
    NumberAnimation {
        id: countdown
        target: un
        property: "_count"
        from: 0
        to: 1
        duration: un.autoSec * 1000
        onFinished: if (un._count >= 1 && un.ended) un._play(0)
    }
    onEndedChanged: {
        if (ended && items.length > 0 && active) {
            index = 0;
            enter();
            _count = 0;
            countdown.restart();
        } else {
            countdown.stop();
        }
    }

    // the strip rises 24 px and fades in on the expressive default spring
    SpringValue {
        id: show
        target: un.shown ? 1 : 0
        stiffness: 380
        ratio: 0.85
        epsilon: 0.002
    }

    // the control card going down (or up) moves the strip with it
    SpringValue {
        id: aboveK
        target: un.above
        stiffness: 380
        ratio: 0.85
        epsilon: 0.3
    }

    // a soft scrim from the bottom, so the white label reads over bright video. It lies over the whole player,
    // so m3e-mpv's control card (`hole`) is cut out of it: the card keeps its own colours.
    property Item hole: null
    // off when the view under it draws its own gradient (TvYtView)
    property bool scrim: true
    // the strip's resting top (a view keeps its subtitles above it)
    readonly property real stripTop: aboveK.value - strip.height - 24
    Item {
        anchors.fill: parent
        opacity: un.scrim ? show.value : 0
        visible: opacity > 0.002
        layer.enabled: visible && !!un.hole && un.hole.visible
        layer.effect: MultiEffect {
            maskEnabled: true
            maskInverted: true
            maskSource: holeMask
        }
        Rectangle {
            anchors.fill: parent
            color: Qt.alpha(Colors.scrim, 0.62)
        }
    }
    Item {
        id: holeMask
        anchors.fill: parent
        visible: false
        layer.enabled: !!un.hole
        Rectangle {
            x: un.hole ? un.hole.x : 0
            y: un.hole ? un.hole.y : 0
            width: un.hole ? un.hole.width : 0
            height: un.hole ? un.hole.height : 0
            radius: un.hole ? un.hole.radius : 0
        }
    }

    Item {
        id: strip
        x: TvMetrics.safeX
        y: aboveK.value - height - 24 + 24 * (1 - show.value)
        width: parent.width - TvMetrics.safeX
        height: un._labelH + (un.items.length > 0 ? un._cardH + un._captionH + 8 : 0)
        opacity: show.value

        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_Left: un.key("left"); break;
            case Qt.Key_Right: un.key("right"); break;
            case Qt.Key_Return:
            case Qt.Key_Enter:
            case Qt.Key_Space:
            case Qt.Key_Select:
                // one press plays; held, it opens the cheat sheet (Ui/TvHelp) instead of repeating
                if (!event.isAutoRepeat) {
                    un.key("ok");
                    okHold.restart();
                }
                break;
            case Qt.Key_Question:
            case Qt.Key_F1:
                if (!event.isAutoRepeat)
                    TvState.openSheet("help");
                break;
            case Qt.Key_Up: un.key("up"); break;
            case Qt.Key_Down: un.key("down"); break;
            case Qt.Key_Escape:
            case Qt.Key_Back:
            case Qt.Key_Backspace: un.key("back"); break;
            default: return;
            }
            event.accepted = true;
        }
        Keys.onReleased: event => {
            if (!event.isAutoRepeat)
                okHold.stop();
        }
        Timer {
            id: okHold
            interval: 800
            onTriggered: TvState.openSheet("help")
        }

        StyledText {
            visible: un.tabs.length === 0
            role: "titleLarge"
            preset: "editorial"
            emphasized: true
            color: "white"
            text: un.ended && countdown.running ? un.label + " · in " + Math.max(1, Math.ceil(un.autoSec * (1 - un._count))) : un.label
        }

        // the tabs: the strip's own (its label, selected: secondary container), then the others (surface pills);
        // the focused one takes the tab's accent, 1.1 and a level-3 lift like the player's buttons
        Row {
            id: tabRow
            visible: un.tabs.length > 0
            spacing: 12
            Repeater {
                model: un._choice ? un.tabs : un.tabs.length > 0 ? [{ label: un.ended && countdown.running ? un.label + " · in " + Math.max(1, Math.ceil(un.autoSec * (1 - un._count))) : un.label,
                    icon: "playlist_play" }].concat(un.tabs) : []
                Item {
                    id: tabPill
                    required property var modelData
                    required property int index
                    readonly property bool focused: un.keys && un.zone === "tabs" && un.tab === index
                    readonly property bool own: un._choice ? index === un.tabSel && !modelData.action : index === 0
                    readonly property color _bg: focused ? TvState.accent : own ? TvState.accentContainer : Qt.alpha(Colors.surface_container_high, 0.85)
                    readonly property color _fg: focused ? TvState.onAccent : own ? TvState.onAccentContainer : Colors.on_surface
                    width: tabLine.implicitWidth + 2 * 24
                    height: un._tabH
                    z: focused ? 2 : 0
                    // the strip's own tab says nothing new when there are no cards under it
                    opacity: own && un.items.length === 0 && !un._choice ? 0.6 : 1

                    SpringValue {
                        id: tabGrow
                        target: tabPill.focused ? TvMetrics.focusScale : 1
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.0005
                    }
                    Item {
                        anchors.fill: parent
                        scale: tabGrow.value
                        Elevation {
                            anchors.fill: parent
                            level: tabPill.focused ? 3 : 0
                            radius: height / 2
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            color: tabPill._bg
                            Behavior on color { ColorFade {} }
                            StateLayer {
                                tint: tabPill._fg
                                hovered: tabHover.hovered
                                pressed: tabTap.pressed
                            }
                        }
                        Row {
                            id: tabLine
                            x: 24
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                name: tabPill.modelData.icon
                                size: 20
                                color: tabPill._fg
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleMedium"
                                preset: "badge"
                                emphasized: tabPill.own || tabPill.focused
                                active: tabPill.own || tabPill.focused
                                color: tabPill._fg
                                text: tabPill.modelData.label
                            }
                        }
                    }
                    HoverHandler {
                        id: tabHover
                        cursorShape: Qt.PointingHandCursor
                        onHoveredChanged: if (hovered) {
                            countdown.stop();
                            un.keepCard();
                        }
                    }
                    TapHandler {
                        id: tabTap
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: {
                            if (un._choice) {
                                if (tabPill.modelData.action) {
                                    un._pickTab(tabPill.index);
                                    return;
                                }
                                if (!un.keys)
                                    un.enter();
                                un.zone = "tabs";
                                un.tab = tabPill.index;
                                if (tabPill.index !== un.tabSel)
                                    un._swap(tabPill.index);
                                un.keepCard();
                            } else if (tabPill.index > 0) {
                                un._pickTab(tabPill.index);
                            } else if (un.items.length > 0) {
                                un.enter();
                            }
                        }
                    }
                }
            }
        }

        // the cards stay in place while they fit on screen, and step by whole cards when reaching the ends
        SpringValue {
            id: scroll
            target: un._free ? un._freeX : un._firstCol * un._step
            stiffness: 380
            ratio: 0.85
            epsilon: 0.3
        }

        // drag the cards sideways 1:1, flung on release; a tap still plays a card
        DragHandler {
            id: drag
            target: null
            yAxis.enabled: false
            cursorShape: Qt.ClosedHandCursor
            property real _from: 0
            onActiveChanged: {
                if (active) {
                    un._scrollBy(0);
                    _from = un._freeX;
                    scroll.instant = true;
                } else {
                    scroll.instant = false;
                    // carry the release speed on as a fling (the spring starts from it)
                    const vx = centroid.velocity.x;
                    scroll.velocity = -vx;
                    un._freeX = un._clampX(un._freeX - vx * 0.3);
                }
            }
            onActiveTranslationChanged: if (active) un._freeX = un._clampX(_from - activeTranslation.x)
        }
        // the wheel: one card per notch; a touchpad's pixel deltas move the strip directly
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            onWheel: event => {
                const px = event.pixelDelta.x !== 0 ? event.pixelDelta.x : event.pixelDelta.y;
                if (px !== 0 && event.phase !== Qt.NoScrollPhase) {
                    un._scrollBy(-px);
                } else {
                    const a = event.angleDelta.x !== 0 ? event.angleDelta.x : event.angleDelta.y;
                    un._scrollBy(-a / 120 * un._step);
                }
            }
        }

        Repeater {
            model: un.items
            Item {
                id: card
                required property var modelData
                required property int index
                readonly property bool focused: un.keys && un.zone === "cards" && un.index === index
                x: index * (un._cardW + un._gap) - scroll.value
                y: un._labelH
                width: un._cardW
                height: un._cardH
                z: focused ? 2 : 0
                opacity: Math.max(0, Math.min(1, 1 + x / un._cardW)) * (un.keys && un.zone === "cards" && !focused ? TvMetrics.dimOthers : 1)

                SpringValue {
                    id: grow
                    target: card.focused ? TvMetrics.focusScale : 1
                    stiffness: 800
                    ratio: 0.6
                    epsilon: 0.0005
                }
                SpringValue {
                    id: corner
                    target: card.focused ? TvMetrics.focusRadius : TvMetrics.restRadius
                    stiffness: 800
                    ratio: 0.8
                    epsilon: 0.05
                }

                Item {
                    anchors.fill: parent
                    scale: grow.value

                    Elevation {
                        anchors.fill: parent
                        level: card.focused ? 3 : 1
                        radius: corner.value
                    }
                    ClippingRectangle {
                        anchors.fill: parent
                        radius: corner.value
                        color: Colors.surface_container_high

                        Icon {
                            anchors.centerIn: parent
                            name: card.modelData.glyph || "smart_display"
                            size: 40
                            color: Colors.on_surface_variant
                            visible: art.status !== Image.Ready && !card.modelData.numeral
                        }
                        // an episode's number until its frame is made
                        StyledText {
                            anchors.centerIn: parent
                            role: "displayMedium"
                            preset: "hero"
                            emphasized: true
                            color: Colors.on_surface_variant
                            text: card.modelData.numeral || ""
                            opacity: text !== "" && art.status !== Image.Ready ? 1 : 0
                            visible: opacity > 0.01
                            Behavior on opacity { Fade { speed: "default" } }
                        }
                        Image {
                            id: art
                            anchors.fill: parent
                            source: card.modelData.art || ""
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                            sourceSize: Qt.size(un._cardW * 1.25, un._cardH * 1.25)
                            opacity: status === Image.Ready ? 1 : 0
                            Behavior on opacity { Fade { speed: "default" } }
                        }
                        // the episode/video playing now: a pill top-left
                        Rectangle {
                            visible: !!card.modelData.playing
                            x: 12
                            y: 12
                            width: playRow.implicitWidth + 24
                            height: 32
                            radius: height / 2
                            color: TvState.accent
                            Row {
                                id: playRow
                                x: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 6
                                Icon {
                                    anchors.verticalCenter: parent.verticalCenter
                                    name: "graphic_eq"
                                    size: 18
                                    color: TvState.onAccent
                                }
                                StyledText {
                                    anchors.verticalCenter: parent.verticalCenter
                                    role: "labelLarge"
                                    preset: "live"
                                    emphasized: true
                                    color: TvState.onAccent
                                    text: "Playing"
                                }
                            }
                        }
                        // watched: a check top-right
                        Rectangle {
                            visible: !!card.modelData.watched && !card.modelData.playing
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 10
                            width: 32
                            height: 32
                            radius: width / 2
                            color: TvState.accentContainer
                            Icon {
                                anchors.centerIn: parent
                                name: "check"
                                size: 20
                                color: TvState.onAccentContainer
                            }
                        }
                        // duration / timestamp badge, bottom-right
                        Rectangle {
                            visible: (card.modelData.sub || "") !== ""
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.rightMargin: 10
                            anchors.bottomMargin: (card.modelData.progress ?? -1) > 0 ? 10 : 8
                            width: durText.implicitWidth + 14
                            height: 24
                            radius: Motion.shapeExtraSmall
                            color: Qt.alpha(Colors.surface_container_lowest, 0.88)
                            StyledText {
                                id: durText
                                anchors.centerIn: parent
                                role: "labelSmall"
                                preset: "clock"
                                emphasized: true
                                color: Colors.on_surface
                                text: card.modelData.sub || ""
                            }
                        }
                        // 4 px progress along the bottom
                        Rectangle {
                            visible: (card.modelData.progress ?? -1) > 0
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            height: 4
                            color: Qt.alpha(Colors.surface, 0.6)
                            Rectangle {
                                width: parent.width * Math.max(0, Math.min(1, card.modelData.progress ?? 0))
                                height: parent.height
                                color: TvState.accent
                            }
                        }
                        // the countdown: a wavy ring with a play glyph, top-left of the first card
                        Item {
                            visible: card.index === 0 && countdown.running
                            x: 12
                            y: 12
                            width: 48
                            height: 48
                            Rectangle {
                                anchors.fill: parent
                                radius: width / 2
                                color: Qt.rgba(0, 0, 0, 0.55)
                            }
                            WavyRing {
                                anchors.fill: parent
                                anchors.margins: 4
                                value: un._count
                                thickness: 4
                                amplitude: 1.5
                                waves: 10
                                activeColor: Colors.primary
                                trackColor: Qt.rgba(1, 1, 1, 0.25)
                            }
                            Icon {
                                anchors.centerIn: parent
                                name: "play_arrow"
                                size: 22
                                color: "white"
                            }
                        }
                        StateLayer {
                            tint: "white"
                            hovered: cardHover.hovered
                            pressed: cardTap.pressed
                        }
                    }
                }

                Column {
                    y: un._cardH * (1 + (grow.value - 1) / 2) + 12
                    width: un._cardW
                    spacing: 2
                    StyledText {
                        width: parent.width
                        role: "titleSmall"
                        emphasized: card.focused || !!card.modelData.playing
                        jp: /[぀-ヿ一-鿿]/.test(text)
                        color: "white"
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                        text: card.modelData.title || ""
                    }
                    StyledText {
                        width: parent.width
                        visible: text !== ""
                        role: "labelMedium"
                        jp: /[぀-ヿ一-鿿]/.test(text)
                        color: Qt.rgba(1, 1, 1, card.focused ? 0.9 : 0.72)
                        elide: Text.ElideRight
                        maximumLineCount: 1
                        text: card.modelData.byline || ""
                    }
                }

                HoverHandler {
                    id: cardHover
                    cursorShape: Qt.PointingHandCursor
                    onHoveredChanged: if (hovered) {
                        countdown.stop();
                        un.keepCard();
                    }
                }
                TapHandler {
                    id: cardTap
                    gesturePolicy: TapHandler.WithinBounds
                    onTapped: un._play(card.index)
                }
            }
        }
    }

    // the strip's cards swallow the pointer (no click reaches mpv below); the rest of the screen stays mpv's
    MouseArea {
        x: strip.x
        y: strip.y + (un.tabs.length > 0 ? 0 : un._labelH)
        width: Math.min(strip.width, Math.max(un.tabs.length > 0 ? tabRow.width : 0, un.items.length * (un._cardW + un._gap)))
        height: strip.height - (un.tabs.length > 0 ? 0 : un._labelH)
        enabled: un.shown
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        z: -1
    }

    // Down while the strip shows: the keys come into it (mpv's Down seek doesn't run)
    Shortcut {
        sequence: "Down"
        enabled: un.downKey && un.shown && !un.keys
        onActivated: un.enter()
    }
    // the control card stays up while the keys are in the strip
    Timer {
        running: un.keys
        interval: 1000
        repeat: true
        onTriggered: un.keepCard()
    }
}
