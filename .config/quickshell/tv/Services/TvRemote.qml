pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// The phone remote: tv/scripts/remote.py serves a page on the LAN (http://<ip>:<port>) that phones pair with once
// (a one-time QR code, pair()) and then drive TV with. It runs for as long as the TV instance does (shell.qml
// start()s it), so a phone can also switch TV mode on; while TV is hidden only `open` and `home` count.
// The phone's commands go through TvState's own paths (key, media, volume, the search field), so they act like the
// keyboard. While a phone is connected, the state it shows (what's playing, where TV is, the palette) is sent every
// half second when it changed. QS_TV_REMOTE=off keeps the server off (scratch runs); QS_TV_REMOTE_PORT moves it.
Singleton {
    id: rm

    readonly property bool enabled: Quickshell.env("QS_TV_REMOTE") !== "off"
    // the server answers (ip/port: where phones reach it)
    property bool up: false
    property string ip: ""
    property int port: 0
    // phones connected now
    property int clients: 0
    // the current pairing code: { url, svg (the QR code), expires (unix s) }, null = none
    property var pairing: null
    // paired phones: [{ label, added, seen }] (devices() refreshes it)
    property var paired: []
    // a phone just paired (Ui: a toast) / connected
    signal pairedNew(string label)
    // an unpaired phone found TV on the LAN and asks to pair: a fresh code is in `pairing` (Ui: show the QR sheet)
    signal codeAsked()

    function start() {
        if (enabled && !proc.running) {
            _crashes = 0;
            proc.running = true;
        }
    }
    // a fresh one-time code (the old one stops working)
    function pair(done) {
        _request({ op: "pair" }, r => {
            pairing = r.ok ? { url: r.url, svg: r.svg, expires: r.expires } : null;
            if (done)
                done(pairing);
        });
    }
    function devices(done) {
        _request({ op: "devices" }, r => {
            if (r.ok)
                paired = r.devices;
            if (done)
                done(paired);
        });
    }
    // drop every paired phone (their open pages are cut off)
    function forget() {
        pairing = null;
        _request({ op: "forget" }, () => devices());
    }

    // ---- a phone's command ----
    function _cmd(c) {
        const tv = TvState;
        if (!tv.shown) {
            if (c.cmd === "open" || c.cmd === "key" && c.name === "home")
                tv.show();
            // the phone's now-playing controls still work for music playing behind a closed TV
            if (c.cmd !== "media" && c.cmd !== "volume" && c.cmd !== "seek")
                return;
        }
        switch (c.cmd) {
        case "open":
            break;
        case "grow":
            // the phone's "open player": the mini player back to full screen
            tv.growMini();
            break;
        case "key":
            tv.key(c.name);
            break;
        case "media":
            tv.media(c.how);
            break;
        case "volume":
            if (c.set !== undefined)
                tv.setVolume(c.set / 100);
            else
                tv.volume(c.how);
            break;
        case "seek":
            // "to" = the phone's seek bar (absolute), "by" = its ±10 s buttons
            if (tv.playing && (tv.playerOpen || tv.mini)) {
                if (c.to === undefined)
                    tv.playerSeek(c.by);
                else if (tv.core)
                    tv.playerSeek(c.to - (tv.core.timePos || 0));
            } else if (TvMusic.hasTrack) {
                if (c.to === undefined)
                    TvMusic.seekBy(c.by);
                else
                    TvMusic.seek(c.to);
            }
            break;
        case "wheel":
            // a wheel notch per step: Up/Down like the mouse wheel (the player takes them as its own keys)
            tv.keysDrive();
            for (let i = 0; i < Math.abs(c.dy); i++)
                tv.move(c.dy > 0 ? "down" : "up");
            break;
        case "text":
            // the phone's field mirrors the search page's: typing opens the page, the results under it follow
            tv.keysDrive();
            tv.sheet = "";
            if (!tv.page || tv.page.kind !== "search")
                tv.openSearch("");
            tv.focusSearchField();
            tv.searchText = c.text;
            break;
        case "submit":
            if (tv.page && tv.page.kind === "search" && !tv.searchEmpty)
                tv.runSearch();
            break;
        }
    }

    // ---- what the phone shows ----
    function _now() {
        const tv = TvState, core = tv.core;
        if (tv.playing && (tv.playerOpen || tv.mini) && core) {
            const it = tv.playing.item || {};
            return { kind: "video", title: tv.playing.title || it.title || "", sub: it.byline || it.channel || it.series || "",
                art: tv.playing.art || it.art || "", paused: !!core.paused,
                pos: Math.round(core.timePos || 0), dur: Math.round(core.duration || 0) };
        }
        const s = TvMusic.song;
        if (s)
            return { kind: "music", title: s.title || "", sub: s.artist || "", art: s.art || "", paused: !s.playing,
                pos: Math.round(TvMusic.songPos()), dur: Math.round(s.length || 0) };
        return null;
    }
    function _hex(c) { return c.toString(); }
    function snapshot() {
        const tv = TvState, now = _now(), a = tv.audio;
        return {
            shown: tv.shown, section: tv.section, sectionName: tv.sectionNames[tv.section] || "",
            page: tv.page ? tv.page.kind : "", sheet: tv.sheet, searchText: tv.searchText,
            // the video plays on in the corner (the phone offers to bring it back: {"cmd": "grow"})
            mini: tv.mini,
            now: now, art: now ? now.art : "",
            volume: a ? Math.round(a.volume * 100) : -1, muted: a ? a.muted : false,
            colors: { accent: _hex(tv.accent), onAccent: _hex(tv.onAccent), accentContainer: _hex(tv.accentContainer),
                onAccentContainer: _hex(tv.onAccentContainer), surface: _hex(Colors.surface), onSurface: _hex(Colors.on_surface),
                onSurfaceVariant: _hex(Colors.on_surface_variant), container: _hex(Colors.surface_container),
                containerHigh: _hex(Colors.surface_container_high) }
        };
    }
    property string _sent: ""
    function _push(force) {
        if (!up || clients === 0 && !force)
            return;
        const st = snapshot(), j = JSON.stringify(st);
        if (j === _sent)
            return;
        _sent = j;
        _write({ op: "state", state: st });
    }
    Timer {
        interval: 500
        repeat: true
        running: rm.up && rm.clients > 0
        onTriggered: rm._push(false)
    }
    onClientsChanged: _push(true)

    // ---- the worker ----
    property int _seq: 0
    property var _cb: ({})
    property int _crashes: 0
    function _write(o) {
        if (proc.running)
            proc.write(JSON.stringify(o) + "\n");
    }
    function _request(o, done) {
        if (!up) {
            done({ ok: false, error: "remote server is not running" });
            return;
        }
        const id = ++_seq;
        _cb[id] = done;
        _write(Object.assign({ id: id }, o));
    }
    Process {
        id: proc
        command: ["python3", Quickshell.shellDir + "/scripts/remote.py"]
        stdinEnabled: true
        onExited: code => {
            rm.up = false;
            rm.clients = 0;
            rm.pairing = null;
            rm._sent = "";
            const cbs = rm._cb;
            rm._cb = ({});
            Object.keys(cbs).forEach(k => cbs[k]({ ok: false, error: "remote server stopped" }));
            // back after a crash, but not in a loop
            if (++rm._crashes <= 3)
                again.restart();
            else
                console.warn("TvRemote: remote.py keeps exiting (" + code + "), giving up");
        }
        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                let o;
                try {
                    o = JSON.parse(line);
                } catch (e) {
                    return;
                }
                if (o.id !== undefined) {
                    const done = rm._cb[o.id];
                    delete rm._cb[o.id];
                    if (done)
                        done(o);
                } else if (o.cmd) {
                    rm._cmd(o);
                } else if (o.clients !== undefined) {
                    rm.clients = o.clients;
                } else if (o.showCode) {
                    rm.pair(p => {
                        if (p)
                            rm.codeAsked();
                    });
                } else if (o.paired !== undefined) {
                    rm.pairing = null;
                    rm.pairedNew(o.paired);
                    rm.devices();
                } else if (o.ready !== undefined) {
                    rm.up = !!o.ready;
                    rm.ip = o.ip || "";
                    rm.port = o.port || 0;
                    if (rm.up)
                        rm.devices();
                }
            }
        }
    }
    Timer {
        id: again
        interval: 3000
        onTriggered: if (rm.enabled) proc.running = true
    }
    Timer {
        // a run that lasted counts as healthy again
        interval: 60000
        running: rm.up
        onTriggered: rm._crashes = 0
    }
}
