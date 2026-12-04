//@ pragma AppId qs-chat
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.Services
import qs.Ui

// Character chat: its own Quickshell instance (qs -n -p chat/shell.qml, started by chat/run.sh), apart from the
// main shell so a hang or restart of either never takes the other down. Standalone FloatingWindow that quits on
// close (0.39 s cold start, frees ~250 MB when idle).
// IPC `chat open|close|toggle|state|quit`; the service's own `charchat` target drives the chat itself.
ShellRoot {
    id: root

    property bool shown: Quickshell.env("QS_CHAT_HIDDEN") !== "1"

    Component.onCompleted: CharChat.refreshCharacters()

    Connections {
        target: CharChat
        function onCharactersChanged() {
            if (!CharChat.character && CharChat.characters.length > 0)
                CharChat.selectCharacter(CharChat.characters[0].id);
        }
    }

    FloatingWindow {
        id: win
        visible: root.shown
        title: (CharChat.character ? CharChat.character.name + " — " : "") + "Roleplay Chat"
        implicitWidth: 1200
        implicitHeight: 780
        minimumSize: Qt.size(720, 480)
        color: Colors.surface
        onClosed: Qt.quit()

        ChatWindow {
            anchors.fill: parent
        }
    }

    Connections {
        target: Quickshell
        function onLastWindowClosed() {
            Qt.quit();
        }
    }

    IpcHandler {
        target: "chat"
        function open(): void {
            root.shown = true;
        }
        function close(): void {
            Qt.quit();
        }
        function toggle(): void {
            if (root.shown)
                Qt.quit();
            else
                root.shown = true;
        }
        function state(): string {
            return JSON.stringify({
                shown: root.shown,
                character: CharChat.character ? CharChat.character.id : "",
                busy: CharChat.busy
            });
        }
        function quit(): void {
            Qt.quit();
        }
    }
}
