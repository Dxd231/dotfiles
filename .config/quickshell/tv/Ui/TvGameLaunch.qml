import QtQuick
import QtQuick.Effects
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// A game's loading screen (games plan L2), up while TvGames.launching (TvState.launchUp): it grows out of the Play
// pill pressed (TvState.gameFrom; none: the middle) into the whole screen: the game's hero art, deep-blurred under a
// dark scrim, and in the middle its logo (else the cover and the title), the M3E loading indicator and what the
// launch is doing (TvGames.launching.phase), with the time spent once it runs long. The game's window arriving steps
// TV aside (TvState._stepAside), and the screen fades out with the rest of TV over the game (it holds on until
// then). Cancel (the one focus: OK, Back, right click, or the pill in the corner) asks first (TvConfirm,
// "stopLaunch"); a cancel or a crash fades it out where it stands.
Item {
    id: gl

    anchors.fill: parent

    readonly property bool launchUp: TvState.launchUp
    // held over the step-aside so the screen goes with TV, not before it
    property bool _hold: false
    readonly property bool up: launchUp || _hold
    // the game shown (kept while the screen fades out)
    property var _item: null
    property bool _leaving: false
    property rect _from: Qt.rect(0, 0, 0, 0)

    onLaunchUpChanged: {
        if (launchUp) {
            holdOff.stop();
            _hold = false;
            _leaving = false;
            _item = TvGames.launching.item;
            _from = TvState.gameFrom;
            _secs = 0;
        } else {
            // the window came (TV steps aside in the same turn) or the launch ended / was cancelled
            Qt.callLater(() => {
                if (!TvState.shown) {
                    gl._hold = true;
                    holdOff.restart();
                } else {
                    gl._leaving = true;
                }
            });
        }
    }
    // TV's fade over the game is long over by then (the window is hidden): let go unseen
    Timer {
        id: holdOff
        interval: 900
        onTriggered: {
            gl._hold = false;
            gl._leaving = true;
        }
    }

    SpringValue {
        id: k
        target: gl.up ? 1 : 0
        stiffness: gl.up ? 240 : 520
        ratio: gl.up ? 0.9 : 1
        epsilon: 0.002
    }
    visible: k.value > 0.002 || up
    // grown: the frame stays full while it fades out
    readonly property real g: _leaving ? 1 : k.value
    readonly property real _content: _leaving ? k.value : Math.max(0, Math.min(1, (k.value - 0.45) / 0.55))

    // the keys: taken on open, handed back on close (TvConfirm takes them over its question and gives them back)
    property Item _before: null
    onUpChanged: {
        if (up) {
            _before = Window.activeFocusItem;
            keys.forceActiveFocus();
        } else if (keys.focus) {
            // (the stage may be hidden still, after a game: it takes the keys back once TV shows)
            if (_before)
                _before.forceActiveFocus();
            _before = null;
        }
    }
    Item {
        id: keys
        Keys.onPressed: event => {
            event.accepted = true;
            if (!gl.launchUp)
                return;
            TvState.keysDrive();
            switch (event.key) {
            case Qt.Key_Return:
            case Qt.Key_Enter:
            case Qt.Key_Space:
            case Qt.Key_Select:
                if (!event.isAutoRepeat)
                    gl.pressing = true;
                break;
            case Qt.Key_Escape:
            case Qt.Key_Back:
            case Qt.Key_Backspace:
                TvState.playCue("back");
                TvState.askStopLaunch();
                break;
            }
        }
        Keys.onReleased: event => {
            event.accepted = true;
            if (event.isAutoRepeat || !gl.pressing)
                return;
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space || event.key === Qt.Key_Select) {
                gl.pressing = false;
                TvState.playCue("select");
                TvState.askStopLaunch();
            }
        }
    }
    property bool pressing: false
    onVisibleChanged: if (!visible) pressing = false

    // the time spent, shown past 8 s
    property int _secs: 0
    Timer {
        interval: 1000
        repeat: true
        running: gl.launchUp && gl.visible
        onTriggered: gl._secs = Math.round((Date.now() - TvGames.launching.startedAt) / 1000)
    }
    function _status(l) {
        if (!l)
            return "";
        switch (l.phase) {
        case "gamescope": return "Starting gamescope…";
        case "runtime": return "Preparing Proton…";
        case "download": return "Downloading the Proton runtime…";
        case "prefix": return "Setting up the Wine prefix…";
        case "starting": return "Starting " + l.item.title + "…";
        default: return "Launching…";
        }
    }

    // where it grows from: the Play pill, else a small box in the middle
    readonly property rect _start: _from.width > 0 ? _from
        : Qt.rect(width / 2 - 160, height / 2 - 28, 320, 56)
    readonly property real _x: _start.x * (1 - g)
    readonly property real _y: _start.y * (1 - g)
    readonly property real _w: _start.width + (width - _start.width) * g
    readonly property real _h: _start.height + (height - _start.height) * g

    // swallows the pointer (right click / back button = Cancel's question)
    MouseArea {
        anchors.fill: parent
        enabled: gl.launchUp
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton || mouse.button === Qt.BackButton) {
                TvState.playCue("back");
                TvState.askStopLaunch();
            }
        }
        onWheel: wheel => wheel.accepted = true
    }

    ClippingRectangle {
        x: gl._x
        y: gl._y
        width: gl._w
        height: gl._h
        radius: (gl._start.height / 2) * (1 - gl.g)
        color: Colors.surface_container_lowest
        opacity: gl._leaving ? k.value : Math.min(1, k.value * 2.5)
        scale: gl._leaving ? 0.96 + 0.04 * k.value : 1

        // the art at full-screen size wherever the frame is (it uncovers, not stretches)
        Item {
            x: -gl._x
            y: -gl._y
            width: gl.width
            height: gl.height

            // past the edges: the blur reads transparent outside the picture and would darken them
            Image {
                anchors.fill: parent
                anchors.margins: -96
                source: gl._item && gl._item.backdrop || ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                sourceSize: Qt.size(480, 270)
                opacity: status === Image.Ready ? 1 : 0
                Behavior on opacity { Fade {} }
                visible: status === Image.Ready
                layer.enabled: visible
                layer.effect: MultiEffect {
                    blurEnabled: true
                    blur: 1
                    blurMax: 64
                    brightness: -0.4
                    saturation: -0.1
                }
            }
            Rectangle {
                anchors.fill: parent
                color: Colors.scrim
                opacity: 0.55
            }

            // logo (else cover + title), indicator, status
            Column {
                id: mid
                anchors.centerIn: parent
                anchors.verticalCenterOffset: 24 * (1 - gl._content) - 24
                width: 880
                spacing: 0
                opacity: gl._content

                readonly property bool useLogo: !!gl._item && !!gl._item.logo && logo.status !== Image.Error
                readonly property bool useCover: !useLogo && !!gl._item && !!gl._item.poster && cover.status !== Image.Error

                Image {
                    id: logo
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: mid.useLogo
                    width: 720
                    height: 220
                    source: gl._item && gl._item.logo || ""
                    fillMode: Image.PreserveAspectFit
                    sourceSize: Qt.size(1440, 440)
                    asynchronous: true
                    smooth: true
                    opacity: status === Image.Ready ? 1 : 0
                    Behavior on opacity { Fade {} }
                }
                ClippingRectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    visible: mid.useCover
                    width: 200
                    height: 300
                    radius: TvMetrics.focusRadius
                    color: Colors.surface_container_high
                    Image {
                        id: cover
                        anchors.fill: parent
                        source: gl._item && gl._item.poster || ""
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(400, 600)
                        asynchronous: true
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { Fade {} }
                    }
                }
                Item { width: 1; height: mid.useCover ? 32 : 0 }
                StyledText {
                    visible: !mid.useLogo
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    role: "displayMedium"
                    preset: "hero"
                    jp: /[぀-ヿ一-鿿]/.test(gl._item && gl._item.title || "")
                    text: gl._item && gl._item.title || ""
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
                Item { width: 1; height: 56 }
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 96
                    height: 96
                    WavyRing {
                        anchors.fill: parent
                        thickness: 8
                        amplitude: 3.5
                        waves: 0
                        indeterminate: true
                        waving: gl.launchUp
                        activeColor: TvState.accent
                        trackColor: TvState.accentContainer
                    }
                }
                Item { width: 1; height: 28 }
                SwapText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    role: "titleLarge"
                    color: Colors.on_surface
                    value: gl._status(TvGames.launching) || text
                }
                Item { width: 1; height: 8 }
                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    role: "bodyLarge"
                    preset: "clock"
                    color: Colors.on_surface_variant
                    opacity: gl._secs >= 8 ? 1 : 0
                    Behavior on opacity { Fade {} }
                    text: Math.floor(gl._secs / 60) + ":" + String(gl._secs % 60).padStart(2, "0")
                }
            }

            // the one action, in the corner: focused for the keys, hovered by the pointer
            TvPill {
                id: cancel
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.rightMargin: TvMetrics.safeX
                anchors.bottomMargin: TvMetrics.safeX
                opacity: gl._content
                filled: false
                icon: "close"
                text: "Cancel"
                property bool _hover: false
                focused: gl.launchUp && TvState.sheet === "" && (!TvState.pointerMode || _hover)
                pressed: focused && gl.pressing
                onHovered: _hover = true
                onClicked: if (gl.launchUp) {
                    TvState.playCue("select");
                    TvState.askStopLaunch();
                }
                HoverHandler { onHoveredChanged: if (!hovered) cancel._hover = false }
            }
        }
    }
}
