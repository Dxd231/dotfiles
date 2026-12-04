#!/usr/bin/env python3
"""Icon, name and start command for a running app that has no desktop entry (the dock's AppRescue).

    app_rescue.py <pid> <class> <xwayland 0|1> <icon dir>

Prints one JSON object: {key, cls, name, icon, cmd, cwd}. `key` is the class, lowercased; for classes many
apps share (steam_proton, wine) it is "<class>:<exe name>". `icon` is a PNG/SVG copied or drawn into
<icon dir>, "" when the app has none we can reach (native Wayland apps with no desktop entry).

Icon sources, in order: the AppImage's own .DirIcon (APPDIR), the .exe's icon resource for Wine apps
(wrestool + icotool), the X11 window icon (_NET_WM_ICON, Xwayland only), an icon file next to the binary.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zlib
import struct

SHARED = {"steam_proton", "wine", "wine64", "wine-preloader"}


def read_proc(pid, name):
    try:
        with open(f"/proc/{pid}/{name}", "rb") as f:
            return f.read()
    except OSError:
        return b""


def environ(pid):
    out = {}
    for item in read_proc(pid, "environ").split(b"\0"):
        if b"=" in item:
            k, v = item.split(b"=", 1)
            out[k.decode(errors="replace")] = v.decode(errors="replace")
    return out


def argv_of(pid):
    return [a.decode(errors="replace") for a in read_proc(pid, "cmdline").split(b"\0") if a]


def link(pid, name):
    try:
        return os.readlink(f"/proc/{pid}/{name}")
    except OSError:
        return ""


def safe(s):
    return re.sub(r"[^A-Za-z0-9._-]+", "_", s).strip("_")[:80] or "app"


def run(cmd, **kw):
    try:
        return subprocess.run(cmd, capture_output=True, timeout=10, **kw)
    except (OSError, subprocess.TimeoutExpired):
        return None


# ---- Wine

def wine_prefix(env, cwd):
    p = env.get("WINEPREFIX")
    if p and os.path.isdir(p):
        return p
    # the working folder usually lies inside the prefix's drive_c
    m = re.match(r"^(.*?)/drive_c(/|$)", cwd or env.get("PWD", ""))
    if m:
        return m.group(1)
    home = os.path.expanduser("~/.wine")
    return home if os.path.isdir(home) else ""


def wine_exe(argv, env, cwd):
    """(unix path of the .exe, prefix) or ("", "")."""
    prefix = wine_prefix(env, cwd)
    for a in argv:
        if not a.lower().endswith(".exe"):
            continue
        if a.startswith("/") and os.path.isfile(a):
            return a, prefix
        m = re.match(r"^([A-Za-z]):\\(.*)$", a)
        if m and prefix:
            drive = os.path.join(prefix, "dosdevices", m.group(1).lower() + ":")
            if not os.path.isdir(drive):
                drive = os.path.join(prefix, "drive_c") if m.group(1).lower() == "c" else ""
            if drive:
                p = os.path.realpath(os.path.join(drive, m.group(2).replace("\\", "/")))
                if os.path.isfile(p):
                    return p, prefix
        # a bare name, run from its own folder
        if cwd and os.path.isfile(os.path.join(cwd, a)):
            return os.path.join(cwd, a), prefix
    return "", ""


def exe_icon(exe, dest):
    """Largest icon in the .exe's resources, as PNG."""
    if not shutil.which("wrestool") or not shutil.which("icotool"):
        return False
    with tempfile.TemporaryDirectory() as tmp:
        r = run(["wrestool", "-x", "-t", "14", "-o", tmp, exe])
        icos = [os.path.join(tmp, f) for f in os.listdir(tmp)] if r else []
        best, best_area = "", 0
        for ico in icos:
            listing = run(["icotool", "-l", ico])
            if not listing:
                continue
            for line in listing.stdout.decode(errors="replace").splitlines():
                w = re.search(r"--width=(\d+)", line)
                h = re.search(r"--height=(\d+)", line)
                i = re.search(r"--index=(\d+)", line)
                bd = re.search(r"--bit-depth=(\d+)", line)
                if not (w and h and i):
                    continue
                area = int(w.group(1)) * int(h.group(1)) * 64 + (int(bd.group(1)) if bd else 0)
                if area > best_area:
                    best, best_area = (ico, i.group(1)), area
        if not best:
            return False
        out = os.path.join(tmp, "out")
        os.mkdir(out)
        r = run(["icotool", "-x", "--index=" + best[1], "-o", out, best[0]])
        pngs = [os.path.join(out, f) for f in os.listdir(out) if f.endswith(".png")] if r else []
        if not pngs:
            return False
        shutil.copyfile(pngs[0], dest)
        return True


# ---- X11 window icon

def png_bytes(w, h, argb):
    rows = bytearray()
    for y in range(h):
        rows.append(0)
        for x in range(w):
            v = argb[y * w + x]
            rows += bytes(((v >> 16) & 255, (v >> 8) & 255, v & 255, (v >> 24) & 255))

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(rows), 9)) + chunk(b"IEND", b""))


def x11_icon(pid, dest):
    if not shutil.which("xdotool") or not shutil.which("xprop"):
        return False
    r = run(["xdotool", "search", "--pid", str(pid)])
    if not r:
        return False
    best = None
    for wid in r.stdout.decode().split():
        p = run(["xprop", "-id", wid, "-notype", "32c", "_NET_WM_ICON"])
        if not p or b"=" not in p.stdout:
            continue
        try:
            nums = [int(n) & 0xFFFFFFFF for n in p.stdout.decode().split("=", 1)[1].replace(",", " ").split()]
        except ValueError:
            continue
        i = 0
        while i + 2 <= len(nums):
            w, h = nums[i], nums[i + 1]
            if w <= 0 or h <= 0 or w > 1024 or h > 1024 or i + 2 + w * h > len(nums):
                break
            if not best or w * h > best[0] * best[1]:
                best = (w, h, nums[i + 2:i + 2 + w * h])
            i += 2 + w * h
    if not best or best[0] < 16:
        return False
    with open(dest, "wb") as f:
        f.write(png_bytes(*best))
    return True


# ---- files on disk

def appimage_icon(env, dest_base):
    d = env.get("APPDIR", "")
    if not d or not os.path.isdir(d):
        return ""
    cands = [os.path.join(d, ".DirIcon")]
    cands += [os.path.join(d, f) for f in sorted(os.listdir(d)) if f.lower().endswith((".png", ".svg"))]
    for c in cands:
        real = os.path.realpath(c)
        if os.path.isfile(real):
            return copy_icon(real, dest_base)
    return ""


def nearby_icon(exe, cls, dest_base):
    if not exe or not exe.startswith("/"):
        return ""
    names = {cls.lower(), os.path.splitext(os.path.basename(exe))[0].lower(), "icon", "logo", "app"}
    d = os.path.dirname(exe)
    for folder in (d, os.path.join(d, "resources"), os.path.join(d, "icons"), os.path.dirname(d)):
        try:
            files = os.listdir(folder)
        except OSError:
            continue
        for f in sorted(files):
            stem, ext = os.path.splitext(f)
            if ext.lower() in (".png", ".svg") and stem.lower() in names:
                return copy_icon(os.path.join(folder, f), dest_base)
    return ""


def copy_icon(src, dest_base):
    with open(src, "rb") as f:
        head = f.read(512)
    ext = ".png" if head.startswith(b"\x89PNG") else ".svg" if b"<svg" in head or b"<?xml" in head else ""
    if not ext:
        return ""
    dest = dest_base + ext
    shutil.copyfile(src, dest)
    return dest


def main():
    pid, cls, xway, icon_dir = sys.argv[1], sys.argv[2], sys.argv[3] == "1", sys.argv[4]
    os.makedirs(icon_dir, exist_ok=True)
    argv, env = argv_of(pid), environ(pid)
    cwd = link(pid, "cwd")
    exe = link(pid, "exe")

    wexe, prefix = wine_exe(argv, env, cwd)
    stem = os.path.splitext(os.path.basename(wexe))[0] if wexe else ""
    key = cls.lower()
    if key in SHARED and stem:
        key = key + ":" + stem.lower()

    # how to start it again
    cmd = []
    if wexe:
        cmd = (["env", "WINEPREFIX=" + prefix] if prefix else []) + ["wine", wexe]
        cwd = os.path.dirname(wexe)
    elif env.get("APPIMAGE"):
        cmd = [env["APPIMAGE"]] + argv[1:]
    elif argv:
        cmd = argv[:]
        if not cmd[0].startswith("/") and "/" in cmd[0] and cwd:
            cmd[0] = os.path.normpath(os.path.join(cwd, cmd[0]))

    if stem:
        name = stem
    else:
        base = re.sub(r"\.(exe|bin|x86_64|x86|x64|elf)$", "", cls.split(".")[-1], flags=re.I)
        name = base[:1].upper() + base[1:] if base.islower() else base

    base = os.path.join(icon_dir, safe(key))
    for old in (base + ".png", base + ".svg"):
        if os.path.exists(old):
            os.remove(old)
    icon = appimage_icon(env, base)
    if not icon and wexe and exe_icon(wexe, base + ".png"):
        icon = base + ".png"
    if not icon and xway and x11_icon(pid, base + ".png"):
        icon = base + ".png"
    if not icon:
        icon = nearby_icon(exe if not wexe else "", cls, base)

    print(json.dumps({"key": key, "cls": cls, "name": name, "icon": icon, "cmd": cmd, "cwd": cwd}))


if __name__ == "__main__":
    main()
