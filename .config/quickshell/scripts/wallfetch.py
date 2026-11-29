#!/usr/bin/env python3
"""
Wallpaper helper for the wallpaper picker. Every subcommand prints one JSON object per line.

  search   --source konachan|yandere|wallhaven|pixiv [--query TAGS] [--page N] [--min WxH] [--ratio W:H]
           [--sort score|random|new] [--state FILE] [--have DIR]... [--block TAGS] [--colors HEX|near:HEX]
           [--seed S]
           -> {source,id,thumb,hires,full,w,h,tags,page,md5,score,pageNum} per post, then maybe
              {"meta": {"page","last_page","seed"}}; {"error": msg} if nothing matched
  download --url URL --out DIR --name STEM [--meta JSON --state FILE] [--prune N --protect PATH]...
           -> {"progress": 0..1} lines, then {"done": path} or {"error": msg}
  keep     --src FILE --dir DIR            -> {"done": path}   (moves a cached download into the library)
  state    --file F [--set KEY --json V] [--push KEY --json V --cap N]
           -> the whole state document as one line
  palette  (--image P | --url U) --mode dark|light --scheme TYPE[,TYPE...] --prefer lightness|darkness --cache DIR
           -> {"palette": {role: "#hex"}}; with several schemes, {"scheme": TYPE, "palette": {...}} per scheme
  palettes --dir D --cache DIR (+ palette settings)
           -> {"path": P, "palette": {...}} per local wallpaper, cached ones first
  ai       --prompt TEXT [--count N] [--min WxH] [--ratio W:H] [--state FILE] [--have DIR]...
           [--block TAGS] [--cache DIR] [--env FILE] [--model MODEL]
           -> {"status": ...} progress lines, then curated post objects (with "reason", "aiPick": true),
              then {"meta": {"page": 1, "last_page": 1, "ai": true, ...}}
"""
import argparse
import base64
import fcntl
import hashlib
import io
import json
import math
import os
import random
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed

UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36"
MOEBOORU = {"konachan": "https://konachan.net", "yandere": "https://yande.re"}
WALLHAVEN = "https://wallhaven.cc/api/v1/search"
# Wallhaven only accepts these colours in its `colors` filter
WH_COLORS = ["660000", "990000", "cc0000", "cc3333", "ea4c88", "993399", "663399", "333399", "0066cc",
             "0099cc", "66cccc", "77cc33", "669900", "336600", "666600", "999900", "cccc33", "ffff00",
             "ffcc33", "ff9900", "ff6600", "cc6633", "996633", "663300", "000000", "999999", "cccccc",
             "ffffff", "424153"]
PIXIV_REF = "https://www.pixiv.net/"
PALETTE_ROLES = ["primary", "on_primary", "secondary", "tertiary", "primary_container", "surface_container_high"]
M3E_GEN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "m3e_colors", "generate.mjs")


def out(obj):
    print(json.dumps(obj, ensure_ascii=False), flush=True)


def get_json(url, referer=""):
    headers = {"User-Agent": UA}
    if referer:
        headers["Referer"] = referer
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=12) as resp:
        return json.loads(resp.read().decode("utf-8"))


def parse_size(s):
    m = re.match(r"^(\d+)[xX](\d+)$", s or "")
    return (int(m.group(1)), int(m.group(2))) if m else (0, 0)


def parse_ratio(s):
    m = re.match(r"^(\d+)[:x](\d+)$", s or "")
    return int(m.group(1)) / int(m.group(2)) if m and int(m.group(2)) else 0.0


# ---- state file: one JSON document, read-modify-write under a lock ----

def load_state(path):
    try:
        with open(path) as f:
            doc = json.load(f)
        return doc if isinstance(doc, dict) else {}
    except (OSError, ValueError):
        return {}


def update_state(path, fn):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        doc = load_state(path)
        fn(doc)
        with open(path + ".tmp", "w") as f:
            json.dump(doc, f, ensure_ascii=False, indent=1)
        os.replace(path + ".tmp", path)
        return doc


def have_ids(dirs):
    """'<source>-<id>' for every saved wallpaper in the given folders."""
    ids = set()
    for d in dirs or []:
        try:
            for name in os.listdir(d):
                m = re.match(r"^(konachan|yandere|wallhaven|pixiv)-([A-Za-z0-9]+)", name)
                if m:
                    ids.add(m.group(1) + "-" + m.group(2))
                # pictures saved by hand from pixiv are named <id>_p0.jpg
                m = re.match(r"^(\d+)_p\d+\.", name)
                if m:
                    ids.add("pixiv-" + m.group(1))
        except OSError:
            pass
    return ids


# ---- search ----

def fetch_moebooru(source, query="", page=0, min_size="", ratio_str="", sort="score", block="", skip=None, limit=40):
    base = MOEBOORU[source]
    mw, mh = parse_size(min_size)
    ratio = parse_ratio(ratio_str)
    tags = ["rating:safe"]
    if mw:
        tags.append(f"width:>={mw}")
    if mh:
        tags.append(f"height:>={mh}")
    if sort == "score":
        tags.append("order:score")
    elif sort == "random":
        tags.append("order:random")
    tags += [t for t in (query or "").split() if t]
    tags += ["-" + t.lstrip("-") for t in (block or "").split() if t]

    # score order is deterministic: with no page asked for, a random page of the top 60 gives variety
    if page <= 0:
        page = random.randint(1, 60) if sort == "score" else 1
    url = f"{base}/post.json?tags={urllib.parse.quote(' '.join(tags))}&limit={limit}&page={page}"
    data = get_json(url)
    if not isinstance(data, list):
        raise RuntimeError("unexpected reply")

    skip = set(skip or [])
    seen_md5 = set()
    posts = []
    for p in data:
        pid = str(p.get("id", ""))
        sample = (p.get("sample_url") or p.get("jpeg_url") or "").strip()
        # the 150 px preview is tiny and arrives at once; the sample sharpens it afterwards
        thumb = (p.get("preview_url") or "").strip() or sample
        full = (p.get("file_url") or "").strip()
        w, h = int(p.get("width", 0)), int(p.get("height", 0))
        if not (pid and thumb and full) or f"{source}-{pid}" in skip or p.get("md5") in seen_md5:
            continue
        if ratio and h and abs(w / h - ratio) / ratio > 0.08:
            continue
        if not ratio and w <= h:
            continue
        seen_md5.add(p.get("md5"))
        posts.append({
            "source": source, "id": pid, "thumb": thumb, "hires": sample, "full": full, "w": w, "h": h,
            "tags": (p.get("tags") or "").split(), "page": f"{base}/post/show/{pid}",
            "md5": p.get("md5", ""), "score": p.get("score", 0), "pageNum": page,
        })
    meta = {"page": page, "last_page": page if len(data) < limit else 100000}
    return posts, meta


def search_moebooru(args):
    posts, meta = fetch_moebooru(
        args.source, query=args.query, page=args.page, min_size=args.min, ratio_str=args.ratio,
        sort=args.sort, block=args.block, skip=args.skip,
    )
    for post in posts:
        out(post)
    # Moebooru gives no page count: a short page means the end
    out({"meta": meta})
    if not posts:
        raise RuntimeError("no matches")


def nearest_wallhaven_color(spec):
    hexs = spec.split(":", 1)[1] if spec.startswith("near:") else spec
    hexs = hexs.lstrip("#").lower()
    if not spec.startswith("near:"):
        return hexs
    try:
        r, g, b = (int(hexs[i:i + 2], 16) for i in (0, 2, 4))
    except ValueError:
        return ""
    def dist(c):
        cr, cg, cb = (int(c[i:i + 2], 16) for i in (0, 2, 4))
        return (r - cr) ** 2 + (g - cg) ** 2 + (b - cb) ** 2
    return min(WH_COLORS, key=dist)


def fetch_wallhaven(query="", page=0, min_size="", ratio_str="", sort="score", block="", colors="", seed="",
                    skip=None, categories="010"):
    mw, mh = parse_size(min_size)
    ratio = ratio_str.replace(":", "x") if ratio_str else ""
    q = (query or "").strip()
    for t in (block or "").split():
        q += " -" + t.lstrip("-")
    params = {
        "categories": categories or "010", "purity": "100",
        "sorting": {"score": "toplist", "random": "random", "new": "date_added", "relevance": "relevance"}.get(sort, "toplist"),
        "page": page if page > 0 else (1 if sort in ("random", "relevance") else random.randint(1, 10)), "q": q.strip(),
    }
    if mw and mh:
        params["atleast"] = f"{mw}x{mh}"
    if ratio:
        params["ratios"] = ratio
    if colors:
        c = nearest_wallhaven_color(colors)
        if c:
            params["colors"] = c
    if sort == "random" and seed:
        params["seed"] = seed
    if params["sorting"] == "toplist":
        params["topRange"] = "1y"
    data = get_json(WALLHAVEN + "?" + urllib.parse.urlencode({k: v for k, v in params.items() if v != ""}))
    items = data.get("data") or []
    skip = set(skip or [])
    posts = []
    for p in items:
        pid = str(p.get("id", ""))
        thumbs = p.get("thumbs") or {}
        thumb = thumbs.get("large") or thumbs.get("original") or ""
        full = p.get("path") or ""
        if not (pid and thumb and full) or f"wallhaven-{pid}" in skip:
            continue
        posts.append({
            "source": "wallhaven", "id": pid, "thumb": thumb, "hires": full, "full": full,
            "w": p.get("dimension_x", 0), "h": p.get("dimension_y", 0), "tags": [],
            "page": p.get("url") or f"https://wallhaven.cc/w/{pid}", "md5": "",
            "score": p.get("favorites", 0), "pageNum": params["page"], "colors": p.get("colors") or [],
        })
    meta_raw = data.get("meta") or {}
    meta = {
        "page": meta_raw.get("current_page", params["page"]),
        "last_page": meta_raw.get("last_page", 1),
        "seed": meta_raw.get("seed") or "",
    }
    return posts, meta


def search_wallhaven(args):
    posts, meta = fetch_wallhaven(
        query=args.query, page=args.page, min_size=args.min, ratio_str=args.ratio,
        sort=args.sort, block=args.block, colors=args.colors, seed=args.seed, skip=args.skip,
    )
    for post in posts:
        out(post)
    out({"meta": meta})
    if not posts:
        raise RuntimeError("no matches")


def pixiv_post(x, cache):
    """Resolve one ranking entry: its 1200px picture is saved locally (the image host wants a Referer, which
    the shell's image loader can't send) and the original's address is looked up."""
    pid = str(x["illust_id"])
    pages = get_json(f"https://www.pixiv.net/ajax/illust/{pid}/pages", PIXIV_REF)
    urls = pages["body"][0]["urls"]
    folder = os.path.join(cache, "pixiv")
    os.makedirs(folder, exist_ok=True)
    local = os.path.join(folder, pid + ".jpg")
    if not os.path.exists(local):
        req = urllib.request.Request(urls["regular"], headers={"User-Agent": UA, "Referer": PIXIV_REF})
        with urllib.request.urlopen(req, timeout=20) as resp, open(local + ".part", "wb") as f:
            shutil.copyfileobj(resp, f)
        os.replace(local + ".part", local)
    return {
        "source": "pixiv", "id": pid, "thumb": "file://" + local, "hires": "file://" + local, "full": urls["original"],
        "w": x["width"], "h": x["height"], "tags": x.get("tags") or [], "artist": x.get("user_name", ""),
        "page": f"https://www.pixiv.net/artworks/{pid}", "md5": "", "score": x.get("rating_count", 0),
    }


def fetch_pixiv(page=0, min_size="", sort="score", cache="", skip=None, max_items=12):
    """The public ranking (no login needed): daily / weekly / rookie, landscape and all-ages pictures only."""
    mode = {"score": "daily", "random": "weekly", "new": "rookie"}.get(sort, "daily")
    page = page if page > 0 else random.randint(1, 10)
    data = get_json(f"https://www.pixiv.net/ranking.php?mode={mode}&content=illust&format=json&p={page}", PIXIV_REF)
    items = data.get("contents") or []
    if sort == "random":
        random.shuffle(items)
    mw, _ = parse_size(min_size)
    skip = set(skip or [])
    picks = []
    for x in items:
        w, h = x.get("width", 0), x.get("height", 0)
        if str(x.get("illust_type")) != "0" or (x.get("illust_content_type") or {}).get("sexual", 0) != 0:
            continue
        if not h or not 1.3 <= w / h <= 2.4 or (mw and w < mw * 0.8):
            continue
        if f"pixiv-{x['illust_id']}" in skip:
            continue
        picks.append(x)
    posts = []
    with ThreadPoolExecutor(6) as pool:
        jobs = [pool.submit(pixiv_post, x, cache) for x in picks[:max_items]]
        for job in as_completed(jobs):
            try:
                post = job.result()
            except Exception:
                continue
            post["pageNum"] = page
            posts.append(post)
    meta = {"page": page, "last_page": 10 if data.get("next") else page}
    return posts, meta


def search_pixiv(args):
    posts, meta = fetch_pixiv(
        page=args.page, min_size=args.min, sort=args.sort, cache=args.cache, skip=args.skip,
    )
    for post in posts:
        out(post)
    out({"meta": meta})
    if not posts:
        raise RuntimeError("no matches")


def cmd_search(args):
    try:
        args.skip = have_ids(args.have)
        if args.state:
            args.skip |= set(str(x) for x in load_state(args.state).get("dismissed", []))
        if args.source in MOEBOORU:
            search_moebooru(args)
        elif args.source == "wallhaven":
            search_wallhaven(args)
        elif args.source == "pixiv":
            search_pixiv(args)
        else:
            raise RuntimeError(f"unknown source {args.source}")
    except Exception as e:
        out({"error": str(e) or e.__class__.__name__})
        return 1
    return 0


def cmd_tags(args):
    """Tag completions for a prefix (Moebooru boards only; the others have no public lookup)."""
    if args.source not in MOEBOORU:
        return 0
    kinds = {0: "general", 1: "artist", 3: "series", 4: "character"}
    try:
        q = urllib.parse.urlencode({"name": args.prefix + "*", "order": "count", "limit": args.limit})
        for t in get_json(f"{MOEBOORU[args.source]}/tag.json?{q}"):
            if t.get("count", 0) > 0 and t.get("name"):
                out({"tag": t["name"], "count": t["count"], "kind": kinds.get(t.get("type"), "other")})
    except Exception as e:
        out({"error": str(e) or e.__class__.__name__})
        return 1
    return 0


# ---- download / keep / state ----

def prune(directory, keep_n, protect):
    try:
        files = [os.path.join(directory, n) for n in os.listdir(directory) if not n.endswith(".part")]
    except OSError:
        return
    files = [f for f in files if os.path.isfile(f)]
    files.sort(key=os.path.getmtime, reverse=True)
    protect = {os.path.abspath(x) for x in protect if x}
    for f in files[keep_n:]:
        if os.path.abspath(f) not in protect:
            try:
                os.remove(f)
            except OSError:
                pass


LOCAL_EXTS = (".jpg", ".jpeg", ".png", ".webp", ".bmp", ".gif")


def thumb_name(path, st):
    return hashlib.sha1(f"{path}|{st.st_mtime_ns}|{st.st_size}".encode()).hexdigest() + ".jpg"


def cmd_thumbs(args):
    """Cached 1600 px JPEGs of the local wallpapers: decoding a 15 MB original per card is what made previews slow."""
    from PIL import Image
    os.makedirs(args.cache, exist_ok=True)
    exts = LOCAL_EXTS
    keep = set()
    for name in sorted(os.listdir(args.dir)):
        path = os.path.join(args.dir, name)
        if not name.lower().endswith(exts) or not os.path.isfile(path):
            continue
        st = os.stat(path)
        key = thumb_name(path, st)
        dest = os.path.join(args.cache, key)
        keep.add(key)
        if not os.path.exists(dest):
            try:
                im = Image.open(path)
                im.draft("RGB", (args.size, args.size))
                im = im.convert("RGB")
                im.thumbnail((args.size, args.size))
                tmp = dest + ".part"
                im.save(tmp, "JPEG", quality=88)
                os.replace(tmp, dest)
            except Exception:
                continue
        out({"path": path, "thumb": dest})
    for f in os.listdir(args.cache):
        if f.endswith(".jpg") and f not in keep:
            try:
                os.remove(os.path.join(args.cache, f))
            except OSError:
                pass
    return 0


def cmd_download(args):
    tmp = ""
    try:
        os.makedirs(args.out, exist_ok=True)
        ext = os.path.splitext(urllib.parse.urlparse(args.url).path)[1] or ".jpg"
        dest = os.path.join(args.out, args.name + ext)
        tmp = dest + ".part"
        headers = {"User-Agent": UA}
        if args.referer:
            headers["Referer"] = args.referer
        req = urllib.request.Request(args.url, headers=headers)
        with urllib.request.urlopen(req, timeout=15) as resp, open(tmp, "wb") as f:
            total = int(resp.headers.get("Content-Length") or 0)
            got = 0
            last = -1.0
            while True:
                chunk = resp.read(65536)
                if not chunk:
                    break
                f.write(chunk)
                got += len(chunk)
                if total and got / total - last >= 0.02:
                    last = got / total
                    out({"progress": round(last, 3)})
        if os.path.getsize(tmp) == 0:
            raise RuntimeError("empty file")
        os.replace(tmp, dest)
        if args.meta and args.state:
            meta = json.loads(args.meta)
            update_state(args.state, lambda d: d.setdefault("files", {}).__setitem__(os.path.basename(dest), meta))
        if args.prune > 0:
            prune(args.out, args.prune, args.protect + [dest])
        out({"done": dest})
        return 0
    except Exception as e:
        try:
            if tmp:
                os.remove(tmp)
        except Exception:
            pass
        out({"error": str(e) or e.__class__.__name__})
        return 1


def cmd_keep(args):
    try:
        os.makedirs(args.dir, exist_ok=True)
        dest = os.path.join(args.dir, os.path.basename(args.src))
        shutil.move(args.src, dest)
        out({"done": dest})
        return 0
    except Exception as e:
        out({"error": str(e) or e.__class__.__name__})
        return 1


def cmd_state(args):
    def edit(doc):
        if args.set and args.json:
            doc[args.set] = json.loads(args.json)
        if args.push and args.json:
            lst = doc.get(args.push)
            if not isinstance(lst, list):
                lst = []
            val = json.loads(args.json)
            if not lst or lst[-1] != val:
                lst.append(val)
            doc[args.push] = lst[-args.cap:] if args.cap > 0 else lst
        if args.pop:
            lst = doc.get(args.pop)
            if isinstance(lst, list) and lst:
                lst.pop()
    if args.set or args.push or args.pop:
        doc = update_state(args.file, edit)
    else:
        doc = load_state(args.file)
    out(doc)
    return 0


# ---- palette ----

def _palette_cache_path(src, args, scheme=None):
    st = os.stat(src)
    sc = scheme if scheme is not None else args.scheme
    spec = getattr(args, "spec", "2025")
    key = hashlib.sha1(f"m3e|{src}|{st.st_mtime}|{args.mode}|{sc}|{args.prefer}|{args.contrast}|{spec}".encode()).hexdigest()
    return os.path.join(args.cache, "palettes", key + ".json")


def _write_palette_cache(cache, pal):
    os.makedirs(os.path.dirname(cache), exist_ok=True)
    tmp = f"{cache}.{os.getpid()}.tmp"
    with open(tmp, "w") as f:
        json.dump(pal, f)
    os.replace(tmp, cache)


def palette_of(src, args):
    """The M3E palette generate.mjs would make of `src` with these settings, cached on disk by picture and settings.
    Returns (palette, from_cache)."""
    cache = _palette_cache_path(src, args)
    try:
        with open(cache) as f:
            pal = json.load(f)
        os.utime(cache)  # pruning goes by last use
        return pal, True
    except (OSError, ValueError):
        pass
    spec = getattr(args, "spec", "2025")
    r = subprocess.run(
        ["node", M3E_GEN, src, "--dry-run", "--mode", args.mode, "--scheme", args.scheme,
         "--prefer", args.prefer, "--contrast", str(args.contrast), "--spec", spec],
        capture_output=True, text=True, timeout=20)
    if r.returncode != 0:
        raise RuntimeError(r.stderr.strip() or "m3e_colors generator failed")
    colors = json.loads(r.stdout)
    pal = {role: colors[role] for role in PALETTE_ROLES if role in colors}
    _write_palette_cache(cache, pal)
    return pal, False


def cmd_palette(args):
    try:
        src = args.image
        if args.url:
            os.makedirs(os.path.join(args.cache, "thumbs"), exist_ok=True)
            src = os.path.join(args.cache, "thumbs", hashlib.sha1(args.url.encode()).hexdigest() + ".jpg")
            if not os.path.exists(src):
                req = urllib.request.Request(args.url, headers={"User-Agent": UA})
                with urllib.request.urlopen(req, timeout=15) as resp, open(src + ".part", "wb") as f:
                    shutil.copyfileobj(resp, f)
                os.replace(src + ".part", src)
        if not src or not os.path.exists(src):
            raise RuntimeError("no image")
        schemes = [x for x in args.scheme.split(",") if x]
        if len(schemes) == 1:
            out({"palette": palette_of(src, args)[0]})
            return 0

        # several schemes (the style panel's swatches): emit cached ones immediately,
        # then compute all uncached schemes in a single generate.mjs pass (one image decode).
        missing = []
        for sc in schemes:
            cache = _palette_cache_path(src, args, sc)
            try:
                with open(cache) as f:
                    pal = json.load(f)
                os.utime(cache)
                out({"scheme": sc, "palette": pal})
            except (OSError, ValueError):
                missing.append((sc, cache))

        if missing:
            spec = getattr(args, "spec", "2025")
            r = subprocess.run(
                ["node", M3E_GEN, src, "--dry-run", "--mode", args.mode,
                 "--scheme", ",".join(sc for sc, _ in missing),
                 "--prefer", args.prefer, "--contrast", str(args.contrast), "--spec", spec],
                capture_output=True, text=True, timeout=20)
            if r.returncode != 0:
                raise RuntimeError(r.stderr.strip() or "m3e_colors batch failed")
            data = json.loads(r.stdout)
            if len(missing) == 1:
                sc, cache = missing[0]
                pal = {role: data[role] for role in PALETTE_ROLES if role in data}
                _write_palette_cache(cache, pal)
                out({"scheme": sc, "palette": pal})
            else:
                for sc, cache in missing:
                    colors = data.get(sc)
                    if isinstance(colors, dict):
                        pal = {role: colors[role] for role in PALETTE_ROLES if role in colors}
                        _write_palette_cache(cache, pal)
                        out({"scheme": sc, "palette": pal})
        return 0
    except Exception as e:
        out({"error": str(e) or e.__class__.__name__})
        return 1


def cmd_palettes(args):
    """Palettes of every local wallpaper for the current settings, one JSON line each: cached ones at once,
    the rest worked out a few at a time. Old cache files (unused for 60 days) are pruned afterwards."""
    paths = []
    for name in sorted(os.listdir(args.dir)):
        path = os.path.join(args.dir, name)
        if name.lower().endswith(LOCAL_EXTS) and os.path.isfile(path):
            paths.append(path)
    todo = []
    for path in paths:
        try:
            cached = os.path.exists(_palette_cache_path(path, args))
        except OSError:
            continue
        if cached:
            try:
                out({"path": path, "palette": palette_of(path, args)[0]})
                continue
            except Exception:
                pass
        todo.append(path)

    def work(path):
        try:
            return path, palette_of(path, args)[0]
        except Exception:
            return path, None

    with ThreadPoolExecutor(max_workers=max(1, args.jobs)) as pool:
        for fut in as_completed([pool.submit(work, p) for p in todo]):
            path, pal = fut.result()
            if pal:
                out({"path": path, "palette": pal})

    pdir = os.path.join(args.cache, "palettes")
    cutoff = time.time() - 60 * 86400
    try:
        for f in os.listdir(pdir):
            fp = os.path.join(pdir, f)
            try:
                if os.path.getmtime(fp) < cutoff:
                    os.remove(fp)
            except OSError:
                pass
    except OSError:
        pass
    return 0


# ---- Gemini AI curator ----

DEFAULT_GEMINI_ENV = os.path.expanduser("~/Projects/llm/keys.env")
GEMINI_MODELS = [
    "gemini-2.5-flash",
    "gemini-3.5-flash-lite",
    "gemini-3.1-flash-lite",
    "gemini-3.8-flash",
    "gemma-4-26b-a4b-it",
]


def load_gemini_key(env_path=""):
    path = os.path.expanduser(env_path or DEFAULT_GEMINI_ENV)
    if path and os.path.isfile(path):
        try:
            with open(path, encoding="utf-8") as f:
                for line in f:
                    line = line.strip()
                    if not line or line.startswith("#") or "=" not in line:
                        continue
                    k, v = line.split("=", 1)
                    if k.strip() == "GEMINI_API_KEY":
                        val = v.strip().strip("\"'")
                        if val:
                            return val
        except OSError:
            pass
    return os.environ.get("GEMINI_API_KEY", "").strip()


def _parse_json_text(text):
    s = (text or "").strip()
    if s.startswith("```"):
        s = re.sub(r"^```[a-zA-Z0-9_-]*\s*", "", s)
        s = re.sub(r"\s*```$", "", s)
    try:
        return json.loads(s)
    except ValueError:
        m = re.search(r"\{[\s\S]*\}", s)
        if m:
            return json.loads(m.group(0))
        raise


def gemini_json(api_key, parts, models, temperature=0.4, timeout=25):
    last_err = None
    saw_429 = False
    saw_503 = False
    queue = list(models)
    for attempt in range(2):
        retry_503 = []
        for model in queue:
            gen_cfg = {"temperature": temperature}
            if not model.startswith("gemma-"):
                gen_cfg["responseMimeType"] = "application/json"
            if "2.5-flash" in model:
                gen_cfg["thinkingConfig"] = {"thinkingBudget": 0}
            elif model.startswith(("gemini-3", "gemini-4")):
                gen_cfg["thinkingConfig"] = {"thinkingLevel": "LOW"}
            payload = json.dumps({
                "contents": [{"role": "user", "parts": parts}],
                "generationConfig": gen_cfg,
            }).encode("utf-8")
            url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
            req = urllib.request.Request(
                url,
                data=payload,
                headers={
                    "Content-Type": "application/json",
                    "x-goog-api-key": api_key,
                    "User-Agent": UA,
                },
                method="POST",
            )
            try:
                with urllib.request.urlopen(req, timeout=timeout) as resp:
                    data = json.loads(resp.read().decode("utf-8"))
                cands = data.get("candidates") or []
                if not cands:
                    raise RuntimeError("empty Gemini response")
                out_parts = ((cands[0].get("content") or {}).get("parts") or [])
                text = "".join(p.get("text", "") for p in out_parts)
                return _parse_json_text(text), model
            except urllib.error.HTTPError as e:
                body = ""
                try:
                    body = e.read().decode("utf-8", errors="ignore")[:300]
                except Exception:
                    pass
                if e.code in (404, 429, 500, 503):
                    if e.code == 429:
                        saw_429 = True
                    elif e.code == 503:
                        saw_503 = True
                        retry_503.append(model)
                    last_err = f"HTTP {e.code} on {model}"
                    continue
                raise RuntimeError(f"Gemini HTTP {e.code}: {body or e.reason}")
            except Exception as e:
                last_err = str(e) or e.__class__.__name__
                continue
        if not retry_503 or attempt == 1:
            break
        time.sleep(1.5)
        queue = retry_503[:2]
    if saw_429 and saw_503:
        raise RuntimeError("Gemini free-tier quota reached (429) & fallback busy (503)")
    if saw_429:
        raise RuntimeError("Gemini free-tier quota reached (429)")
    if saw_503:
        raise RuntimeError("Gemini is experiencing high demand (503)")
    raise RuntimeError(last_err or "Gemini request failed")


def _encode_ref_image(path, max_dim=512):
    if not path or not os.path.isfile(path):
        return ""
    try:
        from PIL import Image
        with Image.open(path) as im:
            im = im.convert("RGB")
            im.thumbnail((max_dim, max_dim), Image.Resampling.LANCZOS)
            buf = io.BytesIO()
            im.save(buf, format="JPEG", quality=80, optimize=True)
            return base64.b64encode(buf.getvalue()).decode("ascii")
    except Exception:
        return ""


def _ai_plan_queries(api_key, prompt, models, ref_b64=""):
    sys_prompt = (
        "You are a desktop wallpaper search planner. Convert the user's mood/style request into 2 to 3 targeted "
        "searches across these 4 wallpaper sources:\n"
        "- wallhaven: best for photography, landscapes, cyberpunk, minimal, abstract, 3D, dark/neon, AND anime. "
        "Fields: query (2-4 English keywords, no quotes), categories ('100' general/photo/3D/minimal, '010' anime, '110' both), "
        "colors (optional 6-hex like '0066cc' or ''), sort ('relevance' or 'score').\n"
        "- konachan: anime/illustration booru. Fields: query (1-3 lowercase_underscore booru tags like 'scenic night', "
        "'rain cityscape', 'clouds sky', 'original'), sort ('score' or 'random'). Keep tags broad so results exist.\n"
        "- yandere: anime/illustration booru, same tag format as konachan. Keep to 1-2 broad tags.\n"
        "- pixiv: public Japanese illustration ranking (no query parameter; great for vibrant anime art). "
        "Fields: sort ('score'=daily, 'random'=weekly, 'new'=rookie).\n\n"
        "Pick the 2-3 sources that fit the user's request best (e.g. for anime/Japanese illustration use konachan/yandere/pixiv/wallhaven; "
        "for real photography, minimalist, nature, space, or abstract use wallhaven with categories '100' or '110' and 2 varied queries).\n"
        "Return strict JSON:\n"
        "{\"vibe\": \"3-6 word summary\", \"searches\": [{\"source\": \"wallhaven|konachan|yandere|pixiv\", "
        "\"query\": \"...\", \"categories\": \"110\", \"colors\": \"\", \"sort\": \"relevance|score|random\"}], "
        "\"block\": \"optional space-separated negative tags\"}"
    )
    parts = []
    if ref_b64:
        parts.append({"inlineData": {"mimeType": "image/jpeg", "data": ref_b64}})
        if prompt:
            extra = (
                "\n\nThe attached image is the user's CURRENT desktop wallpaper. "
                "If the user's request references it (e.g. 'like this', 'similar', 'same style/vibe'), "
                "match its art style, mood, and palette while applying their tweaks. "
                "If the user asked for a totally different theme, follow their text request instead.\n"
                "User request: " + prompt
            )
        else:
            extra = (
                "\n\nThe attached image is the user's CURRENT desktop wallpaper. "
                "Analyze its art style, color palette, mood, lighting, and subject, and plan 2-3 searches to find "
                "fresh wallpapers that feel similar in vibe and aesthetic."
            )
    else:
        extra = "\n\nUser request: " + prompt
    parts.append({"text": sys_prompt + extra})
    plan, model = gemini_json(api_key, parts, models, temperature=0.3)
    if not isinstance(plan, dict) or not isinstance(plan.get("searches"), list):
        raise RuntimeError("invalid search plan from Gemini")
    return plan, model


def _ai_fetch_one(spec, args, skip, extra_block):
    src = str(spec.get("source", "")).lower().strip()
    query = str(spec.get("query", "")).strip()
    sort = str(spec.get("sort", "score")).lower().strip()
    page = max(1, int(getattr(args, "page", 1) or 1))
    block = " ".join(x for x in [args.block, extra_block] if x).strip()
    if src in MOEBOORU:
        posts, _ = fetch_moebooru(
            src, query=query, page=page, min_size=args.min, ratio_str=args.ratio,
            sort=sort if sort in ("score", "random", "new") else "score",
            block=block, skip=skip, limit=25,
        )
        return posts
    if src == "wallhaven":
        cats = str(spec.get("categories", "110")).strip()
        if not re.match(r"^[01]{3}$", cats):
            cats = "110"
        col = str(spec.get("colors", "")).strip().lstrip("#")
        if col and re.match(r"^[0-9a-fA-F]{6}$", col):
            col = "near:" + col
        else:
            col = ""
        posts, _ = fetch_wallhaven(
            query=query, page=page, min_size=args.min, ratio_str=args.ratio,
            sort=sort if sort in ("relevance", "score", "random", "new") else "relevance",
            block=block, colors=col, skip=skip, categories=cats,
        )
        return posts
    if src == "pixiv":
        posts, _ = fetch_pixiv(
            page=min(10, page), min_size=args.min,
            sort=sort if sort in ("score", "random", "new") else "score",
            cache=args.cache, skip=skip, max_items=10,
        )
        return posts
    return []


def _ai_fetch_candidates(plan, args, skip, max_candidates=24):
    searches = (plan.get("searches") or [])[:3]
    extra_block = str(plan.get("block") or "").strip()
    buckets = []
    with ThreadPoolExecutor(max_workers=3) as pool:
        futs = [pool.submit(_ai_fetch_one, spec, args, skip, extra_block) for spec in searches]
        for fut in futs:
            try:
                res = fut.result()
                if res:
                    buckets.append(res)
            except Exception:
                continue

    # Interleave buckets so no single source dominates the contact sheet
    merged = []
    seen_ids = set()
    seen_md5 = set()
    idx = 0
    while len(merged) < max_candidates and buckets:
        progressed = False
        for b in buckets:
            while b:
                p = b.pop(0)
                key = f"{p['source']}-{p['id']}"
                md5 = p.get("md5") or ""
                if key in seen_ids or (md5 and md5 in seen_md5):
                    continue
                seen_ids.add(key)
                if md5:
                    seen_md5.add(md5)
                merged.append(p)
                progressed = True
                break
            if len(merged) >= max_candidates:
                break
        if not progressed:
            break
        idx += 1

    # Broad fallback if the planned queries were too narrow
    if len(merged) < 6:
        words = [w for w in re.findall(r"[A-Za-z0-9]+", args.prompt) if len(w) > 2][:3]
        try:
            extra, _ = fetch_wallhaven(
                query=" ".join(words), page=1, min_size=args.min, ratio_str=args.ratio,
                sort="relevance" if words else "score", block=args.block, skip=skip, categories="110",
            )
            for p in extra:
                key = f"{p['source']}-{p['id']}"
                if key not in seen_ids:
                    seen_ids.add(key)
                    merged.append(p)
                if len(merged) >= max_candidates:
                    break
        except Exception:
            pass
    return merged


def _load_thumb_image(post):
    from PIL import Image
    url = post.get("thumb") or ""
    if url.startswith("file://"):
        path = url[7:]
        with Image.open(path) as im:
            return im.convert("RGB")
    headers = {"User-Agent": UA}
    if post.get("source") == "pixiv":
        headers["Referer"] = PIXIV_REF
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=12) as resp:
        raw = resp.read()
    with Image.open(io.BytesIO(raw)) as im:
        return im.convert("RGB")


def _build_contact_sheet(candidates):
    from PIL import Image, ImageDraw, ImageFont, ImageOps
    loaded = []
    with ThreadPoolExecutor(max_workers=8) as pool:
        futs = [(i, pool.submit(_load_thumb_image, p)) for i, p in enumerate(candidates)]
        for i, fut in futs:
            try:
                im = fut.result()
                loaded.append((candidates[i], im))
            except Exception:
                continue
    if not loaded:
        raise RuntimeError("could not download any candidate thumbnails")

    cols = 4
    rows = math.ceil(len(loaded) / cols)
    cell_w, cell_h, pad = 320, 180, 6
    sheet = Image.new("RGB", (cols * cell_w + (cols + 1) * pad, rows * cell_h + (rows + 1) * pad), (18, 18, 22))
    draw = ImageDraw.Draw(sheet)

    font = None
    for fp in (
        "/usr/share/fonts/TTF/DejaVuSans-Bold.ttf",
        "/usr/share/fonts/noto/NotoSans-Bold.ttf",
        "/usr/share/fonts/Adwaita/AdwaitaSans-Bold.ttf",
    ):
        if os.path.exists(fp):
            try:
                font = ImageFont.truetype(fp, 22)
                break
            except Exception:
                pass
    if font is None:
        font = ImageFont.load_default()

    valid_posts = []
    for idx, (post, im) in enumerate(loaded):
        valid_posts.append(post)
        r, c = divmod(idx, cols)
        x0 = pad + c * (cell_w + pad)
        y0 = pad + r * (cell_h + pad)
        fitted = ImageOps.fit(im, (cell_w, cell_h), method=Image.Resampling.LANCZOS)
        sheet.paste(fitted, (x0, y0))

        label = f"#{idx + 1}"
        bbox = draw.textbbox((0, 0), label, font=font)
        tw, th = bbox[2] - bbox[0], bbox[3] - bbox[1]
        bx0, by0 = x0 + 6, y0 + 6
        bx1, by1 = bx0 + tw + 14, by0 + th + 10
        draw.rounded_rectangle([bx0, by0, bx1, by1], radius=8, fill=(14, 14, 18))
        draw.text((bx0 + 7, by0 + 4 - bbox[1]), label, fill=(255, 255, 255), font=font)

    buf = io.BytesIO()
    sheet.save(buf, format="JPEG", quality=82, optimize=True)
    return valid_posts, buf.getvalue()


def cmd_ai(args):
    try:
        prompt = (args.prompt or "").strip()
        ref_b64 = _encode_ref_image(args.current) if args.current else ""
        if not prompt and not ref_b64:
            raise RuntimeError("provide a prompt or current wallpaper")
        api_key = load_gemini_key(args.env)
        if not api_key:
            raise RuntimeError(f"GEMINI_API_KEY not found in {args.env or DEFAULT_GEMINI_ENV}")

        models = ([args.model] if args.model else []) + [m for m in GEMINI_MODELS if m != args.model]
        skip = have_ids(args.have)
        if args.state:
            skip |= set(str(x) for x in load_state(args.state).get("dismissed", []))
        if args.exclude:
            for item in args.exclude.split(","):
                item = item.strip()
                if item:
                    skip.add(item)

        out({"status": "planning", "message": "Reading your wallpaper…" if (ref_b64 and not prompt) else "Planning searches…"})
        plan, plan_model = _ai_plan_queries(api_key, prompt, models, ref_b64=ref_b64)
        vibe = str(plan.get("vibe") or "").strip()

        out({"status": "fetching", "message": "Fetching candidates…", "vibe": vibe})
        candidates = _ai_fetch_candidates(plan, args, skip, max_candidates=24)
        if not candidates:
            raise RuntimeError("no online candidates matched that request")

        out({"status": "curating", "message": f"Reviewing {len(candidates)} wallpapers…", "candidates": len(candidates)})
        valid_posts, sheet_bytes = _build_contact_sheet(candidates)

        target = max(5, min(10, args.count))
        low = min(5, len(valid_posts))
        high = min(max(target, low), len(valid_posts))

        meta_lines = []
        for i, p in enumerate(valid_posts, 1):
            t = " ".join((p.get("tags") or [])[:8])
            meta_lines.append(f"#{i} [{p['source']}] {p.get('w', 0)}x{p.get('h', 0)}" + (f" ({t})" if t else ""))

        if ref_b64 and not prompt:
            goal_line = (
                f"Goal: Recommend wallpapers that match the style, palette, and mood of the FIRST image "
                f"(the user's current wallpaper; vibe: {vibe or 'similar aesthetic'}).\n"
                f"The SECOND image is the numbered contact sheet (#1 to #{len(valid_posts)})."
            )
        elif ref_b64:
            goal_line = (
                f"User request: {prompt}\n"
                f"The FIRST image is the user's current wallpaper (use it as reference if the request refers to it; "
                f"otherwise prioritize the text request). The SECOND image is the numbered contact sheet (#1 to #{len(valid_posts)})."
            )
        else:
            goal_line = (
                f"User request: {prompt}\n"
                f"Look carefully at the numbered contact sheet (#1 to #{len(valid_posts)})."
            )

        curate_prompt = (
            f"You are curating desktop wallpapers for the user.\n"
            f"{goal_line}\n"
            f"Pick the {low} to {high} wallpapers from the contact sheet that BEST match the goal. "
            f"Reject wallpapers that are off-vibe, visually cluttered, or don't fit.\n"
            f"Rank from best match to good match. Give a vivid, specific 4-9 word reason describing what makes "
            f"THIS image stand out (do not repeat the user's prompt verbatim).\n"
            f"Candidate metadata:\n" + "\n".join(meta_lines) + "\n\n"
            f"Return strict JSON:\n"
            f"{{\"picks\": [{{\"index\": 1, \"reason\": \"short reason\"}}]}}"
        )
        b64 = base64.b64encode(sheet_bytes).decode("ascii")
        curate_parts = []
        if ref_b64:
            curate_parts.append({"inlineData": {"mimeType": "image/jpeg", "data": ref_b64}})
        curate_parts.append({"inlineData": {"mimeType": "image/jpeg", "data": b64}})
        curate_parts.append({"text": curate_prompt})
        curate_models = ([plan_model] + [m for m in models if m != plan_model]) if plan_model else models
        result, vision_model = gemini_json(
            api_key,
            curate_parts,
            curate_models,
            temperature=0.35,
            timeout=35,
        )

        picks = result.get("picks") if isinstance(result, dict) else None
        if not isinstance(picks, list):
            raise RuntimeError("unexpected curation reply from Gemini")

        emitted = 0
        used_indices = set()
        for item in picks:
            if not isinstance(item, dict):
                continue
            try:
                idx = int(item.get("index", 0))
            except (TypeError, ValueError):
                continue
            if idx < 1 or idx > len(valid_posts) or idx in used_indices:
                continue
            used_indices.add(idx)
            post = dict(valid_posts[idx - 1])
            post["reason"] = str(item.get("reason") or "").strip()
            post["aiPick"] = True
            out(post)
            emitted += 1
            if emitted >= high:
                break

        if emitted == 0:
            raise RuntimeError("Gemini found no matching wallpapers in this batch")

        out({
            "meta": {
                "page": 1,
                "last_page": 1,
                "ai": True,
                "vibe": vibe,
                "candidates": len(valid_posts),
                "picked": emitted,
                "model": vision_model or plan_model,
            }
        })
        return 0
    except Exception as e:
        out({"error": str(e) or e.__class__.__name__})
        return 1


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)

    s = sub.add_parser("search")
    s.add_argument("--source", default="konachan")
    s.add_argument("--query", default="")
    s.add_argument("--page", type=int, default=0)
    s.add_argument("--min", default="")
    s.add_argument("--ratio", default="")
    s.add_argument("--sort", default="score")
    s.add_argument("--state", default="")
    s.add_argument("--have", action="append", default=[])
    s.add_argument("--block", default="")
    s.add_argument("--colors", default="")
    s.add_argument("--seed", default="")
    s.add_argument("--cache", default="")

    tg = sub.add_parser("tags")
    tg.add_argument("--source", default="konachan")
    tg.add_argument("--prefix", required=True)
    tg.add_argument("--limit", type=int, default=8)

    th = sub.add_parser("thumbs")
    th.add_argument("--dir", required=True)
    th.add_argument("--cache", required=True)
    th.add_argument("--size", type=int, default=1600)

    d = sub.add_parser("download")
    d.add_argument("--url", required=True)
    d.add_argument("--out", required=True)
    d.add_argument("--name", required=True)
    d.add_argument("--meta", default="")
    d.add_argument("--state", default="")
    d.add_argument("--referer", default="")
    d.add_argument("--prune", type=int, default=0)
    d.add_argument("--protect", action="append", default=[])

    k = sub.add_parser("keep")
    k.add_argument("--src", required=True)
    k.add_argument("--dir", required=True)

    st = sub.add_parser("state")
    st.add_argument("--file", required=True)
    st.add_argument("--set", default="")
    st.add_argument("--push", default="")
    st.add_argument("--pop", default="")
    st.add_argument("--json", default="")
    st.add_argument("--cap", type=int, default=0)

    p = sub.add_parser("palette")
    p.add_argument("--image", default="")
    p.add_argument("--url", default="")
    p.add_argument("--mode", default="dark")
    p.add_argument("--scheme", default="scheme-content")
    p.add_argument("--prefer", default="score")
    p.add_argument("--contrast", type=float, default=0.0)
    p.add_argument("--spec", default="2025")
    p.add_argument("--cache", required=True)

    ps = sub.add_parser("palettes")
    ps.add_argument("--dir", required=True)
    ps.add_argument("--mode", default="dark")
    ps.add_argument("--scheme", default="scheme-content")
    ps.add_argument("--prefer", default="score")
    ps.add_argument("--contrast", type=float, default=0.0)
    ps.add_argument("--spec", default="2025")
    ps.add_argument("--cache", required=True)
    ps.add_argument("--jobs", type=int, default=3)

    ai = sub.add_parser("ai")
    ai.add_argument("--prompt", default="")
    ai.add_argument("--current", default="")
    ai.add_argument("--count", type=int, default=8)
    ai.add_argument("--page", type=int, default=1)
    ai.add_argument("--exclude", default="")
    ai.add_argument("--min", default="")
    ai.add_argument("--ratio", default="")
    ai.add_argument("--state", default="")
    ai.add_argument("--have", action="append", default=[])
    ai.add_argument("--block", default="")
    ai.add_argument("--cache", default="")
    ai.add_argument("--env", default=DEFAULT_GEMINI_ENV)
    ai.add_argument("--model", default="")

    args = ap.parse_args()
    fn = {
        "search": cmd_search, "tags": cmd_tags, "thumbs": cmd_thumbs, "download": cmd_download,
        "keep": cmd_keep, "state": cmd_state, "palette": cmd_palette, "palettes": cmd_palettes,
        "ai": cmd_ai,
    }[args.cmd]
    sys.exit(fn(args))


if __name__ == "__main__":
    main()
