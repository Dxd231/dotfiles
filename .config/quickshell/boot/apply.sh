#!/bin/sh
# Root side of the boot screen, run through pkexec: installs what boot/build.sh made.
#   pkexec boot/apply.sh <build dir>      (the build dir, normally ~/.cache/qs-boot/out)
# Plymouth: copies the theme to /usr/share/plymouth/themes/m3e, makes it the default, rebuilds the initramfs.
# rEFInd: copies the menu theme to /boot/EFI/refind/themes/m3e, only when rEFInd is installed (boot/install.sh).
# Rollback: plymouth-set-default-theme -R MikuPlymouth (the old theme stays installed).
set -e
OUT="$1"
[ "$(id -u)" = 0 ] || { echo "apply.sh: run it through pkexec" >&2; exit 1; }
[ -n "$OUT" ] && [ -f "$OUT/plymouth/m3e.script" ] && [ -f "$OUT/plymouth/m3e.plymouth" ] \
    || { echo "apply.sh: no built theme in '$OUT' (run boot/build.sh)" >&2; exit 1; }

THEME=/usr/share/plymouth/themes/m3e
rm -rf "$THEME.new"
mkdir -p "$THEME.new"
# plain files only, owned by root, whatever the build dir holds besides
find "$OUT/plymouth" -maxdepth 1 -type f \( -name '*.png' -o -name 'm3e.script' -o -name 'm3e.plymouth' \) \
    -exec install -m 644 -o root -g root {} "$THEME.new/" \;
rm -rf "$THEME"; mv "$THEME.new" "$THEME"

plymouth-set-default-theme m3e
mkinitcpio -P

if [ -d /boot/EFI/refind ] && [ -d "$OUT/refind" ]; then
    rm -rf /boot/EFI/refind/themes/m3e.new
    mkdir -p /boot/EFI/refind/themes/m3e.new
    cp -r "$OUT/refind/." /boot/EFI/refind/themes/m3e.new/
    rm -rf /boot/EFI/refind/themes/m3e; mv /boot/EFI/refind/themes/m3e.new /boot/EFI/refind/themes/m3e
fi
# the new splash shows from the next boot: raise the shell's restart reminder (as the pacman hook does)
echo "boot splash" >> /run/quickshell-reboot-required
chmod 644 /run/quickshell-reboot-required
if [ -n "$PKEXEC_UID" ]; then
    runuser -u "$(id -nu "$PKEXEC_UID")" -- env XDG_RUNTIME_DIR="/run/user/$PKEXEC_UID" \
        qs ipc call power refresh >/dev/null 2>&1 || true
fi
echo "apply.sh: done"
