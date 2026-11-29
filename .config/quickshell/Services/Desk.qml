pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Claude's hands on the desk: the "desk" MCP server (~/.claude/tools/desk/server.py) gives Claude Code the
// screen, mouse and keyboard. It writes a heartbeat (status.json: {t, action, refused}) on every tool call; the
// bar chip (BarDesk) and the edge glow (DeskGlow) show it for `holdMs` after the last one.
// The block switch is a file: while `blocked` exists the server refuses every input tool. block.sh flips it (the
// panic key SUPER+SHIFT+Escape runs it directly, so it works with the shell down); both files are watched here.
Singleton {
    id: desk

    readonly property string dir: (Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000") + "/claude-desk"
    readonly property string blockScript: Quickshell.env("HOME") + "/.claude/tools/desk/block.sh"
    readonly property int holdMs: 8000

    property bool blocked: false
    property bool active: false       // a tool call came in during the last holdMs
    property string action: ""
    property bool refused: false      // the last call was turned away by the block
    property int beat: 0              // counts heartbeats: the UI pulses on each

    readonly property var labels: ({
            screenshot: "Looking",
            windows: "Reading windows",
            move: "Moving",
            click: "Clicking",
            drag: "Dragging",
            scroll: "Scrolling",
            type: "Typing",
            key: "Pressing keys",
            focus: "Switching window"
        })
    readonly property var icons: ({
            screenshot: "visibility",
            windows: "select_window",
            move: "arrow_selector_tool",
            click: "left_click",
            drag: "drag_pan",
            scroll: "swipe_vertical",
            type: "keyboard",
            key: "keyboard",
            focus: "web_asset"
        })
    readonly property string label: refused ? "Stopped " + (labels[action] || action).toLowerCase() : labels[action] || "Using the desk"
    readonly property string icon: icons[action] || "arrow_selector_tool"

    function toggle(): void {
        Quickshell.execDetached([blockScript, "toggle"]);
    }
    function block(): void {
        Quickshell.execDetached([blockScript, "on"]);
    }
    function unblock(): void {
        Quickshell.execDetached([blockScript, "off"]);
    }

    Timer {
        id: hold
        interval: desk.holdMs
        onTriggered: desk.active = false
    }

    FileView {
        path: desk.dir + "/status.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            let o;
            try {
                o = JSON.parse(text());
            } catch (e) {
                return;
            }
            // a heartbeat left over from before the shell started is not activity
            const left = desk.holdMs - (Date.now() - o.t * 1000);
            if (left <= 0)
                return;
            desk.action = o.action || "";
            desk.refused = !!o.refused;
            desk.beat += 1;
            desk.active = true;
            hold.interval = Math.min(desk.holdMs, left);
            hold.restart();
        }
    }
    FileView {
        path: desk.dir + "/blocked"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: desk.blocked = true
        onLoadFailed: desk.blocked = false
    }

    IpcHandler {
        target: "desk"
        function toggle(): void { desk.toggle(); }
        function block(): void { desk.block(); }
        function unblock(): void { desk.unblock(); }
        function state(): string {
            return JSON.stringify({ blocked: desk.blocked, active: desk.active, action: desk.action, refused: desk.refused });
        }
    }
}
