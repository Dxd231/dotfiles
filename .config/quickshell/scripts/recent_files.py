#!/usr/bin/env python3
"""Recently used files per app, for the dock menu (Services/RecentFiles.qml).

Reads the freedesktop recently-used.xbel and prints one JSON object: program -> newest files first,
[{ "path", "name", "t", "dir" }]. The program is the first word of the Exec the file was opened with
(`mpv`, `qimgv`, `zathura`), not the bookmark's application name, which is often the file manager that
launched it. Only files that still exist are kept.
"""
import json
import os
import shlex
import sys
import xml.etree.ElementTree as ET
from datetime import datetime
from urllib.parse import unquote, urlparse

PER_APP = 6
NS = {"bookmark": "http://www.freedesktop.org/standards/desktop-bookmarks"}


def program(exec_line):
    s = exec_line.strip()
    if len(s) >= 2 and s[0] == s[-1] == "'":
        s = s[1:-1]
    try:
        words = shlex.split(s)
    except ValueError:
        words = s.split()
    while words and (words[0] == "env" or ("=" in words[0] and not words[0].startswith("/"))):
        words.pop(0)
    if not words:
        return ""
    if os.path.basename(words[0]) == "flatpak":
        # flatpak run [--opts] <app id> …
        rest = [w for w in words[1:] if w != "run" and not w.startswith("-")]
        return rest[0].lower() if rest else ""
    return os.path.basename(words[0]).lower()


def stamp(s):
    try:
        return datetime.fromisoformat(s.replace("Z", "+00:00")).timestamp()
    except (ValueError, AttributeError):
        return 0.0


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/.local/share/recently-used.xbel")
    try:
        root = ET.parse(path).getroot()
    except (OSError, ET.ParseError):
        print("{}")
        return
    by = {}
    for bm in root.iter("bookmark"):
        href = bm.get("href", "")
        if not href.startswith("file://"):
            continue
        fpath = unquote(urlparse(href).path)
        for app in bm.iterfind(".//bookmark:application", NS):
            prog = program(app.get("exec", ""))
            if prog in ("", "gio", "xdg-open", "xdg-desktop-portal-gtk"):
                continue
            t = stamp(app.get("modified") or bm.get("modified"))
            prev = by.setdefault(prog, {}).get(fpath)
            if prev is None or t > prev:
                by[prog][fpath] = t
    out = {}
    for prog, files in by.items():
        rows = []
        for fpath, t in sorted(files.items(), key=lambda kv: -kv[1]):
            if not os.path.exists(fpath):
                continue
            isdir = os.path.isdir(fpath)
            name = os.path.basename(fpath.rstrip("/")) or fpath
            rows.append({"path": fpath, "name": name, "t": int(t * 1000), "dir": isdir})
            if len(rows) >= PER_APP:
                break
        if rows:
            out[prog] = rows
    print(json.dumps(out, ensure_ascii=False))


if __name__ == "__main__":
    main()
