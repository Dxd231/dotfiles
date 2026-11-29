#!/usr/bin/env python3
"""yt-dlp for TV's mpv core (script-opts ytdl_hook-ytdl_path): mpv's ytdl hook runs it as it would run yt-dlp.

It keeps the hook's arguments in $XDG_RUNTIME_DIR/qs-tv/ytdl/argv.json (scripts/youtube.py resolves videos ahead
with the same ones). When the YouTube worker left a fresh answer for this video (<id>.json, made with the same
arguments), it prints that at once; else it runs the real yt-dlp, with the worker's cookies file in place of
--cookies-from-browser when there is one, and drops YouTube's subtitle links from its answer (TV adds the video's own
Japanese subtitles as a file; the links would bring machine translations too).
"""
import json
import os
import re
import subprocess
import sys
import time

RUNTIME = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "qs-tv")
STREAMS = os.path.join(RUNTIME, "ytdl")
COOKIE_FILE = os.path.join(RUNTIME, "yt-cookies.txt")
STREAM_TTL = 1800
VID = re.compile(r"(?:youtube\.com/(?:watch\?(?:.*&)?v=|shorts/|live/)|youtu\.be/)([\w-]{11})")


def key(argv):
    """The arguments without the URL and the cookie options (as scripts/youtube.py hook_key)."""
    out, skip = [], False
    for a in argv:
        if skip:
            skip = False
            continue
        if a in ("--cookies-from-browser", "--cookies"):
            skip = True
            continue
        if a == "--":
            break
        out.append(a)
    # (mpv passes ytdl-raw-options in no fixed order)
    return sorted(out)


def main():
    args = sys.argv[1:]
    url = args[-1] if args else ""
    if "-J" in args and "--" in args:
        try:
            os.makedirs(STREAMS, mode=0o700, exist_ok=True)
            with open(os.path.join(STREAMS, "argv.json.part"), "w") as f:
                json.dump(args, f)
            os.replace(os.path.join(STREAMS, "argv.json.part"), os.path.join(STREAMS, "argv.json"))
        except OSError:
            pass
        m = VID.search(url)
        if m:
            p = os.path.join(STREAMS, m.group(1) + ".json")
            # the worker is resolving this one right now: its answer comes sooner than a new yt-dlp's would
            wait = os.path.join(STREAMS, m.group(1) + ".pending")
            try:
                if time.time() - os.path.getmtime(wait) < 30:
                    end = time.time() + 15
                    while os.path.exists(wait) and time.time() < end:
                        time.sleep(0.05)
            except OSError:
                pass
            try:
                if time.time() - os.path.getmtime(p) < STREAM_TTL:
                    with open(p) as f:
                        d = json.load(f)
                    if d.get("argv") == key(args):
                        sys.stdout.write(d["json"] + "\n")
                        sys.stdout.flush()
                        return 0
            except (OSError, ValueError, KeyError):
                pass
    if os.path.exists(COOKIE_FILE) and time.time() - os.path.getmtime(COOKIE_FILE) < 6 * 3600 and "--cookies-from-browser" in args:
        i = args.index("--cookies-from-browser")
        args = args[:i] + ["--cookies", COOKIE_FILE] + args[i + 2:]
    if "-J" not in args or not VID.search(url):
        os.execvp("yt-dlp", ["yt-dlp"] + args)
    # a YouTube video: TV adds the video's own Japanese subtitles itself (scripts/youtube.py `subs`), so the
    # hook gets none of YouTube's (its "ja" on a non-Japanese video is a machine translation)
    r = subprocess.run(["yt-dlp"] + args, stdout=subprocess.PIPE)
    out = r.stdout
    if r.returncode == 0:
        try:
            info = json.loads(out)
            info["requested_subtitles"] = {}
            out = json.dumps(info).encode()
        except ValueError:
            pass
    sys.stdout.buffer.write(out)
    sys.stdout.flush()
    return r.returncode


if __name__ == "__main__":
    sys.exit(main())
