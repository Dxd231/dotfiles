#!/usr/bin/env python3
"""Writes TV's navigation cues (tv/sounds/*.wav): short, soft, low-gain blips made from decaying sines with a
little low-passed noise for a matte "tap" attack. Run again after changing a recipe; TvCues loads the files."""
import os
import wave

import numpy as np

RATE = 48000
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sounds")


def tone(f0, f1, dur, tau, partials=((1, 1.0), (2, 0.18))):
    t = np.arange(int(RATE * dur)) / RATE
    f = f0 + (f1 - f0) * np.minimum(t / dur, 1.0)
    phase = 2 * np.pi * np.cumsum(f) / RATE
    s = sum(a * np.sin(k * phase) for k, a in partials)
    return s * np.exp(-t / tau)


def tap(dur, tau, cut):
    n = int(RATE * dur)
    x = np.random.default_rng(7).standard_normal(n)
    # one-pole low-pass: a dull "wood" tap, not a hiss
    a = np.exp(-2 * np.pi * cut / RATE)
    y = np.empty(n)
    acc = 0.0
    for i in range(n):
        acc = (1 - a) * x[i] + a * acc
        y[i] = acc
    t = np.arange(n) / RATE
    return y / (np.abs(y).max() or 1) * np.exp(-t / tau)


def place(parts, length):
    buf = np.zeros(int(RATE * length))
    for at, sig in parts:
        i = int(RATE * at)
        sig = sig[: len(buf) - i]
        buf[i : i + len(sig)] += sig
    return buf


def finish(x, peak):
    n = len(x)
    att = int(RATE * 0.0015)
    rel = int(RATE * 0.006)
    env = np.ones(n)
    env[:att] = np.linspace(0, 1, att)
    env[n - rel :] = np.linspace(1, 0, rel)
    x = x * env
    return x / (np.abs(x).max() or 1) * peak


CUES = {
    # focus moved: one tiny high tick
    "move": lambda: finish(place([(0, tone(1150, 1100, 0.04, 0.007)), (0, 0.25 * tap(0.01, 0.002, 2500))], 0.045), 0.10),
    # OK / click: two quick rising notes
    "select": lambda: finish(place([(0, tone(740, 740, 0.05, 0.012)), (0.028, tone(988, 988, 0.06, 0.016)),
                                    (0, 0.3 * tap(0.012, 0.003, 1800))], 0.095), 0.15),
    # Back: the same two notes falling, a touch softer
    "back": lambda: finish(place([(0, tone(988, 988, 0.05, 0.012)), (0.028, tone(660, 660, 0.06, 0.016)),
                                  (0, 0.3 * tap(0.012, 0.003, 1800))], 0.095), 0.13),
    # a page opens: a short rising glide
    "open": lambda: finish(place([(0, tone(520, 880, 0.09, 0.035)), (0, 0.3 * tap(0.015, 0.004, 1400))], 0.11), 0.13),
    # a sheet slides in: a soft low thud
    "sheet": lambda: finish(place([(0, tone(190, 160, 0.14, 0.04, ((1, 1.0), (2, 0.3), (3, 0.08)))),
                                   (0, 0.5 * tap(0.03, 0.008, 600))], 0.15), 0.2),
}


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, make in CUES.items():
        pcm = (make() * 32767).astype("<i2").tobytes()
        with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(pcm)
        print(name, len(pcm) // 2, "frames")


if __name__ == "__main__":
    main()
