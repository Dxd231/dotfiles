#!/bin/sh
# Builds qs-files and installs it to ~/.local/bin. Build output stays out of the dotfiles tree.
set -e
here="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
cd "$here/helper"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$HOME/.cache/qs-files/target}"
cargo build --release
mkdir -p "$HOME/.local/bin"
install -m 755 "$CARGO_TARGET_DIR/release/qs-files" "$HOME/.local/bin/qs-files"
echo "installed $HOME/.local/bin/qs-files"

# the launcher entry (the old "Files" entry, qs-files.desktop, is removed and the default folder handler moved) (a copy with this folder's run.sh filled in). It does not touch the mime cache or the
# default folder handler; to make Material Finder the default for folders:
#   update-desktop-database ~/.local/share/applications && xdg-mime default material-finder.desktop inode/directory
mkdir -p "$HOME/.local/share/applications"
sed "s|@RUN@|$here/run.sh|g" "$here/material-finder.desktop.in" > "$HOME/.local/share/applications/material-finder.desktop"
echo "installed $HOME/.local/share/applications/material-finder.desktop"
rm -f "$HOME/.local/share/applications/qs-files.desktop"
# the archive handler: opening an archive shows it in Finder and unpacks it beside it (run.sh --extract);
# made the default by: xdg-mime default material-finder-extract.desktop <the MimeType list in it>
sed "s|@RUN@|$here/run.sh|g" "$here/material-finder-extract.desktop.in" > "$HOME/.local/share/applications/material-finder-extract.desktop"
echo "installed $HOME/.local/share/applications/material-finder-extract.desktop"
# the disk image handler: opening an .iso mounts it (mountimage.sh, udisks; asks for the password) and opens it
# made the default by: xdg-mime default material-finder-mount.desktop application/x-iso9660-image application/x-cd-image application/vnd.efi.iso
sed "s|@RUN@|$here/run.sh|g" "$here/material-finder-mount.desktop.in" > "$HOME/.local/share/applications/material-finder-mount.desktop"
echo "installed $HOME/.local/share/applications/material-finder-mount.desktop"
mime="$HOME/.config/mimeapps.list"
[ -f "$mime" ] && sed -i 's/qs-files\.desktop/material-finder.desktop/g' "$mime"
command -v update-desktop-database >/dev/null && update-desktop-database "$HOME/.local/share/applications" || true

# Windows programs: qs-winrun (winrun.sh, linked so edits follow) and its desktop entry; Finder runs .exe files
# through it itself. Making it the system default (launcher, dock, browser downloads) is a separate step:
#   xdg-mime default qs-winrun.desktop application/vnd.microsoft.portable-executable application/x-ms-dos-executable application/x-msdownload application/x-msi application/x-bat
ln -sf "$here/winrun.sh" "$HOME/.local/bin/qs-winrun"
echo "linked $HOME/.local/bin/qs-winrun"
sed "s|@RUN@|$HOME/.local/bin/qs-winrun|g" "$here/qs-winrun.desktop.in" > "$HOME/.local/share/applications/qs-winrun.desktop"
echo "installed $HOME/.local/share/applications/qs-winrun.desktop"
command -v update-desktop-database >/dev/null && update-desktop-database "$HOME/.local/share/applications" || true

# FileManager1: a browser's "Show in folder" opens Files. The user-level service file wins over the system
# one (Nautilus), so it is only written when none exists or it is ours; another file is left alone.
svc="$HOME/.local/share/dbus-1/services/org.freedesktop.FileManager1.service"
if [ ! -e "$svc" ] || grep -q "fm1.py" "$svc"; then
    mkdir -p "$(dirname "$svc")"
    printf '[D-BUS Service]\nName=org.freedesktop.FileManager1\nExec=%s/fm1.py\n' "$here" > "$svc"
    echo "installed $svc"
else
    echo "kept $svc (not ours; edit its Exec to $here/fm1.py to use Files)"
fi

# File chooser portal: browsers' "Save as" / "Open file" dialogs come from Finder (files/portal.py). The portal
# definition and its D-Bus activation file are ours; the two portals configs get the backend named for the
# FileChooser interface (gtk stays as the fallback if this one is ever not installed).
pd="$HOME/.local/share/xdg-desktop-portal/portals"
mkdir -p "$pd"
printf '[portal]\nDBusName=org.freedesktop.impl.portal.desktop.material-finder\nInterfaces=org.freedesktop.impl.portal.FileChooser\nUseIn=Hyprland\n' > "$pd/material-finder.portal"
echo "installed $pd/material-finder.portal"
printf '[D-BUS Service]\nName=org.freedesktop.impl.portal.desktop.material-finder\nExec=%s/portal.py\n' "$here" > "$HOME/.local/share/dbus-1/services/org.freedesktop.impl.portal.desktop.material-finder.service"
echo "installed the portal's D-Bus service file"
for conf in "$HOME/.config/xdg-desktop-portal/portals.conf" "$HOME/.config/xdg-desktop-portal/hyprland-portals.conf"; do
    [ -f "$conf" ] || continue
    if grep -q '^org.freedesktop.impl.portal.FileChooser=' "$conf"; then
        sed -i 's/^org.freedesktop.impl.portal.FileChooser=.*/org.freedesktop.impl.portal.FileChooser=material-finder;gtk/' "$conf"
    else
        printf 'org.freedesktop.impl.portal.FileChooser=material-finder;gtk\n' >> "$conf"
    fi
    echo "FileChooser -> material-finder in $conf"
done
echo "restart the portal to pick it up: systemctl --user restart xdg-desktop-portal"
