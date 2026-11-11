#!/bin/sh
# Facts for Quick Look (Modules/QuickLook.qml) about one path. Prints:
#   line 1: "size mtime" (or "missing")
#   line 2: a cached thumbnail (video frame, PDF first page, audio cover) or an empty line
#   line 3: the body's kind: "text", "binary", "dir <entries>" or "none"
#   then:   the first 4 KB of text, or the first 20 folder entries (folders end in /)
# Thumbnails live in <cache>/<md5 of path + mtime>.png, so an edited file gets a new one.
# usage: quicklook.sh <path> <kind from Launcher.fileKind or "folder"> <cache dir>
f="$1"
kind="$2"
cache="$3"

if [ ! -e "$f" ]; then
    echo missing
    exit 0
fi
set -- $(stat -L -c '%s %Y' -- "$f")
mtime="$2"
echo "$1 $mtime"

thumb=""
case "$kind" in
video | pdf | audio)
    mkdir -p "$cache"
    out="$cache/$(printf '%s\n%s' "$f" "$mtime" | md5sum | cut -c1-32).png"
    if [ ! -s "$out" ]; then
        case "$kind" in
        video) ffmpegthumbnailer -s 768 -i "$f" -o "$out" >/dev/null 2>&1 ;;
        # the embedded cover, if there is one
        audio) ffmpeg -v quiet -y -i "$f" -an -frames:v 1 -vf scale=512:-2 "$out" </dev/null ;;
        pdf) pdftoppm -png -f 1 -l 1 -singlefile -scale-to 768 "$f" "${out%.png}" >/dev/null 2>&1 ;;
        esac
    fi
    [ -s "$out" ] && thumb="$out" || rm -f "$out"
    ;;
esac
echo "$thumb"

if [ -d "$f" ]; then
    echo "dir $(ls -A -- "$f" 2>/dev/null | wc -l)"
    ls -A1p --group-directories-first -- "$f" 2>/dev/null | head -n 20
    exit 0
fi
case "$kind" in
text | code)
    if [ "$(file -bL --mime-encoding -- "$f")" = binary ]; then
        echo binary
    else
        echo text
        head -c 4096 -- "$f"
    fi
    ;;
*) echo none ;;
esac
