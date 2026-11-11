//! Follow the folders that are open: any change, then 150 ms of quiet (at most 600 ms), pushes
//! {"event":"changed","path":<folder>} so the window lists it again.

use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::mpsc::{channel, Receiver, RecvTimeoutError};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use notify::{RecommendedWatcher, RecursiveMode, Watcher};
use serde_json::json;

use crate::proto::Out;

pub struct Watch {
    w: Mutex<Option<RecommendedWatcher>>,
    dirs: Arc<Mutex<HashSet<PathBuf>>>,
}

impl Watch {
    pub fn start(out: Out) -> Watch {
        let (tx, rx) = channel::<notify::Event>();
        let w = notify::recommended_watcher(move |ev: notify::Result<notify::Event>| {
            if let Ok(e) = ev {
                let _ = tx.send(e);
            }
        })
        .map_err(|e| eprintln!("qs-files: watch: {e}"))
        .ok();
        let dirs = Arc::new(Mutex::new(HashSet::new()));
        let d = dirs.clone();
        std::thread::spawn(move || debounce(rx, d, out));
        Watch { w: Mutex::new(w), dirs }
    }

    /// Make the watched set exactly `want` (the folders open in any tab).
    pub fn set(&self, want: Vec<PathBuf>) -> Vec<String> {
        let mut guard = self.w.lock().unwrap();
        let Some(w) = guard.as_mut() else { return vec![] };
        let mut dirs = self.dirs.lock().unwrap();
        let want: HashSet<PathBuf> = want.into_iter().collect();
        for old in dirs.difference(&want).cloned().collect::<Vec<_>>() {
            let _ = w.unwatch(&old);
            dirs.remove(&old);
        }
        for new in want.difference(&dirs.clone()) {
            if w.watch(new, RecursiveMode::NonRecursive).is_ok() {
                dirs.insert(new.clone());
            }
        }
        dirs.iter().map(|p| p.to_string_lossy().into_owned()).collect()
    }
}

fn touched(e: &notify::Event, dirs: &HashSet<PathBuf>, into: &mut HashSet<PathBuf>) {
    if matches!(e.kind, notify::EventKind::Access(_)) {
        return;
    }
    for p in &e.paths {
        // a change inside a watched folder, or to the folder itself (gone, renamed)
        for c in [p.parent(), Some(p.as_path())].into_iter().flatten() {
            if dirs.contains(c) {
                into.insert(c.to_path_buf());
            }
        }
    }
}

fn debounce(rx: Receiver<notify::Event>, dirs: Arc<Mutex<HashSet<PathBuf>>>, out: Out) {
    loop {
        let Ok(first) = rx.recv() else { return };
        let mut hit = HashSet::new();
        touched(&first, &dirs.lock().unwrap(), &mut hit);
        let start = Instant::now();
        loop {
            match rx.recv_timeout(Duration::from_millis(150)) {
                Ok(e) => {
                    touched(&e, &dirs.lock().unwrap(), &mut hit);
                    if start.elapsed() > Duration::from_millis(600) {
                        break;
                    }
                }
                Err(RecvTimeoutError::Timeout) => break,
                Err(RecvTimeoutError::Disconnected) => return,
            }
        }
        for p in hit {
            out.event("changed", json!({ "path": p.to_string_lossy(), "exists": Path::new(&p).is_dir() }));
        }
    }
}
