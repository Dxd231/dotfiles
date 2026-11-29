//@ pragma AppId qs-polkit
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// The shell's polkit authentication agent, run as its own Quickshell instance (qs -p polkit/shell.qml, kept
// up by polkit/run.sh) and replacing mate-polkit's GTK window with AuthDialog. The agent itself is
// polkit/agent.py (D-Bus registration, a first-in-first-out queue, PAM through PolkitAgent.Session), owned
// here as a child process over JSON lines: Quickshell's own PolkitAgent (0.3.2) drops overlapping requests
// and then hangs (upstream #1312 / #1016). Each request becomes an AgentFlow for the dialog.
// QS_POLKIT_DEMO=1 skips the agent and shows a stand-in request (DemoFlow) for looking at the dialog while
// another agent holds the session; IPC `polkit showDemo` brings another one up.
ShellRoot {
    id: root

    readonly property bool demo: Quickshell.env("QS_POLKIT_DEMO") === "1"
    property var flow: null
    property bool registered: false
    property int fatals: 0

    // ---- the agent process ----
    function send(obj) {
        if (agent.running)
            agent.write(JSON.stringify(obj) + "\n");
    }
    readonly property Component _flowMaker: Component { AgentFlow {} }
    function onEvent(ev) {
        switch (ev.ev) {
        case "ready":
            registered = true;
            fatals = 0;
            return;
        case "fatal":
            console.warn("polkit agent:", ev.text);
            return;
        case "begin": {
            const f = _flowMaker.createObject(root, { send: root.send });
            f.init(ev);
            flow = f;
            return;
        }
        }
        const f = flow;
        if (!f || ev.cookie !== f.cookie)
            return;
        f.take(ev);
        if (ev.ev === "done") {
            flow = null;
            f.destroy(2000);
        }
    }
    Process {
        id: agent
        running: !root.demo
        command: ["python3", "-I", Quickshell.shellDir + "/agent.py"]
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                try {
                    root.onEvent(JSON.parse(line));
                } catch (e) {
                    console.warn("polkit agent: bad line", line);
                }
            }
        }
        onExited: code => {
            root.registered = false;
            if (root.flow) {
                const f = root.flow;
                root.flow = null;
                f.destroy(2000);
            }
            // registration refused (another agent holds the session): give up so run.sh falls back to mate-polkit
            if (code === 2 && ++root.fatals >= 3)
                Qt.quit();
            else
                restart.restart();
        }
    }
    Timer {
        id: restart
        interval: 1000
        onTriggered: agent.running = true
    }

    // ---- demo: a stand-in request, no agent ----
    readonly property Component _demoMaker: Component { DemoFlow {} }
    function newDemo() {
        const d = _demoMaker.createObject(root);
        d.done.connect(() => {
            if (root.flow === d)
                root.flow = null;
            d.destroy(2000);
        });
        flow = d;
    }
    Component.onCompleted: {
        if (demo)
            Qt.callLater(newDemo); // not during creation: setting the dialog's flow then crashed qs
    }

    AuthDialog {
        flow: root.flow
    }

    IpcHandler {
        target: "polkit"
        function state(): string {
            const f = root.flow;
            return JSON.stringify({
                demo: root.demo,
                registered: root.registered,
                active: f !== null,
                action: f ? f.actionId : "",
                message: f ? f.message : ""
            });
        }
        function cancel(): void {
            if (root.flow)
                root.flow.cancelAuthenticationRequest();
        }
        function showDemo(): void {
            if (root.demo && !root.flow)
                root.newDemo();
        }
    }
}
