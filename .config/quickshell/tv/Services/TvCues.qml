pragma Singleton
import QtQuick
import QtMultimedia
import Quickshell

// TV's navigation cues (TvState.playCue decides when; this only plays): one preloaded SoundEffect per kind, from
// tv/sounds/*.wav (made by tv/scripts/gen_cues.py). A SoundEffect is uncompressed and decoded up front, so a cue
// starts within a frame; a cue that is still sounding starts over instead of stacking.
Singleton {
    id: cues

    readonly property var kinds: ["move", "select", "back", "open", "sheet"]
    // per-cue loudness on top of the files' own (already quiet) level
    property real volume: 0.7

    function play(kind) {
        const fx = _fx[kind];
        if (!fx || fx.status !== SoundEffect.Ready)
            return false;
        if (fx.playing)
            fx.stop();
        fx.play();
        return true;
    }

    readonly property var _fx: ({ move: move, select: select, back: back, open: open, sheet: sheet })
    SoundEffect { id: move; source: Qt.resolvedUrl("../sounds/move.wav"); volume: cues.volume }
    SoundEffect { id: select; source: Qt.resolvedUrl("../sounds/select.wav"); volume: cues.volume }
    SoundEffect { id: back; source: Qt.resolvedUrl("../sounds/back.wav"); volume: cues.volume }
    SoundEffect { id: open; source: Qt.resolvedUrl("../sounds/open.wav"); volume: cues.volume }
    SoundEffect { id: sheet; source: Qt.resolvedUrl("../sounds/sheet.wav"); volume: cues.volume }
}
