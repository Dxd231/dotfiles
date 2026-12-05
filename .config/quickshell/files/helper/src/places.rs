//! The sidebar's places: the XDG folders, the manga roots, the trash and the mounted disks.

use std::env;
use std::fs;
use std::path::{Path, PathBuf};

use serde_json::{json, Value};

use crate::list::space;

fn home() -> PathBuf {
    dirs::home_dir().unwrap_or_else(|| PathBuf::from("/"))
}

fn state_dir() -> PathBuf {
    env::var("XDG_STATE_HOME").map(PathBuf::from).unwrap_or_else(|_| home().join(".local/state"))
}

/// The manga reader's library roots (reader/src/config.rs reads the same file).
fn manga_roots() -> Vec<PathBuf> {
    if let Ok(r) = env::var("QS_MANGA_ROOTS") {
        return r.split(':').filter(|s| !s.is_empty()).map(PathBuf::from).collect();
    }
    let file: Option<Value> = fs::read_to_string(state_dir().join("quickshell/manga/config.json")).ok().and_then(|t| serde_json::from_str(&t).ok());
    match file.as_ref().and_then(|v| v.get("roots")).and_then(Value::as_array) {
        Some(a) => a.iter().filter_map(Value::as_str).map(PathBuf::from).collect(),
        None => vec![PathBuf::from("/mnt/GAME_DISK/Manga")],
    }
}

fn place(name: &str, path: &Path, icon: &str) -> Value {
    json!({ "name": name, "path": path.to_string_lossy(), "icon": icon })
}

/// /proc/self/mounts escapes spaces and friends as \040 etc.
pub fn unescape(s: &str) -> String {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'\\' && i + 3 < b.len() && b[i + 1..i + 4].iter().all(|c| (b'0'..=b'7').contains(c)) {
            out.push((b[i + 1] - b'0') * 64 + (b[i + 2] - b'0') * 8 + (b[i + 3] - b'0'));
            i += 4;
        } else {
            out.push(b[i]);
            i += 1;
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// Disks worth showing: real block devices, not boot partitions or the home partition again. Disc images are
/// left out (live media, snaps) unless the user mounted one from a loop device under /run/media
/// (mountimage.sh): those come with their filesystem, iso9660 or udf, so the sidebar can offer Eject.
pub fn mounts(text: &str, home: &Path) -> Vec<(String, String)> {
    let mut v: Vec<(String, String)> = Vec::new();
    for line in text.lines() {
        let f: Vec<&str> = line.split_whitespace().collect();
        if f.len() < 3 || !f[0].starts_with("/dev/") || matches!(f[2], "squashfs" | "swap") {
            continue;
        }
        let mp = unescape(f[1]);
        if matches!(f[2], "iso9660" | "udf") && !(f[0].starts_with("/dev/loop") && mp.starts_with("/run/media/")) {
            continue;
        }
        if mp.starts_with("/boot") || mp == "/efi" || mp.starts_with("/var/") || mp.starts_with("/snap") || home.starts_with(&mp) && mp != "/" {
            continue;
        }
        if !v.iter().any(|(m, _)| *m == mp) {
            v.push((mp, f[2].to_string()));
        }
    }
    v
}

pub fn places() -> Value {
    let h = home();
    let mut fav = vec![place("Home", &h, "home")];
    for (name, dir, icon) in [
        ("Desktop", dirs::desktop_dir(), "desktop_windows"),
        ("Documents", dirs::document_dir(), "description"),
        ("Downloads", dirs::download_dir(), "download"),
        ("Pictures", dirs::picture_dir(), "image"),
        ("Videos", dirs::video_dir(), "movie"),
        ("Music", dirs::audio_dir(), "music_note"),
    ] {
        if let Some(d) = dir.filter(|d| d.is_dir() && *d != h) {
            fav.push(place(name, &d, icon));
        }
    }
    for r in manga_roots().into_iter().filter(|r| r.is_dir()) {
        let n = r.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_else(|| "Manga".into());
        fav.push(place(&n, &r, "menu_book"));
    }
    let text = fs::read_to_string("/proc/self/mounts").unwrap_or_default();
    let disks: Vec<Value> = mounts(&text, &h)
        .into_iter()
        .map(|(mp, fstype)| {
            let p = PathBuf::from(&mp);
            let name = if mp == "/" { "Computer".to_string() } else { p.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or(mp.clone()) };
            let (free, total) = space(&p).unwrap_or((0, 0));
            let image = matches!(fstype.as_str(), "iso9660" | "udf");
            let icon = if mp == "/" { "computer" } else if image { "album" } else { "hard_drive" };
            json!({ "name": name, "path": mp, "icon": icon, "fs": fstype, "free": free, "total": total, "image": image })
        })
        .collect();
    let data = env::var("XDG_DATA_HOME").map(PathBuf::from).unwrap_or_else(|_| h.join(".local/share"));
    // which folders get the media layouts on their own (Pictures, Videos, Music, the manga roots)
    let dir = |d: Option<PathBuf>| d.map(|d| d.to_string_lossy().into_owned());
    let media = json!({ "pictures": dir(dirs::picture_dir()), "videos": dir(dirs::video_dir()), "music": dir(dirs::audio_dir()),
                        "manga": manga_roots().iter().map(|r| r.to_string_lossy().into_owned()).collect::<Vec<_>>() });
    json!({ "home": h.to_string_lossy(), "favorites": fav, "pins": crate::bookmarks::read(), "media": media, "disks": disks, "trash": data.join("Trash/files").to_string_lossy(),
           "trashes": crate::trash::all_files(&data.join("Trash")).iter().map(|d| d.to_string_lossy().into_owned()).collect::<Vec<_>>() })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mount_filter() {
        let t = "/dev/nvme0n1p2 / ext4 rw 0 0\nproc /proc proc rw 0 0\n/dev/nvme0n1p1 /boot vfat rw 0 0\n\
                 /dev/nvme0n1p3 /home ext4 rw 0 0\n/dev/sda1 /mnt/GAME\\040DISK ext4 rw 0 0\n/dev/loop0 /snap/x squashfs ro 0 0\n";
        let m = mounts(t, Path::new("/home/me"));
        let mp: Vec<&str> = m.iter().map(|(a, _)| a.as_str()).collect();
        assert_eq!(mp, ["/", "/mnt/GAME DISK"]);
        // a mounted image under /run/media shows; live media elsewhere doesn't
        let t = "/dev/loop3 /run/media/me/My\\040Disc iso9660 ro 0 0\n/dev/sr0 /run/archiso/bootmnt iso9660 ro 0 0\n/dev/loop4 /run/media/me/BD udf ro 0 0\n";
        let m = mounts(t, Path::new("/home/me"));
        assert_eq!(m, [("/run/media/me/My Disc".to_string(), "iso9660".to_string()), ("/run/media/me/BD".to_string(), "udf".to_string())]);
    }
}
