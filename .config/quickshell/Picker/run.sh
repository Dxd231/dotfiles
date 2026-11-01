#!/usr/bin/env bash
# xdg-desktop-portal-hyprland screen-share picker (custom_picker_binary in xdph.conf).
# The choice is made in the running shell (CaptureOverlay in share mode, `qs ipc call capture share`).
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# The shell's recorder (Services/Capture.qml) writes the window it wants to record here just before it
# starts gpu-screen-recorder; when the note is fresh and that window is in the list xdph passed us, answer
# straight away instead of showing the picker. Anything else goes to the picker as before.
note="${XDG_RUNTIME_DIR:-/tmp}/qs-share-preselect"
if [ -f "$note" ] && [ -n "${XDPH_WINDOW_SHARING_LIST:-}" ]; then
    handle=$(python3 -I - "$note" <<'PY'
import os, sys, time
try:
    st = os.stat(sys.argv[1])
    want = open(sys.argv[1]).read().strip()
except OSError:
    sys.exit(0)
os.unlink(sys.argv[1])
if time.time() - st.st_mtime > 15 or not want.startswith("window:"):
    sys.exit(0)
want = want[7:].lower().replace("0x", "")
for rec in os.environ["XDPH_WINDOW_SHARING_LIST"].split("[HA>]"):
    try:
        head, addr = rec.split("[HE>]")
        hid = head.split("[HC>]")[0]
        if format(int(addr.strip()), "x") == want:
            print(int(hid))
            break
    except ValueError:
        pass
PY
)
    if [ -n "$handle" ]; then
        printf '[SELECTION]/window:%s\n' "$handle"
        exit 0
    fi
fi

# Ask the running shell. It writes the choice to $out as JSON: screen / window / region / cancel / busy.
req=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/qs-share.XXXXXX") || exit 1
trap 'rm -rf "$req"' EXIT
out="$req/result.json"
if ! qs ipc call capture share "$out" >/dev/null 2>&1; then
    # no shell to ask: the stock picker still answers the portal
    exec quickshell-share-picker "$@"
fi
for _ in $(seq 1 1200); do
    [ -s "$out" ] && break
    sleep 0.1
done
if [ ! -s "$out" ]; then
    qs ipc call capture cancel >/dev/null 2>&1
    exit 1
fi

python3 -I - "$out" <<'PY'
import json, os, sys
try:
    r = json.load(open(sys.argv[1]))
except (OSError, ValueError):
    sys.exit(1)
kind = r.get("kind")
if kind == "screen":
    print("[SELECTION]/screen:%s" % r["name"])
elif kind == "region":
    print("[SELECTION]/region:%s@%d,%d,%d,%d" % (r["name"], r["x"], r["y"], r["w"], r["h"]))
elif kind == "window":
    want = str(r["addr"]).lower().replace("0x", "")
    for rec in os.environ.get("XDPH_WINDOW_SHARING_LIST", "").split("[HA>]"):
        try:
            head, addr = rec.split("[HE>]")
            if format(int(addr.strip()), "x") == want:
                print("[SELECTION]/window:%d" % int(head.split("[HC>]")[0]))
                sys.exit(0)
        except ValueError:
            pass
    sys.exit(1)
elif kind == "busy":
    sys.exit(3)
else:
    sys.exit(1)
PY
rc=$?
[ "$rc" -eq 3 ] && exec quickshell-share-picker "$@"
exit "$rc"
