import QtQuick
import qs
import qs.Components
import qs.Services

// "Send to device…" (item menu): LocalSend's nearby devices as an M3E floating card, grown out of the point it was
// asked at like the item menu. Each device is a round avatar (it turns into a cookie under the pointer) with its
// name; a tap sends the items. While the other side decides, the avatar turns; while the files go, a wavy ring
// fills around it; sent, it morphs into a clover with a check; declined or failed, it takes the error colour.
// A tap on a running send stops it; on a finished one, sends again. Arrows + Enter pick, Esc or a click outside
// closes (the sends keep going; the snackbar says how they ended). The worker lives in the main shell
// (Services/Nearby.qml).
Item {
    id: card

    property bool open: false
    property var paths: []
    property point at: Qt.point(0, 0)
    property bool up: false
    property int hi: -1
    signal closed()

    readonly property var devices: Nearby.devices
    readonly property string itemsText: paths.length === 1 ? "“" + paths[0].split("/").pop() + "”" : paths.length + " items"
    property int hoveredIndex: -1
    readonly property bool anyLit: hoveredIndex >= 0 || hi >= 0

    function show(ps, point, fromBar) {
        paths = ps;
        at = point;
        up = fromBar === true;
        hi = -1;
        // the last sends' rings start over
        Object.keys(Nearby.byDevice).forEach(fp => {
            const s = Nearby.byDevice[fp];
            if (s.state !== "waiting" && s.state !== "sending")
                Nearby.clear(fp);
        });
        open = true;
        Nearby.wanted = true;
        box.forceActiveFocus();
    }
    function close() {
        if (!open)
            return;
        open = false;
        Nearby.wanted = false;
        closed();
    }
    function pick(d) {
        const s = Nearby.byDevice[d.fingerprint];
        if (s && (s.state === "waiting" || s.state === "sending"))
            Nearby.stop(s.sid);
        else
            Nearby.send(d.fingerprint, card.paths);
    }

    visible: box.opacity > 0.01

    // outside clicks close it and go no further
    MouseArea {
        anchors.fill: parent
        enabled: card.open
        acceptedButtons: Qt.AllButtons
        onPressed: card.close()
    }

    readonly property bool _left: !up && at.x + box.width + 8 > width
    readonly property bool _above: up || at.y + box.height + 8 > height

    Rectangle {
        id: box
        readonly property int cols: 3
        readonly property real tileW: 96
        width: 24 + cols * tileW + (cols - 1) * 8 + 24
        height: Math.min(card.height - 16, hSpring.value)
        SpringValue {
            id: hSpring
            target: content.implicitHeight + 40
            stiffness: 380
            ratio: 0.8
        }
        x: Math.max(8, Math.min(card.width - width - 8, card.up ? card.at.x - width / 2 : card._left ? card.at.x - width : card.at.x))
        y: Math.max(8, Math.min(card.height - height - 8, card._above ? card.at.y - height : card.at.y))
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container
        clip: true
        transformOrigin: card.up ? Item.Bottom : card._above ? (card._left ? Item.BottomRight : Item.BottomLeft) : (card._left ? Item.TopRight : Item.TopLeft)
        opacity: card.open ? 1 : 0
        Behavior on opacity { Fade {} }
        scale: sc.value
        SpringValue {
            id: sc
            target: card.open ? 1 : 0.85
            stiffness: 800
            ratio: 0.75
            epsilon: 0.001
        }
        Elevation {
            anchors.fill: parent
            z: -1
            level: 2
            radius: parent.radius
        }
        MouseArea { anchors.fill: parent }

        focus: card.open
        Keys.onPressed: e => {
            const n = card.devices.length;
            if (e.key === Qt.Key_Escape) {
                card.close();
            } else if (n && (e.key === Qt.Key_Right || e.key === Qt.Key_Down || e.key === Qt.Key_Tab)) {
                card.hi = card.hi < 0 ? 0 : Math.min(n - 1, card.hi + (e.key === Qt.Key_Down ? box.cols : 1));
            } else if (n && (e.key === Qt.Key_Left || e.key === Qt.Key_Up || e.key === Qt.Key_Backtab)) {
                card.hi = card.hi < 0 ? 0 : Math.max(0, card.hi - (e.key === Qt.Key_Up ? box.cols : 1));
            } else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && card.hi >= 0 && card.hi < n) {
                card.pick(card.devices[card.hi]);
            } else {
                return;
            }
            e.accepted = true;
        }

        Column {
            id: content
            x: 24
            y: 20
            width: parent.width - 48
            spacing: 16

            Row {
                width: parent.width
                spacing: 12
                ShapeBadge {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 40
                    height: 40
                    shapeRest: "cookie9"
                    shapeActive: "cookie9"
                    calmRest: false
                    ownHover: false
                    color: Colors.primary_container
                    Icon {
                        anchors.centerIn: parent
                        name: "send"
                        size: 20
                        color: Colors.on_primary_container
                    }
                }
                Column {
                    width: parent.width - 52
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 4
                    StyledText {
                        role: "titleLarge"
                        preset: "editorial"
                        color: Colors.on_surface
                        text: "Send to device"
                    }
                    StyledText {
                        width: parent.width
                        role: "labelMedium"
                        color: Colors.on_surface_variant
                        elide: Text.ElideRight
                        text: card.itemsText + " · LocalSend"
                    }
                }
            }

            // nobody around yet, or no worker: one calm state in place of the grid
            Item {
                width: parent.width
                height: 148
                visible: opacity > 0.01
                opacity: card.devices.length === 0 ? 1 : 0
                Behavior on opacity { Fade {} }
                Column {
                    anchors.centerIn: parent
                    spacing: 12
                    LoadingIndicator {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 56
                        height: 56
                        contained: true
                        visible: Nearby.up
                        running: card.open && Nearby.up && card.devices.length === 0
                    }
                    ShapeBadge {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: !Nearby.up
                        width: 56
                        height: 56
                        color: Colors.secondary_container
                        Icon {
                            anchors.centerIn: parent
                            size: 24
                            name: "devices_off"
                            color: Colors.on_secondary_container
                        }
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        role: "titleSmall"
                        color: Colors.on_surface
                        text: Nearby.up ? "Looking for devices" : "LocalSend is off"
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: content.width
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        role: "bodySmall"
                        color: Colors.on_surface_variant
                        text: Nearby.up ? "Open LocalSend on the other device, on the same Wi-Fi"
                                        : "It runs in the shell: start the shell to send files"
                    }
                }
            }

            Flow {
                id: grid
                width: parent.width
                spacing: 8
                visible: card.devices.length > 0
                Repeater {
                    model: card.devices
                    delegate: Item {
                        id: tile
                        required property var modelData
                        required property int index
                        readonly property var s: Nearby.byDevice[modelData.fingerprint] || null
                        readonly property string st: s ? s.state : ""
                        readonly property bool running: st === "waiting" || st === "sending"
                        readonly property bool bad: st === "declined" || st === "failed" || st === "busy"
                        readonly property bool lit: tap.hovered || card.hi === index

                        width: box.tileW
                        height: 132
                        z: tile.lit ? 2 : 0
                        opacity: card.anyLit && !tile.lit ? 0.78 : 1
                        Behavior on opacity { Fade {} }
                        SpringValue {
                            id: tileLift
                            target: tap.pressed ? 0.94 : tile.lit ? 1.06 : 1
                            stiffness: 750
                            ratio: 0.62
                            epsilon: 0.001
                        }
                        scale: tileLift.value
                        Appear { frameSpring: true; lift: 0; from: 0.85; delay: tile.index * 40 }

                        // the keyboard/hover pick: a crisp tonal fill under the tile (no outline)
                        Rectangle {
                            anchors.fill: parent
                            radius: Motion.shapeLarge
                            color: Colors.secondary_container
                            opacity: tile.lit ? (tap.pressed ? 0.85 : 0.6) : 0
                            Behavior on opacity { Fade {} }
                        }

                        WavyRing {
                            id: ring
                            anchors.horizontalCenter: avatar.horizontalCenter
                            anchors.verticalCenter: avatar.verticalCenter
                            width: 80
                            height: 80
                            thickness: 4
                            amplitude: 2
                            waves: 12
                            flattenEnds: true
                            value: tile.s && tile.s.total > 0 ? tile.s.done / tile.s.total : 0
                            indeterminate: tile.st === "waiting" || (tile.st === "sending" && !(tile.s && tile.s.total > 0))
                            waving: tile.running && card.open && !!Window.window && Window.window.visible
                            opacity: tile.running ? 1 : 0
                            visible: opacity > 0.01
                            Behavior on opacity { Fade {} }
                        }
                        ShapeBadge {
                            id: avatar
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: 12
                            width: 64
                            height: 64
                            hovered: tile.lit
                            shapeRest: "cookie9"
                            shapeActive: tile.bad ? "boom" : "clover4"
                            active: tile.st === "done" || tile.bad
                            badgeScale: tile.running ? 0.82 : tap.pressed ? 0.94 : 1
                            color: tile.bad ? Colors.error_container : tile.st === "done" ? Colors.tertiary : Colors.primary_container
                            Behavior on color { ColorFade {} }
                            Icon {
                                anchors.centerIn: parent
                                size: 28
                                name: tile.st === "done" ? "check" : tile.bad ? "block"
                                    : tile.modelData.deviceType === "mobile" ? "mobile_3" : tile.modelData.deviceType === "web" ? "public"
                                    : tile.modelData.deviceType === "headless" ? "terminal" : "computer"
                                color: tile.bad ? Colors.on_error_container : tile.st === "done" ? Colors.on_tertiary : Colors.on_primary_container
                            }
                        }
                        Column {
                            anchors.top: avatar.bottom
                            anchors.topMargin: 8
                            width: parent.width
                            spacing: 0
                            StyledText {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                role: "labelLarge"
                                color: tile.lit ? Colors.on_secondary_container : Colors.on_surface
                                elide: Text.ElideRight
                                text: tile.modelData.alias
                            }
                            SwapText {
                                width: parent.width
                                horizontalAlignment: Text.AlignHCenter
                                role: "labelSmall"
                                color: tile.bad ? Colors.error : tile.st === "done" ? Colors.tertiary : Colors.on_surface_variant
                                elide: Text.ElideRight
                                value: tile.st === "waiting" ? (tap.hovered ? "Stop" : "Waiting…")
                                     : tile.st === "sending" ? (tap.hovered ? "Stop" : Math.round(ring.value * 100) + " %")
                                     : tile.st === "done" ? "Sent"
                                     : tile.st === "declined" ? "Declined"
                                     : tile.st === "busy" ? "Busy"
                                     : tile.st === "failed" ? "Failed"
                                     : tile.st === "stopped" ? "Stopped"
                                     : tile.modelData.deviceModel || ""
                            }
                        }
                        MouseArea {
                            id: tap
                            readonly property bool hovered: containsMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: card.hoveredIndex = tile.index
                            onExited: if (card.hoveredIndex === tile.index) card.hoveredIndex = -1
                            onClicked: card.pick(tile.modelData)
                        }
                    }
                }
            }

            Item {
                width: parent.width
                height: 22
                StyledText {
                    anchors.left: parent.left
                    anchors.right: escHint.left
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    role: "labelMedium"
                    color: Colors.on_surface_variant
                    elide: Text.ElideRight
                    visible: Nearby.alias !== ""
                    text: "Visible as “" + Nearby.alias + "”"
                }
                KeyCap {
                    id: escHint
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Esc"
                }
            }
        }
    }
}
