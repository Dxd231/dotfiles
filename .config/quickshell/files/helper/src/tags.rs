//! Tags (Finder-style) on files: the `user.xdg.tags` extended attribute, one comma-joined list, as Dolphin,
//! Baloo and KFileMetaData read and write it (usermetadata.cpp: `tags.join(',')`, split on ',' skipping empty
//! parts, no escaping; an empty list removes the attribute). So a tag name never holds a comma.
//!
//! "All files with this tag" comes from an index, not a search: the paths Files tagged itself plus one walk of
//! $HOME and the folders its top-level links point to (no dot folders, one disk per walk, deeper links not
//! followed) each time the helper starts, kept in
//! `<state>/files-tags.json`. Renames, moves, copies and the trash keep it in step (`moved`, `copied`); every
//! read checks the file again, so a stale line only costs a lookup. The tag colours and names are Files' prefs
//! (QML); this file only knows names.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::ffi::CString;
use std::fs;
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use serde_json::{json, Value};

use crate::proto::Out;

const KEY: &[u8] = b"user.xdg.tags\0";

fn cpath(p: &Path) -> Option<CString> {
    CString::new(p.as_os_str().as_bytes()).ok()
}

/// The tags on `p` (links followed, as Dolphin does). None: the disk can't hold them or `p` is unreadable.
pub fn read(p: &Path) -> Vec<String> {
    let Some(c) = cpath(p) else { return vec![] };
    let mut buf = vec![0u8; 256];
    loop {
        let n = unsafe { libc::getxattr(c.as_ptr(), KEY.as_ptr() as *const libc::c_char, buf.as_mut_ptr() as *mut libc::c_void, buf.len()) };
        if n >= 0 {
            buf.truncate(n as usize);
            return parse(&String::from_utf8_lossy(&buf));
        }
        // ERANGE: a long list; ask how long and try again
        if std::io::Error::last_os_error().raw_os_error() == Some(libc::ERANGE) && buf.len() < 65536 {
            let need = unsafe { libc::getxattr(c.as_ptr(), KEY.as_ptr() as *const libc::c_char, std::ptr::null_mut(), 0) };
            if need <= 0 {
                return vec![];
            }
            buf = vec![0u8; need as usize];
            continue;
        }
        return vec![];
    }
}

pub fn parse(s: &str) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    for t in s.split(',').map(str::trim).filter(|t| !t.is_empty()) {
        if !out.iter().any(|x| x == t) {
            out.push(t.to_string());
        }
    }
    out
}

/// A name a tag can have: trimmed, no comma (the list separator), not empty, not huge.
pub fn clean(name: &str) -> Option<String> {
    let t = name.trim().replace(['\n', '\r', '\0'], " ");
    if t.is_empty() || t.contains(',') || t.chars().count() > 64 {
        None
    } else {
        Some(t)
    }
}

/// Write `tags` on `p` (empty: the attribute goes). FAT/exFAT and some network disks can't hold them.
pub fn write(p: &Path, tags: &[String]) -> Result<(), String> {
    let c = cpath(p).ok_or("bad path")?;
    let r = if tags.is_empty() {
        let r = unsafe { libc::removexattr(c.as_ptr(), KEY.as_ptr() as *const libc::c_char) };
        if r != 0 && std::io::Error::last_os_error().raw_os_error() == Some(libc::ENODATA) {
            0
        } else {
            r
        }
    } else {
        let v = tags.join(",");
        unsafe { libc::setxattr(c.as_ptr(), KEY.as_ptr() as *const libc::c_char, v.as_ptr() as *const libc::c_void, v.len(), 0) }
    };
    if r == 0 {
        return Ok(());
    }
    let e = std::io::Error::last_os_error();
    Err(match e.raw_os_error() {
        Some(libc::ENOTSUP) => "this disk can't hold tags".into(),
        Some(libc::EACCES) | Some(libc::EPERM) => "no permission to tag it".into(),
        _ => e.to_string(),
    })
}

/// Copy every `user.*` attribute (tags, comments, ratings, the "where from" of a download) from one path to
/// another. Quietly does nothing where the target disk can't hold them.
pub fn copy_xattrs(from: &Path, to: &Path) {
    let (Some(f), Some(t)) = (cpath(from), cpath(to)) else { return };
    let n = unsafe { libc::llistxattr(f.as_ptr(), std::ptr::null_mut(), 0) };
    if n <= 0 {
        return;
    }
    let mut names = vec![0u8; n as usize];
    let n = unsafe { libc::llistxattr(f.as_ptr(), names.as_mut_ptr() as *mut libc::c_char, names.len()) };
    if n <= 0 {
        return;
    }
    names.truncate(n as usize);
    for name in names.split(|b| *b == 0).filter(|s| s.starts_with(b"user.")) {
        let Ok(cn) = CString::new(name) else { continue };
        let len = unsafe { libc::lgetxattr(f.as_ptr(), cn.as_ptr(), std::ptr::null_mut(), 0) };
        if len < 0 {
            continue;
        }
        let mut v = vec![0u8; len as usize];
        let len = unsafe { libc::lgetxattr(f.as_ptr(), cn.as_ptr(), v.as_mut_ptr() as *mut libc::c_void, v.len()) };
        if len < 0 {
            continue;
        }
        let r = unsafe { libc::lsetxattr(t.as_ptr(), cn.as_ptr(), v.as_ptr() as *const libc::c_void, len as usize, 0) };
        if r != 0 && std::io::Error::last_os_error().raw_os_error() == Some(libc::ENOTSUP) {
            return;
        }
    }
}

// ---- the index

struct Index {
    file: PathBuf,
    files: HashMap<String, Vec<String>>,
}

static INDEX: Mutex<Option<Index>> = Mutex::new(None);

impl Index {
    fn save(&self) {
        // the Vault's files keep their tags (in their xattrs) but never go into the index on disk
        let files: BTreeMap<&String, &Vec<String>> = self.files.iter().filter(|(p, _)| !crate::vault::inside_str(p)).collect();
        let tmp = self.file.with_extension("json.tmp");
        if fs::write(&tmp, serde_json::to_vec(&json!({ "version": 1, "files": files })).unwrap_or_default()).is_ok() {
            let _ = fs::rename(&tmp, &self.file);
        }
    }
    fn counts(&self) -> BTreeMap<String, usize> {
        let mut c = BTreeMap::new();
        for (p, ts) in &self.files {
            if in_trash(p) {
                continue;
            }
            for t in ts {
                *c.entry(t.clone()).or_insert(0) += 1;
            }
        }
        c
    }
    fn put(&mut self, p: &str, tags: &[String]) -> bool {
        if tags.is_empty() {
            self.files.remove(p).is_some()
        } else if self.files.get(p).map(|v| v.as_slice()) != Some(tags) {
            self.files.insert(p.to_string(), tags.to_vec());
            true
        } else {
            false
        }
    }
}

/// Things in a trash can keep their tags (a restore brings them back) but aren't shown or counted.
fn in_trash(p: &str) -> bool {
    static HOME: std::sync::OnceLock<String> = std::sync::OnceLock::new();
    let home = HOME.get_or_init(|| format!("{}/", crate::trash::home_trash().to_string_lossy()));
    p.starts_with(home.as_str()) || p.contains("/.Trash/") || p.contains("/.Trash-")
}

fn with<R>(f: impl FnOnce(&mut Index) -> R) -> Option<R> {
    let mut g = INDEX.lock().ok()?;
    g.as_mut().map(f)
}

pub fn counts() -> Value {
    json!(with(|i| i.counts()).unwrap_or_default())
}

/// Load the index from `state` (once) and walk $HOME on a background thread; a `tags` event follows when the
/// walk changed anything. Answers the counts as they are now.
pub fn init(state: &Path, home: &Path, out: Out) -> Value {
    let mut fresh = false;
    if let Ok(mut g) = INDEX.lock() {
        if g.is_none() {
            let file = state.join("files-tags.json");
            let files = fs::read(&file)
                .ok()
                .and_then(|b| serde_json::from_slice::<Value>(&b).ok())
                .and_then(|v| v.get("files").cloned())
                .and_then(|v| serde_json::from_value::<HashMap<String, Vec<String>>>(v).ok())
                .unwrap_or_default();
            *g = Some(Index { file, files });
            fresh = true;
        }
    }
    if fresh {
        let home = home.to_path_buf();
        std::thread::spawn(move || {
            // a background chore: the lowest CPU priority for this thread only
            unsafe { libc::setpriority(libc::PRIO_PROCESS, libc::gettid() as libc::id_t, 19) };
            let found = scan(&home);
            if merge_scan(found) {
                out.send(json!({ "event": "tags" }));
            }
        });
    }
    counts()
}

/// Every tagged thing under `root` and under the folders its top-level links point to (~/Documents on another
/// disk), named by the link path as Files shows it: no dot names, one disk per walk, deeper links not followed,
/// a folder reached twice walked once.
pub fn scan(root: &Path) -> HashMap<String, Vec<String>> {
    let real_root = fs::canonicalize(root).ok();
    let mut links: Vec<(PathBuf, PathBuf)> = fs::read_dir(root)
        .into_iter()
        .flatten()
        .flatten()
        .filter(|e| e.file_name().as_bytes().first() != Some(&b'.') && e.file_type().map(|t| t.is_symlink()).unwrap_or(false))
        .filter_map(|e| {
            let real = fs::canonicalize(e.path()).ok()?;
            // a link into $HOME is walked there already; one above it (/) would walk the world
            let near = real_root.as_ref().is_some_and(|r| real.starts_with(r) || r.starts_with(&real));
            (real.is_dir() && !near).then(|| (e.path(), real))
        })
        .collect();
    // the most specific target first, so ~/Documents names its files rather than ~/GAME_DISK/Documents
    links.sort_by_key(|(_, real)| std::cmp::Reverse(real.components().count()));
    let mut seen = HashSet::new();
    let mut found = HashMap::new();
    walk(root, &mut seen, &mut found);
    for (link, _) in &links {
        walk(link, &mut seen, &mut found);
    }
    found
}

fn walk(root: &Path, seen: &mut HashSet<(u64, u64)>, found: &mut HashMap<String, Vec<String>>) {
    use std::os::unix::fs::MetadataExt;
    let Ok(m) = fs::metadata(root) else { return };
    let dev = m.dev();
    if !seen.insert((dev, m.ino())) {
        return;
    }
    let mut stack = vec![root.to_path_buf()];
    while let Some(dir) = stack.pop() {
        let Ok(rd) = fs::read_dir(&dir) else { continue };
        for e in rd.flatten() {
            if e.file_name().as_bytes().first() == Some(&b'.') {
                continue;
            }
            let p = e.path();
            let Ok(ft) = e.file_type() else { continue };
            if ft.is_symlink() {
                continue;
            }
            let t = read(&p);
            if !t.is_empty() {
                found.insert(p.to_string_lossy().into_owned(), t);
            }
            if ft.is_dir() {
                if let Ok(m) = e.metadata() {
                    if m.dev() == dev && seen.insert((dev, m.ino())) {
                        stack.push(p);
                    }
                }
            }
        }
    }
}

/// What the walk saw joins the index; a line the walk didn't see stays while its file still carries tags (it may
/// sit where the walk doesn't go). True when that changed anything.
fn merge_scan(found: HashMap<String, Vec<String>>) -> bool {
    with(|i| {
        let before = i.files.len();
        let mut changed = false;
        i.files.retain(|p, _| found.contains_key(p) || !read(Path::new(p)).is_empty());
        changed |= i.files.len() != before;
        for (p, t) in found {
            changed |= i.put(&p, &t);
        }
        if changed {
            i.save();
        }
        changed
    })
    .unwrap_or(false)
}

/// `from` (a file or a whole folder) is now at `to`: its index lines follow it.
pub fn moved(from: &Path, to: &Path) {
    let (f, t) = (from.to_string_lossy().into_owned(), to.to_string_lossy().into_owned());
    with(|i| {
        let fp = format!("{f}/");
        let hits: Vec<String> = i.files.keys().filter(|k| **k == f || k.starts_with(&fp)).cloned().collect();
        if hits.is_empty() {
            return;
        }
        for k in hits {
            if let Some(v) = i.files.remove(&k) {
                i.files.insert(format!("{t}{}", &k[f.len()..]), v);
            }
        }
        i.save();
    });
}

/// `to` is a copy of `from` (attributes copied with it): the copy's tagged things join the index.
pub fn copied(from: &Path, to: &Path) {
    let (f, t) = (from.to_string_lossy().into_owned(), to.to_string_lossy().into_owned());
    with(|i| {
        let fp = format!("{f}/");
        let hits: Vec<String> = i.files.keys().filter(|k| **k == f || k.starts_with(&fp)).cloned().collect();
        let mut changed = false;
        for k in hits {
            let np = format!("{t}{}", &k[f.len()..]);
            // only if the copy really carries them (a FAT stick doesn't)
            let tags = read(Path::new(&np));
            changed |= i.put(&np, &tags);
        }
        if changed {
            i.save();
        }
    });
}

/// `p` and everything under it is gone for good.
pub fn forget(p: &Path) {
    let f = p.to_string_lossy().into_owned();
    let fp = format!("{f}/");
    with(|i| {
        let before = i.files.len();
        i.files.retain(|k, _| *k != f && !k.starts_with(&fp));
        if i.files.len() != before {
            i.save();
        }
    });
}

/// Set exactly these tags on each path. Answers what each had before (for Undo) and what it has now.
pub fn put(items: &[(PathBuf, Vec<String>)]) -> Value {
    edit(items.iter().map(|(p, t)| (p.clone(), Box::new(move |_: &[String]| t.clone()) as Edit<'_>)).collect())
}

type Edit<'a> = Box<dyn Fn(&[String]) -> Vec<String> + 'a>;

fn edit(items: Vec<(PathBuf, Edit<'_>)>) -> Value {
    let (mut before, mut after, mut errors) = (serde_json::Map::new(), serde_json::Map::new(), vec![]);
    let mut changed = Vec::new();
    for (p, f) in items {
        let old = read(&p);
        let new: Vec<String> = parse(&f(&old).join(","));
        if new == old {
            continue;
        }
        match write(&p, &new) {
            Ok(()) => {
                let k = p.to_string_lossy().into_owned();
                before.insert(k.clone(), json!(old));
                after.insert(k.clone(), json!(new));
                changed.push((k, new));
            }
            Err(e) => errors.push(json!({ "path": p.to_string_lossy(), "error": e })),
        }
    }
    if !changed.is_empty() {
        with(|i| {
            for (k, t) in &changed {
                i.put(k, t);
            }
            i.save();
        });
    }
    json!({ "before": before, "after": after, "errors": errors, "counts": counts() })
}

/// Add `add` and take off `remove` on each path (the menu's colour row, the tag card).
pub fn add_remove(paths: &[PathBuf], add: &[String], remove: &[String]) -> Value {
    let f = |old: &[String]| {
        let mut v: Vec<String> = old.iter().filter(|t| !remove.contains(t)).cloned().collect();
        for a in add {
            if !v.contains(a) {
                v.push(a.clone());
            }
        }
        v
    };
    edit(paths.iter().map(|p| (p.clone(), Box::new(f.clone()) as Edit<'_>)).collect())
}

/// The indexed paths that carry `tag` (checked again on disk; lines that went stale are dropped).
pub fn tagged(tag: &str) -> Vec<PathBuf> {
    let cands: Vec<String> = with(|i| i.files.iter().filter(|(p, t)| !in_trash(p) && t.iter().any(|x| x == tag)).map(|(p, _)| p.clone()).collect()).unwrap_or_default();
    let mut out = Vec::new();
    let mut stale = Vec::new();
    for p in cands {
        let pb = PathBuf::from(&p);
        let now = if fs::symlink_metadata(&pb).is_ok() { read(&pb) } else { vec![] };
        if now.iter().any(|x| x == tag) {
            out.push(pb);
        } else {
            stale.push((p, now));
        }
    }
    if !stale.is_empty() {
        with(|i| {
            for (p, t) in &stale {
                i.put(p, t);
            }
            i.save();
        });
    }
    out
}

/// Rename a tag (or merge it into another) on every file that has it.
pub fn rename(from: &str, to: &str) -> Value {
    let paths = tagged(from);
    let (from, to) = (from.to_string(), to.to_string());
    let f = move |old: &[String]| {
        let mut v = Vec::new();
        for t in old {
            let t = if *t == from { to.clone() } else { t.clone() };
            if !v.contains(&t) {
                v.push(t);
            }
        }
        v
    };
    edit(paths.into_iter().map(|p| (p, Box::new(f.clone()) as Edit<'_>)).collect())
}

/// Take a tag off every file that has it.
pub fn delete(tag: &str) -> Value {
    add_remove(&tagged(tag), &[], &[tag.to_string()])
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dir(name: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("qsf-tags-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        d
    }

    // /tmp may be a tmpfs without user xattrs on some systems: then the disk can't hold tags and the test
    // only checks that the error says so
    fn xattrs_work(d: &Path) -> bool {
        let p = d.join(".probe");
        fs::write(&p, "").unwrap();
        let ok = write(&p, &["x".into()]).is_ok();
        let _ = fs::remove_file(&p);
        ok
    }

    #[test]
    fn parse_like_kfilemetadata() {
        assert_eq!(parse("a, b,,a,c d"), ["a", "b", "c d"]);
        assert!(parse("").is_empty());
        assert_eq!(clean("  Work "), Some("Work".into()));
        assert_eq!(clean("a,b"), None);
        assert_eq!(clean("   "), None);
    }

    #[test]
    fn read_write_index() {
        let _g = crate::ENV_LOCK.lock().unwrap();
        let d = dir("rw");
        if !xattrs_work(&d) {
            assert!(write(&d, &["x".into()]).is_err());
            return;
        }
        let state = d.join("state");
        fs::create_dir_all(state.join("x")).unwrap();
        fs::create_dir_all(d.join("home/sub")).unwrap();
        fs::create_dir_all(d.join("home/.dot")).unwrap();
        let (a, b, hid) = (d.join("home/a.txt"), d.join("home/sub/b.txt"), d.join("home/.dot/h.txt"));
        for p in [&a, &b, &hid] {
            fs::write(p, "x").unwrap();
        }
        // tagged by another app before we start: the walk finds it, but not the one in the dot folder
        write(&b, &["Red".into(), "Work".into()]).unwrap();
        write(&hid, &["Red".into()]).unwrap();
        *INDEX.lock().unwrap() = None;
        init(&state, &d.join("home"), Out::new());
        let found = scan(&d.join("home"));
        assert_eq!(found.len(), 1);
        merge_scan(found);
        assert_eq!(tagged("Work"), [b.clone()]);

        let r = add_remove(&[a.clone(), b.clone()], &["Red".into()], &["Work".into()]);
        assert_eq!(read(&a), ["Red"]);
        assert_eq!(read(&b), ["Red"]);
        assert_eq!(r["before"][b.to_string_lossy().as_ref()], json!(["Red", "Work"]));
        assert_eq!(r["counts"]["Red"], 2);

        // rename merges into a tag that is already there
        write(&a, &["Red".into(), "Blue".into()]).unwrap();
        with(|i| i.put(&a.to_string_lossy(), &["Red".into(), "Blue".into()]));
        rename("Blue", "Red");
        assert_eq!(read(&a), ["Red"]);

        // moves and copies keep the index in step; xattrs go with the copy
        let c = d.join("home/c.txt");
        fs::rename(&a, &c).unwrap();
        moved(&a, &c);
        let cp = d.join("home/copy.txt");
        fs::copy(&c, &cp).unwrap();
        copy_xattrs(&c, &cp);
        copied(&c, &cp);
        let mut got = tagged("Red");
        got.sort();
        assert_eq!(got, [c.clone(), cp.clone(), b.clone()].iter().cloned().collect::<std::collections::BTreeSet<_>>().into_iter().collect::<Vec<_>>());

        // folders linked from the top of home are walked under the link's name, once
        fs::create_dir_all(d.join("disk/Docs/deep")).unwrap();
        let far = d.join("disk/Docs/deep/f.txt");
        fs::write(&far, "x").unwrap();
        write(&far, &["Far".into()]).unwrap();
        std::os::unix::fs::symlink(d.join("disk/Docs"), d.join("home/Docs")).unwrap();
        std::os::unix::fs::symlink(d.join("disk"), d.join("home/Disk")).unwrap();
        std::os::unix::fs::symlink(&d, d.join("home/Up")).unwrap();
        let found = scan(&d.join("home"));
        let far_keys: Vec<&String> = found.iter().filter(|(_, t)| t.contains(&"Far".to_string())).map(|(p, _)| p).collect();
        assert_eq!(far_keys, [&d.join("home/Docs/deep/f.txt").to_string_lossy().into_owned()]);
        merge_scan(found);
        assert_eq!(tagged("Far"), [d.join("home/Docs/deep/f.txt")]);
        // a line the walk can't reach stays while its file still has the tag
        assert!(!merge_scan(HashMap::new()));
        assert_eq!(tagged("Far"), [d.join("home/Docs/deep/f.txt")]);

        // a file tagged behind our back loses the tag: the next read drops it from the index
        write(&b, &[]).unwrap();
        assert!(!tagged("Red").contains(&b));
        delete("Red");
        assert!(read(&c).is_empty() && tagged("Red").is_empty());
        // the index lived in state
        assert!(state.join("files-tags.json").exists());
        *INDEX.lock().unwrap() = None;
        fs::remove_dir_all(&d).unwrap();
    }
}
