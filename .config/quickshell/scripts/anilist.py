#!/usr/bin/env python3
"""AniList for the shell's library: matches anime series to AniList entries (cover, title, episode count)
and pushes watch progress to the user's list. Input comes in on stdin as JSON, never on argv.

State: <state>/quickshell/immersion/anilist.json
  { matches: {"<key>|<part>": {id, idMal, romaji, native, episodes, siteUrl, cover, color, format, year, related, local} | {miss, at}},
    pins: {"<key>|<part>": id | null}, pushed: {"<mediaId>": progress}, viewer: {name, avatar}|null, clientId }
Token:  <state>/quickshell/anilist-auth.json  {token}  (mode 600, outside the dotfiles repo)

A part is a season number ("1"), "ova", "sp" (never matched unless pinned) or "movie:<slug>".

  anilist.py match     stdin [{key, name, season (the part), label, kind, episodes, minutes, year}]
  anilist.py search    stdin {q}                      -> prints a JSON list
  anilist.py pin       stdin {key, season (the part), id|null, name}
  anilist.py login     stdin {token, clientId}
  anilist.py logout
  anilist.py push      stdin [{id, episode, total}]
  anilist.py client    stdin {clientId}               (remember the client id only)
  anilist.py match_manga  stdin [{key, title}]        manga series, stored as "manga:<key>|1"
  anilist.py push_manga   stdin [{id, volumes, total}]  volumes read -> progressVolumes
  anilist.py banners      (no stdin) wide banner art for every matched anime, for the TV hero. Only writes
                          <state>/quickshell/immersion/anilist-banners.json {"<id>": {path, at}} (path "" = none,
                          asked again after a week) and covers/anilist-<id>-banner.jpg; anilist.json stays read-only
  anilist.py details      (no stdin) the TV anime page's extras for every matched anime: synopsis, genres, score, main
                          studio and the anime relations (covers downloaded). Only writes
                          <state>/quickshell/immersion/anilist-details.json {"<id>": {desc, genres, score, studio,
                          related: [{id, rel, title, romaji, format, year, episodes, cover}], at}} (asked again after
                          30 days) and covers/anilist-<id>.jpg for the relations it lacks
  anilist.py list        stdin [{op: "complete"|"restore", id}]  marks anime watched (COMPLETED, every episode)
                          and undoes it. The entry as it was is kept in <state>/quickshell/immersion/anilist-marked.json
                          {"<id>": {entry, prev: {status, progress} | null, at}}, so "restore" puts it back, or deletes
                          the entry the mark created. An entry already COMPLETED/REPEATING is left alone.
                          Prints {done: [ids], failed: [ids], error}
  search / pin also take "type": "MANGA"
"""
import json
import difflib
import os
import re
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://graphql.anilist.co"
KITSU_API = "https://kitsu.io/api/edge"
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "quickshell")
DIR = os.path.join(STATE, "immersion")
FILE = os.path.join(DIR, "anilist.json")
COVERS = os.path.join(DIR, "covers")
AUTH = os.path.join(STATE, "anilist-auth.json")
BANNERS = os.path.join(DIR, "anilist-banners.json")
BANNER_RETRY = 7 * 24 * 3600
DETAILS = os.path.join(DIR, "anilist-details.json")
DETAILS_RETRY = 30 * 24 * 3600
PLANNING = os.path.join(DIR, "anilist-planning.json")
GUIDE = os.path.join(DIR, "anilist-guide.json")
GUIDE_TTL = 3 * 3600
MARKED = os.path.join(DIR, "anilist-marked.json")
UA = "quickshell-library/1.0"
MISS_RETRY = 24 * 3600
MISS_VER = 2
FORMATS = ("TV", "TV_SHORT", "ONA", "OVA", "MOVIE", "SPECIAL")
SEASON_FORMATS = ("TV", "TV_SHORT", "ONA")
KITSU_REL_MAP = {
    "sequel": "SEQUEL", "prequel": "PREQUEL", "side_story": "SIDE_STORY",
    "spinoff": "SPIN_OFF", "alternative_setting": "ALTERNATIVE",
    "alternative_version": "ALTERNATIVE", "parent_story": "PARENT",
    "full_story": "PARENT", "summary": "SUMMARY", "adaptation": "ADAPTATION",
}


def is_kitsu(mid):
    return isinstance(mid, str) and mid.startswith("kitsu:")


def kitsu_num(mid):
    return mid.split(":", 1)[1] if is_kitsu(mid) else ""


class RateLimited(Exception):
    pass


def load(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def save(path, obj, mode=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path))
    with os.fdopen(fd, "w") as f:
        json.dump(obj, f, ensure_ascii=False)
    if mode is not None:
        os.chmod(tmp, mode)
    os.replace(tmp, path)


def state():
    s = load(FILE, {})
    for k, d in (("matches", {}), ("pins", {}), ("pushed", {})):
        if not isinstance(s.get(k), dict):
            s[k] = d
    s.setdefault("viewer", None)
    return s


_last = [0.0]


def gql(query, variables, token=None):
    # about one request a second keeps well under the 90 per minute limit
    wait = 1.0 - (time.time() - _last[0])
    if wait > 0:
        time.sleep(wait)
    _last[0] = time.time()
    headers = {"Content-Type": "application/json", "Accept": "application/json", "User-Agent": UA}
    if token:
        headers["Authorization"] = "Bearer " + token
    req = urllib.request.Request(API, json.dumps({"query": query, "variables": variables}).encode(), headers)
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return json.load(r).get("data")
    except urllib.error.HTTPError as e:
        if e.code == 429:
            raise RateLimited()
        return None
    except (urllib.error.URLError, OSError, ValueError):
        return None


MEDIA = """id idMal siteUrl format episodes title { romaji native english } coverImage { extraLarge color }
  startDate { year } duration relations { edges { relationType node { id format } } }"""

SEARCH = "query($q:String){ Page(perPage:8){ media(search:$q, type:ANIME, sort:SEARCH_MATCH){ %s } } }" % MEDIA
BY_ID = "query($id:Int){ Media(id:$id, type:ANIME){ %s } }" % MEDIA


MEDIA_M = MEDIA + " volumes chapters"
SEARCH_M = "query($q:String){ Page(perPage:8){ media(search:$q, type:MANGA, sort:SEARCH_MATCH){ %s } } }" % MEDIA_M
BY_ID_M = "query($id:Int){ Media(id:$id, type:MANGA){ %s } }" % MEDIA_M

LINKS = ("PREQUEL", "SEQUEL")


def related_of(m):
    edges = (m.get("relations") or {}).get("edges") or []
    return sorted({e["node"]["id"] for e in edges if e.get("relationType") in LINKS})


def entry_of(m, local=0):
    return {"id": m["id"], "idMal": m.get("idMal"), "romaji": (m.get("title") or {}).get("romaji") or "",
            "native": (m.get("title") or {}).get("native") or "", "episodes": m.get("episodes"),
            "siteUrl": m.get("siteUrl") or "https://anilist.co/anime/%d" % m["id"],
            "cover": "", "color": (m.get("coverImage") or {}).get("color") or "",
            "format": m.get("format") or "", "year": (m.get("startDate") or {}).get("year"),
            "related": related_of(m), "local": local,
            "_cover": (m.get("coverImage") or {}).get("extraLarge") or ""}


_kitsu_last = [0.0]


def kitsu_get(path, params=None):
    wait = 0.5 - (time.time() - _kitsu_last[0])
    if wait > 0:
        time.sleep(wait)
    _kitsu_last[0] = time.time()
    url = KITSU_API + path
    if params:
        url += "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers={"Accept": "application/vnd.api+json", "User-Agent": UA})
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return json.load(r)
    except (urllib.error.HTTPError, urllib.error.URLError, OSError, ValueError):
        return None


def kitsu_year(attrs):
    sd = (attrs or {}).get("startDate") or ""
    m = re.match(r"(\d{4})", sd)
    return int(m.group(1)) if m else None


def kitsu_format(attrs):
    st = ((attrs or {}).get("subtype") or "").upper()
    return st if st in FORMATS else ("SPECIAL" if st == "MUSIC" else (st or "OVA"))


def kitsu_cover_url(attrs):
    p = (attrs or {}).get("posterImage") or {}
    return p.get("large") or p.get("original") or p.get("medium") or ""


def kitsu_banner_url(attrs):
    c = (attrs or {}).get("coverImage") or {}
    return c.get("large") or c.get("original") or c.get("small") or ""


def kitsu_entry(item, included=(), local=0):
    kid = str(item["id"])
    a = item.get("attributes") or {}
    titles = a.get("titles") or {}
    romaji = a.get("canonicalTitle") or titles.get("en_jp") or titles.get("en") or ""
    native = titles.get("ja_jp") or ""
    id_mal = None
    related = []
    for inc in included or ():
        t = inc.get("type")
        ia = inc.get("attributes") or {}
        if t == "mappings" and ia.get("externalSite") == "myanimelist/anime":
            try:
                id_mal = int(ia.get("externalId"))
            except (TypeError, ValueError):
                pass
        elif t == "mediaRelationships" and ia.get("role") in ("prequel", "sequel"):
            dest = ((inc.get("relationships") or {}).get("destination") or {}).get("data") or {}
            if dest.get("type") == "anime" and dest.get("id"):
                related.append("kitsu:" + str(dest["id"]))
    slug = a.get("slug") or kid
    return {
        "id": "kitsu:" + kid,
        "source": "kitsu",
        "idMal": id_mal,
        "romaji": romaji,
        "native": native,
        "episodes": a.get("episodeCount"),
        "siteUrl": "https://kitsu.app/anime/" + slug,
        "cover": "",
        "color": "",
        "format": kitsu_format(a),
        "year": kitsu_year(a),
        "related": sorted(set(related)),
        "local": local,
        "_cover": kitsu_cover_url(a),
    }


def _cover_path(mid):
    return os.path.join(COVERS, "kitsu-%s.jpg" % kitsu_num(mid) if is_kitsu(mid) else "anilist-%d.jpg" % mid)


def _banner_path(mid):
    return os.path.join(COVERS, "kitsu-%s-banner.jpg" % kitsu_num(mid) if is_kitsu(mid) else "anilist-%d-banner.jpg" % mid)


def fetch_cover(entry):
    url = entry.pop("_cover", "")
    if not url:
        return
    dst = _cover_path(entry["id"])
    if not os.path.exists(dst):
        try:
            os.makedirs(COVERS, exist_ok=True)
            with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": UA}), timeout=20) as r, open(dst + ".part", "wb") as f:
                f.write(r.read())
            os.replace(dst + ".part", dst)
        except (urllib.error.URLError, OSError):
            return
    entry["cover"] = dst


def sequel(media, hops):
    """Follow TV sequels `hops` times (S2 -> the entry for the second season). A movie/OVA that sits between two
    seasons is walked through without counting."""
    steps = 0
    while hops > 0 and steps < hops + 4:
        steps += 1
        edges = [e["node"] for e in (media.get("relations") or {}).get("edges") or [] if e.get("relationType") == "SEQUEL"]
        nxt = next((n["id"] for n in edges if n.get("format") in SEASON_FORMATS), None) or next((n["id"] for n in edges if n.get("format") in ("MOVIE", "OVA", "SPECIAL")), None)
        if nxt is None:
            return media
        data = gql(BY_ID, {"id": nxt})
        if not data or not data.get("Media"):
            return media
        media = data["Media"]
        if media.get("format") in SEASON_FORMATS:
            hops -= 1
    return media


def score(m, it, rank, season):
    """How well an AniList entry fits what is on disk."""
    sc = -0.1 * rank
    fmt = m.get("format")
    if season:
        sc += 1 if fmt in SEASON_FORMATS else -3
    else:
        t = m.get("title") or {}
        want = (it.get("label") or "").lower()
        sc += 3 * max([difflib.SequenceMatcher(None, want, (t.get(x) or "").lower()).ratio() for x in ("romaji", "english")] or [0])
        if fmt == "MOVIE" and it.get("kind") == "movie":
            sc += 2
    year = (m.get("startDate") or {}).get("year")
    if it.get("year") and year == it["year"]:
        sc += 3
    eps, local = m.get("episodes"), int(it.get("episodes") or 0)
    if eps and local and season:
        if eps == local:
            sc += 2
        elif abs(eps - local) == 1:
            sc += 1
        elif eps < local:
            sc -= 2
    dur, mins = m.get("duration"), float(it.get("minutes") or 0)
    if dur and mins:
        if abs(dur - mins) <= 4 or (it.get("kind") == "movie" and dur >= 40 and mins >= 40):
            sc += 1
        elif mins > 2.5 * dur or dur > 2.5 * mins:
            sc -= 1
    return sc


GENERIC_MOVIE = re.compile(r"movie\s*(\d+)", re.I)


def title_of(label):
    """"Movie 3 - Chikai no Finale" -> "Chikai no Finale"; "Movie 1" stays as it is."""
    return re.sub(r"^movie\s*\d+\s*[-–:]\s*", "", label.strip(), flags=re.I)


def queries_of(it):
    name, label, kind = it["name"], title_of(it.get("label") or ""), it.get("kind") or "season"
    if kind == "ova":
        return [name + " OVA"]
    if kind == "movie":
        word = (re.findall(r"\w+", name.lower()) or [""])[0]
        q = [label if word and word in label.lower() else name + " " + label]
        if label not in q and not GENERIC_MOVIE.fullmatch(label):
            q.append(label)
        return q
    return [name]


def root_of(media):
    """The first season of a TV run (walk PREQUEL links back), so that S2/S3 count from the start."""
    for _ in range(8):
        edges = (media.get("relations") or {}).get("edges") or []
        prev = next((e["node"]["id"] for e in edges
                     if e.get("relationType") == "PREQUEL" and e["node"].get("format") in SEASON_FORMATS), None)
        if prev is None:
            break
        data = gql(BY_ID, {"id": prev})
        if not data or not data.get("Media"):
            break
        media = data["Media"]
    return media


def resolve(it, pin, taken=()):
    if pin is not None:
        data = gql(BY_ID, {"id": pin})
        return (data or {}).get("Media")
    part = str(it.get("season") or "1")
    kind = it.get("kind") or ("season" if part.isdigit() else part.split(":")[0])
    it = dict(it, kind=kind)
    media, seen = [], set()
    for q in queries_of(it):
        data = gql(SEARCH, {"q": q})
        for m in ((data or {}).get("Page") or {}).get("media") or []:
            if m.get("format") in FORMATS and m["id"] not in seen:
                seen.add(m["id"])
                media.append(m)
    it = dict(it, label=title_of(it.get("label") or ""))
    if kind == "season":
        n = int(part)
        if not media:
            return None
        ranked = sorted(enumerate(media), key=lambda p: -score(p[1], it if n == 1 else dict(it, episodes=0), p[0], True))
        first = ranked[0][1]
        if n == 1:
            return first
        got = sequel(root_of(first), n - 1)
        if got.get("format") in SEASON_FORMATS and got["id"] not in taken:
            return got
        # the sequel links ran through movies/OVAs and lost the thread: look the season up by name
        found = []
        for q in ("%s %d" % (it["name"], n), "%s season %d" % (it["name"], n)):
            data = gql(SEARCH, {"q": q})
            found += [m for m in ((data or {}).get("Page") or {}).get("media") or []
                      if m.get("format") in SEASON_FORMATS and m["id"] not in taken and m["id"] != first["id"]]
        if not found:
            return got
        return sorted(enumerate(found), key=lambda p: -score(p[1], it, p[0], True))[0][1]
    wanted = ("MOVIE", "SPECIAL", "OVA") if kind == "movie" else ("OVA", "SPECIAL")
    pool = [m for m in media if m.get("format") in wanted and m["id"] not in taken]
    num = GENERIC_MOVIE.fullmatch((it.get("label") or "").strip())
    if kind == "movie" and (not pool or num):
        # "Movie 2": the show's own movies, oldest first
        data = gql(SEARCH, {"q": it["name"]})
        films = [m for m in ((data or {}).get("Page") or {}).get("media") or [] if m.get("format") == "MOVIE"]
        films.sort(key=lambda m: (m.get("startDate") or {}).get("year") or 9999)
        if num and len(films) >= int(num.group(1)):
            pick = films[int(num.group(1)) - 1]
            return pick if pick["id"] not in taken else None
        pool = pool or [m for m in films if m["id"] not in taken]
    if not pool:
        return None
    ranked = sorted(enumerate(pool), key=lambda p: -score(p[1], it, p[0], False))
    return ranked[0][1]


def kitsu_score(item, it, rank, queries):
    a = item.get("attributes") or {}
    titles = a.get("titles") or {}
    full_names = [x.lower() for x in ([a.get("canonicalTitle")] + list(titles.values())) if isinstance(x, str) and x.strip()]
    abbr_names = {x.lower().strip() for x in (a.get("abbreviatedTitles") or []) if isinstance(x, str) and x.strip()}
    best_sim = 0.0
    for q in queries:
        ql = q.lower().strip()
        if len(ql) < 4:
            continue
        for n in full_names:
            r = difflib.SequenceMatcher(None, ql, n).ratio()
            if r > best_sim:
                best_sim = r
        if ql in abbr_names and best_sim < 0.85:
            best_sim = 0.85
    sc = 4.0 * best_sim - 0.1 * rank
    yr = kitsu_year(a)
    if it.get("year") and yr == it["year"]:
        sc += 2.0
    eps, local = a.get("episodeCount"), int(it.get("episodes") or 0)
    if eps and local:
        if eps == local:
            sc += 1.5
        elif abs(eps - local) == 1:
            sc += 0.75
    dur, mins = a.get("episodeLength"), float(it.get("minutes") or 0)
    if dur and mins and abs(dur - mins) <= 5:
        sc += 0.75
    return sc, best_sim


def resolve_kitsu(it, pin=None, taken=()):
    if is_kitsu(pin):
        res = kitsu_get("/anime/%s" % kitsu_num(pin), {"include": "mappings,mediaRelationships"})
        if res and res.get("data"):
            return kitsu_entry(res["data"], res.get("included") or (), int(it.get("episodes") or 0))
        return None
    raw_queries = queries_of(it)
    queries = []
    for q in raw_queries:
        cleaned = re.sub(r"[-_]+", " ", q).strip()
        for cand in (cleaned, q):
            if cand and cand not in queries:
                queries.append(cand)
    pool, seen = [], set()
    for q in queries:
        res = kitsu_get("/anime", {"filter[text]": q, "page[limit]": 8})
        for item in (res or {}).get("data") or []:
            kid = "kitsu:" + str(item["id"])
            if kid not in seen and kid not in taken:
                seen.add(kid)
                pool.append(item)
    if not pool:
        return None
    scored = []
    for rank, item in enumerate(pool):
        sc, sim = kitsu_score(item, it, rank, queries)
        scored.append((sc, sim, item))
    scored.sort(key=lambda x: -x[0])
    best_sc, best_sim, best = scored[0]
    if best_sim < 0.55:
        return None
    full = kitsu_get("/anime/%s" % best["id"], {"include": "mappings,mediaRelationships"})
    data = (full or {}).get("data") or best
    inc = (full or {}).get("included") or []
    return kitsu_entry(data, inc, int(it.get("episodes") or 0))


def do_match(items):
    s = state()
    now = time.time()
    # movies with a real title first, so "Movie 2" is left with what the others did not take
    items = sorted(items, key=lambda i: bool(GENERIC_MOVIE.fullmatch(title_of(i.get("label") or ""))))
    try:
        for it in items:
            part = str(it.get("season") or "1")
            k = "%s|%s" % (it["key"], part)
            cur = s["matches"].get(k)
            pinned = k in s["pins"]
            local = int(it.get("episodes") or 0)
            if not pinned and (part == "sp" or (part != "ova" and not part.isdigit() and not part.startswith("movie:"))):
                continue
            if cur and not cur.get("miss"):
                if is_kitsu(cur.get("id")):
                    continue
                stale = (part.isdigit() and not pinned and cur.get("local") is None
                         and cur.get("episodes") and local > cur["episodes"])
                if stale:
                    s["matches"].pop(k, None)
                    cur = None
                elif "related" not in cur:
                    data = gql(BY_ID, {"id": cur["id"]})
                    m = (data or {}).get("Media")
                    if m:
                        cur.update({"format": m.get("format") or "", "year": (m.get("startDate") or {}).get("year"),
                                    "related": related_of(m)})
                        cur.setdefault("local", local)
                        save(FILE, s)
                    continue
                else:
                    continue
            if cur and cur.get("miss") and cur.get("v") == MISS_VER and now - cur.get("at", 0) < MISS_RETRY and not pinned:
                continue
            if pinned and s["pins"][k] is None:
                s["matches"][k] = {"miss": True, "at": now, "v": MISS_VER}
                continue
            taken = {v["id"] for kk, v in s["matches"].items() if kk.startswith(it["key"] + "|") and kk != k and not v.get("miss")}
            pin = s["pins"].get(k)
            if is_kitsu(pin):
                e = resolve_kitsu(it, pin=pin, taken=taken)
            else:
                m = resolve(it, pin, taken)
                e = entry_of(m, local) if m else (None if pin is not None else resolve_kitsu(it, taken=taken))
            if e:
                fetch_cover(e)
                s["matches"][k] = e
            else:
                s["matches"][k] = {"miss": True, "at": now, "v": MISS_VER}
            save(FILE, s)
    except RateLimited:
        pass
    save(FILE, s)


def manga_entry(m):
    e = entry_of(m, 0)
    e["episodes"] = None
    e["volumes"] = m.get("volumes")
    e["siteUrl"] = m.get("siteUrl") or "https://anilist.co/manga/%d" % m["id"]
    return e


def manga_queries(title):
    """"東方茨歌仙 -Wild and Horned Hermit." -> the whole title, its Latin words, its Japanese part"""
    clean = re.sub(r"\s+", " ", title).strip(" .")
    latin = re.sub(r"[^\x00-\x7f]+", " ", clean)
    latin = re.sub(r"[^A-Za-z0-9' ]+", " ", latin)
    jp = re.sub(r"[A-Za-z0-9'\-. ]+", " ", clean)
    out = []
    for q in (clean, " ".join(latin.split()), " ".join(jp.split())):
        if len(q) >= 2 and q not in out:
            out.append(q)
    # AniList's search wants near-exact words, so a title with one odd character also tries its first word
    if len(out) <= 1:
        for w in clean.split():
            if len(w) >= 3 and w not in out:
                out.append(w)
                break
    return out


def manga_score(m, queries, rank):
    t = m.get("title") or {}
    names = [(t.get(x) or "").lower() for x in ("native", "romaji", "english") if t.get(x)]
    sc = max([difflib.SequenceMatcher(None, q.lower(), n).ratio() for q in queries for n in names] or [0])
    sc += {"MANGA": 0.15, "ONE_SHOT": 0.0}.get(m.get("format"), -0.3)
    return sc - 0.02 * rank


def resolve_manga(title, pinned):
    if pinned:
        data = gql(BY_ID_M, {"id": pinned})
        return (data or {}).get("Media")
    queries = manga_queries(title)
    best, best_sc = None, 0.0
    for q in queries:
        data = gql(SEARCH_M, {"q": q})
        for rank, m in enumerate(((data or {}).get("Page") or {}).get("media") or []):
            sc = manga_score(m, queries, rank)
            if sc > best_sc:
                best, best_sc = m, sc
    return best if best_sc >= 0.55 else None


def do_match_manga(items):
    s = state()
    now = time.time()
    try:
        for it in items:
            k = "manga:%s|1" % it["key"]
            cur = s["matches"].get(k)
            pinned = k in s["pins"]
            if cur and not cur.get("miss"):
                continue
            if cur and cur.get("miss") and now - cur.get("at", 0) < MISS_RETRY and not pinned:
                continue
            if pinned and s["pins"][k] is None:
                s["matches"][k] = {"miss": True, "at": now}
                continue
            m = resolve_manga(it.get("title") or "", s["pins"].get(k))
            if m:
                e = manga_entry(m)
                fetch_cover(e)
                s["matches"][k] = e
            else:
                s["matches"][k] = {"miss": True, "at": now}
            save(FILE, s)
    except RateLimited:
        pass
    save(FILE, s)


def do_push_manga(items):
    token = load(AUTH, {}).get("token")
    if not token:
        return
    s = state()
    try:
        for it in items:
            mid, vols, total = int(it["id"]), int(it["volumes"]), it.get("total")
            pk = "m%d" % mid
            if vols <= int(s["pushed"].get(pk, 0)):
                continue
            data = gql("query($id:Int){ Media(id:$id){ mediaListEntry { progressVolumes status } } }", {"id": mid}, token)
            if data is None:
                continue
            cur = (data.get("Media") or {}).get("mediaListEntry") or {}
            if cur.get("status") in ("COMPLETED", "REPEATING") or vols <= int(cur.get("progressVolumes") or 0):
                s["pushed"][pk] = max(vols, int(cur.get("progressVolumes") or 0))
                continue
            status = "COMPLETED" if total and vols >= int(total) else "CURRENT"
            r = gql("mutation($id:Int,$v:Int,$s:MediaListStatus){ SaveMediaListEntry(mediaId:$id, progressVolumes:$v, status:$s){ id } }",
                    {"id": mid, "v": vols, "s": status}, token)
            if r:
                s["pushed"][pk] = vols
    except RateLimited:
        pass
    save(FILE, s)


def do_search(q, manga=False):
    data = gql(SEARCH_M if manga else SEARCH, {"q": q})
    out = []
    for m in ((data or {}).get("Page") or {}).get("media") or []:
        t = m.get("title") or {}
        out.append({"id": m["id"], "romaji": t.get("romaji") or "", "native": t.get("native") or "",
                    "year": (m.get("startDate") or {}).get("year"), "format": m.get("format") or "",
                    "episodes": m.get("episodes"), "volumes": m.get("volumes"),
                    "cover": (m.get("coverImage") or {}).get("extraLarge") or ""})
    if not manga and len(out) < 5:
        kres = kitsu_get("/anime", {"filter[text]": re.sub(r"[-_]+", " ", q).strip(), "page[limit]": 5})
        for item in (kres or {}).get("data") or []:
            a = item.get("attributes") or {}
            t = a.get("titles") or {}
            out.append({
                "id": "kitsu:" + str(item["id"]), "source": "kitsu",
                "romaji": a.get("canonicalTitle") or t.get("en_jp") or t.get("en") or "",
                "native": t.get("ja_jp") or "",
                "year": kitsu_year(a), "format": kitsu_format(a),
                "episodes": a.get("episodeCount"), "volumes": None,
                "cover": kitsu_cover_url(a),
            })
    print(json.dumps(out, ensure_ascii=False))


def do_pin(a):
    s = state()
    part = str(a.get("season") or "1")
    k = "%s|%s" % (a["key"], part)
    s["pins"][k] = a.get("id")
    s["matches"].pop(k, None)
    save(FILE, s)
    if a.get("type") == "MANGA":
        do_match_manga([{"key": a["key"][len("manga:"):], "title": a.get("name") or ""}])
        return
    do_match([{"key": a["key"], "name": a.get("name") or a["key"], "season": part}])


def do_login(a):
    token = (a.get("token") or "").strip()
    data = gql("query{ Viewer { name avatar { large } } }", {}, token) if token else None
    v = (data or {}).get("Viewer")
    if not v:
        print(json.dumps({"ok": False}))
        return
    save(AUTH, {"token": token}, 0o600)
    s = state()
    s["viewer"] = {"name": v["name"], "avatar": (v.get("avatar") or {}).get("large") or ""}
    s["clientId"] = a.get("clientId") or ""
    save(FILE, s)
    print(json.dumps({"ok": True}))


def do_logout():
    try:
        os.remove(AUTH)
    except OSError:
        pass
    s = state()
    s["viewer"] = None
    save(FILE, s)


def do_push(items):
    token = load(AUTH, {}).get("token")
    if not token:
        return
    s = state()
    try:
        for it in items:
            raw_id = it.get("id")
            if not isinstance(raw_id, int) or raw_id <= 0:
                continue
            mid, ep, total = raw_id, int(it["episode"]), it.get("total")
            if ep <= int(s["pushed"].get(str(mid), 0)):
                continue
            data = gql("query($id:Int){ Media(id:$id){ mediaListEntry { progress status } } }", {"id": mid}, token)
            if data is None:
                continue
            cur = (data.get("Media") or {}).get("mediaListEntry") or {}
            # only ever move forward, and leave finished entries alone
            if cur.get("status") in ("COMPLETED", "REPEATING") or ep <= int(cur.get("progress") or 0):
                s["pushed"][str(mid)] = max(ep, int(cur.get("progress") or 0))
                continue
            status = "COMPLETED" if total and ep >= int(total) else "CURRENT"
            r = gql("mutation($id:Int,$p:Int,$s:MediaListStatus){ SaveMediaListEntry(mediaId:$id, progress:$p, status:$s){ id } }",
                    {"id": mid, "p": ep, "s": status}, token)
            if r:
                s["pushed"][str(mid)] = ep
    except RateLimited:
        pass
    save(FILE, s)


ENTRY_Q = "query($id:Int){ Media(id:$id, type:ANIME){ episodes mediaListEntry { id status progress } } }"
SAVE_SP = ("mutation($id:Int,$s:MediaListStatus,$p:Int){ SaveMediaListEntry(mediaId:$id, status:$s, progress:$p)"
           "{ id } }")
SAVE_S = "mutation($id:Int,$s:MediaListStatus){ SaveMediaListEntry(mediaId:$id, status:$s){ id } }"
DELETE = "mutation($id:Int){ DeleteMediaListEntry(id:$id){ deleted } }"


def do_list(ops):
    done, failed, error = [], [], ""
    token = load(AUTH, {}).get("token")
    marked = load(MARKED, {})
    if not isinstance(marked, dict):
        marked = {}
    todo = [op for op in ops if isinstance(op, dict) and isinstance(op.get("id"), int) and op["id"] > 0
            and op.get("op") in ("complete", "restore")]
    try:
        if not token:
            error = "signed out"
            failed = [op["id"] for op in todo]
            todo = []
        for n, op in enumerate(todo):
            mid, key = op["id"], str(op["id"])
            if op["op"] == "complete":
                data = gql(ENTRY_Q, {"id": mid}, token)
                if data is None:
                    failed.append(mid)
                    continue
                med = data.get("Media") or {}
                cur = med.get("mediaListEntry")
                if cur and cur.get("status") in ("COMPLETED", "REPEATING"):
                    done.append(mid)  # already finished there: nothing to change, nothing to undo
                    continue
                eps = med.get("episodes") or 0
                r = gql(SAVE_SP if eps else SAVE_S, {"id": mid, "s": "COMPLETED", "p": eps} if eps
                        else {"id": mid, "s": "COMPLETED"}, token)
                entry = ((r or {}).get("SaveMediaListEntry") or {}).get("id")
                if not entry:
                    failed.append(mid)
                    continue
                marked[key] = {"entry": entry, "at": int(time.time()),
                               "prev": {"status": cur.get("status") or "PLANNING", "progress": cur.get("progress") or 0}
                               if cur else None}
                done.append(mid)
            else:
                rec = marked.get(key)
                if not isinstance(rec, dict):
                    done.append(mid)  # the mark changed nothing (or failed): nothing to put back
                    continue
                prev = rec.get("prev")
                if prev:
                    r = gql(SAVE_SP, {"id": mid, "s": prev.get("status") or "PLANNING",
                                      "p": int(prev.get("progress") or 0)}, token)
                    ok = bool((r or {}).get("SaveMediaListEntry"))
                else:
                    r = gql(DELETE, {"id": rec.get("entry")}, token)
                    ok = bool(((r or {}).get("DeleteMediaListEntry") or {}).get("deleted"))
                if ok:
                    marked.pop(key, None)
                    done.append(mid)
                else:
                    failed.append(mid)
    except RateLimited:
        error = "rate limited"
        failed += [op["id"] for op in todo[n:]]
    finally:
        save(MARKED, marked)
    print(json.dumps({"done": done, "failed": failed, "error": error}))


BANNER_PAGE = "query($ids:[Int]){ Page(perPage:50){ media(id_in:$ids, type:ANIME){ id bannerImage } } }"


def do_banners():
    have = load(BANNERS, {})
    now = time.time()
    all_ids = [m["id"] for m in state()["matches"].values() if isinstance(m, dict) and m.get("id")]
    al_ids = sorted({i for i in all_ids if isinstance(i, int)})
    kitsu_ids = sorted({i for i in all_ids if is_kitsu(i)})
    want = [i for i in al_ids if str(i) not in have or (not have[str(i)].get("path") and now - have[str(i)].get("at", 0) > BANNER_RETRY)]
    for n in range(0, len(want), 50):
        data = gql(BANNER_PAGE, {"ids": want[n:n + 50]})
        if not data:
            break
        for m in (data.get("Page") or {}).get("media") or []:
            url, dst = m.get("bannerImage") or "", ""
            if url:
                dst = _dl_banner(m["id"], url)
                if not dst:
                    continue
            have[str(m["id"])] = {"path": dst, "at": now}
        save(BANNERS, have)
    kwant = [i for i in kitsu_ids if i not in have or (not have[i].get("path") and now - have[i].get("at", 0) > BANNER_RETRY)]
    for kid in kwant:
        res = kitsu_get("/anime/%s" % kitsu_num(kid))
        if not res or not res.get("data"):
            continue
        url = kitsu_banner_url(res["data"].get("attributes") or {})
        dst = _dl_banner(kid, url) if url else ""
        have[kid] = {"path": dst, "at": now}
        save(BANNERS, have)
    print(json.dumps(have))


DETAILS_PAGE = """query($ids:[Int]){ Page(perPage:25){ media(id_in:$ids, type:ANIME){ id description(asHtml:false) genres
  averageScore studios(isMain:true){ nodes{ name } } relations{ edges{ relationType(version:2) node{ id type format episodes
  title{ native romaji } coverImage{ large } startDate{ year } } } } } } }"""


def clean_desc(text):
    """AniList's synopsis as plain text: <br> to line breaks, other tags and the "(Source: …)" / "Note:" tails gone."""
    t = re.sub(r"<br\s*/?>", "\n", text or "")
    t = re.sub(r"<[^>]+>", "", t)
    t = re.sub(r"\n?\s*\((Source|Sources)\b[^)]*\)[\s\S]*$", "", t)
    t = re.sub(r"\n\s*Note:[\s\S]*$", "", t)
    t = t.replace("&quot;", '"').replace("&amp;", "&").replace("&#039;", "'").replace("&mdash;", "—")
    return re.sub(r"\n{3,}", "\n\n", t).strip()


def do_details():
    have = load(DETAILS, {})
    now = time.time()
    all_ids = [m["id"] for m in state()["matches"].values() if isinstance(m, dict) and m.get("id")]
    al_ids = sorted({i for i in all_ids if isinstance(i, int)})
    kitsu_ids = sorted({i for i in all_ids if is_kitsu(i)})
    want = [i for i in al_ids if now - have.get(str(i), {}).get("at", 0) > DETAILS_RETRY]
    for n in range(0, len(want), 25):
        data = gql(DETAILS_PAGE, {"ids": want[n:n + 25]})
        if not data:
            break
        for m in (data.get("Page") or {}).get("media") or []:
            related = []
            for e in (m.get("relations") or {}).get("edges") or []:
                node = e.get("node") or {}
                if node.get("type") != "ANIME" or node.get("format") not in FORMATS:
                    continue
                cover = _dl_cover(node["id"], (node.get("coverImage") or {}).get("large") or "")
                title = node.get("title") or {}
                related.append({"id": node["id"], "rel": e.get("relationType") or "", "title": title.get("native") or title.get("romaji") or "",
                                "romaji": title.get("romaji") or "", "format": node.get("format") or "",
                                "year": (node.get("startDate") or {}).get("year") or 0, "episodes": node.get("episodes") or 0,
                                "cover": cover})
            have[str(m["id"])] = {"desc": clean_desc(m.get("description")), "genres": m.get("genres") or [],
                                  "score": m.get("averageScore") or 0,
                                  "studio": ((m.get("studios") or {}).get("nodes") or [{}])[0].get("name", "") if (m.get("studios") or {}).get("nodes") else "",
                                  "related": related, "at": now}
        save(DETAILS, have)
    kwant = [i for i in kitsu_ids if now - have.get(i, {}).get("at", 0) > DETAILS_RETRY]
    for kid in kwant:
        res = kitsu_get("/anime/%s" % kitsu_num(kid), {"include": "categories,mediaRelationships.destination,animeProductions.producer"})
        if not res or not res.get("data"):
            continue
        a = res["data"].get("attributes") or {}
        inc = res.get("included") or []
        by_key = {(x.get("type"), str(x.get("id"))): x for x in inc}
        genres = []
        for x in inc:
            if x.get("type") == "categories":
                ca = x.get("attributes") or {}
                if ca.get("title") and not ca.get("nsfw") and ca["title"] not in genres:
                    genres.append(ca["title"])
        studio = ""
        for x in inc:
            if x.get("type") == "producers":
                studio = (x.get("attributes") or {}).get("name") or ""
                if studio:
                    break
        related = []
        for x in inc:
            if x.get("type") != "mediaRelationships":
                continue
            rel = KITSU_REL_MAP.get((x.get("attributes") or {}).get("role") or "")
            if not rel:
                continue
            dest = ((x.get("relationships") or {}).get("destination") or {}).get("data") or {}
            if dest.get("type") != "anime" or not dest.get("id"):
                continue
            node = by_key.get(("anime", str(dest["id"])))
            if not node:
                continue
            na = node.get("attributes") or {}
            nt = na.get("titles") or {}
            rkid = "kitsu:" + str(node["id"])
            cover = _dl_cover(rkid, kitsu_cover_url(na))
            romaji = na.get("canonicalTitle") or nt.get("en_jp") or nt.get("en") or ""
            related.append({
                "id": rkid, "rel": rel, "title": nt.get("ja_jp") or romaji, "romaji": romaji,
                "format": kitsu_format(na), "year": kitsu_year(na) or 0, "episodes": na.get("episodeCount") or 0,
                "cover": cover,
            })
        try:
            sc = int(round(float(a.get("averageRating") or 0)))
        except (TypeError, ValueError):
            sc = 0
        have[kid] = {
            "desc": clean_desc(a.get("synopsis")), "genres": genres[:6],
            "score": sc, "studio": studio, "related": related, "at": now,
        }
        save(DETAILS, have)


def _dl_cover(mid, url):
    if not url:
        return ""
    dst = _cover_path(mid)
    if os.path.exists(dst):
        return dst
    try:
        os.makedirs(COVERS, exist_ok=True)
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": UA}), timeout=20) as r, open(dst + ".part", "wb") as f:
            f.write(r.read())
        os.replace(dst + ".part", dst)
        return dst
    except (urllib.error.URLError, OSError):
        return ""


def _dl_banner(mid, url):
    if not url:
        return ""
    dst = _banner_path(mid)
    if os.path.exists(dst):
        return dst
    try:
        os.makedirs(COVERS, exist_ok=True)
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": UA}), timeout=20) as r, open(dst + ".part", "wb") as f:
            f.write(r.read())
        os.replace(dst + ".part", dst)
        return dst
    except (urllib.error.URLError, OSError):
        return ""


PLANNING_VIEWER = "query{ Viewer{ id name } }"
PLANNING_LIST = """query($uid:Int){ MediaListCollection(userId:$uid, type:ANIME, status:PLANNING){
  lists{ entries{ media{ id title{ native romaji } coverImage{ large } format episodes duration averageScore genres
  startDate{ year } siteUrl isAdult } } } } }"""


def do_planning(force=False):
    now = time.time()
    cached = load(PLANNING, {})
    if not force and cached.get("at") and now - cached["at"] < GUIDE_TTL:
        print(json.dumps(cached, ensure_ascii=False))
        return
    token = (load(AUTH, {}) or {}).get("token") or ""
    if not token:
        out = {"items": [], "signedIn": False, "at": now}
        save(PLANNING, out)
        print(json.dumps(out, ensure_ascii=False))
        return
    v = gql(PLANNING_VIEWER, {}, token)
    uid = ((v or {}).get("Viewer") or {}).get("id")
    if not uid:
        out = {"items": cached.get("items") or [], "signedIn": False, "at": now}
        print(json.dumps(out, ensure_ascii=False))
        return
    data = gql(PLANNING_LIST, {"uid": uid}, token)
    seen, items = set(), []
    for lst in ((data or {}).get("MediaListCollection") or {}).get("lists") or []:
        for e in lst.get("entries") or []:
            m = e.get("media") or {}
            mid = m.get("id")
            if not mid or mid in seen or m.get("isAdult"):
                continue
            seen.add(mid)
            t = m.get("title") or {}
            cover = _dl_cover(mid, (m.get("coverImage") or {}).get("large") or "")
            items.append({
                "id": mid,
                "title": t.get("native") or t.get("romaji") or "",
                "romaji": t.get("romaji") or "",
                "cover": cover,
                "format": m.get("format") or "TV",
                "episodes": m.get("episodes") or 0,
                "duration": m.get("duration") or 24,
                "score": m.get("averageScore") or 0,
                "genres": m.get("genres") or [],
                "year": (m.get("startDate") or {}).get("year") or 0,
                "siteUrl": m.get("siteUrl") or ("https://anilist.co/anime/%d" % mid),
            })
    out = {"items": items, "signedIn": True, "at": now}
    save(PLANNING, out)
    print(json.dumps(out, ensure_ascii=False))


GUIDE_AIRING = """query($from:Int, $to:Int){ Page(perPage:50){ airingSchedules(airingAt_greater:$from, airingAt_lesser:$to, sort:TIME){
  id airingAt episode media{ id title{ native romaji } coverImage{ large } bannerImage description(asHtml:false)
  studios(isMain:true){ nodes{ name } } format episodes averageScore genres popularity isAdult } } } }"""

def do_guide(force=False):
    now = int(time.time())
    cached = load(GUIDE, {})
    if not force and cached.get("at") and now - cached["at"] < GUIDE_TTL:
        print(json.dumps(cached, ensure_ascii=False))
        return
    matched_ids = {m["id"] for m in state()["matches"].values() if isinstance(m, dict) and isinstance(m.get("id"), int)}
    planning_ids = {x["id"] for x in (load(PLANNING, {}).get("items") or []) if isinstance(x, dict) and x.get("id")}

    airing = []
    data = gql(GUIDE_AIRING, {"from": now - 1800, "to": now + 7 * 86400})
    for row in ((data or {}).get("Page") or {}).get("airingSchedules") or []:
        m = row.get("media") or {}
        mid = m.get("id")
        if not mid or m.get("isAdult"):
            continue
        in_lib = mid in matched_ids
        in_plan = mid in planning_ids
        # keep user's shows plus popular seasonal titles so the 7-day guide feels rich without noise
        if not in_lib and not in_plan and (m.get("popularity") or 0) < 12000:
            continue
        t = m.get("title") or {}
        cover = _dl_cover(mid, (m.get("coverImage") or {}).get("large") or "")
        banner = _dl_banner(mid, m.get("bannerImage") or "")
        studios = (m.get("studios") or {}).get("nodes") or []
        studio = studios[0].get("name", "") if studios else ""
        airing.append({
            "scheduleId": row.get("id") or 0,
            "id": mid,
            "airingAt": row.get("airingAt") or 0,
            "episode": row.get("episode") or 1,
            "title": t.get("native") or t.get("romaji") or "",
            "romaji": t.get("romaji") or "",
            "cover": cover,
            "banner": banner,
            "desc": clean_desc(m.get("description")),
            "studio": studio,
            "format": m.get("format") or "TV",
            "episodes": m.get("episodes") or 0,
            "score": m.get("averageScore") or 0,
            "genres": m.get("genres") or [],
            "inLibrary": in_lib,
            "inPlanning": in_plan,
        })

    # suggestions are scripts/anime_recs.py's now (anime-recs.json); the key stays for older readers
    out = {"airing": airing, "recommendations": [], "at": now}
    save(GUIDE, out)
    print(json.dumps(out, ensure_ascii=False))


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    force = "--force" in sys.argv[2:]
    if cmd == "logout":
        return do_logout()
    if cmd == "planning":
        try:
            return do_planning(force)
        except RateLimited:
            return print(json.dumps(load(PLANNING, {"items": [], "signedIn": False}), ensure_ascii=False))
    if cmd == "guide":
        try:
            return do_guide(force)
        except RateLimited:
            return print(json.dumps(load(GUIDE, {"airing": [], "recommendations": []}), ensure_ascii=False))
    if cmd == "details":
        try:
            return do_details()
        except RateLimited:
            return
    if cmd == "banners":
        try:
            return do_banners()
        except RateLimited:
            return print(json.dumps(load(BANNERS, {})))
    try:
        arg = json.loads(sys.stdin.read() or "null")
    except ValueError:
        return
    try:
        if cmd == "match":
            do_match(arg or [])
        elif cmd == "search":
            do_search((arg or {}).get("q") or "", (arg or {}).get("type") == "MANGA")
        elif cmd == "pin":
            do_pin(arg)
        elif cmd == "login":
            do_login(arg or {})
        elif cmd == "push":
            do_push(arg or [])
        elif cmd == "match_manga":
            do_match_manga(arg or [])
        elif cmd == "push_manga":
            do_push_manga(arg or [])
        elif cmd == "list":
            do_list(arg if isinstance(arg, list) else [])
        elif cmd == "client":
            s = state()
            s["clientId"] = (arg or {}).get("clientId") or ""
            save(FILE, s)
    except RateLimited:
        pass


if __name__ == "__main__":
    main()
