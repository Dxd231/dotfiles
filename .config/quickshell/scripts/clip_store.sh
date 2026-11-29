#!/bin/sh
# cliphist feeder for everything but pictures (Hyprland autostart: wl-paste --watch <this>; pictures have
# their own `wl-paste --type image` watcher). Files copied in a file manager (Material Finder, Nautilus) offer
# their file:// list next to the plain path: the list is kept, so the clipboard view shows them as files
# (with the picture) and copies them back as files. Everything else is stored as text, as before.
# wl-paste --watch runs this once per change with CLIPBOARD_STATE set; cliphist reads it from the environment.
# Close the watch pipe on stdin immediately: we fetch the chosen MIME type ourselves below, and leaving
# stdin open deadlocks wl-copy on any copy larger than the 64 KiB pipe buffer.
exec </dev/null
case "$CLIPBOARD_STATE" in
sensitive | clear) exec cliphist store ;;
esac
types=$(timeout 3 wl-paste --list-types 2>/dev/null) || exit 0
if printf '%s\n' "$types" | grep -qx 'text/uri-list'; then
    list=$(timeout 3 wl-paste --no-newline --type text/uri-list 2>/dev/null)
    case "$list" in
    file://*)
        printf '%s' "$list" | tr -d '\r' | cliphist store
        exit 0
        ;;
    esac
fi
printf '%s\n' "$types" | grep -q -e '^text/plain' -e '^UTF8_STRING$' -e '^STRING$' -e '^TEXT$' || exit 0
timeout 3 wl-paste --no-newline --type text 2>/dev/null | cliphist store
