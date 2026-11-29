#!/usr/bin/env python3
"""TV's own games library (tv/Services/TvGames.qml): browse a folder, find the game's exe, match it online, keep it.

One JSON object per line on stdin, one per line on stdout. The first line out is {"ready": true, "keys": {...}}.
Replies carry the request's id: {"id", "ok": true, "data"} or {"id", "ok": false, "error"}. Requests run in a
thread pool; this script is the only writer of the library file.

  {"op": "list"}                         -> {games: [game]}
  {"op": "ls", "path"}                   -> {path, parent, entries: [{name, path, dir, game}]}   game = holds an exe
  {"op": "detect", "dir"}                -> {dir, title, exes: [{path, rel, kind: wine|native, score, icon}], clear,
                                             installer, lutris}   clear = the top exe is a safe pick; installer =
                                             only setup/installer exes (a repack not installed yet); lutris = slug
                                             of the Lutris game already in this folder, else ""; icon = the exe's
                                             own icon (a PNG under the cache's _exe/), "" when it has none
  {"op": "match", "title", "exe"?}       -> {candidates: [cand], missing: [source], auto: cand|null}
                                             auto = a clear pick (Touhou table, or the one exact title)
  {"op": "add", "dir", "exe", "kind", "title", "match"?: cand}       -> {game}
  {"op": "refetch", "gid", "match"?: cand}                            -> {game}   new match / fresh metadata
  {"op": "update", "gid", "fields": {exe?, kind?, prefix?, proton?, gamescope?, title?}} -> {game}
  {"op": "played", "gid", "seconds", "at"}                            -> {game}   add a run's playtime
  {"op": "remove", "gid"}                -> {}   the entry + its art cache only; the game's files are never touched
  {"op": "keys"}                         -> {igdb, sgdb, igdbId, igdbSecret, sgdbKey: bool}   which keys are set
  {"op": "setKeys", "igdbId"?, "igdbSecret"?, "sgdbKey"?}  -> as keys   "" clears one
  {"op": "testKeys"}                     -> {igdb: "ok"|"missing"|<error>, sgdb: ...}
  {"op": "artOptions", "gid", "kind"}    -> {options: [{url, thumb, w, h, style, source: sgdb|vndb|igdb|exe}], current}
  {"op": "setArt", "gid", "kind", "url"} -> {game}   that one picture, pinned (a refetch with the same match keeps it);
                                                     url "auto" unpins and fetches the automatic pick again
  {"op": "backfill"}                     -> {updated: [gid]}   fills empty, unpinned art kinds of every game

cand = {source: touhou|vndb|igdb|none, id, title, alttitle, year, cover}
game = {id, title, jp, dir, exe, kind, prefix, proton, gamescope, added, last, seconds, source, sourceId,
        meta {summary, genres[], developer, released}, art {cover, hero, logo, icon, shots[]}, artPinned {kind: true}, artUrl {kind: picked url},
        sgdbId}  (art = local paths or ""; kind = cover|hero|logo|icon)

Sources (checked 2026-11-15):
- Touhou table (touhou.json): mainline thNN games, matched from the exe (th18.exe, "th06 (thpatch-en).exe") or a
  "Touhou 15.5" title. Exact, offline.
- VNDB kana, no key: POST https://api.vndb.org/kana/vn {"filters": ["search", "=", q] | ["id", "=", id], "fields"}.
- IGDB v4: POST https://api.igdb.com/v4/games, Apicalypse body (`search "q"; fields ...; limit n;`), headers
  Client-ID + Authorization: Bearer <app token>; token from POST https://id.twitch.tv/oauth2/token
  (client_id, client_secret, grant_type=client_credentials). 4 req/s. Images
  https://images.igdb.com/igdb/image/upload/t_<size>/<image_id>.jpg (cover_big_2x, 1080p).
- SteamGridDB v2, art only: https://www.steamgriddb.com/api/v2, Authorization: Bearer <key>;
  /search/autocomplete/<q>, /grids/game/<id>?dimensions=600x900, /heroes/game/<id>, /logos/game/<id>,
  /icons/game/<id> (nsfw=false, humor=false); replies {success, data: [{url, thumb, width, height, style, mime}]}.
  Icons come as .ico (mimes=image/png finds none, checked 2026-11-16): the largest frame is kept as a PNG.
- Exe icons (wine games, the fallback): wrestool -x -t 14 (group icons) + icotool, from icoutils.

Files: <state>/quickshell/tv-games.json (library), <state>/quickshell/tv-games-keys.json (mode 0600, kept out of
the dotfiles), <cache>/quickshell/tv/games/<id>/ (art as <kind>-<url hash>.<ext>, so a swapped picture never hits
Qt's image cache; also last.log from game_run.sh).
"""
import concurrent.futures
import difflib
import hashlib
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "quickshell")
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "quickshell", "tv", "games")
LIB = os.path.join(STATE, "tv-games.json")
KEYS = os.path.join(STATE, "tv-games-keys.json")
LUTRIS = os.path.expanduser("~/.local/share/lutris")
UA = "quickshell-tv-games/1.0 (personal desktop shell)"

_out = threading.Lock()
_lib = threading.Lock()
_tok = threading.Lock()
_work = concurrent.futures.ThreadPoolExecutor(max_workers=4)


class Fail(Exception):
    pass


# ---- files ----

def _read(path, default):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def _write(path, obj, mode=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False, indent=1)
    if mode is not None:
        os.chmod(tmp, mode)
    os.replace(tmp, path)


def _games():
    return _read(LIB, {"games": []}).get("games", [])


def _save(games):
    _write(LIB, {"version": 1, "games": games})


def _keys():
    return _read(KEYS, {})


# ---- http ----

def _http(url, data=None, headers=None, timeout=15, raw=False):
    h = {"User-Agent": UA}
    h.update(headers or {})
    if isinstance(data, (dict, list)):
        data = json.dumps(data).encode()
        h.setdefault("Content-Type", "application/json")
    elif isinstance(data, str):
        data = data.encode()
    req = urllib.request.Request(url, data=data, headers=h, method="POST" if data is not None else "GET")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            body = r.read()
    except urllib.error.HTTPError as e:
        raise Fail("http %d from %s" % (e.code, urllib.parse.urlparse(url).netloc))
    except (urllib.error.URLError, OSError) as e:
        raise Fail("offline: %s" % getattr(e, "reason", e))
    return body if raw else json.loads(body)


ART_KINDS = ("cover", "hero", "logo", "icon")


def _download(url, folder, name):
    """url -> <folder>/<name>-<hash>.<ext>, "" on failure. An .ico becomes a PNG of its largest frame."""
    if not url:
        return ""
    ext = os.path.splitext(urllib.parse.urlparse(url).path)[1].lower()
    if ext not in (".jpg", ".jpeg", ".png", ".webp", ".ico"):
        ext = ".jpg"
    dest = os.path.join(folder, "%s-%s%s" % (name, hashlib.sha1(url.encode()).hexdigest()[:8], ext))
    final = dest[:-4] + ".png" if ext == ".ico" else dest
    if os.path.isfile(final):
        return final
    try:
        body = _http(url, raw=True, timeout=30)
    except Fail:
        return ""
    os.makedirs(folder, exist_ok=True)
    with open(dest + ".part", "wb") as f:
        f.write(body)
    os.replace(dest + ".part", dest)
    if ext == ".ico":
        final = _ico_png(dest, final)[0]
        os.remove(dest)
    return final


def _ico_png(src, out):
    """The largest frame of an .ico as a PNG -> (path, width); ("", 0) when none is 32 px or more."""
    try:
        lst = subprocess.run(["icotool", "-l", src], capture_output=True, text=True, timeout=10).stdout
    except (OSError, subprocess.TimeoutExpired):
        return "", 0
    best = None
    for line in lst.splitlines():
        m = re.search(r"--icon --index=(\d+) --width=(\d+)", line)
        if not m:
            continue
        bd = re.search(r"--bit-depth=(\d+)", line)
        key = (int(m[2]) or 256, int(bd[1]) if bd else 0)
        if best is None or key > best[0]:
            best = (key, m[1])
    if not best or best[0][0] < 32:
        return "", 0
    try:
        subprocess.run(["icotool", "-x", "-i", best[1], "-o", out + ".part", src], capture_output=True, timeout=10)
    except (OSError, subprocess.TimeoutExpired):
        return "", 0
    if not os.path.isfile(out + ".part"):
        return "", 0
    os.replace(out + ".part", out)
    return out, best[0][0]


def exe_icon(exe, folder):
    """The exe's largest group icon as <folder>/icon-exe-<hash>.png, "" when it has none."""
    if not exe or not os.path.isfile(exe):
        return ""
    st = os.stat(exe)
    out = os.path.join(folder, "icon-exe-%s.png" % hashlib.sha1(("%s:%d" % (exe, st.st_mtime)).encode()).hexdigest()[:8])
    if os.path.isfile(out):
        return out
    os.makedirs(folder, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=folder) as tmp:
        try:
            subprocess.run(["wrestool", "-x", "-t", "14", "-o", tmp, exe], capture_output=True, timeout=30)
        except (OSError, subprocess.TimeoutExpired):
            return ""
        best, width = "", 0
        for n in sorted(os.listdir(tmp)):
            p, w = _ico_png(os.path.join(tmp, n), os.path.join(tmp, n + ".png"))
            if w > width:
                best, width = p, w
        if not best:
            return ""
        os.replace(best, out)
    return out


def _prune(folder, art):
    """Removes art files no longer referenced by `art` (last.log stays)."""
    keep = {art.get(k) for k in ART_KINDS} | set(art.get("shots") or [])
    for n in os.listdir(folder) if os.path.isdir(folder) else []:
        p = os.path.join(folder, n)
        if n != "last.log" and p not in keep and os.path.isfile(p):
            os.remove(p)


# ---- titles ----

_JUNK = re.compile(r"\[[^\]]*\]|\([^)]*\)|\{[^}]*\}|[-_ .]*(steamrip(\.com)?|fitgirl( repack)?|dodi( repack)?|"
                   r"elamigos|ankergames|gog|repack|portable|multi\d*)\b", re.I)
_VER = re.compile(r"[\s_-]+v?\d+(\.\d+)+[a-z]?\b.*$|[\s_-]+v\d+\w*\b.*$", re.I)


def clean_title(name):
    t = _JUNK.sub(" ", name)
    t = t.replace("_", " ")
    t = _VER.sub("", t)
    t = re.sub(r"\s+", " ", t).strip(" -.")
    return t or name


_TOUHOU = None


def touhou():
    global _TOUHOU
    if _TOUHOU is None:
        _TOUHOU = _read(os.path.join(HERE, "touhou.json"), [])
    return _TOUHOU


def touhou_for(title, exe):
    base = os.path.basename(exe or "").lower()
    m = re.match(r"th(\d{2,3})(?![a-z0-9])", base)
    if m:
        for t in touhou():
            if t["th"] == m.group(1):
                return t
    m = re.search(r"\btouhou\s*(\d{1,2}(?:\.\d)?)\b", title or "", re.I)
    if m:
        for t in touhou():
            if t["n"] == m.group(1):
                return t
    return None


def _touhou_cand(t):
    return {"source": "touhou", "id": "th" + t["th"], "title": "Touhou %s: %s" % (t["n"], t["en"][0].upper() + t["en"][1:]),
            "alttitle": t["jp"], "year": t["year"], "cover": ""}


def slug(title):
    s = re.sub(r"[^a-z0-9]+", "-", title.lower()).strip("-")
    return s or "game"


# ---- browse + detect ----

_SKIP_DIRS = {"thcrap", "_redist", "redist", "_commonredist", "commonredist", "directx", "dotnet", "vcredist",
              "bepinex", "monobleedingedge", "__installer", "_installer", "support", "prereqs", "md5"}
_SKIP_EXE = re.compile(r"unins|setup|install|vc_?redist|dxsetup|dxwebsetup|crashhandler|crashreport|crashpad|"
                       r"(?:^|[\W_])custom(?:[\W_]|$)|vpatch|quicksfv|ue\d?prereq|notification_helper|7za?\b|updater?\b|dotnet|"
                       r"\bconfig\b|launcherhelper|cefprocess|webhelper|easyanticheat|unitycrash|"
                       r"^python|^java|winsetup|register", re.I)
_INSTALLER = re.compile(r"^(setup|install)", re.I)


def _utf8(s):
    """False for a name that isn't UTF-8 on disk (a Shift-JIS manual folder in a Touhou fangame): it can't reach QML
    as a path, so it's left out."""
    try:
        s.encode("utf-8")
        return True
    except UnicodeEncodeError:
        return False


def _is_elf(p):
    try:
        with open(p, "rb") as f:
            return f.read(4) == b"\x7fELF"
    except OSError:
        return False


def _walk(root, depth=4):
    root_depth = root.rstrip("/").count("/")
    for dirpath, dirnames, filenames in os.walk(root):
        d = dirpath.count("/") - root_depth
        dirnames[:] = [n for n in dirnames if n.lower() not in _SKIP_DIRS and not n.startswith(".")] if d < depth else []
        yield dirpath, d, filenames


def _exes(root):
    found, installers = [], 0
    for dirpath, d, files in _walk(root):
        if not _utf8(dirpath):
            continue
        for n in files:
            if not _utf8(n):
                continue
            p = os.path.join(dirpath, n)
            low = n.lower()
            if low.endswith(".exe"):
                if _SKIP_EXE.search(low):
                    installers += bool(_INSTALLER.match(low))
                    continue
                found.append((p, "wine", d))
            elif d <= 2 and (low.endswith((".x86_64", ".appimage")) or low.endswith(".sh") and d == 0
                             or "." not in n and os.access(p, os.X_OK) and _is_elf(p)):
                found.append((p, "native", d))
            if len(found) > 200:
                return found, installers
    return found, installers


def has_game(path):
    """The Game chip on a folder: an exe or .x86_64 at its top, or one folder down when that folder is named like it
    (DELTARUNE-SteamRIP/DELTARUNE/; Games/Minecraft Dungeons II/ is a container, not a game). Deeper ones are tools
    inside other things (mkvmerge.exe in an anime's extras), and a lone AppImage is more often a tool than a game; all
    of them stay pickable with "Use this folder"."""
    own = re.sub(r"\W", "", clean_title(os.path.basename(path.rstrip("/"))).lower())

    def named_like(sub):
        s = re.sub(r"\W", "", clean_title(sub).lower())
        return bool(own and s) and (s in own or own in s or difflib.SequenceMatcher(None, s, own).ratio() >= 0.6)
    try:
        for dirpath, d, files in _walk(path, depth=1):
            if d == 1 and not named_like(os.path.basename(dirpath)):
                continue
            for n in files:
                low = n.lower()
                if low.endswith((".exe", ".x86_64")) and not _SKIP_EXE.search(low):
                    return True
    except OSError:
        pass
    return False


def op_ls(req):
    path = os.path.realpath(os.path.expanduser(req.get("path") or "/mnt/GAME_DISK"))
    if not os.path.isdir(path):
        raise Fail("not a folder")
    out = []
    try:
        names = sorted(os.listdir(path), key=lambda s: s.lower())
    except OSError as e:
        raise Fail(str(e))
    for n in names:
        if n.startswith(".") or not _utf8(n):
            continue
        p = os.path.join(path, n)
        isdir = os.path.isdir(p)
        if not isdir and not n.lower().endswith((".exe", ".x86_64", ".appimage", ".sh")):
            continue
        out.append({"name": n, "path": p, "dir": isdir, "game": isdir and has_game(p)})
    return {"path": path, "parent": os.path.dirname(path) if path != "/" else "", "entries": out}


def _lutris_dirs():
    res = {}
    try:
        db = sqlite3.connect("file:" + LUTRIS + "/pga.db?mode=ro", uri=True)
        rows = db.execute("select slug, directory, configpath from games where installed = 1").fetchall()
    except sqlite3.Error:
        return res
    for s, directory, cfg in rows:
        exe = ""
        try:
            with open(os.path.join(LUTRIS, "games", (cfg or "") + ".yml"), encoding="utf-8") as f:
                m = re.search(r"^\s*exe:\s*(.+)$", f.read(), re.M)
                exe = m.group(1).strip().strip("'\"") if m else ""
        except OSError:
            pass
        for p in (directory, os.path.dirname(exe) if exe else ""):
            if p:
                res[os.path.realpath(os.path.expanduser(p))] = s
    return res


def op_detect(req):
    root = os.path.realpath(os.path.expanduser(req["dir"]))
    if not os.path.isdir(root):
        raise Fail("not a folder")
    title = clean_title(os.path.basename(root))
    found, installers = _exes(root)
    key = re.sub(r"[^a-z0-9]", "", title.lower())
    scored = []
    for p, kind, d in found:
        stem = os.path.splitext(os.path.basename(p))[0]
        s = 50 - 12 * d
        s += 40 * difflib.SequenceMatcher(None, key, re.sub(r"[^a-z0-9]", "", stem.lower())).ratio()
        if re.search(r"\(thpatch", stem, re.I):
            s += 35    # thcrap's English launcher: what the user plays
        if re.match(r"th\d{2,3}(?![a-z0-9])", stem, re.I):
            s += 20
        try:
            s += min(15, os.path.getsize(p) / 1e6)    # small helpers lose to the real binary
        except OSError:
            pass
        if kind == "native":
            s += 5
        scored.append({"path": p, "rel": os.path.relpath(p, root), "kind": kind, "score": round(s, 1)})
    scored.sort(key=lambda e: -e["score"])
    scored = scored[:12]
    for e in scored:
        e["icon"] = exe_icon(e["path"], os.path.join(CACHE, "_exe")) if e["kind"] == "wine" else ""
    clear = len(scored) == 1 or len(scored) > 1 and scored[0]["score"] - scored[1]["score"] >= 15
    owned = ""
    if scored:
        dirs = _lutris_dirs()
        owned = dirs.get(root) or dirs.get(os.path.dirname(scored[0]["path"])) or ""
    t = touhou_for(title, scored[0]["path"] if scored else "")
    if t:
        title = _touhou_cand(t)["title"]
    return {"dir": root, "title": title, "exes": scored, "clear": clear,
            "installer": not scored and installers > 0, "lutris": owned}


# ---- sources ----

def _year(s):
    m = re.match(r"(\d{4})", str(s or ""))
    return int(m.group(1)) if m else 0


def _bbcode(s):
    s = re.sub(r"\[url=[^\]]*\]([^\[]*)\[/url\]", r"\1", s or "")
    s = re.sub(r"\[/?[a-z]+[^\]]*\]", "", s)
    s = re.sub(r"\n*\[?From [^\n]*$", "", s.strip())
    return s.strip()


def vndb_search(q):
    r = _http("https://api.vndb.org/kana/vn", {"filters": ["search", "=", q], "results": 6,
                                                "fields": "title,alttitle,released,image.url,image.sexual"})
    out = []
    for v in r.get("results", []):
        img = v.get("image") or {}
        out.append({"source": "vndb", "id": v["id"], "title": v.get("title") or "", "alttitle": v.get("alttitle") or "",
                    "year": _year(v.get("released")),
                    "cover": img.get("url", "") if (img.get("sexual") or 0) < 1.5 else ""})
    return out


def vndb_details(vid):
    r = _http("https://api.vndb.org/kana/vn", {
        "filters": ["id", "=", vid], "results": 1,
        "fields": "title,alttitle,olang,released,description,image.url,image.sexual,screenshots.url,"
                  "screenshots.sexual,screenshots.violence,tags.name,tags.rating,tags.spoiler,tags.category,"
                  "developers.name"})
    res = r.get("results") or []
    if not res:
        raise Fail("vndb: no such id")
    v = res[0]
    img = v.get("image") or {}
    tags = [t for t in v.get("tags") or [] if t.get("spoiler", 0) == 0 and t.get("category") == "cont"]
    tags.sort(key=lambda t: -(t.get("rating") or 0))
    shots = [s["url"] for s in v.get("screenshots") or [] if (s.get("sexual") or 0) < 0.5 and (s.get("violence") or 0) < 1]
    return {"title": v.get("title") or "", "jp": (v.get("alttitle") or "") if v.get("olang") == "ja" else "",
            "summary": _bbcode(v.get("description")), "genres": ["Visual novel"] + [t["name"] for t in tags[:4]],
            "developer": ", ".join(d["name"] for d in v.get("developers") or []),
            "released": v.get("released") or "",
            "cover": img.get("url", "") if (img.get("sexual") or 0) < 1.5 else "", "hero": "", "shots": shots[:6]}


_igdb_token = {"value": "", "until": 0}


def _igdb_headers():
    k = _keys()
    cid, secret = k.get("igdbId", ""), k.get("igdbSecret", "")
    if not cid or not secret:
        return None
    with _tok:
        if time.time() > _igdb_token["until"] - 600:
            q = urllib.parse.urlencode({"client_id": cid, "client_secret": secret, "grant_type": "client_credentials"})
            r = _http("https://id.twitch.tv/oauth2/token?" + q, data=b"")
            _igdb_token["value"] = r["access_token"]
            _igdb_token["until"] = time.time() + int(r.get("expires_in", 3600))
        return {"Client-ID": cid, "Authorization": "Bearer " + _igdb_token["value"], "Accept": "application/json"}


def _igdb(body):
    h = _igdb_headers()
    if h is None:
        raise Fail("igdb: no keys")
    return _http("https://api.igdb.com/v4/games", data=body, headers=h)


def _igimg(image_id, size):
    return "https://images.igdb.com/igdb/image/upload/t_%s/%s.jpg" % (size, image_id) if image_id else ""


def _q(s):
    return s.replace("\\", " ").replace('"', " ")


def igdb_search(q):
    rows = _igdb('search "%s"; fields name,first_release_date,cover.image_id,alternative_names.name; '
                 'where version_parent = null; limit 6;' % _q(q))
    out = []
    for g in rows:
        out.append({"source": "igdb", "id": str(g["id"]), "title": g.get("name") or "", "alttitle": "",
                    "year": time.gmtime(g["first_release_date"]).tm_year if g.get("first_release_date") else 0,
                    "cover": _igimg((g.get("cover") or {}).get("image_id"), "cover_big")})
    return out


def igdb_details(gid):
    rows = _igdb("fields name,summary,first_release_date,genres.name,involved_companies.company.name,"
                 "involved_companies.developer,cover.image_id,screenshots.image_id,artworks.image_id,"
                 "alternative_names.name,alternative_names.comment; where id = %d;" % int(gid))
    if not rows:
        raise Fail("igdb: no such id")
    g = rows[0]
    jp = next((a["name"] for a in g.get("alternative_names") or []
               if "japanese" in (a.get("comment") or "").lower() and re.search(r"[぀-ヿ一-鿿]", a.get("name", ""))), "")
    art = [a["image_id"] for a in g.get("artworks") or []]
    shots = [s["image_id"] for s in g.get("screenshots") or []]
    return {"title": g.get("name") or "", "jp": jp, "summary": g.get("summary") or "",
            "genres": [x["name"] for x in g.get("genres") or []][:4],
            "developer": ", ".join(c["company"]["name"] for c in g.get("involved_companies") or []
                                   if c.get("developer") and c.get("company")),
            "released": time.strftime("%Y-%m-%d", time.gmtime(g["first_release_date"])) if g.get("first_release_date") else "",
            "cover": _igimg((g.get("cover") or {}).get("image_id"), "cover_big_2x"),
            "hero": _igimg(art[0], "1080p") if art else "", "shots": [_igimg(s, "1080p") for s in shots[:6]]}


def _sgdb(path):
    k = _keys().get("sgdbKey", "")
    if not k:
        raise Fail("sgdb: no key")
    r = _http("https://www.steamgriddb.com/api/v2" + path, headers={"Authorization": "Bearer " + k})
    if not r.get("success"):
        raise Fail("sgdb: " + ", ".join(r.get("errors") or ["failed"]))
    return r.get("data") or []


_SGDB_PATHS = {"cover": "/grids/game/%d?dimensions=600x900&nsfw=false&humor=false",
               "hero": "/heroes/game/%d?nsfw=false&humor=false",
               "logo": "/logos/game/%d?nsfw=false&humor=false",
               "icon": "/icons/game/%d?nsfw=false&humor=false"}


def sgdb_find(titles):
    """SteamGridDB's game id for the first title that finds one; 0 when none or there's no key."""
    if not _keys().get("sgdbKey"):
        return 0
    for t in titles:
        if not t:
            continue
        try:
            hits = _sgdb("/search/autocomplete/" + urllib.parse.quote(t, safe=""))
        except Fail:
            continue
        if hits:
            return hits[0]["id"]
    return 0


def sgdb_list(sid, kind):
    return _sgdb(_SGDB_PATHS[kind] % sid) if sid and _keys().get("sgdbKey") else []


def sgdb_art(sid, kinds=ART_KINDS):
    """The top-voted SteamGridDB picture url per kind ("" when it has none)."""
    art = {}
    for kind in kinds:
        try:
            d = sgdb_list(sid, kind)
            art[kind] = d[0]["url"] if d else ""
        except Fail:
            art[kind] = ""
    return art


def op_match(req):
    title = (req.get("title") or "").strip()
    cands, missing = [], []
    t = touhou_for(title, req.get("exe") or "")
    if t:
        cands.append(_touhou_cand(t))
    if not title:
        return {"candidates": cands, "missing": missing}
    jobs = {"vndb": lambda: vndb_search(title)}
    k = _keys()
    if k.get("igdbId") and k.get("igdbSecret"):
        jobs["igdb"] = lambda: igdb_search(title)
    else:
        missing.append("igdb")
    if not k.get("sgdbKey"):
        missing.append("sgdb")
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as ex:
        futs = {name: ex.submit(f) for name, f in jobs.items()}
        res = {}
        for name, fu in futs.items():
            try:
                res[name] = fu.result()
            except Fail as e:
                res[name] = []
                if str(e).startswith("offline"):
                    missing.append(name)
    # VNDB answers fuzzy matches for anything; keep it first only when it looks like the title
    def close(c):
        a, b = re.sub(r"\W", "", title.lower()), re.sub(r"\W", "", c["title"].lower())
        return difflib.SequenceMatcher(None, a, b).ratio()
    v, i = res.get("vndb", []), res.get("igdb", [])
    first, second = (v, i) if v and max(close(c) for c in v) >= max([close(c) for c in i] or [0]) else (i, v)
    cands += first[:4] + second[:4]
    return {"candidates": cands, "missing": missing, "auto": _auto(title, cands, bool(t))}


def _norm(s):
    return re.sub(r"\W", "", (s or "").lower())


def _auto(title, cands, table):
    """A clear pick: the Touhou table hit, or the exact title with at most one hit per source (VNDB and IGDB
    agreeing on the same game). Two exact hits from one source (original + remake) stay a question."""
    if table:
        return cands[0]
    q = _norm(title)
    exact = [c for c in cands if q and q in (_norm(c["title"]), _norm(c.get("alttitle")))]
    srcs = [c["source"] for c in exact]
    return exact[0] if exact and len(srcs) == len(set(srcs)) else None


# ---- library ----

def _find(games, gid):
    for g in games:
        if g["id"] == gid:
            return g
    raise Fail("no such game")


def _meta_for(match, title, sid=0):
    """Text + art URLs for a match. A missing source degrades to the table/title and whatever art exists."""
    src = (match or {}).get("source") or "none"
    d = {"title": title, "jp": "", "summary": "", "genres": [], "developer": "", "released": "",
         "cover": "", "hero": "", "shots": []}
    names = [title]
    if src == "touhou":
        t = next((x for x in touhou() if "th" + x["th"] == match["id"]), None)
        if t:
            d.update(title=match["title"], jp=t["jp"], genres=[t["genre"]], developer="Team Shanghai Alice",
                     released=str(t["year"]))
            names = [match["title"], "Touhou " + t["en"], t["en"]]
            if _keys().get("igdbId"):
                try:
                    hits = [h for h in igdb_search(t["en"]) if t["en"].lower() in h["title"].lower()]
                    if hits:
                        x = igdb_details(hits[0]["id"])
                        d.update(summary=x["summary"], cover=x["cover"], hero=x["hero"], shots=x["shots"])
                except Fail:
                    pass
    elif src == "vndb":
        d.update(vndb_details(match["id"]))
        names = [d["title"], title]
    elif src == "igdb":
        d.update(igdb_details(match["id"]))
        names = [d["title"], title]
    d["sgdbId"] = sid or sgdb_find(names)
    art = sgdb_art(d["sgdbId"]) if d["sgdbId"] else {}
    if art.get("cover"):
        d["cover"] = art["cover"]
    if art.get("hero"):
        d["hero"] = art["hero"]
    d["logo"] = art.get("logo", "")
    d["icon"] = art.get("icon", "")
    if not d["hero"] and d["shots"]:
        d["hero"] = d["shots"][0]
    return src, d


def _fetch_into(g, match, keep_pins=False):
    """Fresh metadata + art. keep_pins (same match): pictures picked with setArt stay."""
    pins = {k: True for k, v in (g.get("artPinned") or {}).items() if v} if keep_pins else {}
    src, d = _meta_for(match, g["title"], (g.get("sgdbId") or 0) if keep_pins else 0)
    folder = os.path.join(CACHE, g["id"])
    old = g.get("art") or {}
    art = {k: old.get(k, "") if pins.get(k) else _download(d.get(k, ""), folder, k) for k in ART_KINDS}
    if not art["icon"] and g.get("kind") == "wine":
        art["icon"] = exe_icon(g["exe"], folder)
    art["shots"] = [p for p in (_download(u, folder, "shot%d" % n) for n, u in enumerate(d["shots"])) if p]
    _prune(folder, art)
    g.update(title=d["title"] or g["title"], jp=d["jp"], source=src, sourceId=(match or {}).get("id", ""),
             meta={k: d[k] for k in ("summary", "genres", "developer", "released")}, art=art,
             artPinned=pins, artUrl={k: v for k, v in (g.get("artUrl") or {}).items() if pins.get(k)},
             sgdbId=d["sgdbId"])
    return g


def op_add(req):
    root = os.path.realpath(req["dir"])
    exe = req["exe"]
    if not os.path.isfile(exe):
        raise Fail("exe not found")
    title = (req.get("title") or clean_title(os.path.basename(root))).strip()
    with _lib:
        if any(g["dir"] == root and g["exe"] == exe for g in _games()):
            raise Fail("already in the library")
    g = {"id": "", "title": title, "jp": "", "dir": root, "exe": exe, "kind": req.get("kind") or "wine",
         "prefix": "", "proton": "", "gamescope": None, "added": int(time.time()), "last": 0, "seconds": 0,
         "source": "none", "sourceId": "", "meta": {}, "sgdbId": 0, "artPinned": {},
         "art": {"cover": "", "hero": "", "logo": "", "icon": "", "shots": []}}
    with _lib:
        games = _games()
        base, gid, n = slug(title), slug(title), 2
        while any(x["id"] == gid for x in games) or os.path.isdir(os.path.join(CACHE, gid)):
            gid, n = "%s-%d" % (base, n), n + 1
        g["id"] = gid
        os.makedirs(os.path.join(CACHE, gid), exist_ok=True)    # claims the id until the entry is written
    try:
        _fetch_into(g, req.get("match"))
        warn = ""
    except Fail as e:
        warn = str(e)    # offline or a source error: keep the game, metadata can be fetched again later
    with _lib:
        games = _games()
        games.append(g)
        _save(games)
    return {"game": g, "warning": warn}


def op_refetch(req):
    with _lib:
        g = dict(_find(_games(), req["gid"]))
    match = req.get("match")
    same = match is None or (match.get("source"), str(match.get("id"))) == (g.get("source"), str(g.get("sourceId")))
    if match is None and g.get("source") not in (None, "", "none"):
        match = {"source": g["source"], "id": g["sourceId"], "title": g["title"]}
    _fetch_into(g, match, keep_pins=same)
    with _lib:
        games = _games()
        cur = _find(games, g["id"])
        for k in ("title", "jp", "source", "sourceId", "meta", "art", "artPinned", "artUrl", "sgdbId"):
            cur[k] = g[k]
        _save(games)
        return {"game": cur}


_EDITABLE = {"exe", "kind", "prefix", "proton", "gamescope", "title"}


def op_update(req):
    with _lib:
        games = _games()
        g = _find(games, req["gid"])
        for k, v in (req.get("fields") or {}).items():
            if k in _EDITABLE:
                g[k] = v
        _save(games)
        return {"game": g}


def op_played(req):
    with _lib:
        games = _games()
        g = _find(games, req["gid"])
        g["seconds"] = int(g.get("seconds", 0)) + max(0, int(req.get("seconds", 0)))
        g["last"] = int(req.get("at") or time.time())
        _save(games)
        return {"game": g}


def op_remove(req):
    with _lib:
        games = _games()
        g = _find(games, req["gid"])
        games.remove(g)
        _save(games)
    folder = os.path.join(CACHE, g["id"])
    if os.path.isdir(folder) and os.path.realpath(folder).startswith(os.path.realpath(CACHE) + "/"):
        for n in os.listdir(folder):
            os.remove(os.path.join(folder, n))
        os.rmdir(folder)
    return {}


def _kind(req):
    if req.get("kind") not in ART_KINDS:
        raise Fail("unknown art kind")
    return req["kind"]


def op_art_options(req):
    kind = _kind(req)
    with _lib:
        g = dict(_find(_games(), req["gid"]))
    sid = g.get("sgdbId") or sgdb_find([g["title"]])
    opts = [{"url": x["url"], "thumb": x.get("thumb") or x["url"], "w": x.get("width") or 0, "h": x.get("height") or 0,
             "style": x.get("style") or "", "source": "sgdb"} for x in sgdb_list(sid, kind)[:30]]
    if kind in ("cover", "hero") and g.get("source") in ("vndb", "igdb"):
        try:
            x = (vndb_details if g["source"] == "vndb" else igdb_details)(g["sourceId"])
            if x.get(kind):
                opts.append({"url": x[kind], "thumb": x[kind], "w": 0, "h": 0, "style": "", "source": g["source"]})
        except Fail:
            pass
    if kind == "icon" and g.get("kind") == "wine":
        p = exe_icon(g["exe"], os.path.join(CACHE, g["id"]))
        if p:
            opts.append({"url": "exe:", "thumb": "file://" + p, "w": 0, "h": 0, "style": "", "source": "exe"})
    if sid and not g.get("sgdbId"):
        _set_fields(g["id"], {"sgdbId": sid})
    return {"options": opts, "current": (g.get("art") or {}).get(kind, ""),
            "pinned": bool((g.get("artPinned") or {}).get(kind)), "pinnedUrl": (g.get("artUrl") or {}).get(kind, "")}


def _set_fields(gid, fields):
    with _lib:
        games = _games()
        cur = _find(games, gid)
        for k, v in fields.items():
            if isinstance(v, dict) and isinstance(cur.get(k), dict):
                cur[k].update(v)
            else:
                cur[k] = v
        _save(games)
        return cur


def op_set_art(req):
    kind = _kind(req)
    with _lib:
        g = dict(_find(_games(), req["gid"]))
    folder = os.path.join(CACHE, g["id"])
    url = req.get("url") or ""
    if url == "auto":
        return _unpin_art(g, kind, folder)
    if url.startswith("file://") or url.startswith("/"):
        src = url[7:] if url.startswith("file://") else url
        if not os.path.isfile(src):
            raise Fail("screenshot file not found")
        ext = os.path.splitext(src)[1].lower() or ".jpg"
        h = hashlib.sha1((src + str(os.path.getmtime(src))).encode("utf-8", "replace")).hexdigest()[:10]
        os.makedirs(folder, exist_ok=True)
        path = os.path.join(folder, "%s-%s%s" % (kind, h, ext))
        shutil.copy2(src, path)
    else:
        path = exe_icon(g["exe"], folder) if url == "exe:" else _download(url, folder, kind)
    if not path:
        raise Fail("couldn't fetch that picture")
    cur = _set_fields(g["id"], {"art": {kind: path}, "artPinned": {kind: True}, "artUrl": {kind: url}})
    _prune(folder, cur["art"])
    return {"game": cur}


def _unpin_art(g, kind, folder):
    """The pick a fresh fetch would make: SteamGridDB's top picture, then the match source's own cover/hero, then
    the exe's icon. Empty when none answers; backfill tries again later."""
    sid = g.get("sgdbId") or sgdb_find([g["title"]])
    path = _download(sgdb_art(sid, [kind]).get(kind, ""), folder, kind) if sid else ""
    if not path and kind in ("cover", "hero") and g.get("source") in ("vndb", "igdb"):
        try:
            x = (vndb_details if g["source"] == "vndb" else igdb_details)(g["sourceId"])
            path = _download(x.get(kind) or (x.get("shots") or [""])[0] if kind == "hero" else x.get(kind, ""),
                             folder, kind)
        except Fail:
            pass
    if not path and kind == "icon" and g.get("kind") == "wine":
        path = exe_icon(g["exe"], folder)
    cur = _set_fields(g["id"], {"art": {kind: path}, "artPinned": {kind: False}, "artUrl": {kind: ""}})
    _prune(folder, cur["art"])
    return {"game": cur}


def op_backfill(req):
    with _lib:
        games = [dict(g) for g in _games()]
    updated = []
    for g in games:
        art, pins = g.get("art") or {}, g.get("artPinned") or {}
        need = [k for k in ART_KINDS if not art.get(k) and not pins.get(k)]
        if not need:
            continue
        folder = os.path.join(CACHE, g["id"])
        sid = g.get("sgdbId") or sgdb_find([g["title"]])
        urls = sgdb_art(sid, need) if sid else {}
        got = {k: _download(urls.get(k, ""), folder, k) for k in need}
        if "icon" in need and not got["icon"] and g.get("kind") == "wine":
            got["icon"] = exe_icon(g["exe"], folder)
        got = {k: v for k, v in got.items() if v}
        if not got and sid == g.get("sgdbId"):
            continue
        with _lib:
            all_ = _games()
            cur = _find(all_, g["id"])
            cur.setdefault("art", {})
            for k, v in got.items():
                if not cur["art"].get(k):    # a refetch/setArt that landed meanwhile wins
                    cur["art"][k] = v
            cur["sgdbId"] = sid
            _save(all_)
        if got:
            updated.append(g["id"])
    return {"updated": updated}


def op_list(req):
    with _lib:
        return {"games": _games()}


def op_keys(req):
    k = _keys()
    return {"igdb": bool(k.get("igdbId") and k.get("igdbSecret")), "sgdb": bool(k.get("sgdbKey")),
            "igdbId": bool(k.get("igdbId")), "igdbSecret": bool(k.get("igdbSecret")), "sgdbKey": bool(k.get("sgdbKey"))}


def op_set_keys(req):
    with _tok:
        k = _keys()
        for name in ("igdbId", "igdbSecret", "sgdbKey"):
            if name in req:
                v = (req[name] or "").strip()
                if v:
                    k[name] = v
                else:
                    k.pop(name, None)
        _write(KEYS, k, mode=0o600)
        _igdb_token.update(value="", until=0)
    return op_keys(req)


def op_test_keys(req):
    out = {}
    k = _keys()
    if k.get("igdbId") and k.get("igdbSecret"):
        try:
            _igdb("fields name; where id = 1942; limit 1;")
            out["igdb"] = "ok"
        except Fail as e:
            out["igdb"] = str(e)
        except KeyError:
            out["igdb"] = "bad client id or secret"
    else:
        out["igdb"] = "missing"
    if k.get("sgdbKey"):
        try:
            _sgdb("/search/autocomplete/" + urllib.parse.quote("Deltarune"))
            out["sgdb"] = "ok"
        except Fail as e:
            out["sgdb"] = str(e)
    else:
        out["sgdb"] = "missing"
    return out


OPS = {"list": op_list, "ls": op_ls, "detect": op_detect, "match": op_match, "add": op_add, "refetch": op_refetch,
       "update": op_update, "played": op_played, "remove": op_remove, "keys": op_keys, "setKeys": op_set_keys,
       "testKeys": op_test_keys, "artOptions": op_art_options, "setArt": op_set_art, "backfill": op_backfill}


def send(obj):
    # (a stray non-UTF-8 name is written escaped rather than killing the reply)
    line = (json.dumps(obj, ensure_ascii=False) + "\n").encode("utf-8", "backslashreplace")
    with _out:
        sys.stdout.buffer.write(line)
        sys.stdout.flush()


def handle(req):
    rid = req.get("id")
    try:
        f = OPS.get(req.get("op"))
        if f is None:
            raise Fail("unknown op")
        send({"id": rid, "ok": True, "data": f(req)})
    except Fail as e:
        send({"id": rid, "ok": False, "error": str(e)})
    except Exception as e:  # a malformed answer must not kill the worker
        send({"id": rid, "ok": False, "error": "%s: %s" % (type(e).__name__, e)})


def main():
    send({"ready": True, "keys": op_keys({})})
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except ValueError:
            continue
        _work.submit(handle, req)
    _work.shutdown(wait=True)


if __name__ == "__main__":
    main()
