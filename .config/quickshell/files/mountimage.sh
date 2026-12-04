#!/usr/bin/env bash
# Disk images for Finder, through udisks: setting up the loop device asks for the password (polkit
# auth_admin_keep, the shell's own agent shows it; cancelling it ends quietly), mounting doesn't:
#   mountimage.sh <image.iso>              set up a read-only loop device, mount it, print the mount point
#                                          (an image already mounted just prints where)
#   mountimage.sh --eject <mountpoint|image>  unmount it and free its loop device
# Failures go to a notification and exit 1.
set -u
note() { notify-send -a Finder -i media-optical "$1" "$2" >/dev/null 2>&1; }
# the loop device backing an image file
loop_of() { losetup -j "$1" -nO NAME 2>/dev/null | head -1; }
# devices that may hold the filesystem, best first: the loop itself, then its partitions with a disc
# filesystem, then any other with a filesystem. Hybrid ISOs (Arch's, most live images) carry a partition
# table too, and udisks won't mount a partitioned device whole, so the loop is set up without a partition
# scan and the whole image is the disc.
cands() { lsblk -nrpo NAME,FSTYPE "$1" 2>/dev/null | awk 'NR == 1 && $2 != "" { print $1 } NR > 1 && ($2 == "iso9660" || $2 == "udf") { print $1 }'
          lsblk -nrpo NAME,FSTYPE "$1" 2>/dev/null | awk 'NR > 1 && $2 != "" && $2 != "iso9660" && $2 != "udf" { print $1 }'; }
fs_of() { cands "$1" | head -1; }
mp_of() { findmnt -nfo TARGET -S "$1" 2>/dev/null; }

if [ "${1:-}" = "--eject" ]; then
    p=$(readlink -f "${2:-}")
    if [ -f "$p" ]; then
        loop=$(loop_of "$p")
        dev=$(fs_of "${loop:-/nonexistent}")
    else
        dev=$(findmnt -nfo SOURCE -M "$p" 2>/dev/null)
        loop=$(lsblk -nrpo PKNAME "$dev" 2>/dev/null | head -1)
        [ -z "$loop" ] && loop=$dev
    fi
    if [ -z "${dev:-}" ]; then
        note "Nothing to eject" "${2:-} isn't a mounted image"
        exit 1
    fi
    if [ -n "$(mp_of "$dev")" ] && ! out=$(udisksctl unmount -b "$dev" --no-user-interaction 2>&1); then
        note "Couldn't eject" "$out"
        exit 1
    fi
    case "$loop" in /dev/loop*) udisksctl loop-delete -b "$loop" --no-user-interaction >/dev/null 2>&1 ;; esac
    exit 0
fi

f=$(readlink -f "${1:-}")
if [ ! -f "$f" ]; then
    note "Couldn't open the image" "${1:-} isn't there"
    exit 1
fi
name=${f##*/}
made=0
loop=$(loop_of "$f")
if [ -z "$loop" ]; then
    if ! out=$(udisksctl loop-setup -r --no-partition-scan -f "$f" 2>&1); then
        grep -q "NotAuthorized\|Dismissed" <<<"$out" || note "Couldn't open “$name”" "$out"
        exit 1
    fi
    loop=$(grep -o '/dev/loop[0-9]*' <<<"$out" | head -1)
    made=1
    udevadm settle --timeout=5 2>/dev/null
fi
mapfile -t devs < <(cands "$loop")
if [ ${#devs[@]} -eq 0 ]; then
    note "Couldn't open “$name”" "It holds no filesystem this computer can read"
    [ $made -eq 1 ] && udisksctl loop-delete -b "$loop" --no-user-interaction >/dev/null 2>&1
    exit 1
fi
# already mounted (opened before): just say where
for dev in "${devs[@]}"; do
    mp=$(mp_of "$dev")
    [ -n "$mp" ] && { printf '%s\n' "$mp"; exit 0; }
done
# the first one udisks will mount
out=""
for dev in "${devs[@]}"; do
    if out=$(udisksctl mount -b "$dev" --no-user-interaction 2>&1); then
        mp=$(mp_of "$dev")
        printf '%s\n' "$mp"
        exit 0
    fi
done
note "Couldn't mount “$name”" "$out"
[ $made -eq 1 ] && udisksctl loop-delete -b "$loop" --no-user-interaction >/dev/null 2>&1
exit 1
