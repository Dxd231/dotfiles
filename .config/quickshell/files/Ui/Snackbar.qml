import QtQuick
import qs
import qs.Components
import qs.Services
import "Format.js" as Format

// The window's one message slot, above the floating toolbar (docs/m3e/components.md "Snackbar"):
// - a snackbar (Ops.snack) after a file step: inverse_surface, extra-small corners, bodyMedium
//   inverse_on_surface text, an inverse_primary "Undo" text button, level-3 shadow (MDC Snackbar.md: 6 dp).
//   One at a time: a new message replaces the old in place. It leaves after 6 s, not while the pointer is on it.
// - the "for good?" ask before Shift+Delete (Ops.confirm): the same slot turns into an error_container pill
//   (the shell's destructive-confirm pattern); its button, Enter or a second Shift+Delete goes ahead, Esc or
//   4 s drop it.
// - a copy/move that runs past 400 ms (Ops.jobs): a taller full-round pill on the same inverse_surface, the verb and
//   name over a determinate wavy bar, bytes (or items) done on the right, and the same text button reading Cancel.
//   When the job ends its Undo snackbar takes the slot, so the pill folds into it (height, corners, width spring;
//   the button's word swaps). Several jobs at once: the oldest shows, "+N more" says the rest are queued.
// The pill's width springs, so its content is pinned to the left pad and clipped (docs/m3e/layout.md "Sizing a pill").
Item {
    id: bar

    // the tab a confirmed delete refreshes
    property var tab: null
    readonly property bool asking: Ops.confirm !== null
    // the oldest running job, once it has run long enough to be worth a pill (quick ones only leave their snackbar)
    readonly property var job: {
        const ids = Object.keys(Ops.jobs).map(Number).sort((a, b) => a - b);
        return ids.length ? Ops.jobs[ids[0]] : null;
    }
    readonly property int jobCount: Object.keys(Ops.jobs).length
    property bool _slow: false
    readonly property bool working: !asking && job !== null && _slow
    readonly property bool shown: asking || working || Ops.snack !== null
    readonly property string message: asking ? Ops.confirm.text : working ? "" : Ops.snack ? Ops.snack.text : _last
    readonly property string action: asking ? "Delete" : working ? "Cancel" : Ops.snack ? Ops.snack.action : ""
    // keep the last words while fading out
    property string _last: ""
    onMessageChanged: if (message !== "") _last = message

    property real maxWidth: 560
    readonly property real _pad: 16
    // text, then the button (8 from the end, the inner-button rule), or 16 when there is none
    readonly property real _want: _pad + Math.ceil(measure.implicitWidth) + (action !== "" ? 8 + btnMeasure.implicitWidth + 8 : _pad)
    implicitWidth: Math.min(maxWidth, working ? 420 : _want)
    implicitHeight: working ? 64 : 48

    // the job: bytes when there are any to copy (a same-disk move is only renames), else items; video tools use ms
    readonly property real _frac: !job ? 0 : job.total > 0 ? job.done / job.total : job.count > 0 ? job.index / job.count : 0
    readonly property bool _arch: !!job && (job.mode === "compress" || job.mode === "extract")
    readonly property bool _tool: !!job && MediaTools.isToolMode(job.mode)
    readonly property bool _vidTool: !!job && MediaTools.isVideoMode(job.mode)
    readonly property string _verb: !job ? "" : _tool ? MediaTools.progressVerb(job.mode) : job.mode === "move" ? "Moving" : job.mode === "compress" ? "Compressing" : job.mode === "extract" ? "Extracting" : "Copying"
    // an archive or single-item tool job uses the item name; multi-item copy/move shows count
    readonly property string _what: !job ? "" : !_arch && !_tool && job.count > 1 ? job.count + " items" : job.name !== "" ? "“" + job.name + "”" : ""
    readonly property string _amount: {
        if (!job)
            return "";
        if (Ops.conflict && Ops.conflict.job === job.job)
            return "Waiting for you";
        const a = job.total > 0
            ? (_vidTool ? Math.round(Math.min(1, job.done / job.total) * 100) + "%" : Format.size(job.done) + " of " + Format.size(job.total))
            : job.count > 1 ? Math.min(job.count, job.index + 1) + " of " + job.count : "";
        return jobCount > 1 ? (a !== "" ? a + "  ·  " : "") + "+" + (jobCount - 1) + " more" : a;
    }

    Connections {
        target: Ops
        function onJobsChanged() {
            if (bar.job === null) {
                slow.stop();
                bar._slow = false;
            } else if (!bar._slow && !slow.running) {
                slow.start();
            }
        }
    }
    Timer {
        id: slow
        interval: 400
        onTriggered: bar._slow = bar.job !== null
    }

    StyledText { id: measure; visible: false; role: "bodyMedium"; emphasized: bar.asking; text: bar.message }
    Button { id: btnMeasure; visible: false; style: "text"; text: bar.action || "Undo"; animate: false }

    // in: a spring up from a little smaller; out: fade
    SpringValue {
        id: pop
        target: !bar.shown ? 0.9 : kick.running ? 0.95 : 1
        stiffness: 700
        ratio: 0.75
        epsilon: 0.002
    }
    opacity: shown ? 1 : 0
    visible: opacity > 0.01
    Behavior on opacity { Fade {} }
    scale: pop.value
    transform: Translate { y: (1 - pop.value) * 40 }

    // a new message over an old one: a small kick so the change is seen
    Connections {
        target: Ops
        function onSnackChanged() {
            if (Ops.snack) {
                if (bar.visible)
                    kick.restart();
                life.restart();
            }
        }
        function onConfirmChanged() {
            if (Ops.confirm) {
                if (bar.visible)
                    kick.restart();
                ask.restart();
            }
        }
    }
    // (not jump(): that would cut the target binding)
    Timer {
        id: kick
        interval: 70
    }
    Timer {
        id: life
        interval: 6000
        running: false
        onTriggered: {
            if (hover.hovered || (Ops.snack && Ops.snack.act && Ops.snack.act.sticky))
                restart();
            else
                Ops.dismiss();
        }
    }
    Timer {
        id: ask
        interval: 4000
        onTriggered: Ops.cancelDelete()
    }

    Elevation {
        anchors.fill: card
        level: 3
        radius: card.radius
    }
    Rectangle {
        id: card
        anchors.left: parent.left
        // grows upward from the toolbar's side as it turns into the taller progress pill
        anchors.bottom: parent.bottom
        height: h.value
        width: w.value
        SpringValue {
            id: radSpring
            target: bar.asking || bar.working ? card.height / 2 : Motion.shapeExtraSmall
            stiffness: 700
            ratio: 0.85
            epsilon: 0.2
            instant: !bar.visible
        }
        radius: radSpring.value
        color: bar.asking ? Colors.error_container : Colors.inverse_surface
        Behavior on color { ColorFade { speed: "default" } }
        clip: true
        SpringValue {
            id: w
            target: bar.implicitWidth
            stiffness: 600
            ratio: 0.85
            // the first message comes in at its own width; later ones spring between widths
            instant: !bar.visible
        }
        SpringValue {
            id: h
            target: bar.implicitHeight
            stiffness: 600
            ratio: 0.85
            instant: !bar.visible
        }
        HoverHandler { id: hover }
        // the card takes clicks so they don't fall through to the files under it
        MouseArea { anchors.fill: parent }

        SwapText {
            anchors.left: parent.left
            anchors.leftMargin: bar._pad
            anchors.verticalCenter: parent.verticalCenter
            width: bar.implicitWidth - bar._pad - (bar.action !== "" ? btn.width + 16 : bar._pad)
            role: "bodyMedium"
            emphasized: bar.asking
            elide: Text.ElideRight
            color: bar.asking ? Colors.on_error_container : Colors.inverse_on_surface
            value: bar.message
            opacity: bar.working ? 0 : 1
            Behavior on opacity { Fade {} }
        }

        // ---- the running job: verb + name over the wavy bar, the amount at the bar's end
        Item {
            id: progress
            x: 24
            width: btn.x - 8 - x
            anchors.verticalCenter: parent.verticalCenter
            height: 36
            opacity: bar.working ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            SpringValue {
                id: progY
                target: bar.working ? 0 : -6
                stiffness: 700
                ratio: 0.85
                epsilon: 0.1
                instant: !bar.visible
            }
            transform: Translate { y: progY.value }

            StyledText {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                role: "bodyMedium"
                emphasized: true
                elide: Text.ElideMiddle
                color: Colors.inverse_on_surface
                text: bar._verb + " " + bar._what
            }
            StyledText {
                id: amount
                anchors.right: parent.right
                anchors.verticalCenter: wave.verticalCenter
                role: "labelMedium"
                preset: "clock"
                color: Colors.inverse_on_surface
                opacity: 0.8
                text: bar._amount
            }
            WavyProgress {
                id: wave
                anchors.left: parent.left
                anchors.right: amount.left
                anchors.rightMargin: 12
                anchors.bottom: parent.bottom
                thickness: 4
                amplitude: 2.5
                value: bar._frac
                indeterminate: !!bar.job && bar.job.total === 0 && bar.job.count <= 1
                // the wave moves only while work does (no endless motion once it waits on a question)
                waving: bar.working && bar.visible && !!Window.window && Window.window.visible && !(Ops.conflict && bar.job && Ops.conflict.job === bar.job.job)
                activeColor: Colors.inverse_primary
                trackColor: Qt.alpha(Colors.inverse_on_surface, 0.24)
            }
        }
        Button {
            id: btn
            x: bar.implicitWidth - width - 8
            anchors.verticalCenter: parent.verticalCenter
            style: "text"
            text: bar.action || "Undo"
            contentColor: bar.asking ? Colors.on_error_container : Colors.inverse_primary
            opacity: bar.action !== "" ? 1 : 0
            visible: opacity > 0.01
            Behavior on opacity { Fade {} }
            onClicked: {
                if (bar.asking)
                    Ops.confirmDelete(bar.tab);
                else if (bar.working)
                    Ops.cancel(bar.job.job);
                else if (Ops.snack && Ops.snack.entry)
                    Ops.undo(Ops.snack.entry);
                else if (Ops.snack && Ops.snack.act)
                    Ops.snack.act.run();
            }
        }
    }
}
