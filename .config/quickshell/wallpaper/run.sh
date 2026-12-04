#!/bin/sh
# Keeps the shell's wallpaper daemon (wallpaper/shell.qml, its own Quickshell instance that replaced awww)
# running: restarts it a second after it ends. If it dies 3 times within 10 s of starting, it hands over to
# awww (showing the picker's current wallpaper) so the desktop is never left without one; the picker then
# falls back to `awww img` by itself. Started from hypr/autostart.lua; a no-op if the instance is already up.
# QS_WALL_CFG points it at another config (scratch tests).
cfg="${QS_WALL_CFG:-$HOME/.config/quickshell/wallpaper/shell.qml}"
state="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell"
qs list --all 2>/dev/null | grep -q "Config path: $cfg\$" && exit 0
fails=0
while :; do
    start=$(date +%s)
    qs -n -p "$cfg"
    if [ $(( $(date +%s) - start )) -lt 10 ]; then
        fails=$((fails + 1))
    else
        fails=0
    fi
    if [ "$fails" -ge 3 ]; then
        echo "qs-wallpaper: failed $fails times, falling back to awww" >&2
        # readers (picker, Capture, welcome) then ask awww instead of a stale shown file
        rm -f "${XDG_RUNTIME_DIR:-/tmp}/qs-wallpaper/shown"
        awww-daemon &
        daemon=$!
        i=0
        while [ $i -lt 40 ] && ! awww query >/dev/null 2>&1; do
            sleep 0.25
            i=$((i + 1))
        done
        wall="$(cat "$state/current-wallpaper" 2>/dev/null)"
        [ -n "$wall" ] && [ -f "$wall" ] && awww img "$wall" --transition-type fade >/dev/null 2>&1
        wait $daemon
        exit 0
    fi
    sleep 1
done
