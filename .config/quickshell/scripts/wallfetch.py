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
  palette  (--image P | --url U) --mode dark|light --scheme TYPE --prefer lightness|darkness --cache DIR
           -> {"palette": {role: "#hex"}}
  palettes --dir D --cache DIR (+ palette settings)
           -> {"path": P, "palette": {...}} per local wallpaper, cached ones first
"""
import argparse
import fcntl
import hashlib
import json
import os
import random
import re
import shutil
import subprocess
import sys
import time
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
PALETTE_ROLES = ["primary", "secondary", "tertiary", "primary_container", "surface_container_high"]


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

def search_moebooru(args):
    base = MOEBOORU[args.source]
    mw, mh = parse_size(args.min)
    ratio = parse_ratio(args.ratio)
    tags = ["rating:safe"]
    if mw:
        tags.append(f"width:>={mw}")
    if mh:
        tags.append(f"height:>={mh}")
    if args.sort == "score":
        tags.append("order:score")
    elif args.sort == "random":
        tags.append("order:random")
    tags += [t for t in (args.query or "").split() if t]
    tags += ["-" + t.lstrip("-") for t in (args.block or "").split() if t]

    # score order is deterministic: with no page asked for, a random page of the top 60 gives variety
    page = args.page
    if page <= 0:
        page = random.randint(1, 60) if args.sort == "score" else 1
    url = f"{base}/post.json?tags={urllib.parse.quote(' '.join(tags))}&limit=40&page={page}"
    data = get_json(url)
    if not isinstance(data, list):
        raise RuntimeError("unexpected reply")

    skip = set(args.skip)
    seen_md5 = set()
    count = 0
    for p in data:
        pid = str(p.get("id", ""))
        sample = (p.get("sample_url") or p.get("jpeg_url") or "").strip()
        # the 150 px preview is tiny and arrives at once; the sample sharpens it afterwards
        thumb = (p.get("preview_url") or "").strip() or sample
        full = (p.get("file_url") or "").strip()
        w, h = int(p.get("width", 0)), int(p.get("height", 0))
        if not (pid and thumb and full) or f"{args.source}-{pid}" in skip or p.get("md5") in seen_md5:
            continue
        if ratio and h and abs(w / h - ratio) / ratio > 0.08:
            continue
        if not ratio and w <= h:
            continue
        seen_md5.add(p.get("md5"))
        out({
            "source": args.source, "id": pid, "thumb": thumb, "hires": sample, "full": full, "w": w, "h": h,
            "tags": (p.get("tags") or "").split(), "page": f"{base}/post/show/{pid}",
            "md5": p.get("md5", ""), "score": p.get("score", 0), "pageNum": page,
        })
        count += 1
    # Moebooru gives no page count: a short page means the end
    out({"meta": {"page": page, "last_page": page if len(data) < 40 else 100000}})
    if count == 0:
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


def search_wallhaven(args):
    mw, mh = parse_size(args.min)
    ratio = args.ratio.replace(":", "x") if args.ratio else ""
    q = (args.query or "").strip()
    for t in (args.block or "").split():
        q += " -" + t.lstrip("-")
    params = {
        "categories": "010", "purity": "100",
        "sorting": {"score": "toplist", "random": "random", "new": "date_added"}.get(args.sort, "toplist"),
        "page": args.page if args.page > 0 else (1 if args.sort == "random" else random.randint(1, 10)), "q": q.strip(),
    }
    if mw and mh:
        params["atleast"] = f"{mw}x{mh}"
    if ratio:
        params["ratios"] = ratio
    if args.colors:
        c = nearest_wallhaven_color(args.colors)
        if c:
            params["colors"] = c
    if args.sort == "random" and args.seed:
        params["seed"] = args.seed
    if params["sorting"] == "toplist":
        params["topRange"] = "1y"
    data = get_json(WALLHAVEN + "?" + urllib.parse.urlencode({k: v for k, v in params.items() if v != ""}))
    items = data.get("data") or []
    skip = set(args.skip)
    count = 0
    for p in items:
        pid = str(p.get("id", ""))
        thumbs = p.get("thumbs") or {}
        thumb = thumbs.get("large") or thumbs.get("original") or ""
        full = p.get("path") or ""
        if not (pid and thumb and full) or f"wallhaven-{pid}" in skip:
            continue
        out({
            "source": "wallhaven", "id": pid, "thumb": thumb, "hires": full, "full": full,
            "w": p.get("dimension_x", 0), "h": p.get("dimension_y", 0), "tags": [],
            "page": p.get("url") or f"https://wallhaven.cc/w/{pid}", "md5": "",
            "score": p.get("favorites", 0), "pageNum": params["page"], "colors": p.get("colors") or [],
        })
        count += 1
    meta = data.get("meta") or {}
    out({"meta": {"page": meta.get("current_page", params["page"]), "last_page": meta.get("last_page", 1),
                  "seed": meta.get("seed") or ""}})
    if count == 0:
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


def search_pixiv(args):
    """The public ranking (no login needed): daily / weekly / rookie, landscape and all-ages pictures only."""
    mode = {"score": "daily", "random": "weekly", "new": "rookie"}.get(args.sort, "daily")
    page = args.page if args.page > 0 else random.randint(1, 10)
    data = get_json(f"https://www.pixiv.net/ranking.php?mode={mode}&content=illust&format=json&p={page}", PIXIV_REF)
    items = data.get("contents") or []
    if args.sort == "random":
        random.shuffle(items)
    mw, _ = parse_size(args.min)
    skip = set(args.skip)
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
    count = 0
    with ThreadPoolExecutor(6) as pool:
        jobs = [pool.submit(pixiv_post, x, args.cache) for x in picks[:12]]
        for job in as_completed(jobs):
            try:
                post = job.result()
            except Exception:
                continue
            post["pageNum"] = page
            out(post)
            count += 1
    out({"meta": {"page": page, "last_page": 10 if data.get("next") else page}})
    if count == 0:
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

def palette_of(src, args):
    """The palette matugen would make of `src` with these settings, cached on disk by picture and settings.
    Always the original: matugen's colours from the 1600 px thumbs differ visibly (a few by a whole hue).
    Returns (palette, from_cache)."""
    st = os.stat(src)
    key = hashlib.sha1(f"{src}|{st.st_mtime}|{args.mode}|{args.scheme}|{args.prefer}|{args.contrast}".encode()).hexdigest()
    cache = os.path.join(args.cache, "palettes", key + ".json")
    try:
        with open(cache) as f:
            pal = json.load(f)
        os.utime(cache)  # pruning goes by last use
        return pal, True
    except (OSError, ValueError):
        pass
    r = subprocess.run(
        ["matugen", "image", src, "--dry-run", "-j", "hex", "-m", args.mode, "-t", args.scheme,
         "--prefer", args.prefer, "--contrast", str(args.contrast)],
        capture_output=True, text=True, timeout=20)
    if r.returncode != 0:
        raise RuntimeError("matugen failed")
    colors = json.loads(r.stdout)["colors"]
    pal = {role: colors[role][args.mode]["color"] for role in PALETTE_ROLES if role in colors}
    os.makedirs(os.path.dirname(cache), exist_ok=True)
    tmp = f"{cache}.{os.getpid()}.tmp"
    with open(tmp, "w") as f:
        json.dump(pal, f)
    os.replace(tmp, cache)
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
        out({"palette": palette_of(src, args)[0]})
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
            st = os.stat(path)
            key = hashlib.sha1(f"{path}|{st.st_mtime}|{args.mode}|{args.scheme}|{args.prefer}|{args.contrast}".encode()).hexdigest()
            cached = os.path.exists(os.path.join(args.cache, "palettes", key + ".json"))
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
    p.add_argument("--prefer", default="lightness")
    p.add_argument("--contrast", type=float, default=0.0)
    p.add_argument("--cache", required=True)

    ps = sub.add_parser("palettes")
    ps.add_argument("--dir", required=True)
    ps.add_argument("--mode", default="dark")
    ps.add_argument("--scheme", default="scheme-content")
    ps.add_argument("--prefer", default="lightness")
    ps.add_argument("--contrast", type=float, default=0.0)
    ps.add_argument("--cache", required=True)
    ps.add_argument("--jobs", type=int, default=3)

    args = ap.parse_args()
    fn = {"search": cmd_search, "tags": cmd_tags, "thumbs": cmd_thumbs, "download": cmd_download, "keep": cmd_keep, "state": cmd_state, "palette": cmd_palette, "palettes": cmd_palettes}[args.cmd]
    sys.exit(fn(args))


if __name__ == "__main__":
    main()
