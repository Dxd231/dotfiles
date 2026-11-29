#!/usr/bin/env python3
"""Extracts official Android 16 QPR2 AOSP UI sound effects into sounds/*.wav for Services/UiCues.qml.

Source: ~/Projects/m3-source/systemui (AOSP platform/frameworks/base, branch android16-qpr2-release)
Requires: git, ffmpeg.
"""
import os
import subprocess

REPO = os.path.expanduser("~/Projects/m3-source/systemui")
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sounds")

MAPPING = {
    "tap": "data/sounds/effects/ogg/Effect_Tick_48k.ogg",
    "bloom": "data/sounds/effects/ogg/Effect_Tick_48k.ogg",
    "dismiss": "data/sounds/effects/ogg/KeypressStandard_48k.ogg",
    "toggle_on": "data/sounds/effects/ogg/KeypressReturn_48k.ogg",
    "toggle_off": "data/sounds/effects/ogg/KeypressDelete_48k.ogg",
    "celebrate": "data/sounds/effects/material/ogg/WirelessChargingStarted_48k.ogg",
}


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, rel in MAPPING.items():
        ogg = subprocess.check_output(["git", "-C", REPO, "show", f"HEAD:{rel}"])
        wav_path = os.path.join(OUT, f"{name}.wav")
        subprocess.run(
            [
                "ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
                "-i", "pipe:0", "-ar", "48000", "-ac", "1", "-c:a", "pcm_s16le",
                wav_path,
            ],
            input=ogg,
            check=True,
        )
        print(f"{name}.wav <- {rel} ({os.path.getsize(wav_path)} bytes)")


if __name__ == "__main__":
    main()
