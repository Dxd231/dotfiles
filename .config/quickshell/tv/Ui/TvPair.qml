import QtQuick
import qs
import qs.Components
import qs.Services

// The phone remote's pairing card (TvState.sheet "pair": IPC `tv remote show`, the app's Show code via
// TvRemote.codeAsked): a basic dialog at TV size like TvConfirm, two columns: the QR code on a white tile (a
// one-time code, TvRemote.pairing), and the words: how to pair, the address to type by hand, a wavy countdown
// ring with the code's time left (a fresh code is made when it runs out), the paired phones (last seen), then
// Forget all (asks via TvConfirm) + Done. When a phone pairs the tile morphs into a round check in the accent
// container, the title says who paired, and the card closes 1.6 s later. Keys: Left/Right + OK, Back = Done;
// the pointer hovers (after a real move) and clicks; a click on the scrim closes it.
Item {
    id: sheet

    anchors.fill: parent

    readonly property bool up: TvState.sheet === "pair"
    readonly property var code: TvRemote.pairing
    readonly property var phones: TvRemote.paired || []
    // the label of the phone that just paired here ("" = still waiting)
    property string done: ""
    Connections {
        target: TvState
        function onPairIndexChanged() { if (sheet.up) TvState.playCue("move"); }
    }
    Connections {
        target: TvRemote
        function onPairedNew(label) {
            if (!sheet.up)
                return;
            sheet.done = label || "Phone";
            TvState.playCue("select");
            closeLater.restart();
        }
    }
    Timer {
        id: closeLater
        interval: 1600
        onTriggered: if (sheet.up) TvState.closeSheet()
    }

    // the code's time left, a tick a second while up; a spent code is replaced at once
    property real now: 0
    readonly property real secs: code ? Math.max(0, code.expires - now) : 0
    Timer {
        interval: 1000
        repeat: true
        running: sheet.up && sheet.done === ""
        onTriggered: {
            sheet.now = Date.now() / 1000;
            if (sheet.code && sheet.secs <= 0)
                TvRemote.pair();
        }
    }
    onCodeChanged: now = Date.now() / 1000

    function ago(t) {
        const s = Math.max(0, Date.now() / 1000 - t);
        if (s < 90)
            return "just now";
        if (s < 3600)
            return Math.round(s / 60) + " min ago";
        if (s < 86400 * 2)
            return Math.round(s / 3600) + " h ago";
        return Math.round(s / 86400) + " days ago";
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
            done = "";
            now = Date.now() / 1000;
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
        width: 1040
        height: Math.max(tile.height, col.height) + 2 * 48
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

        // the QR tile → a round check when a phone pairs
        SpringValue {
            id: paired
            target: sheet.done !== "" ? 1 : 0
            stiffness: 420
            ratio: 0.7
            epsilon: 0.002
        }
        Rectangle {
            id: tile
            x: 48
            anchors.verticalCenter: parent.verticalCenter
            width: 400
            height: 400
            radius: Motion.shapeExtraLarge + (width / 2 - Motion.shapeExtraLarge) * paired.value
            scale: 1 - 0.3 * paired.value
            color: Qt.tint("#ffffff", Qt.alpha(TvState.accentContainer, paired.value))

            Image {
                id: qr
                anchors.fill: parent
                anchors.margins: 20
                source: sheet.code && sheet.code.svg ? "data:image/svg+xml;utf8," + encodeURIComponent(sheet.code.svg) : ""
                sourceSize: Qt.size(720, 720)
                fillMode: Image.PreserveAspectFit
                smooth: false
                opacity: 1 - paired.value
                // a fresh code fades in
                onSourceChanged: if (sheet.up) { qrIn.jump(0); qrIn.target = 1; }
                SpringValue {
                    id: qrIn
                    target: 1
                    value: 1
                    stiffness: 300
                    ratio: 1
                    epsilon: 0.005
                }
                scale: 0.94 + 0.06 * qrIn.value
            }
            LoadingIndicator {
                anchors.centerIn: parent
                contained: true
                containerColor: TvState.accentContainer
                color: TvState.onAccentContainer
                visible: !sheet.code && sheet.done === ""
            }
            Icon {
                anchors.centerIn: parent
                name: "check"
                size: 160
                color: TvState.onAccentContainer
                opacity: paired.value
                scale: 0.4 + 0.6 * paired.value
            }
        }

        Column {
            id: col
            x: tile.x + tile.width + 48
            anchors.verticalCenter: parent.verticalCenter
            width: card.width - x - 48
            spacing: 0

            SwapText {
                width: parent.width
                role: "headlineMedium"
                emphasized: true
                value: sheet.done !== "" ? sheet.done + " paired" : "Pair a phone"
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Item { width: 1; height: 16 }
            SwapText {
                width: parent.width
                role: "bodyLarge"
                color: Colors.on_surface_variant
                value: sheet.done !== "" ? "It drives TV now."
                    : "Scan the code with the TV Remote app. A phone camera without the app opens the remote in its browser."
                wrapMode: Text.Wrap
            }
            Item { width: 1; height: 24 }

            // the address (typed by hand) and the code's time left, as one connected group
            Column {
                width: parent.width
                spacing: 2
                Rectangle {
                    width: parent.width
                    height: 64
                    topLeftRadius: Motion.shapeLarge
                    topRightRadius: Motion.shapeLarge
                    bottomLeftRadius: Motion.shapeExtraSmall
                    bottomRightRadius: Motion.shapeExtraSmall
                    color: Colors.surface_container_highest
                    Icon {
                        x: 20
                        anchors.verticalCenter: parent.verticalCenter
                        name: "link"
                        size: 24
                        color: Colors.on_surface_variant
                    }
                    StyledText {
                        x: 60
                        width: parent.width - x - 20
                        anchors.verticalCenter: parent.verticalCenter
                        role: "titleMedium"
                        preset: "clock"
                        text: TvRemote.ip ? "http://" + TvRemote.ip + ":" + TvRemote.port : "No network"
                        elide: Text.ElideRight
                    }
                }
                Rectangle {
                    width: parent.width
                    height: 64
                    topLeftRadius: Motion.shapeExtraSmall
                    topRightRadius: Motion.shapeExtraSmall
                    bottomLeftRadius: Motion.shapeLarge
                    bottomRightRadius: Motion.shapeLarge
                    color: Colors.surface_container_highest
                    WavyRing {
                        x: 18
                        anchors.verticalCenter: parent.verticalCenter
                        width: 28
                        height: 28
                        value: sheet.code ? sheet.secs / 120 : 0
                        thickness: 3
                        amplitude: 1.2
                        waves: 8
                        gap: 18
                        activeColor: TvState.accent
                        trackColor: Qt.alpha(TvState.accent, 0.3)
                    }
                    StyledText {
                        x: 60
                        anchors.verticalCenter: parent.verticalCenter
                        role: "titleMedium"
                        preset: "clock"
                        text: !sheet.code ? "Making a code…"
                            : "New code in " + Math.floor(sheet.secs / 60) + ":" + String(Math.floor(sheet.secs % 60)).padStart(2, "0")
                    }
                }
            }

            // the paired phones (at most three, newest seen first)
            Item { width: 1; height: sheet.phones.length ? 24 : 0 }
            StyledText {
                visible: sheet.phones.length > 0
                role: "titleSmall"
                preset: "eyebrow"
                color: Colors.on_surface_variant
                text: sheet.phones.length === 1 ? "Paired phone" : sheet.phones.length + " paired phones"
            }
            Item { width: 1; height: sheet.phones.length ? 8 : 0 }
            Repeater {
                model: sheet.phones.slice().sort((a, b) => b.seen - a.seen).slice(0, 3)
                delegate: Item {
                    required property var modelData
                    width: col.width
                    height: 40
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: "mobile"
                        filled: false
                        size: 24
                        color: Colors.on_surface_variant
                    }
                    StyledText {
                        x: 40
                        width: parent.width - x
                        anchors.verticalCenter: parent.verticalCenter
                        role: "bodyLarge"
                        text: modelData.label + "  ·  " + sheet.ago(modelData.seen)
                        elide: Text.ElideRight
                    }
                }
            }

            Item { width: 1; height: 32 }
            Row {
                anchors.right: parent.right
                spacing: 16
                TvPill {
                    visible: sheet.phones.length > 0
                    text: "Forget all"
                    icon: "delete"
                    filled: false
                    danger: true
                    focused: sheet.up && TvState.pairIndex === 0
                    pressed: focused && sheet.pressing
                    onHovered: if (sheet.up && TvState.pointerLive()) TvState.pairIndex = 0
                    onClicked: if (sheet.up) TvState.pairPick(0)
                }
                TvPill {
                    text: "Done"
                    icon: "check"
                    focused: sheet.up && TvState.pairIndex === 1
                    pressed: focused && sheet.pressing
                    onHovered: if (sheet.up && TvState.pointerLive()) TvState.pairIndex = 1
                    onClicked: if (sheet.up) TvState.pairPick(1)
                }
            }
        }
    }
}
