#!/bin/sh
# Installs rEFInd with the M3E menu next to Limine (root, run through pkexec). Limine stays: its files are not
# touched and it stays first in BootOrder, so nothing changes until you pick rEFInd (one-time test:
# `pkexec efibootmgr -n <num>`, shown at the end; make it the default with `efibootmgr -o`).
#   pkexec boot/install.sh <build dir>      (normally ~/.cache/qs-boot/out; run boot/build.sh first)
# Rollback: efibootmgr -B -b <num>; rm -rf /boot/EFI/refind; pacman -R refind.
set -e
OUT="$1"
[ "$(id -u)" = 0 ] || { echo "install.sh: run it through pkexec" >&2; exit 1; }
[ -d "$OUT/refind" ] || { echo "install.sh: no $OUT/refind (run boot/build.sh)" >&2; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
ESP=/boot
LABEL="rEFInd (M3E)"

pacman -S --needed --noconfirm refind

# the kernel command line is Limine's, so the two menus boot the same way
CMD="$(sed -n 's/^ *cmdline: *//p' $ESP/limine/limine.conf | head -n 1)"
[ -n "$CMD" ] || { echo "install.sh: no cmdline in $ESP/limine/limine.conf" >&2; exit 1; }
CMD_TEXT="$(echo "$CMD" | sed 's/ quiet//; s/ splash//; s/ loglevel=3//; s/ systemd.show_status=false//')"

D=$ESP/EFI/refind
mkdir -p "$D/themes"
cp /usr/share/refind/refind_x64.efi "$D/"
rm -rf "$D/icons"; cp -r /usr/share/refind/icons "$D/icons"      # the built-in set stays the fallback
python3 - "$HERE/refind.conf.in" "$D/refind.conf.new" "$CMD" "$CMD_TEXT" <<'PY'
import sys
src, dst, cmd, text = sys.argv[1:]
s = open(src).read().replace("@CMDLINE_TEXT@", text).replace("@CMDLINE@", cmd)
open(dst, "w").write(s)
PY
mv "$D/refind.conf.new" "$D/refind.conf"
rm -rf "$D/themes/m3e.new"; mkdir -p "$D/themes/m3e.new"
cp -r "$OUT/refind/." "$D/themes/m3e.new/"
rm -rf "$D/themes/m3e"; mv "$D/themes/m3e.new" "$D/themes/m3e"

# the firmware entry, behind the existing ones: BootOrder keeps Limine first
if efibootmgr | grep -q "$LABEL"; then
    echo "install.sh: the '$LABEL' entry exists already"
else
    DEV="$(findmnt -no SOURCE $ESP)"
    DISK="/dev/$(lsblk -no PKNAME "$DEV")"
    PART="$(cat /sys/class/block/$(basename "$DEV")/partition)"
    OLD="$(efibootmgr | sed -n 's/^BootOrder: //p')"
    efibootmgr -c -d "$DISK" -p "$PART" -L "$LABEL" -l '\EFI\refind\refind_x64.efi' >/dev/null
    NEW="$(efibootmgr | sed -n "s/^Boot\([0-9A-F]*\)\* $LABEL.*/\1/p" | head -n 1)"
    efibootmgr -o "$OLD,$NEW" >/dev/null
fi
efibootmgr
echo "install.sh: done. Test once: pkexec efibootmgr -n $(efibootmgr | sed -n "s/^Boot\([0-9A-F]*\)\* $LABEL.*/\1/p" | head -n 1) then reboot"
