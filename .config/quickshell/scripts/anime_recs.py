#!/usr/bin/env python3
"""The shell's own anime suggestions. Seeds are the shows you watch and love (watch time, days you came back,
rewatches, finished seasons, the shell's heart, AniList favourites and list scores); candidates come from AniList's
and MyAnimeList's "people also liked" lists of the strongest seeds; our taste math (AniList tags, genres, studio)
and a variety pass rank them. Plan: ~/.claude/plans/improve-anime-suggestion-based-transient-garden-of-376142f7-980f-4c66-a4d7-62b63d5ad298.md

Files in <state>/quickshell/immersion/:
  anime-seeds.json  written by the shell (Services/AnimeRecs.qml), read here:
                    {at, shows: [{key, name, ids: [AniList ids], favorite, minutes, days, rewatched, last, firstAt,
                                  parts: [{id, watched, total, minutes}]}], dismissed: [AniList ids],
                     watched: [AniList ids marked watched from a suggestion: their franchise is never suggested
                               and their AniList list entry is no seed], roots: [anime folders]}  (a show whose folder name holds a candidate's title is never suggested,
                     even when the shell never matched it)
  anime-media.json  media cache {"<id>": {at, title, romaji, english, coverUrl, format, status, episodes, duration, score,
                    popularity, year, adult, genres, tags: [[name, rank]], studio, idMal, rels: [[id, rel, format]]}}
                    ({at, missing: true} for an id AniList did not return)
  anime-pools.json  {viewer: {at, id, favs: [ids], list: {"<id>": [status, score100, progress, updatedAt, repeat]}},
                     anilist: {"<id>": {at, recs: [[id, rating]]}}, mal: {"<malId>": {at, recs: [[malId, votes]]}},
                     malmap: {"<malId>": AniList id | 0}, sources: {anilist, mal}}
  anime-recs.json   the result, read by the shell and TV:
                    {at, items: [{id, title, romaji, becauseOf, seedKey, seedId, seedSignal, sharedTag, reason,
                                  sources: ["anilist", "mal"], matchScore, planning, cover, format, episodes, score,
                                  genres, year, siteUrl}],
                     seeds: [{key, name, id, w, minutes, days, heart, alfav, note}], taste: [tag names],
                     sources: {anilist: ok|limited|error, mal: ok|off|limited|error}}
MAL client id: <state>/quickshell/mal-auth.json {clientId} (mode 600, outside the dotfiles repo).

  anime_recs.py fetch [--force]  refresh what is stale over the network, then rank
  anime_recs.py rank             rank from the caches (no API calls; only a missing cover is downloaded)
fetch and rank take the seeds object on stdin when it isn't a terminal (the shell sends it there; it is kept in
anime-seeds.json); with an empty stdin they use the file.
  anime_recs.py malclient        store the MAL client id: stdin {clientId} or a bare id, else a prompt in a terminal
Each prints one JSON status line: {ok, items, sources, error?}.
"""
import json
import math
import os
import re
import sys
import time
import urllib.error
import urllib.request

sys.dont_write_bytecode = True
# -I leaves the script's own folder off sys.path; anilist.py is our sibling (token, gql pacing, covers)
sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
import anilist as al  # noqa: E402

DIR = al.DIR
SEEDS = os.path.join(DIR, "anime-seeds.json")
MEDIA = os.path.join(DIR, "anime-media.json")
POOLS = os.path.join(DIR, "anime-pools.json")
OUT = os.path.join(DIR, "anime-recs.json")
MAL_AUTH = os.path.join(al.STATE, "mal-auth.json")
MAL_API = "https://api.myanimelist.net/v2"

MEDIA_TTL = 30 * 86400
AL_TTL = 86400
MAL_TTL = 7 * 86400
VIEWER_TTL = 3 * 3600

# relations that keep two entries in one franchise (ADAPTATION/SOURCE/CHARACTER/OTHER don't)
FRANCHISE = {"PREQUEL", "SEQUEL", "PARENT", "SIDE_STORY", "SPIN_OFF", "ALTERNATIVE", "SUMMARY", "COMPILATION",
             "CONTAINS"}
REC_FORMATS = {"TV", "TV_SHORT", "ONA", "MOVIE", "OVA"}
ROOT_FORMATS = ("TV", "TV_SHORT", "ONA", "MOVIE")
TOP_SEEDS = 10     # seeds whose rec lists are asked for
SEED_FLOOR = 0.05  # ...if their weight is at least this share of the strongest seed's (and at least SEED_MIN)
SEED_MIN = 0.3
IDS_PER_SEED = 3   # entries of one seed franchise asked for recs
KEEP = 20          # suggestions kept
LAMBDA = 0.75      # variety pass: score vs likeness to what is already picked
REPEAT = 0.05      # variety pass: cost of each earlier pick led by the same seed (keeps the top of the row mixed)
FAIR = 0.10        # ...and of each pick past the seed's fair share (KEEP x its weight share), so 19 minutes of a
                   # show don't earn as many slots as 5 hours of another
MIN_MATCH = 0.10   # a pick under this final score is dropped rather than padding the list
STALL_MIN = 5      # a show counts as stalled only after this many minutes (not a file opened by mistake)

MEDIA_FIELDS = """id idMal type format status episodes duration averageScore popularity isAdult
  title{ native romaji english } coverImage{ large } startDate{ year } genres
  tags{ name rank isMediaSpoiler isGeneralSpoiler isAdult }
  studios(isMain:true){ nodes{ name } }
  relations{ edges{ relationType(version:2) node{ id type format } } }"""
MEDIA_PAGE = "query($ids:[Int]){ Page(perPage:50){ media(id_in:$ids, type:ANIME){ %s } } }" % MEDIA_FIELDS
MAL_PAGE = "query($ids:[Int]){ Page(perPage:50){ media(idMal_in:$ids, type:ANIME){ %s } } }" % MEDIA_FIELDS
AL_RECS = """query($ids:[Int]){ Page(perPage:50){ media(id_in:$ids, type:ANIME){ id
  recommendations(sort:[RATING_DESC], perPage:15){ nodes{ rating mediaRecommendation{ id } } } } } }"""
VIEWER = "query{ Viewer{ id favourites{ anime(perPage:50){ nodes{ id } } } } }"
LIST = """query($uid:Int){ MediaListCollection(userId:$uid, type:ANIME){ lists{ entries{ mediaId status
  score(format:POINT_100) progress repeat updatedAt media{ %s } } } } }""" % MEDIA_FIELDS


class MalAuthError(Exception):
    pass


# ---------------------------------------------------------------- pure part (scripts/test_anime_recs.py)

class Groups:
    """Union-find over AniList ids."""

    def __init__(self):
        self.up = {}

    def find(self, i):
        self.up.setdefault(i, i)
        while self.up[i] != i:
            self.up[i] = self.up[self.up[i]]
            i = self.up[i]
        return i

    def union(self, a, b):
        ra, rb = self.find(a), self.find(b)
        if ra != rb:
            self.up[max(ra, rb)] = min(ra, rb)


def franchise_of(media):
    g = Groups()
    for k, m in media.items():
        for rid, rel, _fmt in m.get("rels") or []:
            if rel in FRANCHISE:
                g.union(int(k), rid)
    return g


def media_record(m, now):
    """An AniList Media object as a cache record."""
    title = m.get("title") or {}
    studios = (m.get("studios") or {}).get("nodes") or []
    rels = []
    for e in (m.get("relations") or {}).get("edges") or []:
        node = e.get("node") or {}
        if node.get("type") == "ANIME" and node.get("id"):
            rels.append([node["id"], e.get("relationType") or "", node.get("format") or ""])
    tags = [[t["name"], t.get("rank") or 0] for t in m.get("tags") or []
            if t.get("name") and not (t.get("isMediaSpoiler") or t.get("isGeneralSpoiler") or t.get("isAdult"))]
    return {"at": now, "title": title.get("native") or title.get("romaji") or "", "romaji": title.get("romaji") or "",
            "english": title.get("english") or "",
            "coverUrl": (m.get("coverImage") or {}).get("large") or "", "format": m.get("format") or "",
            "status": m.get("status") or "", "episodes": m.get("episodes") or 0, "duration": m.get("duration") or 0,
            "score": m.get("averageScore") or 0, "popularity": m.get("popularity") or 0,
            "year": (m.get("startDate") or {}).get("year") or 0, "adult": bool(m.get("isAdult")),
            "genres": m.get("genres") or [], "tags": tags, "studio": studios[0].get("name", "") if studios else "",
            "idMal": m.get("idMal") or 0, "rels": rels}


def norm(v):
    n = math.sqrt(sum(x * x for x in v.values()))
    return {k: x / n for k, x in v.items()} if n > 0 else {}


def dot(a, b):
    if len(a) > len(b):
        a, b = b, a
    return sum(x * b.get(k, 0.0) for k, x in a.items())


def raw_vec(m):
    v = {}
    for name, rank in (m or {}).get("tags") or []:
        v["t:" + name] = rank / 100.0
    for g in (m or {}).get("genres") or []:
        v["g:" + g] = 0.6
    if (m or {}).get("studio"):
        v["s:" + m["studio"]] = 0.4
    return v


def idf_of(media):
    """How telling each tag/genre/studio is: rare across the cache (the seeds and their neighbourhood) = telling,
    so "Female Protagonist" on nearly everything weighs less than "Iyashikei"."""
    df, n = {}, 0
    for m in media.values():
        if m.get("missing"):
            continue
        n += 1
        for k in raw_vec(m):
            df[k] = df.get(k, 0) + 1
    return {k: math.log((1 + n) / (1 + d)) + 1 for k, d in df.items()}


def vec_of(m, idf=None):
    """An entry's taste vector: tags by relevance, genres, main studio, each by how telling it is (L2-normalised)."""
    v = raw_vec(m)
    if idf:
        v = {k: x * idf.get(k, 1.0) for k, x in v.items()}
    return norm(v)


def _plain(t):
    """A title or folder name reduced for comparing: no [tags] or (notes), lower case, letters and digits only."""
    t = re.sub(r"\[[^\]]*\]|\([^)]*\)|【[^】]*】", " ", t or "").lower()
    return "".join(ch for ch in t if ch.isalnum())


def owned_names(roots):
    out = []
    for r in roots or []:
        try:
            out += [_plain(n) for n in os.listdir(r)]
        except OSError:
            pass
    return [n for n in out if n]


def on_disk(m, owned):
    for t in (m.get("romaji"), m.get("english"), m.get("title")):
        p = _plain(t)
        if len(p) >= 5 and any(p in n for n in owned):
            return True
    return False


def known(media, i):
    m = media.get(str(i))
    return m if m and not m.get("missing") else None


def weigh(g, mean, now):
    """A seed's weight and a note ("" | "stalled" | "dropped"). g: minutes, days, rewatched, finished, last,
    heart, alfav, scores (POINT_100, 0 = unscored), dropped, started, frac (watched share, 1 when unknown)."""
    base = math.log2(1 + g["minutes"] / 24.0) * (1 + 0.15 * min(g["days"], 10)) + min(1.5, 0.5 * g["rewatched"])
    if g["finished"]:
        base *= 1.3
    age = (now - g["last"]) / 86400.0 if g["last"] > 0 else 3650.0
    base *= 0.5 + 0.5 * 2 ** (-max(0.0, age) / 90.0)
    fav = (3.0 if g["heart"] else 0.0) + (2.5 if g["alfav"] else 0.0)
    sc = [s for s in g["scores"] if s > 0]
    adj = (sum(sc) / len(sc) - mean) / 15.0 if sc and mean > 0 else 0.0
    loved = fav > 0 or adj > 0
    if g["dropped"] and not g["finished"] and not loved:
        return -1.5, "dropped"
    if g["minutes"] >= STALL_MIN and not g["finished"] and g["frac"] < 0.3 and age > 45 and not loved:
        return -1.0, "stalled"
    return base + fav + adj, ""


def _new_group(root):
    return {"root": root, "ids": set(), "key": "", "name": "", "rep": 0, "repMin": -1.0, "minutes": 0.0,
            "listMin": 0.0, "days": 0, "rewatched": 0, "finished": False, "last": 0, "heart": False, "alfav": False,
            "scores": [], "dropped": False, "started": False, "frac": 1.0, "fracSeen": False, "listRep": 0,
            "listProg": -1, "showIds": []}


def build_seeds(seeds_in, viewer, media, now):
    """Seed groups (one per franchise), weighted, strongest first."""
    fr = franchise_of(media)
    shows = [s for s in (seeds_in or {}).get("shows") or [] if isinstance(s, dict)]
    for s in shows:
        ids = [i for i in s.get("ids") or [] if isinstance(i, int)]
        for i in ids[1:]:
            fr.union(ids[0], i)
    groups = {}

    def grp(i):
        r = fr.find(i)
        return groups.setdefault(r, _new_group(r))

    for s in shows:
        ids = [i for i in s.get("ids") or [] if isinstance(i, int)]
        if not ids:
            continue
        g = grp(ids[0])
        g["ids"].update(ids)
        mins = float(s.get("minutes") or 0)
        g["minutes"] += mins
        g["days"] += int(s.get("days") or 0)
        g["rewatched"] += int(s.get("rewatched") or 0)
        g["last"] = max(g["last"], int(s.get("last") or 0))
        g["heart"] = g["heart"] or bool(s.get("favorite"))
        g["started"] = g["started"] or mins > 0
        if mins > g["repMin"]:
            g["repMin"] = mins
            g["key"] = s.get("key") or ""
            g["name"] = s.get("name") or ""
            g["showIds"] = ids
            parts = sorted((p for p in s.get("parts") or [] if isinstance(p.get("id"), int)),
                           key=lambda p: -(p.get("minutes") or 0))
            g["rep"] = parts[0]["id"] if parts else ids[0]
        for p in s.get("parts") or []:
            total, watched = int(p.get("total") or 0), int(p.get("watched") or 0)
            if total > 0 and watched >= total:
                g["finished"] = True
            if total > 0 and (p.get("minutes") or 0) > 0:
                f = watched / total
                g["frac"] = f if not g["fracSeen"] else max(g["frac"], f)
                g["fracSeen"] = True

    vw = viewer or {}
    lst = vw.get("list") or {}
    # marked watched from a suggestion: AniList lists it COMPLETED, but nothing says you liked it
    watched = {i for i in (seeds_in or {}).get("watched") or [] if isinstance(i, int)}
    for sid, e in lst.items():
        status, score, progress, updated, repeat = (list(e) + [0] * 5)[:5]
        i = int(sid)
        if status == "PLANNING" or i in watched:
            continue
        g = grp(i)
        g["ids"].add(i)
        m = known(media, i) or {}
        g["listMin"] += (progress or 0) * (m.get("duration") or 24)
        g["last"] = max(g["last"], updated or 0)
        g["rewatched"] += repeat or 0
        if status in ("COMPLETED", "REPEATING"):
            g["finished"] = True
        if status == "DROPPED":
            g["dropped"] = True
        if score:
            g["scores"].append(score)
        if (progress or 0) > g["listProg"]:
            g["listProg"] = progress or 0
            g["listRep"] = i
    for i in vw.get("favs") or []:
        g = grp(i)
        g["ids"].add(i)
        g["alfav"] = True
        g["listRep"] = g["listRep"] or i

    scored = [e[1] for e in lst.values() if len(e) > 1 and e[1]]
    mean = sum(scored) / len(scored) if scored else 0.0
    out = []
    for g in groups.values():
        g["minutes"] = max(g["minutes"], g["listMin"])
        if not g["rep"]:
            g["rep"] = g["listRep"] or min(g["ids"])
        m = known(media, name_id(g, media))
        if m:
            g["name"] = m.get("title") or m.get("romaji") or g["name"]
        if not g["key"]:
            g["key"] = "al:%d" % g["rep"]
        g["w"], g["note"] = weigh(g, mean, now)
        if abs(g["w"]) >= 0.05:
            out.append(g)
    out.sort(key=lambda g: -g["w"])
    return out, fr


def name_id(g, media):
    """The entry a seed is named after: the earliest TV season (else movie...) of the show you watched, not the
    franchise's (Love Live! Sunshine!! stays Sunshine!!, not School idol project), nor its latest season."""
    ids = [i for i in (g["showIds"] or sorted(g["ids"])) if known(media, i)]
    if not ids:
        return g["rep"]
    m = lambda i: known(media, i)
    fmt = lambda i: ROOT_FORMATS.index(m(i).get("format")) if m(i).get("format") in ROOT_FORMATS else 9
    return min(ids, key=lambda i: (fmt(i) > 1, m(i).get("year") or 9999, fmt(i), i))


def rec_ids(g, viewer, media):
    """The entries of a seed franchise whose rec lists count: the main one first, then the most watched."""
    lst = (viewer or {}).get("list") or {}
    rest = sorted((i for i in g["ids"] if i != g["rep"] and known(media, i)),
                  key=lambda i: (-((lst.get(str(i)) or [0, 0, 0])[2] or 0), i))
    return ([g["rep"]] + rest)[:IDS_PER_SEED]


def root_of(i, media):
    """Walk PREQUEL edges (through OVAs and specials) back to the franchise's first TV season or movie, as far as
    the cache knows: Maidragon S -> its Valentine OVA -> Maidragon."""
    seen, cur, best = {i}, i, i
    for _ in range(8):
        m = known(media, cur)
        if not m:
            break
        pre = [r for r in m.get("rels") or [] if r[1] == "PREQUEL" and known(media, r[0])]
        if not pre:
            break
        pre.sort(key=lambda r: ROOT_FORMATS.index(r[2]) if r[2] in ROOT_FORMATS else len(ROOT_FORMATS))
        nxt = pre[0][0]
        if nxt in seen:
            break
        seen.add(nxt)
        cur = nxt
        if (known(media, cur) or {}).get("format") in ROOT_FORMATS:
            best = cur
    return best


def hours(minutes):
    return "%d h" % round(minutes / 60) if minutes >= 60 else ""


def rank(seeds_in, viewer, pools, media, now):
    """The whole ranking, no network: returns the anime-recs.json object (without `sources`)."""
    seeds, fr = build_seeds(seeds_in, viewer, media, now)
    idf = idf_of(media)
    floor = max(SEED_MIN, SEED_FLOOR * max((g["w"] for g in seeds), default=0.0))
    pos = [g for g in seeds if g["w"] >= floor]
    taste = {}
    gvec = {}
    for g in seeds:
        v = {}
        for i in g["ids"]:
            m = known(media, i)
            if m:
                for k, x in vec_of(m, idf).items():
                    v[k] = v.get(k, 0.0) + x
        gvec[g["root"]] = norm(v)
        for k, x in gvec[g["root"]].items():
            taste[k] = taste.get(k, 0.0) + g["w"] * x
    taste = norm(taste)

    lst = (viewer or {}).get("list") or {}
    seen_roots = set()
    for i in [i for g in seeds for i in g["ids"]]:
        seen_roots.add(fr.find(i))
    for s in (seeds_in or {}).get("shows") or []:
        for i in s.get("ids") or []:
            if isinstance(i, int):
                seen_roots.add(fr.find(i))
    for sid, e in lst.items():
        if e and e[0] != "PLANNING":
            seen_roots.add(fr.find(int(sid)))
    for key in ("library", "watched"):
        for i in (seeds_in or {}).get(key) or []:
            if isinstance(i, int):
                seen_roots.add(fr.find(i))
    dismissed = {int(x) for x in (seeds_in or {}).get("dismissed") or [] if str(x).lstrip("-").isdigit()}
    owned = (seeds_in or {}).get("owned") or []

    top = pos[:TOP_SEEDS]
    wmax = top[0]["w"] if top else 1.0
    cands = {}
    for g in top:
        wn = g["w"] / wmax
        ids = rec_ids(g, viewer, media)
        for src in ("anilist", "mal"):
            votes = {}
            for i in ids:
                if src == "anilist":
                    recs = ((pools.get("anilist") or {}).get(str(i)) or {}).get("recs") or []
                else:
                    mal = (known(media, i) or {}).get("idMal") or 0
                    raw = ((pools.get("mal") or {}).get(str(mal)) or {}).get("recs") or [] if mal else []
                    mm = pools.get("malmap") or {}
                    recs = [[mm.get(str(a)) or 0, v] for a, v in raw]
                for cid, v in recs:
                    if not cid or v <= 0:
                        continue
                    r = root_of(cid, media)
                    votes[r] = max(votes.get(r, 0), v)
            if not votes:
                continue
            vmax = max(votes.values())
            for c, v in votes.items():
                share = wn * math.log2(1 + v) / math.log2(1 + vmax)
                cd = cands.setdefault(c, {"id": c, "collab": 0.0, "src": set(), "by": {}})
                cd["collab"] += share
                cd["src"].add(src)
                cd["by"][g["root"]] = cd["by"].get(g["root"], 0.0) + share

    byroot = {g["root"]: g for g in seeds}
    scored = []
    for c, cd in cands.items():
        m = known(media, c)
        if (not m or c in dismissed or fr.find(c) in seen_roots or m.get("adult")
                or m.get("status") == "NOT_YET_RELEASED" or m.get("format") not in REC_FORMATS
                or on_disk(m, owned)):
            continue
        if len(cd["src"]) > 1:
            cd["collab"] *= 1.15
        cd["vec"] = vec_of(m, idf)
        cd["content"] = dot(taste, cd["vec"])
        cd["quality"] = max(-1.0, min(1.0, ((m.get("score") or 70) - 70) / 30.0))
        cd["m"] = m
        scored.append(cd)
    cmax = max((cd["collab"] for cd in scored), default=1.0) or 1.0
    best = {}
    for cd in scored:
        cd["final"] = 0.55 * cd["collab"] / cmax + 0.35 * cd["content"] + 0.10 * cd["quality"]
        f = fr.find(cd["id"])
        if f not in best or cd["final"] > best[f]["final"]:
            best[f] = cd
    pool = sorted(best.values(), key=lambda cd: -cd["final"])

    tw = sum(g["w"] for g in top) or 1.0
    fair = {g["root"]: KEEP * g["w"] / tw for g in top}
    picked, per = [], {}
    while pool and len(picked) < KEEP:
        choice, val = None, -1e9
        for cd in pool:
            seed = max(cd["by"], key=cd["by"].get)
            sim = max((dot(cd["vec"], p["vec"]) for p in picked), default=0.0)
            k = per.get(seed, 0)
            v = LAMBDA * cd["final"] - (1 - LAMBDA) * sim - REPEAT * k - FAIR * max(0.0, k + 1 - fair.get(seed, 0.0))
            if v > val:
                choice, val = cd, v
        pool.remove(choice)
        if choice["final"] < MIN_MATCH:
            continue
        seed = max(choice["by"], key=choice["by"].get)
        per[seed] = per.get(seed, 0) + 1
        picked.append(choice)

    items = []
    for cd in picked:
        m, g = cd["m"], byroot[max(cd["by"], key=cd["by"].get)]
        signal = "♥" if g["heart"] or g["alfav"] else (hours(g["minutes"]) or ("%d days" % g["days"] if g["days"] >= 3 else ""))
        shared = max(((k, taste.get(k, 0.0) * x) for k, x in cd["vec"].items() if k.startswith("t:")),
                     key=lambda kv: kv[1], default=("", 0.0))
        tag = shared[0][2:] if shared[1] > 0 else ""
        items.append({
            "id": cd["id"], "title": m.get("title") or m.get("romaji") or "", "romaji": m.get("romaji") or "",
            "becauseOf": g["name"], "seedKey": g["key"], "seedId": g["rep"], "seedSignal": signal, "sharedTag": tag,
            "reason": " · ".join(x for x in ("Like " + g["name"], signal, tag) if x),
            "sources": sorted(cd["src"]), "matchScore": max(0, min(100, round(100 * cd["final"]))),
            "planning": (lst.get(str(cd["id"])) or [""])[0] == "PLANNING",
            "cover": "", "coverUrl": m.get("coverUrl") or "", "format": m.get("format") or "TV",
            "episodes": m.get("episodes") or 0, "score": m.get("score") or 0, "genres": m.get("genres") or [],
            "year": m.get("year") or 0, "siteUrl": "https://anilist.co/anime/%d" % cd["id"],
        })
    tops = sorted(((k[2:], x) for k, x in taste.items() if k.startswith("t:") and x > 0), key=lambda kv: -kv[1])
    return {
        "at": int(now), "items": items, "taste": [k for k, _ in tops[:8]],
        "seeds": [{"key": g["key"], "name": g["name"], "id": g["rep"], "w": round(g["w"], 2),
                   "minutes": round(g["minutes"]), "days": g["days"], "heart": g["heart"], "alfav": g["alfav"],
                   "note": g["note"]} for g in seeds[:TOP_SEEDS]],
    }


# ---------------------------------------------------------------- network part

def ensure_media(ids, media, now, force=False):
    want = sorted({i for i in ids if isinstance(i, int) and i > 0
                   and (force or now - (media.get(str(i)) or {}).get("at", 0) > MEDIA_TTL)})
    for n in range(0, len(want), 50):
        chunk = want[n:n + 50]
        data = al.gql(MEDIA_PAGE, {"ids": chunk})
        if data is None:
            return False
        got = set()
        for m in (data.get("Page") or {}).get("media") or []:
            media[str(m["id"])] = media_record(m, now)
            got.add(m["id"])
        for i in chunk:
            if i not in got:
                media[str(i)] = {"at": now, "missing": True}
    return True


def fetch_viewer(token, media, now):
    d = al.gql(VIEWER, {}, token)
    vw = (d or {}).get("Viewer")
    if not vw:
        return None
    favs = [n["id"] for n in (((vw.get("favourites") or {}).get("anime") or {}).get("nodes") or []) if n.get("id")]
    d2 = al.gql(LIST, {"uid": vw["id"]}, token)
    if d2 is None:
        return None
    lst = {}
    for group in ((d2.get("MediaListCollection") or {}).get("lists") or []):
        for e in group.get("entries") or []:
            m = e.get("media") or {}
            if m.get("id"):
                media[str(m["id"])] = media_record(m, now)
            lst[str(e.get("mediaId"))] = [e.get("status") or "", e.get("score") or 0, e.get("progress") or 0,
                                          e.get("updatedAt") or 0, e.get("repeat") or 0]
    return {"at": now, "id": vw["id"], "favs": favs, "list": lst}


def mal_get(path, cid):
    req = urllib.request.Request(MAL_API + path, headers={"X-MAL-CLIENT-ID": cid, "Accept": "application/json",
                                                          "User-Agent": al.UA})
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        if e.code in (400, 401, 403):
            raise MalAuthError(e.code)
        if e.code == 429:
            raise al.RateLimited()
        if e.code == 404:
            return {}
        return None
    except (urllib.error.URLError, OSError, ValueError):
        return None


def fetch_mal(mal_ids, pools, cid, now, force):
    mal = pools.setdefault("mal", {})
    status = "ok"
    for i, mid in enumerate(mal_ids):
        if not force and now - (mal.get(str(mid)) or {}).get("at", 0) <= MAL_TTL:
            continue
        if i:
            time.sleep(0.5)
        try:
            d = mal_get("/anime/%d?fields=recommendations" % mid, cid)
        except MalAuthError:
            return "error"
        except al.RateLimited:
            return "limited"
        if d is None:
            status = "error"
            continue
        recs = [[x["node"]["id"], x.get("num_recommendations") or 0]
                for x in d.get("recommendations") or [] if (x.get("node") or {}).get("id")]
        mal[str(mid)] = {"at": now, "recs": recs}
    return status


def map_mal(pools, media, now):
    mm = pools.setdefault("malmap", {})
    want = sorted({a for e in (pools.get("mal") or {}).values() for a, _ in e.get("recs") or [] if str(a) not in mm})
    for n in range(0, len(want), 50):
        chunk = want[n:n + 50]
        data = al.gql(MAL_PAGE, {"ids": chunk})
        if data is None:
            return
        for m in (data.get("Page") or {}).get("media") or []:
            media[str(m["id"])] = media_record(m, now)
            if m.get("idMal"):
                mm[str(m["idMal"])] = m["id"]
        for a in chunk:
            mm.setdefault(str(a), 0)


def cand_ids(seeds, viewer, pools, media):
    out = set()
    mm = pools.get("malmap") or {}
    for g in [g for g in seeds if g["w"] > 0][:TOP_SEEDS]:
        for i in rec_ids(g, viewer, media):
            out.update(c for c, _ in ((pools.get("anilist") or {}).get(str(i)) or {}).get("recs") or [])
            mal = (known(media, i) or {}).get("idMal") or 0
            for a, _ in ((pools.get("mal") or {}).get(str(mal)) or {}).get("recs") or []:
                if mm.get(str(a)):
                    out.add(mm[str(a)])
    return out


def mal_client():
    return (al.load(MAL_AUTH, {}) or {}).get("clientId") or ""


def write_out(res, sources, download):
    for it in res["items"]:
        path = al._cover_path(it["id"])
        it["cover"] = path if os.path.exists(path) else (al._dl_cover(it["id"], it["coverUrl"]) if download else "")
    res["sources"] = sources
    al.save(OUT, res)
    print(json.dumps({"ok": True, "items": len(res["items"]), "sources": sources}))


def stdin_seeds():
    """Seeds sent on stdin (kept in anime-seeds.json), else the file's."""
    if not sys.stdin.isatty():
        try:
            obj = json.loads(sys.stdin.read() or "null")
        except ValueError:
            obj = None
        if isinstance(obj, dict) and isinstance(obj.get("shows"), list):
            al.save(SEEDS, obj)
            return with_owned(obj)
    return with_owned(al.load(SEEDS, {}))


def with_owned(seeds):
    """Add what is on disk: the folder names under the roots, and every AniList id the shell matched a folder to
    (watched or not)."""
    seeds["owned"] = owned_names(seeds.get("roots"))
    seeds["library"] = sorted({m["id"] for m in al.state()["matches"].values()
                               if isinstance(m, dict) and isinstance(m.get("id"), int)})
    return seeds


def do_fetch(force):
    now = int(time.time())
    seeds_in = stdin_seeds()
    media = al.load(MEDIA, {})
    pools = al.load(POOLS, {})
    sources = {"anilist": "ok", "mal": "off"}
    try:
        token = (al.load(al.AUTH, {}) or {}).get("token") or ""
        if token and (force or now - (pools.get("viewer") or {}).get("at", 0) > VIEWER_TTL):
            vw = fetch_viewer(token, media, now)
            if vw:
                pools["viewer"] = vw
            else:
                sources["anilist"] = "error"
        viewer = pools.get("viewer") if token else None
        local = [i for s in seeds_in.get("shows") or [] for i in s.get("ids") or []]
        ensure_media(local + list((viewer or {}).get("favs") or []), media, now)
        seeds, _ = build_seeds(seeds_in, viewer, media, now)
        top = [g for g in seeds if g["w"] > 0][:TOP_SEEDS]
        ids = [i for g in top for i in rec_ids(g, viewer, media)]
        al_pool = pools.setdefault("anilist", {})
        want = [i for i in ids if force or now - (al_pool.get(str(i)) or {}).get("at", 0) > AL_TTL]
        for n in range(0, len(want), 50):
            data = al.gql(AL_RECS, {"ids": want[n:n + 50]})
            if data is None:
                sources["anilist"] = "error"
                break
            got = {}
            for m in (data.get("Page") or {}).get("media") or []:
                got[m["id"]] = [[(nd.get("mediaRecommendation") or {}).get("id"), nd.get("rating") or 0]
                                for nd in (m.get("recommendations") or {}).get("nodes") or []
                                if (nd.get("mediaRecommendation") or {}).get("id")]
            for i in want[n:n + 50]:
                al_pool[str(i)] = {"at": now, "recs": got.get(i, [])}
        cid = mal_client()
        if cid:
            mal_ids = [m["idMal"] for m in (known(media, i) for i in ids) if m and m.get("idMal")]
            sources["mal"] = fetch_mal(mal_ids, pools, cid, now, force)
            map_mal(pools, media, now)
        cands = cand_ids(seeds, viewer, pools, media)
        ensure_media(cands, media, now)
        for _ in range(4):  # back to the first seasons of sequels the lists name (through OVAs and specials)
            pre = {r[0] for c in cands for r in (known(media, c) or {}).get("rels") or []
                   if r[1] == "PREQUEL" and str(r[0]) not in media}
            if not pre:
                break
            ensure_media(pre, media, now)
            cands |= pre
    except al.RateLimited:
        sources["anilist"] = "limited"
    finally:
        al.save(MEDIA, media)
        pools["sources"] = sources
        al.save(POOLS, pools)
    token = (al.load(al.AUTH, {}) or {}).get("token") or ""
    res = rank(seeds_in, pools.get("viewer") if token else None, pools, media, now)
    write_out(res, sources, True)


def do_rank():
    pools = al.load(POOLS, {})
    token = (al.load(al.AUTH, {}) or {}).get("token") or ""
    res = rank(stdin_seeds(), pools.get("viewer") if token else None, pools, al.load(MEDIA, {}), int(time.time()))
    # a heart or a skip can bring in an item the last fetch had no cover for
    write_out(res, pools.get("sources") or {"anilist": "ok", "mal": "off"}, True)


def do_malclient():
    if sys.stdin.isatty():
        cid = input("MyAnimeList client ID: ").strip()
    else:
        raw = sys.stdin.read().strip()
        try:
            cid = str((json.loads(raw) or {}).get("clientId") or "").strip()
        except (ValueError, AttributeError):
            cid = raw
    if not cid:
        return print(json.dumps({"ok": False, "error": "no client id"}))
    try:
        d = mal_get("/anime/1?fields=id", cid)
    except MalAuthError as e:
        return print(json.dumps({"ok": False, "error": "MAL refused the client id (HTTP %s)" % e.args[0]}))
    except al.RateLimited:
        d = {}
    al.save(MAL_AUTH, {"clientId": cid}, mode=0o600)
    print(json.dumps({"ok": True, "checked": d is not None}))


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "fetch":
        return do_fetch("--force" in sys.argv[2:])
    if cmd == "rank":
        return do_rank()
    if cmd == "malclient":
        return do_malclient()
    print(json.dumps({"ok": False, "error": "usage: anime_recs.py fetch [--force] | rank | malclient"}))


if __name__ == "__main__":
    main()
