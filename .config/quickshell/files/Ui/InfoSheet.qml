import QtQuick
import Quickshell
import qs
import qs.Components
import qs.Services
import "Format.js" as Format

// Get Info (Ctrl+I) as an M3 modal side sheet (docs/m3e/components.md "Side sheet"): a 32 % scrim over the window, a
// detached surface_container_low sheet on the trailing edge, 16 clear of the window's edges, sliding in on
// the expressive spring and out quicker. For the selection (one combined sheet for several items) or, with
// nothing selected, the open folder. Top to bottom: headline + close, the item (big preview, or a fan of
// the first three), its name as a filled field (Enter renames; Esc puts the old name back), kind · size, the
// tag swatches, General (two-line list items; a folder's size counted live by the helper), Open with (the
// apps for the MIME type as a connected list: a row makes that app the default, its trailing button opens
// the items with it once) and Permissions (a connected button group per class; mixed bits show a dash).
// Every edit goes through Ops, so it says what it did with Undo. The window owns the keys: Esc or Ctrl+I
// closes; everything else waits while it is open.
Item {
    id: sheet

    property bool shown: false
    property var tab: null
    required property var peek
    signal closed()
    signal tagsRequested(var paths, point at)

    // what the sheet is about, fixed when it opens
    property var paths: []
    property bool itself: false
    readonly property bool one: paths.length === 1
    readonly property var entries: tab ? tab.entries.filter(e => paths.indexOf(e.path) >= 0) : []
    readonly property bool anyDir: itself || entries.some(e => e.dir)
    readonly property var f: one && peek.ready && peek.path === paths[0] ? peek.facts : null
    readonly property string name: one ? paths[0].slice(paths[0].lastIndexOf("/") + 1) || "/" : paths.length + " items"

    // filled in from the helper as the answers come
    property var stats: []
    property var apps: null
    property var size: null
    // a Windows program's own header facts (pe_info): description, version, company, 32/64-bit
    property var pe: null
    property int _sid: 0

    function show(t) {
        if (!t)
            return;
        const ps = t.selCount ? t.selectedPaths() : t.isVirtual ? [] : [t.path];
        if (!ps.length)
            return;
        tab = t;
        itself = !t.selCount;
        paths = ps;
        stats = [];
        apps = null;
        size = null;
        pe = null;
        nameError = "";
        nameField.text = name;
        allApps = false;
        flick.contentY = 0;
        _readStats();
        _readApps();
        _readPe();
        _sid = _sid + 1;
        Fs.request({ op: "size", sid: _sid, paths: ps }, () => {});
        shown = true;
    }
    function close() {
        if (!shown)
            return;
        shown = false;
        Fs.request({ op: "size_cancel" }, () => {});
        closed();
    }
    function _readStats() {
        const ps = paths;
        Fs.request({ op: "stat_info", paths: ps }, r => {
            if (ps === paths && r.items)
                stats = r.items.filter(i => !i.error);
        });
    }
    function _readApps() {
        const ps = paths;
        if (anyDir)
            return;
        Fs.request({ op: "apps", paths: ps }, r => {
            if (ps === paths && !r.error)
                apps = r;
        });
    }
    function _readPe() {
        const ps = paths;
        if (!one || itself || !/\.(exe|dll|msi)$/i.test(ps[0]))
            return;
        Fs.request({ op: "pe_info", path: ps[0] }, r => {
            if (ps === paths && !r.error)
                pe = r;
        });
    }
    Connections {
        target: Fs
        function onEvent(o) {
            if (o.event === "size" && o.sid === sheet._sid)
                sheet.size = o;
        }
    }
    Connections {
        target: Ops
        function onPermsChanged() { if (sheet.shown) sheet._readStats(); }
        function onDefaultsChanged() { if (sheet.shown) sheet._readApps(); }
    }

    // ---- the name: Enter renames (one item, not in the Trash, not a virtual view)
    readonly property bool canRename: one && !itself && !!tab && !tab.inTrash
    property string nameError: ""
    function rename(text) {
        const from = paths[0];
        if (!canRename || text === "" || text === name) {
            nameField.text = name;
            nameError = "";
            return;
        }
        Fs.request({ op: "rename", path: from, name: text }, r => {
            if (r.error) {
                nameError = r.error;
                return;
            }
            nameError = "";
            Ops.renamed(from, r.path);
            paths = [r.path];
            const t = tab;
            t.selectNext = [r.path];
            t.current = r.path;
            t.reload(false);
            sheet.refocus();
        });
    }
    signal refocus()

    // ---- facts
    function _plural(n, one, many) {
        return n.toLocaleString(Qt.locale(), "f", 0) + " " + (n === 1 ? one : many);
    }
    readonly property string kindText: {
        if (one) {
            if (apps && apps.description)
                return apps.description;
            const k = f ? f.kind : entries.length ? entries[0].kind : "folder";
            return Format.kindName(k) + (f && f.link ? " (link)" : "");
        }
        // "3 Pictures, 2 Folders"
        const by = {};
        entries.forEach(e => by[Format.kindName(e.kind)] = (by[Format.kindName(e.kind)] || 0) + 1);
        return Object.keys(by).sort((a, b) => by[b] - by[a]).map(k => by[k] + " " + k + (by[k] === 1 ? "" : "s")).join(", ");
    }
    readonly property bool counting: !size || !size.done
    readonly property string sizeText: {
        if (!size)
            return "Counting…";
        const s = Format.size(size.bytes);
        if (!anyDir)
            return size.bytes < 1000 ? s : s + " (" + _plural(size.bytes, "byte", "bytes") + ")";
        return s + (size.done ? "" : "…");
    }
    // "1,204 files, 38 folders" (with several items, the selected folders count too)
    readonly property string containsText: {
        if (!size || !anyDir)
            return "";
        const dirs = size.dirs + (itself || one ? 0 : entries.filter(e => e.dir).length);
        return [_plural(size.files, "file", "files")].concat(dirs ? [_plural(dirs, "folder", "folders")] : []).join(", ")
            + (size.unread ? "  ·  " + _plural(size.unread, "folder", "folders") + " unreadable" : "");
    }
    readonly property string whereText: {
        if (!paths.length)
            return "";
        const parents = paths.map(p => p.slice(0, p.lastIndexOf("/")) || "/");
        return parents.every(p => p === parents[0]) ? Format.shortPath(parents[0], Places.home) : "Several folders";
    }
    function _row(label, value) {
        return value === "" || value === undefined || value === null ? null : { label: label, value: String(value) };
    }
    readonly property var rows: {
        const st = one && stats.length ? stats[0] : null;
        const e = one ? (entries[0] || f) : null;
        const out = [
            _row("Kind", kindText),
            _row("Size", sizeText),
            _row(one && !anyDir ? "" : "Contains", containsText),
            one && f && f.width ? _row("Dimensions", f.width + " × " + f.height) : null,
            one && apps && apps.mime ? _row("Type", apps.mime) : null,
            _row("Where", whereText),
            one && f && f.target ? _row("Points to", Format.shortPath(f.target, Places.home)) : null,
            one && f && f.created ? _row("Created", Format.date(f.created)) : null,
            one && e ? _row("Modified", Format.date(e.mtime)) : null,
            st && st.accessed ? _row("Opened", Format.date(st.accessed)) : null
        ];
        return out.filter(r => r !== null && r.label !== "");
    }

    readonly property var peRows: {
        const p = pe;
        if (!p)
            return [];
        const out = [
            _row("Description", p.description),
            _row("Product", p.product !== p.description ? p.product : ""),
            _row("Version", p.version),
            _row("Company", p.company),
            _row("Build", [p.arch, p.ui].filter(x => x).join("  ·  ")),
            _row("Copyright", p.copyright)
        ];
        return out.filter(r => r !== null);
    }

    // ---- Open with: the default first, then the recommended apps, then the other registered ones
    property bool allApps: false
    readonly property var appList: Ops.appChoices(apps)
    readonly property int appsShown: 4
    function setDefault(a) {
        if (!apps || a.isDefault)
            return;
        const d = apps.description;
        const what = d ? (d.endsWith("s") ? d : d + "s") : "Files of type " + apps.mime;
        Ops.setDefault(apps.mime, a.id, apps.default || "", what + " now open in " + a.name, () => _readApps());
    }
    function openWith(a) {
        Ops.openWith(a.id, paths);
        close();
    }

    // ---- Permissions: a class's bit is on when every item has it, "some" when only some do
    readonly property bool mine: stats.length > 0 && stats.every(s => s.mine)
    function bitState(bit) {
        const n = stats.filter(s => s.mode & bit).length;
        return n === 0 ? "off" : n === stats.length ? "on" : "some";
    }
    function flip(bit, who, what) {
        if (!mine)
            return;
        const on = bitState(bit) === "on";
        const label = (on ? who + " can't " : who + " can ") + what.toLowerCase() + " " + (one ? "“" + name + "”" : paths.length + " items");
        Ops.chmod(paths, on ? 0 : bit, on ? bit : 0, label, () => _readStats());
    }
    readonly property string modeText: {
        if (!stats.length)
            return "";
        const m = stats[0].mode;
        if (!stats.every(s => s.mode === m))
            return "Mixed";
        let s = "";
        for (const sh of [6, 3, 0]) {
            const b = (m >> sh) & 7;
            s += (b & 4 ? "r" : "-") + (b & 2 ? "w" : "-") + (b & 1 ? "x" : "-");
        }
        return (m & 0o777).toString(8).padStart(3, "0") + "  ·  " + s;
    }

    // ---- motion: open springs in from the trailing edge (expressive), close slides out quicker, no overshoot
    SpringValue {
        id: openS
        target: sheet.shown ? 1 : 0
        stiffness: sheet.shown ? 380 : 700
        ratio: sheet.shown ? 0.8 : 1
        epsilon: 0.002
    }
    visible: openS.value > 0.01

    // the scrim blocks the window under it; a click on it closes
    Rectangle {
        anchors.fill: parent
        color: Colors.scrim
        opacity: 0.32 * Math.min(1, openS.value)
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: sheet.close()
            onWheel: w => w.accepted = true
        }
    }

    readonly property real sheetW: Math.min(400, Math.max(300, width * 0.3))
    Rectangle {
        id: box
        width: sheet.sheetW
        height: parent.height - 32
        y: 16
        x: parent.width - width - 16 + (1 - openS.value) * (width + 32)
        opacity: Math.min(1, openS.value * 2)
        radius: Motion.shapeExtraLarge
        color: Colors.surface_container_low
        clip: true
        // clicks on the sheet stay on it
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: sheet.refocus()
            onWheel: w => w.accepted = true
        }

        // headline + close (M3 side sheet header: titleLarge on_surface_variant, 24 side padding)
        Item {
            id: head
            width: parent.width
            height: 64
            StyledText {
                x: 24
                anchors.verticalCenter: parent.verticalCenter
                role: "titleLarge"
                preset: "editorial"
                color: Colors.on_surface_variant
                text: "Info"
            }
            IconButton {
                anchors.right: parent.right
                anchors.rightMargin: 12
                anchors.verticalCenter: parent.verticalCenter
                icon: "close"
                onClicked: sheet.close()
                Tooltip { text: "Close info"; keys: "Esc"; below: true }
            }
        }

        Flickable {
            id: flick
            anchors.top: head.bottom
            anchors.bottom: parent.bottom
            width: parent.width
            contentHeight: col.implicitHeight + 24
            boundsBehavior: Flickable.StopAtBounds
            clip: true

            ScrollBar {
                view: flick
                bottomInset: 12
            }

            Column {
                id: col
                x: 24
                width: parent.width - 48
                spacing: 16

                // ---- the item: full-bleed hero preview, or a fan of the first three
                Item {
                    id: heroWrap
                    width: parent.width
                    height: Math.round(width * 0.62)
                    Appear { shown: sheet.shown; frameSpring: true }

                    readonly property bool fullBleed: sheet.one && !!sheet.f && (sheet.f.kind === "image" || sheet.f.kind === "video")

                    Elevation {
                        anchors.fill: heroCard
                        radius: heroCard.radius
                        level: 2
                    }
                    Rectangle {
                        id: heroCard
                        anchors.fill: parent
                        radius: Motion.shapeLargeIncreased
                        color: Colors.surface_container_high
                        clip: true

                        FilePreview {
                            anchors.fill: parent
                            anchors.margins: heroWrap.fullBleed ? 0 : 12
                            visible: sheet.one
                            path: sheet.one ? sheet.peek.path : ""
                            kind: sheet.f ? sheet.f.kind : sheet.peek.kind
                            ready: sheet.peek.ready
                            missing: !!sheet.f && sheet.f.exists === false
                            thumb: sheet.peek.ready ? sheet.peek.thumb : ""
                            text: sheet.f && sheet.f.text !== undefined ? sheet.f.text : null
                            more: !!sheet.f && !!sheet.f.more
                            entries: sheet.f && sheet.f.entries ? sheet.f.entries : []
                            count: sheet.f && sheet.f.count ? sheet.f.count : 0
                            // a folder: its first items as thumbnails
                            dirView: Component {
                                FolderPeek {
                                    items: sheet.f && sheet.f.items ? sheet.f.items : []
                                    count: sheet.f && sheet.f.count ? sheet.f.count : 0
                                    minCell: 80
                                }
                            }
                            glyphSize: 40
                            picRadius: heroWrap.fullBleed ? Motion.shapeLargeIncreased : Motion.shapeLarge
                            active: sheet.shown && sheet.one
                        }
                        Repeater {
                            model: sheet.one ? [] : sheet.entries.slice(0, 3).reverse()
                            // Finder's stack: the first item in front, the next two smaller behind it, turned out to
                            // either side; each on its own card so a folder's glyph doesn't sink into the well
                            delegate: Item {
                                id: card
                                required property var modelData
                                required property int index
                                readonly property int n: Math.min(3, sheet.entries.length)
                                readonly property int k: n - 1 - index
                                readonly property real side: k === 0 ? 0 : k === 1 ? -1 : 1
                                width: Math.round(parent.height * 0.6)
                                height: width
                                anchors.centerIn: parent
                                anchors.horizontalCenterOffset: side * width * 0.42 * fan.value
                                rotation: side * 9 * fan.value
                                scale: 1 - (k ? 0.12 : 0)
                                Elevation {
                                    anchors.fill: parent
                                    level: 2
                                    radius: Motion.shapeLarge
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    radius: Motion.shapeLarge
                                    color: Colors.surface_container_highest
                                }
                                Thumb {
                                    anchors.fill: parent
                                    entry: card.modelData
                                    radius: Motion.shapeLarge
                                    glyphSize: 40
                                    big: true
                                }
                            }
                        }
                        SpringValue {
                            id: fan
                            target: sheet.shown ? 1 : 0
                            stiffness: 300
                            ratio: 0.6
                            epsilon: 0.002
                        }
                    }
                }

                // ---- name (a filled field when it can be renamed) and dual Kind + live Size pills
                Column {
                    width: parent.width
                    spacing: 8
                    Appear { shown: sheet.shown; delay: 40; frameSpring: true }
                    Item {
                        id: nameBox
                        width: parent.width
                        height: sheet.canRename ? nameField.height : nameText.implicitHeight
                        Keys.onPressed: e => {
                            // Esc while editing puts the old name back first
                            if (e.key === Qt.Key_Escape && nameField.text !== sheet.name) {
                                nameField.text = sheet.name;
                                sheet.nameError = "";
                                e.accepted = true;
                            }
                        }
                        TextField {
                            id: nameField
                            visible: sheet.canRename
                            width: parent.width
                            label: "Name"
                            onAccepted: t => sheet.rename(t)
                        }
                        StyledText {
                            id: nameText
                            visible: !sheet.canRename
                            width: parent.width
                            role: "titleLarge"
                            preset: "editorial"
                            color: Colors.on_surface
                            wrapMode: Text.WrapAnywhere
                            maximumLineCount: 3
                            elide: Text.ElideRight
                            text: sheet.itself && sheet.tab ? sheet.tab.name : sheet.name
                        }
                    }
                    Collapse {
                        width: parent.width
                        open: sheet.nameError !== ""
                        frameSpring: true
                        StyledText {
                            role: "bodySmall"
                            color: Colors.error
                            wrapMode: Text.Wrap
                            text: sheet.nameError
                        }
                    }
                    StyledText {
                        width: parent.width
                        role: "labelMedium"
                        color: Colors.on_surface_variant
                        elide: Text.ElideRight
                        text: {
                            const sizeText = sheet.size
                                ? Format.size(sheet.size.bytes) + (sheet.anyDir && !sheet.size.done ? "…" : "")
                                : "Counting…";
                            return sheet.kindText + " · " + sizeText;
                        }
                    }
                }

                // ---- tags: the colour swatches, and the full card
                Column {
                    width: parent.width
                    spacing: 8
                    visible: sheet.entries.length > 0 && !!sheet.tab && !sheet.tab.inTrash
                    Appear { shown: sheet.shown; delay: 80; frameSpring: true }
                    TagRow {
                        width: parent.width
                        entries: sheet.entries
                        onPicked: n => Tags.toggle(sheet.entries, n)
                    }
                    Button {
                        id: tagsButton
                        style: "text"
                        icon: "label"
                        text: "Tags…"
                        onClicked: sheet.tagsRequested(sheet.paths, tagsButton.mapToItem(null, 0, tagsButton.height + 4))
                    }
                }

                // ---- General: connected surface fact cards under a titleSmall primary subheader
                Column {
                    width: parent.width
                    spacing: 2
                    Appear { shown: sheet.shown; delay: 120; frameSpring: true }
                    StyledText {
                        height: 40
                        verticalAlignment: Text.AlignVCenter
                        role: "titleSmall"
                        preset: "eyebrow"
                        emphasized: true
                        color: Colors.primary
                        text: "General"
                    }
                    Repeater {
                        model: sheet.rows
                        delegate: Rectangle {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property bool live: modelData.label === "Size" || modelData.label === "Contains"
                            readonly property bool first: index === 0
                            readonly property bool last: index === sheet.rows.length - 1
                            width: parent.width
                            height: Math.max(58, lines.implicitHeight + 20)
                            color: Colors.surface
                            topLeftRadius: first ? Motion.shapeLarge : Motion.shapeExtraSmall
                            topRightRadius: topLeftRadius
                            bottomLeftRadius: last ? Motion.shapeLarge : Motion.shapeExtraSmall
                            bottomRightRadius: bottomLeftRadius

                            Column {
                                id: lines
                                x: 16
                                width: parent.width - 32 - (spin.visible ? 32 : 0)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                StyledText {
                                    width: parent.width
                                    role: "labelMedium"
                                    emphasized: true
                                    color: Colors.on_surface_variant
                                    text: row.modelData.label
                                }
                                StyledText {
                                    width: parent.width
                                    role: "bodyMedium"
                                    color: Colors.on_surface
                                    wrapMode: Text.WrapAnywhere
                                    maximumLineCount: 3
                                    elide: Text.ElideRight
                                    text: row.modelData.value
                                }
                            }
                            // the count still running (folders can take > 5 s: M3E indeterminate WavyRing)
                            WavyRing {
                                id: spin
                                width: 24
                                height: 24
                                thickness: 3
                                amplitude: 1.2
                                waves: 0
                                indeterminate: true
                                waving: opacity > 0.5
                                anchors.right: parent.right
                                anchors.rightMargin: 16
                                anchors.verticalCenter: parent.verticalCenter
                                visible: opacity > 0.01
                                opacity: row.live && sheet.anyDir && sheet.counting ? 1 : 0
                                Behavior on opacity { Fade {} }
                            }
                        }
                    }
                }

                // ---- Windows: the program's own header facts, connected surface cards
                Collapse {
                    width: parent.width
                    open: sheet.peRows.length > 0
                    frameSpring: true
                    Column {
                        width: parent.width
                        spacing: 2
                        StyledText {
                            height: 40
                            verticalAlignment: Text.AlignVCenter
                            role: "titleSmall"
                            preset: "eyebrow"
                            emphasized: true
                            color: Colors.primary
                            text: "Windows"
                        }
                        Repeater {
                            model: sheet.peRows
                            delegate: Rectangle {
                                id: peRow
                                required property var modelData
                                required property int index
                                readonly property bool first: index === 0
                                readonly property bool last: index === sheet.peRows.length - 1
                                width: parent.width
                                height: Math.max(58, peLines.implicitHeight + 20)
                                color: Colors.surface
                                topLeftRadius: first ? Motion.shapeLarge : Motion.shapeExtraSmall
                                topRightRadius: topLeftRadius
                                bottomLeftRadius: last ? Motion.shapeLarge : Motion.shapeExtraSmall
                                bottomRightRadius: bottomLeftRadius

                                Column {
                                    id: peLines
                                    x: 16
                                    width: parent.width - 32
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    StyledText {
                                        width: parent.width
                                        role: "labelMedium"
                                        emphasized: true
                                        color: Colors.on_surface_variant
                                        text: peRow.modelData.label
                                    }
                                    StyledText {
                                        width: parent.width
                                        role: "bodyMedium"
                                        color: Colors.on_surface
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 3
                                        elide: Text.ElideRight
                                        text: peRow.modelData.value
                                    }
                                }
                            }
                        }
                    }
                }

                // ---- Open with
                Column {
                    width: parent.width
                    spacing: 2
                    visible: sheet.appList.length > 0
                    Appear { shown: sheet.shown && sheet.appList.length > 0; delay: 40; frameSpring: true }
                    StyledText {
                        height: 40
                        verticalAlignment: Text.AlignVCenter
                        role: "titleSmall"
                        preset: "eyebrow"
                        emphasized: true
                        color: Colors.primary
                        text: "Open with"
                    }
                    StyledText {
                        width: parent.width
                        bottomPadding: 8
                        role: "bodySmall"
                        color: Colors.on_surface_variant
                        wrapMode: Text.Wrap
                        text: "Pick a row to open every " + (sheet.apps && sheet.apps.description ? sheet.apps.description : "file of this type") + " with it."
                    }
                    Repeater {
                        model: sheet.appList
                        delegate: Collapse {
                            id: appFold
                            required property var modelData
                            required property int index
                            width: parent.width
                            open: index < sheet.appsShown || sheet.allApps
                            frameSpring: true
                            Clickable {
                                id: ar
                                readonly property bool first: appFold.index === 0
                                readonly property bool last: appFold.index === (sheet.allApps ? sheet.appList.length : Math.min(sheet.appsShown, sheet.appList.length)) - 1
                                readonly property bool lit: appFold.modelData.isDefault
                                SpringValue {
                                    id: innerS
                                    target: ar.lit ? Motion.shapeLarge : ar.pressed ? Motion.shapeSmall : ar.hovered ? Motion.shapeMedium : Motion.shapeExtraSmall
                                    stiffness: 800
                                    ratio: 0.6
                                }
                                implicitHeight: 58
                                height: 58
                                restRadius: Motion.shapeLarge
                                pressedRadius: Motion.shapeLarge
                                topLeftRadius: first || lit ? Motion.shapeLarge : innerS.value
                                topRightRadius: topLeftRadius
                                bottomLeftRadius: last || lit ? Motion.shapeLarge : innerS.value
                                bottomRightRadius: bottomLeftRadius
                                color: lit ? Colors.primary_container : Colors.surface
                                contentColor: lit ? Colors.on_primary_container : Colors.on_surface
                                Behavior on color { ColorFade {} }
                                onClicked: sheet.setDefault(appFold.modelData)
                                Image {
                                    id: appIcon
                                    x: 16
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 32
                                    height: 32
                                    sourceSize: Qt.size(64, 64)
                                    fillMode: Image.PreserveAspectFit
                                    source: AppIcons.url(appFold.modelData.icon)
                                }
                                Icon {
                                    anchors.centerIn: appIcon
                                    visible: appIcon.status !== Image.Ready
                                    name: "apps"
                                    size: 24
                                    color: ar.contentColor
                                }
                                Row {
                                    anchors.left: appIcon.right
                                    anchors.leftMargin: 12
                                    anchors.right: openBtn.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8
                                    StyledText {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Math.min(implicitWidth, parent.width - (defaultPill.visible ? defaultPill.implicitWidth + 8 : 0))
                                        role: "bodyLarge"
                                        emphasized: ar.lit
                                        color: ar.contentColor
                                        elide: Text.ElideRight
                                        text: appFold.modelData.name
                                    }
                                    InfoPill {
                                        id: defaultPill
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: ar.lit
                                        text: "Default"
                                        container: Colors.primary
                                        content: Colors.on_primary
                                    }
                                }
                                IconButton {
                                    id: openBtn
                                    anchors.right: parent.right
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    icon: "open_in_new"
                                    onClicked: sheet.openWith(appFold.modelData)
                                    Tooltip { text: "Open once with " + appFold.modelData.name }
                                }
                            }
                        }
                    }
                    Button {
                        visible: sheet.appList.length > sheet.appsShown
                        style: "text"
                        icon: sheet.allApps ? "expand_less" : "expand_more"
                        text: sheet.allApps ? "Fewer apps" : "All " + sheet.appList.length + " apps"
                        onClicked: sheet.allApps = !sheet.allApps
                    }
                }

                // ---- Permissions: Read / Write / Run (Open for folders) per class
                Column {
                    width: parent.width
                    spacing: 8
                    visible: sheet.stats.length > 0
                    Appear { shown: sheet.shown && sheet.stats.length > 0; delay: 80; frameSpring: true }
                    StyledText {
                        height: 40
                        verticalAlignment: Text.AlignVCenter
                        role: "titleSmall"
                        preset: "eyebrow"
                        emphasized: true
                        color: Colors.primary
                        text: "Permissions"
                    }
                    Repeater {
                        model: [
                            { who: "Owner", sub: sheet.stats.length ? sheet.stats[0].owner : "", shift: 6, says: "The owner" },
                            { who: "Group", sub: sheet.stats.length ? sheet.stats[0].group : "", shift: 3, says: "The group" },
                            { who: "Everyone", sub: "", shift: 0, says: "Everyone" }
                        ]
                        delegate: Item {
                            id: cls
                            required property var modelData
                            width: parent.width
                            height: 48
                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.right: bits.left
                                anchors.rightMargin: 8
                                StyledText {
                                    width: parent.width
                                    role: "bodyLarge"
                                    color: Colors.on_surface
                                    text: cls.modelData.who
                                }
                                StyledText {
                                    width: parent.width
                                    visible: text !== ""
                                    role: "bodySmall"
                                    color: Colors.on_surface_variant
                                    elide: Text.ElideRight
                                    text: sheet.stats.every(s => s[cls.modelData.who === "Owner" ? "owner" : "group"] === cls.modelData.sub) ? cls.modelData.sub : (cls.modelData.sub ? "Several" : "")
                                }
                            }
                            Row {
                                id: bits
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2
                                Repeater {
                                    model: [
                                        { what: "Read", bit: 4 },
                                        { what: "Write", bit: 2 },
                                        { what: sheet.anyDir && sheet.entries.every(e => e.dir) ? "Open" : "Run", bit: 1 }
                                    ]
                                    delegate: ConnectedButton {
                                        required property var modelData
                                        required property int index
                                        readonly property int mask: modelData.bit << cls.modelData.shift
                                        readonly property string st: sheet.bitState(mask)
                                        position: index === 0 ? "first" : index === 2 ? "last" : "middle"
                                        text: modelData.what
                                        selected: st === "on"
                                        icon: st === "some" ? "remove" : ""
                                        enabled: sheet.mine
                                        opacity: sheet.mine ? 1 : 0.38
                                        onClicked: sheet.flip(mask, cls.modelData.says, modelData.what === "Open" ? "open" : modelData.what)
                                    }
                                }
                            }
                        }
                    }
                    StyledText {
                        width: parent.width
                        role: "bodySmall"
                        color: Colors.on_surface_variant
                        wrapMode: Text.Wrap
                        text: sheet.modeText + (sheet.mine || !sheet.stats.length ? "" : "\nOnly the owner can change these.")
                    }
                }
            }
        }
    }
}
