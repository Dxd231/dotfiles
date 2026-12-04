#!/usr/bin/env python3
"""YouTube Music worker for Quickshell's unified Music client.

Long-running line-delimited JSON worker (stdin -> stdout), matching scripts/spotify.py and scripts/youtube.py.
Authenticates with LibreWolf's cookies.sqlite (unencrypted moz_cookies, ~5 ms) via ytmusicapi browser auth,
and resolves direct audio stream URLs via yt-dlp with runtime caching for instant/gapless playback.

Startup line:
  {"ready": true, "signedIn": bool, "userName": str, "handle": str}

Ops:
  {"id": n, "op": "home", "limit"?: 6}
  {"id": n, "op": "explore"}   -> moods + forYou {fresh, deepCuts, rediscover, artists} from your history/likes/subs
  {"id": n, "op": "mood_playlists", "params": "..."}
  {"id": n, "op": "library"}
  {"id": n, "op": "search", "q": "...", "filter"?: "songs|albums|artists|playlists", "limit"?: 20}
  {"id": n, "op": "playlist", "id": "...", "limit"?: 100}
  {"id": n, "op": "album", "id": "..."}
  {"id": n, "op": "artist", "id": "..."}
  {"id": n, "op": "watch", "videoId"?: "...", "playlistId"?: "...", "radio"?: true, "limit"?: 25}
  {"id": n, "op": "like", "videoId": "...", "on": bool}
  {"id": n, "op": "subscribe", "channelId": "...", "on": bool}
  {"id": n, "op": "playlist_create", "title": "...", "desc"?: "", "privacy"?: "PRIVATE", "videoIds"?: [...]}
  {"id": n, "op": "playlist_add", "playlistId": "...", "videoIds": [...], "duplicates"?: false}
  {"id": n, "op": "playlist_remove", "playlistId": "...", "items": [{"videoId": "...", "setVideoId": "..."}]}
  {"id": n, "op": "playlist_edit", "playlistId": "...", "title"?: "...", "desc"?: "..."}
  {"id": n, "op": "playlist_delete", "playlistId": "..."}
  {"id": n, "op": "stream", "videoId": "..."}
  {"id": n, "op": "history", "videoId": "..."}
  {"id": n, "op": "accounts"}
  {"id": n, "op": "reauth", "pageId"?: "..."}
"""

import configparser
import hashlib
import json
import os
import random
import re
import shutil
import sqlite3
import sys
import tempfile
import threading
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor, wait

from music_block import PREFS as MUSIC_PREFS, filter_blocked

import yt_dlp
from ytmusicapi import YTMusic

CACHE_DIR = os.path.join(
    os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"),
    "quickshell",
    "ytmusic-covers",
)
RUNTIME_DIR = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "qs-music")
STREAMS_DIR = os.path.join(RUNTIME_DIR, "ytdl")
COOKIE_FILE = os.path.join(RUNTIME_DIR, "ytm-cookies.txt")
STREAM_TTL = 2700  # 45 minutes (YouTube URLs typically valid ~6 h)
COVER_SETTLE_SEC = 0.8

UA = "Mozilla/5.0 (X11; Linux x86_64; rv:136.0) Gecko/20100101 Firefox/136.0"

_out_lock = threading.Lock()
_ytm_lock = threading.Lock()
_cover_lock = threading.Lock()
_cover_inflight = set()
# one yt-dlp per stream thread, kept between songs (its player JS and cookies stay loaded)
_ydl_local = threading.local()
# a song asked for again while its lookup runs (prefetch, then play) waits for that lookup
_stream_lock = threading.Lock()
_stream_inflight = {}

_work_pool = ThreadPoolExecutor(max_workers=6)
_stream_pool = ThreadPoolExecutor(max_workers=3)
_cover_pool = ThreadPoolExecutor(max_workers=8)

_ytm = None
_signed_in = False
_user_name = ""
_user_handle = ""
_page_id = ""


class _QuietLogger:
    def debug(self, msg): pass
    def warning(self, msg): pass
    def error(self, msg): pass


def send(obj):
    with _out_lock:
        sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
        sys.stdout.flush()


def _find_cookies_db():
    env = os.environ.get("QS_YT_COOKIES", "")
    if env == "none":
        return ""
    if env and ":" in env:
        _, _, prof = env.partition(":")
        if prof:
            cand = os.path.join(os.path.expanduser(prof), "cookies.sqlite")
            if os.path.exists(cand):
                return cand
    root = os.path.expanduser("~/.librewolf")
    rel = ""
    for fname, want_default in (("installs.ini", None), ("profiles.ini", "1")):
        ini = configparser.ConfigParser()
        try:
            ini.read(os.path.join(root, fname))
        except configparser.Error:
            continue
        for sec in ini.sections():
            s = ini[sec]
            if want_default is None and s.get("Default"):
                rel = s["Default"]
            elif want_default and s.get("Default") == want_default and s.get("Path"):
                rel = s["Path"]
            if rel:
                break
        if rel:
            break
    if rel:
        full = rel if os.path.isabs(rel) else os.path.join(root, rel)
        cand = os.path.join(full, "cookies.sqlite")
        if os.path.exists(cand):
            return cand
    return ""


def _read_browser_cookies():
    """Reads YouTube cookies from LibreWolf's cookies.sqlite in ~5 ms and writes a Netscape cookie file for yt-dlp."""
    db_path = _find_cookies_db()
    if not db_path:
        return None
    now = int(time.time())
    rows = []
    try:
        with tempfile.TemporaryDirectory(prefix="qs-ytm-") as td:
            dst = os.path.join(td, "cookies.sqlite")
            shutil.copy2(db_path, dst)
            for ext in ("-wal", "-shm"):
                if os.path.exists(db_path + ext):
                    shutil.copy2(db_path + ext, dst + ext)
            con = sqlite3.connect(dst)
            rows = con.execute(
                "SELECT host, path, isSecure, expiry, name, value "
                "FROM moz_cookies "
                "WHERE originAttributes = '' "
                "AND (host LIKE '%youtube.com' OR host LIKE '%google.com') "
                "AND (expiry = 0 OR expiry > ?)",
                (now,),
            ).fetchall()
            con.close()
    except Exception:
        return None

    if not rows:
        return None

    # Write Netscape cookie file for yt-dlp (mode 0600)
    try:
        os.makedirs(RUNTIME_DIR, mode=0o700, exist_ok=True)
        tmp = COOKIE_FILE + ".part"
        fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write("# Netscape HTTP Cookie File\n")
            for host, path, is_secure, expiry, name, value in rows:
                sub = "TRUE" if host.startswith(".") else "FALSE"
                sec = "TRUE" if is_secure else "FALSE"
                f.write(f"{host}\t{sub}\t{path}\t{sec}\t{int(expiry)}\t{name}\t{value}\n")
        os.replace(tmp, COOKIE_FILE)
    except OSError:
        pass

    # Build Cookie header specifically for music.youtube.com (preferring exact host over .youtube.com)
    by_name = {}
    for host, _path, _sec, _exp, name, value in rows:
        if host not in (".youtube.com", "music.youtube.com", "youtube.com"):
            continue
        if name not in by_name or host == "music.youtube.com":
            by_name[name] = value

    if not ("SAPISID" in by_name or "__Secure-3PAPISID" in by_name):
        return None

    cookie_str = "; ".join(f"{k}={v}" for k, v in by_name.items())
    return {
        "User-Agent": UA,
        "Accept": "*/*",
        "Accept-Language": "en-US,en;q=0.5",
        "Content-Type": "application/json",
        "Authorization": "SAPISIDHASH 0_0",
        "X-Goog-AuthUser": "0",
        "x-origin": "https://music.youtube.com",
        "Origin": "https://music.youtube.com",
        "Cookie": cookie_str,
    }


def _read_pref_page_id():
    try:
        with open(MUSIC_PREFS, "r", encoding="utf-8") as f:
            return str(json.load(f).get("ytmPageId") or "").strip()
    except (OSError, ValueError, AttributeError):
        return ""


def init_ytm(page_id=None):
    global _ytm, _signed_in, _user_name, _user_handle, _page_id
    if page_id is None:
        page_id = _read_pref_page_id()
    else:
        page_id = str(page_id or "").strip()
    with _ytm_lock:
        hdrs = _read_browser_cookies()
        if hdrs:
            try:
                use_hdrs = dict(hdrs)
                if page_id:
                    use_hdrs["X-Goog-PageId"] = page_id
                client = YTMusic(auth=use_hdrs, user=page_id or None)
                acct = client.get_account_info()
                _ytm = client
                _signed_in = True
                _user_name = acct.get("accountName") or ""
                _user_handle = acct.get("channelHandle") or ""
                _page_id = page_id
                return
            except Exception:
                pass
        _ytm = YTMusic()
        _signed_in = False
        _user_name = ""
        _user_handle = ""
        _page_id = page_id


def _upgrade_thumb(url):
    if not url:
        return ""
    # Upgrade tiny Google/YouTube Music thumbnails (=w60-h60...) to crisp 544px square art
    return re.sub(r"=w\d+-h\d+[^&\s]*", "=w544-h544-l90-rj", url)


def _pick_thumb(thumbs):
    if not thumbs or not isinstance(thumbs, list):
        return ""
    best = max(thumbs, key=lambda t: (t.get("width") or 0) * (t.get("height") or 0))
    return _upgrade_thumb(best.get("url") or "")


def _cover_path(url):
    h = hashlib.sha1(url.encode("utf-8")).hexdigest()[:20]
    return os.path.join(CACHE_DIR, f"{h}.jpg")


def _download_cover(url, key=None):
    if not url:
        return ""
    dst = _cover_path(url)
    if os.path.exists(dst) and os.path.getsize(dst) > 0:
        return "file://" + dst
    with _cover_lock:
        if dst in _cover_inflight:
            return ""
        _cover_inflight.add(dst)
    try:
        os.makedirs(CACHE_DIR, exist_ok=True)
        req = urllib.request.Request(url, headers={"User-Agent": UA})
        with urllib.request.urlopen(req, timeout=8) as resp:
            data = resp.read()
        if data:
            tmp = dst + f".part.{threading.get_ident()}"
            with open(tmp, "wb") as f:
                f.write(data)
            os.replace(tmp, dst)
            uri = "file://" + dst
            if key:
                send({"cover": key, "path": uri, "url": url})
            return uri
    except Exception:
        return ""
    finally:
        with _cover_lock:
            _cover_inflight.discard(dst)
    return ""


def _queue_covers(items):
    """Ensure local cached cover paths for a list of normalized items; settle up to COVER_SETTLE_SEC."""
    futs = []
    for it in items:
        url = it.get("coverUrl") or ""
        if not url:
            continue
        dst = _cover_path(url)
        if os.path.exists(dst) and os.path.getsize(dst) > 0:
            it["cover"] = "file://" + dst
        else:
            key = it.get("id") or url
            futs.append((it, _cover_pool.submit(_download_cover, url, key)))
    if futs:
        wait([f for _, f in futs], timeout=COVER_SETTLE_SEC)
        for it, f in futs:
            if f.done():
                try:
                    p = f.result()
                    if p:
                        it["cover"] = p
                except Exception:
                    pass
    # still downloading (or failed): show the remote art now, the cached file serves next time
    for it in items:
        if not it.get("cover") and it.get("coverUrl"):
            it["cover"] = it["coverUrl"]


def _parse_duration(val):
    if isinstance(val, (int, float)):
        return int(val)
    if not val or not isinstance(val, str):
        return 0
    parts = val.strip().split(":")
    try:
        nums = [int(p) for p in parts]
        if len(nums) == 2:
            return nums[0] * 60 + nums[1]
        if len(nums) == 3:
            return nums[0] * 3600 + nums[1] * 60 + nums[2]
    except ValueError:
        pass
    return 0


_VIEWS_RE = re.compile(r"^[\d.,]+\s*[KMB]?\s+(views|plays)$", re.I)


def _norm_artists(raw_artists):
    out = []
    if isinstance(raw_artists, list):
        for a in raw_artists:
            if isinstance(a, dict) and a.get("name"):
                # Video entries list their view count as an id-less "artist".
                if not a.get("id") and _VIEWS_RE.match(a["name"]):
                    continue
                out.append({
                    "id": a.get("id") or "",
                    "name": a.get("name") or "",
                    "source": "ytmusic",
                })
    return out


def _norm_track(raw, fallback_album="", fallback_album_id="", fallback_cover=""):
    vid = raw.get("videoId") or ""
    if not vid:
        return None
    artists = _norm_artists(raw.get("artists"))
    artist_str = ", ".join(a["name"] for a in artists) if artists else (raw.get("author") or "")
    alb = raw.get("album")
    alb_name = alb.get("name", "") if isinstance(alb, dict) else (alb or fallback_album)
    alb_id = alb.get("id", "") if isinstance(alb, dict) else fallback_album_id
    dur = raw.get("duration_seconds")
    if dur is None:
        dur = _parse_duration(raw.get("duration") or raw.get("length"))
    cover_url = _pick_thumb(raw.get("thumbnails") or raw.get("thumbnail")) or fallback_cover
    like_status = raw.get("likeStatus") or ""
    return {
        "source": "ytmusic",
        "kind": "track",
        "id": vid,
        "videoId": vid,
        "uri": f"ytm:track:{vid}",
        "title": raw.get("title") or "",
        "artist": artist_str,
        "artists": artists,
        "album": alb_name or "",
        "albumId": alb_id or "",
        "cover": "",
        "coverUrl": cover_url,
        "duration": int(dur or 0),
        "liked": like_status == "LIKE",
        "explicit": bool(raw.get("isExplicit")),
        "setVideoId": raw.get("setVideoId") or "",
    }


_SKIP_TYPES = {"episode", "podcast", "profile", "station", "upload"}
# podcast pages (MPSP...) and episodes (MPED...): not music, never shown
_SKIP_BROWSE = ("MPSP", "MPED")


def _norm_playlist(raw, real_id, cover_url):
    desc = raw.get("description") or ""
    if not desc and raw.get("author"):
        a = raw["author"]
        desc = ", ".join(x.get("name", "") for x in a) if isinstance(a, list) else str(a)
    cnt = raw.get("count") or raw.get("itemCount") or 0
    try:
        cnt = int(str(cnt).replace(",", "").split()[0])
    except Exception:
        cnt = 0
    return {
        "source": "ytmusic",
        "kind": "playlist",
        "id": real_id,
        "uri": f"ytm:playlist:{real_id}",
        "name": raw.get("title") or "",
        "sub": desc or "Playlist",
        "cover": "",
        "coverUrl": cover_url,
        "count": cnt,
        "readable": True,
    }


def _norm_album(raw, bid, cover_url):
    artists = _norm_artists(raw.get("artists"))
    sub_parts = [p for p in (raw.get("type"), raw.get("year"), ", ".join(a["name"] for a in artists)) if p]
    return {
        "source": "ytmusic",
        "kind": "album",
        "id": bid,
        "uri": f"ytm:album:{bid}",
        "name": raw.get("title") or "",
        "sub": " · ".join(sub_parts) or "Album",
        "year": str(raw.get("year") or ""),
        "playlistId": raw.get("playlistId") or raw.get("audioPlaylistId") or "",
        "cover": "",
        "coverUrl": cover_url,
        "readable": True,
    }


def _norm_artist(raw, bid, cover_url):
    name = raw.get("artist") or raw.get("title") or ""
    if not name and isinstance(raw.get("artists"), list) and raw["artists"]:
        name = raw["artists"][0].get("name") or ""
    return {
        "source": "ytmusic",
        "kind": "artist",
        "id": bid,
        "uri": f"ytm:artist:{bid}",
        "name": name,
        "sub": raw.get("subscribers") or "Artist",
        "cover": "",
        "coverUrl": cover_url,
        "readable": True,
    }


def _norm_item(raw):
    """Normalize a generic YTM shelf/search/library item into track | playlist | album | artist.

    Search results carry resultType, which decides; shelf and library items don't, so they fall back
    to id prefixes. Albums also carry an OLAK5uy_ playlistId, so the album check runs before the
    playlist one. Podcasts and episodes are dropped (they can't be played as music)."""
    if not isinstance(raw, dict):
        return None
    rtype = (raw.get("resultType") or "").lower()
    if rtype in _SKIP_TYPES or raw.get("videoType") == "MUSIC_VIDEO_TYPE_PODCAST_EPISODE" or raw.get("podcastId"):
        return None

    pid = raw.get("playlistId") or ""
    bid = raw.get("browseId") or ""
    if bid.startswith(_SKIP_BROWSE):
        return None
    cover_url = _pick_thumb(raw.get("thumbnails"))

    if rtype in ("song", "video") or (not rtype and raw.get("videoId")):
        return _norm_track(raw)

    if rtype == "album" or bid.startswith("MPREb_"):
        return _norm_album(raw, bid, cover_url) if bid else None

    if rtype == "artist" or bid.startswith("UC"):
        if not bid and isinstance(raw.get("artists"), list) and raw["artists"]:
            bid = raw["artists"][0].get("id") or ""
        return _norm_artist(raw, bid, cover_url) if bid else None

    if rtype == "playlist" or pid or bid.startswith("VL") or bid.startswith("RD"):
        real_id = pid or (bid[2:] if bid.startswith("VL") else bid)
        return _norm_playlist(raw, real_id, cover_url) if real_id else None

    if raw.get("videoId"):
        return _norm_track(raw)
    return None


# ---- Operations ----

def op_home(req):
    limit = int(req.get("limit") or 6)
    raw_shelves = _ytm.get_home(limit=limit) or []
    shelves = []
    all_items = []
    for sh in raw_shelves:
        title = sh.get("title") or ""
        if "podcast" in title.lower() or "episode" in title.lower():
            continue
        items = []
        for c in sh.get("contents") or []:
            ni = _norm_item(c)
            if ni:
                items.append(ni)
                all_items.append(ni)
        if items:
            shelves.append({"title": title, "items": items})
    _queue_covers(all_items)
    return {"shelves": shelves}


def op_explore(_req):
    moods_raw = _ytm.get_mood_categories() or {}
    moods = []
    for section, entries in moods_raw.items():
        items = [{"title": e.get("title") or "", "params": e.get("params") or ""} for e in (entries or []) if e.get("params")]
        if items:
            moods.append({"section": section, "items": items})

    return {"moods": moods, "forYou": _for_you()}


def _top_artists(n=14):
    """Rank artist channels by your history, liked songs and subscriptions."""
    score = {}
    played = set()

    def add(arts, w):
        for ar in arts or []:
            aid = ar.get("id") or ""
            if aid.startswith("UC"):
                score[aid] = score.get(aid, 0) + w

    jobs = {"history": lambda: _ytm.get_history() or [],
            "liked": lambda: (_ytm.get_liked_songs(limit=300) or {}).get("tracks") or [],
            "subs": lambda: _ytm.get_library_subscriptions(limit=200) or []}
    with ThreadPoolExecutor(max_workers=3) as pool:
        futs = {k: pool.submit(f) for k, f in jobs.items()}
        got = {}
        for k, f in futs.items():
            try:
                got[k] = f.result()
            except Exception:
                got[k] = []
    for t in got["history"]:
        add(t.get("artists"), 2)
        if t.get("videoId"):
            played.add(t["videoId"])
    for t in got["liked"]:
        add(t.get("artists"), 1)
        if t.get("videoId"):
            played.add(t["videoId"])
    subs = set()
    for sub in got["subs"]:
        bid = sub.get("browseId") or ""
        if bid.startswith("UC"):
            subs.add(bid)
            score[bid] = score.get(bid, 0) + 3
    top = sorted(score, key=lambda k: -score[k])[:n]
    return top, score, played, subs, got["history"], got["liked"]


def _months_ago(label):
    """History groups songs under "Today", "Last week", "September 2026"..."""
    try:
        t = time.strptime(label or "", "%B %Y")
    except ValueError:
        return 0
    now = time.localtime()
    return (now.tm_year - t.tm_year) * 12 + now.tm_mon - t.tm_mon


def _rediscover(history, liked, n=16):
    """Songs you played 3+ months ago and haven't since, mixed with liked
    songs missing from your recent history. Reshuffled once a day."""
    recent = set()
    old = []
    for t in history:
        vid = t.get("videoId")
        if not vid:
            continue
        if _months_ago(t.get("played")) < 3:
            recent.add(vid)
        elif vid not in recent:
            old.append(t)
    in_history = {t.get("videoId") for t in history}
    # Skip the newest likes: you liked those recently, so they aren't forgotten.
    forgotten = [t for t in liked[50:] if t.get("videoId") and t["videoId"] not in in_history]
    rng = random.Random(time.strftime("%Y-%m-%d"))
    rng.shuffle(old)
    rng.shuffle(forgotten)
    out, seen = [], set()
    for i in range(max(len(old), len(forgotten))):
        for src in (old, forgotten):
            if i < len(src) and len(out) < n:
                t = _norm_track(src[i])
                key = (t or {}).get("title", "").casefold()
                if t and t["id"] not in seen and key not in seen:
                    seen.update((t["id"], key))
                    out.append(t)
    return out


def _for_you():
    """Explore shelves from your own listening: new releases and unplayed
    popular songs from your top artists, and artists related to them."""
    out = {"fresh": [], "deepCuts": [], "rediscover": [], "artists": []}
    if not _signed_in:
        return out
    top, score, played, subs, history, liked = _top_artists()
    out["rediscover"] = _rediscover(history, liked)
    if not top:
        return out

    def artist(aid):
        try:
            return aid, _ytm.get_artist(aid) or {}
        except Exception:
            return aid, {}

    with ThreadPoolExecutor(max_workers=6) as pool:
        pages = list(pool.map(artist, top))

    year = time.localtime().tm_year
    fresh, cuts, related = [], [], {}
    known = set(score)
    for rank, (aid, page) in enumerate(pages):
        k = 0
        for key in ("singles", "albums"):
            for raw in (page.get(key) or {}).get("results") or []:
                try:
                    y = int(raw.get("year") or 0)
                except ValueError:
                    y = 0
                if y >= year - 1:
                    ni = _norm_item(raw)
                    if ni:
                        if not ni.get("artist"):
                            ni["artist"] = page.get("name") or ""
                        fresh.append((-y, k, rank, ni))
                        k += 1
        n = 0
        for raw in (page.get("songs") or {}).get("results") or []:
            vid = raw.get("videoId")
            if not vid or vid in played:
                continue
            nt = _norm_track(raw)
            if nt:
                cuts.append((n, rank, nt))
                n += 1
                if n >= 3:
                    break
        for raw in (page.get("related") or {}).get("results") or []:
            bid = raw.get("browseId") or ""
            if not bid or bid in known or bid in subs:
                continue
            ent = related.setdefault(bid, [0, rank, raw])
            ent[0] += 1

    # Newest year first; within a year, round-robin so one prolific artist
    # can't fill the shelf. Same-titled album/EP pairs collapse to one.
    seen = set()
    for _y, _k, _r, ni in sorted(fresh, key=lambda x: (x[0], x[1], x[2])):
        key = (ni.get("title") or ni.get("name") or "").casefold()
        if ni["id"] not in seen and key not in seen:
            seen.update((ni["id"], key))
            out["fresh"].append(ni)
    out["fresh"] = out["fresh"][:16]
    # Round-robin: each artist's best unplayed song before anyone's second.
    seen = set()
    for _n, _r, t in sorted(cuts, key=lambda x: (x[0], x[1])):
        key = (t.get("title") or "").casefold()
        if t["id"] not in seen and key not in seen:
            seen.update((t["id"], key))
            out["deepCuts"].append(t)
    out["deepCuts"] = out["deepCuts"][:12]
    for bid, (cnt, rank, raw) in sorted(related.items(), key=lambda kv: (-kv[1][0], kv[1][1]))[:16]:
        ni = _norm_item(dict(raw, resultType="artist"))
        if ni:
            out["artists"].append(ni)
    _queue_covers(out["fresh"] + out["deepCuts"] + out["rediscover"] + out["artists"])
    return out


def op_mood_playlists(req):
    params = req.get("params") or ""
    if not params:
        return {"items": []}
    raw = _ytm.get_mood_playlists(params) or []
    items = [ni for r in raw if (ni := _norm_item(r))]
    _queue_covers(items)
    return {"items": items}


def op_library(_req):
    if not _signed_in:
        return {"error": "signed_out", "playlists": [], "liked": [], "albums": [], "subscriptions": []}
    all_items = []
    playlists = []
    liked = []
    albums = []
    subscriptions = []

    try:
        for p in _ytm.get_library_playlists(limit=None) or []:
            ni = _norm_item(p)
            if ni and ni["id"] != "LM":
                ni["mine"] = True
                playlists.append(ni)
                all_items.append(ni)
    except Exception:
        pass

    try:
        lk = _ytm.get_liked_songs(limit=5000) or {}
        for t in lk.get("tracks") or []:
            nt = _norm_track(t)
            if nt:
                nt["liked"] = True
                liked.append(nt)
                all_items.append(nt)
    except Exception:
        pass

    try:
        for a in _ytm.get_library_albums(limit=1000) or []:
            ni = _norm_item(a)
            if ni:
                albums.append(ni)
                all_items.append(ni)
    except Exception:
        pass

    try:
        for s in _ytm.get_library_subscriptions(limit=1000) or []:
            ni = _norm_item(s)
            if ni:
                subscriptions.append(ni)
                all_items.append(ni)
    except Exception:
        pass

    _queue_covers(all_items)
    return {
        "playlists": playlists,
        "liked": liked,
        "albums": albums,
        "subscriptions": subscriptions,
    }


def op_search(req):
    q = (req.get("q") or "").strip()
    if not q:
        return {"topResult": None, "tracks": [], "albums": [], "artists": [], "playlists": []}
    filt = req.get("filter") or None
    limit = int(req.get("limit") or 20)
    raw = _ytm.search(q, filter=filt, limit=limit) or []
    top_result = None
    tracks, videos, albums, artists, playlists = [], [], [], [], []
    all_items = []

    for r in raw:
        cat = (r.get("category") or "").lower()
        ni = _norm_item(r)
        if not ni:
            continue
        all_items.append(ni)
        if cat == "top result" and top_result is None:
            top_result = ni
            continue
        k = ni["kind"]
        if k == "track":
            (videos if (r.get("resultType") or "").lower() == "video" else tracks).append(ni)
        elif k == "album":
            albums.append(ni)
        elif k == "artist":
            artists.append(ni)
        elif k == "playlist":
            playlists.append(ni)

    _queue_covers(all_items)
    return {
        "topResult": top_result,
        "tracks": tracks + videos,
        "albums": albums,
        "artists": artists,
        "playlists": playlists,
    }


def op_playlist(req):
    pid = req.get("id") or ""
    # limit 0: the whole playlist
    limit = int(req.get("limit") if req.get("limit") is not None else 100) or None
    if pid == "LM":
        data = _ytm.get_liked_songs(limit=limit or 5000) or {}
    else:
        data = _ytm.get_playlist(pid, limit=limit) or {}
    cover_url = _pick_thumb(data.get("thumbnails"))
    tracks = []
    for t in data.get("tracks") or []:
        nt = _norm_track(t, fallback_cover=cover_url)
        if nt:
            if pid == "LM":
                nt["liked"] = True
            tracks.append(nt)
    author = data.get("author")
    author_name = author.get("name", "") if isinstance(author, dict) else (str(author or ""))
    detail = {
        "source": "ytmusic",
        "kind": "playlist",
        "id": pid,
        "uri": f"ytm:playlist:{pid}",
        "name": data.get("title") or ("Liked Songs" if pid == "LM" else "Playlist"),
        "desc": data.get("description") or "",
        "author": author_name,
        "cover": "",
        "coverUrl": cover_url,
        "total": int(data.get("trackCount") or len(tracks)),
        "mine": bool(data.get("owned")) or pid == "LM",
        "tracks": tracks,
    }
    _queue_covers([detail] + tracks)
    return {"detail": detail}


def op_album(req):
    bid = req.get("id") or ""
    data = _ytm.get_album(bid) or {}
    cover_url = _pick_thumb(data.get("thumbnails"))
    title = data.get("title") or ""
    artists = _norm_artists(data.get("artists"))
    author_name = ", ".join(a["name"] for a in artists)
    tracks = []
    for t in data.get("tracks") or []:
        nt = _norm_track(t, fallback_album=title, fallback_album_id=bid, fallback_cover=cover_url)
        if nt:
            if not nt["artists"] and artists:
                nt["artists"] = artists
                nt["artist"] = author_name
            tracks.append(nt)
    detail = {
        "source": "ytmusic",
        "kind": "album",
        "id": bid,
        "uri": f"ytm:album:{bid}",
        "name": title,
        "desc": data.get("description") or "",
        "author": author_name,
        "artists": artists,
        "year": str(data.get("year") or ""),
        "cover": "",
        "coverUrl": cover_url,
        "total": int(data.get("trackCount") or len(tracks)),
        "mine": False,
        "tracks": tracks,
    }
    _queue_covers([detail] + tracks)
    return {"detail": detail}


def op_artist(req):
    cid = req.get("id") or ""
    data = _ytm.get_artist(cid) or {}
    cover_url = _pick_thumb(data.get("thumbnails"))
    popular = []
    albums = []
    singles = []
    related = []

    songs_sec = data.get("songs") or {}
    for t in songs_sec.get("results") or []:
        nt = _norm_track(t)
        if nt:
            popular.append(nt)

    for sec_key, dst in (("albums", albums), ("singles", singles), ("related", related)):
        sec = data.get(sec_key) or {}
        for item in sec.get("results") or []:
            ni = _norm_item(item)
            if ni:
                dst.append(ni)

    artist_obj = {
        "source": "ytmusic",
        "kind": "artist",
        "id": cid,
        "uri": f"ytm:artist:{cid}",
        "name": data.get("name") or "",
        "desc": data.get("description") or "",
        "subscribers": data.get("subscribers") or "",
        "subscribed": bool(data.get("subscribed")),
        "cover": "",
        "coverUrl": cover_url,
        "popular": popular,
        "albums": albums,
        "singles": singles,
        "related": related,
    }
    _queue_covers([artist_obj] + popular + albums + singles + related)
    return {"artist": artist_obj}


def op_watch(req):
    vid = req.get("videoId") or None
    pid = req.get("playlistId") or None
    radio = bool(req.get("radio", True))
    limit = int(req.get("limit") or 25)
    data = _ytm.get_watch_playlist(videoId=vid, playlistId=pid, limit=limit, radio=radio) or {}
    tracks = []
    for t in data.get("tracks") or []:
        nt = _norm_track(t)
        if nt:
            tracks.append(nt)
    _queue_covers(tracks)
    return {"tracks": tracks, "playlistId": data.get("playlistId") or ""}


def op_like(req):
    if not _signed_in:
        return {"error": "signed_out"}
    vid = req.get("videoId") or ""
    on = bool(req.get("on"))
    _ytm.rate_song(vid, "LIKE" if on else "INDIFFERENT")
    return {"ok": True, "videoId": vid, "liked": on}


def op_subscribe(req):
    if not _signed_in:
        return {"error": "signed_out"}
    cid = req.get("channelId") or ""
    on = bool(req.get("on"))
    if on:
        _ytm.subscribe_artists([cid])
    else:
        _ytm.unsubscribe_artists([cid])
    return {"ok": True, "channelId": cid, "subscribed": on}


def op_playlist_create(req):
    if not _signed_in:
        return {"error": "signed_out"}
    title = (req.get("title") or "").strip()
    desc = req.get("desc") or ""
    privacy = req.get("privacy") or "PRIVATE"
    vids = req.get("videoIds") or None
    res = _ytm.create_playlist(title, desc, privacy_status=privacy, video_ids=vids)
    pid = res if isinstance(res, str) else (res.get("id") if isinstance(res, dict) else "")
    return {"ok": bool(pid), "id": pid}


def op_playlist_add(req):
    if not _signed_in:
        return {"error": "signed_out"}
    pid = req.get("playlistId") or ""
    vids = req.get("videoIds") or []
    dups = bool(req.get("duplicates", False))
    res = _ytm.add_playlist_items(pid, videoIds=vids, duplicates=dups)
    ok = res == "STATUS_SUCCEEDED" or (isinstance(res, dict) and res.get("status") == "STATUS_SUCCEEDED")
    return {"ok": ok, "raw": res if not ok else None}


def op_playlist_remove(req):
    if not _signed_in:
        return {"error": "signed_out"}
    pid = req.get("playlistId") or ""
    items = req.get("items") or []
    res = _ytm.remove_playlist_items(pid, items)
    ok = res == "STATUS_SUCCEEDED" or (isinstance(res, dict) and res.get("status") == "STATUS_SUCCEEDED")
    return {"ok": ok}


def op_playlist_edit(req):
    if not _signed_in:
        return {"error": "signed_out"}
    pid = req.get("playlistId") or ""
    title = req.get("title")
    desc = req.get("desc")
    res = _ytm.edit_playlist(pid, title=title, description=desc)
    ok = res == "STATUS_SUCCEEDED" or (isinstance(res, dict) and res.get("status") == "STATUS_SUCCEEDED")
    return {"ok": ok}


def op_playlist_delete(req):
    if not _signed_in:
        return {"error": "signed_out"}
    pid = req.get("playlistId") or ""
    res = _ytm.delete_playlist(pid)
    ok = res == "STATUS_SUCCEEDED" or (isinstance(res, dict) and res.get("status") == "STATUS_SUCCEEDED")
    return {"ok": ok}


_YDL_BASE = {
    "quiet": True,
    "no_warnings": True,
    # Opus (251, or Premium 774) beats the 128k AAC (140) at a similar bitrate; AAC is the fallback
    "format": "bestaudio[acodec=opus]/bestaudio[ext=m4a]/bestaudio[acodec!=none]/bestaudio/best",
    "noplaylist": True,
    "skip_download": True,
}
# YouTube Music's own web client answers ~2 s sooner than yt-dlp's default set; the default set is the fallback
_FAST_CLIENT = {"youtube": {"player_client": ["web_music"]}}


def _ydl(fast):
    """This thread's yt-dlp, made again when the cookie file changed (a reauth)."""
    try:
        cookie_mtime = os.path.getmtime(COOKIE_FILE)
    except OSError:
        cookie_mtime = 0
    key = "fast" if fast else "full"
    cur = getattr(_ydl_local, key, None)
    if cur and cur[0] == cookie_mtime:
        return cur[1]
    opts = dict(_YDL_BASE, logger=_QuietLogger())
    if cookie_mtime:
        opts["cookiefile"] = COOKIE_FILE
    if fast:
        opts["extractor_args"] = _FAST_CLIENT
    ydl = yt_dlp.YoutubeDL(opts)
    setattr(_ydl_local, key, (cookie_mtime, ydl))
    return ydl


def _extract(vid):
    url = f"https://music.youtube.com/watch?v={vid}"
    try:
        info = _ydl(True).extract_info(url, download=False)
        if info and info.get("url"):
            return info
    except Exception:
        pass
    return _ydl(False).extract_info(url, download=False)


def op_stream(req):
    vid = req.get("videoId") or ""
    if not vid:
        return {"error": "missing_video_id"}
    with _stream_lock:
        ev = _stream_inflight.get(vid)
        mine = ev is None
        if mine:
            ev = _stream_inflight[vid] = threading.Event()
    if not mine:
        ev.wait(30)
    try:
        return _stream(vid)
    finally:
        if mine:
            with _stream_lock:
                _stream_inflight.pop(vid, None)
            ev.set()


def _stream(vid):
    os.makedirs(STREAMS_DIR, mode=0o700, exist_ok=True)
    cache_file = os.path.join(STREAMS_DIR, f"{vid}.json")
    now = time.time()
    if os.path.exists(cache_file):
        try:
            with open(cache_file, "r", encoding="utf-8") as f:
                cached = json.load(f)
            if now - cached.get("at", 0) < STREAM_TTL and cached.get("url"):
                return cached
        except Exception:
            pass

    info = _extract(vid)
    if not info or not info.get("url"):
        return {"error": "stream_unavailable", "videoId": vid}

    res = {
        "videoId": vid,
        "url": info["url"],
        "ext": info.get("ext") or "",
        "abr": info.get("abr") or 0,
        "duration": int(info.get("duration") or 0),
        "title": info.get("title") or "",
        "headers": info.get("http_headers") or {},
        "at": now,
    }
    try:
        tmp = cache_file + f".part.{threading.get_ident()}"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(res, f)
        os.replace(tmp, cache_file)
    except OSError:
        pass
    return res


def op_history(req):
    """Adds a song to the account's YouTube Music history (what the website does when a song plays)."""
    if not _signed_in:
        return {"error": "signed_out"}
    vid = req.get("videoId") or ""
    if not vid:
        return {"error": "missing_video_id"}
    song = _ytm.get_song(vid)
    if not (song.get("playbackTracking") or {}).get("videostatsPlaybackUrl"):
        return {"error": "no_tracking"}
    res = _ytm.add_history_item(song)
    return {"ok": res.status_code == 204, "videoId": vid}


def op_accounts(_req):
    hdrs = _read_browser_cookies()
    if not hdrs:
        return {"error": "signed_out"}
    base = YTMusic(auth=hdrs)
    resp = base._send_request("account/accounts_list", {})
    found = []

    def walk(obj):
        if isinstance(obj, dict):
            if "accountItem" in obj:
                it = obj["accountItem"]
                name = "".join(r.get("text", "") for r in (it.get("accountName") or {}).get("runs", []))
                handle = "".join(r.get("text", "") for r in (it.get("channelHandle") or {}).get("runs", []))
                byline = "".join(r.get("text", "") for r in (it.get("accountByline") or {}).get("runs", []))
                toks = (it.get("serviceEndpoint") or {}).get("selectActiveIdentityEndpoint", {}).get("supportedTokens", [])
                pid = ""
                for t in toks:
                    if isinstance(t, dict) and "pageIdToken" in t:
                        pid = str((t["pageIdToken"] or {}).get("pageId") or "")
                        break
                found.append({
                    "name": name,
                    "handle": handle,
                    "byline": byline,
                    "pageId": pid,
                    "selected": pid == _page_id,
                })
            for v in obj.values():
                walk(v)
        elif isinstance(obj, list):
            for v in obj:
                walk(v)

    walk(resp)
    return {"accounts": found, "pageId": _page_id}


def op_reauth(req):
    page_id = req.get("pageId") if "pageId" in req else None
    init_ytm(page_id=page_id)
    return {
        "ok": True,
        "signedIn": _signed_in,
        "userName": _user_name,
        "handle": _user_handle,
        "pageId": _page_id,
    }


OPS = {
    "home": op_home,
    "explore": op_explore,
    "mood_playlists": op_mood_playlists,
    "library": op_library,
    "search": op_search,
    "playlist": op_playlist,
    "album": op_album,
    "artist": op_artist,
    "watch": op_watch,
    "like": op_like,
    "subscribe": op_subscribe,
    "playlist_create": op_playlist_create,
    "playlist_add": op_playlist_add,
    "playlist_remove": op_playlist_remove,
    "playlist_edit": op_playlist_edit,
    "playlist_delete": op_playlist_delete,
    "stream": op_stream,
    "history": op_history,
    "accounts": op_accounts,
    "reauth": op_reauth,
}


def _handle(req):
    rid = req.get("reqId") if "reqId" in req else req.get("id")
    op = req.get("op") or ""
    fn = OPS.get(op)
    if not fn:
        send({"reqId": rid, "id": rid, "error": f"unknown op: {op}"})
        return
    try:
        res = filter_blocked(fn(req))
        if not isinstance(res, dict):
            res = {"result": res}
        res["reqId"] = rid
        res["id"] = rid
        send(res)
    except Exception as e:
        send({"reqId": rid, "id": rid, "error": str(e)})


def main():
    init_ytm()
    send({
        "ready": True,
        "signedIn": _signed_in,
        "userName": _user_name,
        "handle": _user_handle,
        "pageId": _page_id,
    })
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except json.JSONDecodeError:
            continue
        pool = _stream_pool if req.get("op") == "stream" else _work_pool
        pool.submit(_handle, req)


if __name__ == "__main__":
    main()
