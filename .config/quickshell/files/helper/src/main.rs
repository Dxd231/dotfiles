//! qs-files: the disk side of the Files window (files/), like reader/'s qs-manga.
//!
//! JSON lines on stdin/stdout:
//!   request  {"id": 1, "op": "list", "path": "/home/me", ...}
//!   reply    {"id": 1, ...} or {"id": 1, "error": "..."}
//!   event    {"event": "changed", "path": "..."}   (a watched folder changed)
//! A `thumb` request answers {thumb: <png path>} or {none: true}, later when it has to be made. A `transfer`
//! (copy/move job, xfer.rs) answers when it ends and pushes `progress` and `conflict` events on the way.
//! A `search` (search.rs) answers at once and then pushes `search` events (batches of matches, then done).
//! The Favorites (bookmarks.rs) push {"event": "bookmarks"} when the GTK bookmarks file changes.
//! A `size` (info.rs, Get Info) answers at once and then pushes `size` events (running totals, then done).
//! Tags (tags.rs) push {"event": "tags"} when the start-up walk of $HOME found tags the index didn't know.
//! An `archive` (archive.rs: compress to zip, extract) is a job like a transfer; `complete` lists folders for Go to folder.
//! Windows programs (win.rs): `winrun` starts one through qs-winrun and pushes `winrun_failed` if it dies at once.
//! The Vault (vault.rs, gocryptfs): `vault_status|create|unlock|lock|passwd|recover|adopt`, {event: vault, open} on change; locked again when stdin closes.
//! On start it prints {"ready": true, "version": "..."}. It exits when stdin closes.

mod archive;
mod bookmarks;
mod clip;
mod info;
mod kind;
mod list;
mod media;
mod ops;
mod peek;
mod places;
mod proto;
mod recents;
mod search;
mod tags;
mod thumbs;
mod tools;
mod trash;
mod vault;
mod watch;
mod win;
mod xfer;

use std::io::{self, BufRead};
use std::sync::Arc;
use std::thread;

use crossbeam_channel::unbounded;
use serde_json::{json, Value};

use proto::Out;

/// tests that point XDG_CACHE_HOME at a scratch folder take turns
#[cfg(test)]
pub static ENV_LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());

pub struct State {
    pub out: Out,
    pub watch: watch::Watch,
    pub thumbs: thumbs::Thumbs,
    pub jobs: xfer::Jobs,
    pub search: search::Search,
    pub sizer: info::Sizer,
}

fn main() {
    let out = Out::new();
    let st = Arc::new(State { out: out.clone(), watch: watch::Watch::start(out.clone()), thumbs: thumbs::Thumbs::start(out.clone()), jobs: xfer::Jobs::default(), search: search::Search::default(), sizer: info::Sizer::default() });
    bookmarks::watch(out.clone());
    vault::watch(out.clone());
    out.send(json!({ "ready": true, "version": ops::VERSION }));

    // a slow disk listing never blocks the next request
    let (tx, rx) = unbounded::<Value>();
    let mut workers = Vec::new();
    for _ in 0..4 {
        let rx = rx.clone();
        let st = st.clone();
        workers.push(thread::spawn(move || {
            for req in rx {
                let id = req.get("id").cloned().unwrap_or(Value::Null);
                let op = req.get("op").and_then(Value::as_str).unwrap_or("").to_string();
                let mut reply = match ops::handle(&op, &req, &st) {
                    // queued work (a thumbnail) answers later from its own pool
                    Ok(Value::Null) => continue,
                    Ok(v) => v,
                    Err(e) => json!({ "error": e }),
                };
                if let Some(o) = reply.as_object_mut() {
                    o.insert("id".into(), id);
                }
                st.out.send(reply);
            }
        }));
    }
    drop(rx);

    for line in io::stdin().lock().lines() {
        let Ok(line) = line else { break };
        if line.trim().is_empty() {
            continue;
        }
        match serde_json::from_str::<Value>(&line) {
            Ok(v) if v.get("quit").and_then(Value::as_bool) == Some(true) => break,
            Ok(v) => {
                let _ = tx.send(v);
            }
            Err(e) => eprintln!("qs-files: bad request: {e}"),
        }
    }
    drop(tx);
    for w in workers {
        let _ = w.join();
    }
    // the Finder quit (or its helper pipe closed): the Vault locks with it
    vault::lock_at_exit();
}
