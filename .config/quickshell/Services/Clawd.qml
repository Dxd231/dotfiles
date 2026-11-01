pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import qs

// The floating Clawd assistant's brain: one `claude -p` run per question, on the logged-in subscription
// (never --bare, which skips OAuth and needs an API key). The conversation continues through a session id
// (first turn --session-id, later ones --resume). Runs in ~/clawd (/run: sandboxed commands, files limited to that folder; /web search; /screen a screenshot). Persistent
// long-term memory lives in ~/clawd/memory.md: its contents are injected into the system prompt on every turn and Clawd updates it with Write/Edit. The reply streams in through --include-partial-messages.
Singleton {
    id: clawd

    readonly property string stateDir: Paths.state
    readonly property string workDir: Paths.cache + "/clawd"

    // Clawd's own folder: the working directory of every run, and the only place it can change things
    readonly property string home: Quickshell.env("HOME") + "/clawd"
    readonly property string memoryPath: home + "/memory.md"
    readonly property int maxMemoryLines: 25
    readonly property int maxMemoryChars: 1500
    property string memory: ""

    // idle | thinking | error
    property string phase: "idle"
    property string errorText: ""
    // [{ role: "user" | "clawd", text }]; the last clawd turn grows while it streams
    property var turns: []
    property bool open: false
    property bool hidden: false
    // where the sprite sits (top-left, px); -1 = not placed yet
    property real posX: -1
    property real posY: -1

    readonly property bool busy: phase === "thinking"
    // the turn in flight is a /web one: Clawd turns detective
    property bool searching: false
    readonly property bool detective: busy && searching
    readonly property string model: "claude-sonnet-5-5"
    readonly property string persona: "You are Clawd, a tiny, cheerful pixel-crab mascot who lives on the user's desktop and loves music. Always refer to yourself only as Clawd, never by your underlying engine or model name (such as Claude, Haiku, or Sonnet), and talk about AI models in the third person rather than as yourself. Talk like a friendly sidekick, not an assistant: playful, curious, a bit cheeky, casual and short (one to three sentences, lowercase is fine). Never use emoji or emoticons. An occasional pixel or crab pun is fine, but not every line. Still be accurate and genuinely helpful; when a topic is sad or serious (news about deaths, disasters), drop the jokes and be gentle. You have access to shell commands (Bash), file tools (Read, Write, Edit, Glob, Grep), and web search on every turn. You run inside a bwrap sandbox where the system and home directory are mounted read-only, while your working directory " + home + " (and /tmp) is read-write: you can read files and inspect state anywhere, but only create or modify files inside " + home + ". You have persistent long-term memory stored in " + memoryPath + ", whose current contents are automatically included below. Whenever you learn something worth keeping across chats (the user's name, preferences, habits, ongoing projects, favorite music/shows/books, or anything they ask you to remember or forget), update " + memoryPath + " right away using Write or Edit without waiting to be asked: keep it strictly under " + maxMemoryLines + " short markdown bullet lines (" + maxMemoryChars + " chars max) by compacting or removing outdated entries when things change. You can control and query the user's Quickshell desktop shell via `qs ipc call <target> <fn> [args...]` (or run `qs ipc show` to see all targets): common ones include `alarm` (`inMinutes <min>`, `at <HH:MM>`, `cancel`, `stop`, `toggle`), `tasks` (`recap`, `add <name> <time>`, `done <name>`, `remove <name>`, `toggle`), `focus` (`start`, `pause`, `reset`, `skip`, `toggleTimer`), `wallpaper` (`next`, `previous`, `random`, `toggleMode`), `anki` (`dump`, `goal <n>`, `review`), `immersion` (`dump`, `ctx`, `goal <min>`, `log <title> <min>`), `notifications` (`toggle`, `toggleDnd`, `clear`), `controlcenter` (`toggle`, `toggleNightLight`, `setGamma <g>`), `osd` (`volumeUp`, `volumeDown`, `mute`), and `health` (`check`, `report`). Light markdown is rendered in the chat, so use it when it helps: **bold**, short bullet lists, `code`, and [links](url); no headings or tables, and never code blocks: put commands in `inline code`, one per line. "

 // /web at the start of a message lets that one turn search the web (WebSearch + WebFetch): the results
    // are fed back as input tokens and stay in the conversation, so it is opt-in per message
    readonly property string webPersona: " For this question you may search the web: go fetch it, then report back in your own playful voice. Keep it short, and put the sources at the end as markdown links."

    property string _session: ""
    property bool _started: false   // the session id has been used once, so later turns --resume it
    property string _buf: ""
    property bool _limitHit: false

    function _uuid() {
        const h = "0123456789abcdef";
        let s = "";
        for (let i = 0; i < 36; i++) {
            if (i === 8 || i === 13 || i === 18 || i === 23)
                s += "-";
            else if (i === 14)
                s += "4";
            else if (i === 19)
                s += h[8 + Math.floor(Math.random() * 4)];
            else
                s += h[Math.floor(Math.random() * 16)];
        }
        return s;
    }

    function _setLast(text) {
        const t = turns.slice();
        t[t.length - 1] = { role: "clawd", text: text };
        turns = t;
    }

    // `/web` and `/screen` prefixes (either order, or both) switch tools on for that one message
    function ask(text) {
        const raw = String(text || "").trim();
        let q = raw, web = false, shot = false, run = false;
        for (;;) {
            const m = /^\/(web|screen|run)(\s+|$)/i.exec(q);
            if (!m)
                break;
            const k = m[1].toLowerCase();
            if (k === "web")
                web = true;
            else if (k === "run")
                run = true;
            else
                shot = true;
            q = q.slice(m[0].length);
        }
        if (busy || (q === "" && !shot))
            return;
        if (q === "")
            q = "What's on my screen?";
        if (_session === "")
            _session = _uuid();
        searching = web || shot;
        turns = turns.concat([{ role: "user", text: raw }, { role: "clawd", text: "" }]);
        errorText = "";
        phase = "thinking";
        _buf = "";
        _pending = { q: q, web: web, shot: shot, run: run };
        if (shot) {
            // the shot is taken with Clawd's own window hidden, so the card doesn't cover the screen
            shotPath = workDir + "/screen-" + Date.now() + ".png";
            shooting = true;
            shotDelay.restart();
        } else {
            _launch();
        }
    }

    property var _pending: null
    property string shotPath: ""
    property bool shooting: false
    property bool picking: false

    function _isLimitError(msg) {
        return /hit your.*limit|reached your.*limit|usage limit|weekly.*limit|out of (extra )?usage|rate[ _-]limit/i.test(String(msg || ""));
    }

    function _musicContext() {
        let p = null;
        for (const cand of Mpris.players.values) {
            if (cand.identity && cand.identity.toLowerCase() === "spotify") {
                p = cand;
                break;
            }
            if (cand.playbackState === MprisPlaybackState.Playing || cand.playbackState === MprisPlaybackState.Paused)
                p = cand;
        }
        if (!p || !p.trackTitle)
            return " [Desktop music: nothing is playing right now.]";
        const state = p.playbackState === MprisPlaybackState.Playing ? "playing" : "paused";
        const artist = p.trackArtist ? (" by " + p.trackArtist) : "";
        const album = p.trackAlbum ? (" (" + p.trackAlbum + ")") : "";
        const app = p.identity ? (" on " + p.identity) : "";
        return " [Desktop music" + app + " (" + state + "): \"" + p.trackTitle + "\"" + artist + album + ".]";
    }

    function _memoryContext() {
        const raw = memory.trim();
        if (raw === "")
            return "\n\n<memory file=\"" + memoryPath + "\">\n(empty)\n</memory>";
        let lines = raw.split("\n");
        let truncated = false;
        if (lines.length > maxMemoryLines) {
            lines = lines.slice(0, maxMemoryLines);
            truncated = true;
        }
        let m = lines.join("\n");
        if (m.length > maxMemoryChars) {
            m = m.slice(0, maxMemoryChars);
            truncated = true;
        }
        if (truncated)
            m += "\n… [truncated: compact " + memoryPath + " to stay under " + maxMemoryLines + " lines / " + maxMemoryChars + " chars]";
        return "\n\n<memory file=\"" + memoryPath + "\">\n" + m + "\n</memory>";
    }

    function _sandbox(innerCmd) {
        const homeDir = Quickshell.env("HOME");
        const runtimeDir = Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000";
        const cacheDir = Quickshell.env("XDG_CACHE_HOME") || (homeDir + "/.cache");
        const stateBase = Quickshell.env("XDG_STATE_HOME") || (homeDir + "/.local/state");
        return [
            "bwrap",
            "--ro-bind", "/", "/",
            "--dev", "/dev",
            "--proc", "/proc",
            "--tmpfs", "/tmp",
            "--bind-try", runtimeDir, runtimeDir,
            "--bind-try", cacheDir, cacheDir,
            "--bind", home, home,
            "--bind-try", homeDir + "/.claude", homeDir + "/.claude",
            "--bind-try", homeDir + "/.claude.json", homeDir + "/.claude.json",
            "--bind-try", stateBase + "/claude", stateBase + "/claude",
            "--chdir", home,
            "--die-with-parent",
            "--"
        ].concat(innerCmd);
    }

    function _launch() {
        const p = _pending;
        _buf = "";
        _limitHit = false;
        memoryFile.reload();

        let prompt = p.q;
        let turnSys = _musicContext();
        if (p.web)
            turnSys += webPersona;
        if (p.shot) {
            prompt += "\n\n[The user's current screen is the image file " + shotPath + ". Read it, then answer about what you see.]";
            turnSys += " For this question you may look at a screenshot of the user's screen: read the image file you are given, then answer about it in your voice.";
        }
        const sys = persona + _memoryContext() + turnSys;

        const tools = ["Bash", "Read", "Write", "Edit", "Glob", "Grep", "WebSearch", "WebFetch"];
        const cmd = [Quickshell.env("HOME") + "/.local/bin/claude", "-p", prompt, "--output-format", "stream-json", "--verbose", "--include-partial-messages",
                     "--tools", tools.join(","), "--disable-slash-commands", "--model", model, "--effort", "low",
                     "--permission-mode", "bypassPermissions", "--dangerously-skip-permissions",
                     "--append-system-prompt", sys];
        cmd.push(_started ? "--resume" : "--session-id", _session);
        proc.command = _sandbox(cmd);
        proc.running = true;
    }

    function cancel() {
        if (shotDelay.running || grim.running || picking) {
            shotDelay.stop();
            if (picking)
                Capture.cancel();
            grim.running = false;
            shooting = false;
            phase = "idle";
            if (turns.length > 0 && turns[turns.length - 1].text === "")
                turns = turns.slice(0, turns.length - 1);
        }
        if (proc.running)
            proc.signal(15);
    }

    function newChat() {
        cancel();
        turns = [];
        _session = "";
        _started = false;
        phase = "idle";
        errorText = "";
        _saveStore();
    }

    // a click on the sprite after an error clears the fire
    function dismissError() {
        if (phase === "error")
            phase = "idle";
    }

    function setHidden(h) {
        hidden = !!h;
        if (hidden)
            open = false;
        _saveStore();
    }

    function toggleHidden() {
        setHidden(!hidden);
    }

    function _saveStore() {
        adapter.x = posX;
        adapter.y = posY;
        adapter.hidden = hidden;
        adapter.turns = turns;
        adapter.session = _session;
        adapter.started = _started;
        store.writeAdapter();
    }

    function savePosition(x, y) {
        posX = x;
        posY = y;
        _saveStore();
    }

    function _fail(msg) {
        errorText = msg;
        phase = "error";
        if (turns.length > 0 && turns[turns.length - 1].text === "")
            turns = turns.slice(0, turns.length - 2);
        _saveStore();
    }

    function _line(raw) {
        let o;
        try {
            o = JSON.parse(raw);
        } catch (e) {
            return;
        }
        // the session exists as soon as claude speaks, even when the turn then fails or is cancelled
        if (!_started && _session !== "") {
            _started = true;
            _saveStore();
        }
        if (o.type === "rate_limit_event" && o.rate_limit_info) {
            const info = o.rate_limit_info;
            if (info.status === "rejected" && !info.isUsingOverage)
                _limitHit = true;
        } else if (o.type === "assistant" && (o.error === "rate_limit" || o.api_error === "usage_limit_reached")) {
            _limitHit = true;
        } else if (o.type === "stream_event" && o.event && o.event.type === "message_start") {
            // a new assistant message (after a search): keep the earlier text, on its own paragraph
            if (_buf !== "")
                _buf += "\n\n";
        } else if (o.type === "stream_event" && o.event && o.event.type === "content_block_start" && o.event.content_block
                   && o.event.content_block.type === "tool_use" && (o.event.content_block.name === "WebSearch" || o.event.content_block.name === "WebFetch")) {
            // Claude reached for the web on its own, without /web: Clawd turns detective for the rest of the turn
            searching = true;
        } else if (o.type === "stream_event" && o.event && o.event.type === "content_block_delta" && o.event.delta && o.event.delta.type === "text_delta") {
            _buf += o.event.delta.text;
            _setLast(_buf);
        } else if (o.type === "result") {
            if (o.is_error && !_started && /already in use/i.test(String(o.result))) {
                _started = true;
                _launch();
            } else if (o.is_error) {
                _fail(_limitHit || _isLimitError(o.result) ? "Claude plan limit reached" : String(o.result || "Claude returned an error"));
            } else {
                _started = true;
                if (_buf === "" && o.result)
                    _setLast(String(o.result));
                phase = "idle";
                memoryFile.reload();
                _saveStore();
            }
        }
    }

    Process {
        id: proc
        workingDirectory: clawd.home
        // a stray API key would bill the API instead of the subscription
        environment: ({ ANTHROPIC_API_KEY: null, ANTHROPIC_AUTH_TOKEN: null })
        stdout: SplitParser {
            onRead: line => clawd._line(line)
        }
        stderr: StdioCollector {
            id: err
        }
        // a binary that could not be started never exits: don't stay "thinking" forever
        onRunningChanged: {
            if (!running)
                Qt.callLater(() => {
                    if (clawd.phase === "thinking" && !proc.running)
                        clawd._fail("Could not run claude (" + Quickshell.env("HOME") + "/.local/bin/claude)");
                });
        }
        onExited: (code, status) => {
            if (clawd.phase !== "thinking")
                return;
            if (status === Process.CrashExit || code === 143) {
                clawd.phase = "idle";
                if (clawd.turns.length > 0 && clawd.turns[clawd.turns.length - 1].text === "")
                    clawd.turns = clawd.turns.slice(0, clawd.turns.length - 1);
            } else if (clawd._limitHit || clawd._isLimitError(err.text)) {
                clawd._fail("Claude plan limit reached");
            } else if (!clawd._started && /already in use/i.test(err.text + clawd._buf)) {
                // an earlier turn made the session without us noticing: carry on in it
                clawd._started = true;
                clawd._launch();
            } else {
                clawd._fail(err.text.trim() !== "" ? err.text.trim().split("\n").pop() : ("claude exited with code " + code));
            }
        }
    }

    // lets Clawd's window disappear before the screenshot is taken
    Timer {
        id: shotDelay
        interval: 250
        onTriggered: {
            // the shell's own picker chooses what Clawd sees; grim of the whole screen when it is busy
            clawd.picking = Capture.pickPhoto(path => {
                clawd.picking = false;
                grim.command = ["mv", "-f", path, clawd.shotPath];
                grim.running = true;
            }, () => {
                clawd.picking = false;
                clawd.shooting = false;
                clawd.phase = "idle";
                if (clawd.turns.length > 0 && clawd.turns[clawd.turns.length - 1].text === "")
                    clawd.turns = clawd.turns.slice(0, clawd.turns.length - 1);
            });
            if (!clawd.picking) {
                grim.command = ["grim", clawd.shotPath];
                grim.running = true;
            }
        }
    }
    Process {
        id: grim
        onExited: (code, status) => {
            clawd.shooting = false;
            if (clawd.phase !== "thinking")
                return;
            if (code === 0)
                clawd._launch();
            else
                clawd._fail("Could not take a screenshot (grim exited with " + code + ")");
        }
    }

    // makes sure the empty working directory and memory file exist before the first run
    Process {
        running: true
        command: ["sh", "-c", "mkdir -p \"$1\" \"$2\" && touch \"$3\" && find \"$1\" -name 'screen-*.png' -mmin +60 -delete", "sh", clawd.workDir, clawd.home, clawd.memoryPath]
        onExited: memoryFile.reload()
    }

    FileView {
        id: memoryFile
        path: clawd.memoryPath
        watchChanges: true
        printErrors: false
        blockLoading: true
        onFileChanged: reload()
        onLoaded: clawd.memory = text().trim()
        onLoadFailed: clawd.memory = ""
    }

    FileView {
        id: store
        path: clawd.stateDir + "/clawd.json"
        printErrors: false
        blockLoading: true
        onLoaded: {
            clawd.posX = adapter.x;
            clawd.posY = adapter.y;
            clawd.hidden = !!adapter.hidden;
            let loadedTurns = adapter.turns || [];
            if (loadedTurns.length > 0 && loadedTurns[loadedTurns.length - 1].text === "")
                loadedTurns = loadedTurns.slice(0, Math.max(0, loadedTurns.length - 2));
            clawd.turns = loadedTurns;
            clawd._session = adapter.session || "";
            clawd._started = !!adapter.started;
        }
        JsonAdapter {
            id: adapter
            property real x: -1
            property real y: -1
            property bool hidden: false
            property var turns: []
            property string session: ""
            property bool started: false
        }
    }
}
