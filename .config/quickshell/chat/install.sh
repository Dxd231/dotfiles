#!/bin/sh
# Install the Roleplay Chat .desktop launcher entry into ~/.local/share/applications.
set -eu
dir="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
mkdir -p "$apps"
sed "s|@RUN@|$dir/run.sh|g" "$dir/qs-chat.desktop.in" > "$apps/qs-chat.desktop"
echo "installed $apps/qs-chat.desktop"
