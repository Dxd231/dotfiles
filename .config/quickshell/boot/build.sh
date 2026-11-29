#!/bin/sh
# Builds the boot screen's images, user side, nothing installed: boot/render/shell.qml draws them headless
# with the shell's own shapes, palette and type into ~/.cache/qs-boot/out (or $1). apply.sh installs them.
set -e
SRC="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:-${XDG_CACHE_HOME:-$HOME/.cache}/qs-boot/out}"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/quickshell"
WALL="${QS_BOOT_WALL:-$(cat "$STATE/current-wallpaper" 2>/dev/null)}"
[ -f "$WALL" ] || WALL=""

rm -rf "$OUT.new"; mkdir -p "$OUT.new"
# its own scratch state so the headless run can't touch the live shell's files
QS_BOOT_OUT="$OUT.new" QS_BOOT_WALL="$WALL" \
    QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=rhi QSG_RHI_BACKEND=opengl \
    timeout 120 qs -n -p "$SRC/render/shell.qml"
[ -f "$OUT.new/font.png" ] || { echo "build.sh: the renderer did not finish" >&2; exit 1; }

# assemble the Plymouth theme: its images + the script with the palette filled in
mkdir -p "$OUT.new/plymouth"
cp "$SRC/plymouth/m3e.plymouth" "$OUT.new/plymouth/"
for f in bg active dot track tdot label-boot label-shutdown label-reboot label-update pill bullet; do
    cp "$OUT.new/$f.png" "$OUT.new/plymouth/"
done
cp "$OUT.new"/ind-*.png "$OUT.new/plymouth/"
python3 - "$STATE/colors.json" "$SRC/plymouth/m3e.script" "$OUT.new/plymouth/m3e.script" <<'PY'
import json, sys
colors, src, dst = sys.argv[1:]
c = json.load(open(colors))
def rgb(name):
    h = c[name].lstrip("#")
    return ", ".join(f"{int(h[i:i + 2], 16) / 255:.3f}" for i in (0, 2, 4))
s = open(src).read().replace("@MSG_RGB@", rgb("on_surface_variant")).replace("@PROMPT_RGB@", rgb("on_surface"))
open(dst, "w").write(s)
PY

# assemble the rEFInd theme (apply.sh copies it to /boot/EFI/refind/themes/m3e)
mkdir -p "$OUT.new/refind"
for f in banner selection_big selection_small font os_arch os_arch_text os_limine func_firmware func_reset func_about func_shutdown; do
    cp "$OUT.new/$f.png" "$OUT.new/refind/"
done

rm -rf "$OUT"; mv "$OUT.new" "$OUT"
echo "$OUT"
