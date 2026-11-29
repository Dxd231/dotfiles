import QtQuick
import QtQuick.Effects
import qs
import qs.Components
import qs.Services

// Danmaku: a stream's chat drifting right to left over the top third of TvYtView's video (niconico's manner), live
// or, on a past stream, the chat replay in step with the video (youtube.py `chat`: replay messages carry their time in
// the video, live ones arrive spread over the poll's span). Bare bold text with a soft shadow, white (Super Chats in
// primary_fixed), in LANES lanes; each crosses in TRAVEL ms, so long lines go faster. A message takes the topmost lane
// where it neither touches the last one's tail nor catches it before that one leaves; with none free it waits, and goes
// unseen once it is 3 s late (a busy chat thins out instead of piling up). Paused video: the text holds still.
// On/off: TvYouTube.danmaku (the settings sheet's row); the layer fades.
Item {
    id: dm

    // the TvYtView it sits in
    required property Item view
    readonly property var mp: view.player
    // the video's chat: "live" | "replay" | "" (none, or not known yet)
    property string mode: ""
    readonly property bool active: TvYouTube.danmaku && mode !== ""

    readonly property int lanes: 5
    readonly property int travel: 7000
    readonly property int gap: 64
    readonly property real laneH: Math.round(height / 3 / lanes)
    readonly property real padTop: 16

    anchors.fill: parent

    // ---- the chat ----
    property string _vid: ""
    // waiting messages: live { due (ms clock), text, paid }, replay { t (s in the video), text, paid }, oldest first
    property var _queue: []
    property bool _seeking: false

    function _open() {
        const v = view.vid;
        if (v === _vid)
            return;
        _close();
        _vid = v;
        if (v === "")
            return;
        TvYouTube.chatOpen(v, mp.timePos, TvYouTube.danmaku, m => { if (dm._vid === v) dm.mode = m; });
    }
    function _close() {
        if (_vid !== "")
            TvYouTube.chatStop();
        _vid = "";
        mode = "";
        _clear();
    }
    function _clear() { _queue = []; }
    // where the player is; a live chat holds while paused (no flood on resume), a replay fetches ahead of the video
    function _report(seek) {
        if (_vid !== "" && mode !== "")
            TvYouTube.chatPos(mp.timePos, seek, active && !(mode === "live" && mp.paused));
    }
    onActiveChanged: {
        _clear();
        // (a replay picks up from where the video is now)
        _report(mode === "replay");
    }
    Component.onDestruction: _close()

    Connections {
        target: dm.mp
        function onEvent(name) {
            if (name === "file-loaded")
                dm._open();
            else if (name === "seek")
                dm._seeking = true;
            else if (name === "playback-restart" && dm._seeking) {
                dm._seeking = false;
                if (dm.mode === "replay") {
                    dm._clear();
                    dm._report(true);
                }
            }
        }
        function onPausedChanged() { if (dm.mode === "live") dm._report(false); }
        function onPathChanged() { if (dm.mp.path === "") dm._close(); }
    }
    Timer {
        interval: 3000
        repeat: true
        running: dm.mode !== ""
        onTriggered: dm._report(false)
    }
    Connections {
        target: TvYouTube
        function onChatMessages(vid, msgs) {
            if (vid !== dm._vid || !dm.active)
                return;
            const q = dm._queue;
            if (dm.mode === "live") {
                const now = Date.now();
                for (const m of msgs)
                    q.push({ due: now + (m.at || 0), text: m.text, paid: m.paid });
            } else {
                for (const m of msgs)
                    q.push({ t: m.t, text: m.text, paid: m.paid });
                q.sort((a, b) => a.t - b.t);
            }
            // (a burst beyond what the lanes can carry is old before its turn anyway)
            if (q.length > 400)
                q.splice(0, q.length - 400);
        }
    }

    // ---- release: due messages take a lane ----
    Timer {
        interval: 100
        repeat: true
        running: dm.active && !dm.mp.paused && dm.visible
        onTriggered: {
            const q = dm._queue, live = dm.mode === "live";
            const now = live ? Date.now() : dm.mp.timePos;
            const late = live ? 3000 : 3;
            while (q.length > 0) {
                const m = q[0], due = live ? m.due : m.t;
                if (due > now)
                    break;
                if (now - due > late || dm._fly(m))
                    q.shift();
                else
                    break;
            }
        }
    }

    // the item last sent along each lane
    property var _laneLast: []
    function _fly(m) {
        let b = null;
        for (let i = 0; i < pool.count && !b; i++)
            if (!pool.itemAt(i).busy)
                b = pool.itemAt(i);
        if (!b)
            return false;
        b.text = m.text;
        b.paid = !!m.paid;
        const W = width, w = b.implicitWidth, v = (W + w) / travel;
        for (let l = 0; l < lanes; l++) {
            const p = _laneLast[l];
            if (p && p.busy) {
                const tail = p.x + p.width;
                // its tail is still coming in, or this one would catch it before it leaves
                if (tail + gap > W || W / v < tail / p.speed)
                    continue;
            }
            _laneLast[l] = b;
            b.launch(l, v);
            return true;
        }
        return false;
    }

    // ---- the text ----
    SpringValue {
        id: shown
        target: dm.active ? 1 : 0
        stiffness: 300
        ratio: 1
        epsilon: 0.005
        // faded out: nothing keeps flying underneath
        onValueChanged: if (value === 0 && !dm.active) dm._landAll()
    }
    function _landAll() {
        for (let i = 0; i < pool.count; i++)
            pool.itemAt(i).land();
    }
    Item {
        id: layerBox
        width: parent.width
        height: dm.padTop + dm.lanes * dm.laneH + 24
        opacity: shown.value
        visible: opacity > 0.01
        layer.enabled: visible
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: "black"
            shadowOpacity: 0.9
            shadowBlur: 0.45
            shadowVerticalOffset: 2
            shadowHorizontalOffset: 0
        }

        Repeater {
            id: pool
            model: 32
            delegate: StyledText {
                id: b
                property bool busy: false
                property bool paid: false
                // px per ms
                property real speed: 1
                property int lane: 0
                function launch(l, v) {
                    lane = l;
                    speed = v;
                    fly.stop();
                    fly.from = dm.width;
                    fly.to = -implicitWidth;
                    fly.duration = dm.travel;
                    x = dm.width;
                    busy = true;
                    fly.start();
                }
                function land() {
                    fly.stop();
                    busy = false;
                }
                visible: busy
                y: dm.padTop + lane * dm.laneH + (dm.laneH - height) / 2
                role: "displaySmall"
                emphasized: true
                jp: true
                fadeColor: false
                color: paid ? Colors.primary_fixed : "white"
                NumberAnimation {
                    id: fly
                    target: b
                    property: "x"
                    easing.type: Easing.Linear
                    paused: running && dm.mp.paused
                    onFinished: b.busy = false
                }
            }
        }
    }
}
