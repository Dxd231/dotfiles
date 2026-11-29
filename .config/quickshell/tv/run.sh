#!/usr/bin/env bash
# TV: the shell's 10-foot mode (tv/shell.qml, its own Quickshell instance). TV and Desktop are two modes, like
# SteamOS's Game and Desktop mode; switching plays the mode splash.
#   run.sh toggle   switch modes: start TV, or leave it for the desktop (SUPER+SHIFT+T; `switch` is the same)
#   run.sh tv       enter TV mode (starts it if needed; `show` is the old name)
#   run.sh home     enter TV mode at the top of Home (SUPER+Escape, XF86HomePage)
#   run.sh desktop  switch to the desktop (`hide` is the old name); with no TV running it makes sure the
#                   desktop keys are back and the saved mode says desktop
#   run.sh restore  at login: start TV if it was the mode left last (<state>/quickshell/tv-mode)
#   run.sh quit     stop the process (the saved mode stays as it was)
# The m3e-mpv player plugin (QML module M3e, installed by its `cmake --install build`) is looked up in
# ~/.local/lib/qt6/qml.
set -u
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
cfg="$here/shell.qml"
main="${QS_TV_MAIN:-$HOME/.config/quickshell/shell.qml}"
modefile="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/tv-mode"
cmd="${1:-toggle}"

ipc() { qs ipc -p "$cfg" call tv "$@" >/dev/null 2>&1; }

# one launch at a time, so two quick presses don't start two instances
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/qs-tv-run.lock"
flock 9

if ipc state; then
    case "$cmd" in
        toggle|switch) ipc toggle ;;
        tv|show) ipc open ;;
        home) ipc home ;;
        desktop|hide) ipc leave ;;
        restore) ;;
        quit) qs kill -p "$cfg" >/dev/null 2>&1 ;;
        *) echo "usage: run.sh [toggle|tv|home|desktop|restore|quit]" >&2; exit 2 ;;
    esac
    exit 0
fi

case "$cmd" in
    toggle|switch|tv|show|home) ;;
    restore)
        [ "$(cat "$modefile" 2>/dev/null)" = tv ] || exit 0
        ;;
    desktop|hide)
        # nothing running: the desktop's keys back (a crash may have left the `tv` submap), the mode saved
        if [ "$main" != none ]; then
            hyprctl dispatch 'hl.dsp.submap("reset")' >/dev/null 2>&1
            mkdir -p "$(dirname "$modefile")" && printf desktop >"$modefile"
        fi
        exit 0
        ;;
    *) exit 0 ;; # nothing running to quit
esac

export QML_IMPORT_PATH="$HOME/.local/lib/qt6/qml${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
export QSG_RHI_BACKEND=opengl   # libmpv renders through OpenGL
# however the instance ends (quit, crash), the main shell's overlays and the desktop's keys come back
setsid -f sh -c '
    qs -n -p "$1"
    [ "$2" = none ] && exit 0
    hyprctl dispatch "hl.dsp.submap(\"reset\")" >/dev/null 2>&1
    qs ipc -p "$2" call tv shown false
' tv "$cfg" "$main" >/dev/null 2>&1 9>&-
