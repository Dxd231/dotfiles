import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import qs
import qs.Components
import qs.Services
import M3e as M3

// TV's own YouTube player view (TvPlayer loads it for YouTube items; anime keeps m3e-mpv's PlayerView). The m3e
// core (M3e.Player: libmpv, its typed state) without PlayerView: no immersion Tracker, no shared socket, so nothing in
// the main shell (Mpv link, media chips, immersion log, desktop Continue) sees a TV YouTube video. Its own socket
// ($XDG_RUNTIME_DIR/qs-tv-yt.sock), its own watch-later folder, resume-playback off: positions are TV's own
// (TvYouTube.savePos → <state>/quickshell/tv-yt-pos.json) and come back as the queue's start=.
// Controls in the YouTube-on-TV manner: a bottom gradient, title over the channel's avatar and name, a thick M3E
// slider for the seek bar (the handle and its gaps show while the keys are on it), round buttons under it. Keys go
// to QML, never to mpv: with the controls hidden any key brings them (Left/Right scrub at once, OK pauses);
// zones channel (the channel line: OK opens its page) ⇄ seek ⇄ buttons; a scrub moves the handle (the video plays on), a big preview frame in the middle shows the
// spot (m3e-mpv's Thumbnailer), and it seeks once the keys rest (or on OK).
// The surface TvPlayer uses matches PlayerView's: player, controls { shown, card, arm(), show() }, key(name).
// Anime (R4b, `anime`): the same controls over an anime file, with m3e-mpv's own parts that PlayerView had: its
// subtitle line (a click on a word opens the word card; hover opens nothing), the word card with mining, the
// immersion Tracker and Jimaku's subtitle fetch. It sits on the socket TvPlayer picks (the shared one, so the main
// shell's chips follow), and mpv's own resume keeps the positions. No account buttons, SponsorBlock or danmaku: the
// file's chapters give the skip pill instead (Skip opening / recap; at the ending "Next episode").
FocusScope {
    id: view

    property bool anime: false
    property string ipcSocket: ""
    // the item playing (TvState.playing.item): the title, the channel line
    property var item: null
    property string title: ""
    readonly property alias player: mp
    // something stands over the controls (TvPlayer's Up next): the gradient reaches higher, and mpv's subtitles
    // keep above clearTop (y; -1 = nothing there)
    property bool tall: false
    property bool shelfUp: false
    property bool hasShelf: false
    property real clearTop: -1
    readonly property alias controls: ctl
    // the keys are moving the handle (TvPlayer keeps Up next down for it)
    readonly property bool scrubbing: ctl.scrubbing
    // mpv shut down (`quit-watch-later` when TV is left): TvPlayer clears the page
    signal shutdown

    // the About & comments panel (Y5) shrinks the video to the left: the screen (video + danmaku) scales into
    // the panel's videoRect, rounded by a mask while it is not full; the surface shows around it
    readonly property alias panelUp: ytPanel.up
    function openPanel(where) {
        ctl.cancel();
        ctl.shown = false;
        ytPanel.open(where);
    }
    function closePanel() { ytPanel.close(); }

    // the end screen (Y6, TvYtEnd): TvPlayer says when the last video ended, hands over Up next's cards and plays
    // the one picked
    property bool ended: false
    // G4: TvPlayer shows this view small in the corner: no controls, no subtitle line or word card (too small);
    // YouTube's captions (mpv's own) go off for the while and come back as they were
    property bool mini: false
    property bool _subsBeforeMini: true
    onMiniChanged: {
        if (anime)
            return;
        if (mini) {
            _subsBeforeMini = mp.subVisible;
            if (mp.subVisible)
                mp.setProperty("sub-visibility", false);
        } else if (_subsBeforeMini) {
            mp.setProperty("sub-visibility", true);
        }
    }
    property var nextItems: []
    signal pickRequested(int index)
    readonly property alias endUp: ytEnd.up
    // the settings sheet is up (the Episodes strip steps aside for it)
    readonly property alias sheetUp: ytSheet.up
    // where the keys are, for the cheat sheet (Ui/TvHelp opens on this screen's keys)
    readonly property string helpAt: ytEnd.up ? "end" : ytPanel.up ? "panel" : ytSheet.up ? "sheet"
        : walking ? (inCard ? "card" : "walk") : ctl.shown ? "controls" : "hidden"
    // the screen shrinks for whichever of the two is up (or still springing back)
    readonly property Item _shrink: ytEnd.side > ytPanel.side ? ytEnd : ytPanel

    Rectangle {
        anchors.fill: parent
        color: Colors.surface
        opacity: ytPanel.side
        visible: opacity > 0.002
    }
    // behind the end screen: the last frame, blurred, under a dark scrim
    Item {
        anchors.fill: parent
        opacity: ytEnd.side
        visible: opacity > 0.002
        Rectangle {
            anchors.fill: parent
            color: "black"
        }
        // (larger than the screen: the blur's soft edges stay off it)
        Image {
            id: endGrab
            anchors.fill: parent
            anchors.margins: -96
            source: ytEnd.grab
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: 480
            visible: false
        }
        MultiEffect {
            anchors.fill: endGrab
            source: endGrab
            visible: endGrab.status === Image.Ready
            blurEnabled: true
            blur: 1
            blurMax: 64
            saturation: -0.35
        }
        Rectangle {
            anchors.fill: parent
            color: Qt.rgba(0, 0, 0, 0.6)
        }
    }
    Item {
        id: screen
        anchors.fill: parent
        readonly property real s: 1 + (view._shrink.videoRect.width / Math.max(1, view.width) - 1) * view._shrink.side
        transform: [
            Scale { xScale: screen.s; yScale: screen.s },
            Translate { x: view._shrink.videoRect.x * view._shrink.side; y: view._shrink.videoRect.y * view._shrink.side }
        ]
        layer.enabled: view._shrink.side > 0.001
        layer.smooth: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: screenMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }

        M3.Player {
            id: mp
            anchors.fill: parent
            focus: false
            ipcSocket: view.ipcSocket
            quitOnShutdown: false
            onShutdown: view.shutdown()
            // YouTube: TV keeps the positions itself; mpv's own resume and watch-later stay out of the shared folder
            // (anime keeps mpv's). Set as the core is made (before `ready`, whose other handler, TvPlayer's, loads the
            // first file)
            Component.onCompleted: {
                mp.setProperty("osd-level", 0);
                // anime: mpv stops at the end of every episode (not only the last), so the end screen comes up
                // between episodes and counts down to the next (A2)
                if (view.anime) {
                    mp.setProperty("keep-open", "always");
                    return;
                }
                mp.setProperty("resume-playback", false);
                mp.setProperty("save-position-on-quit", false);
                mp.setProperty("watch-later-dir", Paths.state + "/tv-yt-watch-later");
                mp.setProperty("speed", TvYouTube.speed);
            }
        }

        // the end screen's stand-in for a last frame that is black (the video faded out)
        Image {
            anchors.fill: parent
            source: ytEnd.dark ? ytEnd.thumb : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: 960
            opacity: ytEnd.dark && ytEnd.up && status === Image.Ready ? 1 : 0
            visible: opacity > 0.002
            Behavior on opacity { Fade { speed: "default" } }
        }

        // a stream's chat over the video (the settings sheet switches it)
        TvDanmaku {
            id: danmaku
            view: view
        }
    }
    // "live" | "replay" | "" = the video has no chat
    readonly property alias chatMode: danmaku.mode

    // a lock or a blank screen mid-video: not while frames play
    M3.IdleInhibit {
        active: !mp.coreIdle && !mp.eofReached && mp.path !== ""
    }
    Item {
        id: screenMask
        anchors.fill: parent
        visible: false
        layer.enabled: view._shrink.side > 0.001
        Rectangle {
            anchors.fill: parent
            // shapeExtraLarge on screen, before the scale
            radius: Motion.shapeExtraLarge / Math.max(0.1, screen.s) * Math.min(1, view._shrink.side * 4)
        }
    }

    // ---- positions ----
    readonly property string vid: {
        const m = /(?:v=|youtu\.be\/|shorts\/|live\/)([\w-]{11})/.exec(mp.path);
        return m ? m[1] : "";
    }
    // Like / Watch later on the account (TvYouTube.acct; read once per video, a quality reload keeps the id)
    readonly property var acct: TvYouTube.acct[vid] || null
    // ---- chapters ({title, start, end}; none for a video with fewer than two) ----
    readonly property var chapters: {
        const c = mp.chapters || [];
        if (c.length < 2 || mp.duration <= 0)
            return [];
        return c.map((ch, i) => ({ title: ch.title || "", start: ch.time || 0, end: i + 1 < c.length ? c[i + 1].time : mp.duration }));
    }
    function chapterAt(t) {
        let i = -1;
        for (let k = 0; k < chapters.length; k++)
            if (chapters[k].start <= t + 0.01)
                i = k;
        return i;
    }
    // Shift+Left/Right, the remote's previous/next keys: to the next chapter's start, or back to this one's (to the
    // previous chapter within its first 3 s); it scrubs there, so the preview shows where it lands
    function chapterStep(dir) {
        if (chapters.length === 0 || item && item.live)
            return;
        zone = "seek";
        ctl.show();
        const t = ctl.shownPos;
        let to;
        if (dir > 0) {
            const c = chapters.find(c => c.start > t + 0.5);
            if (!c)
                return;
            to = c.start;
        } else {
            const i = Math.max(0, chapterAt(t));
            to = t - chapters[i].start > 3 || i === 0 ? chapters[i].start : chapters[i - 1].start;
        }
        ctl.scrubTo(to);
    }

    // ---- SponsorBlock (youtube.py `segments`) ----
    // Sponsors, self-promotion and interaction reminders skip on their own as playback reaches them (a seek into the
    // middle of one plays it), with a pill offering Undo for 5 s; Undo plays that segment from its start and leaves
    // it alone for this play. Intros, outros, recaps, hooks, tangents and non-music parts only offer a Skip pill.
    // All of them are marked on the seek bar; a highlight point gets a round button.
    property var segments: []
    readonly property var segNames: ({ sponsor: "sponsor", selfpromo: "self-promotion", interaction: "reminder",
        intro: "intro", outro: "outro", preview: "recap", hook: "hook", filler: "tangent", music_offtopic: "non-music part",
        opening: "opening", ending: "ending", recap: "recap" })
    readonly property var autoSkip: ({ sponsor: true, selfpromo: true, interaction: true })
    readonly property var skipSegs: segments.filter(s => s.action === "skip" && s.end - s.start >= 1 && segNames[s.category])
    readonly property real highlight: {
        const p = segments.find(s => s.action === "poi");
        return p && p.start < mp.duration - 1 ? p.start : -1;
    }
    property var _allowed: ({})
    // { mode: "skipped" | "offer", seg }; null = no pill
    property var skipPill: null
    property real _skipQuiet: 0
    readonly property bool pillShown: !!skipPill && !ytPanel.up && !ytEnd.up && !view.shelfUp && (skipPill.mode === "skipped" || ctl.shown || mp.timePos - skipPill.seg.start < 8)
    onPillShownChanged: if (!pillShown && zone === "pill") zone = "seek"

    function loadSegments() {
        const v = vid;
        segments = [];
        _allowed = {};
        skipPill = null;
        if (anime) {
            segments = animeSegments();
            return;
        }
        if (v === "" || item && item.live)
            return;
        TvYouTube.segmentsFor(v, segs => { if (view.vid === v) view.segments = segs; });
    }
    // Anime: the file's chapters, by their names in the library's releases: OP / Opening, ED / Ending / Credits
    // (Start), Recap (Start). "Intro" there is the cold open before the opening, so it stays. They are offered, never
    // skipped on their own; the ending's pill plays the next episode when there is one.
    function animeSegments() {
        // (not "Credits End" / "Recap End": those start what comes after)
        const kinds = [[/^(op|opening)\b/i, "opening"], [/^(ed|ending|credits(?! end))\b/i, "ending"], [/^recap(?! end)\b/i, "recap"]];
        const out = [];
        chapters.forEach((c, i) => {
            const k = kinds.find(x => x[0].test(c.title.trim()));
            if (k)
                out.push({ category: k[1], action: "skip", start: c.start, end: c.end, uuid: "ch" + i });
        });
        return out;
    }
    // mpv reports the chapters a moment after the file loads
    onChaptersChanged: if (anime) {
        segments = animeSegments();
        if (skipPill && !segments.some(s => s.uuid === skipPill.seg.uuid))
            skipPill = null;
    }
    function sbTick() {
        if (skipSegs.length === 0 || item && item.live)
            return;
        const t = mp.timePos;
        if (!mp.paused && !ctl.scrubbing && ctl.scrub < 0 && Date.now() > _skipQuiet) {
            const s = skipSegs.find(s => autoSkip[s.category] && !_allowed[s.uuid] && t >= s.start && t < s.start + 1.5 && t < s.end - 0.5);
            if (s) {
                // segments that touch or overlap the skipped one go with it
                let to = s.end;
                for (const o of skipSegs)
                    if (autoSkip[o.category] && !_allowed[o.uuid] && o.start <= to + 0.5 && o.end > to)
                        to = o.end;
                _skipQuiet = Date.now() + 1000;
                mp.command(["seek", String(Math.min(to, mp.duration - 0.2)), "absolute"]);
                skipPill = { mode: "skipped", seg: s };
                pillLife.restart();
                return;
            }
        }
        if (skipPill && skipPill.mode === "skipped")
            return;
        const o = skipSegs.find(s => !autoSkip[s.category] && t >= s.start && t < s.end - 0.5);
        if (!o)
            skipPill = null;
        else if (!skipPill || skipPill.seg.uuid !== o.uuid)
            skipPill = { mode: "offer", seg: o };
    }
    // an anime's ending with an episode after it: the pill plays that instead of skipping to the preview
    readonly property bool pillNext: !!skipPill && skipPill.mode === "offer" && skipPill.seg.category === "ending" && hasNext
    // the pill's action: Undo a skip, skip the offered segment, or the next episode
    function pillAct() {
        if (!skipPill)
            return;
        const s = skipPill.seg;
        if (skipPill.mode === "skipped") {
            const a = Object.assign({}, _allowed);
            a[s.uuid] = true;
            _allowed = a;
            mp.command(["seek", String(s.start), "absolute+exact"]);
        } else if (pillNext) {
            nextRequested();
        } else {
            _skipQuiet = Date.now() + 1000;
            mp.command(["seek", String(Math.min(s.end, mp.duration - 0.2)), "absolute"]);
        }
        pillLife.stop();
        skipPill = null;
        if (zone === "pill")
            zone = "seek";
        ctl.arm();
    }
    Timer {
        id: pillLife
        interval: 5000
        onTriggered: if (view.skipPill && view.skipPill.mode === "skipped") view.skipPill = null
    }

    // ---- the settings sheet (TvYtSheet): quality, captions ----
    // Quality: the worker resolves the video again with the new height cap (so mpv's hook answers at once), then the
    // same video goes in right after itself in mpv's playlist, plays from the same spot, and the old entry leaves once
    // the new one loaded (`replace` would drop the queue; `insert-at-play` only starts on an idle player). TvPlayer
    // leaves its queue alone meanwhile (reloading).
    property bool reloading: false
    function setQuality(h) {
        const url = mp.path;
        if (url === "" || item && item.upcoming)
            return;
        TvYouTube.quality = h;
        savePos(true);
        reloading = true;
        TvYouTube.optionsFor(url, () => {
            if (mp.path !== url) {
                view.reloading = false;
                return;
            }
            mp.setProperty("ytdl-format", TvYouTube.format);
            // (loadfile <url> <flags> <index> <options>; a live stream joins at the live edge)
            const at = String(mp.playlistPos + 1);
            const cmd = ["loadfile", url, "insert-at", at];
            mp.command(item && item.live ? cmd : cmd.concat(["start=" + Math.floor(mp.timePos)]));
            mp.command(["playlist-play-index", at]);
            reloadGuard.restart();
        });
    }
    // a reload that never loaded doesn't hold TvPlayer's queue for ever
    Timer {
        id: reloadGuard
        interval: 30000
        onTriggered: view.reloading = false
    }
    // Captions: YouTube's tracks come in as files (youtube.py `caption`); key → path for this video
    property var capPaths: ({})
    property string capLoading: ""
    // the track picked here ({ path, title, lang }), kept across a quality reload; null = TV's own Japanese track leads
    property var subPick: null
    signal captionReady
    onVidChanged: {
        if (vid !== "")
            TvYouTube.accountFor(vid);
        if (!reloading) {
            capPaths = {};
            capLoading = "";
            subPick = null;
        }
    }
    function pickCaption(c) {
        const v = vid, have = capPaths[c.key];
        if (have) {
            const t = mp.tracks.find(t => t.type === "sub" && t["external-filename"] === have);
            if (t) {
                mp.setProperty("sid", t.id);
                mp.setProperty("sub-visibility", true);
                subPick = { path: have, title: c.name, lang: c.lang };
                captionReady();
                return;
            }
        }
        capLoading = c.key;
        TvYouTube.captionFor(v, c.key, path => {
            if (view.capLoading === c.key)
                view.capLoading = "";
            if (view.vid !== v)
                return;
            if (path === "") {
                TvState.say("Couldn't load these captions", "error");
                return;
            }
            const p = Object.assign({}, view.capPaths);
            p[c.key] = path;
            view.capPaths = p;
            view.subPick = { path: path, title: c.name, lang: c.lang };
            mp.command(["sub-add", path, "select", c.name, c.lang]);
            mp.setProperty("sub-visibility", true);
            view.captionReady();
        });
    }

    property real _savedAt: 0
    function savePos(force) {
        if (vid === "" || mp.duration <= 0 || item && item.live)
            return;
        if (!force && Math.abs(mp.timePos - _savedAt) < 5)
            return;
        _savedAt = mp.timePos;
        const it = item || {};
        TvYouTube.savePos(vid, { pos: mp.eofReached ? mp.duration : mp.timePos, dur: mp.duration, title: view.title || mp.title,
            channel: it.channel || "", channel_id: it.channelId || "" });
    }
    Connections {
        target: mp
        function onTimePosChanged() {
            if (!mp.paused)
                view.savePos(false);
            view.sbTick();
        }
        function onPausedChanged() { if (mp.paused) view.savePos(true); }
        function onEofReachedChanged() { if (mp.eofReached) view.savePos(true); }
        function onEvent(name) {
            if (name === "start-file") {
                view._savedAt = 0;
                view.thumbSrc = "";
                ctl.reset();
                view.segments = [];
                view.skipPill = null;
            } else if (name === "file-loaded") {
                mp.setProperty("sub-pos", ctl.subPos);
                // a quality reload: the old entry (right before this one) goes, the picked captions come back
                if (view.reloading) {
                    view.reloading = false;
                    if (mp.playlistPos > 0)
                        mp.command(["playlist-remove", String(mp.playlistPos - 1)]);
                    if (view.subPick)
                        mp.command(["sub-add", view.subPick.path, "select", view.subPick.title, view.subPick.lang]);
                }
                // (an anime file is its own source)
                view.thumbSrc = view.anime ? mp.path : view.videoStream(String(mp.getProperty("stream-open-filename") || ""));
                view.loadSegments();
            }
        }
    }

    // ---- the scrub preview's source ----
    // The video stream mpv plays, for the Thumbnailer (its own headless core, no ytdl): YouTube's video track out of
    // the ytdl hook's EDL (`edl://!new_stream;…;%<len>%<url>;…`, one stream per track); googlevideo links need no
    // headers. A single link (a muxed format) is taken as it is; anything else (HLS of a live stream) has no preview.
    property string thumbSrc: ""
    function videoStream(s) {
        if (!s.startsWith("edl://"))
            return /^https:\/\/[^/]*googlevideo\.com\//.test(s) ? s : "";
        s = s.slice(6);
        const urls = [];
        let i = 0;
        while (i < s.length) {
            let seg;
            if (s[i] === "%") {
                const j = s.indexOf("%", i + 1);
                const n = parseInt(s.slice(i + 1, j));
                if (j < 0 || isNaN(n))
                    break;
                seg = s.substr(j + 1, n);
                i = j + 1 + n;
            } else {
                const j = s.indexOf(";", i);
                seg = s.slice(i, j < 0 ? s.length : j);
                i = j < 0 ? s.length : j;
            }
            // (a segment's own ",key=value" options run up to the next ';')
            const k = s.indexOf(";", i);
            i = k < 0 ? s.length : k + 1;
            if (seg.startsWith("http"))
                urls.push(seg);
        }
        return urls.find(u => /[?&]mime=video/.test(u)) || (urls.length === 1 ? urls[0] : "");
    }

    // ---- keys ----
    // "channel" (the channel line over the bar) | "pill" (the skip pill over the bar) | "seek" | "buttons"
    property string zone: "seek"
    // YouTube TV's three groups: left = the account's (Like, Save to Watch later: toggles, outlined → filled on the
    // tonal container when on; dimmed until their state is read), middle = previous / play / next, right = highlight,
    // captions, settings. `off` buttons show dimmed and the keys skip them.
    // TvPlayer sets hasNext (Up next has a video) and plays it on nextRequested.
    property bool hasNext: false
    signal nextRequested
    readonly property bool _live: !!item && !!item.live
    readonly property var buttons: {
        // (anime: no account, so no left group)
        const b = anime ? [] : [
            { key: "like", icon: "thumb_up", group: "left", off: !acct, toggle: true, on: !!acct && acct.liked },
            { key: "save", icon: acct && acct.saved ? "bookmark_added" : "bookmark_add", group: "left", off: !acct,
              toggle: true, on: !!acct && acct.saved }];
        b.push({ key: "prev", icon: "skip_previous", group: "mid", off: _live && chapters.length === 0 },
            { key: "play", icon: mp.paused ? "play_arrow" : "pause", group: "mid", big: true });
        if (hasNext || chapters.length > 0 && !_live)
            b.push({ key: "next", icon: "skip_next", group: "mid" });
        if (highlight >= 0)
            b.push({ key: "highlight", icon: "star", group: "right" });
        if (mp.tracks.some(t => t.type === "sub"))
            b.push({ key: "captions", icon: mp.subVisible && mp.sid !== false ? "subtitles" : "subtitles_off", group: "right" });
        b.push({ key: "settings", icon: "tune", group: "right" });
        return b;
    }
    // the focused button by key, so it stays put when buttons come and go (gone: back to play)
    property string buttonKey: "play"
    readonly property int button: {
        const i = buttons.findIndex(b => b.key === buttonKey && !b.off);
        return i >= 0 ? i : buttons.findIndex(b => b.key === "play");
    }
    function buttonStep(dir) {
        for (let i = button + dir; i >= 0 && i < buttons.length; i += dir)
            if (!buttons[i].off)
                return buttonKey = buttons[i].key;
    }

    function act(key) {
        if (key === "play") {
            mp.command(["cycle", "pause"]);
        } else if (key === "prev") {
            // a chapter back, else to the start
            if (chapters.length > 0)
                chapterStep(-1);
            else if (!_live) {
                zone = "seek";
                ctl.scrubTo(0);
            }
        } else if (key === "next") {
            // the next video, else the next chapter
            if (hasNext)
                nextRequested();
            else
                chapterStep(1);
        } else if (key === "captions") {
            if (mp.sid === false) {
                const s = mp.tracks.find(t => t.type === "sub");
                if (s)
                    mp.setProperty("sid", s.id);
                mp.setProperty("sub-visibility", true);
            } else {
                mp.setProperty("sub-visibility", !mp.subVisible);
            }
        } else if (key === "highlight" && highlight >= 0) {
            // scrubs there, so the preview shows the spot before it lands
            zone = "seek";
            ctl.scrubTo(highlight);
        } else if (key === "settings") {
            ytSheet.open();
        } else if (key === "like" && acct) {
            TvYouTube.setLiked(vid, !acct.liked);
        } else if (key === "save" && acct) {
            TvYouTube.setSaved(vid, !acct.saved);
        }
        ctl.show();
    }

    // name: up | down | left | right | ok | back (the stage's keys and IPC keys alike); repeat: a held key
    // wheel: the step came from the mouse wheel (it never starts a word walk)
    function key(name, repeat, wheel) {
        if (ytEnd.up) {
            if (!repeat || name === "left" || name === "right")
                ytEnd.key(name);
            return;
        }
        if (ytPanel.up) {
            if (!repeat || name === "up" || name === "down")
                ytPanel.key(name);
            return;
        }
        if (ytSheet.up) {
            if (!repeat || name === "up" || name === "down")
                ytSheet.key(name);
            ctl.arm();
            return;
        }
        const wasShown = ctl.shown;
        if (walking) {
            walkKey(name);
            return;
        }
        // Up with the controls hidden: the word walk (an anime with a cut line on screen)
        if (anime && name === "up" && !repeat && !wheel && !ctl.shown && startWalk())
            return;
        // a word card: any key puts it away first (it resumes the lexicon's pause)
        if (lookupUp) {
            closeLookup();
            return;
        }
        // Back puts the controls away first (paused too), the next Back leaves the player
        if (name === "back") {
            if (ctl.scrubbing)
                ctl.cancel();
            else if (ctl.shown)
                ctl.shown = false;
            else
                TvState.back();
            return;
        }
        ctl.show();
        if (!wasShown) {
            zone = "seek";
            // a hidden bar: Left/Right scrub at once, OK pauses (or works the skip pill while it shows), Up/Down only
            // bring the controls
            if (name === "left" || name === "right")
                ctl.step(name === "right" ? 1 : -1, repeat);
            else if (name === "ok" && !repeat && pillShown)
                pillAct();
            else if (name === "ok")
                mp.command(["cycle", "pause"]);
            return;
        }
        if (zone === "channel") {
            if (name === "ok" && !repeat)
                TvState.channelOf(item);
            else if (name === "down")
                zone = pillShown ? "pill" : "seek";
            else if (name === "left" || name === "right") {
                zone = "seek";
                ctl.step(name === "right" ? 1 : -1, repeat);
            }
        } else if (zone === "pill") {
            if (name === "ok" && !repeat)
                pillAct();
            else if (name === "up" && item && item.channelId)
                zone = "channel";
            else if (name === "down")
                zone = "seek";
            else if (name === "left" || name === "right") {
                zone = "seek";
                ctl.step(name === "right" ? 1 : -1, repeat);
            }
        } else if (zone === "seek") {
            if (name === "left" || name === "right")
                ctl.step(name === "right" ? 1 : -1, repeat);
            else if (name === "ok")
                ctl.scrubbing ? ctl.commit() : mp.command(["cycle", "pause"]);
            else if (name === "down") {
                // like YouTube TV: down from the bar lands on play
                buttonKey = "play";
                zone = "buttons";
            }
            else if (name === "up" && pillShown)
                zone = "pill";
            else if (name === "up" && item && item.channelId)
                zone = "channel";
            else if (name === "up" && !mp.paused)
                ctl.shown = false;
        } else {
            if (name === "left" || name === "right")
                buttonStep(name === "right" ? 1 : -1);
            else if (name === "up")
                zone = "seek";
            else if (name === "down")
                view.downPressed();
            else if (name === "ok" && !repeat)
                act(buttons[button].key);
        }
    }
    // Down from the buttons (TvPlayer opens Up next there)
    signal downPressed

    Item {
        id: keys
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            const map = { [Qt.Key_Up]: "up", [Qt.Key_Down]: "down", [Qt.Key_Left]: "left", [Qt.Key_Right]: "right",
                [Qt.Key_Return]: "ok", [Qt.Key_Enter]: "ok", [Qt.Key_Space]: "ok", [Qt.Key_Select]: "ok",
                [Qt.Key_Escape]: "back", [Qt.Key_Backspace]: "back", [Qt.Key_Back]: "back", [Qt.Key_Q]: "back" };
            const name = map[event.key];
            event.accepted = true;
            // the cheat sheet (Ui/TvHelp): ? or F1, or OK held (below)
            if (event.key === Qt.Key_Question || event.key === Qt.Key_F1) {
                if (!event.isAutoRepeat)
                    TvState.openSheet("help");
                return;
            }
            if (name === "ok") {
                // a held OK opens the cheat sheet; its repeats do nothing else (they toggled the pause over and over)
                if (event.isAutoRepeat)
                    return;
                okHold.restart();
            }
            if (ytSheet.up || (ytPanel.up || ytEnd.up) && name !== undefined) {
                if (name !== undefined)
                    view.key(name, event.isAutoRepeat);
                return;
            }
            // a word walk takes the arrows whole (no chapter steps under it)
            if (view.walking && name !== undefined) {
                view.key(name, event.isAutoRepeat);
                return;
            }
            if ((event.key === Qt.Key_Left || event.key === Qt.Key_Right) && (event.modifiers & Qt.ShiftModifier)) {
                view.chapterStep(event.key === Qt.Key_Right ? 1 : -1);
                return;
            }
            if (event.key === Qt.Key_MediaNext || event.key === Qt.Key_MediaPrevious) {
                view.chapterStep(event.key === Qt.Key_MediaNext ? 1 : -1);
                return;
            }
            if (name === undefined && view.walking) {
                if (event.key === Qt.Key_M)
                    view.walkLetter("m");
                else if (event.key >= Qt.Key_1 && event.key <= Qt.Key_4)
                    view.walkLetter(String(event.key - Qt.Key_0));
                return;
            }
            if (name === undefined) {
                if (event.key === Qt.Key_MediaTogglePlayPause || event.key === Qt.Key_MediaPlay || event.key === Qt.Key_MediaPause || event.key === Qt.Key_K)
                    view.act("play");
                else if (event.key === Qt.Key_C)
                    view.act("captions");
                else if (event.key === Qt.Key_J || event.key === Qt.Key_L) {
                    ctl.show();
                    ctl.step(event.key === Qt.Key_L ? 1 : -1, event.isAutoRepeat);
                }
                else
                    event.accepted = false;
                return;
            }
            if (event.isAutoRepeat && (name === "back" || name === "up" || name === "down"))
                return;
            view.key(name, event.isAutoRepeat);
        }
        Keys.onReleased: event => {
            if (!event.isAutoRepeat)
                okHold.stop();
        }
        Timer {
            id: okHold
            interval: 800
            onTriggered: TvState.openSheet("help")
        }
    }

    // ---- pointer: a move brings the controls, a tap on the video pauses, the cursor hides when it rests ----
    MouseArea {
        id: pointer
        anchors.fill: parent
        enabled: !ytPanel.up && !ytEnd.up
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: idleCursor.hidden ? Qt.BlankCursor : Qt.ArrowCursor
        property point _at: Qt.point(-1, -1)
        onPositionChanged: m => {
            if (Math.abs(m.x - _at.x) + Math.abs(m.y - _at.y) < 4)
                return;
            _at = Qt.point(m.x, m.y);
            idleCursor.hidden = false;
            idleCursor.restart();
            ctl.show();
        }
        // (a word card up: the click puts it away instead)
        onClicked: view.lookupUp ? view.closeLookup() : view.act("play")
        Timer {
            id: idleCursor
            property bool hidden: true
            interval: 1500
            onTriggered: hidden = true
        }
    }

    // ---- anime: m3e-mpv's subtitle line, word card, mining, immersion tracking and Jimaku (PlayerView's parts) ----
    // SubStyle shrinks mpv's own text subtitles to nothing and SubLine draws the line in the scene (it follows
    // sub-pos, so it steps up over the controls too). A click on a word opens its card and pauses (a pause of the
    // lexicon's own, which resumes as the card closes); hovering a word opens nothing. Over the pointer area, so the
    // words get their clicks; under the controls.
    Loader {
        id: m3e
        anchors.fill: parent
        active: view.anime
        visible: !ytEnd.up && !view.mini
        sourceComponent: Item {
            readonly property alias hover: wordHover
            readonly property alias jimaku: jimaku
            readonly property alias subMemory: subMemory
            readonly property alias lex: lex
            readonly property alias mining: mining
            readonly property alias subs: subs
            readonly property alias card: wordCard
            M3.Lexicon {
                id: lex
                player: mp
            }
            M3.Mining {
                id: mining
                lex: lex
                player: mp
            }
            M3.SubStyle { player: mp }
            // the subtitle style (A4): size springs, the box fades (SubLine's own ColorFade)
            SpringValue {
                id: subSize
                target: TvAnime.subSizes[TvAnime.subSize].v
                stiffness: 500
                ratio: 0.85
                epsilon: 0.002
            }
            M3.SubLine {
                id: subs
                anchors.fill: parent
                // the settings sheet doesn't cover the line: it slides to the middle of what the sheet leaves (a
                // shift, not a narrower width: SubLine sizes its text by its width)
                transform: Translate { x: -ytSheet.cover / 2 }
                player: mp
                lex: lex
                sizeScale: subSize.value
                backdrop: TvAnime.subBacks[TvAnime.subBack].v
                activeTok: wordHover.open ? wordHover.tok : null
                onWordClicked: (tok, anchor, ctx) => {
                    // during a word walk a click moves the walk there
                    if (view.walking) {
                        view.walkTo(ctx.row, ctx.index);
                        return;
                    }
                    wordHover.wordClick(tok, anchor, ctx);
                }
            }
            M3.WordHover {
                id: wordHover
                lex: lex
            }
            M3.WordCard {
                id: wordCard
                anchors.fill: parent
                hover: wordHover
                lex: lex
                mining: mining
                line: subs
            }
            M3.Tracker { player: mp }
            M3.SubMemory {
                id: subMemory
                player: mp
                onNotice: (icon, label, bad) => TvState.say(label.replace(/^Subtitle  /, "Subtitle: "), icon)
            }
            // (the sheet's Subtitles page lists its files; its notices come up as TV's toasts)
            M3.Jimaku {
                id: jimaku
                player: mp
                subMemory: subMemory
                onNotice: (icon, label, bad) => TvState.say(label.replace(/^Jimaku  /, "Jimaku: ").replace("(Alt+j)", "in m3e-mpv (Alt+j)"), icon)
            }
        }
    }
    // a word's card is up (or opening)
    readonly property bool lookupUp: walking || !!m3e.item && (m3e.item.hover.open || !!m3e.item.hover._pending)
    // the controls (and Up next with them) make way for the card
    onLookupUpChanged: if (lookupUp) {
        ctl.cancel();
        ctl.shown = false;
    }
    function closeLookup() {
        if (walking)
            endWalk();
        else if (m3e.item)
            m3e.item.hover.close();
    }

    // ---- anime: the word walk (A5) ----
    // Up with the controls hidden pauses (the lexicon's own pause, which the card's close resumes) and puts the keys
    // on the line's first unknown or learning word; its card follows the keys. Left/Right step word to word (past
    // either end: the next line / the one before), Up = the line before, Down or OK = into the card (m3e-mpv's
    // WordCard keys: status, Mine, Confirm, meanings, glossary), Back steps out of the card, then ends the walk.
    // M mines the word, 1-4 set its status.
    property bool walking: false
    property bool inCard: false
    property var walkAt: null           // { r, i } on the line
    property string _walkAfter: ""      // "first" | "last": where the keys land once a sought line is cut
    function startWalk() {
        const w = m3e.item;
        if (!w || !w.subs.lineReady)
            return false;
        const list = w.subs.wordList();
        if (list.length === 0)
            return false;
        walking = true;
        w.lex.holdPause();
        inCard = false;
        _land("first");
        return true;
    }
    function endWalk() {
        const w = m3e.item;
        walking = false;
        inCard = false;
        walkAt = null;
        _walkAfter = "";
        cardTimer.stop();
        if (w) {
            w.card.keyLeave();
            w.subs.keyAt = null;
            w.hover.close();
            // a walk on a line with no card yet: hand the pause back too
            w.lex.releasePause();
        }
    }
    // the keys onto a word of the line: "first" = its first unknown/learning word (else its first word), "last"
    function _land(where) {
        const w = m3e.item;
        const list = w ? w.subs.wordList() : [];
        if (list.length === 0) {
            _walkAfter = where;
            return;
        }
        let pick = where === "last" ? list[list.length - 1] : list[0];
        if (where === "first") {
            const fresh = list.find(x => { const st = w.lex.statusOf(x.tok); return st === "unknown" || st === "learning"; });
            if (fresh)
                pick = fresh;
        }
        walkTo(pick.r, pick.i);
    }
    function walkTo(r, i) {
        if (!m3e.item)
            return;
        _walkAfter = "";
        inCard = false;
        m3e.item.card.keyLeave();
        walkAt = {r: r, i: i};
        m3e.item.subs.keyAt = walkAt;
        // the card follows after a short rest, so a run of presses doesn't look every word up
        cardTimer.restart();
    }
    Timer {
        id: cardTimer
        interval: 160
        onTriggered: {
            const w = m3e.item;
            if (!view.walking || !view.walkAt || !w)
                return;
            const info = w.subs.wordInfo(view.walkAt.r, view.walkAt.i);
            if (!info || w.hover.open && w.hover.tok && w.hover.tok.key === info.tok.key && w.hover.ctx && w.hover.ctx.row === view.walkAt.r && w.hover.ctx.index === view.walkAt.i)
                return;
            // (not wordClick: on the same word again it would close the card)
            w.hover._show({tok: info.tok, anchor: info.rect, ctx: info.ctx});
            w.hover.pinned = true;
        }
    }
    // to the next line (1) or the one before (-1); the keys land once it is cut
    function _walkLine(dir, where) {
        const w = m3e.item;
        cardTimer.stop();
        inCard = false;
        walkAt = null;
        if (w) {
            w.card.keyLeave();
            w.subs.keyAt = null;
        }
        _walkAfter = where;
        mp.command(["sub-seek", String(dir)]);
    }
    Connections {
        target: view.walking && m3e.item ? m3e.item.subs : null
        function onLineReadyChanged() {
            if (view._walkAfter !== "" && m3e.item.subs.lineReady)
                view._land(view._walkAfter);
        }
    }
    // the card let go another way (a click beside it): the walk ends with it
    Connections {
        target: view.walking && m3e.item ? m3e.item.hover : null
        function onOpenChanged() {
            if (!m3e.item.hover.open && !m3e.item.hover._pending && view.walking && view.walkAt && !cardTimer.running)
                view.endWalk();
        }
    }
    function walkKey(name) {
        const w = m3e.item;
        if (!w)
            return;
        if (inCard) {
            if (name === "back" || !w.card.key(name)) {
                w.card.keyLeave();
                inCard = false;
            }
            return;
        }
        if (name === "back") {
            endWalk();
            return;
        }
        const list = w.subs.wordList();
        const at = walkAt ? list.findIndex(x => x.r === walkAt.r && x.i === walkAt.i) : -1;
        if (name === "left" || name === "right") {
            const d = name === "right" ? 1 : -1;
            if (at < 0)
                _land(d > 0 ? "first" : "last");
            else if (at + d >= list.length)
                _walkLine(1, "first");
            else if (at + d < 0)
                _walkLine(-1, "last");
            else
                walkTo(list[at + d].r, list[at + d].i);
        } else if (name === "up") {
            _walkLine(-1, "first");
        } else if (name === "down" || name === "ok") {
            // the card is still on its way: open it now, then step in
            if (cardTimer.running) {
                cardTimer.stop();
                cardTimer.triggered();
            }
            if (w.card.keyEnter())
                inCard = true;
        }
    }
    // M and 1-4 on the walked word
    function walkLetter(k) {
        const w = m3e.item;
        const t = w && w.hover.open ? w.hover.tok : null;
        if (!t)
            return;
        if (k === "m") {
            const st = w.mining.state[t.term] || "";
            if (st === "" || st.startsWith("error"))
                w.mining.mine(t, w.hover.ctx);
        } else {
            w.lex.mark(t, ["unknown", "learning", "known", "ignored"][Number(k) - 1]);
        }
    }
    // m3e-mpv's Jimaku part (anime only)
    readonly property var jimaku: m3e.item ? m3e.item.jimaku : null

    // ---- anime: the subtitle track picked per part (A4), put back as each of its files loads ----
    readonly property string partKey: anime && item ? item.key || "" : ""
    property bool _subRestored: false
    function rememberSub(t) {
        TvAnime.setSubTrack(partKey, !t ? { off: true }
            : { lang: t.lang || "", title: t.title || "", ext: !!t["external-filename"] });
    }
    function restoreSub() {
        if (m3e.item && m3e.item.subMemory && m3e.item.subMemory.handledCurrentFile) {
            _subRestored = true;
            return;
        }
        const want = TvAnime.subTrackFor(partKey);
        const subs = mp.tracks.filter(t => t.type === "sub");
        if (!want || subs.length === 0)
            return;
        // (no match yet: a track that comes later, e.g. Jimaku's file, gets its chance)
        if (want.off) {
            _subRestored = true;
            mp.setProperty("sub-visibility", false);
            return;
        }
        // the same language, title and kind; else the same language and kind
        const t = subs.find(t => (t.lang || "") === want.lang && (t.title || "") === want.title && !!t["external-filename"] === want.ext)
            || subs.find(t => (t.lang || "") === want.lang && !!t["external-filename"] === want.ext);
        if (t) {
            _subRestored = true;
            mp.setProperty("sid", t.id);
            mp.setProperty("sub-visibility", true);
        }
    }
    Connections {
        target: view.anime ? mp : null
        function onTracksChanged() { if (!view._subRestored) view.restoreSub(); }
        function onEvent(name) { if (name === "start-file") view._subRestored = false; }
    }

    // buffering after a seek or a stall (the first load has TvPlayer's cover)
    LoadingIndicator {
        anchors.centerIn: parent
        width: 88
        height: 88
        contained: true
        containerColor: TvState.accentContainer
        color: TvState.onAccentContainer
        opacity: buffering.value
        visible: opacity > 0.01
        running: visible
        scale: 0.8 + 0.2 * buffering.value
    }
    SpringValue {
        id: buffering
        target: stall.on ? 1 : 0
        stiffness: 300
        ratio: 1
        epsilon: 0.005
    }
    Timer {
        id: stall
        property bool on: false
        readonly property bool waiting: mp.coreIdle && !mp.paused && !mp.idle && !mp.eofReached && mp.timePos > 0
        interval: 350
        running: waiting
        onTriggered: on = true
        onWaitingChanged: if (!waiting) on = false
    }

    // ---- the controls ----
    Item {
        id: ctl
        anchors.fill: parent

        property bool shown: false
        // the scrub position (seconds) the handle shows while keys move it; -1 = none (the handle follows mpv)
        property real scrub: -1
        readonly property real shownPos: scrub >= 0 ? scrub : mp.timePos
        // the block Up next stays clear of and keeps its scrim off (TvUpNext.hole)
        readonly property alias card: block

        function show() {
            // (not under the About & comments panel or the end screen, nor in the mini corner)
            if (ytPanel.up || ytEnd.up || view.walking || view.mini)
                return;
            shown = true;
            arm();
        }
        // hides a while after the last key while playing; paused, it stays (TvPlayer re-arms it)
        function arm() { hideTimer.restart(); }
        // one press moves 10 s; a held key speeds up (30 s, then 60 s); seeks once the keys rest
        property int _held: 0
        function step(dir, repeat) {
            if (mp.duration <= 0 || view.item && view.item.live)
                return;
            _held = repeat ? _held + 1 : 0;
            const by = _held > 20 ? 60 : _held > 6 ? 30 : 10;
            scrubTo((scrub >= 0 ? scrub : mp.timePos) + dir * by);
        }
        // true from the first step until the seek (or Back): the handle and the preview show the scrub spot
        property bool scrubbing: false
        function scrubTo(t) {
            scrubbing = true;
            scrub = Math.max(0, Math.min(mp.duration - 1, t));
            seekHold.stop();
            settle.restart();
            arm();
        }
        function commit() {
            settle.stop();
            scrubbing = false;
            if (scrub < 0)
                return;
            mp.command(["seek", String(scrub), "absolute+exact"]);
            seekHold.restart();
        }
        // Back mid-scrub: the video never moved, the handle goes back to it
        function cancel() {
            settle.stop();
            scrubbing = false;
            scrub = -1;
        }
        // a new file: no scrub carries over
        function reset() {
            cancel();
            seekHold.stop();
        }
        Timer {
            id: settle
            interval: 600
            onTriggered: ctl.commit()
        }
        // the handle stays at the scrub spot until mpv reports a time past the seek (no jump back to the old time)
        Timer {
            id: seekHold
            interval: 250
            repeat: true
            property int tries: 0
            onRunningChanged: if (running) tries = 0
            onTriggered: {
                if (++tries > 16 || Math.abs(mp.timePos - ctl.scrub) < 3) {
                    stop();
                    ctl.scrub = -1;
                }
            }
        }
        Timer {
            id: hideTimer
            interval: 4500
            // a pointer resting anywhere on the video doesn't hold them (it fills the screen); only one on the card
            readonly property bool pointerOn: pointer.containsMouse && pointer.mouseY >= block.restY - 24
            onTriggered: if (!mp.paused && ctl.scrub < 0 && !pointerOn && !ytSheet.up && !view.shelfUp) ctl.shown = false; else if (!mp.paused) restart()
        }
        Connections {
            target: mp
            // paused: the controls come up and stay (not for a word card's pause: the card is what to look at)
            function onPausedChanged() { if (mp.paused && mp.path !== "" && !view.lookupUp) ctl.show(); else ctl.arm(); }
        }

        // mpv's subtitle line steps up over the controls while they show; at rest it sits where an anime's
        // subtitle style puts it (A4)
        readonly property real subRest: view.anime ? TvAnime.subPlaces[TvAnime.subPlace].v : 100
        readonly property real subPos: {
            const top = view.clearTop >= 0 ? view.clearTop : shown ? block.restY : -1;
            return top >= 0 ? Math.min(subRest, Math.max(30, Math.floor((top - 16) / Math.max(1, view.height) * 100))) : subRest;
        }
        onSubPosChanged: if (mp.path !== "") mp.setProperty("sub-pos", subPos)

        SpringValue {
            id: tallK
            target: view.tall ? 1 : 0
            stiffness: 300
            ratio: 1
            epsilon: 0.002
        }
        SpringValue {
            id: vis
            target: ctl.shown ? 1 : 0
            stiffness: ctl.shown ? 380 : 600
            ratio: ctl.shown ? 0.85 : 1
            epsilon: 0.002
        }
        SpringValue {
            id: shelfK
            target: view.shelfUp ? 1 : 0
            stiffness: 380
            ratio: 0.85
            epsilon: 0.002
        }

        // solid M3E scrim behind the player controls
        Rectangle {
            anchors.fill: parent
            opacity: vis.value
            visible: opacity > 0.01
            color: Qt.alpha(Colors.scrim, 0.52)
        }

        // The scrub preview: the frame at the handle's spot, big in the middle of the space over the controls, with
        // the spot's time (and chapter) on a pill under it. Frames come from m3e-mpv's Thumbnailer, a second headless
        // core on the video stream (keyframe seeks, newest spot only); it opens with the video, so the first scrub
        // has a frame soon. A spinner holds the place until the first one.
        SpringValue {
            id: pv
            target: ctl.scrubbing && view.thumbSrc !== "" ? 1 : 0
            stiffness: pv.target > 0 ? 500 : 700
            ratio: pv.target > 0 ? 0.8 : 1
            epsilon: 0.002
        }
        // the video dims behind it, so the frame reads as the thing to look at
        Rectangle {
            anchors.fill: parent
            color: "black"
            opacity: 0.5 * pv.value
            visible: opacity > 0.01
        }
        Item {
            id: preview
            readonly property int pw: Math.round(Math.min(view.width * 0.4, 800))
            readonly property int ph: Math.round(pw / (thumb.aspect > 0 ? thumb.aspect : 16 / 9))
            width: pw
            height: ph + 16 + spot.height
            x: Math.round((parent.width - width) / 2)
            y: Math.max(24, Math.round((block.restY - height) / 2))
            opacity: pv.value
            scale: 0.9 + 0.1 * pv.value
            transformOrigin: Item.Bottom
            visible: opacity > 0.01

            Elevation {
                width: pic.width
                height: pic.height
                level: 3
                radius: pic.radius
            }
            ClippingRectangle {
                id: pic
                width: preview.pw
                height: preview.ph
                radius: Motion.shapeExtraLarge
                color: Qt.rgba(0, 0, 0, 0.6)
                M3.ThumbnailItem {
                    id: thumb
                    anchors.fill: parent
                    pixelWidth: preview.pw
                    file: view.thumbSrc
                }
                // only ask for frames while scrubbing
                Binding { target: thumb; property: "time"; value: ctl.scrub; when: ctl.scrubbing; restoreMode: Binding.RestoreNone }
                LoadingIndicator {
                    anchors.centerIn: parent
                    width: 64
                    height: 64
                    color: TvState.accent
                    opacity: thumb.hasImage ? 0 : 1
                    visible: opacity > 0.01 && preview.visible
                    running: visible
                    Behavior on opacity { Fade {} }
                }
            }
            // the spot: its time, and its chapter
            Rectangle {
                id: spot
                anchors.horizontalCenter: pic.horizontalCenter
                y: preview.ph + 16
                width: Math.min(preview.pw, spotText.implicitWidth + 48)
                height: 48
                radius: height / 2
                color: TvState.accent
                StyledText {
                    id: spotText
                    x: 24
                    width: parent.width - 48
                    anchors.verticalCenter: parent.verticalCenter
                    role: "titleMedium"
                    emphasized: true
                    color: TvState.onAccent
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    horizontalAlignment: Text.AlignHCenter
                    jp: /[぀-ヿ一-鿿]/.test(text)
                    readonly property int ch: view.chapterAt(ctl.shownPos)
                    text: view.fmt(ctl.shownPos) + (ch >= 0 ? "  ·  " + view.chapters[ch].title : "")
                }
            }
        }

        // title + channel, the seek bar, the buttons; rises 24 px as it shows
        Rectangle {
            id: block
            color: "transparent"
            radius: 0
            x: TvMetrics.safeX
            width: parent.width - 2 * TvMetrics.safeX
            height: col.height
            readonly property real restY: parent.height - 48 - height
            y: restY + 24 * (1 - vis.value) - 24 * shelfK.value
            opacity: vis.value * (1 - shelfK.value)
            visible: opacity > 0.01

            Column {
                id: col
                width: parent.width
                spacing: 0

                StyledText {
                    width: Math.min(parent.width, 1400)
                    role: "headlineMedium"
                    preset: "editorial"
                    emphasized: true
                    jp: /[぀-ヿ一-鿿]/.test(text)
                    color: "white"
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    // (an episode is "<show> · <episode>": the show goes on the line under it)
                    text: view.anime && view.item && view.title.startsWith(view.item.title + " · ")
                        ? view.title.slice(view.item.title.length + 3) : view.title || mp.title
                }
                Item { width: 1; height: 12 }
                // the channel: its avatar and name. Up from the bar focuses it (zone "channel": an accent pill grows
                // behind it, 1.1 from its left end, a chevron comes in); OK opens the channel's page over the paused video
                Item {
                    id: chanLine
                    readonly property bool _focus: ctl.shown && view.zone === "channel"
                    readonly property string cid: view.item ? view.item.channelId || "" : ""
                    visible: chName.text !== ""
                    width: chanRow.width
                    height: 48
                    z: _focus ? 2 : 0
                    SpringValue {
                        id: chanGrow
                        target: chanLine._focus ? (TvState.pressing ? TvMetrics.pressScale : TvMetrics.focusScale) : 1
                        stiffness: 800
                        ratio: 0.6
                        epsilon: 0.0005
                    }
                    SpringValue {
                        id: chanOn
                        target: chanLine._focus ? 1 : 0
                        stiffness: 600
                        ratio: 0.8
                        epsilon: 0.002
                    }
                    transform: Scale {
                        origin.x: 0
                        origin.y: chanLine.height / 2
                        xScale: chanGrow.value
                        yScale: chanGrow.value
                    }
                    Rectangle {
                        x: -6
                        width: chanRow.width + 6 + 16 + 30 * chanOn.value
                        height: parent.height
                        radius: height / 2
                        color: TvState.accent
                        opacity: chanOn.value
                        visible: opacity > 0.01
                    }
                    Icon {
                        x: chanRow.width + 2 + 8 * chanOn.value
                        anchors.verticalCenter: parent.verticalCenter
                        name: "chevron_right"
                        size: 26
                        color: TvState.onAccent
                        opacity: chanOn.value
                        visible: opacity > 0.01
                    }
                    Row {
                        id: chanRow
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12
                        ClippingRectangle {
                            id: avatar
                            readonly property string src: { TvYouTube.thumbsRev; return chanLine.cid ? TvYouTube.thumbOf("ch-" + chanLine.cid) : ""; }
                            width: 40
                            height: 40
                            radius: width / 2
                            color: Qt.rgba(1, 1, 1, 0.2)
                            visible: src !== ""
                            Image {
                                anchors.fill: parent
                                source: avatar.src
                                sourceSize.width: 80
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                            }
                        }
                        StyledText {
                            id: chName
                            anchors.verticalCenter: parent.verticalCenter
                            role: "titleMedium"
                            emphasized: chanLine._focus
                            color: chanLine._focus ? TvState.onAccent : Qt.rgba(1, 1, 1, 0.85)
                            // an anime: the show
                            text: !view.item ? "" : view.anime ? view.item.title || "" : view.item.channel || ""
                        }
                    }
                    HoverHandler {
                        cursorShape: Qt.PointingHandCursor
                        onPointChanged: if (hovered && chanLine.cid !== "" && !chanLine._focus) {
                            view.zone = "channel";
                            ctl.show();
                        }
                    }
                    TapHandler {
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: if (chanLine.cid !== "") TvState.channelOf(view.item)
                    }
                }
                Item { width: 1; height: 28 }

                // times at the bar's ends: where it is (the scrub spot while scrubbing) on the left, the length on
                // the right; LIVE for a stream. The left slot is as wide as the length's text, so the bar doesn't
                // shift as digits change
                Item {
                    width: parent.width
                    height: 44
                    StyledText {
                        id: lenProbe
                        visible: false
                        role: "titleMedium"
                        preset: bar.live ? "live" : "clock"
                        emphasized: true
                        text: bar.live ? "LIVE" : view.fmt(mp.duration).replace(/\d/g, "0")
                    }
                    StyledText {
                        id: times
                        width: lenProbe.implicitWidth
                        anchors.verticalCenter: parent.verticalCenter
                        role: "titleMedium"
                        preset: bar.live ? "live" : "clock"
                        emphasized: ctl.scrub >= 0 || bar.live
                        color: "white"
                        text: bar.live ? "LIVE" : view.fmt(ctl.shownPos)
                    }
                    StyledText {
                        id: total
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        width: bar.live ? 0 : lenProbe.implicitWidth
                        horizontalAlignment: Text.AlignRight
                        role: "titleMedium"
                        preset: "clock"
                        color: Qt.rgba(1, 1, 1, 0.7)
                        visible: !bar.live
                        text: view.fmt(mp.duration)
                    }

                // the seek bar: an M3E slider; thin at rest, thick with the handle and its gaps while the keys are on it
                Item {
                    id: bar
                    x: times.width + 24
                    width: parent.width - x - (total.width > 0 ? total.width + 24 : 0)
                    height: 44
                    readonly property bool focused: ctl.shown && view.zone === "seek"
                    readonly property bool live: !!view.item && !!view.item.live
                    readonly property real frac: mp.duration > 0 ? Math.max(0, Math.min(1, ctl.shownPos / mp.duration)) : 0
                    SpringValue {
                        id: thick
                        target: bar.focused ? 1 : 0
                        stiffness: 700
                        ratio: 0.8
                        epsilon: 0.002
                    }
                    readonly property real trackH: 8 + 8 * thick.value
                    readonly property real gap: 6 * thick.value
                    readonly property real handleW: 4
                    readonly property real hx: Math.round(frac * width)
                    // the track stops short of the handle on both sides
                    readonly property real cutL: hx - handleW * thick.value / 2 - gap
                    readonly property real cutR: hx + handleW * thick.value / 2 + gap
                    // where mpv's buffer (from the playing spot on) ends
                    readonly property real bufX: {
                        let end = 0;
                        for (const r of mp.cacheRanges)
                            if (r.start <= mp.timePos + 1 && r.end > end)
                                end = r.end;
                        return mp.duration > 0 ? Math.min(width, end / mp.duration * width) : 0;
                    }
                    // one piece per chapter, 4 px apart (the whole bar without chapters); the chapter under the handle
                    // springs thicker
                    readonly property int current: view.chapterAt(ctl.shownPos)
                    readonly property var pieces: view.chapters.length > 0 && !live
                        ? view.chapters.map(c => [c.start / mp.duration, c.end / mp.duration]) : [[0, 1]]
                    readonly property var marks: mp.duration > 0
                        ? view.skipSegs.map(s => ({ a: s.start / mp.duration, b: Math.min(s.end, mp.duration) / mp.duration, auto: !!view.autoSkip[s.category] })) : []

                    Repeater {
                        model: bar.pieces
                        Item {
                            id: piece
                            required property var modelData
                            required property int index
                            readonly property bool first: index === 0
                            readonly property bool last: index === bar.pieces.length - 1
                            x: Math.round(modelData[0] * bar.width) + (first ? 0 : 2)
                            width: Math.max(0, Math.round(modelData[1] * bar.width) - (last ? 0 : 2) - x)
                            height: bar.height
                            SpringValue {
                                id: grow
                                target: bar.pieces.length > 1 && piece.index === bar.current ? 1 : 0
                                stiffness: 500
                                ratio: 0.8
                                epsilon: 0.002
                            }
                            readonly property real h: bar.trackH + (4 + 2 * thick.value) * grow.value
                            // the handle's cuts in this piece's own coordinates
                            readonly property real cl: Math.min(width, Math.max(0, bar.cutL - x))
                            readonly property real cr: Math.min(width, Math.max(0, bar.cutR - x))

                            // inactive (after the handle)
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                x: piece.cr
                                width: piece.width - x
                                height: piece.h
                                radius: Math.min(height, width) / 2
                                color: Qt.rgba(1, 1, 1, 0.28)
                                visible: width >= 1
                            }
                            // buffered
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                x: piece.cr
                                width: Math.max(0, Math.min(piece.width, bar.bufX - piece.x) - x)
                                height: piece.h
                                radius: Math.min(height, width) / 2
                                color: Qt.rgba(1, 1, 1, 0.42)
                                visible: !bar.live && width >= 1
                            }
                            // active (shrinks to nothing next to the handle instead of crossing its gap)
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: piece.cl
                                height: piece.h
                                radius: Math.min(height, width) / 2
                                color: TvState.accent
                                visible: !bar.live && width >= 1
                            }
                            // SponsorBlock spans over the track (secondary: the tab's tertiary is the played part);
                            // the auto-skipped kinds a little dimmer. Each stops short of the handle like the track
                            Repeater {
                                model: bar.live ? [] : bar.marks
                                Item {
                                    id: mark
                                    required property var modelData
                                    readonly property real a: Math.max(0, Math.round(modelData.a * bar.width) - piece.x)
                                    readonly property real b: Math.min(piece.width, Math.round(modelData.b * bar.width) - piece.x)
                                    anchors.fill: parent
                                    visible: b - a >= 1
                                    opacity: modelData.auto ? 0.7 : 1
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        x: mark.a
                                        width: Math.max(0, Math.min(mark.b, piece.cl) - x)
                                        height: piece.h
                                        radius: Math.min(height, width) / 2
                                        color: Colors.secondary
                                        visible: width >= 1
                                    }
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        x: Math.max(mark.a, piece.cr)
                                        width: Math.max(0, mark.b - x)
                                        height: piece.h
                                        radius: Math.min(height, width) / 2
                                        color: Colors.secondary
                                        visible: width >= 1
                                    }
                                }
                            }
                        }
                    }
                    // the highlight: a dot over the track
                    Rectangle {
                        readonly property real hx: mp.duration > 0 ? Math.round(view.highlight / mp.duration * bar.width) : 0
                        anchors.verticalCenter: parent.verticalCenter
                        x: hx - width / 2
                        width: bar.trackH + 6
                        height: width
                        radius: width / 2
                        color: Colors.secondary
                        // it steps aside while the handle passes over it
                        opacity: !bar.live && view.highlight >= 0 && Math.abs(hx - bar.hx) > width ? 1 : 0
                        visible: opacity > 0.01
                        Behavior on opacity { Fade {} }
                    }
                    // the handle: a tall thin pill
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        x: bar.hx - width / 2
                        width: bar.handleW
                        height: 44 * thick.value
                        radius: width / 2
                        color: TvState.accent
                        opacity: thick.value
                        visible: !bar.live && opacity > 0.01
                    }
                }
                }
                // the chapter under the handle, centred under the bar (its line stays, so nothing jumps)
                SwapText {
                    x: bar.x
                    width: bar.width
                    height: 28
                    horizontalAlignment: Text.AlignHCenter
                    role: "titleMedium"
                    color: Qt.rgba(1, 1, 1, 0.85)
                    jp: /[぀-ヿ一-鿿]/.test(text)
                    elide: Text.ElideRight
                    maximumLineCount: 1
                    value: bar.current >= 0 && !bar.live ? view.chapters[bar.current].title : ""
                }
                Item { width: 1; height: 16 }

                // the buttons in YouTube TV's three groups: account left, transport centred, settings right
                Item {
                    width: parent.width
                    height: 72
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 16
                        Repeater { model: view.buttons.filter(b => b.group === "left"); delegate: ctlButton }
                    }
                    Row {
                        anchors.centerIn: parent
                        spacing: 24
                        Repeater { model: view.buttons.filter(b => b.group === "mid"); delegate: ctlButton }
                    }
                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 16
                        Repeater { model: view.buttons.filter(b => b.group === "right"); delegate: ctlButton }
                    }
                    Component {
                        id: ctlButton
                        TvBarButton {
                            required property var modelData
                            icon: modelData.icon
                            big: !!modelData.big
                            off: !!modelData.off
                            filled: !modelData.toggle || !!modelData.on
                            tonal: !!modelData.on
                            focused: ctl.shown && view.zone === "buttons" && view.buttons[view.button].key === modelData.key
                            accentFocus: true
                            onClicked: {
                                view.zone = "buttons";
                                view.buttonKey = modelData.key;
                                view.act(modelData.key);
                            }
                        }
                    }
                }

                // subtle bottom cue: click or press Down from the buttons to open the shelf
                Item {
                    visible: view.hasShelf
                    width: parent.width
                    height: 32
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        spacing: 4
                        opacity: moreHover.hovered ? 0.95 : 0.65
                        Behavior on opacity { Fade { speed: "fast" } }
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "expand_more"
                            size: 20
                            color: "white"
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "labelLarge"
                            preset: "badge"
                            color: "white"
                            text: view.anime ? "Episodes" : "More videos"
                        }
                    }
                    HoverHandler {
                        id: moreHover
                        cursorShape: Qt.PointingHandCursor
                    }
                    TapHandler {
                        gesturePolicy: TapHandler.WithinBounds
                        onTapped: view.downPressed()
                    }
                }
            }
        }

        // The SponsorBlock pill, bottom left: "Undo" after an auto-skip (5 s, a bar under the label runs them down),
        // "Skip <kind>" while an offered segment plays (an anime's chapters: "Skip opening", "Next episode" at the
        // ending). It sits over the title while the controls show and drops to
        // the bottom edge when they hide. TvBarButton's look: 56 px, surface_container_high at 85 %; with the keys on
        // it (zone "pill") the tab's accent, 1.1, level 3. Its width springs; the content is pinned to the left pad
        // and the pill clips, so a new label never spills past the ends.
        Item {
            id: sbPill
            // the last pill's content stays while it leaves
            property var shownPill: null
            readonly property var cur: view.pillShown ? view.skipPill : null
            onCurChanged: {
                if (!cur)
                    return lifeRun.stop();
                if (cur !== shownPill && cur.mode === "skipped")
                    lifeRun.restart();
                shownPill = cur;
            }
            readonly property bool skipped: !!shownPill && shownPill.mode === "skipped"
            readonly property bool next: !skipped && !!shownPill && shownPill.seg.category === "ending" && view.hasNext
            readonly property string kind: shownPill ? view.segNames[shownPill.seg.category] || "segment" : ""
            readonly property bool focused: ctl.shown && view.zone === "pill"

            SpringValue {
                id: pillIn
                target: sbPill.cur ? 1 : 0
                stiffness: pillIn.target > 0 ? 500 : 700
                ratio: pillIn.target > 0 ? 0.75 : 1
                epsilon: 0.002
            }
            SpringValue {
                id: pillW
                target: pillRow.implicitWidth + 2 * 24
                stiffness: 600
                ratio: 0.8
                epsilon: 0.3
            }
            SpringValue {
                id: pillGrow
                target: sbPill.focused ? TvMetrics.focusScale : 1
                stiffness: 800
                ratio: 0.6
                epsilon: 0.0005
            }

            x: TvMetrics.safeX
            width: pillW.value
            height: 56
            // over the title while the controls show, else by the bottom edge
            readonly property real lowY: parent.height - 48 - height
            readonly property real highY: block.restY - 24 - height
            y: lowY + (highY - lowY) * vis.value + 16 * (1 - pillIn.value)
            opacity: pillIn.value
            scale: (0.9 + 0.1 * pillIn.value) * pillGrow.value
            transformOrigin: Item.Left
            visible: opacity > 0.01

            Elevation {
                anchors.fill: parent
                level: sbPill.focused ? 3 : 0
                radius: height / 2
            }
            ClippingRectangle {
                id: pillBg
                anchors.fill: parent
                radius: height / 2
                readonly property bool lit: sbPill.focused
                readonly property color fg: lit ? TvState.onAccent : Colors.on_surface
                color: lit ? TvState.accent : Qt.alpha(Colors.surface_container_high, 0.85)
                Behavior on color { ColorFade {} }

                StateLayer {
                    tint: pillBg.fg
                    hovered: pillHover.hovered
                    pressed: pillTap.pressed
                }
                Row {
                    id: pillRow
                    x: 24
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12
                    Icon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: sbPill.skipped ? "undo" : "skip_next"
                        size: 24
                        color: pillBg.fg
                    }
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "titleMedium"
                        emphasized: true
                        color: pillBg.fg
                        text: sbPill.skipped ? "Undo" : sbPill.next ? "Next episode" : "Skip " + sbPill.kind
                    }
                    // after an auto-skip: what went
                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        role: "titleMedium"
                        color: Qt.alpha(pillBg.fg, 0.75)
                        visible: sbPill.skipped
                        text: "Skipped " + sbPill.kind
                    }
                }
                // the 5 s Undo window running down along the bottom
                Rectangle {
                    id: lifeBar
                    anchors.bottom: parent.bottom
                    height: 4
                    property real frac: 1
                    width: parent.width * frac
                    color: pillBg.fg
                    opacity: 0.35
                    visible: sbPill.skipped && lifeRun.running
                    NumberAnimation on frac {
                        id: lifeRun
                        running: false
                        from: 1
                        to: 0
                        duration: pillLife.interval
                    }
                }
            }
            HoverHandler {
                id: pillHover
                cursorShape: Qt.PointingHandCursor
            }
            TapHandler {
                id: pillTap
                gesturePolicy: TapHandler.WithinBounds
                onTapped: view.pillAct()
            }
        }
    }

    // the settings sheet, over the controls
    TvYtSheet {
        id: ytSheet
        view: view
        // closing hands the keys back to the buttons, on the tune button
        onUpChanged: if (!up) ctl.show()
    }

    // About & comments (Up next's tabs open it); closing brings the controls back on the seek bar
    TvYtPanel {
        id: ytPanel
        view: view
        // (once the video has grown most of the way back, so they don't draw over the shrunken frame)
        property bool _back: false
        onUpChanged: if (!up) {
            view.zone = "seek";
            _back = true;
        }
        onSideChanged: if (_back && side < 0.3) {
            _back = false;
            ctl.show();
        }
    }

    // the end screen: the controls and the sheet make way; it waits while the About panel is up
    TvYtEnd {
        id: ytEnd
        view: view
        ended: view.ended
        blocked: ytPanel.up
        items: view.nextItems
        onPick: i => view.pickRequested(i)
        onReplay: {
            mp.command(["seek", "0", "absolute"]);
            mp.setProperty("pause", false);
            view.zone = "seek";
            _back = true;
        }
        // a replay: the controls come back on the seek bar once the video has grown most of the way back
        property bool _back: false
        onUpChanged: {
            if (up) {
                ctl.cancel();
                ctl.shown = false;
                ytSheet.close();
            }
        }
        onSideChanged: if (_back && side < 0.3) {
            _back = false;
            ctl.show();
        }
    }

    function fmt(s) {
        s = Math.max(0, Math.floor(s || 0));
        const h = Math.floor(s / 3600), m = Math.floor(s / 60) % 60, sec = s % 60;
        const mm = h > 0 && m < 10 ? "0" + m : "" + m;
        return (h > 0 ? h + ":" : "") + mm + ":" + (sec < 10 ? "0" : "") + sec;
    }
}
