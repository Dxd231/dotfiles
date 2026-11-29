import QtQuick
import qs
import qs.Components
import qs.Services

// TV's yes / no question (TvState.sheet "confirm", TvState.confirm via TvState.ask: Unsubscribe, Remove a games
// folder): M3's basic dialog at 10-foot size (docs/m3e/components.md "Dialogs"): a surface_container_high card, 28 →
// extra-extra-large corners, a round picture (the channel's avatar) or glyph on top, the question (headlineMedium) and
// what it does (bodyLarge), then the actions on the trailing edge, the confirm closest to it: Cancel (tonal, focused
// first: the safe one) and the action (error). Left/Right + OK, Back = Cancel; the
// pointer hovers (after a real move: TvState.pointerLive) and clicks, a click on the scrim cancels. Opens and closes like the power menu (scrim fade, card
// rising 24 px from 0.92), and takes the keys while up.
Item {
    id: sheet

    anchors.fill: parent

    readonly property bool up: TvState.sheet === "confirm"
    readonly property var c: TvState.confirm || ({})
    Connections {
        target: TvState
        function onConfirmIndexChanged() { if (sheet.up) TvState.playCue("move"); }
    }

    SpringValue {
        id: k
        target: sheet.up ? 1 : 0
        stiffness: sheet.up ? 380 : 600
        ratio: sheet.up ? 0.8 : 1
        epsilon: 0.002
    }
    visible: k.value > 0.002

    // the keys: taken on open, handed back on close
    property Item _before: null
    onUpChanged: {
        if (up) {
            _before = Window.activeFocusItem;
            keys.forceActiveFocus();
        } else if (keys.activeFocus) {
            if (_before && _before.visible)
                _before.forceActiveFocus();
            _before = null;
        }
    }

    Rectangle {
        anchors.fill: parent
        color: Colors.scrim
        opacity: 0.6 * k.value
    }
    MouseArea {
        anchors.fill: parent
        enabled: sheet.up
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        onClicked: {
            TvState.playCue("back");
            TvState.closeSheet();
        }
        onWheel: wheel => wheel.accepted = true
    }

    Item {
        id: keys
        focus: false
        Keys.onPressed: event => {
            if (!sheet.up)
                return;
            switch (event.key) {
            case Qt.Key_Left: TvState.sheetKey("left"); break;
            case Qt.Key_Right: TvState.sheetKey("right"); break;
            case Qt.Key_Return:
            case Qt.Key_Enter:
            case Qt.Key_Space:
            case Qt.Key_Select:
                if (!event.isAutoRepeat)
                    sheet.pressing = true;
                break;
            case Qt.Key_Escape:
            case Qt.Key_Back:
            case Qt.Key_Backspace:
                TvState.playCue("back");
                TvState.sheetKey("back");
                break;
            case Qt.Key_HomePage: TvState.home(); break;
            }
            event.accepted = true;
        }
        Keys.onReleased: event => {
            event.accepted = true;
            if (event.isAutoRepeat || !sheet.pressing)
                return;
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space || event.key === Qt.Key_Select) {
                sheet.pressing = false;
                TvState.playCue("select");
                TvState.sheetKey("ok");
            }
        }
    }
    property bool pressing: false
    onVisibleChanged: if (!visible) pressing = false

    Item {
        id: card
        width: 680
        height: col.height + 2 * 40
        anchors.centerIn: parent
        anchors.verticalCenterOffset: 24 * (1 - k.value)
        opacity: Math.min(1, k.value * 1.6)
        scale: 0.92 + 0.08 * k.value

        Elevation {
            anchors.fill: parent
            level: 3
            radius: bg.radius
        }
        Rectangle {
            id: bg
            anchors.fill: parent
            radius: Motion.shapeExtraExtraLarge
            color: Qt.alpha(Colors.surface_container_high, 0.92)
        }
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
        }

        Column {
            id: col
            x: 40
            y: 40
            width: parent.width - 80
            spacing: 0

            TvShapeArt {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 96
                height: 96
                source: sheet.c.thumb || ""
                restShape: "circle"
                glyph: sheet.c.glyph || "help"
                sourceSize: 192
            }
            Item { width: 1; height: 24 }
            StyledText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                role: "headlineMedium"
                preset: "editorial"
                emphasized: true
                jp: /[぀-ヿ一-鿿]/.test(sheet.c.question || "")
                text: sheet.c.question || ""
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Item { width: 1; height: 16 }
            StyledText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                role: "bodyLarge"
                color: Colors.on_surface_variant
                text: sheet.c.body || ""
                wrapMode: Text.Wrap
            }
            Item { width: 1; height: 32 }
            Row {
                anchors.right: parent.right
                spacing: 16
                TvPill {
                    text: "Cancel"
                    filled: false
                    focused: sheet.up && TvState.confirmIndex === 0
                    pressed: focused && sheet.pressing
                    onHovered: if (sheet.up && TvState.pointerLive()) TvState.confirmIndex = 0
                    onClicked: if (sheet.up) TvState.confirmPick(0)
                }
                TvPill {
                    text: sheet.c.action || "OK"
                    icon: sheet.c.actionIcon || "check"
                    danger: true
                    focused: sheet.up && TvState.confirmIndex === 1
                    pressed: focused && sheet.pressing
                    onHovered: if (sheet.up && TvState.pointerLive()) TvState.confirmIndex = 1
                    onClicked: if (sheet.up) TvState.confirmPick(1)
                }
            }
        }
    }
}
