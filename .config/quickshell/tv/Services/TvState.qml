pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import qs

// The TV instance's state: the mode, the section (top pill tab), the navigation stack (details pages, the player)
// and the focus engine.
// TV is a mode, like SteamOS's Game mode next to Desktop mode: `shown` is TV mode on screen. Entering and leaving
// play the mode splash (shell.qml); leaving keeps the process alive. Every change is reported to the main shell
// (IPC `tv shown`), so its own overlays stand down under TV. The mode (TV on, or stepped aside for the reader) is
// remembered in <state>/tv-mode, so a login comes back in it (run.sh restore), and Hyprland's keys switch to the
// `tv` submap (only TV's keys) while it lasts. QS_TV_MAIN points the report at another shell config (a scratch
// copy); "none" turns it off, and the submap and the saved mode with it.
//
// Focus: `zone` is where the keys are: "tabs" (the top bar), "hero" (the hero's pills), "rows" (a card), or
// "details" (the pushed details page: its action pills, then its list). Each row remembers its column per
// section, so coming back to a row lands on the card left there. The YouTube search page (page kind "search")
// keeps its own focus: searchIndex -1 = the text field, 0.. = a result in its grid (searchCols across). A YouTube
// channel's page (kind "channel", Ui/TvChannel) is its own navigator (channelNav), and so is an anime's details page
// (kind "anime", Ui/TvAnimeDetails: animeNav).
Singleton {
    id: tv

    readonly property var sections: ["home", "youtube", "anime", "manga", "music", "games"]
    readonly property var sectionNames: ({ home: "Home", youtube: "YouTube", anime: "Anime", manga: "Manga", music: "Music", games: "Games" })
    // false until `keep` loads (below): a hot reload must not bring a hidden TV up over the desktop
    property bool shown: false
    // the mode outlives a hot reload (an edit to TV's files): restored values only land at `loaded`, after every
    // Component.onCompleted, so `shown` waits for it. The first load takes QS_TV_HIDDEN; a reload puts back what was
    // on screen (TV up comes back with the quick fade, not the splash)
    PersistentProperties {
        id: keep
        reloadableId: "tvMode"
        property bool started: false
        property bool shown: false
        property bool away: false
        onLoaded: {
            if (!started) {
                started = true;
                tv.shown = Quickshell.env("QS_TV_HIDDEN") !== "1";
                return;
            }
            tv.away = away;
            tv.quick = shown;
            tv.shown = shown;
        }
    }
    onAwayChanged: keep.away = away
    // the home is on screen and live (the splash has risen away); its entrance plays as this turns on
    property bool live: false
    // the next show/hide is a hand-off inside TV mode (the manga reader): no splash, just the quick fade
    property bool quick: false
    // TV mode: on screen, or stepped aside for the reader
    readonly property bool tvMode: shown || away
    property string section: "home"
    // -1 / +1: which way the last tab change went (the rows slide that way)
    property int sectionDir: 1
    // each tab leans on one colour role of the wallpaper palette (the tab pill, focus accents, progress, the
    // filled pill); never a colour taken from the art
    readonly property var sectionRoles: ({ home: "primary", youtube: "tertiary", anime: "primary", manga: "secondary", music: "tertiary", games: "secondary" })
    readonly property string role: sectionRoles[section] || "primary"
    // Living Cinema Lighting (S1): generalizes ColorQuantizer via TvPalette beyond Music to the active
    // non-hover focused Game, Anime, Details, or Ambient art. Hover NEVER changes lighting (`!pointerMode`).
    property string musicHeroArt: ""
    property string ambientArtUrl: ""
    property string _settledArtUrl: ""
    function _syncSettledArt() {
        if (pointerMode)
            return;
        const it = tv.item;
        _settledArtUrl = it ? (it.backdrop || it.thumb || "") : "";
    }
    onItemChanged: _syncSettledArt()
    onPointerModeChanged: if (!pointerMode) _syncSettledArt()
    onSectionChanged: {
        _syncSettledArt();
        if (section === "anime") TvAnime.refresh(false);
    }
    readonly property string tintUrl: {
        if (idleAmbient && ambientArtUrl)
            return ambientArtUrl;
        if (page) {
            if (page.kind === "musicNow")
                return TvMusic.hasTrack ? TvMusic.player.trackArtUrl : "";
            if (page.kind === "details" && page.item && page.item.kind === "music")
                return page.item.backdrop || "";
            if (livingLighting && page.item)
                return page.item.backdrop || page.item.thumb || "";
            return "";
        }
        if (section === "music")
            return musicHeroArt;
        if (livingLighting && (section === "games" || section === "anime" || section === "home"))
            return _settledArtUrl;
        return "";
    }
    Binding {
        target: TvPalette
        property: "sourceUrl"
        value: tv.tintUrl
    }
    readonly property var _tint: tintUrl !== "" ? TvPalette.tintHs : null
    readonly property color accent: _tint ? TvPalette.accent : Colors[role]
    readonly property color textOnAccent: _tint ? TvPalette.fgAccent : Colors["on_" + role]
    readonly property color accentContainer: _tint ? TvPalette.accentContainer : Colors[role + "_container"]
    readonly property color textOnAccentContainer: _tint ? TvPalette.fgAccentContainer : Colors["on_" + role + "_container"]
    // tonal pills and buttons: secondary_container, or the cover's container while tinted
    readonly property bool tinted: !!_tint
    readonly property color tonal: _tint ? accentContainer : Colors.secondary_container
    readonly property color textOnTonal: _tint ? textOnAccentContainer : Colors.on_secondary_container
    // Legacy aliases (NOTE: QML's on<Prop> signal-handler collision makes onAccent/onAccentContainer/onTonal
    // unreliable when declared next to accent/accentContainer/tonal — prefer textOn* everywhere!)
    readonly property color onAccent: textOnAccent
    readonly property color onTonal: textOnTonal
    readonly property color onAccentContainer: textOnAccentContainer
    // pages over the section, newest last: { kind: "details" | "anime" | "player" | "search" | "channel", item }
    property var stack: []
    readonly property var page: stack.length > 0 ? stack[stack.length - 1] : null
    readonly property bool playerOpen: !!page && page.kind === "player"

    // ---- the player (Ui/TvPlayer) ----
    // the file in TV's player, kept (paused) after Back: { item, path, title, art, start, queue, at }; null = none.
    // queue: the files that play one after another (a playlist's videos, the episodes from this one on), each
    // { path, title, art, start }, the first being this file; `at` is the one playing (mpv's playlist-pos).
    property var playing: null
    // G4 picture-in-picture: the player page closed while the video played (Back, Home, a tab change), so it plays
    // on in the bottom-right corner (TvPlayer) while you browse. growMini() brings the page back (P, OK on it as a
    // bar stop, a click); stopMini() pauses it and puts it away like a paused Back; miniCmd tells TvPlayer.
    property bool mini: false
    // the focused card or Home tile (TvCard / TvTileFace set it): TvPlayer stashes the mini player off one under it
    property Item focusedCard: null
    signal miniCmd(string name)
    onMiniChanged: if (!mini && barItem === "mini") barItem = ""
    onMusicMiniChanged: if (!musicMini && barItem === "music") barItem = ""
    // the anime rows follow what was just watched (the immersion log's positions, "N min ago"): read again a moment
    // after an anime file stops showing (the log has its last record by then), and on the way into Anime
    readonly property bool _animeOn: !!playing && !!playing.item && playing.item.kind === "anime" && (playerOpen || mini)
    on_AnimeOnChanged: if (!_animeOn) animeRead.restart()
    property Timer _animeRead: Timer {
        id: animeRead
        interval: 2000
        onTriggered: TvAnime.refresh(true)
    }
    function growMini() {
        if (!mini || !playing || playerOpen)
            return;
        sheet = "";
        push({ kind: "player", item: playing.item });
    }
    function stopMini() { if (mini) miniCmd("stop"); }
    function pauseMini() { if (mini) miniCmd("pause"); }
    // the "Now playing" card: the frame grabbed when the player closed (an ItemGrabResult, kept so its url
    // lives), and how far in it was
    property var nowGrab: null
    property real nowProgress: -1
    // where the player grows from (window coordinates; empty = the default): a page sets launchFrom just before
    // act() (Home's Resume tile), play() takes it as playFrom when it opens the player
    property rect launchFrom: Qt.rect(0, 0, 0, 0)
    property rect playFrom: Qt.rect(0, 0, 0, 0)
    signal playRequested(string path)
    // IPC keys (and the phone remote's) while the player is open: up | down | left | right | ok
    signal playerKey(string name)
    // the phone remote's seek (seconds, relative) for the video playing (open or in the corner)
    signal playerSeek(real by)
    // TvPlayer's mpv core (m3e-mpv's Player: paused, timePos, duration), null when none; the phone remote reads it
    property var core: null
    // what: optional { title, art } for the loading cover when the file isn't the item itself (a list entry),
    // start (seconds; YouTube's own position), queue (see `playing`; the files after this one play on)
    function play(it, path, what) {
        what = what || {};
        const same = playing && playing.path === path;
        const title = what.title || it.title || "", art = what.art || it.backdrop || "";
        const queue = what.queue && what.queue.length > 1 ? what.queue : same && playing.queue ? playing.queue : [{ path: path, title: title, art: art, start: what.start || 0 }];
        playing = { item: it, path: path, title: title, art: art, start: what.start || 0, queue: queue,
            at: Math.max(0, queue.findIndex(q => q.path === path)) };
        // something new plays full screen: the mini one gives way (TvPlayer loads the new file into the same core),
        // and a song playing on Spotify pauses
        mini = false;
        if (TvMusic.playing)
            TvMusic.player.pause();
        if (!playerOpen) {
            playFrom = launchFrom;
            push({ kind: "player", item: it });
        }
        launchFrom = Qt.rect(0, 0, 0, 0);
        playRequested(path);
        // a lone YouTube video: its channel's latest come in for the player's Up next
        if (it.kind === "youtube" && !it.playlist && !it.list && (it.lazy || it.vid && !it.full))
            TvYouTube.expand(it, full => {
                if (tv.playing && tv.playing.item.key === full.key)
                    tv.playing = Object.assign({}, tv.playing, { item: full });
            });
    }
    // mpv moved on in the queue (the next episode, the playlist's next video)
    function queueMoved(i) {
        if (!playing || !playing.queue || i < 0 || i >= playing.queue.length || i === playing.at)
            return;
        const q = playing.queue[i];
        playing = Object.assign({}, playing, { path: q.path, title: q.title, art: q.art, start: q.start || 0, at: i });
    }
    // the player's mpv core went away (it shut down): the next Play starts a new one
    function playerGone() {
        if (playerOpen)
            stack = stack.slice(0, -1);
        playing = null;
        nowGrab = null;
        mini = false;
    }

    // ---- focus ----
    property string zone: "rows"
    // a section page with its own layout (a grid, a shelf…) brings its own navigator, set by TvSection while that
    // page is the one on screen; null = the shared hero + rows. The navigator: move(dir) → false when the move
    // leaves its top edge (the keys go up to the tabs), `item` (what the backdrop and OK follow), atStart,
    // toStart(), and an optional ok() (else OK opens the item's details).
    property var nav: null
    // a layout page has no shared hero
    onNavChanged: if (nav && zone === "hero") zone = "rows"
    // the top bar's buttons, with the keys there (zone "tabs"): "" = the tabs, else one of barItems in the bar's
    // order (Google TV's: search left of the tabs; settings, the shortcut group after them). Left on the first tab
    // steps onto search, Right on the last onto settings; a button that isn't usable yet (barOff) is skipped.
    // "mini" = the picture-in-picture card (G4), the stop after power while a video plays in the corner
    // "music" = the song card in the corner (a song plays and nothing of the Music tab shows it)
    readonly property var barItems: ["search", "ask", "guide", "", "notifs", "quick", "settings", "ambient", "power", "mini", "music"]
    // Ambient (G2) is on when allowed; mini only while there is one
    readonly property var barOff: ({ ambient: false, mini: !mini, music: !musicMini })
    property string barItem: ""
    function _barStep(d) {
        let i = barItems.indexOf(barItem) + d;
        while (i >= 0 && i < barItems.length && barOff[barItems[i]])
            i += d;
        if (i >= 0 && i < barItems.length)
            barItem = barItems[i];
    }
    onZoneChanged: if (zone !== "tabs") barItem = ""
    function barAct(name) {
        if (barOff[name])
            return;
        if (name === "mini") {
            growMini();
        } else if (name === "music") {
            openMusicNow("lyrics");
        } else if (name === "ambient") {
            enterAmbient();
        } else if (name === "search") {
            openSearch("");
        } else if (name === "ask") {
            openAsk();
        } else if (name === "guide") {
            openGuide();
        } else if (name === "notifs") {
            openNotifs();
        } else if (name === "settings") {
            openSettings("general");
        } else {
            openSheet(name);
        }
    }
    property int row: 0
    property var _cols: ({})
    property int heroAction: 0
    // details page: -1 = its action pills, 0.. = a list row
    property int detailsRow: -1
    property int detailsAction: 0
    // a YouTube video's channel line (over the pills) has the focus: OK opens the channel's page
    property bool detailsChannel: false
    function hasChannelLine(it) { return !!it && it.kind === "youtube" && !!it.vid && !!it.channelId && !it.playlist; }
    // a video's comments, under its "More videos" shelf: the focused one (-1 = none), and whether all are shown
    // (the first five, then a "Show more" pill that counts as one more slot)
    property int detailsComment: -1
    property bool detailsCommentsAll: false
    // the comments whose reply thread is open (id → true)
    property var detailsThreads: ({})
    readonly property int commentsFirst: 5
    // the comment rows on screen, top to bottom: { key, kind: "c" (a comment) | "r" (a reply), c, parent?, last? }
    function talkRows(it) {
        const all = it && it.comments ? it.comments : [];
        const rows = [];
        for (const c of all.slice(0, detailsCommentsAll ? all.length : commentsFirst)) {
            rows.push({ key: c.id, kind: "c", c: c });
            const rs = detailsThreads[c.id] ? c.replies || [] : [];
            rs.forEach((r, i) => rows.push({ key: r.id, kind: "r", c: r, parent: c.id, last: i === rs.length - 1 }));
        }
        return rows;
    }
    function commentSlots(it) {
        const n = it && it.comments ? it.comments.length : 0;
        return talkRows(it).length + (!detailsCommentsAll && n > commentsFirst ? 1 : 0);
    }
    // OK held down (the press squeeze)
    property bool pressing: false

    readonly property var rows: TvData.rows(section)
    readonly property var rowData: rows[Math.max(0, Math.min(rows.length - 1, row))] || null
    function colOf(r) {
        const rd = rows[r];
        if (!rd)
            return 0;
        const c = _cols[section + "/" + rd.key] || 0;
        return Math.max(0, Math.min(rd.items.length - 1, c));
    }
    readonly property int col: { _cols; return colOf(row); }
    // the item the hero and the backdrop follow (the last focused card, also while the keys are in the bar)
    readonly property var item: page ? (page.kind === "search"
            ? (searchFocus === "results" ? (searchScope === "spotify" && searchNav ? (searchNav.item || null) : (searchItems[searchIndex] || null)) : null)
            : page.kind === "channel" ? _chanArt : page.kind === "musicNow" ? musicArt : page.item)
        : nav ? nav.item || null : (rowData ? rowData.items[col] || null : null)
    // the hero folds to its compact form from the second row down
    readonly property bool compact: !nav && zone === "rows" && row > 0

    // a channel's page: the backdrop is its banner, blurred (it comes in after the page opens)
    readonly property var _chanArt: {
        if (!page || page.kind !== "channel")
            return null;
        TvYouTube.thumbsRev;
        const b = TvYouTube.thumbOf("chb-" + page.item.channelId);
        return Object.assign({}, page.item, { backdrop: b || page.item.thumb || "", backdropWide: true, backdropSoft: true });
    }

    function _setCol(r, c) {
        const rd = rows[r];
        if (!rd)
            return;
        const next = Object.assign({}, _cols);
        next[section + "/" + rd.key] = Math.max(0, Math.min(rd.items.length - 1, c));
        _cols = next;
    }

    // dir: "up" | "down" | "left" | "right"
    function move(dir) {
        if (playerOpen) {
            playerKey(dir);
            return;
        }
        if (page && page.kind === "details") {
            _moveDetails(dir);
            return;
        }
        if (page && page.kind === "search") {
            _moveSearch(dir);
            return;
        }
        if (page && page.kind === "channel") {
            if (channelNav)
                channelNav.move(dir);
            return;
        }
        if (page && page.kind === "anime") {
            if (animeNav)
                animeNav.move(dir);
            return;
        }
        if (page && page.kind === "musicNow") {
            if (musicNav)
                musicNav.move(dir);
            return;
        }
        if (shotViewer) {
            if (dir === "left") stepShot(-1);
            else if (dir === "right") stepShot(1);
            return;
        }
        if (page && (page.kind === "settings" || page.kind === "gameAdd" || page.kind === "gameArt" || page.kind === "guide")) {
            if (pageNav)
                pageNav.move(dir);
            return;
        }
        if (zone === "tabs") {
            if (barItem !== "") {
                if (dir === "left" || dir === "right")
                    _barStep(dir === "right" ? 1 : -1);
                else if (dir === "down" && (nav || rows.length > 0)) {
                    barItem = "";
                    zone = nav ? "rows" : "hero";
                }
            } else if (dir === "right" && section === sections[sections.length - 1]
                    || dir === "left" && section === sections[0]) {
                _barStep(dir === "right" ? 1 : -1);
            } else if (dir === "left" || dir === "right") {
                stepSection(dir === "right" ? 1 : -1);
            } else if (dir === "down" && (nav || rows.length > 0)) {
                zone = nav ? "rows" : "hero";
            }
        } else if (nav) {
            if (!nav.move(dir))
                zone = "tabs";
        } else if (zone === "hero") {
            if (dir === "left" || dir === "right")
                heroAction = dir === "right" ? 1 : 0;
            else if (dir === "up")
                zone = "tabs";
            else if (dir === "down") {
                row = 0;
                zone = "rows";
            }
        } else {
            if (rows.length === 0) {
                zone = "tabs";
                return;
            }
            if (dir === "left" || dir === "right")
                _setCol(row, col + (dir === "right" ? 1 : -1));
            else if (dir === "down")
                row = Math.min(rows.length - 1, row + 1);
            else if (row > 0)
                row = row - 1;
            else {
                heroAction = 0;
                zone = "hero";
            }
        }
    }
    function _moveDetails(dir) {
        const shots = (page.item && page.item.kind === "game" && page.item.shots) ? page.item.shots : [];
        const n = shots.length > 0 ? shots.length : (page.item && page.item.list ? page.item.list.length : 0);
        const nc = commentSlots(page.item);
        // a video's "More from" list or a game's screenshots shelf is a sideways shelf (TvDetails)
        const shelf = !!page.item.vid || shots.length > 0;
        const into = () => shots.length > 0 ? 0 : Math.max(0, page.item.list.findIndex(e => e.current));
        if (detailsChannel) {
            if (dir === "down")
                detailsChannel = false;
        } else if (detailsComment >= 0) {
            // a video's comments sit under its shelf: up from the first one goes back onto the shelf
            if (dir === "down") {
                if (detailsComment < nc - 1)
                    detailsComment++;
            } else if (dir === "up") {
                detailsComment--;
                if (detailsComment < 0 && n > 0)
                    detailsRow = into();
            }
        } else if (shelf && detailsRow >= 0) {
            if (dir === "left" || dir === "right")
                detailsRow = Math.max(0, Math.min(n - 1, detailsRow + (dir === "right" ? 1 : -1)));
            else if (dir === "up")
                detailsRow = -1;
            else if (dir === "down" && nc > 0) {
                detailsRow = -1;
                detailsComment = 0;
            }
        } else if (detailsRow < 0) {
            if (dir === "left" || dir === "right") {
                // the next usable pill that way (Like / Save stay dimmed until the account's state is read)
                const acts = detailsActions(page.item), d = dir === "right" ? 1 : -1;
                for (let i = detailsAction + d; i >= 0 && i < acts.length; i += d)
                    if (detailsUsable(page.item, acts[i])) {
                        detailsAction = i;
                        break;
                    }
            } else if (dir === "up" && hasChannelLine(page.item))
                detailsChannel = true;
            else if (dir === "down" && shelf && n === 0 && nc > 0)
                detailsComment = 0;
            else if (dir === "down" && n > 0)
                // into the list on the entry you're on (the next episode, the volume being read), else the first
                detailsRow = Math.max(0, page.item.list.findIndex(e => e.current));
        } else if (dir === "down") {
            detailsRow = Math.min(n - 1, detailsRow + 1);
        } else if (dir === "up") {
            detailsRow = detailsRow - 1;
        }
    }
    function _moveSearch(dir) {
        const n = searchItems.length, c = searchCols;
        if (searchFocus === "field") {
            if (dir === "down") {
                searchFocus = "scopes";
                searchScopeIndex = Math.max(0, searchScopes.indexOf(searchScope));
            }
        } else if (searchFocus === "scopes") {
            if (dir === "left" || dir === "right") {
                searchScopeIndex = Math.max(0, Math.min(searchScopes.length - 1, searchScopeIndex + (dir === "right" ? 1 : -1)));
            } else if (dir === "up") {
                searchFocus = "field";
            } else if (dir === "down") {
                if (!searchEmpty && n > 0) {
                    searchFocus = "results";
                    if (searchScope === "spotify" && searchNav && searchNav.enter)
                        searchNav.enter();
                    else
                        searchIndex = 0;
                } else if (searchEmpty && searchRecents.length > 0) {
                    searchFocus = "recents";
                    searchRecent = 0;
                }
            }
        } else if (searchFocus === "recents") {
            if (dir === "left" || dir === "right") {
                searchRecent = Math.max(0, Math.min(searchRecents.length - 1, searchRecent + (dir === "right" ? 1 : -1)));
            } else if (dir === "up") {
                searchRecent = -1;
                searchFocus = "scopes";
            }
        } else if (searchFocus === "results") {
            if (searchScope === "spotify" && searchNav && searchNav.move) {
                if (!searchNav.move(dir))
                    searchFocus = "scopes";
            } else if (dir === "left" || dir === "right") {
                searchIndex = Math.max(0, Math.min(n - 1, searchIndex + (dir === "right" ? 1 : -1)));
            } else if (dir === "down") {
                searchIndex = Math.min(n - 1, searchIndex + c);
            } else if (searchIndex - c < 0) {
                searchIndex = -1;
                searchFocus = "scopes";
            } else {
                searchIndex = searchIndex - c;
            }
        }
    }

    // ---- the search page: separated scopes (YouTube · Spotify · Library) ----
    // What the field holds (TvSearch writes it as you type). Each scope is independent:
    // - "youtube": TvYouTube.search(q) on Enter, TvYouTube.recent recents, 4-col 16:9 grid
    // - "spotify": TvMusic.search(q) on Enter, TvMusic.searchRecent recents, structured artists/tracks/albums layout
    // - "library": instant local filter across anime, manga, games & Spotify playlists/albums (zero network)
    property string searchScope: "youtube"
    readonly property var searchScopes: ["youtube", "spotify", "library"]
    property string searchFocus: "field"
    property int searchScopeIndex: 0
    property var searchNav: null
    property string searchText: ""
    readonly property bool searchEmpty: searchText.trim() === ""
    readonly property var searchRecents: searchScope === "spotify" ? TvMusic.searchRecent.slice(0, 8)
        : searchScope === "youtube" ? TvYouTube.recent.slice(0, 8) : []
    property int searchRecent: -1
    function _norm(x) {
        return String(x || "").toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g, "")
            .replace(/[\s\-_:;,.!?'"~・、。()\[\]「」『』]+/g, " ").trim();
    }
    readonly property var searchLocal: {
        const words = _norm(searchText).split(" ").filter(w => w !== "");
        if (words.length === 0)
            return [];
        const out = [], seen = {};
        const add = (list, label) => {
            for (const it of list || []) {
                if (out.length >= 24)
                    return;
                const name = _norm([it.title, it.romaji, it.native, it.series].filter(x => x).join(" "));
                if (seen[it.key] || seen[label + name] || !words.every(w => name.indexOf(w) >= 0))
                    continue;
                seen[it.key] = seen[label + name] = true;
                // the tile's line under the title says where it lives
                out.push(Object.assign({}, it, { byline: label + (it.detail ? " · " + it.detail : "") }));
            }
        };
        add(TvAnime.franchises, "Anime");
        add(TvAnime.movies, "Anime");
        add(TvManga.library, "Manga");
        add(TvGames.items, "Game");
        add(TvMusic.playlists, "Playlist");
        add(TvMusic.albums, "Album");
        return out;
    }
    readonly property var searchItems: {
        if (searchEmpty)
            return [];
        const q = searchText.trim();
        if (searchScope === "youtube")
            return TvYouTube.query === q ? TvYouTube.results : [];
        if (searchScope === "spotify")
            return TvMusic.query === q ? TvMusic.results : [];
        return searchLocal;
    }
    readonly property bool searchBusy: searchScope === "youtube" ? TvYouTube.searching
        : searchScope === "spotify" ? TvMusic.searching : false
    property int searchIndex: -1
    readonly property int searchCols: 4
    function runSearch(q) {
        const s = (q !== undefined ? String(q) : searchText).trim();
        if (s === "")
            return;
        if (searchScope === "youtube")
            TvYouTube.search(s);
        else if (searchScope === "spotify")
            TvMusic.search(s);
    }
    function setSearchScope(scope) {
        const idx = searchScopes.indexOf(scope);
        if (idx < 0)
            return;
        searchScope = scope;
        searchScopeIndex = idx;
        searchIndex = -1;
        searchRecent = -1;
        if (searchNav && searchNav.reset)
            searchNav.reset();
        const q = searchText.trim();
        if (q !== "") {
            if (scope === "youtube" && TvYouTube.query !== q)
                TvYouTube.search(q);
            else if (scope === "spotify" && TvMusic.query !== q)
                TvMusic.search(q);
        }
    }
    // the page's field takes the typing (TvSearch focuses it while searchFocus === "field")
    function openSearch(q, scope) {
        const target = searchScopes.indexOf(scope) >= 0 ? scope : (section === "music" ? "spotify" : "youtube");
        searchScope = target;
        searchScopeIndex = searchScopes.indexOf(target);
        searchText = q || "";
        searchIndex = -1;
        searchRecent = -1;
        searchFocus = "field";
        if (searchNav && searchNav.reset)
            searchNav.reset();
        if (searchText.trim() !== "")
            runSearch(searchText);
        if (!page || page.kind !== "search")
            push({ kind: "search", item: null });
    }
    function focusSearchField() {
        if (page && page.kind === "search") {
            searchFocus = "field";
            searchIndex = -1;
            searchRecent = -1;
        }
    }
    function focusSearchScope(i) {
        if (page && page.kind === "search") {
            searchFocus = "scopes";
            searchScopeIndex = Math.max(0, Math.min(searchScopes.length - 1, i));
            searchIndex = -1;
            searchRecent = -1;
        }
    }
    function focusSearch(i) {
        if (page && page.kind === "search") {
            searchRecent = -1;
            searchIndex = i;
            searchFocus = i < 0 ? "field" : "results";
        }
    }
    function focusRecent(i) {
        if (page && page.kind === "search") {
            searchIndex = -1;
            searchRecent = i;
            searchFocus = i < 0 ? "field" : "recents";
        }
    }
    // a recent search picked: it fills the field and runs in the active scope; the keys go back to the field
    function pickRecent(i) {
        const q = searchRecents[i];
        if (!q)
            return;
        searchRecent = -1;
        searchIndex = -1;
        searchFocus = "field";
        searchText = q;
        runSearch(q);
    }
    // a result: an anime has its own page, the rest their details (TvState.openDetails)
    function openResult(r) {
        if (r.kind === "franchise" || r.kind === "anime" && !r.ytChannel)
            openAnime(r);
        else
            openDetails(r);
    }

    // hover only moves the focus after a real pointer move: rows springing under a resting pointer must not
    // pull the focus along
    property real _pointerAt: 0
    function pointerMoved() {
        _pointerAt = Date.now();
        pointerMode = true;
        wakeAmbient();
    }
    // the pointer drives: the layout holds still (rows don't scroll to the hovered card, the stack doesn't pin
    // the hovered row, the hero doesn't fold), so the focus can't chase the pointer. A key or the wheel ends it.
    property bool pointerMode: false
    // a key or a wheel notch also ends the pointer's hover window: the layout then springs under a resting
    // pointer, and the cards sliding under it must not take the focus (that chased the focus across a row)
    function keysDrive() {
        pointerMode = false;
        _pointerAt = 0;
        wakeAmbient();
        keysDriven();
    }
    // keys or the wheel took over (the pointer layer measures the next real move from here)
    signal keysDriven
    function pointerLive() { return Date.now() - _pointerAt < 200; }
    // pointer: focus a card (hover) or a hero pill
    function focusCard(r, c) {
        if (page)
            return;
        _setCol(r, c);
        row = r;
        zone = "rows";
    }
    function focusHero(i) {
        if (page)
            return;
        heroAction = i;
        zone = "hero";
    }
    // pointer on a details page: a pill (row -1, action 0/1) or a list row
    function focusDetails(action, r) {
        if (!page || page.kind !== "details" || playerOpen)
            return;
        detailsRow = r;
        detailsComment = -1;
        detailsChannel = false;
        if (r < 0)
            detailsAction = action;
    }
    // pointer on a video's channel line
    function focusChannelLine() {
        if (!page || page.kind !== "details" || playerOpen || !hasChannelLine(page.item))
            return;
        detailsRow = -1;
        detailsComment = -1;
        detailsChannel = true;
    }
    // pointer on a comment (or the Show more pill)
    function focusComment(i) {
        if (!page || page.kind !== "details" || playerOpen)
            return;
        detailsRow = -1;
        detailsChannel = false;
        detailsComment = i;
    }
    // OK: the tabs drop to the hero; the hero's first pill plays, its second and a card open the details; on a
    // details page the first pill plays the current entry, a list row plays that entry
    function ok() {
        if (playerOpen) {
            playerKey("ok");
            return;
        }
        if (page && page.kind === "search") {
            if (searchFocus === "scopes") {
                setSearchScope(searchScopes[searchScopeIndex]);
                return;
            }
            if (searchFocus === "recents" && searchRecent >= 0) {
                pickRecent(searchRecent);
                return;
            }
            if (searchFocus === "results") {
                if (searchScope === "spotify" && searchNav && searchNav.ok) {
                    searchNav.ok();
                    return;
                }
                const r = searchItems[searchIndex];
                if (r)
                    openResult(r);
            }
            return;
        }
        if (page && page.kind === "channel") {
            if (channelNav)
                channelNav.ok();
            return;
        }
        if (page && page.kind === "anime") {
            if (animeNav)
                animeNav.ok();
            return;
        }
        if (page && page.kind === "musicNow") {
            if (musicNav)
                musicNav.ok();
            return;
        }
        if (shotViewer) {
            pinShotAsHero(shotViewer.gid, shotViewer.shots[shotViewer.index]);
            return;
        }
        if (page && (page.kind === "settings" || page.kind === "gameAdd" || page.kind === "gameArt" || page.kind === "guide")) {
            if (pageNav)
                pageNav.ok();
            return;
        }
        if (page) {
            if (page.kind !== "details")
                return;
            const it = page.item, list = it.list || [];
            if (detailsChannel) {
                channelOf(it);
                return;
            }
            // a comment: nothing to do; the Show more pill opens the rest (the focus stays on the slot, now the
            // sixth comment)
            if (detailsComment >= 0) {
                const rows = talkRows(it), row = rows[detailsComment];
                if (!row) {
                    // the Show more pill
                    detailsCommentsAll = true;
                } else if (row.kind === "c" && (row.c.replies || []).length > 0) {
                    // a comment's thread opens under it (the focus stays on the comment)
                    const next = Object.assign({}, detailsThreads);
                    if (next[row.c.id])
                        delete next[row.c.id];
                    else
                        next[row.c.id] = true;
                    detailsThreads = next;
                }
                return;
            }
            const pill = detailsActions(it)[detailsAction] || "play";
            if (detailsRow >= 0 && it.kind === "game" && it.shots && it.shots.length > 0)
                openShotViewer(it, detailsRow);
            else if (detailsRow >= 0)
                act(it, list[detailsRow] || null);
            else if (pill === "play")
                act(it, list.find(e => e.current) || null);
            else if (pill === "alt")
                alt(it);
            else if (pill === "art")
                openGameArt(it);
            else if (detailsUsable(it, pill)) {
                const a = TvYouTube.acct[it.vid];
                if (pill === "like")
                    TvYouTube.setLiked(it.vid, !a.liked);
                else
                    TvYouTube.setSaved(it.vid, !a.saved);
            }
            return;
        }
        if (zone === "tabs" && barItem !== "") {
            barAct(barItem);
        } else if (zone === "tabs") {
            zone = nav ? "rows" : rows.length > 0 ? "hero" : "tabs";
        } else if (zone === "rows" && nav) {
            if (nav.ok)
                nav.ok();
            else if (item)
                openDetails(item);
        } else if (zone === "hero" && item) {
            if (heroAction === 0)
                act(item, null);
            else
                openDetails(item);
        } else if (zone === "rows" && item) {
            // the YouTube status card: OK tries again (its hero's second pill opens the browser)
            if (item.kind === "ytstatus")
                act(item, null);
            else
                openDetails(item);
        }
    }
    // ---- a YouTube channel's page (Ui/TvChannel) ----
    // the page on screen sets itself here: move(dir), ok()
    property var channelNav: null
    // id, title, avatar (a file url or ""); a page for the same channel further down the stack is gone back to
    // instead of stacking a second one
    function openChannel(id, title, avatar) {
        if (!id)
            return;
        const at = stack.findIndex(p => p.kind === "channel" && p.item.channelId === id);
        if (at >= 0) {
            stack = stack.slice(0, at + 1);
            return;
        }
        push({ kind: "channel", item: { key: "ytchan:" + id, kind: "ytchannel", channelId: id, title: title || "",
            thumb: avatar || TvYouTube.thumbOf("ch-" + id), jp: /[぀-ヿ一-鿿]/.test(title || "") } });
        TvYouTube.channelInfo(id);
    }
    // the player's channel line: the player stays (paused) under the channel's page
    function channelOf(it) {
        if (it && it.channelId)
            openChannel(it.channelId, it.channel || "", TvYouTube.thumbOf("ch-" + it.channelId));
    }

    function openDetails(it) {
        // an anime has its own page (Ui/TvAnimeDetails)
        if (it.kind === "anime" && !it.ytChannel) {
            openAnime(it);
            return;
        }
        if (it.ytChannel) {
            openChannel(it.channelId, it.title, it.thumb);
            return;
        }
        if (it.kind === "ytsearch") {
            openSearch(it.query);
            return;
        }
        // the YouTube status card's second pill: sign in on youtube.com in the browser, with TV out of the way
        if (it.kind === "ytstatus") {
            leave();
            Quickshell.execDetached(["librewolf", "--new-window", "https://www.youtube.com"]);
            return;
        }
        // manga has no details page: a book opens in the reader
        if (it.kind === "manga") {
            act(it, null);
            return;
        }
        const cur = (it.list || []).findIndex(e => e.current);
        detailsAction = 0;
        detailsRow = -1;
        detailsComment = -1;
        detailsChannel = false;
        detailsCommentsAll = false;
        detailsThreads = {};
        push({ kind: "details", item: it, current: cur });
        // a playlist's tracks come in after the page opens
        TvData.expand(it, full => {
            const i = tv.stack.findIndex(p => p.kind === "details" && p.item.key === full.key);
            if (i < 0)
                return;
            const next = tv.stack.slice();
            next[i] = Object.assign({}, next[i], { item: full });
            tv.stack = next;
        });
    }
    // ---- the music now-playing page (page kind "musicNow", Ui/TvMusicNow, its own navigator musicNav): the song's
    // cover beside its lyrics (view "lyrics") or the queue (view "queue"); the backdrop is the cover, soft ----
    property var musicNav: null
    readonly property var musicArt: TvMusic.hasTrack && TvMusic.player.trackArtUrl
        ? { backdrop: TvMusic.player.trackArtUrl, backdropWide: true, backdropSoft: true } : null
    function openMusicNow(view) {
        if (page && page.kind === "musicNow") {
            if (musicNav)
                musicNav.view = view || "lyrics";
            return;
        }
        push({ kind: "musicNow", view: view || "lyrics", item: null });
    }
    // the song card in the corner: a song plays, no video is in the corner, and nothing else shows it (the Music
    // tab's hero, Home's Now playing tile, the now-playing page)
    readonly property bool musicMini: TvMusic.playing && !mini && !playerOpen && shown
        && !((section === "music" || section === "home") && !page) && !(page && page.kind === "musicNow")

    // ---- an anime's details page (page kind "anime", Ui/TvAnimeDetails, its own navigator animeNav): a franchise
    // opens on the part to go on with, its parts as the Seasons shelf; the backdrop is the part's still when there
    // is one. An episode card or a Continue card opens its part's page ----
    property var animeNav: null
    property int _animeSeq: 0
    function openAnime(it) {
        if (!it)
            return;
        // a card that is one episode of a part (the player's strip) or a Continue card: its part
        const own = it.key && !it.franchise ? TvAnime.library.find(p => p.key === it.key) || it : it;
        const fr = own.franchise ? own : TvAnime.franchiseOf(own);
        const parts = fr ? fr.parts || [own] : own.parts || [own];
        const part = own.franchise ? own.cont || parts[0] : own;
        TvAnime.wantFrames(part);
        // (seq: the page's identity; a season swap replaces its item, not the page)
        push({ kind: "anime", item: _animeDetails(part, parts), seq: ++_animeSeq });
    }
    function _animeDetails(part, parts) {
        TvAnime.wantStill(part);
        const still = TvAnime.stillOf(part);
        return Object.assign({}, part, still !== "" ? { backdrop: still, backdropWide: true, backdropPoster: "" } : {},
            { parts: parts.length > 1 ? parts : [] });
    }
    // the Seasons shelf: swap the page to part i
    function animePart(i) {
        if (!page || page.kind !== "anime")
            return;
        const parts = page.item.parts || [], p = parts[i];
        if (!p || p.key === page.item.key)
            return;
        TvAnime.wantFrames(p);
        _replaceDetails(_animeDetails(p, parts));
    }
    function _replaceDetails(it) {
        const i = stack.findIndex(p => p.kind === "anime");
        if (i < 0)
            return;
        const next = stack.slice();
        next[i] = Object.assign({}, next[i], { item: it });
        stack = next;
    }
    // an anime details page follows the library (an episode watched, a still made): the same part, fresh
    function _refreshAnime() {
        const d = stack.find(p => p.kind === "anime");
        if (!d)
            return;
        const k = d.item.key;
        const fr = TvAnime.franchises.find(f => (f.parts || []).some(p => p.key === k));
        const parts = fr ? fr.parts : (d.item.parts || []);
        const part = parts.find(p => p.key === k) || TvAnime.library.find(p => p.key === k);
        if (!part)
            return;
        const fresh = _animeDetails(part, parts.length > 1 ? parts : []);
        // (a new list rebuilds the page's rows: only when something on it changed)
        if (fresh.backdrop !== d.item.backdrop || JSON.stringify(fresh.list) !== JSON.stringify(d.item.list)
                || fresh.parts.length !== d.item.parts.length)
            _replaceDetails(fresh);
    }
    Connections {
        target: TvAnime
        function onFranchisesChanged() { tv._refreshAnime(); }
        function onStillsChanged() { tv._refreshAnime(); }
    }

    Connections {
        target: TvMusic
        function onFailed(message) { tv.say(message, "error"); }
    }

    // Play / Resume / Read on an item, or on one entry of its list (an episode, a volume, a track). Anime plays in
    // TV's player page (anime files, YouTube videos), music on TV's own Spotify (TvMusic), manga in the main shell's
    // reader (read); games wait for phase 5.
    function act(it, entry) {
        if (!it)
            return;
        switch (it.kind) {
        case "music": {
            const target = entry && entry.play ? entry.play : it.play, at = entry && entry.play ? entry.at : it.at;
            // a track inside a loaded list: the list from it on is the fallback if Soloist drops the context
            stopMini();
            if (TvMusic.play(target, at, entry ? TvMusic.tailOf(it.list, at) : []))
                say("Playing on Spotify", "music_note");
            break;
        }
        case "anime": {
            const path = entry && entry.path ? entry.path : it.path;
            if (!path) {
                say("No episode file found", "error");
                break;
            }
            // the episodes from this one on play one after another
            const eps = (it.list || []).filter(e => e.path);
            const from = eps.findIndex(e => e.path === path);
            const queue = from < 0 ? null : eps.slice(from).map(e => ({ path: e.path, title: it.title + " · " + e.title, art: "", n: e.n, len: e.len }));
            play(it, path, { title: queue ? queue[0].title : it.title, queue: queue });
            break;
        }
        case "manga": read(entry && entry.volume !== undefined ? entry.volume : it.volume); break;
        case "planning":
            if (it.siteUrl) {
                Qt.openUrlExternally(it.siteUrl);
                say("Opened on AniList", "open_in_new");
            }
            break;
        case "youtube": {
            const list = it.list || [];
            const e = entry && entry.url ? entry : it.playlist ? list[0] : null;
            if (!(e ? e.url : it.url)) {
                say(it.playlist ? "The playlist is still loading" : "No video to play", "info");
                break;
            }
            // a premiere or a stream that hasn't begun: nothing to play yet
            if (!e && it.upcoming) {
                say("This hasn't started yet", "schedule");
                break;
            }
            const q = x => ({ path: x.url, title: x.title, art: TvYouTube.thumbOf(x.vid), vid: x.vid, start: TvYouTube.startFor(x.vid, x.start), len: x.len });
            if (it.playlist) {
                // a playlist plays on from the chosen video
                const queue = list.slice(Math.max(0, list.indexOf(e))).map(q);
                play(it, e.url, { title: e.title, art: queue[0].art, start: queue[0].start, queue: queue });
            } else if (e && !e.current) {
                // another video from the list (a channel's): it plays as itself
                const own = TvYouTube.itemOf(e);
                play(own, e.url, { title: e.title, art: own.backdrop, start: q(e).start });
            } else {
                play(it, it.url, { start: TvYouTube.startFor(it.vid, it.start) });
            }
            break;
        }
        case "ytstatus":
            TvYouTube.refreshFeeds(true);
            break;
        case "ytsearch": openSearch(it.query); break;
        case "game": playGame(it); break;
        default: say("Not available yet", "info");
        }
    }

    // the details page's action pills, left to right (detailsAction indexes these): Play, the item's second action
    // (alt "" = none), and on a YouTube video Like + Save to Watch later (account writes, TvYouTube.setLiked/setSaved)
    function detailsActions(it) {
        const a = ["play"];
        if (it && it.alt !== "")
            a.push("alt");
        if (it && it.kind === "youtube" && it.vid && !it.playlist)
            a.push("like", "save");
        if (it && it.kind === "game" && it.source === "own")
            a.push("art");
        return a;
    }
    function detailsUsable(it, key) {
        return key !== "like" && key !== "save" || !!it && !!TvYouTube.acct[it.vid];
    }

    // the details page's second pill: Mark watched (the episode to continue), Mark read (the volume shown), Like
    // (a song), Shuffle (a list), Refresh info (a game)
    function alt(it) {
        switch (it.kind) {
        case "anime": {
            const cur = (it.list || []).find(e => e.current);
            const path = cur && cur.path ? cur.path : it.path;
            if (TvAnime.markWatched(path))
                say((cur ? cur.title : it.title) + " marked watched", "check");
            break;
        }
        case "manga": {
            const cur = (it.list || []).find(e => e.current);
            TvManga.markRead(it.volume, ok => say(ok ? (cur ? cur.title : "Volume") + " marked read" : "Couldn't mark it read", ok ? "check" : "error"));
            break;
        }
        case "music":
            if (it.uri)
                TvMusic.like(it.uri, ok => say(ok ? "Added to Liked songs" : "Spotify didn't answer", ok ? "favorite" : "error"));
            else if (TvMusic.shuffle(it))
                say("Shuffling on Spotify", "shuffle");
            break;
        case "game":
            say("Fetching " + it.title + "'s info", "refresh");
            TvGames.refetch(it.gid, null, ok => { if (ok) say(it.title + " is up to date", "check"); });
            break;
        default:
            say("Not available yet", "info");
        }
    }

    // ---- sheets over everything (the player too): the power menu (Ui/TvPower), quick settings (Ui/TvQuick) ----
    // "" | "power" | "quick" | "confirm" | "help" (the cheat sheet, Ui/TvHelp). A sheet takes the keys while it is up (TvStage hands them over and back).
    property string sheet: ""
    function openSheet(name) {
        if (!shown || !live)
            return;
        if (name === "power")
            powerIndex = 0;
        sheet = name;
    }
    function closeSheet() { sheet = ""; }
    function toggleSheet(name) {
        if (sheet === name)
            closeSheet();
        else
            openSheet(name);
    }

    // a yes / no question (Ui/TvConfirm): { kind, question, body, action, actionIcon, thumb, glyph, ...args };
    // focus 0 = Cancel (the safe one), 1 = the action. confirmPick runs the action by kind.
    property var confirm: null
    property int confirmIndex: 0
    function ask(q) {
        confirm = q;
        confirmIndex = 0;
        openSheet("confirm");
    }
    function askUnsubscribe(id, title, thumb) {
        ask({ kind: "unsub", channelId: id, thumb: thumb || "", glyph: "person",
              question: "Unsubscribe from " + (title || "this channel") + "?",
              body: "Its videos leave your Subscriptions feed and the channel strip.",
              action: "Unsubscribe", actionIcon: "person_remove" });
    }
    function confirmPick(i) {
        closeSheet();
        const c = confirm;
        if (i !== 1 || !c)
            return;
        if (c.kind === "unsub")
            TvYouTube.setSubscribed(c.channelId, false);
        else if (c.kind === "removeRoot")
            removeGameRoot(c.path);
        else if (c.kind === "stopLaunch")
            cancelLaunch();
        else if (c.kind === "forgetPhones")
            TvRemote.forget();
    }

    // the phone remote's pairing card (Ui/TvPair, sheet "pair"): a fresh QR code + the paired phones; focus
    // 0 = Forget all (only with phones), 1 = Done. `fresh` = a code was just made (the app's Show code)
    property int pairIndex: 1
    function openPair(fresh) {
        if (!TvRemote.up) {
            say("Phone remote isn't running", "error");
            return;
        }
        if (!fresh)
            TvRemote.pair();
        TvRemote.devices();
        pairIndex = 1;
        openSheet("pair");
    }
    function pairPick(i) {
        if (i === 0 && TvRemote.paired.length > 0)
            ask({ kind: "forgetPhones", glyph: "mobile_cancel",
                  question: "Forget every paired phone?",
                  body: "Each one has to scan a new code before it can drive TV again.",
                  action: "Forget all", actionIcon: "delete" });
        else
            closeSheet();
    }
    Connections {
        target: TvRemote
        // an unpaired phone found TV and asks for the code: show it if TV is up and free
        function onCodeAsked() {
            if (tv.shown && tv.live && (tv.sheet === "" || tv.sheet === "pair"))
                tv.openPair(true);
        }
    }

    // the power menu's tiles (shapes as the desktop power menu's: Lock cookie9, Sleep cookie4, Restart sunny,
    // Shut down boom); role picks the colour pair
    readonly property var powerActions: [
        { kind: "desktop", icon: "desktop_windows", label: "Desktop", desc: "Switch to the desktop", role: "primary", shape: "pentagon" },
        { kind: "sleep", icon: "bedtime", label: "Sleep", desc: "Lock, then sleep until you wake it", role: "primary", shape: "cookie4" },
        { kind: "lock", icon: "lock", label: "Lock", desc: "Lock the screen", role: "primary", shape: "cookie9" },
        { kind: "reboot", icon: "restart_alt", label: "Restart", desc: "Close your apps, then restart", role: "tertiary", shape: "sunny" },
        { kind: "poweroff", icon: "power_settings_new", label: "Shut down", desc: "Close your apps, then power off", role: "error", shape: "boom" }
    ]
    property int powerIndex: 0
    function powerMove(d) { powerIndex = Math.max(0, Math.min(powerActions.length - 1, powerIndex + d)); }
    // Desktop leaves TV here; the rest go through the main shell (Services/Tv `power`): lock and sleep happen over
    // TV, restart / shut down run its Power flow, and TV steps aside (like the reader hand-off) for the closing
    // card, coming back if it is cancelled. The mode stays tv, so the next login starts in TV.
    // the keys while a sheet is up (its own keys and IPC `key`): up | down | left | right | ok | back
    function sheetKey(name) {
        if (sheet === "confirm") {
            if (name === "left" || name === "right")
                confirmIndex = name === "right" ? 1 : 0;
            else if (name === "ok")
                confirmPick(confirmIndex);
            else if (name === "back")
                closeSheet();
        } else if (sheet === "pair") {
            if (name === "left" || name === "right")
                pairIndex = name === "right" || TvRemote.paired.length === 0 ? 1 : 0;
            else if (name === "ok")
                pairPick(pairIndex);
            else if (name === "back")
                closeSheet();
        } else if (sheet === "power") {
            if (name === "left" || name === "right")
                powerMove(name === "right" ? 1 : -1);
            else if (name === "ok")
                power(powerActions[powerIndex].kind);
            else if (name === "back")
                closeSheet();
        } else if (sheet === "quick") {
            if (name === "back")
                closeSheet();
            else
                quickKey(name);
        } else if (sheet === "help") {
            if (name === "back")
                closeSheet();
            else
                helpKey(name);
        } else if (sheet === "notifs") {
            if (name === "back")
                closeSheet();
            else
                notifsKey(name);
        } else if (sheet === "vibe") {
            if (name === "back")
                closeSheet();
            else
                vibeKey(name);
        } else if (sheet === "ask") {
            if (name === "back")
                closeSheet();
            else
                askKey(name);
        }
    }
    signal notifsKey(string name)
    signal vibeKey(string name)
    signal askKey(string name)
    function openNotifs() {
        TvNotifs.syncFromMain();
        TvNotifs.markRead();
        openSheet("notifs");
    }
    function openVibe() {
        TvWatchlist.refreshPeriod();
        if (sheet === "vibe")
            closeSheet();
        else
            openSheet("vibe");
    }
    function openAsk() {
        openSheet("ask");
    }
    function openGuide() {
        sheet = "";
        TvGuide.refresh(false);
        if (page && page.kind === "guide")
            return;
        push({ kind: "guide", item: null });
    }
    // a key for the cheat sheet (Ui/TvHelp keeps its own tabs and rows): up | down | left | right | ok
    signal helpKey(string name)
    // where the player's keys are, for the cheat sheet (Ui/TvPlayer keeps it): hidden | controls | shelf | panel |
    // end | sheet | walk | card; "" with the player closed
    property string helpAt: ""
    // a key for the quick settings sheet (Ui/TvQuick keeps its own rows and focus): up | down | left | right | ok
    signal quickKey(string name)
    function power(kind) {
        closeSheet();
        if (kind === "desktop") {
            leave();
            return;
        }
        if (mainShell === "none") {
            say("No shell to do that", "error");
            return;
        }
        powerCall.kind = kind;
        powerCall.command = ["qs", "ipc", "-p", mainShell, "call", "tv", "power", kind];
        powerCall.running = true;
    }
    Process {
        id: powerCall
        property string kind
        stdout: StdioCollector {
            onStreamFinished: {
                if (text.trim() !== "away")
                    return;
                tv.quick = true;
                tv.away = true;
                tv.shown = false;
            }
        }
        onExited: code => {
            if (code !== 0)
                tv.say("The shell didn't answer", "error");
        }
    }

    // ---- games: Settings and Add game pages, playing ----
    // The page on screen (kind "settings": Ui/TvSettings; kind "gameAdd": Ui/TvGameAdd; kind "gameArt":
    // Ui/TvGameArt) sets itself here: move(dir), ok(), and for gameAdd back() → true when it stepped back inside the page.
    property var pageNav: null
    // section: "general" | "games"
    function openSettings(section) {
        const at = stack.findIndex(p => p.kind === "settings");
        if (at >= 0)
            stack = stack.slice(0, at + 1);
        else
            push({ kind: "settings", section: section || "general", item: { key: "tv:settings", kind: "settings", title: "Settings" } });
        sheet = "";
        show();
    }
    // the add-game page, its browser at `path` (default: the first games root). `forRoot` = the page picks a folder
    // for Settings instead of adding a game: "root" adds a games root, "prefix" sets the Wine prefixes folder
    // (those browse the whole disk, from `path`'s parent with `path` focused)
    function openGameAdd(path, forRoot) {
        const mode = forRoot === "prefix" ? "prefix" : forRoot ? "root" : "";
        if (page && page.kind === "gameAdd")
            stack = stack.slice(0, -1);
        const title = mode === "prefix" ? "Wine prefixes folder" : mode ? "Add a games folder" : "Add game";
        push({ kind: "gameAdd", forRoot: mode, focusPath: mode ? (path || "") : "", item: { key: "tv:gameAdd", kind: "gameAdd", title: title } });
        const start = path || gameRoots[0] || "/mnt/GAME_DISK";
        TvGames.open(mode ? (start.replace(/\/+$/, "").replace(/\/[^/]*$/, "") || "/") : start);
        sheet = "";
        show();
    }
    // an own game's Change art page (Ui/TvGameArt), over its details; kind: the art kind to start on (cover)
    function openGameArt(it, kind) {
        if (!it || it.source !== "own")
            return;
        push({ kind: "gameArt", gid: it.gid, artKind: kind || "cover",
               item: { key: "tv:gameArt:" + it.gid, kind: "gameArt", title: "Change art", backdrop: it.backdrop, backdropWide: it.backdropWide } });
        sheet = "";
        show();
    }
    // Play: a game already running is gone back to; else it starts and TV steps aside (hidden, its page kept,
    // like the power flow) until the game ends or Home (SUPER+Escape) brings TV back over it
    readonly property var gameRunning: TvGames.running
    function playGame(it) {
        if (TvGames.running && TvGames.running.item.key === it.key) {
            if (!TvGames.launching || TvGames.launching.slow)
                _stepAside();
            return;
        }
        if (TvGames.running) {
            say(TvGames.running.item.title + " is still running", "sports_esports");
            return;
        }
        if (playing)
            stopMini();
        // the loading screen (Ui/TvGameLaunch) grows out of the Play pill pressed (none focused: the middle)
        const p = playPill;
        gameFrom = p && p.visible && p.focused ? p.mapToItem(null, 0, 0, p.width, p.height) : Qt.rect(0, 0, 0, 0);
        TvGames.launch(it);
    }
    // TvGames.launching while the game starts (TV stays up until its window is there, or the timeout)
    readonly property var gameLaunching: TvGames.launching
    // the loading screen is up (the timeout steps TV aside: "Still starting…" goes on behind it)
    readonly property bool launchUp: !!TvGames.launching && !TvGames.launching.slow
    // the focused Play pill (Games hero, Details) and where the loading screen grows from (window coordinates)
    property Item playPill: null
    property rect gameFrom: Qt.rect(0, 0, 0, 0)
    function cancelLaunch() {
        if (TvGames.launching)
            TvGames.cancel();
    }
    function askStopLaunch() {
        const it = TvGames.launching ? TvGames.launching.item : null;
        if (!it)
            return;
        ask({ kind: "stopLaunch", thumb: it.icon || it.poster || "", glyph: "sports_esports",
              question: "Stop launching " + it.title + "?",
              body: "The game closes before it opens.",
              action: "Stop", actionIcon: "stop" });
    }
    // Stepping aside onto the game hands the keys over first, while TV still covers the screen: TV lets go of the
    // keyboard (handOff), the game's window takes it (TvGames.focusGame, which also brings its workspace back:
    // Hyprland had focused the window left behind on the old one), then TV fades. Letting go as it fades instead
    // showed the old workspace (game_watch.py "The keys").
    property bool handOff: false
    function _stepAside() {
        sheet = "";
        if (!TvGames.running) {
            _away();
            return;
        }
        handOff = true;
        handOffFocus.restart();
        handOffWait.restart();
    }
    function _away() {
        handOff = false;
        quick = true;
        away = true;
        shown = false;
    }
    // (after the layer's keyboard release reached Hyprland, which refocuses the old window on it)
    property Timer handOffFocus: Timer {
        interval: 80
        onTriggered: if (tv.handOff) TvGames.focusGame()
    }
    property Timer handOffWait: Timer {
        interval: 350
        onTriggered: if (tv.handOff) tv._away()
    }
    // back to the workspace the game was started from, under TV once it covers the screen again (now, in Desktop mode)
    function _leaveGameWs() {
        if (shown)
            gameWsBack.restart();
        else
            TvGames.leaveGameWs();
    }
    property Timer gameWsBack: Timer {
        interval: 600
        onTriggered: TvGames.leaveGameWs()
    }
    function quitGame() {
        if (TvGames.running)
            TvGames.stop();
    }
    Connections {
        target: TvGames
        function onGameUp(item, late) { tv._stepAside(); }
        // the game's window went: TV comes back (Wine may still be closing; `ended` follows)
        function onGameDown(item) {
            if (tv.away)
                tv.show();
            tv._leaveGameWs();
        }
        function onEnded(item, seconds, crashed, logTail) {
            if (tv.away)
                tv.show();
            tv._leaveGameWs();
            if (crashed) {
                tv.say(item.title + " closed at once" + (logTail ? ": " + logTail.split("\n").pop().slice(0, 80) : ""), "error");
            } else if (seconds >= 10) {
                tv._sessionGameSec += seconds;
                tv.lastGameSession = {
                    item: item,
                    seconds: seconds,
                    totalSeconds: (item.seconds || 0) + seconds,
                    endedAt: Date.now()
                };
                sessionCardTimer.restart();
            }
        }
        function onFailed(msg) { tv.say(msg, "error"); }
    }

    // ---- manga: read in the main shell's reader, over TV ----
    // The reader (a layer of its own on the Overlay layer, mapped after TV, so above it) opens over TV, which stays
    // up underneath and lets go of the keyboard while `reading`; the main shell (Services/Tv `read`) says
    // `readerClosed` when it closes, and the rows then reload the moved progress.
    // away: TV stepped aside (hidden, the page kept) for the power flow's closing card.
    property bool away: false
    property bool reading: false
    // the Manga tab, on a series' shelf at one volume ({ series, volume }; the page takes it and clears it)
    property var mangaJump: null
    function showSeries(it) {
        setSection("manga");
        zone = "rows";
        mangaJump = { series: it.series, volume: it.volume };
    }
    function readerClosed() {
        if (!reading)
            return;
        reading = false;
        TvManga.refresh(true);
    }
    function read(vol) {
        if (vol === undefined || vol === null) {
            say("No volume to read", "error");
            return;
        }
        if (mainShell === "none") {
            say("No shell to read in", "error");
            return;
        }
        reader.command = ["qs", "ipc", "-p", mainShell, "call", "tv", "read", String(vol)];
        reader.running = true;
    }
    Process {
        id: reader
        onExited: code => {
            if (code !== 0) {
                tv.say("The shell's reader didn't answer", "error");
                return;
            }
            tv.reading = true;
        }
    }
    // a short message over the bottom of the screen: { text, icon, actionLabel, onAction, n }
    property var toast: null
    function say(text, icon) {
        toastTimer.interval = 2600;
        toast = { text: text, icon: icon || "info", actionLabel: "", onAction: null, n: (toast ? toast.n : 0) + 1 };
        toastTimer.restart();
    }
    function sayAction(text, icon, actionLabel, onAction, durationMs) {
        toastTimer.interval = durationMs || 4500;
        toast = { text: text, icon: icon || "info", actionLabel: actionLabel || "", onAction: onAction || null, n: (toast ? toast.n : 0) + 1 };
        toastTimer.restart();
    }
    function runToastAction() {
        const t = toast;
        if (!t || typeof t.onAction !== "function")
            return false;
        const n = t.n;
        t.onAction();
        if (toast && toast.n === n)
            toast = null;
        return true;
    }
    Timer {
        id: toastTimer
        interval: 2600
        onTriggered: tv.toast = null
    }

    // ---- TV's own settings (<state>/tv-settings.json): General (navigation cues, ambient timeout, the tab TV opens
    // on) and Games (where games live, the Wine prefix root, Proton, gamescope). Ui/TvSettings edits them through
    // setSetting(key, value); the metadata keys live with the games worker (TvGames.setKeys), not here.
    property bool uiSounds: true
    property bool livingLighting: true
    property int ambientTimeoutSec: 120
    property string startSection: "home"            // home | last (the tab TV was on when it was left)
    property var gameRoots: ["/mnt/GAME_DISK"]      // where the add-game browser starts, first one first
    property string prefixRoot: "/mnt/GAME_DISK/prefixes"
    property string proton: "GE-Proton"             // umu PROTONPATH: a folder in compatibilitytools.d, or GE-Proton = umu's latest
    property bool gamescope: true
    property var gameRes: [1920, 1080]
    property int gameFps: 0                         // 0 = no limit
    readonly property var _settingKeys: ["uiSounds", "livingLighting", "ambientTimeoutSec", "startSection", "gameRoots", "prefixRoot", "proton", "gamescope", "gameRes", "gameFps"]
    // the Proton builds to pick from: "GE-Proton" (umu downloads and keeps the latest) + compatibilitytools.d
    property var protons: ["GE-Proton"]
    Process {
        id: protonList
        running: true
        command: ["sh", "-c", 'ls -1 "$HOME/.local/share/Steam/compatibilitytools.d" 2>/dev/null']
        stdout: StdioCollector {
            onStreamFinished: tv.protons = ["GE-Proton"].concat(text.split("\n").filter(l => l.trim() !== "").sort().reverse())
        }
    }
    FileView {
        id: settingsFile
        path: Paths.state + "/tv-settings.json"
        printErrors: false
        blockLoading: true
        onLoaded: {
            try {
                const s = JSON.parse(text() || "{}") || {};
                for (const k of tv._settingKeys)
                    if (s[k] !== undefined)
                        tv._applySetting(k, s[k]);
            } catch (e) {}
        }
    }
    // a value checked and stored; false when it doesn't fit the key
    function _applySetting(key, v) {
        switch (key) {
        case "uiSounds": case "livingLighting": case "gamescope":
            if (typeof v !== "boolean") return false;
            break;
        case "ambientTimeoutSec": case "gameFps":
            if (typeof v !== "number") return false;
            v = Math.max(0, Math.round(v));
            break;
        case "startSection":
            if (v !== "home" && v !== "last") return false;
            break;
        case "prefixRoot": case "proton":
            if (typeof v !== "string" || v === "") return false;
            break;
        case "gameRoots":
            if (!Array.isArray(v)) return false;
            v = v.filter(x => typeof x === "string" && x !== "");
            break;
        case "gameRes":
            if (!Array.isArray(v) || v.length !== 2 || !(v[0] > 0 && v[1] > 0)) return false;
            v = [Math.round(v[0]), Math.round(v[1])];
            break;
        default:
            return false;
        }
        tv[key] = v;
        return true;
    }
    function _saveSettings() {
        const o = {};
        for (const k of _settingKeys)
            o[k] = tv[k];
        settingsFile.setText(JSON.stringify(o));
    }
    // games roots (Settings → Games): add at the end, move one to the front (the browser starts there), remove
    function _rootPath(p) { return (p || "").replace(/\/+$/, "") || "/"; }
    function addGameRoot(p) {
        p = _rootPath(p);
        if (gameRoots.some(r => _rootPath(r) === p)) {
            say("Already a games folder", "folder");
            return false;
        }
        setSetting("gameRoots", gameRoots.concat([p]));
        say("Added " + p.split("/").pop() + " to games folders", "create_new_folder");
        return true;
    }
    function firstGameRoot(p) {
        p = _rootPath(p);
        setSetting("gameRoots", [p].concat(gameRoots.filter(r => _rootPath(r) !== p)));
    }
    function removeGameRoot(p) {
        p = _rootPath(p);
        if (setSetting("gameRoots", gameRoots.filter(r => _rootPath(r) !== p)))
            say("Removed " + p.split("/").pop() + " from games folders", "folder_off");
    }
    function askRemoveGameRoot(p) {
        ask({ kind: "removeRoot", path: p, glyph: "folder_off",
              question: "Remove " + _rootPath(p).split("/").pop() + " from games folders?",
              body: "Games you added from it stay in your library. Nothing on the disk is deleted.",
              action: "Remove", actionIcon: "folder_off" });
    }
    // the folder browser's "Use this folder" in a Settings mode: store it, then back to Settings
    function useFolder(mode, p) {
        if (mode === "prefix") {
            setSetting("prefixRoot", _rootPath(p));
            say("Wine prefixes go in " + _rootPath(p), "folder_managed");
        } else if (!addGameRoot(p)) {
            return;
        }
        if (page && page.kind === "gameAdd")
            stack = stack.slice(0, -1);
    }
    // the add-game page added `game` (TvGames.add's reply): say so and leave the page
    function finishGameAdd(game, warning) {
        say(warning ? "Added " + game.title + " (no info yet: " + warning + ")" : "Added " + game.title, "sports_esports");
        if (page && page.kind === "gameAdd")
            stack = stack.slice(0, -1);
    }
    function setSetting(key, value) {
        if (JSON.stringify(tv[key]) === JSON.stringify(value) || !_applySetting(key, value))
            return false;
        _saveSettings();
        if (key === "ambientTimeoutSec")
            wakeAmbient();
        return true;
    }
    function setUiSounds(enabled) { setSetting("uiSounds", !!enabled); }
    function setAmbientTimeout(sec) { setSetting("ambientTimeoutSec", Math.max(0, Math.round(Number(sec) || 0))); }

    // ---- navigation cues (TvCues plays them): move | select | back | open | sheet ----
    // Silent while off, while TV isn't on screen, under a full-screen video, the reader, or a muted / zero
    // output. "move" is held to one per 50 ms, so a held arrow key ticks instead of buzzing; other kinds drop
    // only an exact repeat inside 30 ms (two handlers reporting the same press). Returns whether it played.
    readonly property var _cueGap: ({ move: 50 })
    property var _cueAt: ({})
    readonly property bool cuesQuiet: !uiSounds || theaterMode || !shown || !live || playerOpen || reading
        || (!!audio && (audio.muted || audio.volume <= 0))
    // a singleton is made on first use: touch TvCues as TV comes up, so its files are loaded before the first cue
    readonly property bool _cuesWarm: uiSounds && live && TvCues.kinds.length > 0
    function playCue(kind) {
        if (cuesQuiet || TvCues.kinds.indexOf(kind) < 0)
            return false;
        const now = Date.now();
        if (now - (_cueAt[kind] || 0) < (_cueGap[kind] || 30))
            return false;
        if (!TvCues.play(kind))
            return false;
        _cueAt[kind] = now;
        return true;
    }

    // ---- L3 Game Return Card, G-D2 Screenshot Lightbox, S3 Couch Session Tracker ----
    property var lastGameSession: null
    Timer {
        id: sessionCardTimer
        interval: 12000
        onTriggered: tv.lastGameSession = null
    }
    function dismissSessionCard() {
        sessionCardTimer.stop();
        lastGameSession = null;
    }

    // shotViewer: { shots: [...], index: int, gid: string, title: string } | null
    property var shotViewer: null
    function openShotViewer(it, idx) {
        if (!it || !it.shots || it.shots.length === 0)
            return;
        const i = Math.max(0, Math.min(it.shots.length - 1, Number(idx) || 0));
        shotViewer = { shots: it.shots, index: i, gid: it.gid || "", title: it.title || "" };
    }
    function closeShotViewer() { shotViewer = null; }
    function stepShot(d) {
        if (!shotViewer || !shotViewer.shots.length)
            return;
        const n = shotViewer.shots.length;
        const next = (shotViewer.index + d + n) % n;
        shotViewer = Object.assign({}, shotViewer, { index: next });
    }
    function pinShotAsHero(gid, path) {
        if (!gid || !path)
            return;
        TvGames.setArt(gid, "hero", path, ok => {
            if (ok)
                tv.say("Backdrop updated", "photo_library");
            else
                tv.say("Couldn't set backdrop", "error");
        });
    }

    // S3 Couch Session Tracker (read-only immersion.json + today's mpv.jsonl + live TV session seconds)
    property int _sessionAnimeSec: 0
    property int _sessionYtSec: 0
    property int _sessionGameSec: 0
    property int _immersionTodayMin: 0
    property int _immersionGoalMin: 60
    readonly property var sessionStats: ({
        animeSec: _sessionAnimeSec,
        ytSec: _sessionYtSec,
        gameSec: _sessionGameSec,
        immersionMin: _immersionTodayMin + Math.floor(_sessionAnimeSec / 60),
        immersionGoal: _immersionGoalMin
    })
    FileView {
        id: immersionGoalFile
        path: Paths.state + "/immersion.json"
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text() || "{}");
                if (d.goal > 0) tv._immersionGoalMin = Math.round(d.goal);
            } catch (e) {}
        }
    }
    function refreshImmersionToday() {
        if (immersionTodayProc.running)
            return;
        immersionTodayProc.running = true;
    }
    Process {
        id: immersionTodayProc
        command: ["python3", "-I", "-c",
            "import json,os,time\n"
            + "p=os.path.join(os.environ.get('XDG_STATE_HOME') or os.path.expanduser('~/.local/state'),'quickshell/immersion/mpv.jsonl')\n"
            + "t=time.localtime(); t0=time.mktime((t.tm_year,t.tm_mon,t.tm_mday,0,0,0,t.tm_wday,t.tm_yday,t.tm_isdst))\n"
            + "s=0\n"
            + "try:\n"
            + "  with open(p) as f:\n"
            + "    for l in f:\n"
            + "      try:\n"
            + "        o=json.loads(l)\n"
            + "        if (o.get('end') or o.get('start') or 0)>=t0: s+=int(o.get('secs') or 0)\n"
            + "      except: pass\n"
            + "except OSError: pass\n"
            + "print(int(s//60))"]
        stdout: StdioCollector {
            onStreamFinished: {
                const m = parseInt(text.trim(), 10);
                if (!isNaN(m) && m >= 0)
                    tv._immersionTodayMin = m;
            }
        }
    }
    // Lightweight 1-minute tick only while watching video in TV (no 100 Hz cost)
    Timer {
        id: sessionWatchTick
        interval: 60000
        repeat: true
        running: tv.playerOpen && !!tv.playing && !!tv.playing.item
        onTriggered: {
            if (!tv.playing || !tv.playing.item) return;
            if (tv.playing.item.kind === "anime") tv._sessionAnimeSec += 60;
            else if (tv.playing.item.kind === "youtube") tv._sessionYtSec += 60;
        }
    }

    // ---- G2 Sleep Timer & S4 One-Tap Theater Mode ----
    // sleepMode: "off" | "epEnd" | "15" | "30" | "60"
    property string sleepMode: "off"
    property int sleepRemainingSec: 0
    function setSleepTimer(mode) {
        const m = String(mode || "off");
        if (["off", "epEnd", "15", "30", "60"].indexOf(m) < 0)
            return;
        sleepMode = m;
        if (m === "off" || m === "epEnd") {
            sleepRemainingSec = 0;
            sleepTimer.stop();
        } else {
            sleepRemainingSec = parseInt(m, 10) * 60;
            sleepTimer.restart();
        }
        if (m === "off") say("Sleep timer off", "bedtime");
        else if (m === "epEnd") say("Sleep timer: end of episode", "bedtime");
        else say("Sleep timer: " + m + " min", "bedtime");
    }
    function _triggerSleep() {
        sleepMode = "off";
        sleepRemainingSec = 0;
        sleepTimer.stop();
        if (playerOpen) {
            playerKey("pause");
            stack = stack.filter(p => p.kind !== "player");
        }
        if (mini)
            stopMini();
        if (TvMusic.hasTrack && TvMusic.player && TvMusic.player.isPlaying)
            TvMusic.playPause();
        sheet = "";
        idleAmbient = true;
        say("Good night", "bedtime");
    }
    function checkSleepOnEpisodeEnd() {
        if (sleepMode !== "epEnd")
            return false;
        _triggerSleep();
        return true;
    }
    // Ticks once per minute (zero idle/100Hz cost)
    Timer {
        id: sleepTimer
        interval: 60000
        repeat: true
        running: tv.sleepRemainingSec > 0
        onTriggered: {
            tv.sleepRemainingSec = Math.max(0, tv.sleepRemainingSec - 60);
            if (tv.sleepRemainingSec === 0)
                tv._triggerSleep();
        }
    }

    // S4 One-Tap Theater Mode
    property bool theaterMode: false
    property bool _preTheaterDnd: false
    readonly property real cinemaDim: theaterMode ? 0.22 : 0.0
    function setTheaterMode(on) {
        const next = !!on;
        if (next === theaterMode)
            return;
        if (next) {
            _preTheaterDnd = TvSystem.dnd;
            theaterMode = true;
            if (!TvSystem.dnd)
                TvSystem.setDnd(true);
            say("Theater mode on", "theaters");
        } else {
            theaterMode = false;
            if (!_preTheaterDnd && TvSystem.dnd)
                TvSystem.setDnd(false);
            say("Theater mode off", "theaters");
        }
    }

    // ---- Ambient Lounge 2.0 Gallery & Glanceable Cards ----
    property int ambientCardIndex: 0
    readonly property var ambientGallery: {
        const out = [];
        const seen = {};
        function add(url, caption) {
            if (!url || seen[url]) return;
            seen[url] = true;
            out.push({ url: url, caption: caption });
        }
        for (const g of (TvGames.items || []).slice(0, 6)) {
            if (g.backdrop && g.backdropWide) add(g.backdrop, g.title + " · Game");
        }
        for (const a of (TvAnime.library || []).slice(0, 6)) {
            if (a.backdrop && a.backdropWide) add(a.backdrop, a.title + " · Anime");
        }
        return out;
    }
    readonly property var ambientCards: {
        const cards = [];
        cards.push({ kind: "weather", icon: "partly_cloudy_day", label: "Weather", sub: "Outside now" });
        if (TvMusic.hasTrack) {
            const p = TvMusic.player;
            cards.push({ kind: "music", icon: "music_note", label: p.trackTitle || "Now playing", sub: p.trackArtist || "Spotify", art: p.trackArtUrl || "" });
        }
        cards.push({
            kind: "immersion",
            icon: "translate",
            label: sessionStats.immersionMin + " / " + sessionStats.immersionGoal + "m",
            sub: sessionStats.immersionMin >= sessionStats.immersionGoal ? "Daily goal hit" : "Immersion today",
            progress: Math.min(1, sessionStats.immersionMin / Math.max(1, sessionStats.immersionGoal))
        });
        const cont = TvData.rows("home")[0];
        if (cont && cont.items && cont.items.length > 0) {
            const top = cont.items[0];
            cards.push({ kind: "continue", icon: top.primaryIcon || "play_arrow", label: top.title, sub: top.detail || "Continue", item: top, art: top.thumb || "" });
        }
        if (TvNotifs.unreadCount > 0) {
            cards.push({ kind: "notifs", icon: "notifications", label: TvNotifs.unreadCount + " unread", sub: "Open inbox" });
        }
        return cards;
    }

    // ---- idle ambient (G2): after ambientTimeoutSec without a key, wheel or pointer move, on the browsing UI ----
    // Never over the player, the corner video (mini), the reader or a sheet; Spotify playing is fine (the ambient
    // screen can show its song). Any input wakes it (keysDrive / pointerMoved); a key that arrives through key()
    // while ambient only wakes it. Ui reads `idleAmbient` BEFORE its own keysDrive() to swallow the waking key.
    property bool idleAmbient: false
    readonly property bool ambientAllowed: ambientTimeoutSec > 0 && shown && live && !away && !playerOpen && !mini
        && !reading && sheet === ""
    onAmbientAllowedChanged: {
        if (!ambientAllowed)
            idleAmbient = false;
        else
            ambientTimer.restart();
    }
    Timer {
        id: ambientTimer
        interval: Math.max(1, tv.ambientTimeoutSec) * 1000
        running: tv.ambientAllowed && !tv.idleAmbient
        onTriggered: tv.idleAmbient = true
    }
    // leave ambient and start the idle count again; true if it was showing (the caller may swallow its input)
    function wakeAmbient() {
        const was = idleAmbient;
        idleAmbient = false;
        if (ambientAllowed)
            ambientTimer.restart();
        return was;
    }
    // straight into ambient (the top bar's ambient button, IPC `tv ambient`)
    function enterAmbient() {
        if (!(shown && live && !away && !playerOpen && !mini && !reading))
            return false;
        sheet = "";
        idleAmbient = true;
        return true;
    }

    // enter TV mode (or come back from the reader)
    function show() {
        // brought back during a hand-over to the game: TV keeps the keys
        handOff = false;
        handOffFocus.stop();
        handOffWait.stop();
        if (shown)
            return;
        quick = away;
        shown = true;
        TvNotifs.syncFromMain();
        refreshImmersionToday();
        TvWatchlist.refresh(false);
    }
    // Switch to Desktop
    function leave() {
        handOff = false;
        handOffFocus.stop();
        handOffWait.stop();
        if (!tvMode)
            return;
        quick = false;
        away = false;
        reading = false;
        shown = false;
    }
    function toggle() {
        if (shown)
            leave();
        else
            show();
    }
    // Home: enter TV and return to the top of the current section
    function home() {
        // Home over the reader closes it (it says readerClosed back)
        if (reading && mainShell !== "none")
            Quickshell.execDetached(["qs", "ipc", "-p", mainShell, "call", "tv", "closeReader"]);
        sheet = "";
        stack = [];
        row = 0;
        if (nav)
            nav.toStart();
        zone = "rows";
        show();
    }
    function push(page) { stack = stack.concat([page]); }
    // Back: pop a page, else go up to the first row, else to the rows; TV mode itself is left from the power menu
    // or SUPER+SHIFT+T, never by Back
    function back() {
        // Back on the focused mini player stops it
        if (stack.length === 0 && zone === "tabs" && barItem === "mini") {
            stopMini();
            return;
        }
        // …and on the song card pauses the song (the card goes with it)
        if (stack.length === 0 && zone === "tabs" && barItem === "music") {
            TvMusic.toggle();
            return;
        }
        if (sheet !== "") {
            closeSheet();
            return;
        }
        if (launchUp) {
            askStopLaunch();
            return;
        }
        if (shotViewer) {
            closeShotViewer();
            return;
        }
        // the add-game page steps back through its own steps first, Settings / Guide from rows to rail
        if (page && (page.kind === "gameAdd" || page.kind === "settings" || page.kind === "guide") && pageNav && pageNav.back && pageNav.back())
            return;
        if (stack.length > 0)
            stack = stack.slice(0, -1);
        else if (nav && zone === "rows" && !nav.atStart)
            nav.toStart();
        else if (nav)
            zone = "rows";
        else if (zone === "rows" && row > 0)
            row = 0;
        else if (zone !== "rows" && rows.length > 0)
            zone = "rows";
    }
    function setSection(name) {
        const i = sections.indexOf(name);
        if (i < 0 || name === section)
            return;
        sectionDir = i > sections.indexOf(section) ? 1 : -1;
        stack = [];
        row = 0;
        section = name;
    }
    function stepSection(d) {
        barItem = "";
        const i = sections.indexOf(section);
        setSection(sections[Math.max(0, Math.min(sections.length - 1, i + d))]);
    }
    function key(name) {
        // a key over the ambient screen only wakes it (Home still goes home)
        const woke = idleAmbient;
        keysDrive();
        if (woke && name !== "home")
            return;
        if (sheet && name !== "home") {
            sheetKey(name);
            return;
        }
        // the loading screen: its one action is Cancel (OK / Back ask first)
        if (launchUp) {
            if (name === "ok" || name === "back")
                askStopLaunch();
            return;
        }
        switch (name) {
        case "up": case "down": case "left": case "right": move(name); break;
        case "ok": ok(); break;
        // the player takes Back itself (it puts its controls / Up next away first, then calls back())
        case "back": if (playerOpen) playerKey("back"); else back(); break;
        case "home": home(); break;
        }
    }

    // Leaving TV resets it: the player quits (TvPlayer saves the position, so Resume picks it up) and the next
    // show starts on Home, at the top. Stepping aside for the reader (away) keeps the page.
    onShownChanged: {
        keep.shown = shown;
        report();
        sheet = "";
        if (shown) {
            TvData.refresh();
            if (away) {
                away = false;
                TvManga.refresh(true);
            }
        } else if (!away) {
            reading = false;
            stack = [];
            if (startSection === "home")
                section = "home";
            _cols = {};
            row = 0;
            zone = "rows";
            detailsRow = -1;
            detailsComment = -1;
            detailsChannel = false;
        }
    }
    Component.onCompleted: {
        report();
        if (shown)
            saveMode();
        if (shown)
            TvData.refresh();
    }
    // ---- the mode: saved for the next login, and Hyprland's keys ----
    readonly property bool _system: mainShell !== "none"
    onTvModeChanged: saveMode()
    function saveMode() {
        if (!_system)
            return;
        modeWriter.command = ["sh", "-c", 'mkdir -p "$(dirname "$1")" && printf %s "$2" > "$1"', "sh", Paths.state + "/tv-mode", tvMode ? "tv" : "desktop"];
        modeWriter.running = true;
        // TV's own keys (the `tv` submap in hypr/keybinds.lua) while in TV mode, the desktop's otherwise
        submap.command = ["hyprctl", "dispatch", 'hl.dsp.submap("' + (tvMode ? "tv" : "reset") + '")'];
        submap.running = true;
    }
    Process { id: modeWriter }
    Process { id: submap }

    // ---- volume: the keys come here in TV mode (the `tv` submap); Ui/TvVolume shows any change ----
    PwObjectTracker { objects: [Pipewire.defaultAudioSink] }
    readonly property var audio: Pipewire.defaultAudioSink ? Pipewire.defaultAudioSink.audio : null
    // the media keys: the video in the corner pauses; a full-screen video keeps playerctl's way (as before TV had
    // its own Spotify); else Spotify (TvMusic: Soloist isn't an MPRIS player, playerctl never reaches it)
    function media(how) {
        if (mini && how === "play-pause") {
            pauseMini();
        } else if (playerOpen || mini) {
            Quickshell.execDetached(["playerctl", how]);
        } else if (how === "play-pause") {
            TvMusic.toggleSong();
        } else if (TvMusic.hasTrack) {
            if (how === "next")
                TvMusic.next();
            else if (how === "previous")
                TvMusic.prev();
        }
    }
    function volume(how) {
        if (!audio)
            return;
        if (how === "mute") {
            audio.muted = !audio.muted;
        } else {
            const v = audio.volume + (how === "up" ? 0.05 : -0.05);
            if (v > 0)
                audio.muted = false;
            // never past 100 % from the keys, but don't snap down a level boosted elsewhere
            audio.volume = Math.max(0, Math.min(v, Math.max(1, audio.volume)));
        }
        volumeNudged();
    }
    // an absolute level (the phone's slider, 0-1); never past 100 %, unmutes above 0
    function setVolume(v) {
        if (!audio)
            return;
        v = Math.max(0, Math.min(1, v));
        if (v > 0)
            audio.muted = false;
        audio.volume = v;
        volumeNudged();
    }
    signal volumeNudged

    // one call at a time; a toggle made while one runs is sent when it ends
    property bool _sent: false
    readonly property string mainShell: Quickshell.env("QS_TV_MAIN") || (Quickshell.env("HOME") + "/.config/quickshell/shell.qml")
    function report() {
        if (tv.mainShell === "none" || reporter.running)
            return;
        _sent = shown;
        reporter.command = ["qs", "ipc", "-p", tv.mainShell, "call", "tv", "shown", _sent ? "true" : "false"];
        reporter.running = true;
    }
    Process {
        id: reporter
        onExited: if (tv._sent !== tv.shown) tv.report()
    }
    // the running game's art, for the main shell's picture under the game (Modules/TvGameUnderlay: the loading
    // screen's look); "" = none
    readonly property string gameArt: {
        const r = TvGames.running;
        if (!r)
            return "";
        const it = r.item;
        return JSON.stringify({ backdrop: it.backdrop || "", logo: it.logo || "", title: it.title || "" });
    }
    property string _artSent: ""
    onGameArtChanged: reportArt()
    function reportArt() {
        if (tv.mainShell === "none" || artReporter.running)
            return;
        _artSent = gameArt;
        artReporter.command = ["qs", "ipc", "-p", tv.mainShell, "call", "tv", "game", _artSent || "none"];
        artReporter.running = true;
    }
    Process {
        id: artReporter
        onExited: if (tv._artSent !== tv.gameArt) tv.reportArt()
    }

    IpcHandler {
        target: "tv"
        // (not `show`: `qs ipc call tv show` is read as qs's own `show` subcommand)
        function open(): void { tv.show(); }
        // Switch to Desktop (`hide` is the old name)
        function leave(): void { tv.leave(); }
        function hide(): void { tv.leave(); }
        // TV mode on/off (SUPER+SHIFT+T)
        function toggle(): void { tv.toggle(); }
        // up | down | mute (the volume keys in TV mode)
        function volume(how: string): void { tv.volume(how); }
        // the media keys under TV (hypr keybinds.lua): play-pause | next | previous
        function media(how: string): void { tv.media(how); }
        function home(): void { tv.home(); }
        function back(): void { tv.back(); }
        function section(name: string): void { tv.setSection(name); }
        // the search page: YouTube (default), Spotify, or Library, with an optional query
        function search(q: string): void {
            tv.openSearch(q, "youtube");
        }
        function searchSpotify(q: string): void {
            tv.openSearch(q, "spotify");
        }
        function searchLibrary(q: string): void {
            tv.openSearch(q, "library");
        }
        function searchScope(scope: string): void {
            tv.setSearchScope(scope);
        }
        // up | down | left | right | ok | back | home
        function key(name: string): void { tv.key(name); }
        // the power menu (CTRL+ALT+Delete / XF86PowerOff in the tv submap)
        function power(): void { tv.toggleSheet("power"); }
        // the quick settings sheet
        function quick(): void { tv.toggleSheet("quick"); }
        // the cheat sheet (keys and mouse for every screen)
        function help(): void { tv.toggleSheet("help"); }
        // navigation cues + idle ambient (scratch checks; the UI calls TvState directly)
        function cue(kind: string): bool { return tv.playCue(kind); }
        function sounds(on: bool): void { tv.setUiSounds(on); }
        function ambient(): bool { return tv.enterAmbient(); }
        function wake(): bool { return tv.wakeAmbient(); }
        function ambientTimeout(sec: int): void { tv.setAmbientTimeout(sec); }
        // the main shell's song (Home's Now playing tile), JSON or "{}" when nothing plays
        function song(json: string): void { TvMusic.setSong(json); }
        // the phone remote: state | show (the pairing card) | pair (a fresh QR code; async, see state) | devices | forget
        function remote(cmd: string): string {
            switch (cmd) {
            case "show": tv.openPair(false); break;
            case "pair": TvRemote.pair(); break;
            case "devices": TvRemote.devices(); break;
            case "forget": TvRemote.forget(); break;
            }
            return JSON.stringify({ up: TvRemote.up, ip: TvRemote.ip, port: TvRemote.port, clients: TvRemote.clients,
                pairing: TvRemote.pairing ? { url: TvRemote.pairing.url, expires: TvRemote.pairing.expires, qr: TvRemote.pairing.svg.length > 0 } : null,
                paired: TvRemote.paired, snapshot: TvRemote.snapshot() });
        }
        // the main shell's reader (opened from TV, over it) closed
        function readerClosed(): void { tv.readerClosed(); }
        // the Settings page: general | games
        function settings(section: string): void { tv.openSettings(section); }
        // games: add [path] (opens the add page) | launch <gid> | cancel (stop launching) | quit | state
        function games(verb: string, arg: string): string {
            switch (verb) {
            case "add": tv.openGameAdd(arg, false); break;
            case "launch": {
                const it = TvGames.byId(arg);
                if (!it)
                    return "no such game";
                tv.playGame(it);
                break;
            }
            case "cancel": tv.cancelLaunch(); break;
            case "quit": tv.quitGame(); break;
            }
            const run = TvGames.running, lau = TvGames.launching;
            return JSON.stringify({ running: run ? run.item.gid : "", unit: run ? run.unit : "", ready: run ? run.ready : false,
                launching: lau ? { gid: lau.item.gid, phase: lau.phase, slow: lau.slow, secs: Math.round((Date.now() - lau.startedAt) / 1000) } : null,
                keys: TvGames.keys,
                settings: { gameRoots: tv.gameRoots, prefixRoot: tv.prefixRoot, proton: tv.proton, protons: tv.protons, gamescope: tv.gamescope, gameRes: tv.gameRes, gameFps: tv.gameFps, startSection: tv.startSection },
                browse: { path: TvGames.browse.path, entries: TvGames.browse.entries.length, error: TvGames.browse.error },
                detected: TvGames.detected, candidates: TvGames.candidates.length, missing: TvGames.missing,
                games: TvGames.items.map(i => ({ gid: i.gid, title: i.title, source: i.source, art: !!i.thumb, last: i.last })) });
        }
        // notifications bridge (B1 / M3)
        function notifPush(json: string): void { TvNotifs.push(json); }
        function notifDismiss(id: int): void { TvNotifs.dismissLocal(id); }
        function notifs(): void { tv.openNotifs(); }
        // game screenshots lightbox (B1 / G-D2)
        function shots(idx: int): void {
            if (tv.page && tv.page.kind === "details" && tv.page.item)
                tv.openShotViewer(tv.page.item, idx);
        }
        // living lighting, sleep timer, theater mode (B2 / S1, G2, S4)
        function lighting(on: bool): void { tv.setSetting("livingLighting", on); }
        function sleep(mode: string): void { tv.setSleepTimer(mode); }
        function theater(on: bool): void { tv.setTheaterMode(on); }
        // mood dial, guide, ask gemini (B3-B5 / S2, G5, G6)
        function vibe(): void { tv.openVibe(); }
        function guide(): void { tv.openGuide(); }
        function ask(q: string): void {
            tv.openAsk();
            if (q && q.trim() !== "")
                TvAsk.ask(q);
        }
        function state(): string {
            return JSON.stringify({ shown: tv.shown, mode: tv.tvMode ? "tv" : "desktop", live: tv.live, section: tv.section, depth: tv.stack.length, zone: tv.zone, row: tv.row, col: tv.col, item: tv.item ? tv.item.title : "",
                page: tv.page ? tv.page.kind : "", sheet: tv.sheet, searchScope: tv.searchScope, searchFocus: tv.searchFocus, playing: tv.playing ? tv.playing.path : "", away: tv.away, reading: tv.reading, idleAmbient: tv.idleAmbient, uiSounds: tv.uiSounds, livingLighting: tv.livingLighting, theaterMode: tv.theaterMode, sleepMode: tv.sleepMode, sleepRemainingSec: tv.sleepRemainingSec, unreadNotifs: TvNotifs.unreadCount, ambientTimeoutSec: tv.ambientTimeoutSec, cuesQuiet: tv.cuesQuiet, game: tv.gameArt });
        }
    }
}
