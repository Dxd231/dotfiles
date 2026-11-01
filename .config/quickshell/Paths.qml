pragma Singleton
import QtQuick
import Quickshell

// Where the shell keeps its files. XDG_STATE_HOME / XDG_CACHE_HOME win over the home fallbacks, so a
// scratch instance with its own XDG dirs never touches the real state.
QtObject {
    readonly property string home: Quickshell.env("HOME")
    readonly property string state: (Quickshell.env("XDG_STATE_HOME") || home + "/.local/state") + "/quickshell"
    readonly property string cache: (Quickshell.env("XDG_CACHE_HOME") || home + "/.cache") + "/quickshell"
}
