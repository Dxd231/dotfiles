pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// TV's YouTube: the shared worker scripts/youtube.py (yt-dlp signed in with LibreWolf's cookies;
// the only account writes are Like, Watch later and Subscribe, below).
// Continue watching = videos played part-way in TV's player (TV's own positions, <state>/tv-yt-pos.json, saved by
// Ui/TvYtView; Play starts there: startFor), loaded each time TV shows, then the ones YouTube's history has part-way (watched elsewhere: the browser,
// the phone; Resume starts at YouTube's position). The history is fetched on show too, at most every 5 minutes. The feeds (subscriptions, recommended, watch later, history, playlists) load
// when the YouTube section opens, at most every 5 minutes. Search keeps the last queries in <state>/tv-yt-searches.json; the last feeds are kept in
// <cache>/tv/yt-feeds.json and shown at once on a cold start.
// Thumbnails come in after the lists (worker events), coalesced into one update. A video YouTube itself has
// progress for (the red bar under its thumbnail, any feed) shows it, and Resume starts there, unless TV has its
// own position for the video.
// The subscribed channels (the YouTube page's strip, avatars) load with the feeds; `strip` keeps YouTube's
// own order ("Most relevant") and marks the ones with a video not looked at yet (`fresh`: per channel, the ids
// seen when it was last picked, kept in <state>/tv-yt-seen.json; ids, since the flat feeds' upload times are only
// "2 hours ago" parsed at fetch time and drift). Picking a channel loads its latest uploads (channelItems).
Singleton {
    id: yt

    property var continueItems: []
    property var subs: []
    property var rec: []
    property var later: []
    property var history: []
    property var playlists: []
    // the subscribed channels: { id, title, thumb, thumbKey }, in YouTube's order
    property var channels: []
    property bool loaded: false
    // "" fine, "signed_out" (no YouTube cookies in LibreWolf), else the worker's error
    property string status: ""
    property real _at: 0
    // the LibreWolf profile the worker signs in with ("none" = signed out); the player's yt-dlp gets the same
    property string cookies: ""
    // what the player asks yt-dlp for: ≤1080p and no AV1 (this GPU has no AV1 decoder)
    // ≤1080p, no AV1; whole-file streams before DASH pieces (a long past stream's pieces run to thousands of URLs,
    // more than mpv's ytdl hook can parse); a stream that is live now has only HLS, which `best` takes
    // the player's settings sheet lowers the cap (quality: a height, 0 = Auto = 1080); it holds for the next videos
    // until TV is left (TvState.shown)
    property int quality: 0
    readonly property string format: formatFor(quality)
    function formatFor(h) {
        const c = "[height<=?" + (h > 0 ? h : 1080) + "]";
        return "bestvideo" + c + "[vcodec!^=av01][protocol=https]+bestaudio[protocol=https]/bestvideo" + c + "[vcodec!^=av01]+bestaudio/best" + c;
    }
    Connections {
        target: TvState
        function onShownChanged() { if (!TvState.shown) yt.quality = 0; }
    }
    // the playback speed, kept for the next videos (<state>/tv-yt-prefs.json)
    property real speed: 1
    function setSpeed(s) {
        speed = s;
        _savePrefs();
    }
    // a stream's chat over the video (TvDanmaku), on until switched off in the settings sheet; kept too
    property bool danmaku: true
    function setDanmaku(on) {
        danmaku = on;
        _savePrefs();
    }
    // the end screen counts down to the next video and plays it (TvYtEnd); kept too
    property bool autoplay: true
    function setAutoplay(on) {
        autoplay = on;
        _savePrefs();
    }
    function _savePrefs() { prefsFile.setText(JSON.stringify({ speed: yt.speed, danmaku: yt.danmaku, autoplay: yt.autoplay })); }
    FileView {
        id: prefsFile
        path: Paths.state + "/tv-yt-prefs.json"
        printErrors: false
        onLoaded: {
            try {
                const o = JSON.parse(text());
                if (o.speed >= 0.25 && o.speed <= 4)
                    yt.speed = o.speed;
                if (typeof o.danmaku === "boolean")
                    yt.danmaku = o.danmaku;
                if (typeof o.autoplay === "boolean")
                    yt.autoplay = o.autoplay;
            } catch (e) {}
        }
    }
    // what the settings sheet offers for a video (youtube.py `options`): { heights: [1080, 720…], captions: [{ key,
    // lang, name, kind: manual|auto }] }; null on a failure
    function optionsFor(url, done) {
        worker.request({ op: "options", url: url, format: yt.format }, r => done(r && r.heights ? r : null));
    }
    // one of those caption tracks as a file ("" on a failure)
    function captionFor(vid, key, done) {
        worker.request({ op: "caption", vid: vid, key: key }, r => done(r && r.path ? r.path : ""));
    }
    // ---- danmaku: a stream's chat (youtube.py `chat`), one at a time ----
    // chatOpen answers "live" | "replay" | "" (none); then chatMessages(vid, msgs) / chatEnded(vid) come while it runs
    signal chatMessages(string vid, var msgs)
    signal chatEnded(string vid)
    property bool _chatting: false
    function chatOpen(vid, pos, run, done) {
        _chatting = true;
        worker.request({ op: "chat", vid: vid, pos: pos, run: run }, r => done(r && r.mode ? r.mode : ""));
    }
    // where the player is (seek = it jumped; the replay starts again there), run = false holds the chat; it also
    // keeps the worker up while a stream plays with no other asks
    function chatPos(pos, seek, run) { worker.request({ op: "chatpos", pos: pos, seek: seek, run: run }, () => {}); }
    function chatStop() {
        if (!_chatting)
            return;
        _chatting = false;
        worker.request({ op: "chatstop" }, () => {});
    }

    // ---- search ----
    property string query: ""
    property var results: []
    property bool searching: false
    property string searchError: ""
    property var recent: []

    LineWorker {
        id: worker
        command: ["python3", "-I", Quickshell.shellDir + "/../scripts/youtube.py"]
        waitReady: true
        // kept up while TV shows: a new worker reads the browser's cookies again (seconds)
        lingerMs: TvState.shown ? 900000 : 120000
        onEvent: o => {
            if (o.ready && o.cookies)
                yt.cookies = o.cookies;
            if (o.chat) {
                if (o.msgs)
                    yt.chatMessages(o.chat, o.msgs);
                else if (o.end)
                    yt.chatEnded(o.chat);
                return;
            }
            if (o.thumb && o.path) {
                yt._thumbs[o.thumb] = "file://" + o.path;
                thumbTick.restart();
            }
        }
    }

    // ---- Play without the wait ----
    // the worker resolves a video for mpv's ytdl hook ahead of Play (youtube.py `stream`, tv/scripts/ytdl_fast.py):
    // a card held in focus, the player's next video (the details page's `video` lookup is the same one). One at a time; the newest ask wins.
    property string _streamBusy: ""
    property string _streamNext: ""
    property var _streamDone: ({})
    function prefetch(url) {
        if (!url || !/youtu/.test(url) || /[?&]list=/.test(url) && !/watch/.test(url))
            return;
        if (_streamDone[url] && Date.now() - _streamDone[url] < 900000)
            return;
        if (_streamBusy !== "") {
            if (url !== _streamBusy)
                _streamNext = url;
            return;
        }
        _streamBusy = url;
        worker.request({ op: "stream", url: url, format: yt.format }, r => {
            if (r && r.ok)
                yt._streamDone[url] = Date.now();
            yt._streamBusy = "";
            const next = yt._streamNext;
            yt._streamNext = "";
            if (next !== "")
                yt.prefetch(next);
        });
    }
    // the video's own Japanese subtitles as a file (youtube.py `subs`; "" when it has none): TvPlayer adds it, so
    // m3e-mpv's transcript and mining work on YouTube as on a local episode
    function subsFor(url, done) {
        worker.request({ op: "subs", url: url, format: yt.format }, r => done(r && r.path ? r.path : ""));
    }
    // the video's SponsorBlock segments (youtube.py `segments`): [{ start, end, category, action: skip|poi, uuid }]
    function segmentsFor(vid, done) {
        worker.request({ op: "segments", vid: vid }, r => done(r && r.segments ? r.segments : []));
    }

    // ---- the account: Like and Watch later (youtube.py `account`/`like`/`save`; the only writes TV makes) ----
    // acct[vid] = { liked, saved } once read (missing = not known yet: the buttons stay dimmed). A press applies at
    // once and reverts with a toast if YouTube refuses. YouTube's Watch later read lags a write by half a minute or
    // more (checked 2026-11-14), so TV's own writes win over a read for 10 minutes.
    property var acct: ({})
    property var _wrote: ({})
    function _setAcct(vid, o) {
        const a = Object.assign({}, acct);
        a[vid] = Object.assign({}, a[vid] || {}, o);
        acct = a;
    }
    function accountFor(vid) {
        if (!vid || cookies === "none")
            return;
        worker.request({ op: "account", vid: vid }, r => {
            if (!r || r.error)
                return;
            const w = yt._wrote[vid] || {}, o = { liked: r.liked, saved: r.saved };
            for (const k in w)
                if (Date.now() - w[k].at < 600000)
                    o[k] = w[k].on;
            yt._setAcct(vid, o);
        });
    }
    function setLiked(vid, on) { _write(vid, "liked", "like", on); }
    function setSaved(vid, on) { _write(vid, "saved", "save", on); }
    function _write(vid, field, op, on) {
        const was = (acct[vid] || {})[field];
        if (was === undefined || was === on)
            return;
        _setAcct(vid, { [field]: on });
        const w = Object.assign({}, _wrote[vid] || {});
        w[field] = { on: on, at: Date.now() };
        _wrote[vid] = w;
        worker.request({ op: op, vid: vid, on: on }, r => {
            if (r && !r.error) {
                if (field === "saved") {
                    TvState.say(on ? "Saved to Watch later" : "Removed from Watch later", on ? "bookmark_added" : "bookmark_remove");
                    yt._reloadFeed("later");
                } else {
                    TvState.say(on ? "Liked" : "Like removed", "thumb_up");
                }
                return;
            }
            delete yt._wrote[vid][field];
            yt._setAcct(vid, { [field]: was });
            TvState.say(r && r.error === "signed_out" ? "Sign in to YouTube in LibreWolf first"
                : field === "saved" ? "Couldn't change Watch later" : "Couldn't change the like", "error");
        });
    }
    function _reloadFeed(prop) {
        worker.request({ op: "feed", feed: prop, n: 30 }, r => {
            if (r && r.items) {
                yt[prop] = r.items.map(v => yt._item(v));
                yt._raw[prop] = r.items;
                feedSave.restart();
            }
        });
    }
    function loadLive(done) {
        worker.request({ op: "live", n: 20 }, r => {
            if (done)
                done(r && r.items ? r.items.map(v => yt._item(v)) : []);
        });
    }

    // a YouTube card that keeps the focus for a moment
    Timer {
        id: dwell
        interval: 900
        onTriggered: {
            const it = TvState.item;
            if (TvState.shown && !TvState.playerOpen && it && it.kind === "youtube" && !it.playlist && it.url && !it.live && !it.upcoming)
                yt.prefetch(it.url);
        }
    }
    Connections {
        target: TvState
        function onItemChanged() { dwell.restart(); }
    }

    // ---- loading ----
    function refresh() {
        worker.request({ op: "continue", n: 14 }, r => {
            if (r && r.items)
                yt.continueItems = r.items.map(v => yt._video(v));
        });
        if (!loaded && Date.now() - _histAt > 300000) {
            _histAt = Date.now();
            worker.request({ op: "feed", feed: "history", n: 30 }, r => {
                if (r && r.items)
                    yt.history = r.items.map(v => yt._item(v));
            });
        }
    }
    property real _histAt: 0
    // TV's own part-watched videos, then YouTube's (history, started and not finished), newest first each
    readonly property var resumeItems: {
        const own = continueItems, seen = {};
        own.forEach(v => seen[v.vid] = true);
        const theirs = history.filter(v => !seen[v.vid] && v.start > 0 && v.progress > 0.03 && v.progress < 0.95);
        return own.concat(theirs).slice(0, 14);
    }
    // a retry from the status card: the card steps aside while the feeds load again
    property bool retrying: false
    function refreshFeeds(force) {
        if (!force && loaded && Date.now() - _at < 300000)
            return;
        _at = Date.now();
        retrying = force && status !== "";
        const feeds = { subs: "subs", rec: "rec", later: "later", history: "history", playlists: "playlists" };
        let left = Object.keys(feeds).length;
        worker.request({ op: "channels", n: 200 }, r => {
            if (r && r.channels) {
                yt.channels = r.channels.map(c => yt._channel(c));
                yt._raw.channels = r.channels;
                feedSave.restart();
            }
        });
        for (const prop in feeds)
            worker.request({ op: "feed", feed: feeds[prop], n: prop === "playlists" ? 40 : 30 }, r => {
                if (r && r.items) {
                    yt[prop] = r.items.map(v => yt._item(v));
                    yt._raw[prop] = r.items;
                }
                else if (r && r.error && prop === "subs")
                    yt.status = r.error;
                if (r && r.items && prop === "subs")
                    yt.status = "";
                if (--left === 0) {
                    yt.loaded = true;
                    yt._seedSeen();
                    yt.retrying = false;
                    feedSave.restart();
                }
            });
    }
    // ---- Recommended: a fresh batch (OK on its chip), and more of it as the grid nears its end ----
    // YouTube's home feed is reshuffled on each lookup: a longer lookup brings new videos past the ones shown,
    // which are appended (the ones already shown are dropped from it); none new = the end
    property bool recBusy: false
    property bool recEnd: false
    // a fresh batch replacing the shown one (not moreRec's append): the page shows a loading indicator meanwhile
    property bool recFresh: false
    function reloadRec(done) {
        if (recBusy)
            return;
        recBusy = true;
        recFresh = true;
        recEnd = false;
        worker.request({ op: "feed", feed: "rec", n: 30 }, r => {
            yt.recBusy = false;
            const ok = !!(r && r.items && r.items.length);
            if (ok) {
                yt.rec = r.items.map(v => yt._item(v));
                yt._raw.rec = r.items;
                feedSave.restart();
            }
            yt.recFresh = false;
            if (done)
                done(ok);
        });
    }
    function moreRec() {
        if (recBusy || recEnd || !loaded)
            return;
        recBusy = true;
        const have = {};
        for (const x of rec)
            have[x.key] = true;
        worker.request({ op: "feed", feed: "rec", n: rec.length + 30 }, r => {
            yt.recBusy = false;
            const fresh = (r && r.items || []).filter(v => !have[yt._item(v).key]);
            if (fresh.length === 0) {
                yt.recEnd = true;
                return;
            }
            yt.rec = yt.rec.concat(fresh.map(v => yt._item(v)));
            yt._raw.rec = (yt._raw.rec || []).concat(fresh);
        });
    }

    // the last feeds on disk, shown at once on a cold start until the live ones arrive (a few seconds)
    property var _raw: ({})
    Timer {
        id: feedSave
        // late enough for the thumbnails that come in after the lists
        interval: 8000
        onTriggered: {
            const out = {};
            for (const prop in yt._raw)
                out[prop] = yt._raw[prop].map(v => {
                    const t = yt._thumbs[v.kind === "playlist" ? "pl-" + v.id : v.kind ? v.id : "ch-" + v.id] || "";
                    return !v.thumb && t ? Object.assign({}, v, { thumb: t.replace(/^file:\/\//, "") }) : v;
                });
            feedFile.setText(JSON.stringify(out));
        }
    }
    FileView {
        id: feedFile
        path: Paths.cache + "/tv/yt-feeds.json"
        printErrors: false
        onLoaded: {
            if (yt.loaded)
                return;
            try {
                const o = JSON.parse(text());
                for (const prop of ["subs", "rec", "later", "history", "playlists"])
                    if (Array.isArray(o[prop]) && yt[prop].length === 0)
                        yt[prop] = o[prop].map(v => yt._item(v));
                if (Array.isArray(o.channels) && yt.channels.length === 0)
                    yt.channels = o.channels.map(c => yt._channel(c));
            } catch (e) {}
        }
    }
    Connections {
        target: TvState
        function onSectionChanged() { if (TvState.section === "youtube" && TvState.shown) yt.refreshFeeds(false); }
    }

    // the details list (a channel's latest uploads, a playlist's videos) and a video's description and numbers;
    // done(full item) runs once per part that arrives, each time with everything so far
    function expand(item, done) {
        let cur = item;
        const put = patch => {
            cur = Object.assign({}, cur, patch);
            done(cur);
        };
        const more = lazy => worker.request(lazy, r => {
            if (!r || !r.items)
                return;
            const list = r.items.filter(v => v.kind === "video").map((v, i) => yt._entry(v, i, cur));
            put({ list: list, lazy: null });
        });
        if (item.lazy)
            more(item.lazy);
        // the top comments (under the description), then again with their replies (a slower lookup: one more
        // request per thread); kept per video for the next visit
        if (item.vid && !item.comments) {
            const had = yt._comments[item.vid];
            const take = (r, replies) => {
                const one = c => Object.assign({}, c, {
                    thumb: c.thumb ? "file://" + c.thumb : "", likesText: c.likes ? yt._count(c.likes) : "", jp: yt._isJp(c.text)
                });
                return {
                    comments: (r && r.comments || []).map(c => Object.assign(one(c), c.replies ? { replies: c.replies.map(one) } : {})),
                    commentCount: r && r.count ? yt._count(r.count) : "", commentsOff: !r || !!r.error, repliesIn: replies
                };
            };
            if (had)
                put(had);
            if (!had || !had.repliesIn)
                worker.request({ op: "comments", vid: item.vid, n: 20 }, r => {
                    if (!had)
                        put(take(r, false));
                    if (!r || r.error || !(r.comments || []).length)
                        return;
                    worker.request({ op: "comments", vid: item.vid, n: 20, replies: true }, r2 => {
                        if (!r2 || r2.error)
                            return;
                        const got = take(r2, true);
                        yt._comments[item.vid] = got;
                        put(got);
                    });
                });
        }
        if (item.vid && !item.full)
            worker.request({ op: "video", vid: item.vid, format: yt.format }, r => {
                const v = r && r.video;
                if (!v)
                    return;
                // a Continue card (TV's own log keeps no channel): the channel comes with the video, then its list
                if (!cur.channelId && !cur.list && v.channel_id) {
                    put({ channel: v.channel, channelId: v.channel_id, listTitle: "More from " + v.channel });
                    more({ op: "channel", channel: v.channel_id, n: 20 });
                }
                put({
                    full: true, description: (v.description || "").trim(), followers: v.followers ? yt._count(v.followers) + " subscribers" : "",
                    pills: ["YouTube"].concat([v.channel, yt._views(v.views), yt._ago(v.timestamp, v.date),
                        v.likes ? yt._count(v.likes) + " likes" : "", v.followers ? yt._count(v.followers) + " subscribers" : ""].filter(x => x))
                });
            });
    }

    // ---- the channel strip ----
    // channel id → its videos in Subscriptions (newest first, as the feed lists them)
    readonly property var _byChannel: {
        const m = {};
        for (const v of subs)
            if (v.channelId)
                (m[v.channelId] = m[v.channelId] || []).push(v);
        return m;
    }
    // in YouTube's own order (/feed/channels' default "Most relevant": the channels watched most first; the user
    // asked for it 2026-11-14, over the newest-upload order)
    readonly property var strip: {
        const m = _byChannel, seenIds = seen;
        return channels.map(c => {
            const vids = m[c.id] || [], known = seenIds[c.id] || [];
            return Object.assign({}, c, {
                key: "ch:" + c.id,
                fresh: !_seeding && vids.some(v => known.indexOf(v.vid) < 0)
            });
        });
    }
    property var seen: ({})
    // no seen file yet: the first feeds count as seen (no dot on every channel the first time)
    property bool _seeding: false
    function _markSeen(id) {
        const ids = (_byChannel[id] || []).map(v => v.vid);
        const was = seen[id] || [];
        if (ids.every(x => was.indexOf(x) >= 0))
            return;
        const next = Object.assign({}, seen);
        next[id] = ids.concat(was.filter(x => ids.indexOf(x) < 0)).slice(0, 40);
        seen = next;
        seenFile.setText(JSON.stringify(seen));
    }
    function _seedSeen() {
        if (!_seeding || subs.length === 0)
            return;
        const next = {};
        for (const id in _byChannel)
            next[id] = _byChannel[id].map(v => v.vid);
        seen = next;
        _seeding = false;
        seenFile.setText(JSON.stringify(seen));
    }
    FileView {
        id: seenFile
        path: Paths.state + "/tv-yt-seen.json"
        printErrors: false
        onLoaded: {
            try {
                const o = JSON.parse(text());
                if (o && typeof o === "object")
                    yt.seen = o;
            } catch (e) {}
        }
        onLoadFailed: yt._seeding = true
    }

    // ---- TV's own watch positions ----
    // what TvYtView played: vid → { pos, dur, last (epoch s), title, channel, channel_id }, in <state>/tv-yt-pos.json;
    // youtube.py `continue` reads it (the main shell's immersion log never sees a TV video). The newest 300 are kept.
    property var positions: ({})
    function savePos(vid, p) {
        const next = Object.assign({}, positions);
        next[vid] = Object.assign({}, p, { last: Math.floor(Date.now() / 1000) });
        const keys = Object.keys(next);
        if (keys.length > 300)
            keys.sort((a, b) => next[a].last - next[b].last).slice(0, keys.length - 300).forEach(k => delete next[k]);
        positions = next;
        posSave.restart();
    }
    Timer {
        id: posSave
        interval: 1500
        onTriggered: posFile.setText(JSON.stringify(yt.positions))
    }
    FileView {
        id: posFile
        path: Paths.state + "/tv-yt-pos.json"
        printErrors: false
        onLoaded: {
            try {
                const o = JSON.parse(text());
                if (o && typeof o === "object")
                    yt.positions = Object.assign(o, yt.positions);
            } catch (e) {}
        }
    }
    // where Play starts a video: TV's own position (a finished one starts over), else an older TV play from the
    // Continue row, else `fallback` (YouTube's own position)
    function startFor(vid, fallback) {
        const p = positions[vid];
        if (p && p.dur > 0)
            return p.pos >= 30 && p.pos / p.dur < 0.95 ? Math.floor(p.pos) : 0;
        const c = continueItems.find(x => x.vid === vid);
        if (c && c.resumePos > 0)
            return Math.floor(c.resumePos);
        return fallback || 0;
    }
    // Watch progress (0..1, -1 when none) and watched state for any video id, combining TV's own saved positions
    // with YouTube's feed percentage
    function progressOf(vid, fallback) {
        const p = positions[vid];
        if (p && p.dur > 0) {
            const r = p.pos / p.dur;
            return r >= 0.95 ? -1 : r >= 0.02 ? Math.min(1, r) : -1;
        }
        const c = continueItems.find(x => x.vid === vid);
        if (c && c.progress > 0 && c.progress < 0.95)
            return c.progress;
        const f = fallback !== undefined && fallback >= 0 ? fallback : 0;
        return f > 0 && f < 0.95 ? Math.max(0.02, f) : -1;
    }
    function watchedOf(vid, fallback) {
        const p = positions[vid];
        if (p && p.dur > 0)
            return p.pos / p.dur >= 0.95;
        return (fallback || 0) >= 0.95;
    }
    // back from the player: the Continue row catches up once the positions are on disk
    Connections {
        target: TvState
        function onPlayerOpenChanged() {
            if (!TvState.playerOpen)
                contAfterSave.restart();
        }
    }
    Timer {
        id: contAfterSave
        interval: 1800
        onTriggered: yt.refresh()
    }

    // the channel picked on the strip ("" = none) and its latest uploads
    property string channelId: ""
    property string channelTitle: ""
    property var channelItems: []
    property bool channelLoading: false
    property string channelError: ""
    function pickChannel(c) {
        channelId = c ? c.id : "";
        channelTitle = c ? c.title : "";
        channelItems = [];
        channelError = "";
        channelLoading = !!c;
        if (!c)
            return;
        _markSeen(c.id);
        const id = c.id;
        worker.request({ op: "channel", channel: id, n: 40 }, r => {
            if (yt.channelId !== id)
                return;
            yt.channelLoading = false;
            yt.channelError = r && r.error ? r.error : "";
            // a channel's own tab leaves its name out of each entry
            yt.channelItems = r && r.items ? r.items.map(v => yt._item(Object.assign({}, v, {
                channel: v.channel || c.title, channel_id: v.channel_id || id }))) : [];
        });
    }
    function _channel(c) {
        if (c.thumb)
            _thumbs["ch-" + c.id] = "file://" + c.thumb;
        return { id: c.id, title: c.title, thumbKey: "ch-" + c.id, thumb: c.thumb ? "file://" + c.thumb : (_thumbs["ch-" + c.id] || "") };
    }

    // ---- a channel's page (Ui/TvChannel) and Subscribe ----
    // chan[id] = youtube.py `chinfo` ({ title, handle, subscribers, videos, description, subscribed: bool | null, tabs })
    // or { error }; the avatar and banner are thumbOf("cha-" + id) / thumbOf("chb-" + id). chanTabs[id + "/" + tab] =
    // { items, loading, error, at } (tab: videos | streams | shorts | playlists), kept 5 minutes.
    // Subscribe applies at once and reverts with a toast if YouTube refuses; YouTube's own read lags a write by a few
    // seconds (checked 2026-11-14), so TV's write wins over a read for 10 minutes, as with Like / Save.
    property var chan: ({})
    property var chanTabs: ({})
    property var _subWrote: ({})
    function _setChan(id, o) {
        const c = Object.assign({}, chan);
        c[id] = Object.assign({}, c[id] || {}, o);
        chan = c;
    }
    function _setTab(k, o) {
        const t = Object.assign({}, chanTabs);
        t[k] = Object.assign({}, t[k] || {}, o);
        chanTabs = t;
    }
    function channelInfo(id) {
        if (!id)
            return;
        worker.request({ op: "chinfo", channel: id }, r => {
            const c = r && r.channel;
            if (!c) {
                if (!(yt.chan[id] && yt.chan[id].title))
                    yt._setChan(id, { error: r && r.error ? r.error : "no answer" });
                return;
            }
            if (c.avatar)
                yt._thumbs["cha-" + id] = "file://" + c.avatar;
            if (c.banner)
                yt._thumbs["chb-" + id] = "file://" + c.banner;
            if (c.avatar || c.banner)
                yt.thumbsRev++;
            const w = yt._subWrote[id];
            if (w && Date.now() - w.at < 600000 && c.subscribed !== null)
                c.subscribed = w.on;
            yt._setChan(id, Object.assign(c, { error: "" }));
        });
    }
    // title: the channel's name for its videos (a channel's own tab leaves it out of each entry)
    function channelTab(id, tab, title) {
        if (!id)
            return;
        const k = id + "/" + tab, had = chanTabs[k];
        if (had && (had.loading || !had.error && Date.now() - had.at < 300000))
            return;
        _setTab(k, { items: had ? had.items || [] : [], loading: true, error: "" });
        worker.request({ op: "channel", channel: id, tab: tab, n: 60 }, r => {
            // (the page names the channel: each tile's byline leaves it out)
            const items = r && r.items ? r.items.map(v => {
                const it = yt._item(v.kind === "video" ? Object.assign({}, v, { channel: v.channel || title, channel_id: v.channel_id || id }) : v);
                return it.channel && it.byline.startsWith(it.channel + " · ") ? Object.assign(it, { byline: it.byline.slice(it.channel.length + 3) }) : it;
            }) : [];
            yt._setTab(k, { items: items, loading: false, error: r && r.error ? r.error : "", at: Date.now() });
        });
    }
    function setSubscribed(id, on) {
        const c = chan[id], was = c ? c.subscribed : null;
        if (was === null || was === undefined || was === on)
            return;
        _setChan(id, { subscribed: on });
        _subWrote[id] = { on: on, at: Date.now() };
        worker.request({ op: "subscribe", channel: id, on: on }, r => {
            if (r && !r.error) {
                TvState.say(on ? "Subscribed" : "Unsubscribed", on ? "check" : "person_remove");
                // the strip and Subscriptions catch up once YouTube's own lists do
                subsAfterWrite.restart();
                return;
            }
            delete yt._subWrote[id];
            yt._setChan(id, { subscribed: was });
            TvState.say(r && r.error === "signed_out" ? "Sign in to YouTube in LibreWolf first" : "Couldn't change the subscription", "error");
        });
    }
    Timer {
        id: subsAfterWrite
        interval: 4000
        onTriggered: {
            worker.request({ op: "channels", n: 200 }, r => {
                if (r && r.channels) {
                    yt.channels = r.channels.map(c => yt._channel(c));
                    yt._raw.channels = r.channels;
                    feedSave.restart();
                }
            });
            yt._reloadFeed("subs");
        }
    }

    function search(q) {
        q = (q || "").trim();
        if (q === "")
            return;
        query = q;
        searching = true;
        searchError = "";
        recent = [q].concat(recent.filter(x => x !== q)).slice(0, 12);
        searchFile.setText(JSON.stringify(recent));
        worker.request({ op: "search", q: q, n: 30 }, r => {
            if (q !== yt.query)
                return;
            yt.searching = false;
            yt.results = r && r.items ? r.items.map(v => yt._item(v)) : [];
            yt.searchError = r && r.error ? r.error : "";
        });
    }
    FileView {
        id: searchFile
        path: Paths.state + "/tv-yt-searches.json"
        onLoaded: {
            try {
                const a = JSON.parse(text());
                if (Array.isArray(a))
                    yt.recent = a.filter(x => typeof x === "string");
            } catch (e) {}
        }
    }

    // ---- thumbnails coming in ----
    property var _thumbs: ({})
    // video id → its fetched comments (the details page's)
    property var _comments: ({})
    // bumps with each batch of new thumbnails (bindings that read thumbOf() depend on it)
    property int thumbsRev: 0
    Timer {
        id: thumbTick
        interval: 250
        onTriggered: {
            yt.thumbsRev++;
            const fill = list => list.some(it => !it.thumb && yt._thumbs[it.thumbKey])
                ? list.map(it => !it.thumb && yt._thumbs[it.thumbKey] ? Object.assign({}, it, { thumb: yt._thumbs[it.thumbKey], backdrop: yt._thumbs[it.thumbKey] }) : it)
                : list;
            for (const p of ["continueItems", "subs", "rec", "later", "history", "playlists", "results", "channels", "channelItems"])
                yt[p] = fill(yt[p]);
            let tabs = null;
            for (const k in yt.chanTabs) {
                const t = yt.chanTabs[k], items = fill(t.items || []);
                if (items !== t.items)
                    (tabs = tabs || Object.assign({}, yt.chanTabs))[k] = Object.assign({}, t, { items: items });
            }
            if (tabs)
                yt.chanTabs = tabs;
        }
    }

    // ---- items ----
    function _isJp(s) { return /[぀-ヿ一-鿿]/.test(s || ""); }
    function _len(s) {
        if (!s)
            return "";
        s = Math.round(s);
        const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), x = String(s % 60).padStart(2, "0");
        return h > 0 ? h + ":" + String(m).padStart(2, "0") + ":" + x : m + ":" + x;
    }
    function _count(n) {
        if (n >= 1e9) return (n / 1e9).toFixed(n < 1e10 ? 1 : 0).replace(/\.0$/, "") + "B";
        if (n >= 1e6) return (n / 1e6).toFixed(n < 1e7 ? 1 : 0).replace(/\.0$/, "") + "M";
        if (n >= 1e3) return (n / 1e3).toFixed(n < 1e4 ? 1 : 0).replace(/\.0$/, "") + "K";
        return String(n);
    }
    function _views(n) { return n ? _count(n) + " views" : ""; }
    // upload time: a unix time, else YYYYMMDD
    function _ago(ts, date) {
        let t = ts ? ts * 1000 : 0;
        if (!t && date && date.length === 8)
            t = new Date(+date.slice(0, 4), +date.slice(4, 6) - 1, +date.slice(6, 8)).getTime();
        if (!t)
            return "";
        const d = (Date.now() - t) / 86400000;
        if (d < 1 / 24) return "just now";
        if (d < 1) return Math.floor(d * 24) + (d < 2 / 24 ? " hour ago" : " hours ago");
        if (d < 2) return "yesterday";
        if (d < 30) return Math.floor(d) + " days ago";
        if (d < 365) return Math.floor(d / 30) + (d < 60 ? " month ago" : " months ago");
        return Math.floor(d / 365) + (d < 730 ? " year ago" : " years ago");
    }
    function _item(v) { return v.kind === "playlist" ? _playlist(v) : v.kind === "channel" ? _chanItem(v) : _video(v); }
    // a channel (search results): OK opens its page (TvState.openDetails → openChannel)
    function _chanItem(c) {
        if (c.thumb)
            _thumbs["ch-" + c.id] = "file://" + c.thumb;
        const art = _thumbs["ch-" + c.id] || "";
        const subs = c.followers ? _count(c.followers) + " subscribers" : "";
        return {
            key: "ytch:" + c.id, kind: "youtube", ytChannel: true, title: c.title, jp: _isJp(c.title),
            caption: c.title, detail: [subs, "Channel"].filter(x => x).join(" · "), byline: [subs, "Channel"].filter(x => x).join(" · "),
            thumb: art, thumbKey: "ch-" + c.id, glyph: "person", backdrop: art, backdropWide: true, backdropSoft: true,
            progress: -1, duration: "", channel: c.title, channelId: c.id, url: c.url, alt: ""
        };
    }
    function _video(v) {
        if (v.thumb)
            _thumbs[v.id] = "file://" + v.thumb;
        const art = v.thumb ? "file://" + v.thumb : (_thumbs[v.id] || "");
        // TV's own position first (the Continue row), else YouTube's bar
        const yt = v.watched > 0 ? Math.min(1, v.watched / 100) : 0;
        const progress = v.pos && v.dur ? Math.max(0.02, Math.min(1, v.pos / v.dur)) : yt > 0 ? Math.max(0.02, yt) : -1;
        const seen = !v.pos && yt >= 0.95;
        const len = v.live ? "LIVE" : v.upcoming ? "Soon" : _len(v.duration);
        return {
            key: "yt:" + v.id, kind: "youtube", title: v.title, jp: _isJp(v.title),
            meta: [v.channel, _views(v.views), v.live ? "Live now" : _len(v.duration)].filter(x => x),
            caption: v.title, detail: [v.channel, seen ? "Watched" : progress > 0 && !v.pos ? Math.round(progress * 100) + "% watched" : ""].filter(x => x).join(" · ")
                || (progress > 0 ? Math.round(progress * 100) + "% watched" : "YouTube"),
            thumb: art, thumbKey: v.id, thumbNarrow: false, glyph: "smart_display",
            backdrop: art, backdropWide: true,
            progress: progress, duration: len,
            primary: seen ? "Play again" : progress > 0 ? "Resume" : "Play", primaryIcon: seen ? "replay" : "play_arrow", secondary: "Details", alt: "",
            pills: ["YouTube"].concat([v.channel, _views(v.views), len].filter(x => x)),
            vid: v.id, url: v.url, channel: v.channel, channelId: v.channel_id, live: !!v.live, upcoming: !!v.upcoming,
            listTitle: v.channel ? "More from " + v.channel : "More from this channel",
            lazy: v.channel_id ? { op: "channel", channel: v.channel_id, n: 20 } : null,
            last: v.last || 0,
            // TV's own position (Continue watching), seconds
            resumePos: v.pos || 0,
            // the grid's caption: channel · age · views (whatever the feed knows)
            ts: v.timestamp || 0,
            byline: [v.channel, v.live ? "Live now" : v.upcoming ? "Upcoming" : _ago(v.timestamp, ""), _views(v.views)].filter(x => x).join(" · "),
            // where Resume starts when only YouTube knows the position (seconds; 0 = the start or mpv's own)
            start: !v.pos && !seen && yt > 0 && v.duration > 0 ? Math.floor(yt * v.duration) : 0
        };
    }
    function _playlist(p) {
        const art = p.thumb ? "file://" + p.thumb : (_thumbs["pl-" + p.id] || "");
        return {
            key: "ytpl:" + p.id, kind: "youtube", playlist: true, title: p.title, jp: _isJp(p.title),
            meta: ["Playlist", p.channel].filter(x => x),
            caption: p.title, detail: p.channel || "Playlist",
            thumb: art, thumbKey: "pl-" + p.id, thumbNarrow: false, glyph: "playlist_play",
            backdrop: art, backdropWide: true, progress: -1, duration: "",
            primary: "Play", primaryIcon: "play_arrow", secondary: "Videos", alt: "",
            pills: ["YouTube", "Playlist"].concat(p.channel ? [p.channel] : []),
            url: p.url, listTitle: "Videos", lazy: { op: "playlist", url: p.url, n: 100 },
            byline: [p.channel, p.count ? p.count + (p.count === 1 ? " video" : " videos") : "Playlist"].filter(x => x).join(" · ")
        };
    }
    // a details-list entry (a channel's video, a playlist's) as an item of its own: what the player and the
    // Now playing card show when it plays on its own
    function itemOf(e) {
        return _video({ id: e.vid, title: e.title, channel: e.channel || "", channel_id: e.channelId || "", url: e.url,
            duration: e.duration, thumb: "", watched: e.start > 0 && e.duration > 0 ? e.start / e.duration * 100 : 0,
            views: e.views, timestamp: e.timestamp, live: e.live });
    }
    function thumbOf(vid) { return _thumbs[vid] || ""; }

    // one row of a details list; `current` marks the video the page is about
    function _entry(v, i, item) {
        const c = continueItems.find(x => x.vid === v.id);
        // a cached thumbnail is known by id from here on (Up next, the loading cover)
        if (v.thumb)
            _thumbs[v.id] = "file://" + v.thumb;
        const w = v.watched > 0 ? Math.min(1, v.watched / 100) : 0;
        return {
            n: item.playlist ? i + 1 : "", title: v.title, len: v.live ? "LIVE" : _len(v.duration),
            done: !c && w >= 0.95, current: !!item.vid && v.id === item.vid, progress: c ? c.progress : w < 0.95 ? w : 0,
            // a channel's own list leaves its name out of each entry
            key: v.id, thumbKey: v.id, byline: [_views(v.views), v.live ? "Live now" : v.upcoming ? "Upcoming" : _ago(v.timestamp, "")].filter(x => x).join(" · "),
            live: !!v.live, views: v.views, timestamp: v.timestamp,
            url: v.url, vid: v.id, channel: v.channel || item.channel || "", channelId: v.channel_id || item.channelId || "", duration: v.duration,
            start: !c && w > 0 && w < 0.95 && v.duration > 0 ? Math.floor(w * v.duration) : 0
        };
    }
}
