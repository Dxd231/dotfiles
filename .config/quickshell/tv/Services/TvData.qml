pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// What each TV section shows: rows of items, assembled from the read-only sources (TvAnime, TvManga, TvMusic,
// TvGames, TvYouTube; see the single-owner rule in the plan). QS_TV_DEMO=1 shows the phase 2a demo rows instead,
// built from art already on disk. refresh() runs each time TV is shown.
//
// rows(section) → [{ key, title, shape: wide|poster|square|app, items }]
// item → { key, kind (anime|manga|music|game|youtube|ytsearch), title, jp, meta: [..], caption, detail, thumb (card art),
//          thumbNarrow (the art is a poster: blurred fill + crisp poster in a 16:9 card), poster, glyph,
//          backdrop, backdropWide, posterAspect (narrow art's shape, 2:3 default), progress (0..1, -1 none),
//          duration, primary, primaryIcon, secondary, pills: [..] (details meta),
//          list: [{ n, title, len, done, current, progress }], lazy (details list still to load),
//          listTitle (a label over the list), description (the details page's text), alt ("" = no second pill) }
Singleton {
    id: lib

    readonly property bool demo: Quickshell.env("QS_TV_DEMO") === "1"
    // the empty-section sentence (shown under a calm shape when a section has no rows)
    readonly property var emptyText: ({
        home: "Nothing to continue yet",
        youtube: TvYouTube.status === "signed_out" ? "Sign in to YouTube in LibreWolf first"
            : TvYouTube.status !== "" ? "YouTube didn't answer: " + TvYouTube.status : "Loading YouTube…",
        anime: TvAnime.loaded ? "No anime in the library yet" : "Looking for anime…",
        manga: TvManga.loaded ? "No manga in the library yet" : "Looking for manga…",
        music: TvMusic.auth === "signed_out" ? "Sign in to Spotify in the shell first"
            : TvMusic.error === "quota" ? "Spotify's request limit was hit. Try again later" : TvMusic.loaded ? "Nothing in Spotify yet" : "Loading Spotify…",
        games: TvGames.loaded ? "No games found" : "Looking for games…"
    })

    function rows(section) { return (demo ? _demoSections : _real)[section] || []; }

    function refresh() {
        if (demo)
            return;
        TvAnime.refresh();
        TvManga.refresh();
        TvMusic.refresh();
        TvGames.refresh();
        TvYouTube.refresh();
        if (TvState.section === "youtube")
            TvYouTube.refreshFeeds(false);
    }
    // the details list of an item that loads it on demand (a playlist's tracks); done(full item)
    function expand(item, done) {
        if (item && item.lazy && item.kind === "music")
            TvMusic.expand(item, done);
        else if (item && item.kind === "youtube")
            TvYouTube.expand(item, done);
    }

    // poster rows show the cover, not the 16:9 frame
    function _asPoster(it) { return Object.assign({}, it, { thumb: it.poster || it.thumb, thumbNarrow: false }); }
    function _row(key, title, shape, items) { return { key: key, title: title, shape: shape, items: items }; }
    function _keep(rows) { return rows.filter(r => r.items.length > 0); }

    // the file kept in TV's player (paused, or playing in the mini player): the first Continue card, its art the frame grabbed when the player closed
    readonly property var nowPlaying: {
        const p = TvState.playing, g = TvState.nowGrab;
        if (!p || !g || TvState.playerOpen)
            return null;
        return Object.assign({}, p.item, {
            key: "now:" + p.path, thumb: g.url, thumbNarrow: false, path: p.path,
            progress: TvState.nowProgress, duration: "",
            // playing on in the mini player, or put away paused (Back, the mini player's stop)
            detail: TvState.mini ? "Now playing" : "Paused", primary: "Resume"
        });
    }

    readonly property var runningGame: {
        const r = TvGames.running;
        if (!r || !r.item)
            return null;
        return Object.assign({}, r.item, {
            key: "running:" + r.item.gid,
            detail: "Playing now",
            primary: "Resume game",
            primaryIcon: "sports_esports",
            running: true
        });
    }

    readonly property var _real: {
        const animeCont = TvAnime.continueItems, mangaCont = TvManga.continueItems, ytCont = TvYouTube.resumeItems;
        const now = nowPlaying;
        const run = runningGame;
        const head = (run ? [run] : []).concat(now ? [now] : []);
        const cont = head.concat(animeCont.concat(mangaCont, ytCont)
            .filter(i => (!now || i.key !== TvState.playing.item.key) && (!run || i.gid !== run.gid))
            .sort((a, b) => b.last - a.last).slice(0, 14));
        const games = TvGames.items;
        return {
            home: _keep([
                _row("continue", "Continue", "wide", cont),
                _row("manga", "Manga", "poster", TvManga.library),
                _row("music", "Music", "square", TvMusic.recent),
                _row("games", "Games", "wide", games)
            ]),
            youtube: _keep([
                _row("account", TvYouTube.status === "signed_out" ? "Your YouTube" : "YouTube", "wide", ytStatusCards),
                _row("continue", "Continue watching", "wide", ytCont),
                _row("search", "Search", "wide", searchCards),
                _row("subs", "Subscriptions", "wide", TvYouTube.subs),
                _row("rec", "Recommended", "wide", TvYouTube.rec),
                _row("later", "Watch later", "wide", TvYouTube.later),
                _row("history", "History", "wide", TvYouTube.history),
                _row("playlists", "Playlists", "wide", TvYouTube.playlists)
            ].filter(r => r.key === "continue" || r.key === "search" || r.key === "account" || TvYouTube.loaded)),
            anime: _keep([
                _row("continue", "Continue watching", "wide", animeCont),
                _row("library", "Library", "poster", TvAnime.library.map(_asPoster))
            ]),
            manga: _keep([
                _row("continue", "Continue reading", "poster", mangaCont),
                _row("library", "Library", "poster", TvManga.library)
            ]),
            music: _keep([
                _row("recent", "Recently played", "square", TvMusic.recent),
                _row("playlists", "Playlists", "square", TvMusic.playlists),
                _row("albums", "Albums", "square", TvMusic.albums),
                _row("artists", "Your top artists", "square", TvMusic.artists),
                _row("liked", "Liked songs", "square", TvMusic.liked)
            ]),
            games: _keep([_row("games", "Games", "wide", games)])
        };
    }

    // the feeds couldn't load (signed out in LibreWolf, or YouTube didn't answer): one card that says so, OK tries
    // again; its second pill opens youtube.com in LibreWolf to sign in
    readonly property var ytStatusCards: {
        const st = TvYouTube.status;
        if (st === "")
            return [];
        const out = st === "signed_out", busy = TvYouTube.retrying;
        return [{
            key: "ytstatus", kind: "ytstatus", busy: busy,
            title: busy ? "Checking YouTube…" : out ? "Sign in to see your feeds" : "YouTube didn't answer",
            meta: out ? ["Sign in on youtube.com in LibreWolf", "TV reads its cookies, never writes"] : [st],
            caption: out ? "Sign in to YouTube" : "YouTube didn't answer", detail: out ? "Subscriptions, history, watch later" : "Try again",
            glyph: out ? "account_circle" : "cloud_off", thumb: "", backdrop: "", backdropWide: true,
            progress: -1, duration: "", primary: "Try again", primaryIcon: "refresh", secondary: "Open LibreWolf", alt: ""
        }];
    }

    // the YouTube search row: a card that opens the search page, then the last queries
    readonly property var searchCards: [{
            key: "ytsearch:", kind: "ytsearch", query: "", title: "Search YouTube", meta: ["Type a title, a channel or a song", "/ opens it anywhere in YouTube"],
            caption: "Search YouTube", detail: "Type to search", glyph: "search", thumb: "", backdrop: "", backdropWide: true,
            progress: -1, duration: "", primary: "Search", primaryIcon: "search", secondary: "Search", alt: ""
        }].concat(TvYouTube.recent.map(q => ({
            key: "ytsearch:" + q, kind: "ytsearch", query: q, title: q, jp: /[぀-ヿ一-鿿]/.test(q), meta: ["Recent search"],
            caption: q, detail: "Search again", glyph: "history", thumb: "", backdrop: "", backdropWide: true,
            progress: -1, duration: "", primary: "Search", primaryIcon: "search", secondary: "Search", alt: ""
        })))

    // ---- demo (QS_TV_DEMO=1) ----
    property var _demoSections: ({})
    property var _anime: []
    property var _manga: []
    property var _music: []
    property var _walls: []

    FileView {
        path: lib.demo ? Paths.state + "/immersion/anilist.json" : ""
        onLoaded: {
            try {
                const m = JSON.parse(text()).matches || {};
                lib._anime = Object.keys(m).map(k => m[k]).filter(a => a && a.cover).slice(0, 12);
            } catch (e) {
                lib._anime = [];
            }
            lib._build();
        }
    }
    Process {
        running: lib.demo
        command: ["sh", "-c", "ls -1 \"$1\"/*-360.jpg | head -14; echo ---; ls -1 \"$2\"/*.jpg | head -14; echo ---; "
            + "ls -1 \"$3\"/*.jpg \"$3\"/*.png 2>/dev/null | head -14", "tv",
            Paths.cache + "/manga/thumbs", Paths.cache + "/spotify-covers", Paths.home + "/Pictures/Wallpapers"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.split("---");
                const list = i => (parts[i] || "").split("\n").map(s => s.trim()).filter(s => s !== "").map(s => "file://" + s);
                lib._manga = list(0);
                lib._music = list(1);
                lib._walls = list(2);
                lib._build();
            }
        }
    }

    readonly property var _mangaTitles: ["葬送のフリーレン", "よつばと！", "ぼっち・ざ・ろっく！", "ダンジョン飯", "薬屋のひとりごと",
        "スパイファミリー", "チェンソーマン", "ゆるキャン△", "からかい上手の高木さん", "推しの子", "その着せ替え人形は恋をする",
        "メイドインアビス", "ハイキュー!!", "3月のライオン"]
    readonly property var _songTitles: ["アイドル", "夜に駆ける", "怪物", "群青", "ギターと孤独と蒼い惑星", "うっせぇわ", "勇者",
        "シル・ヴ・プレジデント", "可愛くてごめん", "残響散歌", "青のすみか", "唱", "KICK BACK", "晩餐歌"]
    readonly property var _artists: ["YOASOBI", "結束バンド", "Ado", "Vaundy", "Eve", "King Gnu", "米津玄師"]
    readonly property var _videoTitles: ["Learning Japanese with anime: a week of immersion", "東京の夜を歩く 4K",
        "How Qt Quick draws a frame", "日本語の発音が上手くなる練習", "Building a mechanical keyboard from scratch",
        "京都の紅葉 2026", "The quiet genius of Material You", "ラーメン屋の一日", "Why Wayland compositors are hard",
        "富士山を一周する旅", "Lo-fi beats to study Japanese to", "猫と暮らす朝", "A tour of Hokkaido in winter",
        "The story of the Shinkansen"]
    readonly property var _channels: ["Comprehensible Japanese", "Rambalac", "KDAB", "Dogen", "Hipyo Tech", "Tokyo Lens"]
    readonly property var _games: [["Bunny Garden II", "sports_esports"], ["Deltarune", "sports_esports"],
        ["Summer Pockets REFLECTION BLUE", "sports_esports"], ["Delta Dreamer", "sports_esports"],
        ["Touhou 18", "sports_esports"], ["Minecraft Dungeons II", "sports_esports"]]
    readonly property var _apps: [["Spotify", "music_note"], ["Material Finder", "folder"], ["Anki", "school"],
        ["Manga", "menu_book"], ["Kitty", "terminal"], ["LibreWolf", "public"], ["Settings", "settings"]]

    function _pick(arr, i) { return arr.length > 0 ? arr[i % arr.length] : ""; }
    function _isJp(s) { return /[぀-ヿ一-鿿]/.test(s); }

    function _episodes(count, at, prog) {
        const out = [];
        for (let n = 1; n <= count; n++)
            out.push({ n: n, title: "Episode " + n, len: "24 min", done: n < at, current: n === at, progress: n === at ? prog : 0 });
        return out;
    }
    function _animeItem(a, i, wide) {
        const at = 1 + (i * 3) % Math.max(1, a.episodes || 12), prog = [0.42, 0.7, 0.15, 0.88][i % 4];
        const title = a.native || a.romaji;
        return {
            key: "anime:" + a.id, title: title, jp: _isJp(title),
            meta: [a.format || "TV", String(a.year || ""), "Episode " + at + " of " + (a.episodes || "?"), "24 min"].filter(s => s !== ""),
            caption: title, detail: "Ep " + at + " · 24 min",
            thumb: wide ? _pick(_walls, i + 3) : "file://" + a.cover, glyph: "movie",
            backdrop: "file://" + a.cover, backdropWide: false,
            progress: wide ? prog : -1, duration: "24:10",
            primary: "Resume", primaryIcon: "play_arrow", secondary: "Episodes",
            pills: [String(a.year || ""), a.format || "TV", (a.episodes || "?") + " episodes", "78%"].filter(s => s !== ""),
            list: _episodes(Math.min(a.episodes || 12, 26), at, prog)
        };
    }
    function _videoItem(i, prog) {
        const title = _pick(_videoTitles, i), ch = _pick(_channels, i);
        return {
            key: "yt:" + i, title: title, jp: _isJp(title),
            meta: [ch, (3 + i * 7 % 40) + "K views", (1 + i % 9) + " days ago"],
            caption: title, detail: ch,
            thumb: _pick(_walls, i), glyph: "smart_display",
            backdrop: _pick(_walls, i), backdropWide: true,
            progress: prog, duration: (4 + i * 3 % 50) + ":" + String(10 + i * 7 % 50),
            primary: prog > 0 ? "Resume" : "Play", primaryIcon: "play_arrow", secondary: "Details",
            pills: [ch, (1 + i % 9) + " days ago"], list: []
        };
    }
    function _mangaItem(i, reading) {
        const title = _pick(_mangaTitles, i), vol = 1 + i % 9;
        return {
            key: "manga:" + i, title: title, jp: true,
            meta: ["Volume " + vol, reading ? "page " + (20 + i * 13 % 160) + " of 192" : "12 volumes"],
            caption: title, detail: "Vol. " + vol,
            thumb: _pick(_manga, i), glyph: "menu_book",
            backdrop: _pick(_manga, i), backdropWide: false,
            progress: reading ? 0.2 + (i % 5) * 0.15 : -1, duration: "",
            primary: "Read", primaryIcon: "menu_book", secondary: "Volumes",
            pills: ["Manga", "12 volumes"],
            list: Array.from({ length: 12 }, (_, k) => ({ n: k + 1, title: "Volume " + (k + 1), len: "192 p", done: k + 1 < vol, current: k + 1 === vol, progress: k + 1 === vol ? 0.4 : 0 }))
        };
    }
    function _musicItem(i, kind) {
        const title = kind === "playlist" ? ["Japanese Mix", "Daily Mix 1", "Liked Songs", "アニソン", "Focus", "Night drive"][i % 6] : _pick(_songTitles, i);
        const artist = _pick(_artists, i);
        return {
            key: "music:" + kind + i, title: title, jp: _isJp(title),
            meta: kind === "playlist" ? ["Playlist", (20 + i * 9) + " songs"] : [artist, "Single", "3:" + (10 + i * 5 % 50)],
            caption: title, detail: kind === "playlist" ? (20 + i * 9) + " songs" : artist,
            thumb: _pick(_music, i), glyph: "music_note",
            backdrop: _pick(_music, i), backdropWide: false,
            progress: -1, duration: "", posterAspect: 1,
            primary: "Play", primaryIcon: "play_arrow", secondary: "Tracks",
            pills: [artist],
            list: Array.from({ length: 10 }, (_, k) => ({ n: k + 1, title: _pick(_songTitles, i + k), len: "3:" + (10 + k * 7 % 50), done: false, current: k === 0 && kind !== "playlist", progress: 0 }))
        };
    }
    function _appItem(a, i, game) {
        return {
            key: (game ? "game:" : "app:") + i, title: a[0], jp: false,
            meta: [game ? "Lutris · Wine" : "App"],
            caption: a[0], detail: game ? "Game" : "App",
            thumb: "", glyph: a[1],
            backdrop: game ? _pick(_walls, i + 7) : "", backdropWide: true,
            progress: -1, duration: "",
            primary: game ? "Play" : "Open", primaryIcon: game ? "sports_esports" : "open_in_new", secondary: "Details",
            pills: [game ? "Lutris" : "App"], list: []
        };
    }

    function _range(n, f) { return Array.from({ length: n }, (_, i) => f(i)); }

    function _build() {
        if (!demo)
            return;
        const A = _anime;
        const cont = A.slice(0, 4).map((a, i) => _animeItem(a, i, true)).concat([_videoItem(2, 0.35)]);
        const subs = _range(10, i => _videoItem(i, i % 3 === 0 ? 0.5 : -1));
        const manga = _range(Math.min(12, _manga.length), i => _mangaItem(i, i < 4));
        const music = _range(Math.min(12, _music.length), i => _musicItem(i, "song"));
        const games = _games.map((g, i) => _appItem(g, i, true));
        const apps = _apps.map((a, i) => _appItem(a, i, false));
        const keep = rows => rows.filter(r => r.items.length > 0);
        _demoSections = {
            home: keep([
                _row("continue", "Continue", "wide", cont),
                _row("subs", "YouTube · Subscriptions", "wide", subs),
                _row("manga", "Manga", "poster", manga),
                _row("music", "Music", "square", music),
                _row("apps", "Apps & Games", "app", games.concat(apps))
            ]),
            youtube: keep([
                _row("subs", "Subscriptions", "wide", subs),
                _row("rec", "Recommended", "wide", _range(10, i => _videoItem(i + 4, -1))),
                _row("later", "Watch Later", "wide", _range(6, i => _videoItem(i + 8, -1))),
                _row("history", "History", "wide", _range(8, i => _videoItem(i + 1, 0.3 + (i % 4) * 0.2)))
            ]),
            anime: keep([
                _row("continue", "Continue", "wide", A.slice(0, 4).map((a, i) => _animeItem(a, i, true))),
                _row("watching", "Watching", "poster", A.slice(0, 8).map((a, i) => _animeItem(a, i, false))),
                _row("planning", "Planning", "poster", A.slice(6).map((a, i) => _animeItem(a, i + 6, false))),
                _row("local", "Local library", "poster", A.slice(2, 12).map((a, i) => _animeItem(a, i + 2, false)))
            ]),
            manga: keep([
                _row("continue", "Continue reading", "poster", manga.slice(0, 4)),
                _row("library", "Library", "poster", manga),
                _row("recent", "Recently added", "poster", manga.slice(5).concat(manga.slice(0, 3)))
            ]),
            music: keep([
                _row("recent", "Recently played", "square", music),
                _row("playlists", "Playlists", "square", _range(6, i => _musicItem(i + 3, "playlist"))),
                _row("liked", "Liked songs", "square", music.slice(4).concat(music.slice(0, 4)))
            ]),
            // left empty on purpose: the empty-section look
            games: []
        };
    }
}
