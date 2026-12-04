pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.Components
import qs.Services

// Desktop widgets: one full-screen layer window (never resized) holding a draggable card per widget; the
// click mask covers only the visible cards. Each widget is switched with `qs ipc call widgets enable <name>`
// (also disable / toggle / toggleAll / next / list / resetPosition / peek / unpeek). The cards sit under the
// windows; `peek` lifts them over a scrim until a click outside, Esc or a second peek. State, positions included,
// lives in desktop_widgets.json. The clock is one of them (`next clock` swaps its face); its older `clock` IPC
// target stays as an alias so the keybinds keep working. The weather card reads the Weather service; a tap turns
// it over to the week's highs and lows; `next weather` (or `weatherFace simple|full`) swaps it to the simple face, the
// condition shape with one pill standing on the desktop.
Scope {
    id: root

    readonly property var names: ["quote", "nowplaying", "word", "continue", "clock", "weather", "hydration"]
    // lifted over the windows for a look; `raised` holds the top layer until the cards have settled back
    property bool peeking: false
    readonly property bool raised: peeking || lowerLater.running
    // the cards sit under the windows, so they are only seen while peeking, on a workspace with no windows, on a
    // floating (desktop mode) workspace, or when no window is focused (e.g. clicking the desktop).
    // Endless motion waits for this: a drifting ring re-rendered the whole full-screen layer every frame (~40% CPU)
    readonly property var _ws: (win.screen ? Hyprland.monitorFor(win.screen) : Hyprland.focusedMonitor)?.activeWorkspace ?? null
    readonly property bool _noFocusedWindow: !Hyprland.activeToplevel || !(ToplevelManager.activeToplevel?.activated ?? false)
    readonly property bool seen: !Tv.up && !Tv.gameWs && (peeking || _noFocusedWindow || !_ws || Desktop.isDesktop(_ws.id) || !_ws.toplevels || _ws.toplevels.values.length === 0)
    // name -> { shown, x, y, n }
    property var state: ({})
    // widgets that were on when toggleAll last hid everything
    property var lastSet: []

    function entry(name) { return state[name] || { shown: false, x: -1, y: -1, n: 0 }; }
    function isShown(name) { return !!entry(name).shown; }
    function patch(name, fields) {
        const next = Object.assign({}, state);
        next[name] = Object.assign({}, entry(name), fields);
        state = next;
        save();
    }
    function known(name) { return names.indexOf(name) >= 0; }
    function enable(name) { if (known(name)) patch(name, { shown: true }); }
    function disable(name) { if (known(name)) patch(name, { shown: false }); }
    function toggle(name) { if (known(name)) patch(name, { shown: !isShown(name) }); }
    function toggleAll() {
        const on = names.filter(n => isShown(n));
        const next = Object.assign({}, state);
        if (on.length > 0) {
            lastSet = on;
            on.forEach(n => next[n] = Object.assign({}, entry(n), { shown: false }));
        } else {
            (lastSet.length > 0 ? lastSet : names).filter(n => known(n)).forEach(n => next[n] = Object.assign({}, entry(n), { shown: true }));
        }
        state = next;
        save();
    }
    function next(name) { if (known(name)) patch(name, { n: entry(name).n + 1 }); }
    function resetPosition(name) { if (known(name)) patch(name, { x: -1, y: -1 }); }

    // ---- the clock: its face is the parity of its roll count (even digital, odd analog) ----
    readonly property bool clockAnalog: entry("clock").n % 2 === 1
    function setClockFace(face) {
        if ((face === "analog" || face === "digital") && (face === "analog") !== clockAnalog)
            next("clock");
    }
    // the keybind's job: a hidden clock comes back first, after that it peeks
    function clockPeek() {
        if (!isShown("clock"))
            enable("clock");
        else
            togglePeek();
    }
    // ---- the weather: odd roll count = the simple face (shape + one pill), even = the full card ----
    readonly property bool weatherSimple: entry("weather").n % 2 === 1
    function setWeatherFace(face) {
        if ((face === "simple" || face === "full") && (face === "simple") !== weatherSimple)
            next("weather");
    }
    readonly property bool anyShown: quoteCard.shown || nowPlayingCard.shown || wordCard.shown || continueCard.shown || clockCard.shown || weatherCard.shown || hydrationCard.shown
    readonly property bool anyHeld: quoteCard.held || nowPlayingCard.held || wordCard.held || continueCard.held || clockCard.held || weatherCard.held || hydrationCard.held
    function peek() { if (anyShown) peeking = true; }
    function unpeek() {
        if (!peeking)
            return;
        peeking = false;
        lowerLater.restart();
    }
    function togglePeek() { peeking ? unpeek() : peek(); }
    // the depth spring's settle time; the window drops under the windows only after it
    Timer {
        id: lowerLater
        interval: 450
    }
    // nothing left to look at
    onAnyShownChanged: if (!anyShown) unpeek()

    // ---- online quotes (ZenQuotes, no key): /today once a day, /random on each roll; the bundled list is the fallback ----
    // quoteMode: local (bundled Japanese sayings), online (ZenQuotes), mixed (each roll alternates between the two)
    property string quoteMode: "mixed"
    // mixed: which of the two the card is showing now
    property bool showOnline: false
    readonly property bool onlineShown: quoteMode === "online" || (quoteMode === "mixed" && showOnline)
    property var onlineQuote: null
    property string onlineDay: ""
    property bool fetching: false
    // bumps the accent shape whenever an online roll lands
    property int rolls: 0
    function fetchQuote(random) {
        if (fetching)
            return;
        fetching = true;
        const xhr = new XMLHttpRequest();
        xhr.timeout = 8000;
        const done = ok => {
            fetching = false;
            if (ok)
                return;
            console.warn("desktop widgets: online quote failed, using the bundled list");
            // a failed roll in mixed mode becomes a bundled one, so the click still does something
            if (random && quoteMode === "mixed")
                next("quote");
        };
        xhr.onreadystatechange = () => {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            try {
                const q = JSON.parse(xhr.responseText)[0];
                if (xhr.status === 200 && q && q.q && q.q.indexOf("Too many requests") < 0) {
                    rolls++;
                    onlineQuote = { en: String(q.q), author: String(q.a || "Unknown") };
                    // mixed: flip to online only once the new quote is here, so the cached old one never flashes up
                    if (random && quoteMode === "mixed")
                        showOnline = true;
                    if (!random)
                        onlineDay = Tasks.todayKey;
                    save();
                    return done(true);
                }
            } catch (e) {}
            done(false);
        };
        xhr.open("GET", "https://zenquotes.io/api/" + (random ? "random" : "today"));
        xhr.send();
    }
    function setQuoteMode(mode) {
        if (["local", "online", "mixed"].indexOf(mode) < 0)
            return;
        quoteMode = mode;
        showOnline = mode === "online";
        if (mode !== "local" && (onlineDay !== Tasks.todayKey || !onlineQuote))
            fetchQuote(false);
        save();
    }
    function rollQuote() {
        if (quoteMode === "local")
            return next("quote");
        if (fetching)
            return;
        if (quoteMode === "mixed" && showOnline) {
            showOnline = false;
            next("quote");
        } else {
            fetchQuote(true);
        }
    }

    function save() {
        adapter.quoteMode = quoteMode;
        adapter.showOnline = showOnline;
        adapter.onlineQuote = onlineQuote || ({});
        adapter.onlineDay = onlineDay;
        adapter.widgets = state;
        adapter.lastSet = lastSet;
        store.writeAdapter();
    }

    FileView {
        id: store
        path: Paths.state + "/desktop_widgets.json"
        printErrors: false
        blockLoading: true
        onLoaded: {
            root.quoteMode = adapter.quoteMode;
            root.showOnline = adapter.showOnline;
            root.onlineQuote = adapter.onlineQuote && adapter.onlineQuote.en ? adapter.onlineQuote : null;
            root.onlineDay = adapter.onlineDay;
            // drop widgets that no longer exist (immersion and today went to the bar)
            const kept = {};
            Object.keys(adapter.widgets || {}).filter(n => root.known(n)).forEach(n => kept[n] = adapter.widgets[n]);
            root.state = kept;
            root.lastSet = (adapter.lastSet || []).filter(n => root.known(n));
            root.importClock();
        }
        onLoadFailed: root.importClock()
        JsonAdapter {
            id: adapter
            property string quoteMode: "mixed"
            property bool showOnline: false
            property var onlineQuote: ({})
            property string onlineDay: ""
            property var widgets: ({})
            property var lastSet: []
        }
    }

    IpcHandler {
        target: "widgets"

        function enable(name: string): void { root.enable(name); }
        function disable(name: string): void { root.disable(name); }
        function toggle(name: string): void { root.toggle(name); }
        function toggleAll(): void { root.toggleAll(); }
        function next(name: string): void { name === "quote" ? root.rollQuote() : root.next(name); }
        // weather: simple | full
        function weatherFace(face: string): void { root.setWeatherFace(face); }
        function quoteSource(source: string): void { root.setQuoteMode(source); }
        function resetPosition(name: string): void { root.resetPosition(name); }
        function peek(): void { root.togglePeek(); }
        function unpeek(): void { root.unpeek(); }
        function list(): string {
            const out = {};
            out.quoteSource = root.quoteMode;
            root.names.forEach(n => out[n] = root.entry(n));
            return JSON.stringify({ peeking: root.peeking, raised: root.raised, seen: root.seen, visible: win.visible, window: { w: win.width, h: win.height }, widgets: out });
        }
    }

    // the clock's own target from before it joined the family
    IpcHandler {
        target: "clock"

        function toggle(): void { root.toggle("clock"); }
        function open(): void { root.enable("clock"); }
        function close(): void { root.disable("clock"); }
        function setFace(name: string): void { root.setClockFace(name); }
        function cycleFace(): void { root.next("clock"); }
        function toggleLayer(): void { root.clockPeek(); }
        function resetPosition(): void { root.resetPosition("clock"); }
        function status(): string {
            return JSON.stringify({ shown: root.isShown("clock"), face: root.clockAnalog ? "analog" : "digital", peeking: root.peeking, visible: win.visible, card: { x: clockCard.x, y: clockCard.y, w: clockCard.width, h: clockCard.height }, window: { w: win.width, h: win.height } });
        }
    }

    // ---- one-time move of the clock's saved state (desktop_clock.json) into this file; the old file is left alone ----
    FileView {
        id: legacyClock
        path: Paths.state + "/desktop_clock.json"
        printErrors: false
        blockLoading: true
    }
    // runs once this file has been read (or found missing), so the clock joins the state that is there instead of replacing it
    function importClock() {
        if (state.clock !== undefined)
            return;
        try {
            const old = JSON.parse(legacyClock.text());
            const merged = Object.assign({}, state);
            merged.clock = { shown: !!old.shown, x: old.posX >= 0 ? old.posX : -1, y: old.posY >= 0 ? old.posY : -1, n: old.face === "analog" ? 1 : 0 };
            state = merged;
            save();
        } catch (e) {}
    }

    // ---- quotes: a saying per day, `n` steps further each time it is rolled ----
    FileView {
        id: quoteFile
        path: Qt.resolvedUrl("../quotes.json").toString().replace(/^file:\/\//, "")
        printErrors: false
        blockLoading: true
    }
    readonly property var quotes: {
        try {
            return JSON.parse(quoteFile.text());
        } catch (e) {
            return [];
        }
    }
    // a new day: refresh the online quote of the day
    Connections {
        target: Tasks
        function onTodayKeyChanged() { if (root.quoteMode !== "local") root.fetchQuote(false); }
    }
    readonly property int dayNumber: Math.floor(new Date(Tasks.todayKey + "T00:00:00").getTime() / 86400000)
    readonly property var quoteNow: onlineShown && onlineQuote ? onlineQuote : quotes.length > 0 ? quotes[(dayNumber + entry("quote").n) % quotes.length] : ({ en: "" })

    PanelWindow {
        id: win
        WlrLayershell.namespace: "quickshell:desktop_widgets"
        WlrLayershell.layer: root.raised ? WlrLayer.Top : WlrLayer.Bottom
        // only while peeking, for Esc
        WlrLayershell.keyboardFocus: root.peeking ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusiveZone: 0
        // the TV overlay covers the desktop: the widgets stand down (and stop their idle motion)
        visible: !Tv.up && !Tv.gameWs && (quoteCard.busy || nowPlayingCard.busy || wordCard.busy || continueCard.busy || clockCard.busy || weatherCard.busy || hydrationCard.busy)
        anchors { left: true; right: true; top: true; bottom: true }
        color: "transparent"
        mask: Region {
            // peeking: the whole screen, so a click beside the cards drops them back
            Region { item: root.peeking ? scrim : null }
            // a grip is held: the whole screen too, so the pointer can't outrun the card's region and drop the drag
            Region { item: root.anyHeld ? scrim : null }
            Region { item: quoteCard.busy ? quoteCard : null }
            Region { item: nowPlayingCard.busy ? nowPlayingCard : null }
            Region { item: wordCard.busy ? wordCard : null }
            Region { item: continueCard.busy ? continueCard : null }
            Region { item: clockCard.busy ? clockCard : null }
            Region { item: weatherCard.busy ? weatherCard : null }
            Region { item: hydrationCard.busy ? hydrationCard : null }
        }

        Rectangle {
            id: scrim
            anchors.fill: parent
            color: Colors.scrim
            opacity: root.peeking ? 0.32 : 0
            Behavior on opacity { Fade {} }

            MouseArea {
                anchors.fill: parent
                enabled: root.peeking
                onClicked: root.unpeek()
            }
        }

        Item {
            focus: root.peeking
            Keys.onEscapePressed: root.unpeek()
        }

        // Quote of the day — unplated sculptural 48 px tertiary_container pill card
        DesktopCard {
            id: quoteCard
            width: 448
            height: 244
            plated: false
            shown: root.isShown("quote")
            above: root.peeking ? 1 : 0
            posX: root.entry("quote").x
            posY: root.entry("quote").y
            homeDx: 0
            homeDy: -200
            onMoved: (x, y) => root.patch("quote", { x: x, y: y })
            onClicked: root.rollQuote()

            WidgetQuote {
                anchors.fill: parent
                quote: root.quoteNow
                bump: root.entry("quote").n + root.rolls
                fetching: root.fetching
                onReroll: root.rollQuote()
            }
        }

        // only while a player is up
        DesktopCard {
            id: nowPlayingCard
            width: 440
            height: 256
            shown: root.isShown("nowplaying") && Lyrics.hasPlayer
            above: root.peeking ? 1 : 0
            posX: root.entry("nowplaying").x
            posY: root.entry("nowplaying").y
            homeDx: -460
            homeDy: 0
            color: "transparent"
            onMoved: (x, y) => root.patch("nowplaying", { x: x, y: y })

            WidgetNowPlaying {
                anchors.fill: parent
                seen: root.seen
            }
        }

        // a mined word; unplated 3D-flipping expressive flashcard (primary front / secondary back)
        DesktopCard {
            id: wordCard
            width: 424
            height: 256
            plated: false
            shown: root.isShown("word")
            above: root.peeking ? 1 : 0
            posX: root.entry("word").x
            posY: root.entry("word").y
            homeDx: -460
            homeDy: -250
            onMoved: (x, y) => root.patch("word", { x: x, y: y })
            onClicked: wordFace.flip()

            WidgetWord {
                id: wordFace
                anchors.fill: parent
                n: root.entry("word").n
                onReroll: root.next("word")
            }
        }

        // only while there is something to pick up again; unplated Android 16 split-bento of floating cover tiles
        DesktopCard {
            id: continueCard
            width: 448
            height: 248
            plated: false
            shown: root.isShown("continue") && continueFace.hasAny
            above: root.peeking ? 1 : 0
            posX: root.entry("continue").x
            posY: root.entry("continue").y
            homeDx: 460
            homeDy: 290
            onClicked: (x, y) => continueFace.tapAt(x, y)
            onMoved: (x, y) => root.patch("continue", { x: x, y: y })

            WidgetContinue {
                id: continueFace
                anchors.fill: parent
                seen: root.seen
                cardPressed: continueCard.pressed
                pointX: continueCard.pressX
                pointY: continueCard.pressY
            }
        }

        // no card behind it: a click swaps the face, the pills and the dial stand on the desktop
        DesktopCard {
            id: clockCard
            // as big as the face on show; the saved spot is its centre
            width: clockFace.contentWidth
            height: clockFace.contentHeight
            centerPos: true
            shown: root.isShown("clock")
            above: root.peeking ? 1 : 0
            plated: false
            posX: root.entry("clock").x
            posY: root.entry("clock").y
            homeDx: 0
            homeDy: 0
            onMoved: (x, y) => root.patch("clock", { x: x, y: y })
            onClicked: root.next("clock")

            WidgetClock {
                id: clockFace
                anchors.fill: parent
                seen: root.seen
                analog: root.clockAnalog
            }
        }

        // the weather here (or at a pinned place); unplated Android 16 pill stack (hero pill + docked forecast pill),
        // tap turns it over to the 14-day/7-day trend card; the place pill folds it to the 168px sculptural totem
        DesktopCard {
            id: weatherCard
            width: weatherFace.contentWidth
            height: weatherFace.contentHeight
            plated: false
            shown: root.isShown("weather")
            above: root.peeking ? 1 : 0
            posX: root.entry("weather").x
            posY: root.entry("weather").y
            homeDx: 460
            homeDy: -250
            onMoved: (x, y) => root.patch("weather", { x: x, y: y })
            onClicked: (x, y) => weatherFace.tapAt(x, y)

            WidgetWeather {
                id: weatherFace
                anchors.fill: parent
                simple: root.weatherSimple
                onToggleFace: root.next("weather")
            }
        }

        // Daily hydration tracker — Android 16 color-blocked card with WavyRing hero & inline +1 / -1 controls
        DesktopCard {
            id: hydrationCard
            width: 348
            height: 196
            plated: false
            shown: root.isShown("hydration")
            above: root.peeking ? 1 : 0
            posX: root.entry("hydration").x
            posY: root.entry("hydration").y
            homeDx: 460
            homeDy: 20
            onMoved: (x, y) => root.patch("hydration", { x: x, y: y })

            WidgetHydration {
                anchors.fill: parent
                seen: root.seen
            }
        }
    }
}
