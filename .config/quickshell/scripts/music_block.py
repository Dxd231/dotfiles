"""Blocked-music filter shared by scripts/spotify.py and scripts/ytmusic.py.

Neither service marks AI-made music, so two rules decide:
  - keywords in a title, artist or channel name ("AI cover", "Suno AI", "(AI)", "AIカバー"...);
  - the user's block list: `blocked` in $XDG_STATE_HOME/quickshell/music.json (Services/Music.qml
    writes it), entries {"name": str, "ids": [artist/channel ids]}; a name blocks on every source.
filter_blocked(obj) walks a reply and drops every item dict that matches, from every list in it.
"""

import json
import os
import re
import threading

PREFS = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"),
                     "quickshell", "music.json")

# "AI"/"Ai" stays case-sensitive: "ai" (愛) is common in Japanese titles and names.
_AI_RE = re.compile(
    r"\b(?:AI|Ai)[\s\-_]*(?i:covers?|generated|music|songs?|versions?|vocals?|voice|remix|remake|made|art"
    r"|singer|band|ballad|rap|lyrics|style)\b"
    r"|(?i:\b(?:made|generated|created|produced|composed)\s+(?:with|by|using)\s+AI\b)"
    r"|[(\[【「]\s*(?:AI|Ai)\s*[)\]】」]"
    r"|(?:AI|Ai)\s*(?:カバー|歌ってみた|生成|ソング|作曲|音楽)"
    r"|(?i:\b(?:suno|udio)(?:\s*ai\b|\.com|\s+v\d)|#(?:suno|udio)\b|#ai(?:music|cover|generated|song)\b)")

_lock = threading.Lock()
_cache = {"mtime": None, "names": set(), "ids": set()}


def _load():
    try:
        mtime = os.stat(PREFS).st_mtime
    except OSError:
        mtime = 0
    with _lock:
        if mtime != _cache["mtime"]:
            names, ids = set(), set()
            try:
                with open(PREFS) as f:
                    for e in json.load(f).get("blocked") or []:
                        if e.get("name"):
                            names.add(e["name"].casefold())
                        ids.update(i for i in e.get("ids") or [] if i)
            except (OSError, ValueError, AttributeError):
                pass
            _cache.update(mtime=mtime, names=names, ids=ids)
        return _cache["names"], _cache["ids"]


def _artists(d):
    """(names, ids) of an item's artists, whatever the worker's shape."""
    names, ids = [], []
    for key in ("artists", "artistObjs"):
        for a in d.get(key) or []:
            if isinstance(a, dict):
                names.append(a.get("name") or "")
                ids.append(a.get("id") or "")
            elif isinstance(a, str):
                names.append(a)
    for key in ("artist", "artistName", "author", "channel"):
        v = d.get(key)
        if isinstance(v, str) and v:
            names.append(v)
            names.extend(p.strip() for p in v.split(","))
    for key in ("artistId", "channelId"):
        if d.get(key):
            ids.append(d[key])
    if d.get("kind") == "artist" or str(d.get("uri") or "").startswith("spotify:artist:"):
        names.append(d.get("name") or "")
        ids.append(d.get("id") or "")
    return [n for n in names if n], [i for i in ids if i]


def is_blocked(d, lists=None):
    if not isinstance(d, dict) or not (d.get("uri") or d.get("videoId") or d.get("kind")):
        return False
    bnames, bids = lists or _load()
    names, ids = _artists(d)
    if bids and any(i in bids for i in ids):
        return True
    if bnames and any(n.casefold() in bnames for n in names):
        return True
    text = " ".join([d.get("title") or "", d.get("name") or "", d.get("album") or ""] + names)
    return bool(_AI_RE.search(text))


def filter_blocked(obj, lists=None):
    lists = lists or _load()
    if isinstance(obj, list):
        return [filter_blocked(x, lists) for x in obj if not is_blocked(x, lists)]
    if isinstance(obj, dict):
        return {k: filter_blocked(v, lists) for k, v in obj.items()}
    return obj
