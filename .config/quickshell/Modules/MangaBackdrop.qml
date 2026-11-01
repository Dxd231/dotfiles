pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import qs
import qs.Components
import qs.Services

// Behind the pages: a blurred wash of the page being read, and big M3 Expressive shapes that drift and
// morph to the next shape on every turn.
Item {
    id: bd

    property int volId: -1
    property int page: 0
    property int turn: 0
    property bool active: true

    readonly property var order: ["cookie9", "sunny", "softBurst", "pentagon", "cookie4", "oval", "star4"]
    property int _seq: 0
    // the turn the shapes follow: a quick sweep across covers settles into one morph
    property int shapeTurn: 0
    onTurnChanged: turnSoon.restart()
    Timer { id: turnSoon; interval: 120; onTriggered: bd.shapeTurn = bd.turn }

    // the wash follows the page, a moment after it settles
    Timer {
        id: soon
        interval: 150
        onTriggered: {
            const want = bd.page, vol = bd.volId;
            Manga.request({ op: "thumb", vol: vol, i: want, w: 200 }, r => {
                if (!r.path || bd.page !== want || bd.volId !== vol)
                    return;
                bd._seq += 1;
                layerC.createObject(wash, { source: "file://" + r.path, seq: bd._seq });
            });
        }
    }
    onPageChanged: soon.restart()
    onVolIdChanged: if (volId >= 0) soon.restart()
    Component.onCompleted: if (volId >= 0) soon.restart()

    Rectangle {
        anchors.fill: parent
        color: Colors.surface_container_lowest
    }

    // shapes
    Repeater {
        model: [
            { size: 0.62, fx: 0.06, fy: 0.12, color: "p", dur: 23000, spin: 80000, off: 0 },
            { size: 0.46, fx: 0.94, fy: 0.86, color: "t", dur: 29000, spin: 65000, off: 3 },
            { size: 0.34, fx: 0.9, fy: 0.1, color: "s", dur: 19000, spin: 95000, off: 5 }
        ]
        delegate: Item {
            id: sh
            required property var modelData
            readonly property real d: Math.min(bd.width, bd.height) * modelData.size
            width: d
            height: d
            x: bd.width * modelData.fx - d / 2 + wx
            y: bd.height * modelData.fy - d / 2 + wy
            property real wx: 0
            property real wy: 0
            opacity: bd.active ? 0.5 : 0
            Behavior on opacity { Fade {} }

            property var _from: bd.order[modelData.off % bd.order.length]
            property var _to: _from
            property var _mid: null     // a shape still blended into the start when a turn lands mid-morph
            readonly property real _morph: mv.value
            property real _spin: 0
            property real _quarter: 0   // the quarter turns already taken, so the rotation never steps back
            property int _seen: 0
            SpringValue {
                id: mv
                stiffness: 200
                ratio: 0.8
                epsilon: 0.001
                Component.onCompleted: jump(1)
            }
            Connections {
                target: bd
                function onShapeTurnChanged() {
                    const dir = bd.shapeTurn >= sh._seen ? 1 : -1;
                    sh._seen = bd.shapeTurn;
                    const m = mv.value;
                    const at = bd.order.indexOf(sh._to);
                    const next = bd.order[(at + dir + bd.order.length) % bd.order.length];
                    // start from the outline on screen: blend of the old from and to at m
                    if (m < 0.999 && sh._mid === null) {
                        sh._mid = sh._to;
                        sh._mix = m;
                    } else {
                        // settled, or already a blend (a second turn mid-morph): start from the nearer shape
                        sh._mid = null;
                        sh._mix = 0;
                        if (m > 0.5)
                            sh._from = sh._to;
                    }
                    sh._quarter += 90 * m;
                    sh._to = next;
                    mv.jump(0);
                    mv.target = 1;
                }
            }
            property real _mix: 0
            NumberAnimation on _spin { from: 0; to: 360; duration: sh.modelData.spin; loops: Animation.Infinite; running: bd.active && bd.visible }
            SequentialAnimation on wx {
                loops: Animation.Infinite
                running: bd.active && bd.visible
                NumberAnimation { to: sh.d * 0.08; duration: sh.modelData.dur; easing.type: Easing.InOutSine }
                NumberAnimation { to: -sh.d * 0.08; duration: sh.modelData.dur; easing.type: Easing.InOutSine }
            }
            SequentialAnimation on wy {
                loops: Animation.Infinite
                running: bd.active && bd.visible
                NumberAnimation { to: -sh.d * 0.06; duration: sh.modelData.dur * 1.3; easing.type: Easing.InOutSine }
                NumberAnimation { to: sh.d * 0.06; duration: sh.modelData.dur * 1.3; easing.type: Easing.InOutSine }
            }
            MorphShape {
                anchors.fill: parent
                shape: sh._to
                fromShape: sh._from
                fromShape2: sh._mid
                fromMix: sh._mix
                morph: sh._morph
                spin: sh._spin + sh._quarter
                color: sh.modelData.color === "p" ? Colors.primary_container : sh.modelData.color === "t" ? Colors.tertiary_container : Colors.secondary_container
            }
        }
    }

    // the blurred page wash: each new page melts in on top of the last and the ones under it go once it is opaque
    Item {
        id: wash
        anchors.fill: parent
        opacity: 0.4
        layer.enabled: true
        layer.smooth: true
        layer.textureSize: Qt.size(Math.max(1, width / 4), Math.max(1, height / 4))
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: 1
            blurMax: 16
            saturation: 0.2
        }
    }
    Component {
        id: layerC
        Image {
            id: layer
            property int seq: 0
            anchors.centerIn: parent
            width: parent.width * 1.15
            height: parent.height * 1.15
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: 640
            opacity: 0
            scale: 1.06
            function go() {
                if (status === Image.Ready)
                    melt.start();
                else if (status === Image.Error)
                    destroy();
            }
            onStatusChanged: go()
            Component.onCompleted: go()
            ParallelAnimation {
                id: melt
                NumberAnimation {
                    target: layer; property: "opacity"; to: 1
                    duration: Motion.extraLong1
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Motion.expressiveDefaultEffects
                }
                NumberAnimation {
                    target: layer; property: "scale"; to: 1
                    duration: Motion.extraLong1
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Motion.expressiveDefaultEffects
                }
                onFinished: {
                    for (const c of wash.children)
                        if (c !== layer && c.seq !== undefined && c.seq < layer.seq)
                            c.destroy();
                }
            }
        }
    }
}
