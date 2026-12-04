#!/bin/sh
# Loads the capture-offscreen plugin (main.cpp) into the running Hyprland, building it first when the build is
# missing or stale: another Hyprland commit, or main.cpp changed. Run from autostart.lua; safe to run again.
# Log: ~/.cache/hypr-plugins/capture-offscreen.log
set -u
dir=$(dirname "$(readlink -f "$0")")
out="${XDG_CACHE_HOME:-$HOME/.cache}/hypr-plugins"
so="$out/capture-offscreen.so"
log="$out/capture-offscreen.log"
mkdir -p "$out"
exec >>"$log" 2>&1
echo "--- $(date '+%F %T')"

if hyprctl plugin list | grep -q '^Plugin capture-offscreen '; then
    echo "already loaded"
    exit 0
fi

running=$(hyprctl version -j | jq -r .commit)
headers=$(sed -n 's/^#define GIT_COMMIT_HASH *"\(.*\)"/\1/p' /usr/include/hyprland/src/version.h 2>/dev/null)
want="$running $(sha1sum "$dir/main.cpp" | cut -d' ' -f1)"

if [ ! -f "$so" ] || [ "$(cat "$out/capture-offscreen.stamp" 2>/dev/null)" != "$want" ]; then
    if [ "$headers" != "$running" ]; then
        # Hyprland was updated but this session still runs the old one: the next login builds it
        echo "headers ($headers) don't match the running Hyprland ($running); not building"
        exit 1
    fi
    echo "building for $running"
    # built beside the old one and renamed over it: a library Hyprland has mapped is never rewritten in place
    tmp="$out/capture-offscreen.so.new"
    if ! g++ -shared -fPIC -std=c++2b -O2 --no-gnu-unique "$dir/main.cpp" -o "$tmp" \
        $(pkg-config --cflags pixman-1 libdrm hyprland pangocairo libinput libudev wayland-server xkbcommon); then
        echo "build failed"
        rm -f "$tmp"
        exit 1
    fi
    mv -f "$tmp" "$so"
    echo "$want" >"$out/capture-offscreen.stamp"
fi

hyprctl plugin load "$so"
