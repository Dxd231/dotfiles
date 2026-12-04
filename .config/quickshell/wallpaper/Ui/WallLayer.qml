import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs
import qs.Components
import qs.Services

// One screen's wallpaper: a click-through window on the Background layer (where awww drew), holding two
// picture slots that take turns. A request from Wall is decoded into the back slot; once it is Ready the
// transition for its kind runs (front stays up until then, and on a failed load it simply stays), then the
// two swap and the old picture is freed. A request that comes in mid-transition jumps that one to its end
// first; one that comes in mid-decode replaces it.
// Workspace parallax: both slots pan with the monitor's active workspace (Wall.parallaxFor, fixed 1..span,
// vertical) on Hyprland's own workspace spring (m3DefaultSpatial 380 / 31.2 = Motion's default spatial,
// stiffness 380, ratio 0.8), so the picture moves with the slide.
PanelWindow {
    id: win

    required property var modelData
    screen: modelData
    readonly property string name: modelData ? modelData.name : ""

    WlrLayershell.namespace: "quickshell:wallpaper"
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore
    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }
    mask: Region {}
    color: Colors.surface

    // kind -> transition
    readonly property var transitions: ({ "cut": cut, "fade": fadeThrough, "shape": shapeReveal })

    property WallSlot front: slotA
    property WallSlot back: slotB
    property var transition: null   // the one running
    property var _req: null         // the request being decoded or shown
    property var _queued: null      // a newer request, waiting for the running transition to end

    readonly property var _ws: Hyprland.monitorFor(win.screen)?.activeWorkspace ?? null
    readonly property int wsId: _ws?.id ?? 0
    readonly property bool covered: !!(_ws && _ws.hasFullscreen)
    onWsIdChanged: win._syncPan(false)
    onCoveredChanged: {
        if (win.covered)
            panSpring.snap();
    }
    Connections {
        target: Wall
        function onPrefsChanged() {
            win._syncPan(false);
        }
        function onRequestChanged() {
            win.take(Wall.request);
        }
    }

    SpringValue {
        id: panSpring
        stiffness: 380
        ratio: 0.8
        epsilon: 0.0005
    }
    function _syncPan(instant) {
        const p = Wall.parallaxFor(win.wsId);
        if (p >= 0) {
            if (instant || win.covered)
                panSpring.jump(p);
            else
                panSpring.target = p;
        }
        Wall.reportPan(win.name, win.wsId, panSpring.target);
    }

    Component.onCompleted: {
        win._syncPan(true);
        if (Wall.request.id > 0)
            win.take(Wall.request);
    }

    function take(req) {
        if (!req || req.id <= 0)
            return;
        if (win.transition && win.transition.running) {
            win._queued = req;
            win.transition.complete();    // finished -> _done -> starts the queued one
            return;
        }
        win._start(req);
    }

    function _start(req) {
        win._req = req;
        if (win.front.path === req.path && win.front.loaded) {
            win._req = null;
            Wall.reportShown(win.name, req.id, req.path);
            return;
        }
        win.back.load(req.path);
    }

    function _settled(slot, ok) {
        const req = win._req;
        if (slot !== win.back || !req || slot.path !== req.path || win.transition)
            return;
        if (!ok) {
            slot.clear();
            win._req = null;
            Wall.reportFailed(win.name, req.id, req.path);
            win._next();
            return;
        }
        win._run(req);
    }

    function _run(req) {
        const t = win.transitions[req.kind] || cut;
        const from = win.front, to = win.back;
        from.z = 0;
        to.z = 1;
        to.rest();
        to.visible = true;
        t.from = from;
        t.to = to;
        t.shape = req.shape || "";
        t.origin = win._local(req);
        win.transition = t;
        t.start();
    }

    function _done() {
        const req = win._req;
        win.transition = null;
        const old = win.front;
        win.front = win.back;
        win.back = old;
        old.visible = false;
        old.rest();
        old.clear();
        win.front.rest();
        win.front.visible = true;
        win._req = null;
        if (req)
            Wall.reportShown(win.name, req.id, req.path);
        win._next();
    }

    function _next() {
        if (!win._queued)
            return;
        const q = win._queued;
        win._queued = null;
        win._start(q);
    }

    // global logical px -> this window; no point given = the centre
    function _local(req) {
        if (req.x === null || req.x === undefined || req.y === null || req.y === undefined)
            return Qt.point(win.width / 2, win.height / 2);
        return Qt.point(req.x - (win.screen ? win.screen.x : 0), req.y - (win.screen ? win.screen.y : 0));
    }

    Item {
        id: stage
        anchors.fill: parent

        WallSlot {
            id: slotA
            anchors.fill: parent
            zoom: Wall.zoom
            pan: panSpring.value
            dpr: win.screen ? win.screen.devicePixelRatio : 1
            onSettled: ok => win._settled(slotA, ok)
        }
        WallSlot {
            id: slotB
            anchors.fill: parent
            zoom: Wall.zoom
            pan: panSpring.value
            dpr: win.screen ? win.screen.devicePixelRatio : 1
            onSettled: ok => win._settled(slotB, ok)
        }

        Cut {
            id: cut
            anchors.fill: parent
            onFinished: win._done()
        }
        FadeThrough {
            id: fadeThrough
            anchors.fill: parent
            onFinished: win._done()
        }
        ShapeReveal {
            id: shapeReveal
            anchors.fill: parent
            onFinished: win._done()
        }
    }
}
