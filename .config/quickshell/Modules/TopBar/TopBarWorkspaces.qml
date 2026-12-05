pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Hyprland
import qs
import qs.Components

// Sculpted 36 px M3E kanji workspace track with asymmetric 100 Hz SpringValue liquid-taffy active pill.
// Ends one slot past the highest occupied or focused workspace (up to 15). Hover never moves layout.
Rectangle {
    id: ws

    readonly property var kanji: ["一", "二", "三", "四", "五", "六", "七", "八", "九", "十", "十一", "十二", "十三", "十四", "十五"]
    readonly property var wsShapes: ["sunny", "cookie9", "clover4", "pentagon", "cookie4", "softBurst", "pill", "squircle", "burst"]
    readonly property real wsShapeFit: Shapes.spinFit(wsShapes)
    readonly property int slotSize: 30
    readonly property int slotGap: 4
    readonly property int pad: 3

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
    readonly property int activeIndex: Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.id >= 1 && Hyprland.focusedWorkspace.id <= count
        ? Hyprland.focusedWorkspace.id - 1 : -1

    function mixColor(a, b, t) {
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

    implicitHeight: 36
    height: 36
    SpringValue {
        id: trackW
        target: ws.pad * 2 + ws.count * ws.slotSize + (ws.count - 1) * ws.slotGap
        stiffness: 380
        ratio: 0.8
    }
    implicitWidth: Math.max(0, trackW.value)
    width: implicitWidth
    clip: true
    radius: height / 2
    color: Colors.surface_container_high
    Behavior on color { ColorFade {} }

    // Asymmetric leading/trailing edge springs stretch the active indicator toward its destination.
    // On a special workspace (activeIndex -1) it fades where it was: aiming it at the first slot slid it there
    // while it faded, and back across from there when the special workspace closed.
    property int _lastActive: 0
    property real _spinTarget: 0
    onActiveIndexChanged: {
        if (activeIndex >= 0) {
            if (activeIndex !== _lastActive)
                _spinTarget += (activeIndex > _lastActive ? 90 : -90);
            _lastActive = activeIndex;
        }
    }
    SpringValue {
        id: wsSpinSv
        target: ws._spinTarget
        stiffness: 260
        ratio: 0.65
        epsilon: 0.2
    }
    readonly property real targetX: pad + (activeIndex >= 0 ? activeIndex : _lastActive) * (slotSize + slotGap)
    readonly property real leftEdge: leftSv.value
    readonly property real rightEdge: rightSv.value
    property bool movingRight: true
    onTargetXChanged: movingRight = targetX > leftEdge

    SpringValue {
        id: leftSv
        target: ws.targetX
        stiffness: ws.movingRight ? 380 : 800
        ratio: ws.movingRight ? 0.8 : 0.6
    }
    SpringValue {
        id: rightSv
        target: ws.targetX + ws.slotSize
        stiffness: ws.movingRight ? 800 : 380
        ratio: ws.movingRight ? 0.6 : 0.8
    }

    Rectangle {
        id: indicator
        x: ws.leftEdge
        width: Math.max(ws.slotSize, ws.rightEdge - ws.leftEdge)
        height: ws.slotSize
        anchors.verticalCenter: parent.verticalCenter
        radius: height / 2
        color: Colors.primary
        opacity: ws.activeIndex >= 0 ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { Fade {} }
        Behavior on color { ColorFade {} }

        MaterialShape {
            anchors.centerIn: parent
            width: 20
            height: 20
            shape: ws.wsShapes[ws._lastActive % ws.wsShapes.length]
            color: Colors.on_primary
            fit: ws.wsShapeFit
            spin: wsSpinSv.value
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
        spacing: ws.slotGap

        Repeater {
            model: 15
            delegate: Clickable {
                id: slot
                required property int index
                readonly property int wsId: index + 1
                readonly property var wsObj: ws.byId[wsId] || null
                readonly property bool current: index === ws.activeIndex
                readonly property real slotX: ws.pad + index * (ws.slotSize + ws.slotGap)
                readonly property real covered: ws.activeIndex < 0 ? 0
                    : Math.max(0, Math.min(ws.rightEdge, slotX + ws.slotSize) - Math.max(ws.leftEdge, slotX)) / ws.slotSize
                readonly property bool occupied: ws.isOccupied(wsObj)
                readonly property bool inTrack: index < ws.count

                width: ws.slotSize
                height: ws.slotSize
                restRadius: height / 2
                pressedRadius: Motion.shapeSmall
                contentColor: current ? Colors.on_primary : Colors.on_surface_variant
                onClicked: ws.activate(wsId)

                Rectangle {
                    anchors.centerIn: parent
                    width: 6
                    height: 6
                    radius: Motion.shapeFull
                    color: Colors.outline
                    scale: dotSv.value
                    visible: scale > 0.01
                    SpringValue {
                        id: dotSv
                        target: slot.inTrack && !slot.current && !slot.occupied ? 1 : 0
                        stiffness: 800
                        ratio: 0.6
                    }
                }

                StyledText {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -1
                    text: ws.kanji[slot.index] || slot.wsId
                    jp: true
                    role: slot.index >= 10 ? "labelSmall" : "labelLarge"
                    emphasized: false
                    fadeColor: false
                    color: Colors.on_surface_variant
                    opacity: slot.occupied && !slot.current ? Math.max(0, 1 - slot.covered * 1.6) : 0
                    scale: glyphSv.value
                    SpringValue {
                        id: glyphSv
                        target: slot.occupied && !slot.current ? 1 : 0.5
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
