#!/usr/bin/env python3
"""Turns off the Touhou launcher dialog ("Select the resolution", "Always ask at startup") before a TV run.

    th_noask.py <exe> [<wineprefix>]

ZUN's games from th10 on show a window-mode / resolution dialog at start while the ASK_AT_STARTUP bit (0x01 of the
FLAGS2 byte) is set in thNN.cfg; the dialog stalls a TV launch under gamescope. This clears that bit, nothing else, in
the cfg next to the exe and in the prefix's AppData/Roaming/ShanghaiAlice/thNN/ (th12.5+ keep it there). A missing
cfg (never run) is left alone: the game asks once and writes one, and the next run clears it.
A file is touched only when its header names a known game (byte 2) and its size matches. Layouts from ThDanConfig's
notes (github.com/Raymai97/ThDanConfig, note/*cfg.txt, "th FLAGS.txt"; th17 = th15 per src/Code/th17.cs). th18 is
not documented there: left alone.
"""
import glob
import os
import sys

# game id byte (b[2]) → (file size, FLAGS2 offset)
LAYOUT = {
    0x10: (52, 0x31),
    0x11: (60, 0x39), 0x12: (60, 0x39), 0x13: (60, 0x39),    # th12.5 / 12.8 also say 0x12
    0x14: (92, 0x39), 0x43: (92, 0x39),
    0x15: (108, 0x29), 0x16: (100, 0x29), 0x17: (100, 0x29),
}
ASK_AT_STARTUP = 0x01


def fix(path):
    try:
        with open(path, "rb") as f:
            b = bytearray(f.read())
    except OSError:
        return
    if len(b) < 4 or b[2] not in LAYOUT:
        return
    size, at = LAYOUT[b[2]]
    if len(b) != size or not b[at] & ASK_AT_STARTUP:
        return
    b[at] &= ~ASK_AT_STARTUP & 0xFF
    with open(path, "r+b") as f:
        f.write(b)
    print("th_noask: cleared Ask at startup in", path)


def main():
    if len(sys.argv) < 2:
        sys.exit("usage: th_noask.py <exe> [<wineprefix>]")
    exe = sys.argv[1]
    paths = glob.glob(os.path.join(glob.escape(os.path.dirname(exe)), "th*.cfg"))
    if len(sys.argv) > 2 and sys.argv[2]:
        paths += glob.glob(os.path.join(glob.escape(sys.argv[2]), "drive_c/users/*/AppData/Roaming/ShanghaiAlice/th*/th*.cfg"))
    for p in paths:
        fix(p)


if __name__ == "__main__":
    main()
