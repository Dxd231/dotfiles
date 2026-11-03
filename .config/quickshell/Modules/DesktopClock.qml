pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components

// Desktop clock widget: a card above the windows (Top layer) that a keybind shows and hides. Two faces,
// digital (hours and minutes as a connected pair of pills) and analog (cookie dial), switched by clicking the
// card or `qs ipc call clock cycleFace`. Seconds are motion only: a spinning shape / an orbiting dot.
// Drag the card to move it; the spot is remembered. The window covers the screen (never resized) with a click
// mask over the card, so the rest of the desktop stays clickable and the card springs inside it.
Scope {
    id: root

    property bool shown: false
    property string face: "digital"   // digital | analog
    // card top-left in window px; negative = centred
    property real posX: -1
    property real posY: -1
    readonly property bool analog: face === "analog"

    function save() {
        adapter.shown = shown;
        adapter.face = face;
        adapter.posX = posX;
        adapter.posY = posY;
        store.writeAdapter();
    }
    function show() { shown = true; save(); }
    function hide() { shown = false; save(); }
    function toggle() { shown = !shown; save(); }
    function setFace(name) {
        if (name !== "digital" && name !== "analog")
            return;
        face = name;
        save();
    }
    // root.analog, not analog: a bare `analog` once resolved to the analog face Item and always picked digital
    function cycleFace() { setFace(root.analog ? "digital" : "analog"); }
    function resetPosition() { posX = -1; posY = -1; holder.place(); save(); }

    FileView {
        id: store
        path: Paths.state + "/desktop_clock.json"
        printErrors: false
        blockLoading: true
        onLoaded: {
            root.shown = adapter.shown;
            root.face = adapter.face === "analog" ? "analog" : "digital";
            root.posX = adapter.posX;
            root.posY = adapter.posY;
            holder.place();
        }
        JsonAdapter {
            id: adapter
            property bool shown: false
            property string face: "digital"
            property real posX: -1
            property real posY: -1
        }
    }

    IpcHandler {
        target: "clock"

        function toggle(): void { root.toggle(); }
        function open(): void { root.show(); }
        function close(): void { root.hide(); }
        function setFace(name: string): void { root.setFace(name); }
        function cycleFace(): void { root.cycleFace(); }
        function resetPosition(): void { root.resetPosition(); }
        function status(): string {
            return JSON.stringify({ shown: root.shown, face: root.face, visible: win.visible, card: { x: holder.x, y: holder.y, w: holder.width, h: holder.height }, window: { w: win.width, h: win.height } });
        }
    }

    SystemClock {
        id: sysClock
        precision: SystemClock.Seconds
    }
    // local seconds since the epoch: continuous across midnight, so the spring angles never wrap backwards
    readonly property real epoch: Math.floor(sysClock.date.getTime() / 1000) - sysClock.date.getTimezoneOffset() * 60
    readonly property int secs: sysClock.date.getSeconds()
    // Hand angles count from when the shell started (no bindings: read once). Raw epoch angles (~1e10°) are
    // past float precision in the scene graph, so a 6° tick rounded away and the seconds dot never moved.
    readonly property real startEpoch: Math.floor(Date.now() / 1000) - new Date().getTimezoneOffset() * 60
    readonly property real run: epoch - startEpoch
    readonly property real secAngle: (startEpoch % 60) * 6 + run * 6
    readonly property real minAngle: (startEpoch % 3600) / 10 + run / 10
    readonly property real hourAngle: (startEpoch % 43200) / 120 + run / 120

    PanelWindow {
        id: win
        WlrLayershell.namespace: "quickshell:desktop_clock"
        WlrLayershell.layer: WlrLayer.Top
        exclusiveZone: 0
        visible: root.shown || holder.t > 0.01
        anchors { left: true; right: true; top: true; bottom: true }
        onWidthChanged: holder.place()
        onHeightChanged: holder.place()
        color: "transparent"
        mask: Region { item: holder }

        Item {
            id: holder
            width: 440
            height: 348

            // the saved spot (or the centre), kept on screen
            function place() {
                if (mover.active || win.width <= 0)
                    return;
                const mx = Math.max(0, win.width - width), my = Math.max(0, win.height - height);
                x = root.posX < 0 ? mx / 2 : Math.min(mx, root.posX);
                y = root.posY < 0 ? my / 2 : Math.min(my, root.posY);
            }
            Component.onCompleted: place()

            // enter / exit: one spring both ways
            property real t: root.shown ? 1 : 0
            Behavior on t { Spring { speed: "default" } }
            opacity: Math.max(0, Math.min(1, t * 1.6))
            scale: (0.92 + 0.08 * Math.max(0, t)) * lift
            // picked up while dragged: a touch bigger, deeper shadow
            property real lift: mover.active ? 1.03 : 1
            Behavior on lift { Spring { speed: "fast" } }
            transform: Translate { y: (1 - holder.t) * 12 }

            Elevation {
                anchors.fill: card
                radius: card.radius
                level: mover.active ? 4 : 1
                opacity: 1 - card.mix   // the analog face has no card: the dial stands on its own
            }

            Rectangle {
                id: card
                anchors.fill: parent
                color: Qt.rgba(Colors.surface_container.r, Colors.surface_container.g, Colors.surface_container.b, 1 - mix)
                radius: root.analog ? Motion.shapeExtraExtraLarge : Motion.shapeExtraLarge
                Behavior on radius { Spring { speed: "default" } }

                // 0 = digital, 1 = analog
                property real mix: root.analog ? 1 : 0
                Behavior on mix { Spring { speed: "default" } }

                // drag moves the card, a plain click swaps the face (MouseArea: `clicked` is not sent after a drag)
                MouseArea {
                    id: mover
                    readonly property bool active: drag.active
                    anchors.fill: parent
                    cursorShape: active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    drag.target: holder
                    drag.axis: Drag.XAndYAxis
                    drag.minimumX: 0
                    drag.maximumX: Math.max(0, win.width - holder.width)
                    drag.minimumY: 0
                    drag.maximumY: Math.max(0, win.height - holder.height)
                    property bool moved: false
                    onPressed: moved = false
                    onPositionChanged: if (drag.active) moved = true
                    onClicked: root.cycleFace()
                    onReleased: {
                        if (moved) {
                            root.posX = holder.x;
                            root.posY = holder.y;
                            root.save();
                        }
                    }
                }

                // ---- digital ----
                Item {
                    id: digital
                    anchors.fill: parent
                    opacity: Math.max(0, Math.min(1, 1 - card.mix * 1.6))
                    scale: 0.9 + 0.1 * (1 - card.mix)
                    visible: opacity > 0

                    Column {
                        anchors.centerIn: parent
                        spacing: 20

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 2

                            Rectangle {
                                width: 160
                                height: 128
                                color: Colors.primary_container
                                topLeftRadius: Motion.shapeExtraLarge
                                bottomLeftRadius: Motion.shapeExtraLarge
                                topRightRadius: Motion.shapeSmall
                                bottomRightRadius: Motion.shapeSmall
                                RollingDigits {
                                    anchors.centerIn: parent
                                    pixelSize: 96
                                    color: Colors.on_primary_container
                                    text: Qt.formatDateTime(sysClock.date, "HH")
                                }
                            }
                            Rectangle {
                                width: 160
                                height: 128
                                color: Colors.tertiary_container
                                topLeftRadius: Motion.shapeSmall
                                bottomLeftRadius: Motion.shapeSmall
                                topRightRadius: Motion.shapeExtraLarge
                                bottomRightRadius: Motion.shapeExtraLarge
                                RollingDigits {
                                    anchors.centerIn: parent
                                    pixelSize: 96
                                    color: Colors.on_tertiary_container
                                    text: Qt.formatDateTime(sysClock.date, "mm")
                                }
                            }
                        }

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: 10

                            // seconds: turns once a minute, ticking; blooms into a sunny at :00
                            MorphShape {
                                id: secBadge
                                anchors.verticalCenter: parent.verticalCenter
                                width: 36
                                height: 36
                                shape: "sunny"
                                fromShape: "cookie9"
                                color: Colors.primary
                                spin: secSpin.value
                                morph: root.secs < 3 ? 1 : 0
                                Behavior on morph { Spring { speed: "default" } }
                                SpringValue {
                                    id: secSpin
                                    target: root.secAngle
                                    stiffness: 300
                                    ratio: 0.55
                                }
                            }
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: weekday.implicitWidth + 24
                                height: 32
                                radius: height / 2
                                color: Colors.secondary_container
                                StyledText {
                                    id: weekday
                                    anchors.centerIn: parent
                                    role: "labelLarge"
                                    emphasized: true
                                    color: Colors.on_secondary_container
                                    text: Qt.formatDateTime(sysClock.date, "dddd")
                                }
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                role: "titleMedium"
                                emphasized: true
                                text: Qt.formatDateTime(sysClock.date, "d MMM")
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                jp: true
                                role: "titleMedium"
                                color: Colors.on_surface_variant
                                text: "日月火水木金土".charAt(sysClock.date.getDay())
                            }
                        }
                    }
                }

                // ---- analog ----
                Item {
                    id: analogFace
                    anchors.fill: parent
                    opacity: Math.max(0, Math.min(1, card.mix * 1.6 - 0.6))
                    scale: 0.9 + 0.1 * card.mix
                    visible: opacity > 0

                    readonly property real dialSize: 264
                    readonly property real ringR: dialSize / 2 * 0.78

                    MorphShape {
                        id: dial
                        x: (parent.width - analogFace.dialSize) / 2
                        y: 20
                        width: analogFace.dialSize
                        height: analogFace.dialSize
                        shape: "cookie9"
                        fromShape: "cookie9"
                        color: Colors.surface_container_high
                    }

                    // hour marks
                    Repeater {
                        model: 12
                        delegate: Rectangle {
                            required property int index
                            width: 6
                            height: 6
                            radius: 3
                            color: Colors.on_surface_variant
                            opacity: 0.6
                            x: dial.x + dial.width / 2 + Math.sin(index * Math.PI / 6) * analogFace.ringR - 3
                            y: dial.y + dial.height / 2 - Math.cos(index * Math.PI / 6) * analogFace.ringR - 3
                        }
                    }

                    // hands and the seconds dot pivot on the dial centre
                    Item {
                        x: dial.x + dial.width / 2
                        y: dial.y + dial.height / 2
                        width: 0
                        height: 0

                        Item {
                            rotation: hourSpring.value
                            SpringValue {
                                id: hourSpring
                                target: root.hourAngle
                                stiffness: 300
                                ratio: 0.8
                            }
                            Rectangle {
                                x: -6
                                y: -62
                                width: 12
                                height: 62 + 6
                                radius: 6
                                color: Colors.primary
                            }
                        }
                        Item {
                            rotation: minSpring.value
                            SpringValue {
                                id: minSpring
                                target: root.minAngle
                                stiffness: 300
                                ratio: 0.8
                            }
                            Rectangle {
                                x: -4.5
                                y: -92
                                width: 9
                                height: 92 + 4.5
                                radius: 4.5
                                color: Colors.tertiary
                            }
                        }
                        Item {
                            rotation: secSpring.value
                            SpringValue {
                                id: secSpring
                                target: root.secAngle
                                stiffness: 300
                                ratio: 0.55
                            }
                            Rectangle {
                                x: -7
                                y: -analogFace.ringR - 7
                                width: 14
                                height: 14
                                radius: 7
                                color: Colors.secondary
                            }
                        }
                        Rectangle {
                            x: -9
                            y: -9
                            width: 18
                            height: 18
                            radius: 9
                            color: Colors.on_surface
                        }
                    }

                    Rectangle {
                        x: (parent.width - width) / 2
                        y: dial.y + analogFace.dialSize + 14
                        width: dateLine.implicitWidth + 28
                        height: 32
                        radius: height / 2
                        color: Colors.secondary_container
                        StyledText {
                            id: dateLine
                            anchors.centerIn: parent
                            role: "labelLarge"
                            emphasized: true
                            color: Colors.on_secondary_container
                            text: Qt.formatDateTime(sysClock.date, "ddd, d MMM")
                        }
                    }
                }
            }
        }
    }
}
