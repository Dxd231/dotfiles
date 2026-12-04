pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services
import "../Components/FileKind.js" as FileKind

// Quick Look (macOS): a card previewing one file without opening it. The preview itself is
// Components/FilePreview (shared with Files); the facts and thumbnails come from scripts/quicklook.sh (cached
// in Paths.cache/quicklook). The host sizes this item and sets `shown`; the card grows out of the side it sits
// beside: `from` -1 its left edge (right of the launcher's results), 1 its right edge (left of the dock's
// Downloads stack), 0 its middle.
// Used by AppLauncherView (Shift+Space on a file row) and AppDock (Space on a stack tile).
Item {
    id: ql

    property bool shown: false
    property string path: ""
    property bool isDir: false
    property int from: -1
    // keycaps beside the actions; an empty one is left out
    property string openKeys: "↵"
    property string revealKeys: "⇧↵"
    property string closeKeys: "⇧Space"

    signal openRequested
    signal revealRequested
    signal closeRequested

    readonly property string name: path.slice(path.lastIndexOf("/") + 1)
    // a symlinked folder comes in as a file (fd adds no slash to links); the helper's answer settles it
    readonly property bool dir: isDir || (ready && facts.bodyKind === "dir")
    readonly property string ext: dir ? "" : (name.match(/\.([^.]+)$/) || [, ""])[1].toLowerCase()
    readonly property string kind: dir ? "folder" : Launcher.fileKind(name)
    readonly property string kindLabel: dir ? "Folder" : ext === "" ? "File"
        : ext.toUpperCase() + " " + ({ image: "image", video: "video", audio: "audio", pdf: "document", archive: "archive", code: "code", text: "text" })[kind]

    // { path, missing, size, mtime, thumb, bodyKind, body, entries, count } for the path last read
    property var facts: null
    readonly property bool ready: !!facts && facts.path === path
    function bytes(n) {
        const u = ["B", "KB", "MB", "GB", "TB"];
        let i = 0;
        while (n >= 1000 && i < u.length - 1) {
            n /= 1000;
            i++;
        }
        return (i === 0 ? n : n.toFixed(n < 10 ? 1 : 0)) + " " + u[i];
    }
    function when(sec) {
        const d = new Date(sec * 1000), now = new Date();
        if (d.toDateString() === now.toDateString())
            return "Today, " + Qt.formatTime(d, "HH:mm");
        return Qt.formatDate(d, d.getFullYear() === now.getFullYear() ? "d MMM" : "d MMM yyyy");
    }
    readonly property bool isMissing: ready && !!facts.missing
    readonly property color kindBg: isMissing ? Colors.error_container
        : (kind === "image" || kind === "video" || kind === "audio") ? Colors.tertiary_container
        : (kind === "folder" || kind === "archive") ? Colors.primary_container
        : Colors.secondary_container
    readonly property color kindFg: isMissing ? Colors.on_error_container
        : (kind === "image" || kind === "video" || kind === "audio") ? Colors.on_tertiary_container
        : (kind === "folder" || kind === "archive") ? Colors.on_primary_container
        : Colors.on_secondary_container
    readonly property string sizeChip: !ready || isMissing ? "" : dir ? (facts.count + (facts.count === 1 ? " item" : " items")) : bytes(facts.size)
    readonly property string dateChip: !ready || isMissing ? "" : when(facts.mtime)

    // ---- facts: read once the selection rests a moment (arrowing through a list doesn't start a process per row)
    onPathChanged: if (shown) rest.restart()
    onShownChanged: if (shown && !ready) rest.restart()
    Timer {
        id: rest
        interval: 60
        onTriggered: ql.read()
    }
    function read() {
        if (ql.path === "" || proc.running)
            return;
        proc.forPath = ql.path;
        proc.command = [Quickshell.shellPath("scripts/quicklook.sh"), ql.path, ql.kind, Paths.cache + "/quicklook"];
        proc.running = true;
    }
    Process {
        id: proc
        property string forPath: ""
        stdout: StdioCollector {
            onStreamFinished: ql.parse(proc.forPath, text)
        }
        // the newest path wins: one that came in while this ran is read next
        onRunningChanged: if (!running && ql.shown && proc.forPath !== ql.path) Qt.callLater(ql.read)
    }
    function parse(p, text) {
        const lines = String(text).split("\n");
        if (lines[0] === "missing") {
            ql.facts = { path: p, missing: true };
            return;
        }
        const head = lines[0].split(" ");
        const bodyKind = (lines[2] || "none").split(" ");
        const rest = lines.slice(3);
        ql.facts = {
            path: p,
            missing: false,
            size: Number(head[0]) || 0,
            mtime: Number(head[1]) || 0,
            thumb: lines[1] || "",
            bodyKind: bodyKind[0],
            count: Number(bodyKind[1]) || 0,
            entries: bodyKind[0] === "dir" ? rest.filter(l => l.length > 0) : [],
            body: bodyKind[0] === "text" ? rest.join("\n") + (Number(head[0]) > 4096 ? "\n…" : "") : ""
        };
    }

    // ---- motion: open springs out (expressive default), close folds back quicker without overshoot
    SpringValue {
        id: openS
        target: ql.shown ? 1 : 0
        stiffness: ql.shown ? 380 : 700
        ratio: ql.shown ? 0.8 : 1
        epsilon: 0.002
    }
    // still drawn (opening or folding away); a host window can stay up on this
    readonly property bool active: openS.value > 0.01
    visible: active

    Elevation {
        anchors.fill: card
        radius: card.radius
        level: 3
        opacity: card.opacity
    }
    // the card's width springs open from its anchor side; the content keeps its full width and is revealed
    ClippingRectangle {
        id: card
        width: ql.width * (0.8 + 0.2 * openS.value)
        height: ql.height * (0.94 + 0.06 * openS.value)
        x: (ql.width - width) * (ql.from + 1) / 2 + 12 * ql.from * (1 - openS.value)
        y: (ql.height - height) / 2
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_high
        opacity: Math.max(0, Math.min(1, openS.value / 0.5))

        // clicks stay on the card (the launcher closes on a click beside it)
        MouseArea { anchors.fill: parent }

        ColumnLayout {
            x: (card.width - ql.width) * (ql.from + 1) / 2 + 12
            y: 12
            width: ql.width - 24
            height: card.height - 24
            spacing: 12

            // ---- kind-coded header strip + clean editorial metadata (no decorative pills)
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 4
                Layout.rightMargin: 4
                Layout.topMargin: 2
                spacing: 12
                opacity: preview.swap
                transform: Translate { y: (1 - preview.swap) * 6 }

                ShapeBadge {
                    Layout.preferredWidth: 44
                    Layout.preferredHeight: 44
                    shapeRest: "cookie9"
                    calmRest: false
                    color: ql.kindBg
                    Icon {
                        anchors.centerIn: parent
                        size: 22
                        name: ql.isMissing ? "error" : FileKind.glyph(ql.kind)
                        color: ql.kindFg
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    StyledText {
                        Layout.fillWidth: true
                        role: "titleLarge"
                        emphasized: true
                        elide: Text.ElideMiddle
                        text: ql.name
                    }
                    StyledText {
                        Layout.fillWidth: true
                        role: "bodyMedium"
                        elide: Text.ElideRight
                        color: ql.isMissing ? Colors.error : Colors.on_surface_variant
                        text: {
                            if (ql.isMissing)
                                return "Moved or deleted";
                            const parts = [ql.kindLabel];
                            if (ql.sizeChip !== "")
                                parts.push(ql.sizeChip);
                            if (ql.dateChip !== "")
                                parts.push(ql.dateChip);
                            return parts.join(" · ");
                        }
                    }
                }
            }

            // ---- the file itself, concentric with card (28 - 12 = 16 -> shapeLarge)
            Rectangle {
                id: pane
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Motion.shapeLarge
                color: Colors.surface_container

                FilePreview {
                    id: preview
                    anchors.fill: parent
                    anchors.margins: 12
                    path: ql.path
                    kind: ql.kind
                    ready: ql.ready
                    missing: ql.ready && !!ql.facts.missing
                    thumb: ql.ready && !ql.facts.missing ? ql.facts.thumb : ""
                    text: ql.ready && ql.facts.bodyKind === "text" ? ql.facts.body : null
                    entries: ql.ready && ql.dir && !ql.facts.missing ? ql.facts.entries : []
                    count: ql.ready && !ql.facts.missing ? ql.facts.count : 0
                    active: ql.shown
                }
            }

            // ---- bottom action dock (androidx FloatingToolbarTokens + detached Fab)
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: 64

                Row {
                    anchors.centerIn: parent
                    spacing: 8

                    Toolbar {
                        anchors.verticalCenter: parent.verticalCenter
                        withFab: true
                        IconButton {
                            icon: "folder_open"
                            onClicked: ql.revealRequested()
                            Tooltip { text: "Show in folder"; keys: ql.revealKeys }
                        }
                        IconButton {
                            icon: "close"
                            onClicked: ql.closeRequested()
                            Tooltip { text: "Close preview"; keys: ql.closeKeys }
                        }
                    }

                    Fab {
                        anchors.verticalCenter: parent.verticalCenter
                        icon: "open_in_new"
                        enabled: !(ql.ready && ql.facts.missing)
                        onClicked: ql.openRequested()
                        Tooltip { text: "Open"; keys: ql.openKeys }
                    }
                }
            }
        }
    }
}
