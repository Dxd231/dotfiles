#!/bin/sh
# Keeps the shell's polkit agent (polkit/shell.qml, its own Quickshell instance) running: restarts it a
# second after it ends (Quickshell 0.3.2's polkit code can crash on overlapping or cancelled requests,
# upstream #1312 / #1016). If it dies 3 times within 10 s (module missing, another agent holds the session),
# it hands over to mate-polkit's GTK agent so the session is never left without one.
# Started from hypr/autostart.lua.
cfg="$HOME/.config/quickshell/polkit/shell.qml"
fallback=/usr/lib/mate-polkit/polkit-mate-authentication-agent-1
fails=0
while :; do
    start=$(date +%s)
    qs -n -p "$cfg"
    if [ $(( $(date +%s) - start )) -lt 10 ]; then
        fails=$((fails + 1))
    else
        fails=0
    fi
    if [ "$fails" -ge 3 ] && [ -x "$fallback" ]; then
        echo "qs-polkit: failed $fails times, falling back to mate-polkit" >&2
        exec "$fallback"
    fi
    sleep 1
done
