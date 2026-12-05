//! Recursive search under a folder (Ctrl+F in the window): a breadth-first walk (so shallow matches come
//! first) on its own thread, streaming batches of matching entries as {"event":"search","sid":N,"entries":[..]}
//! and a last {"done":true,"scanned":N,"capped":bool}. A newer search (or search_cancel) bumps the current
//! id and the old walk stops quietly. Names match case-insensitively, every word of the query must be in the
//! name. Hidden entries and the folders inside them are skipped unless asked for. Symlinked folders are listed
//! but not entered, so a loop can't trap the walk.

use std::collections::VecDeque;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

use serde_json::{json, Value};

use crate::kind;
use crate::list;
use crate::proto::Out;

#[derive(Clone, Default)]
pub struct Opts {
    pub words: Vec<String>,
    pub hidden: bool,
    /// kind names that count ("folder", "image", "video", "audio", "pdf", "document", "text", ...); empty = any
    pub kinds: Vec<String>,
    /// tags every match must carry (tags.rs); empty = any
    pub tags: Vec<String>,
    pub limit: usize,
}

impl Opts {
    pub fn from_req(req: &Value) -> Opts {
        let words = req.get("query").and_then(Value::as_str).unwrap_or("").to_lowercase().split_whitespace().map(String::from).collect();
        let kinds = req.get("kinds").and_then(Value::as_array).map(|a| a.iter().filter_map(Value::as_str).map(String::from).collect()).unwrap_or_default();
        let tags = req.get("tags").and_then(Value::as_array).map(|a| a.iter().filter_map(Value::as_str).map(String::from).collect()).unwrap_or_default();
        Opts { words, hidden: req.get("hidden").and_then(Value::as_bool).unwrap_or(false), kinds, tags, limit: req.get("limit").and_then(Value::as_u64).unwrap_or(3000) as usize }
    }
}

fn name_matches(name: &str, words: &[String]) -> bool {
    if words.is_empty() {
        return true;
    }
    let n = name.to_lowercase();
    words.iter().all(|w| n.contains(w.as_str()))
}

/// Can this file name be of one of the wanted kinds? Decided from the extension when it has one; a name
/// without one has to be looked into (the caller stats it). `None` = unknown, look.
fn kind_from_name(name: &str) -> Option<&'static str> {
    match Path::new(name).extension().and_then(|e| e.to_str()) {
        Some(e) => Some(kind::of_ext(e).unwrap_or("file")),
        None => None,
    }
}

/// Walk `root`; `emit(batch, done_info)` gets matches as they come. `live` says whether to go on.
/// Returns (scanned, capped).
pub fn walk(root: &Path, o: &Opts, live: &dyn Fn() -> bool, emit: &mut dyn FnMut(Vec<Value>)) -> (usize, bool) {
    let mut queue: VecDeque<PathBuf> = VecDeque::new();
    queue.push_back(root.to_path_buf());
    let (mut scanned, mut found) = (0usize, 0usize);
    let mut batch: Vec<Value> = Vec::new();
    let mut last = Instant::now();
    let mut capped = false;
    // a walk from outside never enters the Vault (one started inside it stays there)
    let vault = crate::vault::mount_dir();
    let skip_vault = !root.starts_with(&vault);
    'walk: while let Some(dir) = queue.pop_front() {
        if !live() {
            return (scanned, false);
        }
        let Ok(rd) = fs::read_dir(&dir) else { continue };
        for d in rd.flatten() {
            let fname = d.file_name();
            let name = fname.to_string_lossy();
            if !o.hidden && name.starts_with('.') {
                continue;
            }
            let Ok(ft) = d.file_type() else { continue };
            scanned += 1;
            let path = d.path();
            if ft.is_dir() {
                // never walk into the kernel's or the runtime's virtual trees
                let p = path.to_string_lossy();
                if !(p == "/proc" || p == "/sys" || p == "/dev" || p == "/run" || (skip_vault && path == vault)) {
                    queue.push_back(path.clone());
                }
            }
            if !name_matches(&name, &o.words) {
                continue;
            }
            // the kind filter, cheaply where the name says it
            if !o.kinds.is_empty() {
                let k: Option<&str> = if ft.is_dir() { Some("folder") } else { kind_from_name(&name) };
                if let Some(k) = k {
                    if !o.kinds.iter().any(|w| w == k) {
                        continue;
                    }
                }
            }
            // tags: one attribute read before the full stat
            if !o.tags.is_empty() {
                let have = crate::tags::read(&path);
                if !o.tags.iter().all(|t| have.contains(t)) {
                    continue;
                }
            }
            let Some(e) = list::entry(&path) else { continue };
            // a symlink to a folder counts as a folder; a name without an extension is judged by its content
            if !o.kinds.is_empty() && !o.kinds.iter().any(|w| w == e.kind) {
                continue;
            }
            let mut v = e.json();
            v["parent"] = json!(dir.to_string_lossy());
            batch.push(v);
            found += 1;
            if found >= o.limit {
                capped = true;
                break 'walk;
            }
            if batch.len() >= 120 || last.elapsed() > Duration::from_millis(90) {
                emit(std::mem::take(&mut batch));
                last = Instant::now();
            }
        }
        if last.elapsed() > Duration::from_millis(90) && !batch.is_empty() {
            emit(std::mem::take(&mut batch));
            last = Instant::now();
        }
    }
    if !batch.is_empty() {
        emit(batch);
    }
    (scanned, capped)
}

#[derive(Default)]
pub struct Search {
    cur: Arc<AtomicU64>,
}

impl Search {
    pub fn cancel(&self) {
        self.cur.store(0, Ordering::SeqCst);
    }

    /// start a walk for search id `sid`; it ends any earlier one
    pub fn start(&self, sid: u64, root: PathBuf, o: Opts, out: Out) {
        self.cur.store(sid, Ordering::SeqCst);
        let cur = self.cur.clone();
        std::thread::spawn(move || {
            let live = || cur.load(Ordering::SeqCst) == sid;
            let mut emit = |entries: Vec<Value>| {
                if live() {
                    out.event("search", json!({ "sid": sid, "entries": entries }));
                }
            };
            let (scanned, capped) = walk(&root, &o, &live, &mut emit);
            if live() {
                out.event("search", json!({ "sid": sid, "done": true, "scanned": scanned, "capped": capped }));
            }
        });
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn run(root: &Path, o: &Opts) -> Vec<String> {
        let mut names = Vec::new();
        walk(root, o, &|| true, &mut |b| names.extend(b.iter().map(|v| v["path"].as_str().unwrap().to_string())));
        names.iter().map(|p| p.strip_prefix(root.to_str().unwrap()).unwrap().to_string()).collect()
    }

    fn fixture(tag: &str) -> PathBuf {
        let d = std::env::temp_dir().join(format!("qsf-search-{tag}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(d.join("a/deep/deeper")).unwrap();
        fs::create_dir_all(d.join(".hid")).unwrap();
        for f in ["Report.pdf", "a/report-final.PDF", "a/deep/cat.png", "a/deep/deeper/Cat Report.txt", ".hid/report.txt", ".dot-report", "song.flac", "noext"] {
            fs::write(d.join(f), b"x").unwrap();
        }
        std::os::unix::fs::symlink(d.join("a"), d.join("a/deep/loop")).unwrap();
        d
    }

    #[test]
    fn words_and_breadth_first() {
        let d = fixture("w");
        let o = Opts { words: vec!["report".into()], limit: 100, ..Default::default() };
        let r = run(&d, &o);
        // shallow before deep; hidden things and what is inside hidden folders are left out
        assert_eq!(r, ["/Report.pdf", "/a/report-final.PDF", "/a/deep/deeper/Cat Report.txt"]);
        let o = Opts { words: vec!["cat".into(), "report".into()], limit: 100, ..Default::default() };
        assert_eq!(run(&d, &o), ["/a/deep/deeper/Cat Report.txt"]);
        let o = Opts { words: vec!["report".into()], hidden: true, limit: 100, ..Default::default() };
        assert_eq!(run(&d, &o).len(), 5);
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn kinds_and_cap() {
        let d = fixture("k");
        let o = Opts { kinds: vec!["pdf".into()], limit: 100, ..Default::default() };
        assert_eq!(run(&d, &o), ["/Report.pdf", "/a/report-final.PDF"]);
        let o = Opts { kinds: vec!["folder".into()], limit: 100, ..Default::default() };
        // the symlinked folder is listed (it is a folder) but not entered: no endless a/deep/loop/deep/loop...
        let r = run(&d, &o);
        assert!(r.contains(&"/a".to_string()) && r.contains(&"/a/deep/loop".to_string()));
        assert!(!r.iter().any(|p| p.contains("loop/")));
        // a file with no extension is judged by what is in it ("x" is text)
        let o = Opts { kinds: vec!["text".into()], limit: 100, ..Default::default() };
        assert!(run(&d, &o).contains(&"/noext".to_string()));
        let mut got = 0;
        let (_, capped) = walk(&d, &Opts { limit: 3, ..Default::default() }, &|| true, &mut |b| got += b.len());
        assert!(capped && got == 3);
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn cancel_stops_the_walk() {
        let d = fixture("c");
        let mut got = 0;
        walk(&d, &Opts { limit: 100, ..Default::default() }, &|| false, &mut |b| got += b.len());
        assert_eq!(got, 0);
        fs::remove_dir_all(&d).unwrap();
    }
}
