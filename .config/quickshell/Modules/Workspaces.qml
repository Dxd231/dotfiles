pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Hyprland
import qs
import qs.Components
import qs.Services

// Workspace track with an M3 Expressive active indicator.
Rectangle {
    id: ws

    readonly property var kanji: ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十", "十一", "十二", "十三", "十四", "十五"]
    readonly property int slot: 28
    readonly property int spacing: 4
    readonly property int pad: 2

    // refreshed on window events so occupancy (lastIpcObject) stays current
    property int _refresh: 0
    readonly property var byId: {
        _refresh;
        const map = {};
        for (const w of Hyprland.workspaces.values)
            map[w.id] = w;
        return map;
    }
    function isOccupied(w) {
        return !!w && ((w.toplevels && w.toplevels.values.length > 0) || (w.lastIpcObject && w.lastIpcObject.windows > 0));
    }
    // the track ends one slot past the highest open or focused workspace (a free one to move into)
    readonly property int lastUsed: {
        const f = Hyprland.focusedWorkspace;
        let max = f && f.id >= 1 && f.id <= 15 ? f.id : 1;
        for (const id in byId) {
            const n = Number(id);
            if (n > max && n <= 15 && isOccupied(byId[id]))
                max = n;
        }
        return max;
    }
    readonly property int count: Math.min(15, lastUsed + 1)
    readonly property int activeIndex: Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.id >= 1 && Hyprland.focusedWorkspace.id <= count ? Hyprland.focusedWorkspace.id - 1 : -1

    function mix(a, b, t) {
        const k = Math.max(0, Math.min(1, t));
        return Qt.rgba(a.r + (b.r - a.r) * k, a.g + (b.g - a.g) * k, a.b + (b.b - a.b) * k, a.a + (b.a - a.a) * k);
    }

    function activate(id) {
        const w = byId[id];
        if (w)
            w.activate();
        else
            Hyprland.dispatch("hl.dsp.focus({ workspace = " + id + " })");
    }

    implicitHeight: 32
    // slots past the end stay built and are clipped as the track springs shut over them
    SpringValue {
        id: trackW
        target: ws.pad * 2 + ws.count * ws.slot + (ws.count - 1) * ws.spacing
        stiffness: 380
        ratio: 0.8
    }
    implicitWidth: Math.max(0, trackW.value)
    clip: true
    // the focused workspace's mode picks the indicator's shape family; each slot shows its own mode below
    readonly property bool desktopMode: Desktop.active
    radius: Motion.shapeLarge
    color: Colors.surface_container_high

    // ---- active indicator: edges on different springs so it stretches toward the target ----
    readonly property real targetX: pad + Math.max(0, activeIndex) * (slot + spacing)
    readonly property real leftEdge: leftSpring.value
    readonly property real rightEdge: rightSpring.value
    property bool movingRight: true
    onTargetXChanged: movingRight = targetX > leftEdge
    SpringValue {
        id: leftSpring
        target: ws.targetX
        stiffness: ws.movingRight ? 380 : 800
        ratio: ws.movingRight ? 0.8 : 0.6
    }
    SpringValue {
        id: rightSpring
        target: ws.targetX + ws.slot
        stiffness: ws.movingRight ? 800 : 380
        ratio: ws.movingRight ? 0.6 : 0.8
    }

    // the indicator is a turning cookie that takes a new shape (with overshoot) on every switch;
    // the stretch sits outside the shape's own turning so the outline never shears
    property int shapeCount: 0
    property var shapeNow: "cookie9"
    property var shapeFrom: "cookie9"
    readonly property real shapeMorph: morphSpring.value
    readonly property real shapeSpin: spinSpring.value
    // only shapes whose inner radius clears the scaled kanji while spinning (clover4, cookie4 and flower let its
    // corners poke out through the valleys)
    readonly property var tilingShapes: ["cookie4", "sunny", "cookie9", "pentagon", "softBurst"]
    // desktop mode keeps to the calmer, blockier ones
    readonly property var desktopShapes: ["cookie4", "pentagon", "cookie4", "cookie9"]
    readonly property var shapes: desktopMode ? desktopShapes : tilingShapes
    onActiveIndexChanged: kick()
    // the mode change turns the indicator over into the other family too
    onDesktopModeChanged: kick()
    function kick() {
        if (activeIndex < 0)
            return;
        shapeCount += 1;
        shapeFrom = shapeNow;
        shapeNow = shapes[shapeCount % shapes.length];
        morphSpring.jump(0);
        morphSpring.target = 1;
        spinSpring.target += 100;
    }
    // the new shape lands with a bouncy overshoot (the old SpringAnimation's 3.4 / 0.17 in MDC terms)
    SpringValue {
        id: morphSpring
        target: 1
        stiffness: 212
        ratio: 0.36
        epsilon: 0.001
    }
    // turns a bit on every switch and then rests, so an idle bar doesn't repaint every frame
    SpringValue {
        id: spinSpring
        stiffness: 380
        ratio: 0.8
    }

    Item {
        id: indicator
        x: ws.leftEdge
        width: Math.max(4, ws.rightEdge - ws.leftEdge)
        height: 28
        anchors.verticalCenter: parent.verticalCenter
        opacity: ws.activeIndex >= 0 ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { Fade {} }

        Item {
            width: 28
            height: 28
            anchors.centerIn: parent
            transform: Scale { origin.x: 14; origin.y: 14; xScale: indicator.width / 28 }
            MorphShape {
                anchors.fill: parent
                shape: ws.shapeNow
                fromShape: ws.shapeFrom
                morph: ws.shapeMorph
                spin: ws.shapeSpin
                color: Colors.primary
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        onWheel: wheel => {
            const cur = ws.activeIndex >= 0 ? ws.activeIndex + 1 : 1;
            ws.activate(wheel.angleDelta.y > 0 ? Math.max(1, cur - 1) : Math.min(ws.count, cur + 1));
        }
    }

    Row {
        x: ws.pad
        anchors.verticalCenter: parent.verticalCenter
        spacing: ws.spacing

        Repeater {
            model: 15
            delegate: Clickable {
                id: slot
                required property int index
                readonly property int wsId: index + 1
                readonly property var wsObj: ws.byId[wsId] || null
                readonly property bool current: index === ws.activeIndex
                readonly property real slotX: ws.pad + index * (ws.slot + ws.spacing)
                // share of this slot under the indicator, so the glyph colour rides the same springs as the pill
                readonly property real covered: ws.activeIndex < 0 ? 0 : Math.max(0, Math.min(ws.rightEdge, slotX + ws.slot) - Math.max(ws.leftEdge, slotX)) / ws.slot
                readonly property bool occupied: ws.isOccupied(wsObj)
                readonly property bool inTrack: index < ws.count

                width: ws.slot
                height: ws.slot
                pressedRadius: Motion.shapeSmall
                contentColor: current ? Colors.on_primary : Colors.on_surface
                onClicked: ws.activate(wsId)

                // desktop-mode workspace: a round plate. It pops in and out on a spring when
                // the mode changes and fades under the indicator, which carries the mode itself.
                Rectangle {
                    id: plate
                    readonly property bool shown: Desktop.isDesktop(slot.wsId)
                    anchors.centerIn: parent
                    width: ws.slot - 4
                    height: ws.slot - 4
                    radius: Motion.shapeFull
                    color: Colors.surface_container_highest
                    // the fade rides its own spring; the indicator's cover follows the indicator frame by frame
                    readonly property real show: showSpring.value
                    SpringValue {
                        id: showSpring
                        target: plate.shown ? 1 : 0
                        stiffness: 800
                        ratio: 0.6
                    }
                    scale: 0.4 + 0.6 * show
                    opacity: Math.max(0, Math.min(1, show)) * (1 - slot.covered)
                    visible: opacity > 0
                }

                // empty workspace: small dot
                Rectangle {
                    anchors.centerIn: parent
                    width: 6
                    height: 6
                    radius: 3
                    color: Colors.outline
                    scale: dotSpring.value
                    visible: scale > 0.01
                    SpringValue {
                        id: dotSpring
                        target: slot.inTrack && !slot.current && !slot.occupied ? 1 : 0
                        stiffness: 800
                        ratio: 0.6
                    }
                }

                StyledText {
                    anchors.centerIn: parent
                    // the font's line box is taller below the ink, so the glyph sits ~1 px low otherwise
                    anchors.verticalCenterOffset: -1
                    text: ws.kanji[slot.index] || slot.wsId
                    jp: true
                    role: slot.index >= 10 ? "labelSmall" : "labelLarge"
                    // only the current workspace is emphasized
                    emphasized: slot.current
                    fadeColor: false
                    // follows the indicator's own springs, so it turns as the pill arrives and leaves
                    color: ws.mix(Colors.on_surface, Colors.on_primary, slot.covered)
                    opacity: slot.current || slot.occupied ? 1 : 0
                    // the newly active number bounces in on an overshooting spring
                    scale: glyphSpring.value
                    SpringValue {
                        id: glyphSpring
                        target: slot.current ? 1.15 : slot.occupied ? 1 : 0.5
                        stiffness: 800
                        ratio: 0.6
                    }
                    Behavior on opacity { Fade {} }
                }
            }
        }
    }

    Timer {
        id: refresh
        interval: 60
        onTriggered: {
            Hyprland.refreshWorkspaces();
            ws._refresh++;
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            const n = event.name;
            if (n === "openwindow" || n === "closewindow" || n === "movewindow" || n === "movewindowv2")
                refresh.restart();
        }
    }
}
