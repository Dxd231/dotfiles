#!/usr/bin/env python3
"""Tests for scripts/anime_recs.py (pure ranking + an offline `rank` run): python3 scripts/test_anime_recs.py"""
import json
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SCRIPT = os.path.join(HERE, "anime_recs.py")
TMP = tempfile.mkdtemp(prefix="anime-recs-test-")
os.environ["XDG_STATE_HOME"] = TMP  # before the import: the module's paths come from it
sys.dont_write_bytecode = True
sys.path.insert(0, HERE)
import anime_recs as ar  # noqa: E402

fails = 0
NOW = 1_800_000_000
DAY = 86400


def check(name, cond, detail=""):
    global fails
    print(("ok   " if cond else "FAIL ") + name + ("" if cond else "  " + str(detail)))
    if not cond:
        fails += 1


def m(title, tags=(), genres=(), studio="", rels=(), fmt="TV", score=75, status="FINISHED", adult=False, idMal=0):
    return {"at": NOW, "title": title, "romaji": title, "coverUrl": "", "format": fmt, "status": status,
            "episodes": 12, "duration": 24, "score": score, "popularity": 1000, "year": 2015, "adult": adult,
            "genres": list(genres), "tags": [list(t) for t in tags], "studio": studio, "idMal": idMal,
            "rels": [list(r) for r in rels]}


MEDIA = {
    "1": m("ご注文はうさぎですか？", [("Iyashikei", 90), ("Cafe", 80)], ["Slice of Life", "Comedy"], "White Fox",
           [(2, "SEQUEL", "TV")], idMal=1001),
    "2": m("ご注文はうさぎですか？？", [("Iyashikei", 90)], ["Slice of Life"], "White Fox", [(1, "PREQUEL", "TV")]),
    "10": m("響け！ユーフォニアム", [("Music", 95), ("School Club", 85)], ["Drama", "Music"], "Kyoto Animation",
            [(42, "SIDE_STORY", "MOVIE")]),
    "20": m("とある科学の超電磁砲", [("Super Power", 90)], ["Action", "Sci-Fi"], "J.C.Staff", [(21, "PARENT", "TV")]),
    "21": m("とある魔術の禁書目録", [("Super Power", 80)], ["Action"], "J.C.Staff", [(20, "SPIN_OFF", "TV")]),
    "22": m("とある科学の超電磁砲T", [("Super Power", 90)], ["Action"], "J.C.Staff", [(20, "PREQUEL", "TV")]),
    "30": m("ゆるキャン△", [("Iyashikei", 92), ("Camping", 90)], ["Slice of Life"], "C-Station", score=83),
    "31": m("きんいろモザイク", [("Iyashikei", 70), ("Cute Girls Doing Cute Things", 90)], ["Slice of Life", "Comedy"]),
    "32": m("のんのんびより", [("Iyashikei", 95), ("Rural", 80)], ["Slice of Life"]),
    "33": m("ひだまりスケッチ", [("Iyashikei", 80), ("Art", 70)], ["Slice of Life"]),
    "40": m("けいおん!!", [("Music", 90), ("Band", 90)], ["Music", "Slice of Life"], "Kyoto Animation",
            [(41, "PREQUEL", "TV")]),
    "41": m("けいおん!", [("Music", 90), ("Band", 90)], ["Music", "Slice of Life"], "Kyoto Animation",
            [(40, "SEQUEL", "TV")]),
    "42": m("劇場版 響け！ユーフォニアム", [("Music", 95)], ["Music"], "Kyoto Animation", [(10, "PARENT", "TV")],
            fmt="MOVIE"),
    "50": m("Adult", [("Iyashikei", 90)], ["Slice of Life"], adult=True),
    "51": m("Upcoming", [("Iyashikei", 90)], ["Slice of Life"], status="NOT_YET_RELEASED"),
    "60": m("Stalled", [("Gore", 90)], ["Horror"], "MAPPA"),
    "61": m("Dismissed", [("Iyashikei", 90)], ["Slice of Life"]),
    "70": m("Mecha", [("Mecha", 95)], ["Mecha"], "Sunrise"),
}

SEEDS = {
    "at": NOW,
    "shows": [
        {"key": "gochiusa", "name": "Gochiusa", "ids": [1, 2], "favorite": False, "minutes": 312, "days": 28,
         "rewatched": 2, "last": NOW - 6 * DAY, "firstAt": NOW - 60 * DAY,
         "parts": [{"id": 1, "watched": 12, "total": 12, "minutes": 200},
                   {"id": 2, "watched": 6, "total": 12, "minutes": 112}]},
        {"key": "euphonium", "name": "Hibike Euphonium", "ids": [10], "favorite": False, "minutes": 324, "days": 10,
         "rewatched": 0, "last": NOW - 19 * DAY, "firstAt": NOW - 40 * DAY,
         "parts": [{"id": 10, "watched": 13, "total": 13, "minutes": 324}]},
        {"key": "stalled", "name": "Stalled", "ids": [60], "favorite": False, "minutes": 10, "days": 1,
         "rewatched": 0, "last": NOW - 100 * DAY, "firstAt": NOW - 100 * DAY,
         "parts": [{"id": 60, "watched": 1, "total": 12, "minutes": 10}]},
        {"key": "railgun", "name": "Railgun", "ids": [20], "favorite": False, "minutes": 0, "days": 0,
         "rewatched": 0, "last": 0, "firstAt": 0, "parts": [{"id": 20, "watched": 0, "total": 24, "minutes": 0}]},
    ],
    "dismissed": [61],
}

POOLS = {
    "anilist": {
        "1": {"at": NOW, "recs": [[30, 200], [31, 150], [32, 100], [33, 80], [22, 50], [50, 90], [51, 70], [61, 60]]},
        "10": {"at": NOW, "recs": [[40, 300], [42, 100], [31, 40]]},
    },
    "mal": {"1001": {"at": NOW, "recs": [[3030, 500]]}},
    "malmap": {"3030": 30},
}


def seeds_by_key(res):
    return {s["key"]: s for s in res["seeds"]}


res = ar.rank(SEEDS, None, POOLS, MEDIA, NOW)
ids = [it["id"] for it in res["items"]]
sk = seeds_by_key(res)

# seeds
check("watched shows seed, strongest first", res["seeds"][0]["key"] in ("gochiusa", "euphonium")
      and sk["gochiusa"]["w"] > 5 and sk["euphonium"]["w"] > 5, res["seeds"])
check("a stalled show counts against", sk.get("stalled", {}).get("w", 0) < 0
      and sk["stalled"]["note"] == "stalled", sk.get("stalled"))
check("an unwatched library show is no seed", "railgun" not in sk, sk.keys())
check("seasons of one show are one seed", sum(1 for s in res["seeds"] if s["key"] == "gochiusa") == 1)

# exclusions
check("library franchise excluded (sequel)", 22 not in ids, ids)
check("library franchise excluded (parent/spin-off)", 21 not in ids, ids)
check("seed franchise excluded (side story movie)", 42 not in ids, ids)
check("adult excluded", 50 not in ids, ids)
check("not yet released excluded", 51 not in ids, ids)
check("dismissed excluded", 61 not in ids, ids)

# candidates
check("a sequel rec collapses to its first season", 41 in ids and 40 not in ids, ids)
yc = next((it for it in res["items"] if it["id"] == 30), None)
check("MAL votes join AniList's", yc is not None and yc["sources"] == ["anilist", "mal"], yc)
check("reason names the seed, its signal and the shared tag",
      yc is not None and yc["reason"] == "Like ご注文はうさぎですか？ · 5 h · Iyashikei", yc and yc["reason"])
check("becauseOf is the seed's AniList title", yc is not None and yc["becauseOf"] == "ご注文はうさぎですか？")
check("matchScore within 0..100", all(0 <= it["matchScore"] <= 100 for it in res["items"]))
lead = [it["seedKey"] for it in res["items"]]
check("variety: another seed gets a turn within the first 4",
      lead[:4].count("gochiusa") <= 3 and "euphonium" in lead[:4], lead)
check("a strong seed still fills the list", {30, 31, 32, 33} <= set(ids), ids)
check("taste names the tags of what you watch", "Iyashikei" in res["taste"] and "Music" in res["taste"], res["taste"])

nm = json.loads(json.dumps(MEDIA))
nm["3"] = m("ご注文はうさぎですか？ BLOOM", [("Iyashikei", 90)], ["Slice of Life"], "White Fox", [(2, "PREQUEL", "TV")])
nm["3"]["year"] = 2020
ns = json.loads(json.dumps(SEEDS))
ns["shows"][0]["ids"] = [1, 2, 3]
ns["shows"][0]["parts"].append({"id": 3, "watched": 12, "total": 12, "minutes": 400})
check("a seed is named after the first season, not the most watched one",
      seeds_by_key(ar.rank(ns, None, POOLS, nm, NOW))["gochiusa"]["name"] == "ご注文はうさぎですか？")
weak = json.loads(json.dumps(POOLS))
weak["anilist"]["10"]["recs"].append([70, 1])
check("a pick under the minimum match is dropped", 70 not in [it["id"] for it in ar.rank(SEEDS, None, weak, MEDIA, NOW)["items"]])

om = json.loads(json.dumps(MEDIA))
om["43"] = m("小林さんちのメイドラゴン", [("Maids", 90)], ["Comedy"], "Kyoto Animation", [(44, "SEQUEL", "OVA")])
om["44"] = m("Valentine OVA", [("Maids", 90)], ["Comedy"], "Kyoto Animation", [(43, "PREQUEL", "TV"), (45, "SEQUEL", "TV")],
             fmt="OVA")
om["45"] = m("小林さんちのメイドラゴンＳ", [("Maids", 90)], ["Comedy"], "Kyoto Animation", [(44, "PREQUEL", "OVA")])
check("a sequel collapses to its first season through an OVA", ar.root_of(45, om) == 43 and ar.root_of(44, om) == 43,
      (ar.root_of(45, om), ar.root_of(44, om)))

# what is on disk
lib = json.loads(json.dumps(SEEDS))
lib["library"] = [30]
check("a matched library folder (never watched) is excluded", 30 not in [it["id"] for it in ar.rank(lib, None, POOLS, MEDIA, NOW)["items"]])
od = json.loads(json.dumps(SEEDS))
od["owned"] = ar.owned_names([]) + [ar._plain("[neoHEVC] のんのんびより [BD 1080p x265]")]
check("an unmatched folder holding the title is excluded", 32 not in [it["id"] for it in ar.rank(od, None, POOLS, MEDIA, NOW)["items"]])
check("folder names lose [tags] and (notes)", ar._plain("[Judas] Yuru Camp (Season 1) [1080p]") == "yurucamp")
check("a short title never matches by accident", not ar.on_disk({"romaji": "K-On"}, ["kononkon"]))

# weak seeds and telling tags
tiny = json.loads(json.dumps(SEEDS))
tiny["shows"].append({"key": "mecha", "name": "Mecha", "ids": [70], "favorite": False, "minutes": 3, "days": 0,
                      "rewatched": 0, "last": NOW - DAY, "firstAt": NOW - DAY,
                      "parts": [{"id": 70, "watched": 0, "total": 12, "minutes": 3}]})
tp = json.loads(json.dumps(POOLS))
tp["anilist"]["70"] = {"at": NOW, "recs": [[33, 900]]}
rt = ar.rank(tiny, None, tp, MEDIA, NOW)
check("a seed far weaker than your favourites leads no suggestion", all(it["seedKey"] != "mecha" for it in rt["items"]),
      [(it["id"], it["seedKey"]) for it in rt["items"]])
small = json.loads(json.dumps(SEEDS))
small["shows"].append({"key": "mecha", "name": "Mecha", "ids": [70], "favorite": False, "minutes": 240, "days": 3,
                       "rewatched": 0, "last": NOW - DAY, "firstAt": NOW - DAY,
                       "parts": [{"id": 70, "watched": 5, "total": 12, "minutes": 240}]})
sm = json.loads(json.dumps(MEDIA))
sp = json.loads(json.dumps(POOLS))
sp["anilist"]["70"] = {"at": NOW, "recs": []}
for n in range(8):
    sm[str(80 + n)] = m("Robot %d" % n, [("Robots %d" % n, 90)], ["Mecha"], "Studio %d" % n, score=85)
    sp["anilist"]["70"]["recs"].append([80 + n, 300])
for n in range(10):  # enough Gochiusa-like picks that the seeds compete for slots
    sm[str(90 + n)] = m("Cafe %d" % n, [("Iyashikei", 85), ("Cafe %d" % n, 70)], ["Slice of Life"], score=78)
    sp["anilist"]["1"]["recs"].append([90 + n, 120 - 5 * n])
keep, fairc = ar.KEEP, ar.FAIR
ar.KEEP = 8  # a short list, so the share decides who gets in
lead = [it["seedKey"] for it in ar.rank(small, None, sp, sm, NOW)["items"]]
ar.FAIR = 0.0
unfair = [it["seedKey"] for it in ar.rank(small, None, sp, sm, NOW)["items"]]
ar.KEEP, ar.FAIR = keep, fairc
check("a light seed gets about its share of the list (variety alone would give it more)",
      1 <= lead.count("mecha") < unfair.count("mecha"), (lead, unfair))

idf = ar.idf_of(MEDIA)
check("a tag on most shows weighs less than a rare one", idf["t:Iyashikei"] < idf["t:Camping"], (idf["t:Iyashikei"], idf["t:Camping"]))
check("a file opened by mistake is not 'stalled'",
      ar.weigh(dict(ar._new_group(1), minutes=0.2, started=True, frac=0.0, fracSeen=True, last=NOW - 100 * DAY), 0, NOW)[1] != "stalled")

# hearts and AniList signals
hearted = json.loads(json.dumps(SEEDS))
hearted["shows"][1]["favorite"] = True
r2 = ar.rank(hearted, None, POOLS, MEDIA, NOW)
check("the shell's heart adds 3", abs(seeds_by_key(r2)["euphonium"]["w"] - sk["euphonium"]["w"] - 3.0) < 0.01)
check("a hearted seed's reason says so", any(it["seedKey"] == "euphonium" and it["seedSignal"] == "♥"
                                             for it in r2["items"]))
hs = json.loads(json.dumps(SEEDS))
hs["shows"][2]["favorite"] = True
check("a hearted show is never 'stalled'", seeds_by_key(ar.rank(hs, None, POOLS, MEDIA, NOW))["stalled"]["w"] > 0)

viewer = {"id": 9, "favs": [70], "list": {
    "21": ["COMPLETED", 95, 24, NOW - 400 * DAY, 0],  # loved Index long ago (before the log)
    "60": ["DROPPED", 30, 2, NOW - 100 * DAY, 0],
    "31": ["PLANNING", 0, 0, NOW, 0],
    "70": ["CURRENT", 0, 0, NOW, 0],
}}
r3 = ar.rank(SEEDS, viewer, POOLS, MEDIA, NOW)
s3 = {s["id"]: s for s in r3["seeds"]}
check("AniList ♥ alone makes a seed", s3.get(70, {}).get("alfav") is True and s3[70]["w"] >= 2.5, s3.get(70))
check("a list score above your mean lifts the franchise (merged with the library show)",
      any(s["key"] == "railgun" and s["w"] > 0 for s in r3["seeds"]), r3["seeds"])
check("list watch time counts (progress × duration)", any(s["key"] == "railgun" and s["minutes"] == 576
                                                          for s in r3["seeds"]), r3["seeds"])
check("a DROPPED low score stays negative", any(s["id"] == 60 and s["w"] < 0 for s in r3["seeds"]), r3["seeds"])
p31 = next((it for it in r3["items"] if it["id"] == 31), None)
check("a Planning entry stays a candidate, flagged", p31 is not None and p31["planning"] is True, p31)

# marked watched from a suggestion (yuru camp 30, keion!! 40): AniList now lists them COMPLETED
ws = dict(SEEDS, watched=[30, 40])
wv = json.loads(json.dumps(viewer))
wv["list"]["30"] = ["COMPLETED", 0, 12, NOW, 0]
wv["list"]["40"] = ["COMPLETED", 0, 12, NOW, 0]
rw = ar.rank(ws, wv, POOLS, MEDIA, NOW)
wids = [it["id"] for it in rw["items"]]
check("a show marked watched is not suggested", 30 not in wids, wids)
check("nor its franchise (keion!! marked hides keion!)", 41 not in wids, wids)
check("a show marked watched is no seed, though AniList lists it COMPLETED",
      not any({30, 40} & set(s.get("ids") or [s["id"]]) for s in rw["seeds"]), rw["seeds"])
check("marking watched works before AniList knows (local list only)",
      not {30, 41} & {it["id"] for it in ar.rank(ws, None, POOLS, MEDIA, NOW)["items"]})

# weigh() edges
g = {"minutes": 0, "days": 0, "rewatched": 0, "finished": False, "last": 0, "heart": False, "alfav": False,
     "scores": [], "dropped": True, "started": False, "frac": 1.0}
check("dropped and unloved = -1.5", ar.weigh(g, 70, NOW) == (-1.5, "dropped"))
g.update(dropped=False, minutes=240, days=3, last=NOW)
fresh = ar.weigh(g, 70, NOW)[0]
g["last"] = NOW - 900 * DAY
check("recency fades to half, never below", abs(ar.weigh(g, 70, NOW)[0] - fresh / 2) < 0.05 * fresh)

# offline CLI run over the same files
os.makedirs(os.path.join(TMP, "quickshell", "immersion"), exist_ok=True)
for name, obj in (("anime-seeds.json", SEEDS), ("anime-media.json", MEDIA), ("anime-pools.json", POOLS)):
    with open(os.path.join(TMP, "quickshell", "immersion", name), "w") as f:
        json.dump(obj, f, ensure_ascii=False)
env = dict(os.environ, XDG_STATE_HOME=TMP)
r = subprocess.run([sys.executable, "-I", SCRIPT, "rank"], capture_output=True, text=True, env=env, timeout=30,
                   stdin=subprocess.DEVNULL)
line = json.loads(r.stdout.strip().splitlines()[-1]) if r.stdout.strip() else {"ok": False, "err": r.stderr}
out = json.load(open(os.path.join(TMP, "quickshell", "immersion", "anime-recs.json")))
check("`rank` CLI writes anime-recs.json offline", line.get("ok") and len(out["items"]) == line["items"] > 0,
      (line, r.stderr[-400:]))
check("CLI output carries sources", out.get("sources", {}).get("mal") in ("off", "ok"), out.get("sources"))

hs2 = json.loads(json.dumps(SEEDS))
hs2["shows"] = hs2["shows"][1:2]  # Euphonium only
r = subprocess.run([sys.executable, "-I", SCRIPT, "rank"], input=json.dumps(hs2), capture_output=True, text=True,
                   env=env, timeout=30)
out2 = json.load(open(os.path.join(TMP, "quickshell", "immersion", "anime-recs.json")))
kept = json.load(open(os.path.join(TMP, "quickshell", "immersion", "anime-seeds.json")))
check("seeds on stdin are ranked and kept", len(kept["shows"]) == 1
      and all(it["seedKey"] == "euphonium" for it in out2["items"]), (r.stdout, r.stderr[-300:]))

print("\n%d failure(s)" % fails if fails else "\nall passed")
sys.exit(1 if fails else 0)
