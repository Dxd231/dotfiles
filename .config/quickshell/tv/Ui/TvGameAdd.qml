import QtQuick
import Quickshell
import qs
import qs.Components
import qs.Services

// TV's Add game page (TvState page kind "gameAdd"; IPC `tv games add <path>`). Step 1: the folder browser.
// The path is a connected group of segments from the games root down (the current one filled; a click goes there),
// "Use this folder" sits at its right, and the folders below are one connected group of rows (folders only; a game
// folder, one holding an exe, carries a Game chip). OK / click on a game folder picks it, on any other folder opens it;
// Right opens a game folder too. Up from the first row reaches the Use pill, then the path. Back / right click goes
// up one folder (the one you came from keeps the focus); at the root it leaves the page. The rows scroll on
// keys and clicks only, never on hover. Its own navigator (TvState.pageNav): move(dir), ok(), back().
// From Settings (page.forRoot "root" | "prefix") it picks a folder instead: the whole disk from "/", no Game chips,
// OK on a row only opens it, and "Use this folder" stores the folder (TvState.useFolder) and goes back to Settings.
// Step 2 (picking a game folder; skipped when detect finds one clear exe): the path turns into a step pill
// (Folder › Program › Match, a click on Folder goes back), "Add game" takes Use's place, and the rows slide in: a Title
// row (OK opens it into an unmasked PasswordPill field: Enter / Keep keeps, Esc / Back cancels, Up / Down keep and
// move) and the exes as one connected group (the exe's own icon, name, subfolder, Best match + Windows / Linux chips,
// a radio). OK on an exe chooses it and moves to Add game. Add matches the title: an auto match (Touhou table, the one
// exact title) adds it with that info straight away, else step 3 opens. Back returns to the folder. A loading
// indicator sits left of the pill while it looks / adds.
// Step 3 (Match): a Search row (the same inline field; Enter searches again with what was typed) and one row of 2:3
// cover cards (VNDB / IGDB / Touhou: title, year and a source chip under each, a radio on the chosen one) ending in a
// No match card (adds under the title, info later via Refresh info). The first card starts chosen; OK on a card
// chooses it and moves to Add game. Left / Right walk the row (it scrolls on keys and clicks only). While it searches
// the loading indicator sits in the row's place, then the cards come in from the right. Back returns to Program.
Item {
    id: ga

    property var page: null
    // where the keys go back to when the title field lets go of them
    property Item stage: null
    readonly property bool _top: !!page && TvState.page === page

    Binding {
        target: TvState
        property: "pageNav"
        value: ga
        when: ga._top
    }

    // ---- data ----
    // "" = add a game; "root" / "prefix" = pick a folder for Settings
    readonly property string mode: !page || !page.forRoot ? "" : page.forRoot === "prefix" ? "prefix" : "root"
    readonly property var entries: (TvGames.browse.entries || []).filter(e => e.dir)
    readonly property string path: TvGames.browse.path || ""
    // the games root this folder is under (the longest match), else "/"
    readonly property string root: {
        let best = "/";
        if (mode !== "")
            return best;
        for (const r of TvState.gameRoots) {
            const rr = r.replace(/\/+$/, "");
            if ((path === rr || path.startsWith(rr + "/")) && rr.length > best.length)
                best = rr;
        }
        return best;
    }
    // [{name, path}] from the root down; the root shows its last segment
    readonly property var crumbs: {
        if (!path)
            return [];
        const out = [{ name: root === "/" ? "/" : root.split("/").pop(), path: root }];
        const rest = path.slice(root.length).split("/").filter(s => s);
        let p = root === "/" ? "" : root;
        for (const s of rest) {
            p += "/" + s;
            out.push({ name: s, path: p });
        }
        return out;
    }

    property string zone: "rows"      // crumbs | use | rows
    property int index: 0
    property int crumbIndex: 0
    property bool picking: false
    readonly property int rowH: 88

    // where to put the focus when a listing lands: the folder we came up from, else the first
    property string _focusPath: ""
    property int _dir: 1             // 1 deeper, -1 up (the slide's side)

    // ---- step 2: the program to run + the title ----
    property string step: "browse"   // browse | program | match
    property var found: null         // TvGames.detect's reply
    property string title: ""
    property int chosen: 0           // the exe that gets added
    property string pzone: "rows"    // add | rows (row 0 = the title, 1.. = the exes)
    property int pindex: 1
    // the open inline field: "title" (step 2) | "search" (step 3); both type into titleInput
    property string field: ""
    readonly property bool editingTitle: field === "title"
    readonly property bool editingSearch: field === "search"
    property bool adding: false
    readonly property var exes: found ? found.exes : []
    readonly property int exeH: 104
    // the exes' group starts under the title row and the group's label
    readonly property int exesTop: rowH + 72

    // ---- step 3: which game it is (TvGames.candidates + a No match card at the end) ----
    property string mzone: "cards"   // add | search | cards
    property int mindex: 0
    property int mchosen: 0          // candidates.length = No match
    property string query: ""
    readonly property var cands: TvGames.candidates || []
    readonly property int coverW: TvMetrics.card("cover").w
    readonly property int coverH: TvMetrics.card("cover").h
    readonly property int coverStep: coverW + TvMetrics.cardGap
    readonly property var sourceNames: ({ vndb: "VNDB", igdb: "IGDB", touhou: "Touhou" })
    Connections {
        target: TvGames
        function onBrowseChanged() {
            if (TvGames.browse.loading)
                return;
            const i = ga.entries.findIndex(e => e.path === ga._focusPath);
            ga.index = Math.max(0, i);
            ga._focusPath = "";
            ga.crumbIndex = Math.max(0, ga.crumbs.length - 1);
            if (ga.entries.length === 0 && ga.zone === "rows")
                ga.zone = "use";
            scroll.jump(0);
            ga._reveal();
            swap.jump(0);
            swap.target = 1;
        }
    }

    onPageChanged: {
        if (!page)
            return;
        zone = "rows";
        index = 0;
        picking = false;
        closeTitle(false);
        step = "browse";
        mzone = "cards";
        found = null;
        adding = false;
        _focusPath = page.focusPath || "";
        arrive.jump(0);
        arrive.target = 1;
    }

    function go(p, dir) {
        if (!p || p === path)
            return;
        _dir = dir;
        TvGames.open(p);
    }
    function openEntry(e) {
        go(e.path, 1);
        TvState.playCue("select");
    }
    // a game folder: one clear exe adds it straight away, else step 2 asks which program to run
    function pick(p) {
        if (picking || adding)
            return;
        picking = true;
        TvState.playCue("select");
        TvGames.detect(p, (ok, d) => {
            ga.picking = false;
            if (!ok || !ga._top)
                return;
            if (d.installer) {
                TvState.say("Only an installer here: install the game first", "install_desktop");
            } else if (!d.exes.length) {
                TvState.say("No game in this folder", "folder_off");
            } else {
                ga.found = d;
                ga.title = d.title;
                ga.chosen = 0;
                if (d.clear)
                    ga.addGame();
                else
                    ga.openProgram();
            }
        });
    }
    function openProgram() {
        step = "program";
        pzone = "rows";
        pindex = 1;
        _dir = 1;
        pscroll.jump(0);
        swap.jump(0);
        swap.target = 1;
    }
    function closeProgram() {
        closeTitle(false);
        step = "browse";
        _dir = -1;
        swap.jump(0);
        swap.target = 1;
        TvState.playCue("back");
    }
    // the title is matched first: an auto match (Touhou table, the one exact title) adds it with that info, else
    // step 3 shows the candidates
    function addGame() {
        const e = exes[chosen];
        if (adding || !e)
            return;
        adding = true;
        const t = title.trim() || found.title;
        query = t;
        TvGames.match(t, e.path, (ok, m) => {
            if (!ga._top) {
                ga.adding = false;
                return;
            }
            if (ok && m.auto) {
                ga._add(m.auto);
            } else {
                ga.adding = false;
                ga.openMatch();
            }
        });
    }
    function _add(m) {
        const e = exes[chosen];
        adding = true;
        TvGames.add(found.dir, e.path, e.kind, title.trim() || found.title, m, (added, d) => {
            ga.adding = false;
            if (added)
                TvState.finishGameAdd(d.game, d.warning);
        });
    }
    function addMatched() {
        if (adding || TvGames.matching)
            return;
        TvState.playCue("select");
        _add(cands[mchosen] || null);
    }
    function openMatch() {
        closeTitle(false);
        step = "match";
        mzone = "cards";
        mindex = 0;
        mchosen = 0;
        _dir = 1;
        mscroll.jump(0);
        swap.jump(0);
        swap.target = 1;
        cardsIn.jump(0);
        cardsIn.target = 1;
    }
    function closeMatch() {
        closeTitle(false);
        step = "program";
        pzone = "add";
        _dir = -1;
        swap.jump(0);
        swap.target = 1;
        TvState.playCue("back");
    }
    // search again with what was typed (the title stays as it is)
    function search(q) {
        query = q;
        mindex = 0;
        mchosen = 0;
        mscroll.target = 0;
        TvGames.match(q, exes[chosen] ? exes[chosen].path : "", () => {
            cardsIn.jump(0);
            cardsIn.target = 1;
        });
    }
    function openTitle() {
        _openField("title", title);
    }
    function openSearch() {
        _openField("search", query);
    }
    function _openField(f, t) {
        titleInput.text = t;
        titleInput.cursorPosition = t.length;
        field = f;
        titleInput.forceActiveFocus();
        TvState.playCue("select");
    }
    // keep = take what was typed (an empty field keeps the old title); the search field searches with it
    function closeTitle(keep) {
        if (!field)
            return;
        const t = titleInput.text.trim(), f = field;
        field = "";
        if (titleInput.activeFocus && stage)
            stage.forceActiveFocus();
        if (!keep || !t)
            return;
        if (f === "title")
            title = t;
        else if (t !== query || !TvGames.matching)
            search(t);
    }

    // ---- navigation ----
    function move(dir) {
        if (step === "program") {
            _moveProgram(dir);
            return;
        }
        if (step === "match") {
            _moveMatch(dir);
            return;
        }
        if (zone === "rows") {
            if (dir === "up" || dir === "down") {
                if (dir === "up" && index === 0) {
                    zone = "use";
                    TvState.playCue("move");
                    return;
                }
                const i = Math.max(0, Math.min(entries.length - 1, index + (dir === "down" ? 1 : -1)));
                if (i !== index) {
                    index = i;
                    _reveal();
                    TvState.playCue("move");
                }
            } else if (dir === "right" && entries[index]) {
                openEntry(entries[index]);
            }
            return;
        }
        if (zone === "use") {
            if (dir === "down" && entries.length) {
                zone = "rows";
                TvState.playCue("move");
            } else if (dir === "up" || dir === "left") {
                zone = "crumbs";
                crumbIndex = crumbs.length - 1;
                TvState.playCue("move");
            }
            return;
        }
        // crumbs
        if (dir === "left" || dir === "right") {
            const i = crumbIndex + (dir === "right" ? 1 : -1);
            if (i >= crumbs.length) {
                zone = "use";
                TvState.playCue("move");
            } else if (i >= 0) {
                crumbIndex = i;
                TvState.playCue("move");
            }
        } else if (dir === "down") {
            zone = entries.length ? "rows" : "use";
            TvState.playCue("move");
        }
    }
    function _moveProgram(dir) {
        if (adding)
            return;
        if (pzone === "add") {
            if (dir === "down") {
                pzone = "rows";
                _revealP();
                TvState.playCue("move");
            }
            return;
        }
        if (dir !== "up" && dir !== "down")
            return;
        if (dir === "up" && pindex === 0) {
            pzone = "add";
            TvState.playCue("move");
            return;
        }
        const i = Math.max(0, Math.min(exes.length, pindex + (dir === "down" ? 1 : -1)));
        if (i !== pindex) {
            pindex = i;
            _revealP();
            TvState.playCue("move");
        }
    }
    function _moveMatch(dir) {
        if (adding)
            return;
        const was = mzone + mindex;
        if (dir === "up")
            mzone = mzone === "cards" ? "search" : "add";
        else if (dir === "down")
            mzone = mzone === "add" ? "search" : "cards";
        else if (mzone === "cards")
            mindex = Math.max(0, Math.min(cands.length, mindex + (dir === "right" ? 1 : -1)));
        if (mzone + mindex !== was) {
            _revealM();
            TvState.playCue("move");
        }
    }
    function ok() {
        if (step === "match") {
            if (adding)
                return;
            if (mzone === "add") {
                addMatched();
            } else if (mzone === "search") {
                openSearch();
            } else if (!TvGames.matching) {
                mchosen = mindex;
                mzone = "add";
                TvState.playCue("select");
            }
            return;
        }
        if (step === "program") {
            if (adding)
                return;
            if (pzone === "add") {
                TvState.playCue("select");
                addGame();
            } else if (pindex === 0) {
                openTitle();
            } else {
                chosen = pindex - 1;
                pzone = "add";
                TvState.playCue("select");
            }
            return;
        }
        if (adding)
            return;
        if (zone === "use") {
            if (mode !== "") {
                if (path && path !== "/") {
                    TvState.playCue("select");
                    TvState.useFolder(mode, path);
                }
            } else {
                pick(path);
            }
        } else if (zone === "crumbs") {
            const c = crumbs[crumbIndex];
            if (c && c.path !== path) {
                _focusPath = crumbs[crumbIndex + 1] ? crumbs[crumbIndex + 1].path : "";
                go(c.path, -1);
                TvState.playCue("select");
            }
        } else {
            const e = entries[index];
            if (!e)
                return;
            if (e.game && mode === "")
                pick(e.path);
            else
                openEntry(e);
        }
    }
    // true = handled here (up one folder); false lets TvState pop the page
    function back() {
        if (field) {
            closeTitle(false);
            TvState.playCue("back");
            return true;
        }
        if (step === "match") {
            if (!adding)
                closeMatch();
            return true;
        }
        if (step === "program") {
            if (!adding)
                closeProgram();
            return true;
        }
        if (!path || path === root || !TvGames.browse.parent)
            return false;
        _focusPath = path;
        go(TvGames.browse.parent, -1);
        zone = "rows";
        TvState.playCue("back");
        return true;
    }
    // the pointer: hover focuses a row (after a real move), a click focuses + acts
    function pointRow(i, press) {
        if (!_top || !press && !TvState.pointerLive())
            return;
        zone = "rows";
        index = i;
        if (press) {
            _reveal();
            ok();
        }
    }
    function pointCrumb(i, press) {
        if (!_top || !press && !TvState.pointerLive())
            return;
        zone = "crumbs";
        crumbIndex = i;
        if (press)
            ok();
    }
    function pointUse(press) {
        if (!_top || !press && !TvState.pointerLive())
            return;
        zone = "use";
        if (press)
            ok();
    }

    // step 2: hover focuses (never out of the open title field), a click focuses + acts and keeps a typed title
    function pointP(i, press) {
        if (!_top || adding || !press && !TvState.pointerLive())
            return;
        if (editingTitle) {
            if (!press || i === 0)
                return;
            closeTitle(true);
        }
        pzone = "rows";
        pindex = i;
        if (press) {
            _revealP();
            ok();
        }
    }
    function pointAdd(press) {
        if (!_top || !press && (field || !TvState.pointerLive()))
            return;
        closeTitle(true);
        if (step === "match")
            mzone = "add";
        else
            pzone = "add";
        if (press)
            ok();
    }
    // step 3: the search row (0) and the cards (1..); hover never leaves an open field
    function pointM(zone, i, press) {
        if (!_top || adding || !press && (field || !TvState.pointerLive()))
            return;
        if (field) {
            if (zone === "search")
                return;
            closeTitle(true);
        }
        mzone = zone;
        if (zone === "cards")
            mindex = i;
        if (press) {
            _revealM();
            ok();
        }
    }

    // ---- scrolling (keys and clicks only) ----
    function _revealP() {
        const top = pindex === 0 ? 0 : exesTop + (pindex - 1) * (exeH + TvMetrics.listGap);
        const h = pindex === 0 ? rowH : exeH, view = plist.height - 48;
        let s = pindex <= 1 ? 0 : pscroll.target;
        if (top - s < 0)
            s = top;
        if (top + h - s > view)
            s = top + h - view;
        pscroll.target = Math.max(0, s);
    }
    SpringValue { id: pscroll; value: 0; target: 0; stiffness: 420; ratio: 0.9; epsilon: 0.3 }
    // the card row scrolls so the focused card (grown 1.1) stays whole
    function _revealM() {
        if (mzone !== "cards")
            return;
        const left = mindex * coverStep, view = cardView.width - 32;
        let s = mscroll.target;
        if (left - s < 16)
            s = left - 16;
        if (left + coverW + 16 - s > view)
            s = left + coverW + 16 - view;
        mscroll.target = Math.max(0, s);
    }
    SpringValue { id: mscroll; value: 0; target: 0; stiffness: 420; ratio: 0.9; epsilon: 0.3 }
    // the cards' arrival (0 → 1 after each search): each one comes in a little later from the right
    SpringValue { id: cardsIn; value: 1; target: 1; stiffness: 260; ratio: 0.85; epsilon: 0.002 }
    SpringValue { id: stepT; target: ga.step !== "browse" ? 1 : 0; stiffness: 420; ratio: 0.85; epsilon: 0.002 }

    // the title field's typing: one hidden input, drawn by the title row's PasswordPill
    TextInput {
        id: titleInput
        width: 1
        height: 1
        opacity: 0
        onAccepted: {
            ga.closeTitle(true);
            TvState.playCue("select");
        }
        Keys.onPressed: event => {
            switch (event.key) {
            case Qt.Key_Escape:
                ga.closeTitle(false);
                TvState.playCue("back");
                break;
            case Qt.Key_Down:
            case Qt.Key_Up:
                ga.closeTitle(true);
                ga.move(event.key === Qt.Key_Down ? "down" : "up");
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

    function _reveal() {
        const top = index * (rowH + TvMetrics.listGap), view = list.height - 48;
        let s = scroll.target;
        if (top - s < 0)
            s = top;
        if (top + rowH - s > view)
            s = top + rowH - view;
        scroll.target = Math.max(0, s);
    }
    SpringValue { id: scroll; value: 0; target: 0; stiffness: 420; ratio: 0.9; epsilon: 0.3 }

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
        emphasized: true
        color: Colors.on_surface
        text: ga.mode === "prefix" ? "Wine prefixes folder" : ga.mode === "root" ? "Add a games folder" : "Add game"
    }

    // the path: one connected group, the current folder filled; Use this folder at its right
    Item {
        id: bar
        x: TvMetrics.safeX
        y: 224
        // as wide as the rows, so Use this folder ends where they do
        width: list.width
        height: 64
        opacity: arrive.value
        transform: Translate { x: -24 * (1 - arrive.value) }

        // 16 px of room on both sides inside the clip, for the focused segment's growth
        Flickable {
            id: crumbView
            opacity: 1 - stepT.value
            visible: opacity > 0.01
            x: -16
            width: Math.min(crumbRow.width + 32, parent.width - useP.width - 32)
            height: parent.height
            contentWidth: crumbRow.width + 32
            interactive: false
            clip: true
            // the end of the path stays in view
            SpringValue { id: crumbX; target: Math.max(0, crumbRow.width + 32 - crumbView.width); stiffness: 420; ratio: 0.9; epsilon: 0.3 }
            contentX: crumbX.value

            Row {
                id: crumbRow
                x: 16
                height: parent.height
                spacing: 2
                Repeater {
                    model: ga.crumbs
                    delegate: Item {
                        id: crumb
                        required property var modelData
                        required property int index
                        readonly property bool current: index === ga.crumbs.length - 1
                        readonly property bool lit: ga.zone === "crumbs" && ga.crumbIndex === index && ga._top && ga.step === "browse"
                        readonly property bool first: index === 0
                        readonly property bool last: current
                        // focused = the accent (and grows, like a pill); the current folder tonal; the rest neutral
                        readonly property color _fg: lit ? TvState.onAccent : current ? TvState.onTonal : Colors.on_surface_variant
                        width: label.implicitWidth + (first ? 76 : 48)
                        height: 56
                        y: 4
                        SpringValue { id: cr; target: crumb.lit ? 1 : 0; stiffness: 800; ratio: 0.8; epsilon: 0.002 }
                        SpringValue { id: cgrow; target: crumb.lit ? (TvState.pressing ? 1.02 : 1.06) : 1; stiffness: 800; ratio: 0.6; epsilon: 0.0005 }
                        readonly property real _in: Motion.shapeSmall + (height / 2 - Motion.shapeSmall) * cr.value
                        z: lit ? 1 : 0
                        scale: cgrow.value
                        Rectangle {
                            anchors.fill: parent
                            topLeftRadius: crumb.first ? height / 2 : crumb._in
                            bottomLeftRadius: crumb.first ? height / 2 : crumb._in
                            topRightRadius: crumb.last ? height / 2 : crumb._in
                            bottomRightRadius: crumb.last ? height / 2 : crumb._in
                            color: crumb.lit ? TvState.accent : crumb.current ? TvState.tonal : Colors.surface_container_high
                            Behavior on color { ColorFade {} }
                            StateLayer {
                                tint: crumb._fg
                                focused: crumb.lit
                                hovered: crumbHover.hovered && !crumb.lit
                            }
                        }
                        Icon {
                            visible: crumb.first
                            x: 24
                            anchors.verticalCenter: parent.verticalCenter
                            name: "hard_drive"
                            size: 24
                            color: crumb._fg
                            Behavior on color { ColorFade {} }
                        }
                        StyledText {
                            id: label
                            x: crumb.first ? 56 : 24
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleMedium"
                            emphasized: crumb.current || crumb.lit
                            color: crumb._fg
                            text: crumb.modelData.name
                            Behavior on color { ColorFade {} }
                        }
                        HoverHandler {
                            id: crumbHover
                            cursorShape: Qt.PointingHandCursor
                            onPointChanged: if (hovered) ga.pointCrumb(crumb.index, false)
                        }
                        TapHandler {
                            gesturePolicy: TapHandler.WithinBounds
                            onTapped: ga.pointCrumb(crumb.index, true)
                        }
                    }
                }
            }
        }

        // Use this folder (step 1) / Add game (step 2) trade places; TvPill's own opacity dims an off pill
        Item {
            id: usePill
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: useP.width
            height: useP.height
            opacity: 1 - stepT.value
            visible: opacity > 0.01
            transform: Translate { x: -24 * stepT.value }
            TvPill {
                id: useP
                text: ga.adding ? "Adding…" : ga.picking ? "Looking…" : "Use this folder"
                icon: "check"
                filled: false
                accentFocus: true
                off: ga.picking || ga.adding || !ga.path || ga.mode !== "" && ga.path === "/"
                focused: ga.zone === "use" && ga._top && ga.step === "browse"
                pressed: focused && TvState.pressing
                onHovered: ga.pointUse(false)
                onClicked: ga.pointUse(true)
            }
        }

        // steps 2-3: where we are (done ones carry a check, a click goes back to one)
        Row {
            id: steps
            x: 0
            height: parent.height
            spacing: 2
            opacity: stepT.value
            visible: opacity > 0.01
            transform: Translate { x: 24 * (1 - stepT.value) }
            Repeater {
                model: ["Folder", "Program", "Match"]
                delegate: Item {
                    id: seg
                    required property string modelData
                    required property int index
                    readonly property int at: ga.step === "match" ? 2 : 1
                    readonly property bool done: index < at
                    readonly property bool now: index === at
                    readonly property color _fg: now ? TvState.onTonal : done ? Colors.on_surface : Colors.on_surface_variant
                    width: segLabel.implicitWidth + (done ? 92 : 56)
                    height: 56
                    y: 4
                    opacity: index > at ? 0.6 : 1
                    Behavior on opacity { Fade {} }
                    Rectangle {
                        anchors.fill: parent
                        topLeftRadius: seg.index === 0 ? height / 2 : Motion.shapeSmall
                        bottomLeftRadius: seg.index === 0 ? height / 2 : Motion.shapeSmall
                        topRightRadius: seg.index === 2 ? height / 2 : Motion.shapeSmall
                        bottomRightRadius: seg.index === 2 ? height / 2 : Motion.shapeSmall
                        color: seg.now ? TvState.tonal : Colors.surface_container_high
                        Behavior on color { ColorFade {} }
                        StateLayer {
                            visible: seg.done
                            tint: seg._fg
                            hovered: segHover.hovered
                        }
                    }
                    Icon {
                        visible: seg.done
                        opacity: seg.done ? 1 : 0
                        Behavior on opacity { Fade {} }
                        x: 28
                        anchors.verticalCenter: parent.verticalCenter
                        name: "check"
                        size: 24
                        color: seg._fg
                    }
                    StyledText {
                        id: segLabel
                        x: seg.done ? 64 : 28
                        anchors.verticalCenter: parent.verticalCenter
                        role: "titleMedium"
                        emphasized: seg.now
                        color: seg._fg
                        text: seg.modelData
                        Behavior on color { ColorFade {} }
                    }
                    HoverHandler {
                        id: segHover
                        enabled: seg.done
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        enabled: seg.done
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: {
                            if (!ga._top || ga.adding)
                                return;
                            if (seg.index === 1)
                                ga.closeMatch();
                            else
                                ga.closeProgram();
                        }
                    }
                }
            }
        }

        // adding (matching + fetching the info takes a few seconds)
        // (step 1 too: one clear exe adds straight from the folder)
        LoadingIndicator {
            x: (ga.step !== "browse" ? addWrap.x : usePill.x) - width - 24
            anchors.verticalCenter: parent.verticalCenter
            color: TvState.accent
            visible: ga.adding || ga.picking
            running: visible
        }
        Item {
            id: addWrap
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: addP.width
            height: addP.height
            opacity: stepT.value
            visible: opacity > 0.01
            transform: Translate { x: 24 * (1 - stepT.value) }
            TvPill {
                id: addP
                text: ga.adding ? (TvGames.matching ? "Looking…" : "Adding…") : "Add game"
                icon: "add"
                off: ga.adding || ga.step === "match" && TvGames.matching
                focused: ga._top && !ga.field && (ga.step === "program" ? ga.pzone === "add" : ga.step === "match" && ga.mzone === "add")
                pressed: focused && TvState.pressing
                onHovered: ga.pointAdd(false)
                onClicked: ga.pointAdd(true)
            }
        }
    }

    // the folders: one connected group; a folder change slides the new rows in from its side
    Item {
        id: list
        x: TvMetrics.safeX
        y: 320
        width: Math.min(1280, parent.width - 2 * TvMetrics.safeX)
        height: parent.height - y
        clip: true
        visible: ga.step === "browse"
        opacity: arrive.value * swap.value
        transform: Translate { x: 32 * ga._dir * (1 - swap.value) + 24 * (1 - arrive.value) }

        StyledText {
            visible: !TvGames.browse.loading && ga.entries.length === 0
            width: parent.width
            role: "headlineSmall"
            emphasized: true
            color: TvGames.browse.error ? Colors.error : Colors.on_surface_variant
            wrapMode: Text.WordWrap
            text: TvGames.browse.error ? "Can't open this folder: " + TvGames.browse.error : "No folders here."
        }

        ListView {
            id: view
            anchors.fill: parent
            interactive: false
            contentY: scroll.value
            spacing: TvMetrics.listGap
            model: ga.entries
            cacheBuffer: 2 * ga.rowH
            delegate: Item {
                id: row
                required property var modelData
                required property int index
                readonly property bool lit: ga.zone === "rows" && ga.index === index && ga._top
                readonly property bool first: index === 0
                readonly property bool last: index === ga.entries.length - 1
                // folder picking (Settings) shows no Game chips
                readonly property bool game: modelData.game && ga.mode === ""
                width: view.width
                height: ga.rowH

                SpringValue { id: rc; target: row.lit ? 1 : 0; stiffness: 800; ratio: 0.8; epsilon: 0.002 }
                readonly property real _in: Motion.shapeExtraSmall + (Motion.shapeLarge - Motion.shapeExtraSmall) * rc.value
                readonly property color _bg: lit ? TvState.accentContainer : Colors.surface_container_high
                readonly property color _fg: lit ? TvState.onAccentContainer : Colors.on_surface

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
                Icon {
                    x: 28
                    anchors.verticalCenter: parent.verticalCenter
                    name: row.game ? "sports_esports" : "folder"
                    filled: row.lit
                    size: 28
                    color: row._fg
                    Behavior on color { ColorFade {} }
                }
                StyledText {
                    x: 80
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - (row.game ? 220 : 96)
                    role: "titleLarge"
                    emphasized: row.lit
                    color: row._fg
                    elide: Text.ElideRight
                    text: row.modelData.name
                    Behavior on color { ColorFade {} }
                }
                // a game folder: the Game chip (OK picks it); any folder: the chevron (Right / OK opens it)
                Rectangle {
                    visible: row.game
                    anchors.right: chev.left
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    width: chip.implicitWidth + 32
                    height: 36
                    radius: height / 2
                    color: row.lit ? TvState.accent : Colors.secondary_container
                    Behavior on color { ColorFade {} }
                    StyledText {
                        id: chip
                        anchors.centerIn: parent
                        role: "labelLarge"
                        color: row.lit ? TvState.onAccent : Colors.on_secondary_container
                        text: "Game"
                        Behavior on color { ColorFade {} }
                    }
                }
                Icon {
                    id: chev
                    anchors.right: parent.right
                    anchors.rightMargin: 28
                    anchors.verticalCenter: parent.verticalCenter
                    name: "chevron_right"
                    size: 28
                    color: row.lit ? row._fg : Colors.on_surface_variant
                    Behavior on color { ColorFade {} }
                }

                HoverHandler {
                    id: rowHover
                    cursorShape: Qt.PointingHandCursor
                    onPointChanged: if (hovered) ga.pointRow(row.index, false)
                }
                TapHandler {
                    gesturePolicy: TapHandler.WithinBounds
                    // the chevron opens even a game folder
                    onTapped: ev => {
                        if (ev.position.x > row.width - 84) {
                            ga.zone = "rows";
                            ga.index = row.index;
                            ga.openEntry(row.modelData);
                        } else {
                            ga.pointRow(row.index, true);
                        }
                    }
                }
            }
        }

        LoadingIndicator {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 96
            color: TvState.accent
            visible: TvGames.browse.loading && ga.entries.length === 0
        }
    }

    // step 2: the title row, then the exes as one connected group; slides in from the right, out to it on Back
    Item {
        id: plist
        x: TvMetrics.safeX
        y: 320
        width: list.width
        height: parent.height - y
        clip: true
        visible: ga.step === "program"
        opacity: arrive.value * swap.value
        transform: Translate { x: 32 * ga._dir * (1 - swap.value) }

        Item {
            width: parent.width
            y: -pscroll.value
            // locked while the game is being added
            opacity: ga.adding ? 0.6 : 1
            Behavior on opacity { Fade {} }

            // the title: OK / click opens it into the field (typing goes to the page's hidden input)
            Item {
                id: titleRow
                readonly property bool lit: ga.pzone === "rows" && ga.pindex === 0 && ga._top && !ga.adding
                readonly property color _fg: lit ? TvState.onAccentContainer : Colors.on_surface
                width: parent.width
                height: ga.rowH
                SpringValue { id: tc; target: titleRow.lit ? 1 : 0; stiffness: 800; ratio: 0.8; epsilon: 0.002 }
                Rectangle {
                    anchors.fill: parent
                    radius: Motion.shapeLarge + (height / 2 - Motion.shapeLarge) * tc.value
                    color: titleRow.lit ? TvState.accentContainer : Colors.surface_container_high
                    Behavior on color { ColorFade {} }
                    StateLayer {
                        tint: titleRow._fg
                        focused: titleRow.lit
                        hovered: titleHover.hovered && !titleRow.lit
                    }
                }
                Icon {
                    x: 28
                    anchors.verticalCenter: parent.verticalCenter
                    name: "title"
                    size: 28
                    color: titleRow._fg
                    Behavior on color { ColorFade {} }
                }
                Column {
                    x: 80
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - 96
                    opacity: 1 - fieldT.value
                    visible: opacity > 0.01
                    StyledText {
                        role: "labelLarge"
                        color: titleRow.lit ? titleRow._fg : Colors.on_surface_variant
                        text: "Title"
                        Behavior on color { ColorFade {} }
                    }
                    StyledText {
                        width: parent.width
                        role: "titleLarge"
                        emphasized: titleRow.lit
                        color: titleRow._fg
                        elide: Text.ElideRight
                        text: ga.title
                        Behavior on color { ColorFade {} }
                    }
                }
                Icon {
                    anchors.right: parent.right
                    anchors.rightMargin: 28
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: 1 - fieldT.value
                    name: "edit"
                    size: 28
                    color: titleRow.lit ? titleRow._fg : Colors.on_surface_variant
                    Behavior on color { ColorFade {} }
                }
                // the open field + Keep
                SpringValue { id: fieldT; target: ga.editingTitle ? 1 : 0; stiffness: 600; ratio: 0.85; epsilon: 0.002 }
                PasswordPill {
                    x: 72
                    y: (parent.height - height) / 2
                    width: parent.width - x - 24 - keep.width - 24
                    height: 64
                    opacity: fieldT.value
                    visible: opacity > 0.01
                    transform: Translate { x: 16 * (1 - fieldT.value) }
                    text: ga.editingTitle ? titleInput.text : ""
                    reveal: true
                    placeholder: "Type the game's title"
                }
                TvPill {
                    id: keep
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: fieldT.value
                    visible: opacity > 0.01
                    text: "Keep"
                    icon: "check"
                    onClicked: {
                        ga.closeTitle(true);
                        TvState.playCue("select");
                    }
                }
                HoverHandler {
                    id: titleHover
                    cursorShape: ga.editingTitle ? Qt.IBeamCursor : Qt.PointingHandCursor
                    onPointChanged: if (hovered) ga.pointP(0, false)
                }
                TapHandler {
                    gesturePolicy: TapHandler.WithinBounds
                    // the open field's taps (and Keep's) are its own
                    onTapped: if (!ga.editingTitle) ga.pointP(0, true)
                }
            }

            StyledText {
                x: 8
                y: ga.rowH + 28
                role: "titleMedium"
                color: Colors.on_surface_variant
                text: ga.exes.length > 1 ? "Which program starts the game?" : "Program"
            }

            // the exes: one connected group, the chosen one carries the filled radio
            Repeater {
                model: ga.exes
                delegate: Item {
                    id: exe
                    required property var modelData
                    required property int index
                    readonly property bool lit: ga.pzone === "rows" && ga.pindex === index + 1 && ga._top && !ga.adding && !ga.editingTitle
                    readonly property bool chosen: ga.chosen === index
                    readonly property bool first: index === 0
                    readonly property bool last: index === ga.exes.length - 1
                    readonly property string sub: {
                        const r = modelData.rel, i = r.lastIndexOf("/");
                        return i < 0 ? "In the game folder" : r.slice(0, i);
                    }
                    width: parent.width
                    height: ga.exeH
                    y: ga.exesTop + index * (ga.exeH + TvMetrics.listGap)

                    SpringValue { id: ec; target: exe.lit ? 1 : 0; stiffness: 800; ratio: 0.8; epsilon: 0.002 }
                    readonly property real _in: Motion.shapeExtraSmall + (Motion.shapeLarge - Motion.shapeExtraSmall) * ec.value
                    readonly property color _fg: lit ? TvState.onAccentContainer : Colors.on_surface

                    Rectangle {
                        anchors.fill: parent
                        topLeftRadius: exe.first ? Motion.shapeLarge : exe._in
                        topRightRadius: exe.first ? Motion.shapeLarge : exe._in
                        bottomLeftRadius: exe.last ? Motion.shapeLarge : exe._in
                        bottomRightRadius: exe.last ? Motion.shapeLarge : exe._in
                        color: exe.lit ? TvState.accentContainer : Colors.surface_container_high
                        Behavior on color { ColorFade {} }
                        StateLayer {
                            tint: exe._fg
                            focused: exe.lit
                            hovered: exeHover.hovered && !exe.lit
                        }
                    }
                    // the exe's own icon, else a tonal circle with the kind's glyph
                    Rectangle {
                        id: art
                        x: 24
                        anchors.verticalCenter: parent.verticalCenter
                        width: 56
                        height: 56
                        radius: width / 2
                        color: Colors.secondary_container
                        visible: !exeIcon.visible
                        Icon {
                            anchors.centerIn: parent
                            name: exe.modelData.kind === "native" ? "terminal" : "sports_esports"
                            size: 28
                            color: Colors.on_secondary_container
                        }
                    }
                    Image {
                        id: exeIcon
                        x: 24
                        anchors.verticalCenter: parent.verticalCenter
                        width: 56
                        height: 56
                        visible: status === Image.Ready
                        source: exe.modelData.icon ? "file://" + exe.modelData.icon : ""
                        sourceSize: Qt.size(112, 112)
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: true
                        asynchronous: true
                    }
                    Column {
                        x: 104
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x - chips.width - 104
                        StyledText {
                            width: parent.width
                            role: "titleLarge"
                            emphasized: exe.lit || exe.chosen
                            color: exe._fg
                            elide: Text.ElideMiddle
                            text: exe.modelData.rel.split("/").pop()
                            Behavior on color { ColorFade {} }
                        }
                        StyledText {
                            width: parent.width
                            role: "bodyLarge"
                            color: exe.lit ? exe._fg : Colors.on_surface_variant
                            elide: Text.ElideLeft
                            text: exe.sub
                            Behavior on color { ColorFade {} }
                        }
                    }
                    Row {
                        id: chips
                        anchors.right: radio.left
                        anchors.rightMargin: 20
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8
                        Repeater {
                            model: (exe.first ? ["Best match"] : []).concat([exe.modelData.kind === "native" ? "Linux" : "Windows"])
                            delegate: Rectangle {
                                required property string modelData
                                required property int index
                                readonly property bool best: modelData === "Best match"
                                width: chipText.implicitWidth + 32
                                height: 36
                                radius: height / 2
                                color: best ? (exe.lit ? TvState.accent : TvState.tonal) : (exe.lit ? Qt.alpha(exe._fg, 0.12) : Colors.surface_container_highest)
                                Behavior on color { ColorFade {} }
                                StyledText {
                                    id: chipText
                                    anchors.centerIn: parent
                                    role: "labelLarge"
                                    color: parent.best ? (exe.lit ? TvState.onAccent : TvState.onTonal) : exe.lit ? exe._fg : Colors.on_surface_variant
                                    text: parent.modelData
                                    Behavior on color { ColorFade {} }
                                }
                            }
                        }
                    }
                    // the radio pops when it becomes the chosen one
                    SpringValue { id: pop; target: exe.chosen ? 1 : 0; stiffness: 700; ratio: 0.45; epsilon: 0.002 }
                    Icon {
                        id: radio
                        anchors.right: parent.right
                        anchors.rightMargin: 28
                        anchors.verticalCenter: parent.verticalCenter
                        name: exe.chosen ? "radio_button_checked" : "radio_button_unchecked"
                        filled: exe.chosen
                        size: 28
                        scale: 0.85 + 0.15 * pop.value
                        color: exe.chosen ? (exe.lit ? exe._fg : TvState.accent) : exe.lit ? exe._fg : Colors.on_surface_variant
                        Behavior on color { ColorFade {} }
                    }

                    HoverHandler {
                        id: exeHover
                        cursorShape: Qt.PointingHandCursor
                        onPointChanged: if (hovered) ga.pointP(exe.index + 1, false)
                    }
                    TapHandler {
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: ga.pointP(exe.index + 1, true)
                    }
                }
            }
        }
    }

    // step 3: the search row, then one row of cover cards ending in No match; slides in from the right
    Item {
        id: mlist
        x: TvMetrics.safeX
        y: 320
        width: list.width
        height: parent.height - y
        visible: ga.step === "match"
        opacity: arrive.value * swap.value
        transform: Translate { x: 32 * ga._dir * (1 - swap.value) }

        // the search: OK / click opens it into the field, Enter searches again
        Item {
            id: searchRow
            readonly property bool lit: ga.mzone === "search" && ga._top && !ga.adding
            readonly property color _fg: lit ? TvState.onAccentContainer : Colors.on_surface
            width: parent.width
            height: ga.rowH
            opacity: ga.adding ? 0.6 : 1
            Behavior on opacity { Fade {} }
            SpringValue { id: sc; target: searchRow.lit ? 1 : 0; stiffness: 800; ratio: 0.8; epsilon: 0.002 }
            Rectangle {
                anchors.fill: parent
                radius: Motion.shapeLarge + (height / 2 - Motion.shapeLarge) * sc.value
                color: searchRow.lit ? TvState.accentContainer : Colors.surface_container_high
                Behavior on color { ColorFade {} }
                StateLayer {
                    tint: searchRow._fg
                    focused: searchRow.lit
                    hovered: searchHover.hovered && !searchRow.lit
                }
            }
            Icon {
                x: 28
                anchors.verticalCenter: parent.verticalCenter
                name: "search"
                size: 28
                color: searchRow._fg
                Behavior on color { ColorFade {} }
            }
            Column {
                x: 80
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - 96
                opacity: 1 - searchT.value
                visible: opacity > 0.01
                StyledText {
                    role: "labelLarge"
                    color: searchRow.lit ? searchRow._fg : Colors.on_surface_variant
                    text: "Search"
                    Behavior on color { ColorFade {} }
                }
                SwapText {
                    width: parent.width
                    role: "titleLarge"
                    emphasized: searchRow.lit
                    color: searchRow._fg
                    elide: Text.ElideRight
                    value: ga.query
                }
            }
            Icon {
                anchors.right: parent.right
                anchors.rightMargin: 28
                anchors.verticalCenter: parent.verticalCenter
                opacity: 1 - searchT.value
                name: "edit"
                size: 28
                color: searchRow.lit ? searchRow._fg : Colors.on_surface_variant
                Behavior on color { ColorFade {} }
            }
            SpringValue { id: searchT; target: ga.editingSearch ? 1 : 0; stiffness: 600; ratio: 0.85; epsilon: 0.002 }
            PasswordPill {
                x: 72
                y: (parent.height - height) / 2
                width: parent.width - x - 24 - goP.width - 24
                height: 64
                opacity: searchT.value
                visible: opacity > 0.01
                transform: Translate { x: 16 * (1 - searchT.value) }
                text: ga.editingSearch ? titleInput.text : ""
                reveal: true
                placeholder: "Type another title"
            }
            TvPill {
                id: goP
                anchors.right: parent.right
                anchors.rightMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                opacity: searchT.value
                visible: opacity > 0.01
                text: "Search"
                icon: "search"
                onClicked: {
                    ga.closeTitle(true);
                    TvState.playCue("select");
                }
            }
            HoverHandler {
                id: searchHover
                cursorShape: ga.editingSearch ? Qt.IBeamCursor : Qt.PointingHandCursor
                onPointChanged: if (hovered) ga.pointM("search", 0, false)
            }
            TapHandler {
                gesturePolicy: TapHandler.WithinBounds
                onTapped: if (!ga.editingSearch) ga.pointM("search", 0, true)
            }
        }

        SwapText {
            x: 8
            y: ga.rowH + 28
            role: "titleMedium"
            color: Colors.on_surface_variant
            value: TvGames.matching ? "Searching…" : ga.cands.length ? "Which game is this?" : "Nothing found for “" + ga.query + "”"
        }
        // a source left out for want of a key
        StyledText {
            anchors.right: parent.right
            anchors.rightMargin: 8
            y: ga.rowH + 28
            visible: (TvGames.missing || []).indexOf("igdb") >= 0
            role: "bodyLarge"
            color: Colors.on_surface_variant
            text: "No IGDB key: VNDB and Touhou only"
        }

        // the cards run off the right edge like TV rows; 16 px inside the clip on the left and top for the focus growth
        Item {
            id: cardView
            x: -16
            y: ga.exesTop - 16
            width: ga.width - TvMetrics.safeX + 16
            height: 16 + ga.coverH + 16 + 112
            clip: true

            LoadingIndicator {
                x: 16 + (mlist.width - width) / 2
                y: 16 + (ga.coverH - height) / 2
                color: TvState.accent
                visible: TvGames.matching
                running: visible
            }

            Repeater {
                model: ga.cands.length + 1
                delegate: Item {
                    id: cand
                    required property int index
                    readonly property bool none: index === ga.cands.length
                    readonly property var c: none ? null : ga.cands[index]
                    readonly property bool lit: ga.mzone === "cards" && ga.mindex === index && ga._top && !ga.adding && !ga.field
                    readonly property bool chosen: ga.mchosen === index
                    // the arrival: each card a little later than the one before it
                    readonly property real _in: Math.max(0, Math.min(1, cardsIn.value * 1.5 - index * 0.06))
                    x: 16 + index * ga.coverStep - mscroll.value + 48 * (1 - _in)
                    y: 16
                    width: ga.coverW
                    height: ga.coverH + 112
                    opacity: TvGames.matching ? 0 : _in
                    visible: opacity > 0.01

                    TvCard {
                        id: cover
                        shape: "cover"
                        item: cand.none ? { glyph: "label_off" } : { thumb: cand.c.cover || "", glyph: "sports_esports" }
                        focused: cand.lit
                        pressed: cand.lit && TvState.pressing
                        dimmed: ga.mzone === "cards" && ga._top && !cand.lit
                        onHovered: ga.pointM("cards", cand.index, false)
                        onClicked: ga.pointM("cards", cand.index, true)
                    }
                    // under the grown card: radio + title, then the source chip and the year
                    Column {
                        y: ga.coverH * (1 + TvMetrics.focusScale) / 2 + 12
                        width: parent.width
                        spacing: 6
                        Row {
                            width: parent.width
                            spacing: 6
                            SpringValue { id: cpop; target: cand.chosen ? 1 : 0; stiffness: 700; ratio: 0.45; epsilon: 0.002 }
                            Icon {
                                id: cradio
                                name: cand.chosen ? "radio_button_checked" : "radio_button_unchecked"
                                filled: cand.chosen
                                size: 22
                                scale: 0.85 + 0.15 * cpop.value
                                color: cand.chosen ? TvState.accent : Colors.on_surface_variant
                                Behavior on color { ColorFade {} }
                            }
                            StyledText {
                                width: parent.width - cradio.width - 6
                                role: "titleMedium"
                                emphasized: cand.lit || cand.chosen
                                color: Colors.on_surface
                                jp: !cand.none && /[぀-ヿ一-鿿]/.test(cand.c.title)
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                                text: cand.none ? "No match" : cand.c.title
                            }
                        }
                        Row {
                            x: 28
                            spacing: 8
                            Rectangle {
                                visible: !cand.none
                                width: srcText.implicitWidth + 20
                                height: 26
                                radius: height / 2
                                color: cand.lit ? TvState.accentContainer : Colors.secondary_container
                                Behavior on color { ColorFade {} }
                                StyledText {
                                    id: srcText
                                    anchors.centerIn: parent
                                    role: "labelMedium"
                                    color: cand.lit ? TvState.onAccentContainer : Colors.on_secondary_container
                                    text: cand.none ? "" : ga.sourceNames[cand.c.source] || cand.c.source
                                    Behavior on color { ColorFade {} }
                                }
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                width: cand.none ? ga.coverW - 28 : implicitWidth
                                role: "labelLarge"
                                color: Colors.on_surface_variant
                                elide: Text.ElideRight
                                text: cand.none ? "Keep “" + ga.title + "”" : cand.c.year ? String(cand.c.year) : ""
                            }
                        }
                    }
                }
            }
        }
    }
}
