import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// The YouTube player's end screen (Y6): when the last video in the queue ends, the finished video springs into a
// rounded frame at the top right (TvYtView scales its screen into `videoRect` by `side`, as for the About panel) with
// its title and a Replay pill under it; on the left "Up next" with a big hero card for the next video (a wavy ring
// in the Play now pill and a line along the card count `autoSec` down, then it plays, unless TvYouTube.autoplay is off or Cancel was picked), its title and
// byline and the Play now / Cancel pills; along the bottom a strip of the rest (the channel's videos, then
// Recommended). The last frame, blurred, lies behind it all (TvYtView draws it from `grab`).
// Keys (the view routes them here while up): Left/Right move, Up/Down between the hero, Replay and the strip, OK acts;
// Back cancels the countdown, then leaves the player. Leaving the hero (to Replay or the strip) stops the countdown
// too. Pointer: hover focuses, a click acts, the wheel = Up/Down (sideways or Shift = the strip), the strip drags,
// right click = Back, a click on the frame replays.
// Anime (A2, view.anime; it comes up after every episode): "Next episode" over the next episode's own frame (its
// number until the frame is made), TvAnime.autoplay for the countdown, a "Back to show" pill beside Play once nothing
// counts. After a part's last episode: "Season finished" (Movie); the franchise's next part is the hero (no countdown)
// and its other parts the strip; without a next part a finished card (the cover with a check) stands there instead.
Item {
    id: end

    // the TvYtView it sits in
    required property Item view
    readonly property var mp: view.player
    // [{ title, sub, byline, art, glyph, numeral, next, from: "queue" | "channel" | "rec" | "part" }] (TvPlayer's Up
    // next); pick(i) plays one
    property var items: []
    readonly property bool anime: view.anime
    property bool ended: false
    // (not under the About panel: it waits until that closes)
    property bool blocked: false
    signal pick(int index)
    signal replay

    readonly property bool up: ended && !blocked && TvState.playerOpen
    readonly property int autoSec: 10

    // "hero" (button 0 = Play now, 1 = Cancel) | "replay" | "row" (index = items[index + 1])
    property string zone: "hero"
    property int button: 0
    property int index: 0
    // the countdown was cancelled (Cancel, Back, browsing away from the hero)
    property bool stopped: false
    readonly property bool autoOn: anime ? TvAnime.autoplay : TvYouTube.autoplay
    // (anime counts down only to the next episode, never into another part)
    readonly property bool counting: up && autoOn && !!hero && !stopped && (!anime || hero.from === "queue")
    // the first item is the hero, unless it is an anime part that isn't the next one (those all go in the strip)
    readonly property bool _heroed: items.length > 0 && (!anime || items[0].from !== "part" || !!items[0].next)
    readonly property var hero: _heroed ? items[0] : null
    readonly property var rest: _heroed ? items.slice(1) : items
    // an anime part's end with no part after it: the finished card, its "Back to show" pill is button 1
    readonly property bool fin: anime && !hero
    readonly property bool _seasonEnd: anime && (!hero || hero.from === "part")
    // "Back to show" stands beside Play (anime, nothing counting)
    readonly property bool backPill: anime && !counting

    anchors.fill: parent

    // ---- geometry: the frame top right, the column on the left, the strip along the bottom ----
    readonly property real side: k.value
    readonly property rect videoRect: {
        const w = Math.round(width * 0.32), h = Math.round(w * height / Math.max(1, width));
        return Qt.rect(width - TvMetrics.safeX - w, 120, w, h);
    }
    readonly property real heroW: 640
    readonly property real heroH: 360
    readonly property real cardW: 304
    readonly property real cardH: 171
    readonly property real gap: 24
    readonly property real rowTop: height - 80 - cardH

    // a grab of the last frame (TvYtView blurs it behind the screen); the thumbnail until it comes
    property string grab: ""
    // the video ended on a (near) black frame, as many fade out: the thumbnail stands in for it, in the frame
    // (TvYtView lays `thumb` over it) and blurred behind
    property bool dark: false
    readonly property string thumb: TvYouTube.thumbOf(view.vid) || (view.item ? view.item.thumb || view.item.backdrop || "" : "")
    property var _grabbed: null
    onUpChanged: {
        if (up) {
            stopped = false;
            zone = hero || fin ? "hero" : "replay";
            button = fin ? 1 : 0;
            index = 0;
            _free = false;
            _hoverHeld = false;
            dark = false;
            grab = thumb;
            mp.mpv.grabToImage(r => {
                end._grabbed = r;
                end.grab = r.url;
                probe.source = r.url;
            }, Qt.size(480, 270));
        } else {
            probe.source = "";
        }
    }
    // the grab's brightness: drawn into a 16×9 canvas and averaged
    Image {
        id: probe
        visible: false
        onStatusChanged: if (status === Image.Ready) meter.requestPaint()
    }
    Canvas {
        id: meter
        width: 16
        height: 9
        opacity: 0
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Immediate
        onPaint: {
            if (probe.status !== Image.Ready)
                return;
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            ctx.drawImage(probe, 0, 0, width, height);
            const d = ctx.getImageData(0, 0, width, height).data;
            let sum = 0;
            for (let i = 0; i < d.length; i += 4)
                sum += 0.2126 * d[i] + 0.7152 * d[i + 1] + 0.0722 * d[i + 2];
            const dark = sum / (d.length / 4) < 14;
            if (dark && end.thumb !== "" && end.up) {
                end.dark = true;
                end.grab = end.thumb;
            }
        }
    }
    onItemsChanged: {
        index = Math.max(0, Math.min(index, rest.length - 1));
        if (zone === "row" && rest.length === 0)
            zone = hero || fin ? "hero" : "replay";
    }

    function stop() { stopped = true; }
    function play(i) {
        stop();
        if (i >= 0 && i < items.length)
            pick(i);
    }
    function act() {
        if (zone === "hero") {
            if (button === 0)
                play(0);
            else if (counting || !backPill) {
                stop();
                button = 0;
            } else {
                stop();
                TvState.back();
            }
        } else if (zone === "replay") {
            stop();
            replay();
        } else {
            play(index + (_heroed ? 1 : 0));
        }
    }
    // up | down | left | right | ok | back
    function key(name) {
        if (name === "back") {
            if (counting) {
                stop();
                if (zone === "hero")
                    button = 0;
            } else {
                TvState.back();
            }
            return;
        }
        if (name === "ok")
            return act();
        _adopt(name);
        if (zone === "hero") {
            if (name === "left")
                button = fin ? 1 : 0;
            else if (name === "right" && button === 0 && (counting || backPill))
                button = 1;
            else if (name === "right")
                go("replay");
            else if (name === "down" && rest.length > 0)
                go("row");
        } else if (zone === "replay") {
            if (name === "left" && (hero || fin)) {
                zone = "hero";
                button = counting || backPill ? 1 : 0;
            } else if (name === "down" && rest.length > 0) {
                go("row");
            }
        } else {
            if (name === "left" || name === "right")
                index = Math.max(0, Math.min(rest.length - 1, index + (name === "right" ? 1 : -1)));
            else if (name === "up" && (hero || fin)) {
                zone = "hero";
                button = fin ? 1 : 0;
            } else if (name === "up")
                zone = "replay";
        }
    }
    // the keys browse away from the hero: no autoplay under them
    function go(z) {
        stop();
        zone = z;
    }
    // the pointer: hover focuses (only after a real move, not a card sliding under a resting pointer)
    function hoverFocus(z, i) {
        if (!TvState.pointerLive())
            return;
        if (z !== "hero")
            stop();
        zone = z;
        if (z === "hero")
            button = i;
        else if (z === "row") {
            // the strip holds still under the pointer (no scrolling toward the hovered card)
            if (!_free) {
                _freeX = scroll.value;
                _free = true;
                _hoverHeld = true;
            }
            index = i;
        }
    }

    // ---- the countdown ----
    property real _count: 0
    NumberAnimation {
        id: countdown
        target: end
        property: "_count"
        from: 0
        to: 1
        duration: end.autoSec * 1000
        onFinished: if (end._count >= 1 && end.counting) end.play(0)
    }
    onCountingChanged: {
        if (counting) {
            _count = 0;
            countdown.restart();
        } else {
            countdown.stop();
            if (button === 1 && !backPill)
                button = 0;
        }
    }

    SpringValue {
        id: k
        target: end.up ? 1 : 0
        stiffness: end.up ? 300 : 500
        ratio: end.up ? 0.85 : 1
        epsilon: 0.001
    }
    visible: k.value > 0.002
    // the parts come in after the frame has started shrinking
    readonly property real _in: Math.max(0, k.value * 1.5 - 0.5)

    // the pointer: everything is swallowed (nothing reaches the paused player); right click / the back button =
    // Back; the wheel = Up/Down, sideways = the strip
    MouseArea {
        anchors.fill: parent
        enabled: end.up
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: Qt.ArrowCursor
        onClicked: m => { if (m.button === Qt.RightButton || m.button === Qt.BackButton) end.key("back"); }
        onWheel: wheel => {
            const dx = wheel.angleDelta.x, dy = wheel.angleDelta.y;
            if (Math.abs(dx) > Math.abs(dy) || (wheel.modifiers & Qt.ShiftModifier)) {
                if (end.rest.length > 0)
                    end._scrollBy(-(dx !== 0 ? dx : dy) / 120 * end._step);
            } else if (dy !== 0) {
                end.key(dy < 0 ? "down" : "up");
            }
        }
    }

    // ---- the finished video: its title and Replay under the frame (the frame itself is TvYtView's screen) ----
    MouseArea {
        x: end.videoRect.x
        y: end.videoRect.y
        width: end.videoRect.width
        height: end.videoRect.height
        enabled: end.up
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPositionChanged: end.hoverFocus("replay", 0)
        onClicked: {
            end.zone = "replay";
            end.act();
        }
    }
    Column {
        x: end.videoRect.x
        y: end.videoRect.y + end.videoRect.height + 24 + 24 * (1 - end._in)
        width: end.videoRect.width
        spacing: 20
        opacity: end._in

        StyledText {
            width: parent.width
            role: "titleMedium"
            emphasized: true
            jp: /[぀-ヿ一-鿿]/.test(text)
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            color: Qt.rgba(1, 1, 1, 0.85)
            text: end.view.title || end.mp.title || ""
        }
        TvPill {
            filled: false
            accentFocus: true
            icon: "replay"
            text: "Replay"
            focused: end.up && end.zone === "replay"
            onHovered: end.hoverFocus("replay", 0)
            onClicked: {
                end.zone = "replay";
                end.act();
            }
        }
    }

    // ---- Up next: the heading, the hero card, its text and the pills ----
    Item {
        x: TvMetrics.safeX
        y: 72 + 32 * (1 - end._in)
        width: end.videoRect.x - 2 * TvMetrics.safeX
        height: end.rowTop - 72
        opacity: end._in

        Row {
            id: heading
            spacing: 14
            StyledText {
                id: headText
                role: "headlineMedium"
                preset: "editorial"
                emphasized: true
                color: "white"
                text: end.anime ? (!end._seasonEnd ? "Next episode" : end.view.item && end.view.item.movie ? "Movie finished" : "Season finished")
                    : end.hero ? "Up next" : "That's the end"
            }
            SwapText {
                anchors.baseline: headText.baseline
                role: "titleLarge"
                color: Qt.rgba(1, 1, 1, 0.75)
                value: end.counting ? "in " + Math.max(1, Math.ceil(end.autoSec * (1 - end._count))) : ""
            }
        }
        StyledText {
            visible: !end.hero && !end.anime
            y: heading.height + 24
            role: "titleLarge"
            color: Qt.rgba(1, 1, 1, 0.75)
            text: "Replay it, or Back to leave"
        }

        // the hero card: the next video's thumbnail, its length, the countdown ring and a line along the bottom
        Item {
            id: heroCard
            visible: !!end.hero
            y: heading.height + 24
            width: end.heroW
            height: end.heroH
            readonly property bool lit: end.up && end.zone === "hero" && end.button === 0

            SpringValue {
                id: heroGrow
                target: heroCard.lit ? 1.04 : 1
                stiffness: 800
                ratio: 0.6
                epsilon: 0.0005
            }
            Item {
                anchors.fill: parent
                scale: heroGrow.value
                transformOrigin: Item.TopLeft
                Elevation {
                    anchors.fill: parent
                    level: heroCard.lit ? 3 : 1
                    radius: Motion.shapeExtraLarge
                }
                ClippingRectangle {
                    anchors.fill: parent
                    radius: Motion.shapeExtraLarge
                    color: Colors.surface_container_high

                    Icon {
                        anchors.centerIn: parent
                        name: end.hero ? end.hero.glyph || "smart_display" : "smart_display"
                        size: 56
                        color: Colors.on_surface_variant
                        visible: heroArt.status !== Image.Ready && !(end.hero && end.hero.numeral)
                    }
                    // an episode's number until its frame is made
                    StyledText {
                        anchors.centerIn: parent
                        role: "displayLarge"
                        preset: "hero"
                        emphasized: true
                        color: Colors.on_surface_variant
                        text: end.hero ? end.hero.numeral || "" : ""
                        opacity: text !== "" && heroArt.status !== Image.Ready ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade { speed: "default" } }
                    }
                    Image {
                        id: heroArt
                        anchors.fill: parent
                        source: end.hero ? end.hero.art || "" : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize: Qt.size(end.heroW, end.heroH)
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { Fade { speed: "default" } }
                    }
                    StateLayer {
                        tint: "white"
                        hovered: heroHover.hovered
                        pressed: heroTap.pressed
                    }
                    // the length, bottom right
                    Rectangle {
                        visible: lenText.text !== ""
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 16
                        width: lenText.implicitWidth + 20
                        height: 32
                        radius: Motion.shapeSmall
                        color: Qt.rgba(0, 0, 0, 0.7)
                        StyledText {
                            id: lenText
                            anchors.centerIn: parent
                            role: "labelLarge"
                            preset: "clock"
                            emphasized: true
                            color: "white"
                            text: end.hero ? end.hero.sub || "" : ""
                        }
                    }
                    // the countdown (its ring is in the Play now pill): a line filling along the bottom
                    SpringValue {
                        id: ringIn
                        target: end.counting ? 1 : 0
                        stiffness: 500
                        ratio: 1
                        epsilon: 0.005
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width * end._count
                        height: 6
                        color: TvState.accent
                        opacity: ringIn.value
                    }
                }
            }
            HoverHandler {
                id: heroHover
                cursorShape: Qt.PointingHandCursor
                onPointChanged: end.hoverFocus("hero", 0)
            }
            TapHandler {
                id: heroTap
                gesturePolicy: TapHandler.WithinBounds
                onTapped: end.play(0)
            }
        }

        Column {
            visible: !!end.hero
            y: heroCard.y + end.heroH + 24
            width: end.heroW
            spacing: 6
            StyledText {
                width: parent.width
                role: "headlineSmall"
                emphasized: true
                jp: /[぀-ヿ一-鿿]/.test(text)
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: "white"
                text: end.hero ? end.hero.title || "" : ""
            }
            StyledText {
                width: parent.width
                visible: text !== ""
                role: "titleMedium"
                elide: Text.ElideRight
                color: Qt.rgba(1, 1, 1, 0.75)
                text: end.hero ? end.hero.byline || "" : ""
            }
            Item { width: 1; height: 18 }
            Row {
                spacing: 16
                TvPill {
                    icon: "play_arrow"
                    text: end.hero && end.hero.action ? end.hero.action : "Play now"
                    ring: end.counting ? end._count : -1
                    focused: end.up && end.zone === "hero" && end.button === 0
                    onHovered: end.hoverFocus("hero", 0)
                    onClicked: end.play(0)
                }
                // Cancel stops the countdown and goes (fades, shrinks; its width folds away)
                Item {
                    width: cancel.implicitWidth * cancelIn.value
                    height: cancel.implicitHeight
                    opacity: cancelIn.value
                    visible: opacity > 0.01
                    SpringValue {
                        id: cancelIn
                        target: end.counting ? 1 : 0
                        stiffness: 600
                        ratio: 0.85
                        epsilon: 0.005
                    }
                    TvPill {
                        id: cancel
                        scale: 0.8 + 0.2 * cancelIn.value
                        filled: false
                        accentFocus: true
                        icon: "close"
                        text: "Cancel"
                        focused: end.up && end.zone === "hero" && end.button === 1
                        onHovered: end.hoverFocus("hero", 1)
                        onClicked: {
                            end.stop();
                            end.button = 0;
                        }
                    }
                }
                // anime, nothing counting: back to the show's page (it folds in where Cancel folded away)
                Item {
                    width: backShow.implicitWidth * backIn.value
                    height: backShow.implicitHeight
                    opacity: backIn.value
                    visible: opacity > 0.01
                    SpringValue {
                        id: backIn
                        target: end.backPill ? 1 : 0
                        stiffness: 600
                        ratio: 0.85
                        epsilon: 0.005
                    }
                    TvPill {
                        id: backShow
                        scale: 0.8 + 0.2 * backIn.value
                        filled: false
                        accentFocus: true
                        icon: "arrow_back"
                        text: "Back to show"
                        focused: end.up && end.zone === "hero" && end.button === 1 && end.backPill
                        onHovered: end.hoverFocus("hero", 1)
                        onClicked: TvState.back()
                    }
                }
            }
        }

        // a part's end with no part after it: the cover with a check, the show, its episodes, Back to show
        Row {
            visible: end.fin
            y: heading.height + 24
            spacing: 40
            Item {
                width: Math.round(end.heroH * 2 / 3)
                height: end.heroH
                Elevation {
                    anchors.fill: parent
                    level: 1
                    radius: Motion.shapeExtraLarge
                }
                ClippingRectangle {
                    anchors.fill: parent
                    radius: Motion.shapeExtraLarge
                    color: Colors.surface_container_high
                    Icon {
                        anchors.centerIn: parent
                        name: "movie"
                        size: 56
                        color: Colors.on_surface_variant
                        visible: finArt.status !== Image.Ready
                    }
                    Image {
                        id: finArt
                        anchors.fill: parent
                        source: end.view.item ? end.view.item.poster || end.view.item.thumb || "" : ""
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        sourceSize: Qt.size(parent.width * 1.25, parent.height * 1.25)
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { Fade { speed: "default" } }
                    }
                }
                // the check pops in after the card
                Rectangle {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: -16
                    width: 72
                    height: 72
                    radius: width / 2
                    color: TvState.accent
                    scale: checkIn.value
                    SpringValue {
                        id: checkIn
                        target: end.fin && end._in > 0.9 ? 1 : 0
                        stiffness: 700
                        ratio: 0.5
                        epsilon: 0.002
                    }
                    Icon {
                        anchors.centerIn: parent
                        name: "check"
                        size: 40
                        color: TvState.onAccent
                    }
                }
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, end.videoRect.x - 2 * TvMetrics.safeX - end.heroH * 2 / 3 - 40 - 40)
                spacing: 6
                StyledText {
                    width: parent.width
                    role: "headlineSmall"
                    emphasized: true
                    jp: /[぀-ヿ一-鿿]/.test(text)
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    color: "white"
                    text: end.view.item ? end.view.item.title || "" : ""
                }
                StyledText {
                    width: parent.width
                    role: "titleMedium"
                    elide: Text.ElideRight
                    color: Qt.rgba(1, 1, 1, 0.75)
                    text: {
                        const it = end.view.item;
                        if (!it)
                            return "";
                        const n = it.episodes || 0;
                        return [it.partLabel || "", it.movie ? "" : n + (n === 1 ? " episode" : " episodes")].filter(x => x !== "").join(" · ");
                    }
                }
                Item { width: 1; height: 18 }
                TvPill {
                    filled: false
                    accentFocus: true
                    icon: "arrow_back"
                    text: "Back to show"
                    focused: end.up && end.zone === "hero" && end.fin
                    onHovered: end.hoverFocus("hero", 1)
                    onClicked: TvState.back()
                }
            }
        }
    }

    // ---- the strip: the rest, one in from the left like Up next's ----
    readonly property real _step: cardW + gap
    readonly property real _maxScroll: Math.max(0, rest.length * _step - gap - (width - 2 * TvMetrics.safeX))
    property bool _free: false
    property real _freeX: 0
    function _clampX(v) { return Math.max(0, Math.min(_maxScroll, v)); }
    function _scrollBy(dx) {
        stop();
        _hoverHeld = false;
        if (!_free) {
            _freeX = scroll.value;
            _free = true;
        }
        _freeX = _clampX(_freeX + dx);
    }
    // after a pointer scroll, the keys start from the card one in from the left
    // (held by hover: the hovered card stays the focus and the keys step on from it)
    property bool _hoverHeld: false
    function _adopt(name) {
        if (!_free)
            return;
        if (_hoverHeld) {
            // only a step along the strip lets it scroll again
            if (name === "left" || name === "right") {
                _free = false;
                _hoverHeld = false;
            }
            return;
        }
        _free = false;
        index = Math.max(0, Math.min(rest.length - 1, Math.round(_freeX / _step) + (_freeX > 0.5 ? 1 : 0)));
    }
    readonly property string rowLabel: {
        const from = rest.map(x => x.from);
        if (anime)
            return from.every(f => f === "queue") ? "Later episodes" : "More in this series";
        if (from.length > 0 && from.every(f => f === "channel"))
            return view.item && view.item.channel ? "More from " + view.item.channel : "More from this channel";
        if (from.length > 0 && from.every(f => f === "rec"))
            return "Recommended";
        if (from.length > 0 && from.every(f => f === "queue"))
            return "Later in the queue";
        return "More to watch";
    }
    SpringValue {
        id: scroll
        target: end._free ? end._freeX : end._clampX((end.index - 1) * end._step)
        stiffness: 380
        ratio: 0.85
        epsilon: 0.3
    }
    readonly property real _rowIn: Math.max(0, k.value * 2 - 1)

    Item {
        id: strip
        visible: end.rest.length > 0
        x: TvMetrics.safeX
        y: end.rowTop - 48 + 48 * (1 - end._rowIn)
        width: parent.width - TvMetrics.safeX
        height: 48 + end.cardH
        opacity: end._rowIn

        StyledText {
            role: "titleLarge"
            preset: "editorial"
            emphasized: true
            color: "white"
            text: end.rowLabel
        }

        DragHandler {
            target: null
            yAxis.enabled: false
            cursorShape: Qt.ClosedHandCursor
            property real _from: 0
            onActiveChanged: {
                if (active) {
                    end._scrollBy(0);
                    _from = end._freeX;
                    scroll.instant = true;
                } else {
                    scroll.instant = false;
                    const vx = centroid.velocity.x;
                    scroll.velocity = -vx;
                    end._freeX = end._clampX(end._freeX - vx * 0.3);
                }
            }
            onActiveTranslationChanged: if (active) end._freeX = end._clampX(_from - activeTranslation.x)
        }

        Repeater {
            model: end.rest
            Item {
                id: card
                required property var modelData
                required property int index
                readonly property bool focused: end.up && end.zone === "row" && end.index === index
                x: index * end._step - scroll.value
                y: 48
                width: end.cardW
                height: end.cardH
                z: focused ? 2 : 0
                opacity: Math.max(0, Math.min(1, 1 + x / (end.cardW / 2))) * (end.zone === "row" && !focused ? TvMetrics.dimOthers : 1)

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
                            anchors.verticalCenterOffset: -16
                            name: card.modelData.glyph || "smart_display"
                            size: 40
                            color: Colors.on_surface_variant
                            visible: art.status !== Image.Ready && !card.modelData.numeral
                        }
                        StyledText {
                            anchors.centerIn: parent
                            anchors.verticalCenterOffset: -16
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
                            sourceSize: Qt.size(end.cardW * 1.25, end.cardH * 1.25)
                            opacity: status === Image.Ready ? 1 : 0
                            Behavior on opacity { Fade { speed: "default" } }
                        }
                        Rectangle {
                            anchors.fill: parent
                            color: Qt.alpha(Colors.surface_container_lowest, 0.58)
                        }
                        Column {
                            x: 16
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: 12
                            width: parent.width - 32
                            spacing: 2
                            StyledText {
                                width: parent.width
                                role: "titleMedium"
                                emphasized: true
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
                                color: Qt.rgba(1, 1, 1, 0.8)
                                elide: Text.ElideRight
                                // (an episode's show is the one playing: not on every card)
                                text: [card.modelData.from === "queue" && end.anime ? "" : card.modelData.byline, card.modelData.sub].filter(x => x).join(" · ")
                            }
                        }
                    }
                }
                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                    onPointChanged: end.hoverFocus("row", card.index)
                }
                TapHandler {
                    gesturePolicy: TapHandler.WithinBounds
                    onTapped: end.play(card.index + (end._heroed ? 1 : 0))
                }
            }
        }
    }
}
