#!/bin/sh
# Shows the built splash (boot/build.sh output) in an X11 window on the desktop, no root and nothing installed:
# plymouthd runs as "root" inside an unprivileged user namespace (`unshare -r`, no real privileges), with a
# private /run/plymouth/themes holding the theme, and draws through its x11 renderer (tried first when udev
# is ignored and DISPLAY answers).
#   boot/preview.sh [boot|shutdown|reboot] [seconds]   (2 s in: a message line for 3 s, then the password field for 4 s)
MODE="${1:-boot}"
SECS="${2:-12}"
OUT="${XDG_CACHE_HOME:-$HOME/.cache}/qs-boot"
P="$OUT/preview"
[ -f "$OUT/out/plymouth/m3e.script" ] || { echo "preview.sh: run boot/build.sh first" >&2; exit 1; }
[ -n "$DISPLAY" ] || { echo "preview.sh: needs DISPLAY (XWayland)" >&2; exit 1; }
rm -rf "$P"; cp -r "$OUT/out/plymouth" "$P"
sed -i 's|/usr/share/plymouth/themes/m3e|/run/plymouth/themes/m3e|' "$P/m3e.plymouth"

exec unshare -r -m --propagation private sh -c '
    mount -t tmpfs tmpfs /run/plymouth && mkdir /run/plymouth/themes && ln -s "$0" /run/plymouth/themes/m3e || exit 1
    # plymouthd needs a real terminal: give it a pseudo-terminal through script(1)
    script -qfec "plymouthd --no-daemon --no-boot-log --mode=$1 --tty=\$(tty) --debug --debug-file=$3/preview.log \
        --kernel-command-line=\"splash plymouth.splash=m3e plymouth.ignore-udev plymouth.graphical\"" /dev/null >/dev/null &
    sleep 1
    plymouth show-splash
    sleep 2; plymouth display-message --text="Checking file systems"
    sleep 3; plymouth hide-message --text="Checking file systems"
    # the password field: a prompt that nobody answers, dropped after 4 s
    plymouth ask-for-password --prompt="Unlock disk" >/dev/null 2>&1 &
    sleep 4; kill $! 2>/dev/null
    sleep "$(( $2 > 10 ? $2 - 10 : 1 ))"
    plymouth quit
    wait
' "$P" "$MODE" "$SECS" "$OUT"
