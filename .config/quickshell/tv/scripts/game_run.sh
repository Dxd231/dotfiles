#!/usr/bin/env bash
# Runs one game for TV (tv/Services/TvGames.qml), inside gamescope unless told not to. Settings come in the
# environment so paths with spaces need no quoting games:
#   GR_KIND      wine | native
#   GR_EXE       the exe / binary
#   GR_DIR       working directory (default: the exe's folder)
#   GR_PREFIX    Wine prefix (wine; created by umu on first run)
#   GR_PROTON    Proton dir or name for umu's PROTONPATH (wine; default GE-Proton = umu's latest GE)
#   GR_GAMESCOPE 1 = wrap in gamescope (default), 0 = run bare
#   GR_W GR_H    gamescope output size (default 1920x1080); GR_FPS frame limit (0 = none)
#   GR_LOG       log file (default /dev/null); the QML side shows its tail when a game dies at once.
#                The game's exit code goes to $GR_LOG.exit as it ends (game_watch.py: the game is over, and the code)
# (a gamescope run writes it from inside gamescope, as the game ends, before gamescope closes)
# Started by game_watch.py inside a systemd user unit, so the game outlives TV's watcher and a TV reload.
# umu: GAMEID/PROTONPATH/WINEPREFIX per `man umu`; GAMEID=umu-default applies no protonfixes.
set -u
log=${GR_LOG:-/dev/null}
mkdir -p "$(dirname "$log")" 2>/dev/null
exec >"$log" 2>&1
echo "game_run $(date -Is) kind=${GR_KIND:-} exe=${GR_EXE:-}"

cmd=()
case "${GR_KIND:-wine}" in
wine)
    export WINEPREFIX="${GR_PREFIX:?no prefix}" GAMEID="${GR_GAMEID:-umu-default}" PROTONPATH="${GR_PROTON:-GE-Proton}"
    mkdir -p "$WINEPREFIX"
    verbs="${GR_BOOTSTRAP-dsoal}"
    if [ -n "$verbs" ] && [ ! -f "$WINEPREFIX/system.reg" ] && [ ! -f "$WINEPREFIX/pfx/system.reg" ]; then
        echo "game_run: bootstrapping new prefix $WINEPREFIX ($verbs)"
        # shellcheck disable=SC2086
        umu-run winetricks $verbs || true
    fi
    # the limit in DXVK too (precise, in the game's own present); Touhou ran ~80 fps uncapped on the 100 Hz screen
    [ "${GR_FPS:-0}" != 0 ] && export DXVK_FRAME_RATE="$GR_FPS"
    cmd=(umu-run "$GR_EXE")
    ;;
native)
    cmd=("$GR_EXE")
    ;;
*)
    echo "unknown kind ${GR_KIND}"; exit 2 ;;
esac

cd "${GR_DIR:-$(dirname "$GR_EXE")}" || exit 2
# thcrap (the "(thpatch-en).exe" shortcuts): its update window runs before the game and stalls under gamescope.
# Updates off the way thcrap's own "Completely disable updates" does it (thcrap_update/src/loader_update.cpp): the
# DLL renamed to thcrap_update_disabled*.dll, which the loader treats as absent. Undo: rename it back.
th="$(dirname "$GR_EXE")/thcrap/bin"
for dll in "$th"/thcrap_update.dll "$th"/thcrap_update_64.dll; do
    [ -f "$dll" ] && mv -f "$dll" "${dll/thcrap_update/thcrap_update_disabled}" && echo "thcrap updates off: $(basename "$dll")"
done
# ZUN's start dialog ("Select the resolution" + "Always ask"): its ask bit cleared in thNN.cfg
[ "${GR_KIND:-wine}" = wine ] && python3 -I "$(dirname "$0")/th_noask.py" "$GR_EXE" "${WINEPREFIX:-}"
if [ "${GR_GAMESCOPE:-1}" = 1 ]; then
    gs=(gamescope -W "${GR_W:-1920}" -H "${GR_H:-1080}" -f)
    [ "${GR_FPS:-0}" != 0 ] && gs+=(-r "$GR_FPS")
    # shellcheck disable=SC2206
    [ -n "${GR_GSARGS:-}" ] && gs+=($GR_GSARGS)    # extra gamescope flags (tests: --backend headless)
    # shellcheck disable=SC2016
    inner='"$@"; c=$?; [ -n "$GR_STATUS" ] && echo "$c" >"$GR_STATUS"; echo "game exit $c"; exit "$c"'
    export GR_STATUS=""
    [ "$log" != /dev/null ] && GR_STATUS="$log.exit"
    cmd=("${gs[@]}" -- bash -c "$inner" game "${cmd[@]}")
fi
"${cmd[@]}"
code=$?
echo "game_run exit $code"
# (a gamescope run wrote the game's own code already)
[ "$log" != /dev/null ] && [ ! -s "$log.exit" ] && echo "$code" >"$log.exit"
exit "$code"
