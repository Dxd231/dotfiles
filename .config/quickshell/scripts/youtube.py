#!/usr/bin/env python3
"""YouTube for the shell's own client (TV's YouTube section now, a desktop panel later): yt-dlp as a library,
signed in with LibreWolf's cookies (yt-dlp reads a private copy of cookies.sqlite). The only writes to the account
are the user's own Like, Watch later and Subscribe presses (ops `like`, `save`, `subscribe`); no history writes,
nothing else.

One JSON object per line on stdin, one per line on stdout. The first line out is {"ready": true, "cookies": "..."}.
Requests carry an "id" that the reply repeats; they run side by side (a slow feed doesn't hold up a search).

  {"op": "feed", "feed": "subs|rec|later|history|playlists", "n": 30}  -> {"items": [item]}
  {"op": "playlist", "url": "...", "n": 50}                             -> {"items": [item]}
  {"op": "channel", "channel": "<channel id>", "tab"?: "videos|streams|shorts|playlists", "n": 20}  -> {"items": [item]}
                                  (newest first; videos = the default)
  {"op": "chinfo", "channel": "<channel id>"}  -> {"channel": {id, title, handle, subscribers, videos, description,
                                  avatar, banner, subscribed (bool | null = no button), tabs: [videos|streams|…]}}
                                  avatar/banner = files or "" (then thumb events "cha-<id>" / "chb-<id>")
  {"op": "subscribe", "channel": "<channel id>", "on": bool}  -> {"subscribed": bool}
  {"op": "account", "vid": "<id>"}  -> {"liked", "saved"};  {"op": "like"|"save", "vid", "on"}  -> {"liked"|"saved"}
  {"op": "search", "q": "...", "n": 30}                                 -> {"items": [item]}  (videos, playlists, channels)
  {"op": "channels", "n": 200}  -> {"channels": [{id, title, thumb}]}  the subscribed channels (thumb = avatar file)
  {"op": "video", "vid": "<id>", "format"?}                                -> {"video": {description, views, likes,
                                                                             date, duration, channel, channel_id, followers}}
  {"op": "comments", "vid": "<id>", "n": 20, "replies"?: true}  -> {"comments": [{id, author, text, likes, ago, pinned,
                                  uploader, hearted, thumb, thumbKey, replies?: [comment], more?}], "count"}  the top
                                  comments; with replies (slower: one more request per thread) each carries its first
                                  REPLIES replies (more = there may be others); thumb = the author's avatar file or ""
                                  (then a {"thumb": "av-<author id>"} event); count = the video's total, when known
  {"op": "continue", "n": 14}  -> {"items": [item + pos, dur, last]}  the videos played part-way in TV's YouTube player
                                  (TV's own <state>/quickshell/tv-yt-pos.json; older plays from the immersion log,
                                  mpv.jsonl, for videos it doesn't have), newest first
  {"op": "stream", "url": "<watch url>", "format": "<ytdl-format>"}  -> {"ok": true}  resolves the video the way mpv's ytdl hook would (its last
                                  yt-dlp arguments, kept by tv/scripts/ytdl_fast.py) and leaves the JSON for the hook
                                  in $XDG_RUNTIME_DIR/qs-tv/ytdl/<id>.json, so Play skips yt-dlp's start and cookies
  {"op": "subs", "url": "<watch url>", "format"?}  -> {"path": "<cache>/quickshell/tv/subs/<id>.ja.srt" | ""}  the
                                  video's own Japanese subtitles as a file (made by people, or captions of a Japanese
                                  video; never a machine translation), from the same lookup
  {"op": "options", "url": "<watch url>", "format"?}  -> {"heights": [1080, 720, …], "captions": [{key, lang, name,
                                  kind: manual|auto}]}  what the player's settings sheet offers (same lookup)
  {"op": "caption", "vid": "<id>", "key": "<captions key>"}  -> {"path": "<cache>/quickshell/tv/subs/<id>.<kind>.<lang>.srt"}
  {"op": "chat", "vid": "<id>", "pos": <s>, "run": bool}  -> {"mode": "live" | "replay" | ""}  the stream's chat (top chat)
                                  for the player's danmaku, replacing any other; "" = it has none. While `run`, events
                                  {"chat": "<id>", "msgs": [{text, paid, at | t}]} follow: live = `at` ms into the
                                  time to the next batch (spread as they were sent), replay = `t` s into the video,
                                  fetched up to CHAT_AHEAD s past `pos`; {"chat": "<id>", "end": true} when it ends
  {"op": "chatpos", "pos": <s>, "seek"?: true, "run": bool}  -> {"ok": true}  where the player is (a seek starts the
                                  replay again there); run = false holds the chat
  {"op": "chatstop"}  -> {"ok": true}
Errors: {"error": "signed_out" | "no_cookies" | "<message>"}.

item = {kind: "video"|"playlist", id, title, channel, channel_id, duration, views, timestamp, live, upcoming, url, count, thumb,
        watched}  (watched = YouTube's own red progress bar on the thumbnail, 0..100, when the account has one)
     | {kind: "channel", id, title, url, followers, thumb}  (search results; thumb = the avatar, key "ch-<id>")
`thumb` is a cached file (<cache>/quickshell/youtube/thumbs/<id>.jpg) or "" when it isn't there yet; then an event
line {"thumb": "<id>", "path": "<file>"} follows once it has been downloaded.

The browser's cookies are read once (a few seconds of decrypting) and kept for every request, refreshed after
COOKIE_TTL; a copy goes to $XDG_RUNTIME_DIR/qs-tv/yt-cookies.txt (0600) for the hook's own yt-dlp runs.

Env: QS_YT_COOKIES = "firefox:<profile dir>" (default: LibreWolf's default profile), "none" = signed out.
"""
import configparser
import copy
import json
import os
import re
import sys
import threading
import time
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor

import yt_dlp
from yt_dlp.extractor.youtube import _tab

CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "quickshell", "youtube", "thumbs")
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "quickshell", "immersion")
FEEDS = {"subs": ":ytsubs", "rec": ":ytrec", "later": ":ytwatchlater", "history": ":ythistory",
         "playlists": "https://www.youtube.com/feed/playlists"}
VID = re.compile(r"(?:youtube\.com/(?:watch\?(?:.*&)?v=|shorts/|live/)|youtu\.be/)([\w-]{11})")
DONE = 0.92
KEEP_DAYS = 60

_out = threading.Lock()
_work = ThreadPoolExecutor(4)
# the feeds (five at once when the YouTube section opens) and the playback lookups (details, Play, subtitles)
# have lanes of their own, so a cold start's feed fetches never hold up Play
_feeds = ThreadPoolExecutor(3)
_play = ThreadPoolExecutor(2)
_thumbs = ThreadPoolExecutor(8)
_fetching = set()
_fetch_lock = threading.Lock()


def send(obj):
    with _out:
        sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
        sys.stdout.flush()


def cookie_source():
    env = os.environ.get("QS_YT_COOKIES", "")
    if env == "none":
        return None
    if env:
        browser, _, profile = env.partition(":")
        return (browser, profile or None, None, None)
    root = os.path.expanduser("~/.librewolf")
    path = ""
    for name, want in (("installs.ini", None), ("profiles.ini", "1")):
        ini = configparser.ConfigParser()
        try:
            ini.read(os.path.join(root, name))
        except configparser.Error:
            continue
        for sec in ini.sections():
            s = ini[sec]
            if want is None and s.get("Default"):
                path = s["Default"]
            elif want and s.get("Default") == want and s.get("Path"):
                path = s["Path"]
            if path:
                break
        if path:
            break
    full = os.path.join(root, path) if path and not os.path.isabs(path) else path
    if full and os.path.exists(os.path.join(full, "cookies.sqlite")):
        return ("firefox", full, None, None)
    return ("firefox", None, None, None)


COOKIES = cookie_source()
RUNTIME = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "qs-tv")
STREAMS = os.path.join(RUNTIME, "ytdl")
COOKIE_FILE = os.path.join(RUNTIME, "yt-cookies.txt")
COOKIE_TTL = 1200
STREAM_TTL = 1800
_jar = {"jar": None, "at": 0.0}
_jar_lock = threading.Lock()


def cookie_jar():
    """The browser's cookies, read once per COOKIE_TTL (yt-dlp would decrypt them again for every YoutubeDL)."""
    with _jar_lock:
        if _jar["jar"] is None or time.time() - _jar["at"] > COOKIE_TTL:
            y = yt_dlp.YoutubeDL({"quiet": True, "no_warnings": True, "logger": _Quiet(), "cookiesfrombrowser": COOKIES})
            jar = y.cookiejar
            _jar["jar"], _jar["at"] = jar, time.time()
            try:
                os.makedirs(RUNTIME, mode=0o700, exist_ok=True)
                tmp = COOKIE_FILE + ".part"
                fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
                os.close(fd)
                jar.save(tmp, ignore_discard=True, ignore_expires=True)
                os.replace(tmp, COOKIE_FILE)
            except OSError:
                pass
        return _jar["jar"]


def _with_jar(y):
    # YoutubeDL.cookiejar is a cached property: the shared jar goes in before anything asks for it
    if COOKIES:
        y.__dict__["cookiejar"] = cookie_jar()
    return y


def ydl(n=None, flat=True):
    opts = {"quiet": True, "no_warnings": True, "skip_download": True, "noprogress": True, "logger": _Quiet()}
    if flat:
        opts["extract_flat"] = "in_playlist"
        # flat feed entries carry no upload time without this ("2 hours ago" parsed to a rough timestamp)
        opts["extractor_args"] = {"youtubetab": {"approximate_date": [""]}}
    if n:
        opts["playlistend"] = int(n)
    return _with_jar(yt_dlp.YoutubeDL(opts))


# ---- streams for mpv's ytdl hook ----
# mpv's hook runs `<ytdl_path> --no-warnings -J ... -- <url>`; TV points ytdl_path at tv/scripts/ytdl_fast.py, which
# keeps those arguments (argv.json) and answers from <id>.json when this worker left a fresh one there.
HOOK_ARGV = ["--no-warnings", "-J", "--flat-playlist", "--sub-format", "ass/srt/best", "--format",
             "bestvideo[height<=?1080][vcodec!^=av01]+bestaudio/best[height<=?1080]", "--sub-langs", "ja.*",
             "--write-subs", "--write-auto-subs", "--write-srt", "--no-playlist"]
# one YoutubeDL kept for these: its extractor holds YouTube's player script (2 MB, ~2 s to fetch) between videos
_stream_ydl = {}
# vid → (when, yt-dlp's unprocessed extraction), the newest few (a long stream's runs to tens of MB)
_raw = {}
_stream_ydl_lock = threading.Lock()


def hook_args(argv):
    """The hook's arguments without the URL and the cookie options (the cache answers for any cookie source)."""
    out, skip = [], False
    for a in argv:
        if skip:
            skip = False
            continue
        if a in ("--cookies-from-browser", "--cookies"):
            skip = True
            continue
        if a == "--":
            break
        out.append(a)
    return out


def hook_key(argv):
    # (mpv passes ytdl-raw-options in no fixed order)
    return sorted(hook_args(argv))


def _resolve(vid, fmt=""):
    """The video as mpv's hook gets it (format picked, subtitles listed), trimmed to what the hook reads; kept in
    STREAMS/<id>.json for tv/scripts/ytdl_fast.py and for the details page (`video`). One lookup per video."""
    dst = os.path.join(STREAMS, vid + ".json")

    def hook_argv():
        try:
            with open(os.path.join(STREAMS, "argv.json")) as f:
                argv = hook_args(json.load(f))
        except (OSError, ValueError):
            argv = HOOK_ARGV
        if fmt:
            argv = list(argv)
            if "--format" in argv:
                argv[argv.index("--format") + 1] = fmt
            else:
                argv += ["--format", fmt]
        return argv

    # (the answer is for one format: a quality change asks again)
    def cached():
        try:
            if time.time() - os.path.getmtime(dst) < STREAM_TTL / 2:
                with open(dst) as f:
                    d = json.load(f)
                if d.get("argv") == hook_key(hook_argv()):
                    return json.loads(d["json"])
        except (OSError, ValueError, KeyError):
            pass
        return None

    info = cached()
    if info is not None:
        return info
    # tv/scripts/ytdl_fast.py waits for this answer rather than starting its own yt-dlp
    pending = os.path.join(STREAMS, vid + ".pending")
    try:
        os.makedirs(STREAMS, mode=0o700, exist_ok=True)
        open(pending, "w").close()
    except OSError:
        pass
    try:
        with _stream_ydl_lock:
            info = cached()
            if info is not None:
                return info
            argv = hook_argv()
            key = hook_key(argv)
            url = "https://www.youtube.com/watch?v=" + vid
            # the kept YoutubeDL serves every format (a quality change in the player): only its format selector
            # changes, so YouTube's player script it holds isn't fetched again (~10 s on a fresh one)
            base = hook_key([a for a in argv if a != argv[argv.index("--format") + 1]] if "--format" in argv else argv)
            y = _stream_ydl.get("y")
            if y is None or _stream_ydl.get("key") != base:
                opts = yt_dlp.parse_options(argv + ["--", url]).ydl_opts
                opts.pop("cookiesfrombrowser", None)
                opts.pop("cookiefile", None)
                opts.update({"quiet": True, "no_warnings": True, "logger": _Quiet(), "simulate": True})
                y = yt_dlp.YoutubeDL(opts)
                _stream_ydl.update(y=y, key=base)
            want = argv[argv.index("--format") + 1] if "--format" in argv else None
            if y.params.get("format") != want:
                y.params["format"] = want
                y.format_selector = y.build_format_selector(want) if want else None
            _with_jar(y)
            # the extraction (webpage, player API, signature challenges: seconds) is kept for a few videos; a
            # quality change only runs the format pick on it again
            hit = _raw.get(vid)
            if hit and time.time() - hit[0] < STREAM_TTL / 2:
                raw = hit[1]
            else:
                raw = y.extract_info(url, download=False, process=False)
                _raw[vid] = (time.time(), raw)
                while len(_raw) > 3:
                    _raw.pop(next(iter(_raw)))
            info = y.process_ie_result(copy.deepcopy(raw), download=False)
            y.post_extract(info)
            info = y.sanitize_info(info)
            # the Japanese subtitles as a local .srt (m3e-mpv's transcript and mining read files); TV adds it itself,
            # so the hook gets no subtitle links (they'd add YouTube's machine translations as well)
            info["qs_sub"] = _japanese_sub(y, vid, info)
            info["requested_subtitles"] = {}
            # the player's settings sheet: the heights there are to pick (≤1080, no AV1: this screen, this GPU), and
            # YouTube's caption tracks (names here; their links in <id>.caps.json for `caption`)
            info["qs_heights"] = sorted({f["height"] for f in info.get("formats") or []
                                         if f.get("height") and f["height"] <= 1080 and f.get("vcodec") not in (None, "none")
                                         and not str(f.get("vcodec")).startswith("av01")}, reverse=True)
            info["qs_caps"] = _caption_list(vid, info)
            # only what the hook reads (requested_formats/url, requested_subtitles, chapters) and the page's facts:
            # the full format and caption lists run to tens of MB on a long stream, too much for the hook's parse
            for k in ("formats", "automatic_captions", "subtitles", "thumbnails", "heatmap"):
                info.pop(k, None)
            with open(dst + ".part", "w") as f:
                json.dump({"argv": key, "json": json.dumps(info)}, f)
            os.replace(dst + ".part", dst)
        cut = time.time() - STREAM_TTL
        for name in os.listdir(STREAMS):
            p = os.path.join(STREAMS, name)
            if name.endswith(".json") and name != "argv.json" and os.path.getmtime(p) < cut:
                os.remove(p)
        return info
    finally:
        try:
            os.remove(pending)
        except OSError:
            pass


SUBS = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "quickshell", "tv", "subs")


def _japanese_sub(y, vid, info):
    """<SUBS>/<id>.ja.srt from the video's own Japanese track: one made by people (ja, ja-JP), else YouTube's
    captions of a Japanese video (ja-orig; plain "ja" only when the video's language is Japanese, since on any other
    video it is a machine translation). "" when there is none."""
    dst = os.path.join(SUBS, vid + ".ja.srt")
    if os.path.exists(dst):
        return dst
    manual = info.get("subtitles") or {}
    auto = info.get("automatic_captions") or {}
    tracks = [manual[k] for k in manual if k == "ja" or k.startswith("ja-")]
    if not tracks and "ja-orig" in auto:
        tracks = [auto["ja-orig"]]
    if not tracks and "ja" in auto and (info.get("language") or "").startswith("ja"):
        tracks = [auto["ja"]]
    fmts = [f for f in (tracks[0] if tracks else []) if f.get("ext") == "srt" and f.get("url")]
    if not fmts:
        return ""
    try:
        data = y.urlopen(fmts[0]["url"]).read()
        if not data.strip():
            return ""
        os.makedirs(SUBS, exist_ok=True)
        with open(dst + ".part", "wb") as f:
            f.write(data)
        os.replace(dst + ".part", dst)
        return dst
    except Exception:
        return ""


def _caption_list(vid, info):
    """YouTube's caption tracks for the settings sheet: [{key, lang, name, kind}] (kind: manual = made by people,
    auto = the speech recognition's own in the spoken language). One link each (srt, else vtt) goes to STREAMS/<id>.caps.json for `caption`."""
    out, links = [], {}

    def add(kind, lang, fmts):
        name = next((f.get("name") for f in fmts if f.get("name")), "") or lang
        f = next((f for f in fmts if f.get("ext") == "srt" and f.get("url")), None) \
            or next((f for f in fmts if f.get("ext") == "vtt" and f.get("url")), None)
        if not f:
            return
        key = kind + ":" + lang
        links[key] = {"url": f["url"], "ext": f["ext"]}
        out.append({"key": key, "lang": lang.removesuffix("-orig"), "name": re.sub(r"\s*\(Original\)$", "", name), "kind": kind})

    for lang, fmts in (info.get("subtitles") or {}).items():
        if lang != "live_chat":
            add("manual", lang, fmts)
    auto = info.get("automatic_captions") or {}
    orig = [k for k in auto if k.endswith("-orig")]
    for lang in orig:
        add("auto", lang, auto[lang])
    # no machine translations (the `tlang=` links): YouTube answers them with 429 without a PO token
    # (yt-dlp issues #13770, #14153), so they would be rows that never load
    if not orig:
        lang = info.get("language") or ""
        if lang in auto:
            add("auto", lang, auto[lang])
    try:
        with open(os.path.join(STREAMS, vid + ".caps.json"), "w") as f:
            json.dump(links, f)
    except OSError:
        pass
    return out


def options(url, fmt=""):
    """What the player's settings sheet offers for this video: {heights, captions} (see _resolve)."""
    m = VID.search(url)
    if not m:
        raise ValueError("not a video")
    info = _resolve(m.group(1), fmt)
    return {"heights": info.get("qs_heights") or [], "captions": info.get("qs_caps") or []}


def caption(vid, key):
    """One of YouTube's caption tracks (a key from `options`) as a file: <SUBS>/<id>.<kind>.<lang>.<ext>."""
    if not re.fullmatch(r"[\w-]{11}", vid) or not re.fullmatch(r"(manual|auto):[\w-]+", key):
        raise ValueError("bad caption")
    with open(os.path.join(STREAMS, vid + ".caps.json")) as f:
        link = json.load(f)[key]
    dst = os.path.join(SUBS, "%s.%s.%s" % (vid, key.replace(":", "."), link["ext"]))
    if not os.path.exists(dst):
        with _stream_ydl_lock:
            y = _stream_ydl.get("y")
        y = _with_jar(y or ydl())
        data = y.urlopen(link["url"]).read()
        if not data.strip():
            raise ValueError("empty captions")
        os.makedirs(SUBS, exist_ok=True)
        with open(dst + ".part", "wb") as f:
            f.write(data)
        os.replace(dst + ".part", dst)
    return {"path": dst}


def subs(url, fmt=""):
    m = VID.search(url)
    if not m:
        raise ValueError("not a video")
    return {"path": _resolve(m.group(1), fmt).get("qs_sub") or ""}


def stream(url, fmt=""):
    m = VID.search(url)
    if not m:
        raise ValueError("not a video")
    _resolve(m.group(1), fmt)
    return {"ok": True}


class _Quiet:
    def debug(self, msg):
        pass

    def info(self, msg):
        pass

    def warning(self, msg):
        pass

    def error(self, msg):
        pass


# ---- YouTube's own watch progress ----
# yt-dlp's flat entries drop the thumbnail's progress overlay (old renderers: percentDurationWatched, new view
# models: startPercent). Both entry parsers are wrapped to copy it onto the entry as "qs_watched".
def _percent(o, depth=0):
    if depth > 12:
        return None
    if isinstance(o, dict):
        for k, v in o.items():
            if k in ("percentDurationWatched", "startPercent") and isinstance(v, (int, float)):
                return v
            r = _percent(v, depth + 1)
            if r is not None:
                return r
    elif isinstance(o, list):
        for v in o:
            r = _percent(v, depth + 1)
            if r is not None:
                return r
    return None


def _watch_progress():
    base = getattr(_tab, "YoutubeTabBaseInfoExtractor", None)
    for name in ("_extract_video", "_extract_lockup_view_model"):
        orig = getattr(base, name, None) if base else None
        if orig is None:
            continue

        def wrapped(self, renderer, _orig=orig):
            res = _orig(self, renderer)
            if isinstance(res, dict):
                try:
                    p = _percent(renderer)
                except Exception:
                    p = None
                if p is not None:
                    res["qs_watched"] = p
            return res
        setattr(base, name, wrapped)


_watch_progress()


# ---- thumbnails ----
def _thumb_file(key):
    return os.path.join(CACHE, key + ".jpg")


def _download(key, urls, least):
    dst = _thumb_file(key)
    try:
        for url in urls:
            try:
                req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"})
                with urllib.request.urlopen(req, timeout=15) as r:
                    data = r.read()
                if len(data) < least:  # YouTube's grey "no thumbnail" placeholder
                    continue
                tmp = dst + ".part"
                with open(tmp, "wb") as f:
                    f.write(data)
                os.replace(tmp, dst)
                send({"thumb": key, "path": dst})
                return
            except Exception:
                continue
    finally:
        with _fetch_lock:
            _fetching.discard(key)


def thumb(key, urls, least=2000):
    """The cached file for `key`, or "" and a download in the background."""
    dst = _thumb_file(key)
    if os.path.exists(dst):
        return dst
    with _fetch_lock:
        if key in _fetching or not urls:
            return ""
        _fetching.add(key)
    _thumbs.submit(_download, key, urls, least)
    return ""


def _video_thumbs(vid):
    base = "https://i.ytimg.com/vi/%s/" % vid
    return [base + "hq720.jpg", base + "maxresdefault.jpg", base + "mqdefault.jpg"]


def prune():
    cut = time.time() - KEEP_DAYS * 86400
    for d in (CACHE, SUBS):
        try:
            for name in os.listdir(d):
                p = os.path.join(d, name)
                if os.path.getatime(p) < cut and os.path.getmtime(p) < cut:
                    os.remove(p)
        except OSError:
            pass


# ---- items ----
def norm(e):
    url = e.get("url") or ""
    tab = e.get("ie_key") == "YoutubeTab" or ("list=" in url and "watch" not in url)
    # a channel (search results): its avatar is the picture
    if tab and re.search(r"youtube\.com/(channel/|@)", url) and "list=" not in url:
        cid = e.get("channel_id") or e.get("id") or ""
        urls = [("https:" + u if u.startswith("//") else u) for u in
                (t.get("url") or "" for t in reversed(e.get("thumbnails") or [])) if u]
        return {"kind": "channel", "id": cid, "title": e.get("title") or e.get("channel") or "", "url": url,
                "followers": e.get("channel_follower_count"), "thumb": thumb("ch-" + cid, urls, 200)}
    if tab:
        key = "pl-" + (e.get("id") or "")
        urls = [t.get("url") for t in reversed(e.get("thumbnails") or []) if t.get("url")]
        return {"kind": "playlist", "id": e.get("id") or "", "title": e.get("title") or "", "url": url,
                "channel": "" if e.get("channel") == "View full playlist" else (e.get("channel") or ""),
                "count": e.get("playlist_count"), "thumb": thumb(key, urls)}
    vid = e.get("id") or ""
    live = e.get("live_status")
    return {"kind": "video", "id": vid, "title": e.get("title") or "", "channel": e.get("channel") or e.get("uploader") or "",
            "channel_id": e.get("channel_id") or "", "duration": e.get("duration"), "views": e.get("view_count"),
            "timestamp": e.get("timestamp"), "live": live == "is_live", "upcoming": live == "is_upcoming",
            "url": url if url.startswith("http") else "https://www.youtube.com/watch?v=" + vid,
            "thumb": thumb(vid, _video_thumbs(vid)) if vid else "", "watched": e.get("qs_watched")}


def entries(url, n):
    with ydl(n) as y:
        info = y.extract_info(url, download=False)
    out = []
    for e in (info or {}).get("entries") or []:
        if e and e.get("id"):
            out.append(norm(e))
    return out[: int(n)] if n else out


def channels(n):
    """The subscribed channels, in YouTube's order, each with its avatar (a small file: any size counts)."""
    with ydl(n) as y:
        info = y.extract_info("https://www.youtube.com/feed/channels", download=False)
    out = []
    for e in (info or {}).get("entries") or []:
        cid = e and (e.get("channel_id") or e.get("id"))
        if not cid:
            continue
        urls = [("https:" + u if u.startswith("//") else u) for u in
                (t.get("url") or "" for t in reversed(e.get("thumbnails") or [])) if u]
        out.append({"id": cid, "title": e.get("title") or e.get("channel") or "", "thumb": thumb("ch-" + cid, urls, 200)})
    return out


def video(vid, fmt=""):
    try:
        # the same lookup Play needs (the details page is where Play usually comes from)
        info = _resolve(vid, fmt)
    except Exception:
        # a premiere or a stream not begun yet has no format to pick
        with ydl(flat=False) as y:
            info = y.extract_info("https://www.youtube.com/watch?v=" + vid, download=False, process=False)
    info = info or {}
    return {"description": info.get("description") or "", "views": info.get("view_count"), "likes": info.get("like_count"),
            "date": info.get("upload_date") or "", "timestamp": info.get("timestamp") or info.get("release_timestamp"),
            "duration": info.get("duration"), "channel": info.get("channel") or "", "channel_id": info.get("channel_id") or "",
            "followers": info.get("channel_follower_count"), "title": info.get("title") or ""}


REPLIES = 6


def _comment(c):
    aid = c.get("author_id") or ""
    av = c.get("author_thumbnail") or ""
    return {"id": c.get("id") or "", "author": c.get("author") or "", "text": c.get("text") or "",
            "likes": c.get("like_count") or 0, "ago": c.get("_time_text") or "", "pinned": bool(c.get("is_pinned")),
            "uploader": bool(c.get("author_is_uploader")), "hearted": bool(c.get("is_favorited")),
            "thumbKey": "av-" + aid, "thumb": thumb("av-" + aid, [av], 200) if aid and av else ""}


def comments(vid, n, replies=False):
    # max-comments, max-parents, max-replies, max-replies-per-thread
    cap = [str(n + 20 * REPLIES), str(n), str(20 * REPLIES), str(REPLIES)] if replies else [str(n), str(n), "0", "0"]
    opts = {"quiet": True, "no_warnings": True, "skip_download": True, "noprogress": True, "logger": _Quiet(),
            "getcomments": True, "extractor_args": {"youtube": {"max_comments": cap, "comment_sort": ["top"]}}}
    with _with_jar(yt_dlp.YoutubeDL(opts)) as y:
        # unprocessed: no format to pick (a premiere has none), the comments come from the post-extractor
        info = y.extract_info("https://www.youtube.com/watch?v=" + vid, download=False, process=False) or {}
        count = info.get("comment_count")
        y.post_extract(info)
    out, by = [], {}
    for c in info.get("comments") or []:
        parent = c.get("parent", "root")
        if parent == "root":
            by[c.get("id")] = item = _comment(c)
            if replies:
                item["replies"] = []
            out.append(item)
        elif parent in by:
            by[parent]["replies"].append(_comment(c))
    for item in out:
        if replies and len(item["replies"]) >= REPLIES:
            item["more"] = True
    return {"comments": out, "count": count}


POSITIONS = os.path.join(os.path.dirname(STATE), "tv-yt-pos.json")


def resume(n):
    """Videos played part-way in TV's YouTube player (its own positions file), then older plays in m3e-mpv (the
    immersion log keeps the stream URL as the path; TV's player wrote there before it had its own file)."""
    seen = {}
    own = {}
    try:
        with open(POSITIONS) as f:
            for vid, p in (json.load(f) or {}).items():
                if isinstance(p, dict):
                    own[vid] = {"pos": p.get("pos") or 0, "dur": p.get("dur") or 0, "last": p.get("last") or 0,
                                "title": p.get("title") or "", "channel": p.get("channel") or "",
                                "channel_id": p.get("channel_id") or ""}
    except (OSError, ValueError, AttributeError):
        pass
    try:
        with open(os.path.join(STATE, "mpv.jsonl")) as f:
            for line in f:
                if "youtu" not in line:
                    continue
                try:
                    r = json.loads(line)
                except ValueError:
                    continue
                m = VID.search(r.get("path") or "")
                if not m:
                    continue
                last = r.get("end") or r.get("start") or 0
                if m.group(1) not in seen or seen[m.group(1)]["last"] <= last:
                    seen[m.group(1)] = {"pos": r.get("pos") or 0, "dur": r.get("dur") or 0, "last": last, "title": r.get("title") or ""}
    except OSError:
        pass
    seen.update(own)
    out = []
    for vid, s in sorted(seen.items(), key=lambda kv: -kv[1]["last"]):
        if s["dur"] <= 0 or s["pos"] < 30 or s["pos"] / s["dur"] >= DONE:
            continue
        out.append({"kind": "video", "id": vid, "title": s["title"], "channel": s.get("channel") or "",
                    "channel_id": s.get("channel_id") or "", "duration": s["dur"],
                    "views": None, "live": False, "upcoming": False, "url": "https://www.youtube.com/watch?v=" + vid,
                    "thumb": thumb(vid, _video_thumbs(vid)), "pos": s["pos"], "dur": s["dur"], "last": s["last"]})
        if len(out) >= n:
            break
    return out


# SponsorBlock (sponsor.ajay.app, as yt-dlp's postprocessor/sponsorblock.py asks it): the video id's sha256 prefix
# keeps the id private; the reply lists every video under that prefix, so pick ours. skip + poi only (no mute/full)
SB_CATEGORIES = ["sponsor", "selfpromo", "interaction", "intro", "outro", "preview", "hook", "filler",
                 "music_offtopic", "poi_highlight"]
_sb = {}


def segments(vid):
    if vid in _sb and time.time() - _sb[vid][0] < 1800:
        return _sb[vid][1]
    import hashlib
    from urllib.parse import urlencode
    q = urlencode({"service": "YouTube", "categories": json.dumps(SB_CATEGORIES),
                   "actionTypes": json.dumps(["skip", "poi"])})
    url = "https://sponsor.ajay.app/api/skipSegments/%s?%s" % (hashlib.sha256(vid.encode()).hexdigest()[:4], q)
    out = []
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "qs-tv"})
        with urllib.request.urlopen(req, timeout=10) as r:
            data = json.load(r)
    except urllib.error.HTTPError as e:
        # 404 = nothing under this prefix
        data = [] if e.code == 404 else None
        if data is None:
            raise
    for v in data:
        if v.get("videoID") != vid:
            continue
        for s in v.get("segments") or []:
            seg = s.get("segment") or [0, 0]
            out.append({"start": float(seg[0]), "end": float(seg[1]), "category": s.get("category") or "",
                        "action": s.get("actionType") or "skip", "uuid": s.get("UUID") or ""})
    out.sort(key=lambda s: s["start"])
    _sb[vid] = (time.time(), out)
    return out


# ---- the account: Like and Watch later ----
# The calls youtube.com's own buttons make (their commands sit in the watch page): like/like and like/removelike with
# target.videoId; browse/edit_playlist on WL with ACTION_ADD_VIDEO / ACTION_REMOVE_VIDEO_BY_VIDEO_ID. yt-dlp's
# generate_api_headers signs them (SAPISIDHASH from the cookie jar). State is read from the watch page
# (segmentedLikeDislikeButtonViewModel's likeStatus) and playlist/get_add_to_playlist (WL containsSelectedVideos).
# Only these two things are written; history and everything else stay untouched.
_api = {"at": 0.0, "cfg": None}
_api_lock = threading.Lock()


def _api_page(vid):
    """(ydl, extractor, watch page initial data, ytcfg) — the page also refreshes the cached config."""
    from yt_dlp.extractor.youtube import YoutubeBaseInfoExtractor
    from yt_dlp.networking import Request
    y = ydl(flat=False)
    ie = YoutubeBaseInfoExtractor(y)
    page = y.urlopen(Request("https://www.youtube.com/watch?v=" + vid)).read().decode("utf-8", "replace")
    cfg = ie.extract_ytcfg(vid, page)
    if not cfg.get("LOGGED_IN"):
        raise ValueError("signed_out")
    with _api_lock:
        _api["cfg"], _api["at"] = cfg, time.time()
    return y, ie, ie.extract_yt_initial_data(vid, page), cfg


def _api_call(ep, body, page=None):
    from yt_dlp.extractor.youtube import YoutubeBaseInfoExtractor
    from yt_dlp.networking import Request
    if page:
        y, ie, _, cfg = page
    else:
        with _api_lock:
            cfg = _api["cfg"] if time.time() - _api["at"] < COOKIE_TTL else None
        if cfg is None:
            y, ie, _, cfg = _api_page("jNQXAC9IVRw")
        else:
            y = ydl(flat=False)
            ie = YoutubeBaseInfoExtractor(y)
    ctx = cfg["INNERTUBE_CONTEXT"]
    headers = ie.generate_api_headers(ytcfg=cfg, visitor_data=(ctx.get("client") or {}).get("visitorData"))
    headers["content-type"] = "application/json"
    url = "https://www.youtube.com/youtubei/v1/%s?prettyPrint=false" % ep
    data = json.dumps(dict(body, context=ctx)).encode()
    return json.loads(y.urlopen(Request(url, data=data, headers=headers)).read())


def _find(o, key):
    """The first value under `key` anywhere in o (depth first)."""
    stack = [o]
    while stack:
        cur = stack.pop()
        if isinstance(cur, dict):
            if key in cur:
                return cur[key]
            stack.extend(reversed(list(cur.values())))
        elif isinstance(cur, list):
            stack.extend(reversed(cur))
    return None


def _saved(vid, page=None):
    r = _api_call("playlist/get_add_to_playlist", {"videoIds": [vid]}, page)
    stack = [r]
    while stack:
        cur = stack.pop()
        if isinstance(cur, dict):
            p = cur.get("playlistAddToOptionRenderer")
            if isinstance(p, dict) and p.get("playlistId") == "WL":
                return p.get("containsSelectedVideos") == "ALL"
            stack.extend(cur.values())
        elif isinstance(cur, list):
            stack.extend(cur)
    return False


def account(vid):
    page = _api_page(vid)
    seg = _find(page[2], "segmentedLikeDislikeButtonViewModel") or {}
    status = _find(seg.get("likeButtonViewModel") or {}, "likeStatus")
    return {"liked": status == "LIKE", "saved": _saved(vid, page)}


def _succeeded(r):
    st = r.get("status")
    return st in (None, "STATUS_SUCCEEDED")


def like(vid, on):
    r = _api_call("like/like" if on else "like/removelike", {"target": {"videoId": vid}})
    if "error" in r:
        raise ValueError((r["error"] or {}).get("message") or "YouTube refused")
    return {"liked": bool(on)}


def save(vid, on):
    act = {"addedVideoId": vid, "action": "ACTION_ADD_VIDEO"} if on else \
          {"removedVideoId": vid, "action": "ACTION_REMOVE_VIDEO_BY_VIDEO_ID"}
    r = _api_call("browse/edit_playlist", {"playlistId": "WL", "actions": [act]})
    if "error" in r or not _succeeded(r):
        raise ValueError(((r.get("error") or {}).get("message")) or r.get("status") or "YouTube refused")
    return {"saved": bool(on)}


# A channel's page and Subscribe (youtube.com's own calls): browse {browseId} answers the header (pageHeaderViewModel:
# avatar, banner, "@handle", "450K subscribers", "1K videos"), the tabs and the description. The subscribed state is the
# subscriptionStateEntity under the button's stateEntityStoreKey in frameworkUpdates (the button's own subscribeState is
# a template, always false). subscription/subscribe and /unsubscribe take the params the page's buttons carry.
CHANNEL_TABS = {"Videos": "videos", "Live": "streams", "Shorts": "shorts", "Playlists": "playlists"}


def _biggest(sources):
    s = [x for x in sources or [] if x.get("url")]
    if not s:
        return ""
    u = max(s, key=lambda x: x.get("width") or 0)["url"]
    return "https:" + u if u.startswith("//") else u


def chinfo(cid):
    r = _api_call("browse", {"browseId": cid})
    if "error" in r:
        raise ValueError((r["error"] or {}).get("message") or "YouTube refused")
    hdr = r.get("header") or {}
    p = _find(hdr, "pageHeaderViewModel") or {}
    md = (r.get("metadata") or {}).get("channelMetadataRenderer") or {}
    parts = []
    for row in (_find(p.get("metadata") or {}, "metadataRows") or []):
        for part in row.get("metadataParts") or []:
            t = ((part.get("text") or {}).get("content") or "").strip()
            if t:
                parts.append(t)
    handle = next((t for t in parts if t.startswith("@")), "")
    subs = next((t for t in parts if t.endswith("subscribers") or t.endswith("subscriber")), "")
    vids = next((t for t in parts if t.endswith("videos") or t.endswith("video")), "")
    avatar = _biggest(_find(p.get("image") or {}, "sources"))
    # the largest avatar YouTube makes for the header (its urls take any size)
    avatar = re.sub(r"=s\d+-", "=s400-", avatar)
    banner = _biggest(_find(p.get("banner") or {}, "sources"))
    sb = _find(hdr, "subscribeButtonViewModel") or {}
    key, subscribed = sb.get("stateEntityStoreKey"), None
    for m in ((r.get("frameworkUpdates") or {}).get("entityBatchUpdate") or {}).get("mutations") or []:
        if key and m.get("entityKey") == key:
            subscribed = bool(((m.get("payload") or {}).get("subscriptionStateEntity") or {}).get("subscribed"))
    tabs = []
    for t in _find(r, "tabs") or []:
        title = (t.get("tabRenderer") or {}).get("title")
        if title in CHANNEL_TABS:
            tabs.append(CHANNEL_TABS[title])
    title = (((p.get("title") or {}).get("dynamicTextViewModel") or {}).get("text") or {}).get("content") or md.get("title") or ""
    return {"id": cid, "title": title.strip(), "handle": handle, "subscribers": subs, "videos": vids,
            "description": (md.get("description") or "").strip(),
            "avatar": thumb("cha-" + cid, [avatar], 200) if avatar else "",
            "banner": thumb("chb-" + cid, [banner], 2000) if banner else "",
            # None: no Subscribe button (signed out, or one's own channel)
            "subscribed": subscribed, "tabs": tabs}


def subscribe(cid, on):
    r = _api_call("subscription/subscribe" if on else "subscription/unsubscribe",
                  {"channelIds": [cid], "params": "EgIIAhgA" if on else "CgIIAhgA"})
    if "error" in r:
        raise ValueError((r["error"] or {}).get("message") or "YouTube refused")
    return {"subscribed": bool(on)}


# ---- danmaku: a stream's chat, live or replayed ----
# YouTube's own chat calls, as yt-dlp's live chat downloader makes them: the watch page holds the chat's first
# continuation and the innertube config; get_live_chat answers the newest messages and when to ask again,
# get_live_chat_replay a few seconds of a past stream's chat from currentPlayerState.playerOffsetMs on (any offset:
# a seek starts again from the page's continuation there). Top chat (YouTube's default view; less spam). One chat at a
# time: a new `chat` replaces the old one, `chatstop` ends it.
CHAT_AHEAD = 30
_chat = {"gen": 0, "pos": 0.0, "seek": 0, "run": False}
_chat_cv = threading.Condition()


def _chat_text(r):
    """A message's text: its runs with Unicode emoji; a channel's own emoji (images) are left out. "" = none left."""
    out = []
    for run in (r.get("message") or {}).get("runs") or []:
        if "text" in run:
            out.append(run["text"])
        elif run.get("emoji") and not run["emoji"].get("isCustomEmoji"):
            out.append(run["emoji"].get("emojiId") or "")
    return re.sub(r"\s+", " ", "".join(out)).strip()[:80]


def _chat_msgs(actions):
    """[(offset ms | None, timestamp ms, text, paid)] of the text and Super Chat messages."""
    out = []
    for a in actions:
        off, inner = None, [a]
        if "replayChatItemAction" in a:
            rep = a["replayChatItemAction"]
            off, inner = int(rep.get("videoOffsetTimeMsec") or 0), rep.get("actions") or []
        for b in inner:
            item = (b.get("addChatItemAction") or {}).get("item") or {}
            for kind in ("liveChatTextMessageRenderer", "liveChatPaidMessageRenderer"):
                r = item.get(kind)
                if r:
                    text = _chat_text(r)
                    if text:
                        out.append((off, int(r.get("timestampUsec") or 0) // 1000, text, kind == "liveChatPaidMessageRenderer"))
    return out


def _chat_open(vid):
    """(api call, first continuation, replay?) for the video's chat, or None when it has none."""
    from yt_dlp.extractor.youtube import YoutubeBaseInfoExtractor
    from yt_dlp.networking import Request
    from yt_dlp.utils import try_get
    y = ydl(flat=False)
    ie = YoutubeBaseInfoExtractor(y)
    page = y.urlopen(Request("https://www.youtube.com/watch?v=" + vid)).read().decode("utf-8", "replace")
    data = ie.extract_yt_initial_data(vid, page)
    cfg = ie.extract_ytcfg(vid, page)
    lcr = try_get(data, lambda x: x["contents"]["twoColumnWatchNextResults"]["conversationBar"]["liveChatRenderer"], dict)
    cont = try_get(lcr, lambda x: x["continuations"][0]["reloadContinuationData"]["continuation"], str)
    if not cont or not cfg.get("INNERTUBE_API_KEY") or not cfg.get("INNERTUBE_CONTEXT"):
        return None
    replay = bool(lcr.get("isReplay"))
    ctx = cfg["INNERTUBE_CONTEXT"]
    headers = ie.generate_api_headers(ytcfg=cfg, visitor_data=try_get(ctx, lambda x: x["client"]["visitorData"], str))
    headers["content-type"] = "application/json"
    url = "https://www.youtube.com/youtubei/v1/live_chat/%s?key=%s" % (
        "get_live_chat_replay" if replay else "get_live_chat", cfg["INNERTUBE_API_KEY"])

    def call(c, off_ms=None):
        body = {"context": ctx, "continuation": c}
        if off_ms is not None:
            body["currentPlayerState"] = {"playerOffsetMs": str(max(0, int(off_ms)))}
        r = json.loads(y.urlopen(Request(url, data=json.dumps(body).encode(), headers=headers)).read())
        lc = try_get(r, lambda x: x["continuationContents"]["liveChatContinuation"], dict) or {}
        nxt = next(iter(((lc.get("continuations") or [{}])[0]).values()), {}) or {}
        return lc.get("actions") or [], nxt.get("continuation"), nxt.get("timeoutMs")
    return call, cont, replay


def _chat_wait(gen, sec):
    """Sleeps up to sec (a stop, a seek or a pause wakes it); False once this chat is over."""
    with _chat_cv:
        _chat_cv.wait(sec)
        return _chat["gen"] == gen


def _chat_loop(gen, vid, call, first, replay):
    cont, seek, last, newest, errors = first, -1, None, None, 0
    while True:
        with _chat_cv:
            while _chat["gen"] == gen and not _chat["run"]:
                # held (switched off, a paused live stream): what was said meanwhile isn't shown on resume
                newest = None
                _chat_cv.wait()
            if _chat["gen"] != gen:
                return
            pos, want = _chat["pos"], _chat["seek"]
        try:
            if replay:
                # a seek (or the start): from the page's continuation at the new spot
                if want != seek:
                    seek, cont, last = want, first, pos * 1000
                if cont is None or last > (pos + CHAT_AHEAD) * 1000:
                    _chat_wait(gen, 1)
                    continue
                actions, nxt, _ = call(cont, last)
                msgs = _chat_msgs(actions)
                with _chat_cv:
                    if _chat["gen"] != gen or _chat["seek"] != seek:
                        continue
                if msgs:
                    send({"chat": vid, "msgs": [{"t": m[0] / 1000, "text": m[2], "paid": m[3]} for m in msgs]})
                    last = max(last, msgs[-1][0] + 1)
                # no messages left: the chat's end (a seek back starts it again)
                cont = nxt if actions else None
            else:
                actions, cont, timeout = call(cont)
                msgs = _chat_msgs(actions)
                # (timeoutMs is YouTube's pace for a client without its push channel; every 2-5 s keeps the flow even)
                span = min(5000, max(2000, int(timeout or 5000)))
                if msgs:
                    top = max(m[1] for m in msgs)
                    # each message comes `at` ms into the span, as far apart as they were sent; the first answer's
                    # backlog only keeps its last span
                    base = newest if newest is not None else top - span
                    out = [{"at": min(span, max(0, m[1] - base)), "text": m[2], "paid": m[3]} for m in msgs if m[1] > base]
                    newest = max(top, newest or 0)
                    if out:
                        send({"chat": vid, "msgs": out})
                if cont is None:
                    send({"chat": vid, "end": True})
                    return
                if not _chat_wait(gen, span / 1000):
                    return
            errors = 0
        except Exception:
            errors += 1
            if errors > 5:
                send({"chat": vid, "end": True})
                return
            if not _chat_wait(gen, 3 * errors):
                return


def chat(vid, pos, run):
    with _chat_cv:
        _chat["gen"] += 1
        gen = _chat["gen"]
        _chat.update(pos=float(pos or 0), seek=0, run=bool(run))
        _chat_cv.notify_all()
    opened = _chat_open(vid)
    if not opened:
        return {"mode": ""}
    with _chat_cv:
        if _chat["gen"] != gen:
            return {"mode": ""}
    threading.Thread(target=_chat_loop, args=(gen, vid) + opened, daemon=True).start()
    return {"mode": "replay" if opened[2] else "live"}


def chat_pos(pos, seek, run):
    with _chat_cv:
        _chat["pos"] = float(pos or 0)
        if seek:
            _chat["seek"] += 1
        _chat["run"] = bool(run)
        _chat_cv.notify_all()


def chat_stop():
    with _chat_cv:
        _chat["gen"] += 1
        _chat_cv.notify_all()


def _quietly(fn):
    try:
        fn()
    except Exception:
        pass


def _error(e):
    msg = str(e)
    low = msg.lower()
    if COOKIES is None or "sign in" in low or "login" in low or "cookies" in low and "needed" in low:
        return "signed_out"
    return re.sub(r"^ERROR:\s*", "", msg).strip()[:300]


def handle(req):
    rid = req.get("id")
    op = req.get("op")
    n = req.get("n") or 30
    try:
        if op == "feed":
            url = FEEDS.get(req.get("feed"))
            if not url:
                raise ValueError("unknown feed")
            out = {"items": entries(url, n)}
        elif op == "playlist":
            out = {"items": entries(req["url"], n)}
        elif op == "channel":
            tab = req.get("tab") or "videos"
            if tab not in CHANNEL_TABS.values():
                raise ValueError("unknown tab")
            out = {"items": entries("https://www.youtube.com/channel/%s/%s" % (req["channel"], tab), n)}
        elif op == "chinfo":
            out = {"channel": chinfo(req["channel"])}
        elif op == "subscribe":
            out = subscribe(req["channel"], bool(req.get("on")))
        elif op == "channels":
            out = {"channels": channels(int(n))}
        elif op == "search":
            # the results page (not ytsearch:, which answers videos only): channels come with the videos
            out = {"items": entries("https://www.youtube.com/results?" + urllib.parse.urlencode({"search_query": req["q"]}), n)}
        elif op == "video":
            out = {"video": video(req["vid"], req.get("format") or "")}
        elif op == "comments":
            out = comments(req["vid"], int(req.get("n") or 20), bool(req.get("replies")))
        elif op == "continue":
            out = {"items": resume(int(n))}
        elif op == "stream":
            out = stream(req["url"], req.get("format") or "")
        elif op == "subs":
            out = subs(req["url"], req.get("format") or "")
        elif op == "segments":
            out = {"segments": segments(req["vid"])}
        elif op == "options":
            out = options(req["url"], req.get("format") or "")
        elif op == "caption":
            out = caption(req["vid"], req["key"])
        elif op == "chat":
            out = chat(req["vid"], req.get("pos"), req.get("run", True))
        elif op == "chatpos":
            chat_pos(req.get("pos"), req.get("seek"), req.get("run", True))
            out = {"ok": True}
        elif op == "chatstop":
            chat_stop()
            out = {"ok": True}
        elif op == "account":
            out = account(req["vid"])
        elif op == "like":
            out = like(req["vid"], bool(req.get("on")))
        elif op == "save":
            out = save(req["vid"], bool(req.get("on")))
        elif op == "live":
            raw = entries(FEEDS["subs"], max(int(n) * 2, 40))
            streams = [it for it in raw if it.get("live") or it.get("upcoming")]
            streams.sort(key=lambda x: (0 if x.get("live") else 1, -(x.get("views") or 0)))
            out = {"items": streams[: int(n)]}
        else:
            out = {"error": "unknown op"}
    except Exception as e:
        out = {"error": _error(e)}
    out["id"] = rid
    send(out)


def main():
    os.makedirs(CACHE, exist_ok=True)
    threading.Thread(target=prune, daemon=True).start()
    # the cookies load while the first requests are on their way
    if COOKIES:
        threading.Thread(target=lambda: _quietly(cookie_jar), daemon=True).start()
    send({"ready": True, "cookies": COOKIES[1] or COOKIES[0] if COOKIES else "none"})
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except ValueError:
            continue
        op = req.get("op")
        lane = _feeds if op in ("feed", "channels") else _play if op in ("video", "stream", "subs", "segments", "options", "caption") else _work
        lane.submit(handle, req)
    for lane in (_work, _feeds, _play):
        lane.shutdown(wait=True)
    _thumbs.shutdown(wait=True)


if __name__ == "__main__":
    main()
