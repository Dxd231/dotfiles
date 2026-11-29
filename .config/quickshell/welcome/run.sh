#!/bin/sh
# Welcome screen after SDDM: a tiny Quickshell instance (welcome/shell.qml) that covers the screen with SDDM's
# blurred wallpaper and a greeting from the first moment of the session, until the main shell and the wallpaper
# are up, then fades away and exits. Started first from hypr/autostart.lua (hyprland.start), so it runs once
# per login and a shell restart doesn't replay it.
#   run.sh          start it (no-op if one is already up)
#   run.sh leave    fade it away now
cfg="$HOME/.config/quickshell/welcome/shell.qml"
case "$1" in
leave) exec qs ipc -p "$cfg" call welcome leave ;;
esac
qs list --all 2>/dev/null | grep -q "Config path: $cfg\$" && exit 0
exec qs -n -p "$cfg"
