#!/usr/bin/env bash
# Opens folders in Files, the shell's own file manager: in the running instance when there is one, else in a
# new one. A file path (or file:// URI) opens its folder with the file selected.
#   run.sh [--new-window] [--extract] [path|uri ...]
# --extract (the archive handler, material-finder-extract.desktop): show each archive and unpack it beside it.
# --mount (the disk image handler, material-finder-mount.desktop): mount each image (mountimage.sh) and open it.
# No path (the .desktop launch): a new window in the running instance (or start one in the home folder), so
# the launcher can open as many windows as you like; --new-window always makes another window. Without the qs-files helper installed (files/install.sh) it hands the folder to xdg-open instead.
set -u
here=$(cd "$(dirname "$(readlink -f "$0")")" && pwd)
cfg="$here/shell.qml"
bin="${QS_FILES_BIN:-$HOME/.local/bin/qs-files}"

# file:///a%20b → /a b
decode() {
    local s=${1#file://}
    s=${s//\\/\\\\}
    printf '%b' "${s//%/\\x}"
}

new=0
restore=0
extract=0
mount=0
paths=()
for a in "$@"; do
    case "$a" in
        --new-window) new=1 ;;
        --restore) restore=1 ;;
        --extract) extract=1 ;;
        --mount) mount=1 ;;
        --select) ;; # the default for a file
        *) paths+=("$(decode "$a")") ;;
    esac
done

# disk images: open where they got mounted (the password dialog comes first); a failed one is left out
if [ $mount -eq 1 ]; then
    mps=()
    for p in "${paths[@]}"; do
        mp=$("$here/mountimage.sh" "$p") && [ -n "$mp" ] && mps+=("$mp")
    done
    [ ${#mps[@]} -eq 0 ] && exit 1
    paths=("${mps[@]}")
fi

if [ ! -x "$bin" ]; then
    p=${paths[0]:-$HOME}
    [ -d "$p" ] || p=$(dirname "$p")
    exec xdg-open "$p"
fi

# one launch at a time, so two quick calls don't start two instances
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/qs-files-run.lock"
flock 9

# addresses of the open Files windows, one per line
addrs() { /usr/bin/hyprctl clients -j 2>/dev/null | python3 -c 'import json,sys; [print(c["address"]) for c in json.load(sys.stdin) if c["class"] == "qs-files"]'; }
# Hyprland puts a new window of a running client on the workspace its first window was opened on, so a new
# window is moved to the workspace you are on (and focused) once it appears
place_new() {
    local ws=$1 before=$2 a
    for _ in $(seq 1 40); do
        for a in $(addrs); do
            case $'\n'"$before"$'\n' in *$'\n'"$a"$'\n'*) continue ;; esac
            /usr/bin/hyprctl dispatch "hl.dsp.window.move({ workspace = $ws, follow = false, window = \"address:$a\" })" >/dev/null 2>&1
            /usr/bin/hyprctl dispatch "hl.dsp.focus({ window = \"address:$a\" })" >/dev/null 2>&1
            return
        done
        sleep 0.05
    done
}

ipc() { qs ipc -p "$cfg" call files "$@" >/dev/null 2>&1; }
raise() { /usr/bin/hyprctl dispatch 'hl.dsp.focus({ window = "class:qs-files" })' >/dev/null 2>&1; }

if ipc state; then
    [ $mount -eq 1 ] && ipc placesChanged
    if [ $restore -eq 1 ]; then
        ipc restore
        raise
        exit 0
    fi
    [ ${#paths[@]} -eq 0 ] && new=1
    if [ $new -eq 1 ]; then
        ws=$(/usr/bin/hyprctl activeworkspace -j | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])')
        before=$(addrs)
    fi
    if [ ${#paths[@]} -eq 0 ]; then
        if [ $new -eq 1 ]; then ipc newWindow ""; fi
    elif [ $new -eq 1 ]; then
        ipc newWindow "${paths[0]}"
    else
        ipc open "${paths[0]}"
    fi
    for p in "${paths[@]:1}"; do ipc tab "$p"; done
    # raising by class would jump to an older window's workspace, so a new window is placed instead
    if [ $new -eq 1 ]; then place_new "$ws" "$before"; else raise; fi
    if [ $extract -eq 1 ]; then for p in "${paths[@]}"; do ipc extractFile "$p"; done; fi
    exit 0
fi

# not running: start it on the first path, then add the others as tabs
if [ $restore -eq 1 ]; then
    QS_FILES_RESTORE=1 setsid -f qs -n -p "$cfg" >/dev/null 2>&1 9>&-
else
    QS_FILES_PATH="${paths[0]:-}" setsid -f qs -n -p "$cfg" >/dev/null 2>&1 9>&-   # not holding the launch lock
fi
if [ ${#paths[@]} -gt 1 ] || [ $extract -eq 1 ]; then
    for _ in $(seq 1 100); do
        ipc state && break
        sleep 0.1
    done
    if [ $extract -eq 1 ]; then
        for p in "${paths[@]}"; do ipc extractFile "$p"; done
    else
        for p in "${paths[@]:1}"; do ipc tab "$p"; done
    fi
fi
