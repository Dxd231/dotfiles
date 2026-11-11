pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.Services

// The manga layout's Read button: finds the volume for a folder or archive in the reader's library
// (read-only query of its SQLite file; a series folder gives its first volume) and asks the main shell
// to open it (`qs ipc call manga open <id>` on the shell one folder up; this instance has no manga).
Singleton {
    id: reader

    readonly property string db: Quickshell.env("QS_MANGA_DB") || Paths.state + "/manga/manga.db"
    // the main shell's entry file: this instance lives in its files/ folder
    readonly property string mainShell: {
        const d = Quickshell.shellDir.replace(/\/+$/, "");
        return (d.endsWith("/files") ? d.slice(0, -6) : d) + "/shell.qml";
    }
    property string _asked: ""

    function read(path) {
        if (proc.running)
            return;
        _asked = path;
        const q = "'" + path.replace(/'/g, "''") + "'";
        proc.command = ["sqlite3", "-readonly", "-noheader", db,
            "select id from volumes where gone = 0 and (path = " + q + " or substr(path, 1, length(" + q + ") + 1) = " + q + " || '/') order by (number is null), number, name limit 1"];
        proc.running = true;
    }

    Process {
        id: proc
        stdout: StdioCollector {
            onStreamFinished: {
                const id = parseInt(text.trim());
                if (isNaN(id)) {
                    Ops.say("“" + reader._asked.slice(reader._asked.lastIndexOf("/") + 1) + "” isn't in the manga reader's library");
                    return;
                }
                Quickshell.execDetached(["qs", "ipc", "-p", reader.mainShell, "call", "manga", "open", String(id)]);
                Ops.say("Opening in the manga reader");
            }
        }
    }
}
