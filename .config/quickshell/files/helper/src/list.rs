//! Folder listings: one stat per entry, sorted here (natural order) so QML only shows them.

use std::cmp::Ordering;
use std::fs;
use std::path::Path;
use std::time::UNIX_EPOCH;

use serde_json::{json, Value};

use crate::kind;

pub struct Entry {
    pub name: String,
    pub path: String,
    pub size: u64,
    pub mtime: i64,
    pub dir: bool,
    pub link: bool,
    pub hidden: bool,
    pub kind: &'static str,
    pub tags: Vec<String>,
}

impl Entry {
    pub fn json(&self) -> Value {
        let mut v = json!({ "name": self.name, "path": self.path, "size": self.size, "mtime": self.mtime,
                "dir": self.dir, "link": self.link, "hidden": self.hidden, "kind": self.kind });
        // most files have none: the key is left out then
        if !self.tags.is_empty() {
            v["tags"] = json!(self.tags);
        }
        v
    }
}

pub fn entry(path: &Path) -> Option<Entry> {
    let name = path.file_name()?.to_string_lossy().into_owned();
    let lmeta = fs::symlink_metadata(path).ok()?;
    let link = lmeta.file_type().is_symlink();
    // a link shows what it points at; a broken one stays a plain "link"
    let meta = if link { fs::metadata(path).ok() } else { Some(lmeta) };
    let (dir, size, mtime, regular) = match &meta {
        Some(m) => (
            m.is_dir(),
            if m.is_dir() { 0 } else { m.len() },
            m.modified().ok().and_then(|t| t.duration_since(UNIX_EPOCH).ok()).map(|d| d.as_secs() as i64).unwrap_or(0),
            m.is_file(),
        ),
        None => (false, 0, 0, false),
    };
    let kind = if dir {
        "folder"
    } else if meta.is_none() {
        "link"
    } else {
        match path.extension().and_then(|e| e.to_str()).and_then(kind::of_ext) {
            Some(k) => k,
            None if regular && path.extension().is_none() => kind::sniff(path),
            None => "file",
        }
    };
    let tags = if meta.is_some() { crate::tags::read(path) } else { vec![] };
    Some(Entry { hidden: name.starts_with('.'), name, path: path.to_string_lossy().into_owned(), size, mtime, dir, link, kind, tags })
}

#[derive(Clone, Copy, PartialEq)]
pub enum Key {
    Name,
    Size,
    Mtime,
    Kind,
}

impl Key {
    pub fn parse(s: &str) -> Key {
        match s {
            "size" => Key::Size,
            "mtime" | "modified" => Key::Mtime,
            "kind" => Key::Kind,
            _ => Key::Name,
        }
    }
}

pub fn sort(v: &mut [Entry], key: Key, desc: bool, folders_first: bool) {
    v.sort_by(|a, b| {
        if folders_first && a.dir != b.dir {
            return if a.dir { Ordering::Less } else { Ordering::Greater };
        }
        let name = || natord::compare_ignore_case(&a.name, &b.name).then_with(|| a.name.cmp(&b.name));
        let o = match key {
            Key::Name => name(),
            Key::Size => a.size.cmp(&b.size).then_with(name),
            Key::Mtime => a.mtime.cmp(&b.mtime).then_with(name),
            Key::Kind => a.kind.cmp(b.kind).then_with(name),
        };
        if desc { o.reverse() } else { o }
    });
}

pub fn list(dir: &Path, hidden: bool, key: Key, desc: bool, folders_first: bool) -> Result<Vec<Entry>, String> {
    let rd = fs::read_dir(dir).map_err(|e| e.to_string())?;
    let mut v: Vec<Entry> = rd
        .filter_map(|d| d.ok())
        .filter(|d| hidden || !d.file_name().to_string_lossy().starts_with('.'))
        .filter_map(|d| entry(&d.path()))
        .collect();
    sort(&mut v, key, desc, folders_first);
    Ok(v)
}

/// (free, total) bytes of the filesystem holding `p`
pub fn space(p: &Path) -> Option<(u64, u64)> {
    use std::os::unix::ffi::OsStrExt;
    let c = std::ffi::CString::new(p.as_os_str().as_bytes()).ok()?;
    let mut s: libc::statvfs = unsafe { std::mem::zeroed() };
    if unsafe { libc::statvfs(c.as_ptr(), &mut s) } != 0 {
        return None;
    }
    let f = s.f_frsize as u64;
    Some((s.f_bavail as u64 * f, s.f_blocks as u64 * f))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fixture(tag: &str) -> std::path::PathBuf {
        let d = std::env::temp_dir().join(format!("qsf-list-{tag}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(d.join("sub")).unwrap();
        fs::create_dir_all(d.join("Alpha")).unwrap();
        for (n, s) in [("file10.txt", 3), ("file2.txt", 30), ("File1.txt", 1), (".hidden", 0), ("song.flac", 9)] {
            fs::write(d.join(n), vec![b'x'; s]).unwrap();
        }
        std::os::unix::fs::symlink(d.join("nowhere"), d.join("broken")).unwrap();
        std::os::unix::fs::symlink(d.join("sub"), d.join("tosub")).unwrap();
        d
    }

    fn names(v: &[Entry]) -> Vec<&str> {
        v.iter().map(|e| e.name.as_str()).collect()
    }

    #[test]
    fn natural_folders_first() {
        let d = fixture("nat");
        let v = list(&d, false, Key::Name, false, true).unwrap();
        assert_eq!(names(&v), ["Alpha", "sub", "tosub", "broken", "File1.txt", "file2.txt", "file10.txt", "song.flac"]);
        let tosub = v.iter().find(|e| e.name == "tosub").unwrap();
        assert!(tosub.dir && tosub.link);
        let broken = v.iter().find(|e| e.name == "broken").unwrap();
        assert!(!broken.dir && broken.link && broken.kind == "link");
        assert_eq!(v.iter().find(|e| e.name == "song.flac").unwrap().kind, "audio");
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn hidden_size_desc() {
        let d = fixture("size");
        let v = list(&d, true, Key::Size, true, false).unwrap();
        assert!(v.iter().any(|e| e.name == ".hidden" && e.hidden));
        assert_eq!(v[0].name, "file2.txt");
        assert!(space(&d).unwrap().1 > 0);
        assert!(list(&d.join("missing"), false, Key::Name, false, true).is_err());
        fs::remove_dir_all(&d).unwrap();
    }
}
