pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services

// Cuts the start and end off a recording: a strip of pictures from along the video with two handles, and the
// range between them is what stays. `active` (the strip is open) makes the pictures.
ColumnLayout {
    id: t

    property string path: ""
    property real duration: 0
    property bool active: false
    // a cut that re-encodes (compression is on) lands exactly; a plain copy snaps to the nearest keyframe
    property bool exact: false
    property real from: 0
    property real to: duration

    signal apply(real from, real to)
    signal cancel()

    readonly property int frames: 8
    readonly property real minLen: Math.min(1, duration)
    readonly property bool changed: from > 0.2 || to < duration - 0.2
    property int gen: 0
    property int ready: 0
    readonly property string dir: (Quickshell.env("XDG_RUNTIME_DIR") ? Quickshell.env("XDG_RUNTIME_DIR") : "/tmp") + "/qs-trim"

    function clock(s) {
        const m = Math.floor(s / 60), h = Math.floor(m / 60);
        const p = n => (n < 10 ? "0" : "") + n;
        const f = Math.floor(s * 10) % 10;
        return (h > 0 ? h + ":" + p(m % 60) : m) + ":" + p(Math.floor(s) % 60) + "." + f;
    }
    onActiveChanged: {
        if (!active)
            return;
        from = 0;
        to = duration;
        ready = 0;
        gen = Date.now();
        maker.run();
    }

    spacing: 10

    Job {
        id: maker
        command: ["bash", "-c",
            'd="$1"; f="$2"; dur="$3"; g="$4"; mkdir -p "$d"; rm -f "$d"/*.png; ' +
            'for i in 0 1 2 3 4 5 6 7; do t=$(awk -v d="$dur" -v i=$i \'BEGIN{printf "%.2f", d*(i+0.5)/8}\'); ' +
            'ffmpeg -v error -y -ss "$t" -i "$f" -frames:v 1 -vf scale=-2:112 "$d/$g-$i.png" 2>/dev/null; echo $i; done',
            "bash", t.dir, t.path, String(t.duration), String(t.gen)]
        stdout: SplitParser {
            // the clip before, stopped late: its frames are not this clip's
            onRead: line => { if (!maker.stale) t.ready = Math.max(t.ready, (Number(line) || 0) + 1); }
        }
    }

    // ---- the strip ----
    Item {
        id: track
        Layout.fillWidth: true
        Layout.preferredHeight: 64
        readonly property real pad: 8
        readonly property real span: Math.max(1, width - 2 * pad)
        function px(sec) { return pad + (t.duration > 0 ? sec / t.duration : 0) * span; }
        function sec(x) { return Math.max(0, Math.min(t.duration, (x - pad) / span * t.duration)); }

        ClippingRectangle {
            id: strip
            x: track.pad
            y: 4
            width: track.span
            height: 56
            radius: Motion.shapeMedium
            color: Colors.surface_container_highest
            Row {
                anchors.fill: parent
                Repeater {
                    model: t.frames
                    delegate: Image {
                        id: frame
                        required property int index
                        width: strip.width / t.frames
                        height: strip.height
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        source: frame.index < t.ready ? "file://" + t.dir + "/" + t.gen + "-" + frame.index + ".png" : ""
                        opacity: status === Image.Ready ? 1 : 0
                        Behavior on opacity { Fade {} }
                    }
                }
            }
            // what is cut away is dimmed
            Rectangle {
                x: 0
                width: Math.max(0, track.px(t.from) - track.pad)
                height: parent.height
                color: Qt.alpha(Colors.surface_container_high, 0.8)
            }
            Rectangle {
                x: track.px(t.to) - track.pad
                width: Math.max(0, strip.width - x)
                height: parent.height
                color: Qt.alpha(Colors.surface_container_high, 0.8)
            }
        }

        // the two handles: round bars that swell while held
        Repeater {
            model: 2
            delegate: Rectangle {
                id: handle
                required property int index
                readonly property bool isStart: index === 0
                readonly property bool held: ma.drag.active
                SpringValue { id: handleW; target: handle.held ? 18 : 12; stiffness: 700; ratio: 0.75; Component.onCompleted: value = target }
                width: handleW.value
                height: 64
                y: 0
                radius: width / 2
                color: Colors.primary
                Binding {
                    target: handle
                    property: "x"
                    value: track.px(handle.isStart ? t.from : t.to) - handle.width / 2
                    when: !ma.drag.active
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: 4
                    height: 22
                    radius: Motion.shapeFull
                    color: Colors.on_primary
                }
                MouseArea {
                    id: ma
                    anchors.fill: parent
                    anchors.leftMargin: -10
                    anchors.rightMargin: -10
                    cursorShape: Qt.SizeHorCursor
                    drag.target: handle
                    drag.axis: Drag.XAxis
                    drag.minimumX: handle.isStart ? track.px(0) - handle.width / 2 : track.px(Math.min(t.duration, t.from + t.minLen)) - handle.width / 2
                    drag.maximumX: handle.isStart ? track.px(Math.max(0, t.to - t.minLen)) - handle.width / 2 : track.px(t.duration) - handle.width / 2
                    onPositionChanged: {
                        if (!drag.active)
                            return;
                        const s = track.sec(handle.x + handle.width / 2);
                        if (handle.isStart)
                            t.from = s;
                        else
                            t.to = s;
                    }
                }
            }
        }
    }

    // ---- the readout and the buttons ----
    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        SwapText {
            Layout.fillWidth: true
            role: "labelLarge"
            emphasized: true
            color: Colors.on_surface
            value: t.clock(t.from) + "  →  " + t.clock(t.to) + "   ·   " + t.clock(Math.max(0, t.to - t.from)) + " stays"
        }
        StyledText {
            role: "labelSmall"
            color: Colors.on_surface_variant
            text: t.exact ? "exact cut, re-encoded" : "cuts snap to keyframes"
        }
        Button {
            size: "xs"
            style: "text"
            text: "Cancel"
            onClicked: t.cancel()
        }
        Button {
            size: "xs"
            style: "filled"
            icon: "content_cut"
            text: "Cut"
            opacity: t.changed ? 1 : 0.4
            Behavior on opacity { Fade {} }
            onClicked: if (t.changed) t.apply(t.from, t.to)
        }
    }
}
