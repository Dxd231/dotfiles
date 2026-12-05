//! The freedesktop trash (Trash Specification 1.0): files on the home disk go to $XDG_DATA_HOME/Trash,
//! files on other disks to $topdir/.Trash/$uid (an admin-made sticky .Trash) or else $topdir/.Trash-$uid.
//! Each trashed item gets `info/<name>.trashinfo` (made first with O_EXCL, which reserves the name) holding
//! the percent-encoded original path (absolute in the home trash, relative to $topdir in the others) and
//! the local deletion time. Moving in is always a rename, never a copy: the trash sits on the item's disk.

use std::ffi::OsStr;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::{MetadataExt, OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};

use serde_json::{json, Value};

use crate::places::unescape;

pub fn home_trash() -> PathBuf {
    let data = std::env::var("XDG_DATA_HOME").map(PathBuf::from).unwrap_or_else(|_| dirs::home_dir().unwrap_or_else(|| PathBuf::from("/")).join(".local/share"));
    data.join("Trash")
}

/// One trashed item: where it came from, where it is now, and its info file.
pub struct Trashed {
    pub from: PathBuf,
    pub file: PathBuf,
    pub info: PathBuf,
}

impl Trashed {
    pub fn json(&self) -> Value {
        json!({ "from": self.from.to_string_lossy(), "file": self.file.to_string_lossy(), "info": self.info.to_string_lossy() })
    }
}

/// Percent-encode everything outside RFC 2396's unreserved set, keeping the slashes.
pub fn encode(p: &OsStr) -> String {
    let mut s = String::new();
    for &b in p.as_bytes() {
        if b.is_ascii_alphanumeric() || b"-_.!~*'()/".contains(&b) {
            s.push(b as char);
        } else {
            s.push_str(&format!("%{b:02X}"));
        }
    }
    s
}

pub fn decode(s: &str) -> PathBuf {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'%' && i + 2 < b.len() {
            if let Some(v) = std::str::from_utf8(&b[i + 1..i + 3]).ok().and_then(|h| u8::from_str_radix(h, 16).ok()) {
                out.push(v);
                i += 3;
                continue;
            }
        }
        out.push(b[i]);
        i += 1;
    }
    PathBuf::from(OsStr::from_bytes(&out))
}

fn local_time() -> String {
    let now = unsafe { libc::time(std::ptr::null_mut()) };
    let mut tm: libc::tm = unsafe { std::mem::zeroed() };
    unsafe { libc::localtime_r(&now, &mut tm) };
    format!("{:04}-{:02}-{:02}T{:02}:{:02}:{:02}", tm.tm_year + 1900, tm.tm_mon + 1, tm.tm_mday, tm.tm_hour, tm.tm_min, tm.tm_sec)
}

/// The mount point holding `p` (the longest mount path that is a prefix of it).
fn topdir(p: &Path) -> PathBuf {
    let text = fs::read_to_string("/proc/self/mounts").unwrap_or_default();
    let mut best = PathBuf::from("/");
    for line in text.lines() {
        let Some(mp) = line.split_whitespace().nth(1) else { continue };
        let mp = PathBuf::from(unescape(mp));
        if p.starts_with(&mp) && mp.as_os_str().len() > best.as_os_str().len() {
            best = mp;
        }
    }
    best
}

fn ensure(dir: &Path) -> Result<(), String> {
    for d in [dir.join("files"), dir.join("info")] {
        if !d.is_dir() {
            fs::create_dir_all(&d).map_err(|e| e.to_string())?;
            let _ = fs::set_permissions(dir, fs::Permissions::from_mode(0o700));
        }
    }
    Ok(())
}

/// The trash for `p` and whether it is the home trash (absolute info paths) or a $topdir one (relative).
fn trash_for(p: &Path, home: &Path) -> Result<(PathBuf, Option<PathBuf>), String> {
    let dev = fs::symlink_metadata(p).map_err(|e| e.to_string())?.dev();
    ensure(home)?;
    if fs::metadata(home).map(|m| m.dev()).ok() == Some(dev) {
        return Ok((home.to_path_buf(), None));
    }
    // symlinked folders (~/Downloads -> /mnt/disk/Downloads) must resolve to the disk they live on
    let real = p.parent().and_then(|d| fs::canonicalize(d).ok()).map(|d| d.join(p.file_name().unwrap_or_default())).unwrap_or_else(|| p.to_path_buf());
    let top = topdir(&real);
    let uid = unsafe { libc::getuid() };
    // method 1: an admin-made $topdir/.Trash, sticky and not a link
    let admin = top.join(".Trash");
    if let Ok(m) = fs::symlink_metadata(&admin) {
        if m.is_dir() && m.mode() & 0o1000 != 0 {
            let mine = admin.join(uid.to_string());
            if ensure(&mine).is_ok() {
                return Ok((mine, Some(top)));
            }
        }
    }
    // method 2: $topdir/.Trash-$uid, made 0700 at once
    let own = top.join(format!(".Trash-{uid}"));
    ensure(&own).map_err(|e| format!("can't make a trash on this disk: {e}"))?;
    if fs::metadata(&own).map(|m| m.dev()).ok() != Some(dev) {
        return Err("this disk has no trash".into());
    }
    Ok((own, Some(top)))
}

/// Every trash's files/ folder the user has: the home trash first, then each mounted disk's own
/// ($topdir/.Trash/$uid, $topdir/.Trash-$uid) that exists. Only block-device mounts are looked at (a stat on
/// a network or fuse mount can hang), and only real folders of ours (the spec says not to follow links).
pub fn all_files(home: &Path) -> Vec<PathBuf> {
    all_files_in(home, &fs::read_to_string("/proc/self/mounts").unwrap_or_default())
}

fn all_files_in(home: &Path, mounts: &str) -> Vec<PathBuf> {
    let uid = unsafe { libc::getuid() };
    let mut v = vec![home.join("files")];
    for line in mounts.lines() {
        let f: Vec<&str> = line.split_whitespace().collect();
        if f.len() < 3 || !f[0].starts_with("/dev/") || matches!(f[2], "squashfs" | "swap" | "iso9660" | "udf") {
            continue;
        }
        let top = PathBuf::from(unescape(f[1]));
        for t in [top.join(".Trash").join(uid.to_string()), top.join(format!(".Trash-{uid}"))] {
            let ours = fs::symlink_metadata(&t).map(|m| m.is_dir() && m.uid() == uid).unwrap_or(false);
            let files = t.join("files");
            if ours && fs::symlink_metadata(&files).map(|m| m.is_dir()).unwrap_or(false) && !v.contains(&files) {
                v.push(files);
            }
        }
    }
    v
}

/// Move `p` to its trash. `home` is the home trash (tests point it at a fixture).
pub fn trash(p: &Path, home: &Path) -> Result<Trashed, String> {
    let p = if p.is_absolute() { p.to_path_buf() } else { return Err("not an absolute path".into()) };
    let name = p.file_name().ok_or("can't trash this")?.to_os_string();
    if p.starts_with(home) {
        return Err("already in the Trash".into());
    }
    let (dir, top) = trash_for(&p, home)?;
    let shown = match &top {
        Some(t) => {
            let real = p.parent().and_then(|d| fs::canonicalize(d).ok()).map(|d| d.join(&name)).unwrap_or_else(|| p.clone());
            real.strip_prefix(t).map(Path::to_path_buf).unwrap_or(real.clone())
        }
        None => p.clone(),
    };
    let body = format!("[Trash Info]\nPath={}\nDeletionDate={}\n", encode(shown.as_os_str()), local_time());
    // reserve a free name: "name", "name.2", ... (the info file's O_EXCL create is the lock)
    for n in 1..10000 {
        let mut base = name.clone();
        if n > 1 {
            base.push(format!(".{n}"));
        }
        let mut info_name = base.clone();
        info_name.push(".trashinfo");
        let info = dir.join("info").join(&info_name);
        let file = dir.join("files").join(&base);
        match OpenOptions::new().write(true).create_new(true).mode(0o600).open(&info) {
            Ok(mut f) => {
                if fs::symlink_metadata(&file).is_ok() {
                    // a stray file without its info: leave both, try the next name
                    drop(f);
                    let _ = fs::remove_file(&info);
                    continue;
                }
                f.write_all(body.as_bytes()).map_err(|e| e.to_string())?;
                drop(f);
                if let Err(e) = fs::rename(&p, &file) {
                    let _ = fs::remove_file(&info);
                    return Err(e.to_string());
                }
                crate::tags::moved(&p, &file);
                return Ok(Trashed { from: p, file, info });
            }
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => continue,
            Err(e) => return Err(e.to_string()),
        }
    }
    Err("the trash has too many items with this name".into())
}

/// The info file for an item in a trash's files/ folder, if it is one.
pub fn info_of(file: &Path) -> Option<PathBuf> {
    let files = file.parent()?;
    if files.file_name()? != "files" {
        return None;
    }
    let mut n = file.file_name()?.to_os_string();
    n.push(".trashinfo");
    let info = files.parent()?.join("info").join(n);
    info.is_file().then_some(info)
}

/// Where an item in the trash came from, from its info file.
pub fn origin(file: &Path, info: &Path) -> Result<PathBuf, String> {
    let text = fs::read_to_string(info).map_err(|e| e.to_string())?;
    let raw = text.lines().find_map(|l| l.strip_prefix("Path=")).ok_or("the trash info has no path")?;
    let p = decode(raw.trim_end());
    if p.is_absolute() {
        return Ok(p);
    }
    // relative: to the $topdir that holds this trash (…/.Trash-uid or …/.Trash/uid)
    let trash = file.parent().and_then(Path::parent).ok_or("bad trash")?;
    let top = if trash.parent().and_then(Path::file_name) == Some(OsStr::new(".Trash")) { trash.parent().and_then(Path::parent) } else { trash.parent() };
    Ok(top.ok_or("bad trash")?.join(p))
}

/// A free name next to `p`: "name 2.ext", "name 3.ext", ... (`style` "copy": "name copy.ext", "name copy 2.ext").
pub fn free_name(p: &Path, style: &str) -> PathBuf {
    if style != "copy" && fs::symlink_metadata(p).is_err() {
        return p.to_path_buf();
    }
    let parent = p.parent().unwrap_or(Path::new("/"));
    let name = p.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
    let is_dir = fs::symlink_metadata(p).map(|m| m.is_dir()).unwrap_or(false);
    // the extension stays at the end ("a.tar.gz" → "a 2.tar.gz"); folders and dotfiles have none
    let cut = if is_dir { None } else { name.char_indices().skip(1).find(|&(_, c)| c == '.').map(|(i, _)| i) };
    let (stem, ext) = match cut {
        Some(i) => (&name[..i], &name[i..]),
        None => (name.as_str(), ""),
    };
    // a name already ending in " 2" counts on from there
    let (stem, mut n) = match stem.rsplit_once(' ') {
        Some((s, d)) if style != "copy" && d.parse::<u32>().map(|v| v >= 2).unwrap_or(false) => (s, d.parse::<u32>().unwrap()),
        _ => (stem, 1),
    };
    loop {
        n += 1;
        let cand = match style {
            "copy" if n == 2 => format!("{stem} copy{ext}"),
            "copy" => format!("{stem} copy {}{ext}", n - 1),
            _ => format!("{stem} {n}{ext}"),
        };
        let c = parent.join(cand);
        if fs::symlink_metadata(&c).is_err() {
            return c;
        }
    }
}

/// Put a trashed item back where it came from (or `to`). An item now in its place is never replaced: the
/// restored one takes a free name beside it.
pub fn restore(file: &Path, info: Option<&Path>, to: Option<&Path>) -> Result<PathBuf, String> {
    let info = match info {
        Some(i) => i.to_path_buf(),
        None => info_of(file).ok_or("this isn't in the Trash")?,
    };
    let to = match to {
        Some(t) => t.to_path_buf(),
        None => origin(file, &info)?,
    };
    if let Some(parent) = to.parent() {
        fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let to = free_name(&to, "number");
    fs::rename(file, &to).map_err(|e| e.to_string())?;
    let _ = fs::remove_file(&info);
    crate::tags::moved(file, &to);
    Ok(to)
}

/// Gone for good (no trash). An item in a trash takes its info file with it.
pub fn delete(p: &Path) -> Result<(), String> {
    let info = info_of(p);
    crate::tags::forget(p);
    let m = fs::symlink_metadata(p).map_err(|e| e.to_string())?;
    if m.is_dir() {
        fs::remove_dir_all(p).map_err(|e| e.to_string())?;
    } else {
        fs::remove_file(p).map_err(|e| e.to_string())?;
    }
    if let Some(i) = info {
        let _ = fs::remove_file(i);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fixture(tag: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("qsf-{tag}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        d
    }

    #[test]
    fn all_trashes() {
        let d = fixture("all");
        let home = d.join("home/Trash");
        let uid = unsafe { libc::getuid() };
        // a disk with its own trash, one with an admin .Trash/<uid>, one with none, one that is a fuse mount
        fs::create_dir_all(d.join(format!("a/.Trash-{uid}/files"))).unwrap();
        fs::create_dir_all(d.join(format!("b/.Trash/{uid}/files"))).unwrap();
        fs::create_dir_all(d.join("c")).unwrap();
        fs::create_dir_all(d.join(format!("f/.Trash-{uid}/files"))).unwrap();
        let m = |dir: &str, dev: &str| format!("{dev} {} ext4 rw 0 0\n", d.join(dir).to_string_lossy().replace(' ', "\\040"));
        let text = m("a", "/dev/sda1") + &m("b", "/dev/sdb1") + &m("c", "/dev/sdc1") + &m("f", "fuse") + &m("a", "/dev/sda1");
        let v = all_files_in(&home, &text);
        assert_eq!(v, vec![home.join("files"), d.join(format!("a/.Trash-{uid}/files")), d.join(format!("b/.Trash/{uid}/files"))]);
    }

    #[test]
    fn encode_round_trip() {
        let p = Path::new("/home/me/a b/ü%.txt");
        assert_eq!(encode(p.as_os_str()), "/home/me/a%20b/%C3%BC%25.txt");
        assert_eq!(decode(&encode(p.as_os_str())), p);
    }

    #[test]
    fn trash_and_restore() {
        let d = fixture("trash");
        let home = d.join("Trash");
        fs::write(d.join("a.txt"), "1").unwrap();
        let t = trash(&d.join("a.txt"), &home).unwrap();
        assert!(!d.join("a.txt").exists());
        assert_eq!(t.file, home.join("files/a.txt"));
        let info = fs::read_to_string(&t.info).unwrap();
        assert!(info.starts_with("[Trash Info]\nPath=/"));
        assert!(info.contains("DeletionDate="));
        // a second "a.txt" gets the next free trash name
        fs::write(d.join("a.txt"), "2").unwrap();
        let t2 = trash(&d.join("a.txt"), &home).unwrap();
        assert_eq!(t2.file, home.join("files/a.txt.2"));
        // origin from the info file, restore without overwriting
        assert_eq!(origin(&t.file, &t.info).unwrap(), d.join("a.txt"));
        assert_eq!(restore(&t.file, None, None).unwrap(), d.join("a.txt"));
        assert_eq!(restore(&t2.file, Some(&t2.info), None).unwrap(), d.join("a 2.txt"));
        assert_eq!(fs::read_to_string(d.join("a.txt")).unwrap(), "1");
        assert_eq!(fs::read_to_string(d.join("a 2.txt")).unwrap(), "2");
        assert!(!t.info.exists() && !t2.info.exists());
        // delete from the trash takes the info file too
        let t3 = trash(&d.join("a 2.txt"), &home).unwrap();
        delete(&t3.file).unwrap();
        assert!(!t3.file.exists() && !t3.info.exists());
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn free_names() {
        let d = fixture("names");
        fs::write(d.join("a.tar.gz"), "").unwrap();
        fs::write(d.join("b 2.txt"), "").unwrap();
        fs::create_dir(d.join("dir.v1")).unwrap();
        assert_eq!(free_name(&d.join("new.txt"), "number"), d.join("new.txt"));
        assert_eq!(free_name(&d.join("a.tar.gz"), "number"), d.join("a 2.tar.gz"));
        assert_eq!(free_name(&d.join("b 2.txt"), "number"), d.join("b 3.txt"));
        assert_eq!(free_name(&d.join("dir.v1"), "number"), d.join("dir.v1 2"));
        assert_eq!(free_name(&d.join("a.tar.gz"), "copy"), d.join("a copy.tar.gz"));
        fs::write(d.join("a copy.tar.gz"), "").unwrap();
        assert_eq!(free_name(&d.join("a.tar.gz"), "copy"), d.join("a copy 2.tar.gz"));
        fs::remove_dir_all(&d).unwrap();
    }
}
