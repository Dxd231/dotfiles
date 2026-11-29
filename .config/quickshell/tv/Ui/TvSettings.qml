import QtQuick
import Quickshell
import qs
import qs.Components
import qs.Services

// TV's Settings page (TvState page kind "settings"; the top bar's gear, Quick settings' "All settings" row, IPC
// `tv settings <section>`). A rail of sections on the left, the section's rows on the right as one connected group.
// Moving on the rail (keys / wheel / click) switches the section at once; hover only tints, it never switches.
// Rows: a switch (OK / click toggles) or a ‹ value › stepper (Left/Right or the wheel over it steps, OK / click on
// the row steps forward and wraps). Left on a switch row and Back from the rows go to the rail; Back on the rail
// leaves the page. Its own navigator (TvState.pageNav): move(dir), ok(), back().
// Key rows (Games: IGDB / SteamGridDB): OK / click opens the row into a masked field (PasswordPill drawn over one
// hidden TextInput that takes the typing; Ctrl+V pastes) with Show, Paste and Save pills. Enter saves, Esc / Back /
// right click cancels, Down goes to the pills. Saving runs the key test; each key row and the Test row carry a status
// pill (Not set / Saved / Checking / Works / Failed, the error in the row's second line). The rows scroll on keys and
// clicks only, never on hover.
// Folder rows (Games): one row per games root, then "Add games folder" and "Wine prefixes in" (both open the folder
// browser, TvGameAdd in a Settings mode). OK / click on a root row opens its pills under it: Browse (add a game from
// there), Make first (the browser starts there) and Remove (asks first); Up / Down / Back / a second click close them.
Item {
    id: sp

    property var page: null
    // where the keys go back to when the key field lets go of them
    property Item stage: null
    readonly property bool _top: !!page && TvState.page === page

    Binding {
        target: TvState
        property: "pageNav"
        value: sp
        when: sp._top
    }

    // ---- data ----
    readonly property var sections: [
        { key: "general", name: "General", icon: "tune" },
        { key: "games", name: "Games", icon: "sports_esports" }
    ]
    readonly property var ambientChoices: [
        { v: 0, label: "Never" }, { v: 60, label: "1 min" }, { v: 120, label: "2 min" }, { v: 300, label: "5 min" }, { v: 600, label: "10 min" }
    ]
    readonly property var startChoices: [{ v: "home", label: "Home" }, { v: "last", label: "Last tab" }]
    // "GE-Proton" = umu's own newest build; the rest are compatibilitytools.d folders (the arch tail trimmed)
    readonly property var protonChoices: TvState.protons.map(n => ({ v: n, label: n === "GE-Proton" ? "Newest GE" : n.replace(/-x86_64$/, "") }))
    readonly property var resChoices: [
        { v: [1280, 720], label: "720p" }, { v: [1920, 1080], label: "1080p" }, { v: [2560, 1440], label: "1440p" }, { v: [3840, 2160], label: "4K" }
    ]
    readonly property var fpsChoices: [
        { v: 0, label: "No limit" }, { v: 30, label: "30 fps" }, { v: 60, label: "60 fps" }, { v: 120, label: "120 fps" }, { v: 144, label: "144 fps" }
    ]
    readonly property var rootRows: TvState.gameRoots.map((p, i) => ({
        key: "root:" + p, kind: "root", path: p, first: i === 0, icon: "folder",
        title: p.replace(/\/+$/, "").split("/").pop() || "/",
        sub: i === 0 && TvState.gameRoots.length > 1 ? "Add game starts here · " + p : p
    }))
    readonly property var rowsOf: ({
        general: [
            { key: "uiSounds", kind: "switch", icon: "graphic_eq", title: "Navigation sounds", sub: "Soft clicks as the focus moves" },
            { key: "livingLighting", kind: "switch", icon: "palette", title: "Living cinema lighting", sub: "Tint TV accents softly from focused artwork" },
            { key: "ambientTimeoutSec", kind: "choice", icon: "wallpaper", title: "Ambient mode after", sub: "Idle time before the wallpaper slideshow", choices: ambientChoices },
            { key: "startSection", kind: "choice", icon: "home", title: "Open TV on", sub: "The tab TV shows when you come back to it", choices: startChoices },
            { key: "remote", kind: "remote", icon: "mobile", title: "Phone remote", sub: "Scan a QR code to pair" },
            { key: "geminiKey", kind: "key", service: "gemini", icon: "auto_awesome", title: "Gemini API key", sub: "Powers Ask Gemini couch concierge (stored locally, 0600)" }
        ],
        games: [
            ...rootRows,
            { key: "addRoot", kind: "browse", icon: "create_new_folder", title: "Add games folder", sub: "A folder that holds your games" },
            { key: "prefixRoot", kind: "browse", icon: "folder_managed", title: "Wine prefixes in", sub: TvState.prefixRoot },
            { key: "proton", kind: "choice", icon: "wine_bar", title: "Proton", sub: "Runs Windows games; a game can pick its own", choices: protonChoices },
            { key: "gamescope", kind: "switch", icon: "fit_screen", title: "Run in gamescope", sub: "Full screen at a fixed size, whatever the game wants" },
            { key: "gameRes", kind: "choice", icon: "aspect_ratio", title: "Game resolution", sub: "The size gamescope gives the game", choices: resChoices, needs: "gamescope" },
            { key: "gameFps", kind: "choice", icon: "speed", title: "Frame limit", sub: "Caps the frame rate inside gamescope", choices: fpsChoices, needs: "gamescope" },
            { key: "igdbId", kind: "key", service: "igdb", icon: "key", title: "IGDB client ID", sub: "From your Twitch developer app; finds game info" },
            { key: "igdbSecret", kind: "key", service: "igdb", icon: "password", title: "IGDB client secret", sub: "The same Twitch app's secret" },
            { key: "sgdbKey", kind: "key", service: "sgdb", icon: "image", title: "SteamGridDB key", sub: "Box art, banners and logos" },
            { key: "testKeys", kind: "test", icon: "network_check", title: "Test keys", sub: "Checks both services with the saved keys" }
        ]
    })
    property int railIndex: 0
    readonly property string section: sections[railIndex].key
    readonly property var rows: rowsOf[section] || []
    readonly property var editRow: editing === "" ? null : rows.find(r => r.key === editing) || null
    // a root list change (added, moved, removed) keeps the focus in range and drops pills whose row is gone
    onRowsChanged: {
        index = Math.max(0, Math.min(index, rows.length - 1));
        // (rows itself, not editRow: that binding may not have caught up yet)
        if (editing !== "" && !rows.some(r => r.key === editing))
            closeEdit();
    }
    property string zone: "rows"      // rail | rows
    property int index: 0
    // the key row open for typing ("" = none), where its keys are (field | buttons) and the focused pill
    property string editing: ""
    property string editZone: "field"
    property int editBtn: 2           // key rows: 0 Show, 1 Paste, 2 Save; root rows: 0 Browse, 1 Make first, 2 Remove
    property bool reveal: false
    property bool saving: false
    readonly property int rowH: 96
    readonly property int editH: 88

    onPageChanged: {
        if (!page)
            return;
        const i = sections.findIndex(s => s.key === page.section);
        railIndex = i >= 0 ? i : 0;
        index = 0;
        zone = rows.length > 0 ? "rows" : "rail";
        closeEdit();
        scroll.jump(0);
        arrive.jump(0);
        arrive.target = 1;
    }
    on_TopChanged: if (!_top) closeEdit()
    onRailIndexChanged: {
        index = 0;
        closeEdit();
        scroll.jump(0);
        swap.jump(0);
        swap.target = 1;
    }

    function valueOf(r) { return TvState[r.key]; }
    function choiceIndex(r) {
        const v = valueOf(r);
        const j = JSON.stringify(v);
        const i = r.choices.findIndex(c => JSON.stringify(c.v) === j);
        return i >= 0 ? i : 0;
    }
    function step(r, d, wrap) {
        if (r.kind === "switch") {
            TvState.setSetting(r.key, !valueOf(r));
        } else if (r.kind === "choice") {
            const n = r.choices.length;
            let i = choiceIndex(r) + d;
            if (wrap)
                i = (i + n) % n;
            if (i < 0 || i >= n)
                return false;
            TvState.setSetting(r.key, r.choices[i].v);
        }
        TvState.playCue("select");
        return true;
    }

    // ---- navigator ----
    function move(dir) {
        if (editRow && editRow.kind === "root") {
            if (dir === "left" || dir === "right") {
                const d = dir === "right" ? 1 : -1;
                let b = editBtn + d;
                // Make first is skipped on the first folder
                if (b === 1 && editRow.first)
                    b += d;
                if (b >= 0 && b <= 2 && b !== editBtn) {
                    editBtn = b;
                    TvState.playCue("move");
                }
                return;
            }
            closeEdit();
            // Up / Down close the pills and move on as usual
        } else if (editing !== "") {
            if (editZone === "field") {
                if (dir === "down") {
                    editZone = "buttons";
                    editBtn = 2;
                    _keysToStage();
                    TvState.playCue("move");
                }
            } else if (dir === "up") {
                focusField();
                TvState.playCue("move");
            } else if (dir === "left" || dir === "right") {
                const b = Math.max(0, Math.min(2, editBtn + (dir === "right" ? 1 : -1)));
                if (b !== editBtn) {
                    editBtn = b;
                    TvState.playCue("move");
                }
            }
            return;
        }
        if (zone === "rail") {
            if (dir === "up" || dir === "down") {
                const i = Math.max(0, Math.min(sections.length - 1, railIndex + (dir === "down" ? 1 : -1)));
                if (i !== railIndex) {
                    railIndex = i;
                    TvState.playCue("move");
                }
            } else if (dir === "right" && rows.length > 0) {
                zone = "rows";
                TvState.playCue("move");
            }
            return;
        }
        const r = rows[index];
        if (dir === "up" || dir === "down") {
            const i = Math.max(0, Math.min(rows.length - 1, index + (dir === "down" ? 1 : -1)));
            if (i !== index) {
                index = i;
                _reveal();
                TvState.playCue("move");
            }
        } else if (r && r.kind === "choice") {
            step(r, dir === "right" ? 1 : -1, false);
        } else if (dir === "left") {
            zone = "rail";
            TvState.playCue("move");
        }
    }
    function ok() {
        if (editRow && editRow.kind === "root") {
            rootAct(editBtn);
            return;
        }
        if (editing !== "") {
            if (editZone === "buttons")
                editAct(editBtn);
            return;
        }
        if (zone === "rail") {
            if (rows.length > 0) {
                zone = "rows";
                TvState.playCue("select");
            }
            return;
        }
        const r = rows[index];
        if (!r)
            return;
        if (r.kind === "key")
            openEdit(r);
        else if (r.kind === "root")
            openRoot(r);
        else if (r.kind === "browse")
            browse(r);
        else if (r.kind === "remote") {
            TvState.playCue("select");
            TvState.openPair(false);
        } else if (r.kind === "test")
            runTest();
        else
            step(r, 1, true);
    }
    // true = handled here (rows → rail); false lets TvState pop the page
    function back() {
        if (editing !== "") {
            closeEdit();
            TvState.playCue("back");
            return true;
        }
        if (zone === "rows") {
            zone = "rail";
            TvState.playCue("back");
            return true;
        }
        return false;
    }
    // the pointer: hover focuses a row (after a real move), a click focuses + acts
    function pointRow(i, press) {
        if (!_top || !press && !TvState.pointerLive())
            return;
        // an open key row keeps the focus from hover; a click on another row closes it
        if (editing !== "") {
            if (!press)
                return;
            if (rows[i] && rows[i].key === editing) {
                // a second click on an open folder row closes its pills
                if (rows[i].kind === "root") {
                    closeEdit();
                    TvState.playCue("back");
                }
                return;
            }
            closeEdit();
        }
        zone = "rows";
        index = i;
        if (press) {
            _reveal();
            ok();
        }
    }
    function pickSection(i) {
        if (!_top)
            return;
        closeEdit();
        zone = "rail";
        if (railIndex !== i) {
            railIndex = i;
            TvState.playCue("select");
        }
    }

    // ---- folder rows ----
    function openRoot(r) {
        reveal = false;
        saving = false;
        editing = r.key;
        editZone = "buttons";
        editBtn = 0;
        _reveal();
        TvState.playCue("select");
    }
    // 0 Browse (add a game from this folder), 1 Make first, 2 Remove (asks first)
    function rootAct(b) {
        const r = editRow;
        if (!r)
            return;
        if (b === 0) {
            TvState.playCue("select");
            closeEdit();
            TvState.openGameAdd(r.path, "");
        } else if (b === 1) {
            if (r.first)
                return;
            TvState.playCue("select");
            closeEdit();
            TvState.firstGameRoot(r.path);
            index = 0;
            _reveal();
        } else {
            TvState.playCue("select");
            TvState.askRemoveGameRoot(r.path);
        }
    }
    // Add games folder / Wine prefixes in: the folder browser in its Settings mode
    function browse(r) {
        TvState.playCue("select");
        if (r.key === "prefixRoot")
            TvState.openGameAdd(TvState.prefixRoot, "prefix");
        else
            TvState.openGameAdd(TvState.gameRoots[0] || "/mnt/GAME_DISK", "root");
    }

    // ---- key rows ----
    function _keysToStage() {
        if (input.activeFocus && stage)
            stage.forceActiveFocus();
    }
    function focusField() {
        editZone = "field";
        input.forceActiveFocus();
    }
    function openEdit(r) {
        input.text = "";
        reveal = false;
        saving = false;
        editing = r.key;
        editBtn = 2;
        focusField();
        _reveal();
        TvState.playCue("select");
    }
    function closeEdit() {
        if (editing === "")
            return;
        editing = "";
        input.text = "";
        saving = false;
        _keysToStage();
        _reveal();
    }
    // 0 Show / Hide, 1 Paste, 2 Save (an empty field on a saved key = Remove)
    function editAct(b) {
        if (b === 0) {
            reveal = !reveal;
            TvState.playCue("select");
        } else if (b === 1) {
            input.paste();
            TvState.playCue("select");
        } else {
            save();
        }
    }
    function save() {
        if (editing === "" || saving)
            return;
        const key = editing, v = input.text.trim();
        if (key === "geminiKey") {
            if (v === "" && !TvAsk.hasKey) {
                closeEdit();
                TvState.playCue("back");
                return;
            }
            saving = true;
            TvState.playCue("select");
            TvAsk.setKey(v, ok => {
                sp.saving = false;
                if (!ok) return;
                sp.closeEdit();
                TvAsk.testKey(null);
            });
            return;
        }
        if (v === "" && !TvGames.keys[key]) {
            closeEdit();
            TvState.playCue("back");
            return;
        }
        saving = true;
        TvState.playCue("select");
        TvGames.setKeys({ [key]: v }, ok => {
            sp.saving = false;
            if (!ok)
                return;
            sp.closeEdit();
            TvGames.testKeys(null);
        });
    }
    // hover moves the pills' focus only while the keys are already on the pills (never out of the field)
    function hoverBtn(i) {
        if (editZone === "buttons" && TvState.pointerLive() && !(i === 1 && editRow && editRow.kind === "root" && editRow.first))
            editBtn = i;
    }
    function runTest() {
        if (TvGames.testingKeys)
            return;
        TvState.playCue("select");
        TvGames.testKeys(null);
    }
    // a key row's status pill(s): [{icon, label, tone: none | good | bad}]
    function _svc(s, name) {
        const t = TvGames.keyTest ? TvGames.keyTest[s] : null;
        if (TvGames.testingKeys)
            return { icon: "pending", label: name || "Checking", tone: "none" };
        if (t === "ok")
            return { icon: "check_circle", label: name || "Works", tone: "good" };
        if (t && t !== "missing")
            return { icon: "error", label: name || "Failed", tone: "bad" };
        return null;
    }
    function statusOf(r) {
        if (r.kind === "key") {
            if (r.service === "gemini") {
                if (TvAsk.testingKey)
                    return [{ icon: "pending", label: "Checking", tone: "none" }];
                if (!TvAsk.hasKey)
                    return [{ icon: "remove", label: "Not set", tone: "none" }];
                if (TvAsk.keyTest === "ok")
                    return [{ icon: "check_circle", label: "Works", tone: "good" }];
                if (TvAsk.keyTest && TvAsk.keyTest !== "missing")
                    return [{ icon: "error", label: "Failed", tone: "bad" }];
                return [{ icon: "check", label: "Saved", tone: "none" }];
            }
            if (!TvGames.keys[r.key])
                return [{ icon: "remove", label: "Not set", tone: "none" }];
            return [_svc(r.service, "") || { icon: "check", label: "Saved", tone: "none" }];
        }
        if (r.kind === "test")
            return [["igdb", "IGDB"], ["sgdb", "SteamGridDB"]].map(([s, n]) => _svc(s, n)
                || { icon: TvGames.keyTest && TvGames.keyTest[s] === "missing" ? "remove" : "radio_button_unchecked", label: n, tone: "none" });
        return [];
    }
    // the second line: a failed test's error replaces the hint; phone remote reflects live status
    function subOf(r) {
        if (r.kind === "remote") {
            if (!TvRemote.up)
                return "Not running";
            if (TvRemote.clients > 0)
                return TvRemote.clients === 1 ? "1 phone connected" : TvRemote.clients + " phones connected";
            if (TvRemote.paired.length > 0)
                return TvRemote.paired.length === 1 ? "1 paired phone" : TvRemote.paired.length + " paired phones";
            return r.sub;
        }
        const t = TvGames.keyTest;
        if (!t || TvGames.testingKeys)
            return r.sub;
        // a refused key says so; anything else (network, odd replies) shows the worker's words
        const err = s => !t[s] || t[s] === "ok" || t[s] === "missing" ? ""
            : /\b(401|403)\b|bad client/.test(t[s]) ? "The key was refused, check it again" : t[s];
        if (r.kind === "key" && TvGames.keys[r.key] && err(r.service) !== "")
            return err(r.service);
        if (r.kind === "test") {
            const e = [["igdb", "IGDB"], ["sgdb", "SteamGridDB"]].filter(([s]) => err(s) !== "").map(([s, n]) => n + ": " + err(s));
            if (e.length > 0)
                return e.join(" · ");
            const miss = [["igdb", "IGDB"], ["sgdb", "SteamGridDB"]].filter(([s]) => t[s] === "missing").map(([s, n]) => n);
            if (miss.length > 0)
                return miss.join(" and ") + " not set";
        }
        return r.sub;
    }

    // ---- scrolling (keys and clicks only) ----
    function _rowY(i) {
        let y = 0;
        for (let j = 0; j < i; j++)
            y += rowH + (rows[j].key === editing ? editH : 0) + TvMetrics.listGap;
        return y;
    }
    function _reveal() {
        const r = rows[index];
        if (!r)
            return;
        const top = _rowY(index), h = rowH + (r.key === editing ? editH : 0), view = list.height - 48;
        let s = scroll.target;
        if (top - s < 0)
            s = top;
        if (top + h - s > view)
            s = top + h - view;
        scroll.target = Math.max(0, s);
    }
    SpringValue { id: scroll; value: 0; target: 0; stiffness: 420; ratio: 0.9; epsilon: 0.3 }

    // the key field's typing: one hidden input, drawn by the open row's PasswordPill
    TextInput {
        id: input
        width: 1
        height: 1
        opacity: 0
        echoMode: TextInput.Normal
        onAccepted: sp.save()
        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_Escape:
                sp.closeEdit();
                TvState.playCue("back");
                break;
            case Qt.Key_Down:
            case Qt.Key_Up:
                sp.move(event.key === Qt.Key_Down ? "down" : "up");
                break;
            // (Tab would switch tabs on the stage)
            case Qt.Key_Tab:
            case Qt.Key_Backtab:
                break;
            default:
                return;
            }
            event.accepted = true;
        }
    }

    SpringValue { id: arrive; value: 1; target: 1; stiffness: 300; ratio: 0.85; epsilon: 0.002 }
    SpringValue { id: swap; value: 1; target: 1; stiffness: 420; ratio: 0.85; epsilon: 0.002 }

    // ---- layout ----
    // eats clicks on the empty page, so nothing under it reacts
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
    }

    StyledText {
        x: TvMetrics.safeX
        y: 120 + 24 * (1 - arrive.value)
        opacity: arrive.value
        role: "displaySmall"
        preset: "hero"
        emphasized: true
        color: Colors.on_surface
        text: "Settings"
    }

    // the rail: a pill per section; the indicator glides to the picked one and lights up while the rail has the keys
    Item {
        id: rail
        x: TvMetrics.safeX
        y: 232
        width: 320
        height: sections.length * 80
        opacity: arrive.value
        transform: Translate { x: -24 * (1 - arrive.value) }

        SpringValue { id: ind; target: sp.railIndex * 80; stiffness: 520; ratio: 0.78; epsilon: 0.3 }
        Rectangle {
            id: indicator
            y: ind.value
            width: parent.width
            height: 64
            radius: height / 2
            readonly property bool lit: sp.zone === "rail" && sp._top
            color: lit ? TvState.accentContainer : Colors.secondary_container
            Behavior on color { ColorFade {} }
            StateLayer {
                tint: indicator.lit ? TvState.textOnAccentContainer : Colors.on_secondary_container
                focused: indicator.lit
            }
        }
        Repeater {
            model: sp.sections
            delegate: Item {
                id: sec
                required property var modelData
                required property int index
                readonly property bool on: sp.railIndex === index
                readonly property color fg: on ? (indicator.lit ? TvState.textOnAccentContainer : Colors.on_secondary_container) : Colors.on_surface_variant
                y: index * 80
                width: rail.width
                height: 64
                StateLayer {
                    tint: Colors.on_surface
                    hovered: hov.hovered && !sec.on
                }
                Icon {
                    x: 24
                    anchors.verticalCenter: parent.verticalCenter
                    name: sec.modelData.icon
                    size: 28
                    color: sec.fg
                    Behavior on color { ColorFade {} }
                }
                StyledText {
                    x: 68
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleLarge"
                    preset: "badge"
                    emphasized: sec.on
                    active: sec.on
                    color: sec.fg
                    text: sec.modelData.name
                    Behavior on color { ColorFade {} }
                }
                HoverHandler { id: hov; cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    gesturePolicy: TapHandler.WithinBounds
                    onTapped: sp.pickSection(sec.index)
                }
            }
        }
    }

    // the section's rows: one connected group; a section change slides the new rows in
    Item {
        id: list
        x: 432
        y: 232
        width: 960
        height: parent.height - y
        clip: true
        opacity: arrive.value * swap.value
        transform: Translate { x: 32 * (1 - swap.value) + 24 * (1 - arrive.value) }

        StyledText {
            visible: sp.rows.length === 0
            width: parent.width
            role: "headlineSmall"
            emphasized: true
            color: Colors.on_surface_variant
            wrapMode: Text.WordWrap
            text: "Nothing to set here yet."
        }

        Column {
            id: col
            y: -scroll.value
            width: parent.width
            spacing: TvMetrics.listGap
            Repeater {
                model: sp.rows
                delegate: Item {
                    id: row
                    required property var modelData
                    required property int index
                    readonly property bool focused: sp.zone === "rows" && sp.index === index
                    readonly property bool lit: focused && sp._top
                    readonly property bool first: index === 0
                    readonly property bool last: index === sp.rows.length - 1
                    width: list.width
                    // a row that only matters with another setting on (gamescope) fades its content while that is off;
                    // it stays editable, the value is kept for later
                    readonly property bool live: !modelData.needs || TvState[modelData.needs] === true
                    // a key row opens into its field (the editor under the head)
                    readonly property bool open: sp.editing !== "" && sp.editing === modelData.key
                    SpringValue { id: ed; target: row.open ? 1 : 0; stiffness: 520; ratio: 0.85; epsilon: 0.002 }
                    height: sp.rowH + sp.editH * ed.value

                    SpringValue { id: rc; target: row.lit ? 1 : 0; stiffness: 800; ratio: 0.8; epsilon: 0.002 }
                    readonly property real _in: Motion.shapeExtraSmall + (Motion.shapeLarge - Motion.shapeExtraSmall) * rc.value
                    readonly property color _bg: lit ? TvState.accentContainer : Colors.surface_container_high
                    readonly property color _fg: lit ? TvState.textOnAccentContainer : Colors.on_surface
                    readonly property color _fg2: lit ? Qt.alpha(_fg, 0.8) : Colors.on_surface_variant

                    Rectangle {
                        anchors.fill: parent
                        topLeftRadius: row.first ? Motion.shapeLarge : row._in
                        topRightRadius: row.first ? Motion.shapeLarge : row._in
                        bottomLeftRadius: row.last ? Motion.shapeLarge : row._in
                        bottomRightRadius: row.last ? Motion.shapeLarge : row._in
                        color: row._bg
                        Behavior on color { ColorFade {} }
                        StateLayer {
                            tint: row._fg
                            focused: row.lit
                            hovered: rowHover.hovered && !row.lit
                        }
                    }
                    Item {
                        id: head
                        width: row.width
                        height: sp.rowH
                        Icon {
                            x: 28
                            anchors.verticalCenter: parent.verticalCenter
                            name: row.modelData.icon
                            opacity: row.live ? 1 : 0.38
                            Behavior on opacity { Fade {} }
                            size: 28
                            color: row._fg
                            Behavior on color { ColorFade {} }
                        }
                        Column {
                            x: 80
                            opacity: row.live ? 1 : 0.38
                            Behavior on opacity { Fade {} }
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x - (row.modelData.kind === "test" ? 420 : 300)
                            spacing: 2
                            StyledText {
                                width: parent.width
                                role: "titleLarge"
                                emphasized: row.lit
                                color: row._fg
                                elide: Text.ElideRight
                                text: row.modelData.title
                                Behavior on color { ColorFade {} }
                            }
                            StyledText {
                                width: parent.width
                                role: "bodyLarge"
                                color: row._fg2
                                elide: Text.ElideRight
                                text: sp.subOf(row.modelData)
                                Behavior on color { ColorFade {} }
                            }
                        }

                        // a switch row: the M3 switch, at TV size
                        Switch {
                            visible: row.modelData.kind === "switch"
                            anchors.right: parent.right
                            anchors.rightMargin: 32
                            anchors.verticalCenter: parent.verticalCenter
                            scale: 1.25
                            transformOrigin: Item.Right
                            checked: row.modelData.kind === "switch" && TvState[row.modelData.key] === true
                            onToggled: {
                                sp.zone = "rows";
                                sp.index = row.index;
                                sp.step(row.modelData, 1, true);
                            }
                        }

                        // a choice row: ‹ value › — the chevrons dim at the ends, the value cross-fades
                        Rectangle {
                            id: stepper
                            opacity: row.live ? 1 : 0.38
                            Behavior on opacity { Fade {} }
                            visible: row.modelData.kind === "choice"
                            anchors.right: parent.right
                            anchors.rightMargin: 24
                            anchors.verticalCenter: parent.verticalCenter
                            width: 260
                            height: 56
                            radius: height / 2
                            color: row.lit ? Qt.alpha(TvState.textOnAccentContainer, 0.12) : Colors.surface_container_highest
                            Behavior on color { ColorFade {} }
                            readonly property int at: visible ? sp.choiceIndex(row.modelData) : 0
                            readonly property int count: visible ? row.modelData.choices.length : 0

                            Repeater {
                                model: [-1, 1]
                                delegate: Item {
                                    id: chev
                                    required property int modelData
                                    readonly property bool can: chev.modelData < 0 ? stepper.at > 0 : stepper.at < stepper.count - 1
                                    x: modelData < 0 ? 4 : stepper.width - width - 4
                                    width: 48
                                    height: 48
                                    anchors.verticalCenter: parent.verticalCenter
                                    opacity: can ? 1 : 0.32
                                    Behavior on opacity { Fade {} }
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: height / 2
                                        color: "transparent"
                                        StateLayer {
                                            tint: row._fg
                                            hovered: chevHover.hovered && chev.can
                                            pressed: chevTap.pressed && chev.can
                                        }
                                    }
                                    Icon {
                                        anchors.centerIn: parent
                                        name: chev.modelData < 0 ? "chevron_left" : "chevron_right"
                                        size: 28
                                        color: row._fg
                                        Behavior on color { ColorFade {} }
                                    }
                                    HoverHandler { id: chevHover; cursorShape: chev.can ? Qt.PointingHandCursor : Qt.ArrowCursor }
                                    TapHandler {
                                        id: chevTap
                                        gesturePolicy: TapHandler.WithinBounds
                                        onTapped: {
                                            sp.zone = "rows";
                                            sp.index = row.index;
                                            sp.step(row.modelData, chev.modelData, false);
                                        }
                                    }
                                }
                            }
                            SwapText {
                                anchors.centerIn: parent
                                role: "titleMedium"
                                emphasized: true
                                color: row._fg
                                value: stepper.visible ? row.modelData.choices[stepper.at].label : ""
                                Behavior on color { ColorFade {} }
                            }
                            // the wheel over the stepper steps the value (elsewhere it moves the rows, via TvStage)
                            WheelHandler {
                                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                                property real acc: 0
                                onWheel: event => {
                                    sp.zone = "rows";
                                    sp.index = row.index;
                                    acc += event.angleDelta.y;
                                    while (Math.abs(acc) >= 120) {
                                        sp.step(row.modelData, acc < 0 ? 1 : -1, false);
                                        acc -= 120 * Math.sign(acc);
                                    }
                                }
                            }
                        }

                        // a key / Test row: its status pill(s); the delegates stay, so a change cross-fades and the width springs
                        // (content pinned to the left pad, clipped)
                        Row {
                            anchors.right: parent.right
                            anchors.rightMargin: 24
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8
                            Repeater {
                                model: row.modelData.kind === "key" ? 1 : row.modelData.kind === "test" ? 2 : 0
                                delegate: Rectangle {
                                    id: st
                                    required property int index
                                    readonly property var s: sp.statusOf(row.modelData)[index] || ({ icon: "remove", label: "", tone: "none" })
                                    readonly property color fg: s.tone === "good" ? TvState.onAccent : s.tone === "bad" ? Colors.on_error : row._fg
                                    SpringValue { id: stw; target: stRow.implicitWidth + 2 * 18; stiffness: 600; ratio: 0.85; epsilon: 0.3 }
                                    width: stw.value
                                    height: 44
                                    radius: height / 2
                                    clip: true
                                    color: s.tone === "good" ? TvState.accent : s.tone === "bad" ? Colors.error
                                        : row.lit ? Qt.alpha(TvState.textOnAccentContainer, 0.12) : Colors.surface_container_highest
                                    Behavior on color { ColorFade {} }
                                    Row {
                                        id: stRow
                                        x: 18
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 8
                                        Icon {
                                            anchors.verticalCenter: parent.verticalCenter
                                            name: st.s.icon
                                            filled: st.s.tone !== "none"
                                            size: 22
                                            color: st.fg
                                            Behavior on color { ColorFade {} }
                                        }
                                        SwapText {
                                            anchors.verticalCenter: parent.verticalCenter
                                            role: "labelLarge"
                                            emphasized: true
                                            color: st.fg
                                            value: st.s.label
                                            Behavior on color { ColorFade {} }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    // a folder or action row: a chevron (browse/remote rows open another view; a root row's turns as its pills open)
                    Icon {
                        visible: row.modelData.kind === "root" || row.modelData.kind === "browse" || row.modelData.kind === "remote"
                        x: row.width - 28 - width
                        y: (sp.rowH - height) / 2
                        name: row.modelData.kind === "root" ? "expand_more" : "chevron_right"
                        rotation: row.modelData.kind === "root" ? 180 * ed.value : 0
                        size: 28
                        color: row.lit ? row._fg : Colors.on_surface_variant
                        Behavior on color { ColorFade {} }
                    }
                    // an open root row: Browse, Make first, Remove
                    Item {
                        id: rootEditor
                        y: sp.rowH
                        width: row.width
                        height: sp.editH * ed.value
                        clip: true
                        visible: row.modelData.kind === "root" && ed.value > 0.01
                        opacity: ed.value
                        readonly property bool keysHere: row.open && sp._top
                        Row {
                            x: 80
                            y: 4
                            spacing: 16
                            Repeater {
                                model: row.modelData.kind === "root" ? 3 : 0
                                delegate: TvPill {
                                    required property int index
                                    text: index === 0 ? "Browse" : index === 1 ? "Make first" : "Remove"
                                    icon: index === 0 ? "folder_open" : index === 1 ? "vertical_align_top" : "folder_off"
                                    filled: false
                                    danger: index === 2
                                    off: index === 1 && row.modelData.first
                                    focused: rootEditor.keysHere && sp.editBtn === index
                                    pressed: focused && TvState.pressing
                                    onHovered: sp.hoverBtn(index)
                                    onClicked: {
                                        if (off)
                                            return;
                                        sp.editBtn = index;
                                        sp.rootAct(index);
                                    }
                                }
                            }
                        }
                    }
                    // the open key row: the masked field (typing goes to the page's hidden input) and its pills
                    Item {
                        id: editor
                        y: sp.rowH
                        width: row.width
                        height: sp.editH * ed.value
                        clip: true
                        visible: row.modelData.kind === "key" && ed.value > 0.01
                        opacity: ed.value
                        readonly property bool keysHere: row.open && sp._top

                        PasswordPill {
                            id: field
                            x: 80
                            y: 8
                            width: parent.width - x - 24 - pills.width - 24
                            height: 64
                            text: row.open ? input.text : ""
                            reveal: sp.reveal
                            busy: sp.saving
                            placeholder: TvGames.keys[row.modelData.key] ? "Type a new key to replace it" : "Type or paste the key"
                            StateLayer {
                                tint: Colors.on_surface
                                focused: editor.keysHere && sp.editZone === "field"
                                hovered: fieldHover.hovered
                            }
                            HoverHandler { id: fieldHover; cursorShape: Qt.IBeamCursor }
                            TapHandler {
                                gesturePolicy: TapHandler.WithinBounds
                                onTapped: sp.focusField()
                            }
                        }
                        Row {
                            id: pills
                            anchors.right: parent.right
                            anchors.rightMargin: 36
                            y: field.y + (field.height - 56) / 2
                            spacing: 24
                            Repeater {
                                model: 3
                                delegate: TvPill {
                                    required property int index
                                    readonly property bool remove: index === 2 && input.text.trim() === "" && !!TvGames.keys[row.modelData.key]
                                    text: index === 0 ? (sp.reveal ? "Hide" : "Show") : index === 1 ? "Paste" : remove ? "Remove" : "Save"
                                    icon: index === 0 ? (sp.reveal ? "visibility_off" : "visibility") : index === 1 ? "content_paste" : remove ? "delete" : "check"
                                    filled: index === 2
                                    off: index === 2 && sp.saving
                                    focused: editor.keysHere && sp.editZone === "buttons" && sp.editBtn === index
                                    pressed: focused && TvState.pressing
                                    onHovered: sp.hoverBtn(index)
                                    onClicked: {
                                        sp.editZone = "buttons";
                                        sp.editBtn = index;
                                        sp.editAct(index);
                                    }
                                }
                            }
                        }
                    }

                    HoverHandler {
                        id: rowHover
                        cursorShape: Qt.PointingHandCursor
                        onPointChanged: if (hovered) sp.pointRow(row.index, false)
                    }
                    // (a tap on the stepper is the chevrons'; pointer handlers don't stop at the child)
                    TapHandler {
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: ev => {
                            // the open editor's taps are its own
                            if (ev.position.y > sp.rowH)
                                return;
                            const p = stepper.mapFromItem(row, ev.position);
                            if (stepper.visible && stepper.contains(p))
                                return;
                            sp.pointRow(row.index, true);
                        }
                    }
                }
            }
        }
    }
}
