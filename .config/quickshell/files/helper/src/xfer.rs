//! Copy and move as jobs, each on its own thread. A job is a list of (from, to) items; the reply to its
//! request comes when it ends: {done: [{from, to}], replaced: [trashed], skipped, cancelled, error?}.
//! On the way it pushes {event: "progress", job, done, total, index, count, name} at most every 100 ms and,
//! when a target already exists, {event: "conflict", job, from, to, ...} and waits for an `answer`
//! (replace | skip | keep, optionally for all the rest) or a `cancel`. Nothing is ever overwritten: replace
//! sends the old item to the trash, so undo can bring it back.
//!
//! Moves on one disk are renames. Copies try a reflink (FICLONE) first, then copy in 16 MiB chunks
//! (std's io::copy uses copy_file_range underneath) so progress and cancel stay live on big files.
//! Permissions and modification times come along; links are copied as links.

use std::collections::HashMap;
use std::fs::{self, File, FileTimes, OpenOptions};
use std::io::{self, Read};
use std::os::fd::AsRawFd;
use std::os::unix::fs::{symlink, MetadataExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};

use serde_json::{json, Value};

use crate::proto::Out;
use crate::trash;

const CHUNK: u64 = 16 << 20;

#[derive(Default)]
pub struct Ctl {
    pub(crate) cancel: AtomicBool,
    answer: Mutex<Option<(String, bool)>>,
    cv: Condvar,
}

#[derive(Clone, Default)]
pub struct Jobs(Arc<Mutex<HashMap<u64, Arc<Ctl>>>>);

impl Jobs {
    pub fn cancel(&self, job: u64) -> bool {
        match self.0.lock().unwrap().get(&job) {
            Some(c) => {
                c.cancel.store(true, Ordering::SeqCst);
                c.cv.notify_all();
                true
            }
            None => false,
        }
    }

    pub fn answer(&self, job: u64, choice: &str, all: bool) -> bool {
        match self.0.lock().unwrap().get(&job) {
            Some(c) => {
                *c.answer.lock().unwrap() = Some((choice.to_string(), all));
                c.cv.notify_all();
                true
            }
            None => false,
        }
    }

    /// Run any job (an archive) on its own thread, cancellable like a transfer; its result is the reply.
    pub fn spawn(&self, job: u64, out: Out, id: Value, f: impl FnOnce(&Ctl, &Out) -> Value + Send + 'static) {
        let ctl = Arc::new(Ctl::default());
        self.0.lock().unwrap().insert(job, ctl.clone());
        let jobs = self.clone();
        std::thread::spawn(move || {
            let mut r = f(&ctl, &out);
            jobs.0.lock().unwrap().remove(&job);
            r["id"] = id;
            out.send(r);
        });
    }

    /// Run a job on its own thread; `reply` is sent (with the request id) when it ends.
    pub fn start(&self, job: u64, mode: Mode, items: Vec<(PathBuf, PathBuf)>, out: Out, id: Value) {
        let ctl = Arc::new(Ctl::default());
        self.0.lock().unwrap().insert(job, ctl.clone());
        let jobs = self.clone();
        std::thread::spawn(move || {
            let mut r = run(job, mode, items, &ctl, &out, &trash::home_trash());
            jobs.0.lock().unwrap().remove(&job);
            r["id"] = id;
            out.send(r);
        });
    }
}

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Mode {
    Copy,
    Move,
}

struct Progress<'a> {
    out: &'a Out,
    job: u64,
    ctl: &'a Ctl,
    done: u64,
    total: u64,
    index: usize,
    count: usize,
    name: String,
    last: Instant,
}

impl Progress<'_> {
    fn add(&mut self, n: u64) {
        self.done += n;
        if self.last.elapsed() >= Duration::from_millis(100) {
            self.emit();
        }
    }
    fn emit(&mut self) {
        self.last = Instant::now();
        self.out.event("progress", json!({ "job": self.job, "done": self.done, "total": self.total, "index": self.index, "count": self.count, "name": self.name }));
    }
    fn cancelled(&self) -> bool {
        self.ctl.cancel.load(Ordering::SeqCst)
    }
}

fn size_of(p: &Path) -> u64 {
    let Ok(m) = fs::symlink_metadata(p) else { return 0 };
    if m.is_dir() {
        fs::read_dir(p).map(|rd| rd.flatten().map(|e| size_of(&e.path())).sum()).unwrap_or(0)
    } else if m.is_file() {
        m.len()
    } else {
        0
    }
}

fn dev(p: &Path) -> Option<u64> {
    fs::symlink_metadata(p).ok().map(|m| m.dev())
}

fn interrupted() -> io::Error {
    io::Error::new(io::ErrorKind::Interrupted, "cancelled")
}

fn copy_times(dst: &File, m: &fs::Metadata) {
    let mut t = FileTimes::new();
    if let Ok(x) = m.modified() {
        t = t.set_modified(x);
    }
    if let Ok(x) = m.accessed() {
        t = t.set_accessed(x);
    }
    let _ = dst.set_times(t);
}

fn copy_file(src: &Path, dst: &Path, m: &fs::Metadata, p: &mut Progress) -> io::Result<()> {
    let mut s = File::open(src)?;
    let d = OpenOptions::new().write(true).create_new(true).mode(m.mode() & 0o7777).open(dst)?;
    // a reflink shares the blocks (btrfs, xfs): instant, whatever the size
    if unsafe { libc::ioctl(d.as_raw_fd(), libc::FICLONE, s.as_raw_fd()) } == 0 {
        p.add(m.len());
    } else {
        let mut d = d;
        loop {
            if p.cancelled() {
                return Err(interrupted());
            }
            let n = io::copy(&mut (&mut s).take(CHUNK), &mut d)?;
            if n == 0 {
                break;
            }
            p.add(n);
        }
        copy_times(&d, m);
        let _ = d.set_permissions(m.permissions());
        crate::tags::copy_xattrs(src, dst);
        return Ok(());
    }
    copy_times(&d, m);
    let _ = d.set_permissions(m.permissions());
    crate::tags::copy_xattrs(src, dst);
    Ok(())
}

fn copy_tree(src: &Path, dst: &Path, p: &mut Progress) -> io::Result<()> {
    if p.cancelled() {
        return Err(interrupted());
    }
    let m = fs::symlink_metadata(src)?;
    let ft = m.file_type();
    if ft.is_symlink() {
        symlink(fs::read_link(src)?, dst)
    } else if ft.is_dir() {
        fs::create_dir(dst)?;
        for e in fs::read_dir(src)? {
            let e = e?;
            copy_tree(&e.path(), &dst.join(e.file_name()), p)?;
        }
        let _ = fs::set_permissions(dst, m.permissions());
        crate::tags::copy_xattrs(src, dst);
        if let Ok(f) = File::open(dst) {
            copy_times(&f, &m);
        }
        Ok(())
    } else if ft.is_file() {
        copy_file(src, dst, &m, p)
    } else {
        // sockets, fifos and devices aren't files to copy
        Ok(())
    }
}

fn remove_tree(p: &Path) -> io::Result<()> {
    match fs::symlink_metadata(p) {
        Ok(m) if m.is_dir() => fs::remove_dir_all(p),
        Ok(_) => fs::remove_file(p),
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(()),
        Err(e) => Err(e),
    }
}

/// Wait for the conflict's answer (or a cancel).
/// `index` of `count` says where in the job it is (progress events are throttled, so theirs may lag).
fn ask(ctl: &Ctl, out: &Out, job: u64, (index, count): (usize, usize), from: &Path, to: &Path) -> Option<(String, bool)> {
    // each side as a listing entry (kind for the thumbnail), plus a folder's item count
    let facts = |p: &Path| {
        let mut v = crate::list::entry(p).map(|e| e.json()).unwrap_or_else(|| json!({ "path": p.to_string_lossy() }));
        if v["dir"] == true {
            v["count"] = fs::read_dir(p).map(|rd| rd.count()).unwrap_or(0).into();
        }
        v
    };
    out.event("conflict", json!({ "job": job, "index": index, "count": count, "from": from.to_string_lossy(), "to": to.to_string_lossy(), "source": facts(from), "target": facts(to) }));
    let mut a = ctl.answer.lock().unwrap();
    loop {
        if ctl.cancel.load(Ordering::SeqCst) {
            return None;
        }
        if let Some(x) = a.take() {
            return Some(x);
        }
        a = ctl.cv.wait(a).unwrap();
    }
}

pub fn run(job: u64, mode: Mode, items: Vec<(PathBuf, PathBuf)>, ctl: &Ctl, out: &Out, home_trash: &Path) -> Value {
    // only what has to be copied counts towards the byte total; a same-disk move is a rename
    let renames = |from: &Path, to: &Path| mode == Mode::Move && to.parent().and_then(dev) == dev(from);
    let total: u64 = items.iter().filter(|(f, t)| !renames(f, t)).map(|(f, _)| size_of(f)).sum();
    let mut p = Progress { out, job, ctl, done: 0, total, index: 0, count: items.len(), name: String::new(), last: Instant::now() };
    p.emit();
    let mut done = Vec::new();
    let mut replaced = Vec::new();
    let mut skipped = 0;
    let mut always: Option<String> = None;
    let mut error: Option<String> = None;

    for (i, (from, to)) in items.into_iter().enumerate() {
        p.index = i;
        p.name = from.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
        if p.cancelled() {
            break;
        }
        if fs::symlink_metadata(&from).is_err() {
            error = Some(format!("\"{}\" is gone", p.name));
            break;
        }
        let is_dir = fs::symlink_metadata(&from).map(|m| m.is_dir()).unwrap_or(false);
        if from == to {
            // a move onto itself does nothing; a copy onto itself is a duplicate
            if mode == Mode::Move {
                skipped += 1;
                continue;
            }
        }
        if is_dir && to.starts_with(&from) && to != from {
            error = Some(format!("\"{}\" can't go inside itself", p.name));
            break;
        }
        let mut to = if from == to { trash::free_name(&to, "copy") } else { to };
        if fs::symlink_metadata(&to).is_ok() {
            let choice = match &always {
                Some(c) => c.clone(),
                None => match ask(ctl, out, job, (i, p.count), &from, &to) {
                    Some((c, all)) => {
                        if all {
                            always = Some(c.clone());
                        }
                        c
                    }
                    None => break,
                },
            };
            match choice.as_str() {
                "replace" => {
                    if from.starts_with(&to) {
                        error = Some(format!("\"{}\" can't replace the folder it is in", p.name));
                        break;
                    }
                    match trash::trash(&to, home_trash) {
                        Ok(t) => replaced.push(t.json()),
                        Err(e) => {
                            error = Some(format!("couldn't move the old \"{}\" to the Trash: {e}", p.name));
                            break;
                        }
                    }
                }
                "keep" => to = trash::free_name(&to, "number"),
                _ => {
                    skipped += 1;
                    continue;
                }
            }
        }
        let r = if renames(&from, &to) {
            fs::rename(&from, &to)
        } else {
            match copy_tree(&from, &to, &mut p) {
                Ok(()) if mode == Mode::Move => remove_tree(&from),
                Ok(()) => Ok(()),
                Err(e) => {
                    // a half-made copy goes (only ever our own: the target didn't exist before)
                    let _ = remove_tree(&to);
                    Err(e)
                }
            }
        };
        match r {
            Ok(()) if mode == Mode::Move => {
                crate::tags::moved(&from, &to);
                done.push(json!({ "from": from.to_string_lossy(), "to": to.to_string_lossy() }))
            }
            Ok(()) => {
                crate::tags::copied(&from, &to);
                done.push(json!({ "from": from.to_string_lossy(), "to": to.to_string_lossy() }))
            }
            Err(e) if e.kind() == io::ErrorKind::Interrupted => break,
            Err(e) => {
                error = Some(format!("\"{}\": {e}", p.name));
                break;
            }
        }
    }
    p.emit();
    let mut r = json!({ "job": job, "done": done, "replaced": replaced, "skipped": skipped, "cancelled": p.cancelled() });
    if let Some(e) = error {
        r["error"] = e.into();
    }
    r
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
    fn copy_move_conflicts() {
        let d = fixture("xfer");
        let home = d.join("Trash");
        let (a, b) = (d.join("a"), d.join("b"));
        fs::create_dir_all(a.join("sub")).unwrap();
        fs::create_dir_all(&b).unwrap();
        fs::write(a.join("x.txt"), "x").unwrap();
        fs::write(a.join("sub/y.txt"), vec![7u8; 40 << 20]).unwrap();
        symlink("x.txt", a.join("link")).unwrap();
        let out = Out::new();
        let ctl = Ctl::default();

        // a tree copy, links stay links, the big file arrives whole
        let r = run(1, Mode::Copy, vec![(a.clone(), b.join("a"))], &ctl, &out, &home);
        assert_eq!(r["done"].as_array().unwrap().len(), 1, "{r}");
        assert_eq!(fs::read(b.join("a/sub/y.txt")).unwrap().len(), 40 << 20);
        assert_eq!(fs::read_link(b.join("a/link")).unwrap(), Path::new("x.txt"));

        // a copy onto itself is a duplicate ("x copy.txt")
        let r = run(2, Mode::Copy, vec![(a.join("x.txt"), a.join("x.txt"))], &ctl, &out, &home);
        assert_eq!(r["done"][0]["to"], a.join("x copy.txt").to_string_lossy().as_ref());

        // conflict answered "keep both" for all (an answer waiting before the question is taken at once)
        let c = Ctl::default();
        *c.answer.lock().unwrap() = Some(("keep".into(), true));
        let r = run(3, Mode::Copy, vec![(a.join("x.txt"), b.join("a/x.txt"))], &c, &out, &home);
        assert_eq!(r["done"][0]["to"], b.join("a/x 2.txt").to_string_lossy().as_ref(), "{r}");

        // replace trashes the old one; a move on one disk is a rename
        let c = Ctl::default();
        *c.answer.lock().unwrap() = Some(("replace".into(), false));
        let r = run(4, Mode::Move, vec![(a.join("x copy.txt"), b.join("a/x.txt"))], &c, &out, &home);
        assert_eq!(r["replaced"].as_array().unwrap().len(), 1, "{r}");
        assert!(!a.join("x copy.txt").exists());
        assert!(b.join("a/x.txt").exists());
        assert!(home.join("files/x.txt").exists());

        // a folder can't go into itself; a cancel stops before anything is copied
        let r = run(5, Mode::Move, vec![(a.clone(), a.join("sub/a"))], &ctl, &out, &home);
        assert!(r["error"].is_string());
        let c = Ctl::default();
        c.cancel.store(true, Ordering::SeqCst);
        let r = run(6, Mode::Copy, vec![(a.clone(), d.join("c"))], &c, &out, &home);
        assert_eq!(r["cancelled"], true);
        assert!(!d.join("c").exists());
        fs::remove_dir_all(&d).unwrap();
    }

    // a move to another disk copies then removes (/tmp is a tmpfs here; the fixture's other end is in ~/.cache)
    #[test]
    fn move_across_disks() {
        let d = fixture("xdev");
        let far = dirs::home_dir().unwrap().join(format!(".cache/qs-files/test-xdev-{}", std::process::id()));
        let _ = fs::remove_dir_all(&far);
        fs::create_dir_all(&far).unwrap();
        if dev(&d) == dev(&far) {
            eprintln!("same disk, skipped");
            return;
        }
        fs::create_dir_all(d.join("m/n")).unwrap();
        fs::write(d.join("m/n/z.bin"), vec![1u8; 3 << 20]).unwrap();
        let r = run(7, Mode::Move, vec![(d.join("m"), far.join("m"))], &Ctl::default(), &Out::new(), &d.join("Trash"));
        assert_eq!(r["done"].as_array().unwrap().len(), 1, "{r}");
        assert!(!d.join("m").exists());
        assert_eq!(fs::read(far.join("m/n/z.bin")).unwrap().len(), 3 << 20);
        fs::remove_dir_all(&d).unwrap();
        fs::remove_dir_all(&far).unwrap();
    }
}
