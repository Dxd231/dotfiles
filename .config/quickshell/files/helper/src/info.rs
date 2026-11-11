//! Get Info (Ctrl+I in the window): what the sheet shows beyond `peek`, and its edits.
//!   size {sid, paths}      counts the items' total size on its own thread, streaming
//!                          {"event":"size","sid":N,"bytes","disk","files","dirs","unread","done"} every ~150 ms
//!                          and once at the end; a newer `size` (or size_cancel) stops the old count quietly.
//!                          A root that is a link to a folder is followed; links inside are counted, not
//!                          entered, and the walk stays on each root's own disk. `disk` counts hard links once.
//!   stat_info {paths}      per item: mode (number), owner, group, mine (ours to chmod), accessed
//!   chmod {paths, set, clear}   mode = (mode & !clear) | set on each item; `before` (path -> mode) is for Undo
//!   chmod_put {modes}      puts modes back (Undo)
//!   apps {paths}           the items' MIME type and description (gio), and when they share one type, the apps
//!                          registered for it (gio mime) and the default
//!   set_default {mime, app}     makes `app` the default for `mime` (gio mime, the user's mimeapps.list)

use std::collections::HashSet;
use std::fs;
use std::os::unix::fs::{MetadataExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

use serde_json::{json, Map, Value};

use crate::proto::Out;

#[derive(Default)]
pub struct Sizer {
    current: Arc<AtomicU64>,
}

#[derive(Default, Debug, PartialEq)]
pub struct Totals {
    pub bytes: u64,
    pub disk: u64,
    pub files: u64,
    pub dirs: u64,
    pub unread: u64,
}

impl Totals {
    fn json(&self, sid: u64, done: bool) -> Value {
        json!({ "event": "size", "sid": sid, "bytes": self.bytes, "disk": self.disk, "files": self.files, "dirs": self.dirs, "unread": self.unread, "done": done })
    }
}

/// Count `roots` into `t`; `tick` is called now and then (it says whether to go on).
pub fn count(roots: &[PathBuf], t: &mut Totals, tick: &mut dyn FnMut(&Totals) -> bool) -> bool {
    let mut seen: HashSet<(u64, u64)> = HashSet::new();
    let mut add = |t: &mut Totals, m: &fs::Metadata| {
        if m.nlink() > 1 && !m.is_dir() && !seen.insert((m.dev(), m.ino())) {
            return;
        }
        t.disk += m.blocks() * 512;
    };
    let mut n = 0u32;
    for root in roots {
        // the root itself: a link to a folder is followed (Pictures -> /mnt/disk/Pictures)
        let Ok(m) = fs::metadata(root).or_else(|_| fs::symlink_metadata(root)) else {
            t.unread += 1;
            continue;
        };
        if !m.is_dir() {
            t.files += 1;
            t.bytes += m.len();
            add(t, &m);
            continue;
        }
        let dev = m.dev();
        let mut stack = vec![root.clone()];
        while let Some(dir) = stack.pop() {
            let Ok(rd) = fs::read_dir(&dir) else {
                t.unread += 1;
                continue;
            };
            for e in rd.flatten() {
                let Ok(m) = e.metadata() else { continue };
                if m.is_dir() {
                    t.dirs += 1;
                    add(t, &m);
                    if m.dev() == dev {
                        stack.push(e.path());
                    }
                } else {
                    t.files += 1;
                    t.bytes += m.len();
                    add(t, &m);
                }
                n += 1;
                if n % 512 == 0 && !tick(t) {
                    return false;
                }
            }
        }
    }
    true
}

impl Sizer {
    pub fn start(&self, sid: u64, roots: Vec<PathBuf>, out: Out) {
        self.current.store(sid, Ordering::SeqCst);
        let cur = self.current.clone();
        std::thread::spawn(move || {
            let mut t = Totals::default();
            let mut last = Instant::now();
            let live = count(&roots, &mut t, &mut |t| {
                if cur.load(Ordering::SeqCst) != sid {
                    return false;
                }
                if last.elapsed() >= Duration::from_millis(150) {
                    last = Instant::now();
                    out.send(t.json(sid, false));
                }
                true
            });
            if live && cur.load(Ordering::SeqCst) == sid {
                out.send(t.json(sid, true));
            }
        });
    }
    pub fn cancel(&self) {
        self.current.fetch_add(1 << 40, Ordering::SeqCst);
    }
}

fn group_name(gid: u32) -> String {
    let mut gr: libc::group = unsafe { std::mem::zeroed() };
    let mut out: *mut libc::group = std::ptr::null_mut();
    let mut buf = vec![0 as libc::c_char; 8192];
    let ok = unsafe { libc::getgrgid_r(gid, &mut gr, buf.as_mut_ptr(), buf.len(), &mut out) } == 0 && !out.is_null();
    if ok {
        unsafe { std::ffi::CStr::from_ptr(gr.gr_name) }.to_string_lossy().into_owned()
    } else {
        gid.to_string()
    }
}

pub fn stat_info(paths: &[PathBuf]) -> Value {
    let me = unsafe { libc::geteuid() };
    let items: Vec<Value> = paths
        .iter()
        .map(|p| match fs::metadata(p).or_else(|_| fs::symlink_metadata(p)) {
            Ok(m) => json!({
                "path": p.to_string_lossy(),
                "mode": m.permissions().mode() & 0o7777,
                "owner": crate::peek::user_name(m.uid()),
                "group": group_name(m.gid()),
                "mine": me == 0 || m.uid() == me,
                "accessed": m.atime().max(0),
            }),
            Err(e) => json!({ "path": p.to_string_lossy(), "error": e.to_string() }),
        })
        .collect();
    json!({ "items": items })
}

fn set_mode(p: &Path, mode: u32) -> Result<(), String> {
    fs::set_permissions(p, fs::Permissions::from_mode(mode)).map_err(|e| e.to_string())
}

pub fn chmod(paths: &[PathBuf], set: u32, clear: u32) -> Value {
    let mut before = Map::new();
    let mut errors = vec![];
    for p in paths {
        let r = fs::metadata(p).map_err(|e| e.to_string()).and_then(|m| {
            let old = m.permissions().mode() & 0o7777;
            let new = (old & !clear) | set;
            if new != old {
                set_mode(p, new)?;
                before.insert(p.to_string_lossy().into_owned(), old.into());
            }
            Ok(())
        });
        if let Err(e) = r {
            errors.push(json!({ "path": p.to_string_lossy(), "error": e }));
        }
    }
    json!({ "before": before, "errors": errors })
}

pub fn chmod_put(modes: &Map<String, Value>) -> Value {
    let mut errors = vec![];
    for (p, m) in modes {
        if let Some(m) = m.as_u64() {
            if let Err(e) = set_mode(Path::new(p), m as u32) {
                errors.push(json!({ "path": p, "error": e }));
            }
        }
    }
    json!({ "errors": errors })
}

fn gio(args: &[&str]) -> Option<String> {
    let o = Command::new("gio").args(args).env("LC_ALL", "C").output().ok()?;
    o.status.success().then(|| String::from_utf8_lossy(&o.stdout).into_owned())
}

/// `gio info -a standard::content-type,standard::description` of one path: (mime, description)
fn type_of(p: &Path) -> (String, String) {
    let text = gio(&["info", "-a", "standard::content-type,standard::description", "--", &p.to_string_lossy()]).unwrap_or_default();
    let (mime, mut desc) = parse_info(&text);
    if desc.is_empty() && !mime.is_empty() {
        desc = describe(&mime);
    }
    (mime, desc)
}

/// The type's name from shared-mime-info ("JPEG image"): the untranslated <comment> of its XML file
fn describe(mime: &str) -> String {
    if mime.contains("..") {
        return String::new();
    }
    let mut dirs = vec![dirs::data_dir().unwrap_or_default()];
    let sys = std::env::var("XDG_DATA_DIRS").unwrap_or_else(|_| "/usr/local/share:/usr/share".into());
    dirs.extend(sys.split(':').filter(|d| !d.is_empty()).map(PathBuf::from));
    for d in dirs {
        if let Ok(x) = fs::read_to_string(d.join("mime").join(format!("{mime}.xml"))) {
            if let Some(c) = comment_of(&x) {
                return c;
            }
        }
    }
    String::new()
}

fn comment_of(xml: &str) -> Option<String> {
    let i = xml.find("<comment>")? + "<comment>".len();
    let j = xml[i..].find("</comment>")?;
    Some(xml[i..i + j].replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">").replace("&apos;", "'").replace("&quot;", "\""))
}

fn parse_info(text: &str) -> (String, String) {
    let mut mime = String::new();
    let mut desc = String::new();
    for l in text.lines() {
        let l = l.trim();
        if let Some(v) = l.strip_prefix("standard::content-type: ") {
            mime = v.to_string();
        } else if let Some(v) = l.strip_prefix("standard::description: ") {
            desc = v.to_string();
        }
    }
    (mime, desc)
}

/// `gio mime TYPE` (C locale): (default, registered, recommended)
fn parse_mime(text: &str) -> (String, Vec<String>, Vec<String>) {
    let mut def = String::new();
    let mut reg = vec![];
    let mut rec = vec![];
    let mut section = 0;
    for l in text.lines() {
        if let Some(app) = l.strip_prefix('\t') {
            let app = app.trim().to_string();
            match section {
                1 => reg.push(app),
                2 => rec.push(app),
                _ => {}
            }
        } else if l.starts_with("Default application") {
            if let Some(i) = l.rfind(": ") {
                def = l[i + 2..].trim().to_string();
            }
        } else if l.starts_with("Registered applications") {
            section = 1;
        } else if l.starts_with("Recommended applications") {
            section = 2;
        } else {
            section = 0;
        }
    }
    (def, reg, rec)
}

pub fn apps(paths: &[PathBuf]) -> Value {
    let types: Vec<(String, String)> = paths.iter().take(64).map(|p| type_of(p)).collect();
    let mut v = json!({ "types": types.iter().map(|(m, d)| json!({ "mime": m, "description": d })).collect::<Vec<_>>() });
    let Some((mime, desc)) = types.first() else { return v };
    if mime.is_empty() || types.iter().any(|(m, _)| m != mime) || paths.len() > 64 {
        return v;
    }
    v["mime"] = mime.clone().into();
    v["description"] = desc.clone().into();
    let (def, reg, rec) = parse_mime(&gio(&["mime", mime]).unwrap_or_default());
    v["default"] = def.into();
    v["apps"] = reg.into();
    v["recommended"] = rec.into();
    v
}

pub fn set_default(mime: &str, app: &str) -> Result<Value, String> {
    if mime.is_empty() || !app.ends_with(".desktop") || app.contains('/') {
        return Err("bad mime type or app".into());
    }
    let o = Command::new("gio").args(["mime", mime, app]).env("LC_ALL", "C").output().map_err(|e| e.to_string())?;
    if !o.status.success() {
        return Err(String::from_utf8_lossy(&o.stderr).trim().to_string());
    }
    Ok(json!({ "ok": true }))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn counts() {
        let d = std::env::temp_dir().join(format!("qsf-info-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(d.join("a/b")).unwrap();
        fs::write(d.join("a/one"), vec![0u8; 1000]).unwrap();
        fs::write(d.join("a/b/two"), vec![0u8; 24]).unwrap();
        fs::hard_link(d.join("a/one"), d.join("a/link")).unwrap();
        std::os::unix::fs::symlink(d.join("a"), d.join("loop")).unwrap();
        let mut t = Totals::default();
        assert!(count(&[d.clone()], &mut t, &mut |_| true));
        // a, b, and the link counted as an entry, not entered
        assert_eq!((t.dirs, t.files, t.bytes - fs::symlink_metadata(d.join("loop")).unwrap().len()), (2, 4, 2024));
        // the hard link takes disk space once
        let mut once = Totals::default();
        count(&[d.join("a/one")], &mut once, &mut |_| true);
        let mut both = Totals::default();
        count(&[d.join("a/one"), d.join("a/link")], &mut both, &mut |_| true);
        assert_eq!(once.disk, both.disk);
        // a root link to a folder is followed
        let mut l = Totals::default();
        count(&[d.join("loop")], &mut l, &mut |_| true);
        assert_eq!((l.dirs, l.files), (1, 3));
        let _ = fs::remove_dir_all(&d);
    }

    #[test]
    fn modes() {
        let d = std::env::temp_dir().join(format!("qsf-chmod-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        let f = d.join("f");
        fs::write(&f, "x").unwrap();
        set_mode(&f, 0o644).unwrap();
        let r = chmod(&[f.clone()], 0o111, 0o004);
        assert_eq!(fs::metadata(&f).unwrap().permissions().mode() & 0o7777, 0o751);
        chmod_put(r["before"].as_object().unwrap());
        assert_eq!(fs::metadata(&f).unwrap().permissions().mode() & 0o7777, 0o644);
        let s = stat_info(&[f.clone()]);
        assert_eq!(s["items"][0]["mode"], 0o644);
        assert_eq!(s["items"][0]["mine"], true);
        let _ = fs::remove_dir_all(&d);
    }

    #[test]
    fn parses_gio() {
        let (d, reg, rec) = parse_mime("Default application for “image/png”: qimgv.desktop\nRegistered applications:\n\tgimp.desktop\n\tqimgv.desktop\nRecommended applications:\n\tgimp.desktop\n");
        assert_eq!(d, "qimgv.desktop");
        assert_eq!(reg, vec!["gimp.desktop", "qimgv.desktop"]);
        assert_eq!(rec, vec!["gimp.desktop"]);
        let (d, reg, _) = parse_mime("No default applications for “x/y”\nNo registered applications\n");
        assert_eq!((d.as_str(), reg.len()), ("", 0));
        let (m, desc) = parse_info("display name: a.png\nattributes:\n  standard::content-type: image/png\n  standard::description: PNG image\n");
        assert_eq!((m.as_str(), desc.as_str()), ("image/png", "PNG image"));
        assert_eq!(comment_of("<x>\n<comment xml:lang=\"de\">B</comment>\n<comment>A &amp; B</comment>").as_deref(), Some("A & B"));
    }
}
