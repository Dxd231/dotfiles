#!/usr/bin/env python3
"""The TV's anime library, read-only: the shell's folder scan (scripts/anime_scan.py) with each episode's last
watch position from the immersion log (mpv.jsonl, paths resolved so /home/x/GAME_DISK and /mnt/GAME_DISK meet),
plus the AniList banners (anilist-banners.json) and a frame from the episode to continue, for the 16:9 cards.
Episodes marked watched in TV (<state>/quickshell/tv-anime-marks.json, {realpath: unix time}, TV's own file) count as
watched to the end at that time, unless the log has a newer record.

  tv_anime.py <root>...
Prints two lines of JSON:
  {"shows": [<anime_scan row>, with each part's files as [path, ep, pos, dur, last]], "banners": {"<id>": path}}
  {"frames": {"<path>": "<jpg>"}}   (the second line only once the frames exist; it can take a few seconds)
  {"frames": {...}}                 (again with the never-watched parts' first files added, when there are any)
Frames go to <cache>/quickshell/tv/frames/; one per episode and 30 s of position.

  tv_anime.py serve
The Anime page's picture worker, one JSON object per line on stdin and stdout (TvAnime's LineWorker):
  {"id", "op": "frames", "paths": [...]}  an episode strip: a 640 px frame 5 min in (30 s for a short file) per path,
                                          each sent as an event {"frame": path, "file": jpg} as it is made; the reply
                                          {"id", "frames": {path: jpg}}
  {"id", "op": "still", "path", "at"}     the hero's 1920 px still at `at` s; reply {"id", "key", "file"}
  {"id", "op": "warm", "stills": [[path, at], ...]}  stills made ahead, one event {"still": key, "file"} each
A newer request of the same op replaces one still waiting and stops one running (its reply says "dropped"); a still
goes before frames, frames before warm.
"""
import hashlib
import json
import os
import subprocess
import sys
import threading

HERE = os.path.dirname(os.path.realpath(__file__))
SCAN = os.path.join(HERE, "..", "..", "scripts", "anime_scan.py")
STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "quickshell", "immersion")
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "quickshell", "tv", "frames")
DONE = 0.92
FRAMES = 14
# new first-episode frames per scan for never-watched parts (each is ffmpeg on one file, then cached)
BARE = 40


def load(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def watched():
    """realpath -> [pos, dur, last] from the newest record of each file."""
    out = {}
    try:
        with open(os.path.join(STATE, "mpv.jsonl")) as f:
            for line in f:
                try:
                    r = json.loads(line)
                except ValueError:
                    continue
                p = r.get("path") or ""
                if not p.startswith("/"):
                    continue
                last = r.get("end") or r.get("start") or 0
                rp = os.path.realpath(p)
                if rp not in out or out[rp][2] <= last:
                    out[rp] = [r.get("pos") or 0, r.get("dur") or 0, last]
    except OSError:
        pass
    for rp, at in load(os.path.join(os.path.dirname(STATE), "tv-anime-marks.json"), {}).items():
        if not isinstance(at, (int, float)):
            continue
        rp = os.path.realpath(rp)
        if rp not in out or out[rp][2] < at:
            dur = out[rp][1] if rp in out and out[rp][1] > 0 else 1
            out[rp] = [dur, dur, at]
    return out


def wide_banners(banners):
    """The AniList ids whose banner is a real widescreen picture (at most 2:1), not the usual 4.75:1 strip that a
    16:9 card would crop to a face. PIL reads only the header; without PIL there are none."""
    try:
        from PIL import Image
    except ImportError:
        return []
    out = []
    for k, path in banners.items():
        try:
            with Image.open(path) as im:
                w, h = im.size
        except (OSError, ValueError):
            continue
        if h > 0 and w / h <= 2.0:
            out.append(k)
    return out


def frame(path, at, hd=False):
    os.makedirs(CACHE, exist_ok=True)
    dst = os.path.join(CACHE, "%s-%d%s.jpg" % (hashlib.sha1(path.encode()).hexdigest()[:16], int(at // 30), "-hd" if hd else ""))
    if os.path.exists(dst):
        return dst
    # a hero still: three tries 25 s apart, the one with the most detail kept (the biggest JPEG: a flat shot, a
    # caption card or a black frame compresses small)
    best, size = "", -1
    crop = bars(path, at) if hd else ""
    for i, t in enumerate([at, at + 25, at + 50] if hd else [at]):
        part = "%s.part%d.jpg" % (dst, i)
        try:
            subprocess.run(["ffmpeg", "-v", "error", "-nostdin", "-ss", "%.1f" % t, "-i", path, "-frames:v", "1",
                            "-vf", crop + "scale=%d:-2" % (1920 if hd else 640), "-q:v", "3" if hd else "4", "-y", part],
                           timeout=20 if hd else 12, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except (subprocess.SubprocessError, OSError):
            continue
        # ffmpeg exits 0 with no picture when the time is past the end
        if os.path.exists(part):
            if os.path.getsize(part) > size:
                if best:
                    os.remove(best)
                best, size = part, os.path.getsize(part)
            else:
                os.remove(part)
    if not best:
        return ""
    os.replace(best, dst)
    return dst


def bars(path, at):
    """A letterboxed film's black bars as an ffmpeg crop ("crop=w:h:x:y," or ""), so a still fills the screen."""
    try:
        r = subprocess.run(["ffmpeg", "-v", "info", "-nostdin", "-ss", "%.1f" % at, "-i", path, "-frames:v", "8",
                            "-vf", "cropdetect=limit=0.1:round=2:reset=0", "-f", "null", "-"],
                           timeout=20, capture_output=True, text=True)
    except (subprocess.SubprocessError, OSError):
        return ""
    found = [l.rsplit("crop=", 1)[1].split()[0] for l in r.stderr.splitlines() if "crop=" in l]
    if not found:
        return ""
    w, h, x, y = (int(v) for v in found[-1].split(":"))
    # only real bars (a dark scene can look like one big bar): most of the picture kept, cut top/bottom or sides
    return "crop=%d:%d:%d:%d," % (w, h, x, y) if w * h > 0 and h >= 0.6 * (h + 2 * y) and (y > 8 or x > 8) else ""


def still_key(path, at):
    return "%s@%d" % (path, int(at // 30))


def serve():
    """The Anime page's picture worker (see the module doc)."""
    cv = threading.Condition()
    out_lock = threading.Lock()
    jobs = []
    latest = {}
    eof = []
    order = {"still": 0, "frames": 1, "warm": 2}

    def out(obj):
        with out_lock:
            sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
            sys.stdout.flush()

    def reader():
        for line in sys.stdin:
            try:
                r = json.loads(line)
            except ValueError:
                continue
            op = r.get("op")
            if op not in order:
                out({"id": r.get("id"), "error": "unknown op"})
                continue
            with cv:
                for j in [j for j in jobs if j.get("op") == op]:
                    jobs.remove(j)
                    out({"id": j.get("id"), "dropped": True})
                latest[op] = r.get("id")
                jobs.append(r)
                cv.notify()
        with cv:
            eof.append(True)
            cv.notify()

    threading.Thread(target=reader, daemon=True).start()
    while True:
        with cv:
            while not jobs and not eof:
                cv.wait()
            # stdin closed: finish what was asked, then stop
            if not jobs:
                return
            jobs.sort(key=lambda j: order[j["op"]])
            r = jobs.pop(0)
        op, rid = r["op"], r.get("id")
        stale = lambda: latest.get(op) != rid

        def urgent():
            # a more urgent request is waiting: this one goes back in line with what it has left
            with cv:
                return any(order[j["op"]] < order[op] for j in jobs)

        def requeue(rest):
            with cv:
                jobs.append(dict(r, **rest))
        if op == "still":
            path, at = r.get("path") or "", float(r.get("at") or 300)
            out({"id": rid, "key": still_key(path, at), "file": frame(path, at, True) or (frame(path, 30.0, True) if at > 30 else "")})
        elif op == "frames":
            got = {}
            paths = r.get("paths") or []
            for i, path in enumerate(paths):
                if stale():
                    break
                if urgent():
                    requeue({"paths": paths[i:]})
                    break
                f = frame(path, 300.0) or frame(path, 30.0)
                if f:
                    got[path] = f
                    out({"frame": path, "file": f})
            else:
                out({"id": rid, "frames": got, "dropped": stale()})
        else:
            todo = r.get("stills") or []
            for i, (path, at) in enumerate(todo):
                if stale():
                    break
                if urgent():
                    requeue({"stills": todo[i:]})
                    break
                f = frame(path, float(at), True) or (frame(path, 30.0, True) if at > 30 else "")
                if f:
                    out({"still": still_key(path, float(at)), "file": f})
            else:
                out({"id": rid, "dropped": stale()})


def main():
    if sys.argv[1:2] == ["serve"]:
        return serve()
    roots = sys.argv[1:]
    try:
        shows = json.loads(subprocess.run(["python3", "-I", SCAN] + roots, capture_output=True, text=True,
                                          timeout=120).stdout or "[]")
    except (subprocess.SubprocessError, ValueError):
        shows = []
    seen = watched()
    # the episode to continue in each part: the newest watched one, or the next file once it is done
    todo = []
    bare = []
    for s in shows:
        for part in s.get("parts") or []:
            files = []
            for path, ep in part.get("files") or []:
                pos, dur, last = seen.get(os.path.realpath(path), [0, 0, 0])
                files.append([path, ep, pos, dur, last])
            part["files"] = files
            hit = max((f for f in files if f[4] > 0), key=lambda f: f[4], default=None)
            if hit is None:
                # never watched: a frame from the first file stands in for missing AniList art
                if files:
                    bare.append(files[0][0])
                continue
            at = files.index(hit)
            if hit[3] > 0 and hit[2] / hit[3] >= DONE:
                if at + 1 >= len(files):
                    continue
                todo.append((hit[4], files[at + 1][0], 90.0))
            else:
                todo.append((hit[4], hit[0], max(5.0, hit[2])))
    banners = {k: v.get("path") for k, v in load(os.path.join(STATE, "anilist-banners.json"), {}).items() if v.get("path")}
    print(json.dumps({"shows": shows, "banners": banners, "bannerWide": wide_banners(banners)}, ensure_ascii=False), flush=True)
    frames = {}
    for _, path, at in sorted(todo, reverse=True)[:FRAMES]:
        f = frame(path, at)
        if f:
            frames[path] = f
    print(json.dumps({"frames": frames}, ensure_ascii=False), flush=True)
    # the unwatched parts' first files: made once (cached), a few per scan, past the opening where the file is long
    made = 0
    for path in bare:
        known = any(os.path.exists(os.path.join(CACHE, "%s-%d.jpg" % (hashlib.sha1(path.encode()).hexdigest()[:16], at // 30)))
                    for at in (300, 30))
        if not known and made >= BARE:
            continue
        f = frame(path, 300.0) or frame(path, 30.0)
        made += 0 if known else 1
        if f:
            frames[path] = f
    if bare:
        print(json.dumps({"frames": frames}, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()
