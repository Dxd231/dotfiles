#!/bin/sh
# Runs a Windows program (.exe/.msi/.bat/.cmd/.lnk) from its own folder (many games look for their data there).
#   qs-winrun [--runner proton|proton:<dir>|wine|bottles] [--prefix <dir>] [--tool winecfg|winetricks] [<file>]
#   qs-winrun --list      the runners on this machine as JSON lines: {"id":…,"name":…}
# With no --runner, a program uses the runner picked for it in Finder (qs-files/winrunners.tsv: path<TAB>runner).
# proton (the default) = umu-run with the newest Proton in Steam's compatibilitytools.d, found at every run, so
# an update never leaves a dead path behind (what broke the old proton-ge.desktop). Each program folder gets its
# own prefix under /mnt/GAME_DISK/prefixes/<slug> (matching TV mode's naming; generic folders like Downloads use
# the exe name). Plain wine keeps ~/.wine.
# QS_WINRUN_DRY=1 prints the command instead of running it.
set -e
tools="$HOME/.local/share/Steam/compatibilitytools.d"
prefix_root="${QS_WINRUN_PREFIX_ROOT:-/mnt/GAME_DISK/prefixes}"

slug() {
    printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9][^a-z0-9]*/-/g; s/^-//; s/-$//'
}

is_generic_dir() {
    case "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" in
        downloads|desktop|documents|tmp|bin|programs|"program files"|"program files (x86)"|drive_c|pfx) return 0 ;;
        *) return 1 ;;
    esac
}

prefix_for() {
    if [ -n "$1" ]; then
        f="$1"
        case "$f" in
            "$prefix_root"/*/*)
                rel="${f#"$prefix_root"/}"
                printf '%s/%s' "$prefix_root" "${rel%%/*}"
                return 0
                ;;
        esac
        dir="$(dirname "$f")"
        folder="$(basename "$dir")"
        base="$(basename "$f")"
        stem="${base%.*}"
        if [ "$dir" = "$HOME" ] || [ "$dir" = "/" ] || [ -z "$folder" ] || is_generic_dir "$folder"; then
            s="$(slug "$stem")"
            key="$f"
        else
            s="$(slug "$folder")"
            key="$dir"
        fi
        if [ -z "$s" ]; then
            s="pfx-$(printf '%s' "$key" | md5sum | cut -c1-12)"
        fi
        printf '%s/%s' "$prefix_root" "$s"
    else
        printf '%s/default' "$prefix_root"
    fi
}

# Proton folders, newest first (GE before UMU builds of the same age doesn't matter: sorted by version per family)
protons() {
    [ -d "$tools" ] || return 0
    for d in "$tools"/*/; do
        [ -x "$d/proton" ] && basename "$d"
    done | sort -rV
}
newest() {
    protons | grep '^GE-Proton' | head -n1 || true
}

if [ "$1" = "--list" ]; then
    for p in $(protons); do
        note=""
        [ "$p" = "$(newest)" ] && note=',"default":true'
        printf '{"id":"proton:%s","name":"%s"%s}\n' "$p" "${p%-x86_64}" "$note"
    done
    command -v wine >/dev/null && printf '{"id":"wine","name":"Wine"}\n'
    command -v bottles >/dev/null && printf '{"id":"bottles","name":"Bottles"}\n'
    exit 0
fi

runner=""
tool=""
prefix="${QS_WINRUN_PREFIX:-}"
while [ $# -gt 0 ]; do
    case "$1" in
        --runner) runner="$2"; shift 2 ;;
        --prefix) prefix="$2"; shift 2 ;;
        --tool) tool="$2"; shift 2 ;;
        --) shift; break ;;
        *) break ;;
    esac
done
file="$1"
if [ -z "$file" ] && [ -z "$tool" ]; then
    echo "qs-winrun: no file" >&2
    exit 2
fi
if [ -n "$file" ]; then
    [ -f "$file" ] || { echo "qs-winrun: no such file: $1" >&2; exit 2; }
    file="$(readlink -f -- "$file")"
    cd "$(dirname "$file")"
fi
# the runner picked for this program, unless its Proton has since been removed
choices="${XDG_DATA_HOME:-$HOME/.local/share}/qs-files/winrunners.tsv"
if [ -z "$runner" ] && [ -n "$file" ] && [ -f "$choices" ]; then
    runner="$(f="$file" awk -F'\t' '$1 == ENVIRON["f"] { r = $2 } END { print r }' "$choices")"
    case "$runner" in proton:*) [ -x "$tools/${runner#proton:}/proton" ] || runner="" ;; esac
fi
[ -n "$runner" ] || runner=proton

run() {
    if [ -n "$QS_WINRUN_DRY" ]; then
        printf 'cwd=%s' "$PWD"
        env | grep -E '^(PROTONPATH|GAMEID|WINEPREFIX)=' | sort | tr '\n' ' ' | sed 's/^/ /'
        printf '\n'
        printf '%s\n' "$@"
        exit 0
    fi
    exec "$@"
}

case "$runner" in
    proton|proton:*)
        p="${runner#proton}"; p="${p#:}"
        [ -n "$p" ] || p="$(newest)"
        [ -n "$p" ] || p="$(protons | head -n1)"
        [ -n "$p" ] && [ -x "$tools/$p/proton" ] || { echo "qs-winrun: no Proton in $tools" >&2; exit 3; }
        command -v umu-run >/dev/null || { echo "qs-winrun: umu-run is not installed" >&2; exit 3; }
        [ -n "$prefix" ] || prefix="${WINEPREFIX:-$(prefix_for "$file")}"
        [ -n "$QS_WINRUN_DRY" ] || mkdir -p "$prefix"
        export WINEPREFIX="$prefix" PROTONPATH="$tools/$p" GAMEID="${GAMEID:-umu-default}"
        if [ -n "$tool" ]; then
            [ "$tool" = winetricks ] && run umu-run winetricks
            run umu-run winecfg
        fi
        # brand-new prefix: apply baseline winetricks verbs (default: dsoal for crisp, low-latency DirectSound)
        verbs="${QS_WINRUN_BOOTSTRAP-dsoal}"
        if [ -z "$QS_WINRUN_DRY" ] && [ -n "$verbs" ] && [ ! -f "$prefix/system.reg" ] && [ ! -f "$prefix/pfx/system.reg" ]; then
            echo "qs-winrun: bootstrapping new prefix $prefix ($verbs)" >&2
            # shellcheck disable=SC2086
            umu-run winetricks $verbs || true
        fi
        case "$file" in
            *.[eE][xX][eE]) run umu-run "$file" ;;
            # installers, scripts and shortcuts go through start, which knows each kind (msiexec, cmd, the link's target)
            *) run umu-run start.exe /unix "$file" ;;
        esac
        ;;
    wine)
        command -v wine >/dev/null || { echo "qs-winrun: wine is not installed" >&2; exit 3; }
        if [ -n "$tool" ]; then
            [ "$tool" = winetricks ] && run winetricks
            run winecfg
        fi
        run wine start /wait /unix "$file"
        ;;
    bottles)
        # Bottles asks which bottle itself
        run gtk-launch com.usebottles.bottles "$file"
        ;;
    *)
        echo "qs-winrun: unknown runner $runner" >&2
        exit 2
        ;;
esac
