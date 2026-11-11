#!/usr/bin/env python3
"""Media helper for the clipboard history (Services/Clipboard.qml).

usage: clip_media.py CACHE_DIR JOB...
  img:ID:EXT   decode cliphist entry ID into CACHE_DIR/ID.EXT (kept if it is there already)
  file:ID      read the file:// link in entry ID; for a video also its duration and a thumbnail
  prune:ID,ID  remove cached pictures whose id is not in the list

Prints one JSON object per img/file job:
  {"id", "file"}                                          for img
  {"id", "path", "exists", "size", "video", "dur", "thumb"}   for file
"""
import hashlib
import json
import os
import subprocess
import sys
from urllib.parse import unquote, urlparse

VIDEO = {".mp4", ".mkv", ".webm", ".mov", ".avi", ".m4v", ".wmv", ".flv"}


def decode(entry_id):
    return subprocess.run(["cliphist", "decode", entry_id], capture_output=True, timeout=10).stdout


def img_job(cache, entry_id, ext):
    out = os.path.join(cache, f"{entry_id}.{ext}")
    if not os.path.exists(out):
        data = decode(entry_id)
        if not data:
            return {"id": entry_id, "file": ""}
        tmp = out + ".part"
        with open(tmp, "wb") as f:
            f.write(data)
        os.replace(tmp, out)
    return {"id": entry_id, "file": out}


def duration(path):
    try:
        r = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path],
                           capture_output=True, text=True, timeout=10)
        return float(r.stdout.strip() or 0)
    except (ValueError, subprocess.TimeoutExpired, OSError):
        return 0.0


def file_job(cache, entry_id):
    text = decode(entry_id).decode("utf-8", "replace").strip().splitlines()
    line = text[0].strip() if text else ""
    path = unquote(urlparse(line).path) if line.startswith("file://") else line
    res = {"id": entry_id, "path": path, "exists": os.path.isfile(path) or os.path.isdir(path),
           "size": 0, "video": os.path.splitext(path)[1].lower() in VIDEO, "dur": 0, "thumb": ""}
    if not res["exists"]:
        return res
    st = os.stat(path)
    res["size"] = st.st_size
    if res["video"]:
        res["dur"] = duration(path)
        # keyed by path + mtime, so a re-recorded file gets a new picture
        key = hashlib.sha1(f"{path}:{st.st_mtime_ns}".encode()).hexdigest()[:20]
        thumb = os.path.join(cache, "thumbs", key + ".jpg")
        if not os.path.exists(thumb):
            os.makedirs(os.path.dirname(thumb), exist_ok=True)
            subprocess.run(["ffmpegthumbnailer", "-i", path, "-o", thumb, "-s", "480", "-q", "8", "-t", "10%"],
                           capture_output=True, timeout=20)
        res["thumb"] = thumb if os.path.exists(thumb) else ""
    return res


def prune(cache, keep):
    keep = set(keep)
    for name in os.listdir(cache):
        full = os.path.join(cache, name)
        if os.path.isfile(full) and name.split(".")[0] not in keep:
            os.remove(full)


def main():
    cache = sys.argv[1]
    os.makedirs(cache, exist_ok=True)
    for job in sys.argv[2:]:
        kind, _, rest = job.partition(":")
        try:
            if kind == "img":
                entry_id, _, ext = rest.partition(":")
                print(json.dumps(img_job(cache, entry_id, ext)), flush=True)
            elif kind == "file":
                print(json.dumps(file_job(cache, rest)), flush=True)
            elif kind == "prune":
                prune(cache, [x for x in rest.split(",") if x])
        except Exception as e:  # one bad entry must not stop the batch
            print(json.dumps({"id": rest.split(":")[0], "error": str(e)}), flush=True)


if __name__ == "__main__":
    main()
