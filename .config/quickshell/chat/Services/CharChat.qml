pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// Character chat (roleplay with a card + lorebook) through Antigravity's `agy` on Gemini 4 Hydrogen Low.
// Owns scripts/charchat.py (JSON lines), started on first use. The worker keeps the history (chats in
// <state>/quickshell/charchat/<char>/<chat>.json), runs one fresh `agy -p` per reply in the character's own
// workspace and deletes that agy conversation afterwards; long chats get a running summary.
//
// State: `characters`, `character` (the open one: id, name, short, expressions, images {expr: path}, avatar),
// `chats` (its saved chats, newest first), `chat` (the open chat: messages [{role: "user", text} |
// {role: "char", swipes, exprs, swipe}], summary, summarized), `rev` (bumped on every change to `chat`),
// `busy` + `streamIndex` + `streamText` (the reply being written), `expression` + `expressionImage` (the
// latest character message's), `lastUsage` (agy token counts of the last reply), `error`.
Singleton {
    id: cc

    readonly property string script: Quickshell.shellDir + "/scripts/charchat.py"

    property var characters: []
    property var character: null
    property var chats: []
    property var chat: null
    property int rev: 0
    property bool busy: false
    property int streamIndex: -1
    property string streamText: ""
    property var lastUsage: null
    property string error: ""

    readonly property string expression: {
        void rev;
        const ms = chat ? chat.messages : [];
        for (let i = ms.length - 1; i >= 0; i--)
            if (ms[i].role === "char" && ms[i].swipes.length)
                return ms[i].exprs[ms[i].swipe] || "";
        return "";
    }
    readonly property string expressionImage: character && character.images ? (character.images[expression] || "") : ""

    // ---- characters and chats ----
    function refreshCharacters() {
        request("characters", {}, d => cc.characters = d);
    }
    // open a character's newest chat (a new one when it has none)
    function selectCharacter(id) {
        request("chats", { char: id }, d => {
            cc.chats = d;
            cc.openChat(id, d.length ? d[0].id : "");
        });
    }
    // chatId "" = a new chat
    function openChat(charId, chatId) {
        request("open", { char: charId, chat: chatId || "" }, d => {
            cc.character = d.character;
            cc._setChat(d.chat);
            cc.busy = d.busy;
            cc.streamIndex = -1;
            cc.streamText = "";
            cc.error = "";
            if (!chatId)
                cc._refreshChats();
        });
    }
    function newChat() {
        if (character)
            openChat(character.id, "");
    }
    function rename(title) {
        _edit("rename", { title: title }, () => cc._refreshChats());
    }
    function deleteChat(chatId) {
        if (!character)
            return;
        const open = chat && chat.id === chatId;
        request("deleteChat", { char: character.id, chat: chatId }, () => {
            if (open)
                cc.selectCharacter(cc.character.id);
            else
                cc._refreshChats();
        });
    }

    // ---- turns ----
    function send(text) {
        if (!chat || busy || !(text || "").trim())
            return;
        // show the user's line and the empty reply at once; the worker's copy replaces them on done/error
        const ms = chat.messages.slice();
        ms.push({ role: "user", text: text.trim() });
        ms.push({ role: "char", swipes: [], exprs: [], swipe: 0 });
        chat.messages = ms;
        rev++;
        _startTurn(ms.length - 1);
        request("send", _ids({ text: text }), null, e => cc._turnFailed(e, true));
    }
    // a new version of the last reply, or the missing reply after your own last line (after stop / an error)
    function regenerate() {
        if (!chat || busy)
            return;
        const ms = chat.messages;
        if (ms.length && ms[ms.length - 1].role === "user") {
            _setChat(Object.assign(chat, { messages: ms.concat([{ role: "char", swipes: [], exprs: [], swipe: 0 }]) }));
        }
        _startTurn(chat.messages.length - 1);
        request("regenerate", _ids({}), null, e => cc._turnFailed(e, false));
    }
    // dir -1/+1 through a character message's versions; +1 past the last version of the last one regenerates
    function swipe(index, dir) {
        if (!chat || busy)
            return;
        request("swipe", _ids({ index: index, dir: dir }), d => {
            if (d.regenerating)
                cc._startTurn(d.index);
            else
                cc._replace(d.index, d.message);
        });
    }
    function edit(index, text) {
        _edit("edit", { index: index, text: text }, d => cc._replace(index, d.message));
    }
    function remove(index) {
        _edit("delete", { index: index }, () => cc._reload());
    }
    // delete `index` and everything after it
    function truncate(index) {
        _edit("truncate", { index: index }, () => cc._reload());
    }
    function stop() {
        if (chat)
            request("stop", { chat: chat.id });
    }

    function _ids(args) {
        return Object.assign({ char: character.id, chat: chat.id }, args);
    }
    function _edit(op, args, fn) {
        if (chat && !busy)
            request(op, _ids(args), fn);
    }
    function _setChat(c) {
        chat = c;
        rev++;
    }
    function _replace(index, msg) {
        const ms = chat.messages.slice();
        ms[index] = msg;
        chat.messages = ms;
        rev++;
    }
    function _reload() {
        if (chat)
            request("open", { char: character.id, chat: chat.id }, d => cc._setChat(d.chat));
    }
    function _refreshChats() {
        if (character)
            request("chats", { char: character.id }, d => cc.chats = d);
    }
    function _startTurn(index) {
        busy = true;
        error = "";
        streamIndex = index;
        streamText = "";
    }
    // the request itself was refused (busy, bad index): nothing runs, put the chat back as the worker has it
    function _turnFailed(msg, sent) {
        busy = false;
        streamIndex = -1;
        error = msg;
        _reload();
    }

    // ---- worker requests ----
    property int _seq: 0
    property var _pending: ({})
    property var _outbox: []
    property bool _ready: false
    property bool _up: false

    // fn(data) on success, errFn(message) on failure (default: kept in `error`)
    function request(op, args, fn, errFn) {
        const id = ++_seq;
        _pending[id] = { fn: fn, errFn: errFn };
        // id and op last: an argument must never stand in for them
        const line = JSON.stringify(Object.assign({}, args || {}, { id: id, op: op })) + "\n";
        if (_ready) {
            proc.write(line);
        } else {
            _outbox.push(line);
            _up = true;
        }
    }

    Process {
        id: proc
        command: ["python3", "-I", cc.script]
        running: cc._up
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => cc._onLine(line)
        }
        stderr: SplitParser {
            onRead: line => console.warn("charchat:", line)
        }
        onRunningChanged: {
            if (running)
                return;
            // requests in flight will not be answered; the next request starts the worker again
            cc._ready = false;
            cc._up = false;
            const p = cc._pending;
            cc._pending = ({});
            Object.keys(p).forEach(k => p[k].errFn ? p[k].errFn("worker stopped") : null);
            if (cc.busy) {
                cc.busy = false;
                cc.streamIndex = -1;
                cc.error = "worker stopped";
            }
        }
    }

    function _onLine(line) {
        let m;
        try {
            m = JSON.parse(line);
        } catch (e) {
            return;
        }
        if (m.event) {
            _onEvent(m);
            return;
        }
        const p = _pending[m.id];
        if (!p)
            return;
        delete _pending[m.id];
        if (m.ok) {
            if (p.fn) p.fn(m.data);
        } else if (p.errFn) {
            p.errFn(m.error);
        } else {
            error = m.error || "";
            console.warn("CharChat:", m.error);
        }
    }

    function _onEvent(m) {
        if (m.event === "ready") {
            _ready = true;
            _outbox.forEach(l => proc.write(l));
            _outbox = [];
            return;
        }
        // events of a chat that isn't open any more (switched mid-reply): the worker saved them already
        if (!chat || m.chat !== chat.id)
            return;
        switch (m.event) {
        case "delta":
            if (m.index === streamIndex)
                streamText = m.text;
            break;
        case "done":
            _replace(m.index, m.message);
            lastUsage = m.usage || null;
            busy = false;
            streamIndex = -1;
            streamText = "";
            _refreshChats();
            break;
        case "error":
            if (m.index < 0) { // the summary failed; the reply itself goes on
                console.warn("CharChat:", m.error);
                break;
            }
            busy = false;
            streamIndex = -1;
            streamText = "";
            error = m.error === "stopped" ? "" : m.error; // stop() is the user's own doing
            _reload();
            break;
        case "summary":
            chat.summarized = m.summarized;
            break;
        }
    }

    // Scratch testing: qs ipc -i <id> call charchat <fn> ...
    IpcHandler {
        target: "charchat"
        function characters(): string {
            cc.refreshCharacters();
            return JSON.stringify(cc.characters.map(c => c.id));
        }
        function select(id: string): void { cc.selectCharacter(id); }
        function newChat(): void { cc.newChat(); }
        function send(text: string): void { cc.send(text); }
        function regenerate(): void { cc.regenerate(); }
        function swipe(index: int, dir: int): void { cc.swipe(index, dir); }
        function stop(): void { cc.stop(); }
        function state(): string {
            const ms = cc.chat ? cc.chat.messages : [];
            return JSON.stringify({ character: cc.character ? cc.character.id : "", chat: cc.chat ? cc.chat.id : "",
                count: ms.length, busy: cc.busy, streamIndex: cc.streamIndex, streamText: cc.streamText.slice(0, 80),
                expression: cc.expression, expressionImage: cc.expressionImage, error: cc.error, usage: cc.lastUsage,
                last: ms.length ? (ms[ms.length - 1].role === "char" ? ms[ms.length - 1].swipes : ms[ms.length - 1].text) : null,
                chats: cc.chats.length });
        }
    }
}
