//! Compress to .zip and extract archives, as jobs that report like copy and move do (xfer.rs): the reply comes
//! when the job ends, {done: [{from, to}], cancelled, error?}, and {event: "progress", job, done: 0, total: 0,
//! index, count, name} says how far it is, counted in entries. Both run bsdtar (libarchive: zip, tar.*, 7z,
//! rar, iso); nothing is written under its final name until it is complete, so a cancel leaves nothing behind.
//!
//! Compress: one item becomes "<name>.zip" beside it, several become "Archive.zip" in their folder; a taken
//! name gets " 2", " 3" …. Extract: into a hidden folder beside the archive first; an archive with a single
//! top-level item gives that item (no folder inside a folder), any other gives a folder named like the
//! archive, and an existing name is never overwritten.

use std::fs;
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::Ordering;
use std::time::{Duration, Instant};

use serde_json::{json, Value};

use crate::proto::Out;
use crate::xfer::Ctl;

/// "name.ext" → "name 2.ext" … the first free one in `dir`
fn free_name(dir: &Path, stem: &str, ext: &str) -> PathBuf {
    let join = |n: &str| if ext.is_empty() { n.to_string() } else { format!("{n}.{ext}") };
    let first = dir.join(join(stem));
    if fs::symlink_metadata(&first).is_err() {
        return first;
    }
    (2..)
        .map(|i| dir.join(join(&format!("{stem} {i}"))))
        .find(|p| fs::symlink_metadata(p).is_err())
        .unwrap()
}

/// the archive's name without its archive extension ("a.tar.gz" → "a")
pub fn stem(name: &str) -> String {
    let lower = name.to_lowercase();
    for e in [".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tar.lz4", ".tar.lz", ".tgz", ".tbz2", ".tbz", ".txz", ".tzst", ".zip", ".7z", ".rar", ".tar", ".iso"] {
        if lower.ends_with(e) && name.len() > e.len() {
            return name[..name.len() - e.len()].to_string();
        }
    }
    match name.rfind('.') {
        Some(i) if i > 0 => name[..i].to_string(),
        _ => name.to_string(),
    }
}

fn count_entries(p: &Path) -> usize {
    match fs::symlink_metadata(p) {
        Ok(m) if m.is_dir() => 1 + fs::read_dir(p).map(|d| d.flatten().map(|e| count_entries(&e.path())).sum()).unwrap_or(0),
        Ok(_) => 1,
        Err(_) => 0,
    }
}

struct Run<'a> {
    job: u64,
    out: &'a Out,
    ctl: &'a Ctl,
    count: usize,
    name: String,
    last: Instant,
}

impl Run<'_> {
    fn emit(&mut self, index: usize) {
        self.last = Instant::now();
        self.out.event("progress", json!({ "job": self.job, "done": 0, "total": 0, "index": index.min(self.count), "count": self.count, "name": self.name }));
    }
}

/// Run bsdtar and count its verbose lines (one per entry, on stderr) as progress; killed on a cancel.
/// Ok(true) = finished, Ok(false) = cancelled, Err = bsdtar's last words.
fn run_tar(args: &[&std::ffi::OsStr], cwd: &Path, run: &mut Run) -> Result<bool, String> {
    let mut child: Child = Command::new("bsdtar")
        .args(args)
        .current_dir(cwd)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("bsdtar is not installed ({e})"))?;
    let (tx, rx) = crossbeam_channel::unbounded::<String>();
    let err = child.stderr.take().unwrap();
    let reader = std::thread::spawn(move || {
        for line in BufReader::new(err).split(b'\n').flatten() {
            let _ = tx.send(String::from_utf8_lossy(&line).into_owned());
        }
    });
    let (mut seen, mut last_line) = (0usize, String::new());
    let finished = loop {
        if run.ctl.cancel.load(Ordering::SeqCst) {
            let _ = child.kill();
            let _ = child.wait();
            break false;
        }
        match rx.recv_timeout(Duration::from_millis(50)) {
            Ok(l) => {
                // "a path" / "x path" are entries; anything else is a warning
                if l.len() > 2 && (l.starts_with("a ") || l.starts_with("x ")) {
                    seen += 1;
                    if run.last.elapsed() >= Duration::from_millis(100) {
                        run.emit(seen);
                    }
                } else if !l.trim().is_empty() {
                    last_line = l;
                }
            }
            Err(crossbeam_channel::RecvTimeoutError::Timeout) => {}
            Err(_) => {
                // stderr closed: the process is ending
                let st = child.wait().map_err(|e| e.to_string())?;
                if !st.success() {
                    let _ = reader.join();
                    return Err(clean(&last_line));
                }
                break true;
            }
        }
    };
    let _ = reader.join();
    run.emit(run.count);
    Ok(finished)
}

fn clean(s: &str) -> String {
    let s = s.trim().trim_start_matches("bsdtar: ").trim();
    if s.is_empty() {
        "the archive could not be read".into()
    } else {
        s.to_string()
    }
}

fn name_of(p: &Path) -> String {
    p.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default()
}

pub fn compress(job: u64, sources: &[PathBuf], ctl: &Ctl, out: &Out) -> Value {
    let Some(first) = sources.first() else { return json!({ "job": job, "error": "nothing to compress", "done": [] }) };
    let dir = first.parent().unwrap_or(Path::new("/")).to_path_buf();
    if sources.iter().any(|s| s.parent() != Some(dir.as_path())) {
        return json!({ "job": job, "error": "the items are in different folders", "done": [] });
    }
    let target = if sources.len() == 1 { free_name(&dir, &name_of(first), "zip") } else { free_name(&dir, "Archive", "zip") };
    let part = dir.join(format!(".{}.part", name_of(&target)));
    let mut run = Run { job, out, ctl, count: sources.iter().map(|s| count_entries(s)).sum(), name: name_of(&target), last: Instant::now() };
    run.emit(0);
    let names: Vec<std::ffi::OsString> = sources.iter().filter_map(|s| s.file_name().map(|n| n.to_os_string())).collect();
    let mut args: Vec<&std::ffi::OsStr> = vec!["--format".as_ref(), "zip".as_ref(), "-cvf".as_ref(), part.as_os_str(), "--".as_ref()];
    args.extend(names.iter().map(|n| n.as_os_str()));
    let r = match run_tar(&args, &dir, &mut run) {
        Ok(true) => fs::rename(&part, &target).map_err(|e| e.to_string()).map(|_| true),
        other => other,
    };
    match r {
        Ok(true) => json!({ "job": job, "done": [{ "from": first.to_string_lossy(), "to": target.to_string_lossy() }], "cancelled": false }),
        Ok(false) => {
            let _ = fs::remove_file(&part);
            json!({ "job": job, "done": [], "cancelled": true })
        }
        Err(e) => {
            let _ = fs::remove_file(&part);
            json!({ "job": job, "done": [], "cancelled": false, "error": e })
        }
    }
}

/// How many entries an archive holds (bsdtar -t), for the progress bar; 0 when it can't be listed.
fn list_count(archive: &Path) -> usize {
    let Ok(mut c) = Command::new("bsdtar").arg("-tf").arg(archive).stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::null()).spawn() else { return 0 };
    let mut n = 0;
    if let Some(o) = c.stdout.take() {
        n = BufReader::new(o).split(b'\n').count();
    }
    let _ = c.wait();
    n
}

pub fn extract(job: u64, archives: &[PathBuf], ctl: &Ctl, out: &Out) -> Value {
    let mut done = Vec::new();
    let mut error: Option<String> = None;
    let mut cancelled = false;
    for a in archives {
        let dir = a.parent().unwrap_or(Path::new("/")).to_path_buf();
        let name = name_of(a);
        let mut run = Run { job, out, ctl, count: list_count(a), name: name.clone(), last: Instant::now() };
        run.emit(0);
        let tmp = free_name(&dir, &format!(".{name}"), "part");
        if let Err(e) = fs::create_dir(&tmp) {
            error = Some(format!("\"{name}\": {e}"));
            break;
        }
        let args: Vec<&std::ffi::OsStr> = vec!["-xvf".as_ref(), a.as_os_str(), "-C".as_ref(), tmp.as_os_str()];
        match run_tar(&args, &dir, &mut run) {
            Ok(true) => {
                let tops: Vec<PathBuf> = fs::read_dir(&tmp).map(|d| d.flatten().map(|e| e.path()).collect()).unwrap_or_default();
                let result = if tops.len() == 1 {
                    let t = &tops[0];
                    let dest = free_name(&dir, &name_of(t), "");
                    fs::rename(t, &dest).map(|_| dest)
                } else {
                    let dest = free_name(&dir, &stem(&name), "");
                    fs::rename(&tmp, &dest).map(|_| dest)
                };
                match result {
                    Ok(dest) => done.push(json!({ "from": a.to_string_lossy(), "to": dest.to_string_lossy() })),
                    Err(e) => error = Some(format!("\"{name}\": {e}")),
                }
                let _ = fs::remove_dir_all(&tmp);
                if error.is_some() {
                    break;
                }
            }
            Ok(false) => {
                let _ = fs::remove_dir_all(&tmp);
                cancelled = true;
                break;
            }
            Err(e) => {
                let _ = fs::remove_dir_all(&tmp);
                error = Some(format!("\"{name}\": {e}"));
                break;
            }
        }
    }
    let mut r = json!({ "job": job, "done": done, "cancelled": cancelled });
    if let Some(e) = error {
        r["error"] = e.into();
    }
    r
}

/// Folders whose names start with the last part of `typed` (the parent is everything before it): the Go to
/// folder card's suggestions. A leading dot in the part shows hidden folders; at most `limit`, sorted.
pub fn complete(typed: &str, limit: usize) -> Value {
    let (parent, part) = match typed.rfind('/') {
        Some(i) => (&typed[..=i], &typed[i + 1..]),
        None => return json!({ "dirs": [] }),
    };
    let want = part.to_lowercase();
    let show_hidden = part.starts_with('.');
    let mut dirs: Vec<String> = fs::read_dir(parent)
        .map(|d| {
            d.flatten()
                .filter(|e| e.path().is_dir())
                .map(|e| e.file_name().to_string_lossy().into_owned())
                .filter(|n| (show_hidden || !n.starts_with('.')) && n.to_lowercase().starts_with(&want))
                .collect()
        })
        .unwrap_or_default();
    dirs.sort_by(|a, b| natord::compare_ignore_case(a, b));
    dirs.truncate(limit);
    json!({ "parent": parent, "dirs": dirs })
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
    fn stems() {
        assert_eq!(stem("a.tar.gz"), "a");
        assert_eq!(stem("Photos.ZIP"), "Photos");
        assert_eq!(stem("x.y.zip"), "x.y");
        assert_eq!(stem(".zip"), ".zip");
    }

    #[test]
    fn free_names() {
        let d = fixture("arch-names");
        fs::write(d.join("a.zip"), b"").unwrap();
        assert_eq!(free_name(&d, "a", "zip"), d.join("a 2.zip"));
        assert_eq!(free_name(&d, "b", ""), d.join("b"));
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn round_trip() {
        let d = fixture("arch-trip");
        fs::create_dir_all(d.join("dir/sub")).unwrap();
        fs::write(d.join("dir/sub/f.txt"), b"hello").unwrap();
        fs::write(d.join("dir/g.txt"), b"x").unwrap();
        fs::write(d.join("lone.txt"), b"y").unwrap();
        let out = Out::new();
        let ctl = Ctl::default();
        let r = compress(1, &[d.join("dir")], &ctl, &out);
        assert_eq!(r["done"][0]["to"], d.join("dir.zip").to_string_lossy().as_ref(), "{r}");
        let r = compress(2, &[d.join("dir"), d.join("lone.txt")], &ctl, &out);
        assert_eq!(r["done"][0]["to"], d.join("Archive.zip").to_string_lossy().as_ref(), "{r}");
        // a single top-level folder lands as itself (taken name: "dir 2"); several items get a folder
        let r = extract(3, &[d.join("dir.zip")], &ctl, &out);
        assert_eq!(r["done"][0]["to"], d.join("dir 2").to_string_lossy().as_ref(), "{r}");
        assert_eq!(fs::read(d.join("dir 2/sub/f.txt")).unwrap(), b"hello");
        let r = extract(4, &[d.join("Archive.zip")], &ctl, &out);
        assert_eq!(r["done"][0]["to"], d.join("Archive").to_string_lossy().as_ref(), "{r}");
        assert!(d.join("Archive/lone.txt").exists() && d.join("Archive/dir/g.txt").exists());
        assert!(fs::read_dir(&d).unwrap().flatten().all(|e| !e.file_name().to_string_lossy().ends_with(".part")));
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn completes() {
        let d = fixture("arch-complete");
        for n in ["Alpha", "alps", "Beta", ".hid"] {
            fs::create_dir(d.join(n)).unwrap();
        }
        fs::write(d.join("alfile"), b"").unwrap();
        let r = complete(&format!("{}/al", d.display()), 10);
        assert_eq!(r["dirs"], json!(["Alpha", "alps"]));
        let r = complete(&format!("{}/.", d.display()), 10);
        assert_eq!(r["dirs"], json!([".hid"]));
        fs::remove_dir_all(&d).unwrap();
    }
}
