pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris

// Synced lyrics for the active MPRIS player: fetches them (scripts/fetch_lyrics.py: YT Music for its own songs, LRCLIB, NetEase, Kugou), drops
// credit lines, marks instrumental gaps, and follows playback to the current line. Shared by the music popup's
// LyricViewer and the now-playing desktop widget, so a track is fetched once. shell.qml sets `player`.
Singleton {
    id: root

    property var player: null
    // for bindings only: when a reload hands over the player, onPlayerChanged runs before this updates, so the
    // functions below test `player` itself
    readonly property bool hasPlayer: player !== null && player !== undefined
    readonly property bool isPlaying: hasPlayer && player.playbackState === MprisPlaybackState.Playing

    // playback position in seconds, interpolated between MPRIS updates
    property real position: 0
    property real lastMprisPos: 0
    property real lastMprisTime: 0

    // { time, text, endTime? }; an instrumental gap is a line with `gap: true` (text "• • •")
    property var lines: []
    readonly property bool hasLyrics: lines && lines.length > 0
    property string source: ""
    property bool synced: true
    property bool loading: false
    property string currentTrackKey: ""
    // what the running fetch was started for; its answer is dropped if the track has moved on
    property string fetchTitle: ""
    property string fetchArtist: ""
    property int activeIndex: -1
    property real timingOffset: 0.0
    // Floating synced lyric pill (Modules/LyricPill.qml); off by default
    property bool pillEnabled: false
    // the current line, "" when none (or in a gap)
    readonly property var activeLine: activeIndex >= 0 && activeIndex < lines.length ? lines[activeIndex] : null
    readonly property string activeText: activeLine && !activeLine.gap ? activeLine.text : ""
    // the immediately following vocal line ("" if the next item is an instrumental gap or end of track;
    // during a gap, previews the vocal line about to drop when singing resumes)
    readonly property var nextLine: {
        if (!lines || activeIndex < 0 || activeIndex + 1 >= lines.length)
            return null;
        const nxt = lines[activeIndex + 1];
        return nxt && !nxt.gap && nxt.text ? nxt : null;
    }
    readonly property string nextText: nextLine ? nextLine.text : ""
    // 0..1 progress through the active vocal line (or instrumental gap)
    readonly property real lineProgress: {
        if (!activeLine)
            return 0;
        if (activeLine.gap)
            return gapProgress(activeLine);
        const start = activeLine.time;
        let end = activeLine.endTime;
        if (end === undefined || end <= start) {
            if (activeIndex + 1 < lines.length && lines[activeIndex + 1].time > start)
                end = lines[activeIndex + 1].time;
            else
                end = start + Math.min(6.0, Math.max(2.5, (activeLine.text ? activeLine.text.length : 8) * 0.28 + 0.8));
        }
        if (!(end > start))
            return 0;
        return Math.max(0, Math.min(1, (position + timingOffset - start) / (end - start)));
    }

    IpcHandler {
        target: "lyrics"
        function toggle(): void { root.pillEnabled = !root.pillEnabled; }
        function on(): void { root.pillEnabled = true; }
        function off(): void { root.pillEnabled = false; }
        function state(): string {
            return JSON.stringify({
                pillEnabled: root.pillEnabled,
                hasLyrics: root.hasLyrics,
                synced: root.synced,
                isPlaying: root.isPlaying,
                activeText: root.activeText
            });
        }
    }

    signal lyricsDetected(bool detected)

    function isGap(line) { return !line || !line.text || !!line.gap; }
    // 0..1 through an instrumental gap line
    function gapProgress(line) {
        if (!line || !line.gap || !(line.endTime > line.time))
            return 0;
        return Math.max(0, Math.min(1, (position + timingOffset - line.time) / (line.endTime - line.time)));
    }

    Process {
        id: fetchProc
        // only the newest request counts (Components/Job.qml, written out here: a service can't import
        // qs.Components): a replaced run still reports its late output and exit, and `stale` marks them
        property int _asked: 0
        property int _ran: 0
        readonly property bool stale: _asked !== _ran
        function run(cmd) {
            _asked++;
            if (cmd !== undefined)
                command = cmd;
            running = false;
            running = true;
        }
        onStarted: _ran = _asked
        stdout: StdioCollector {
            onStreamFinished: {
                // the song before, stopped for this one: its (empty) output must not end this fetch
                if (fetchProc.stale)
                    return;
                let found = false;
                try {
                    const data = JSON.parse(text);
                    // a killed or superseded fetch can still deliver its output after a newer one started
                    if (data && (data.title !== root.fetchTitle || data.artist !== root.fetchArtist))
                        return;
                    root.loading = false;
                    if (data && data.success && data.lines && data.lines.length > 0) {
                        const filtered = data.lines.filter(l => l && l.text && !root.isCreditLine(l.text, l.time));
                        root.lines = root.addInterludes(filtered);
                        root.source = data.source || "LRCLIB";
                        root.synced = data.synced !== false;
                        found = root.lines.length > 0;
                    } else {
                        root.lines = [];
                        root.source = "";
                    }
                } catch (e) {
                    // empty or broken output from this fetch: it crashed
                    root.loading = false;
                    root.lines = [];
                    root.source = "";
                }
                root.updateActiveIndex();
                root.lyricsDetected(found);
            }
        }
    }

    function isCreditLine(text, time) {
        if (!text) return true;
        const t = text.trim();
        // CJK role words and "<role> by" are credits even without a colon; bare English words need one.
        const re = /^(?:(?:作?[词詞曲]|编[曲劇]|編[曲劇]|制作|製作|監[制製]|和声|コーラス|录音|録音|混音|ミキシング|マスタリング|演唱|歌手|歌|唄|演奏|吉他|ギター|贝斯|ベース|鼓|ドラム|键盘|キーボード|钢琴|ピアノ|弦乐|ストリングス|歌[词詞][提製制]供?|字幕|翻[译譯])(?:\s*[:：・･·]|\s)|(?:Written|Produced|Arranged|Composed|Lyrics|Music|Vocals?|Mixed|Mastered|Recorded|Performed|Translated)\s+by\b|(?:Written|Produced|Arranged|Composed|Lyrics|Music|Vocals?|Mixed|Mastered|Recorded|Performed|Guitar|Bass|Drums|Piano|Keyboard|Strings|Artist|Title|Album|Track|LRC|Translated|Offset|Source|Credit)\s*[:：])/i;
        if (re.test(t)) return true;
        if (/^(?:[〜～~—\s]*)(?:終わり|おわり|オワリ|the\s+end|fin|end)(?:[〜～~—\s]*)$/i.test(t)) return true;
        if (root.player && root.player.trackTitle) {
            const stripped = t.replace(/^[「『【《"'\s]+|[」』】》"'\s]+$/g, "").toLowerCase();
            const cleanTitle = root.player.trackTitle.replace(/[\(\[～~].*?[\)\]～~]/g, "").trim().toLowerCase();
            // A bare line equal to the title is only a title card at the very start; later it's the chorus.
            const wrapped = stripped !== t.toLowerCase();
            if (stripped.length > 0 && cleanTitle.length > 0 && (stripped === cleanTitle || stripped === root.player.trackTitle.toLowerCase())
                    && (wrapped || (time !== undefined && time >= 0 && time < 3.0))) {
                return true;
            }
        }
        return false;
    }

    // a gap of 5 s or more (before the first line, or between lines) becomes its own line, so the viewers can
    // show the break filling up
    function addInterludes(linesList) {
        if (!linesList || linesList.length < 2) return linesList;
        const result = [];
        const minGap = 5.0;

        if (linesList[0].time >= minGap) {
            result.push({ "time": 1.0, "text": "• • •", "gap": true, "endTime": linesList[0].time });
        }

        for (let i = 0; i < linesList.length; i++) {
            result.push(linesList[i]);
            if (i + 1 < linesList.length) {
                const cur = linesList[i];
                const nxt = linesList[i + 1];
                let endT = cur.endTime;
                if (endT === undefined || endT <= cur.time) {
                    const txtLen = cur.text ? cur.text.length : 0;
                    endT = cur.time + Math.min(5.0, Math.max(2.0, txtLen * 0.28 + 0.6));
                }
                const gap = nxt.time - endT;
                if (gap >= minGap) {
                    const dotTime = Math.round((endT + 0.4) * 100) / 100;
                    result.push({ "time": dotTime, "text": "• • •", "gap": true, "endTime": nxt.time });
                }
            }
        }
        return result;
    }

    function isNonVocal(title, artist, album) {
        const full = `${title || ""} ${album || ""}`;
        const re = /\b(?:instrumental|off[\s\-_]*vocals?|backing[\s\-_]*tracks?|karaoke|without[\s\-_]*vocals?|no[\s\-_]*vocals?|minus[\s\-_]*one|インスト|オフボーカル|オフヴォーカル|伴奏|純音楽|纯音乐)\b|[\(\[【（].*?\b(?:inst|inst\.|piano|acoustic|guitar|violin|orchestra|orchestral|music[\s\-_]*box|bgm|ost|solo|インスト|オフボーカル|オフヴォーカル|カラオケ|伴奏|純音楽|纯音乐|ピアノ|オルゴール)\b.*?[\)\]】）]|(?:[-–—~～]\s*).*(?:inst|inst\.|instrumental|off[\s\-_]*vocals?|karaoke|piano|超絶(?:PIANO|piano|ピアノ)|インスト|オフボーカル|オフヴォーカル|カラオケ|伴奏|純音楽|纯音乐|ピアノ)/i;
        return re.test(full);
    }

    function fetchLyrics() {
        if (!root.player || !root.player.trackTitle) {
            root.lines = [];
            root.source = "";
            root.loading = false;
            root.lyricsDetected(false);
            return;
        }

        const title = root.player.trackTitle || "";
        const artist = root.player.trackArtist || "";
        const album = root.player.trackAlbum || "";
        const dur = root.player.length ? String(root.player.length) : "0";

        // Abort immediately for non-vocal tracks
        if (root.isNonVocal(title, artist, album)) {
            root.lines = [];
            root.source = "";
            root.loading = false;
            root.lyricsDetected(false);
            return;
        }

        root.loading = true;
        root.lines = [];
        root.fetchTitle = title;
        root.fetchArtist = artist;

        const scriptPath = Qt.resolvedUrl("../scripts/fetch_lyrics.py").toString().replace(/^file:\/\//, "");
        // a YT Music song also gets YouTube Music's own lyrics for it (the facade has videoId; MPRIS players don't)
        const vid = root.player.videoId ? String(root.player.videoId) : "";
        fetchProc.run(["python3", scriptPath, title, artist, album, dur, vid]);
    }

    function checkTrackChanged() {
        if (!root.player) {
            root.currentTrackKey = "";
            root.lines = [];
            root.timingOffset = 0.0;
            root.loading = false;
            root.lyricsDetected(false);
            return;
        }
        // Players can briefly report empty metadata while seeking (e.g. when syncing to a
        // lyric line). That is not a track change, so keep the current lyrics and pane.
        if (!root.player.trackTitle)
            return;

        const key = `${root.player.trackTitle}\0${root.player.trackArtist || ""}`;
        if (key !== root.currentTrackKey) {
            root.currentTrackKey = key;
            root.timingOffset = 0.0;
            root.lines = [];
            root.lastMprisPos = root.player.position || 0;
            root.lastMprisTime = Date.now();
            root.position = root.lastMprisPos;
            root.fetchLyrics();
        }
    }

    function updateActiveIndex() {
        if (!root.lines || root.lines.length === 0 || !root.player || !root.synced) {
            root.activeIndex = -1;
            return;
        }
        const cur = (root.position || (root.player.position || 0)) + root.timingOffset;
        let found = -1;
        for (let i = 0; i < root.lines.length; i++) {
            if (root.lines[i].time <= cur)
                found = i;
            else
                break;
        }
        if (found !== root.activeIndex)
            root.activeIndex = found;
    }

    function nudgeOffset(delta) {
        timingOffset = delta === 0 ? 0 : timingOffset + delta;
        updateActiveIndex();
    }

    // jump playback to a line
    function seekTo(line) {
        if (!root.player || !line || line.time < 0)
            return;
        const target = Math.max(0, line.time - root.timingOffset);
        root.player.position = target;
        root.lastMprisPos = target;
        root.lastMprisTime = Date.now();
        root.position = target;
        root.updateActiveIndex();
    }

    onPlayerChanged: checkTrackChanged()

    Connections {
        target: root.player
        // title, artist and album arrive one after another: wait for them to settle so a track change
        // starts one fetch with the final metadata, not one with a half-updated artist
        function onTrackTitleChanged() { trackSettle.restart(); }
        function onTrackArtistChanged() { trackSettle.restart(); }
        function onPositionChanged() {
            if (!!root.player) {
                const newPos = root.player.position || 0;
                const now = Date.now();
                if (root.lastMprisTime > 0) {
                    const elapsed = (now - root.lastMprisTime) / 1000.0;
                    const expectedPos = root.lastMprisPos + elapsed;
                    // If user seeked or skipped (>0.4s difference), re-anchor immediately
                    if (Math.abs(newPos - expectedPos) > 0.4) {
                        root.lastMprisPos = newPos;
                        root.lastMprisTime = now;
                        root.position = newPos;
                    } else {
                        // Smoothly adjust anchor to prevent DBus jitter snapping backwards
                        root.lastMprisPos = expectedPos + (newPos - expectedPos) * 0.15;
                        root.lastMprisTime = now;
                    }
                } else {
                    root.lastMprisPos = newPos;
                    root.lastMprisTime = now;
                    root.position = newPos;
                }
            }
            root.updateActiveIndex();
        }
        function onPlaybackStateChanged() {
            if (!!root.player) {
                root.lastMprisPos = root.player.position || 0;
                root.lastMprisTime = Date.now();
                root.position = root.lastMprisPos;
            }
            root.updateActiveIndex();
        }
    }

    Timer {
        id: trackSettle
        interval: 250
        onTriggered: root.checkTrackChanged()
    }

    Timer {
        id: progressTimer
        // without synced lyrics only the progress bars read position, so tick slower
        interval: root.synced && root.hasLyrics ? 40 : 200
        running: root.isPlaying
        repeat: true
        property real lastPokeTime: 0
        onTriggered: {
            const now = Date.now();
            if (root.lastMprisTime > 0) {
                const elapsed = (now - root.lastMprisTime) / 1000.0;
                root.position = root.lastMprisPos + elapsed;
            } else if (!!root.player) {
                root.position = root.player.position || 0;
            }

            // Detect if track reached the end or looped back
            let trackLen = (root.player && root.player.length) ? root.player.length : 0;
            if (trackLen > 10000) trackLen /= 1000000.0;
            const reachedEnd = trackLen > 0 && root.position >= trackLen;

            // Periodically ping MPRIS every 300ms (or immediately at track end) to stay aligned with player
            if (reachedEnd || (now - lastPokeTime > 300)) {
                lastPokeTime = now;
                if (!!root.player && root.player.positionChanged)
                    root.player.positionChanged();
            }

            root.updateActiveIndex();
        }
    }
}
