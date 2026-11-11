pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// Keep-awake state. Modes: 0 off, 1–4 timed (5/15/30/60 min), 5 indefinite.
// The bar owns the actual IdleInhibitor (it needs a window) and binds it to `active`.
Singleton {
    id: inhibit

    property int mode: 0
    property double expiresAt: 0
    property string remainingText: ""
    readonly property bool active: mode > 0
    readonly property bool timed: mode >= 1 && mode <= 4
    readonly property var durations: [0, 5, 15, 30, 60]

    function _set(m) {
        mode = m;
        if (timed) {
            expiresAt = Date.now() + durations[m] * 60000;
            _tick();
        } else {
            expiresAt = 0;
            remainingText = "";
        }
        _save();
    }
    function advanceMode() { _set((mode + 1) % 6); }
    function toggleActive() { _set(active ? 0 : 5); }

    function _tick() {
        const left = expiresAt - Date.now();
        if (left <= 0) {
            _set(0);
            return;
        }
        const s = Math.ceil(left / 1000);
        remainingText = Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    }

    function _save() {
        adapter.mode = mode;
        adapter.expiresAt = expiresAt;
        store.writeAdapter();
    }

    FileView {
        id: store
        path: Paths.state + "/idleinhibit.json"
        printErrors: false
        blockLoading: true

        onLoaded: {
            if (adapter.mode >= 1 && adapter.mode <= 4) {
                if (adapter.expiresAt > Date.now()) {
                    inhibit.expiresAt = adapter.expiresAt;
                    inhibit.mode = adapter.mode;
                    inhibit._tick();
                } else {
                    inhibit._set(0);
                }
            } else if (adapter.mode === 5) {
                inhibit.expiresAt = 0;
                inhibit.remainingText = "";
                inhibit.mode = 5;
            }
        }

        JsonAdapter {
            id: adapter
            property int mode: 0
            property real expiresAt: 0
        }
    }

    Timer {
        interval: 1000
        repeat: true
        running: inhibit.timed
        onTriggered: inhibit._tick()
    }

    // Hyprland ignores an idle inhibitor on a layer surface (the bar), so hypridle still locked and
    // blanked the screen; it does honour a systemd idle lock. `cat` waits on stdin and goes with it.
    Process {
        running: inhibit.active
        stdinEnabled: true
        command: ["systemd-inhibit", "--what=idle", "--who=Quickshell", "--why=Keep awake", "--mode=block", "cat"]
    }
}
