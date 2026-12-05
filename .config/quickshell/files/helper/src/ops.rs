//! Request handlers. Each returns the reply object (the caller adds the id) or an error string.

use std::fs;
use std::path::{Path, PathBuf};

use serde_json::{json, Value};

use crate::list::{self, Key};
use crate::peek;
use crate::places;
use crate::recents;
use crate::thumbs::Lookup;
use crate::trash;
use crate::xfer::Mode;
use crate::State;

pub const VERSION: &str = env!("CARGO_PKG_VERSION");

fn path_arg(req: &Value, key: &str) -> Result<PathBuf, String> {
    match req.get(key).and_then(Value::as_str) {
        Some(p) if p.starts_with('/') => Ok(PathBuf::from(p)),
        Some(p) => Err(format!("not an absolute path: {p}")),
        None => Err(format!("missing {key}")),
    }
}

fn str_of<'a>(req: &'a Value, key: &str) -> &'a str {
    req.get(key).and_then(Value::as_str).unwrap_or("")
}

fn flag(req: &Value, key: &str, def: bool) -> bool {
    req.get(key).and_then(Value::as_bool).unwrap_or(def)
}

/// A new name for something in the same folder: no separators, no "." / "..", nothing already there.
pub fn rename(path: &Path, name: &str) -> Result<PathBuf, String> {
    let name = name.trim_end_matches(['\n', '\r']);
    if name.is_empty() || name == "." || name == ".." || name.contains('/') || name.contains('\0') {
        return Err("That name can't be used".into());
    }
    let parent = path.parent().ok_or("no parent folder")?;
    let to = parent.join(name);
    if to == path {
        return Ok(to);
    }
    // a case-only change on a case-insensitive disk finds the file itself under the new name
    let same_file = |a: &Path, b: &Path| {
        use std::os::unix::fs::MetadataExt;
        match (fs::symlink_metadata(a), fs::symlink_metadata(b)) {
            (Ok(x), Ok(y)) => x.dev() == y.dev() && x.ino() == y.ino(),
            _ => false,
        }
    };
    if fs::symlink_metadata(&to).is_ok() && !same_file(path, &to) {
        return Err(format!("\"{name}\" already exists"));
    }
    fs::rename(path, &to).map_err(|e| e.to_string())?;
    crate::tags::moved(path, &to);
    Ok(to)
}

fn paths_arg(req: &Value, key: &str) -> Vec<PathBuf> {
    req.get(key).and_then(Value::as_array).map(|a| a.iter().filter_map(Value::as_str).filter(|p| p.starts_with('/')).map(PathBuf::from).collect()).unwrap_or_default()
}

/// A new folder in `parent`: `name` (default "untitled folder"), numbered when taken.
pub fn mkdir(parent: &Path, name: &str) -> Result<PathBuf, String> {
    if name.is_empty() || name == "." || name == ".." || name.contains('/') || name.contains('\0') {
        return Err("That name can't be used".into());
    }
    let to = trash::free_name(&parent.join(name), "number");
    fs::create_dir(&to).map_err(|e| e.to_string())?;
    Ok(to)
}

/// A new empty file in `parent`: `name` (default "untitled.txt"), numbered when taken.
pub fn mkfile(parent: &Path, name: &str) -> Result<PathBuf, String> {
    if name.is_empty() || name == "." || name == ".." || name.contains('/') || name.contains('\0') {
        return Err("That name can't be used".into());
    }
    let to = trash::free_name(&parent.join(name), "number");
    fs::OpenOptions::new().write(true).create_new(true).open(&to).map_err(|e| e.to_string())?;
    Ok(to)
}

pub fn devs(paths: &[PathBuf]) -> serde_json::Map<String, Value> {
    use std::os::unix::fs::MetadataExt;
    paths.iter().filter_map(|p| fs::metadata(p).ok().map(|m| (p.to_string_lossy().into_owned(), json!(m.dev().to_string())))).collect()
}

pub fn check_paths(paths: &[PathBuf]) -> serde_json::Map<String, Value> {
    paths.iter().map(|p| {
        let v = match fs::metadata(p) {
            Ok(m) => json!({ "exists": true, "dir": m.is_dir() }),
            Err(_) => json!({ "exists": false, "dir": false }),
        };
        (p.to_string_lossy().into_owned(), v)
    }).collect()
}

pub fn handle(op: &str, req: &Value, st: &State) -> Result<Value, String> {
    match op {
        "ping" => Ok(json!({ "pong": true, "version": VERSION })),
        "list" => {
            let dir = path_arg(req, "path")?;
            let key = Key::parse(req.get("sort").and_then(Value::as_str).unwrap_or("name"));
            let v = list::list(&dir, flag(req, "hidden", false), key, flag(req, "desc", false), flag(req, "foldersFirst", true))?;
            let (free, total) = list::space(&dir).unwrap_or((0, 0));
            Ok(json!({ "path": dir.to_string_lossy(), "entries": v.iter().map(|e| e.json()).collect::<Vec<_>>(), "free": free, "total": total }))
        }
        "stat" => {
            let p = path_arg(req, "path")?;
            Ok(match list::entry(&p) {
                Some(e) => {
                    let mut v = e.json();
                    v["exists"] = true.into();
                    v
                }
                None => json!({ "path": p.to_string_lossy(), "exists": false }),
            })
        }
        "check_paths" => Ok(json!({ "results": check_paths(&paths_arg(req, "paths")) })),
        // the files opened lately (xbel + our own list in `state`), newest first
        "recents" => {
            let state = req.get("state").and_then(Value::as_str).filter(|p| p.starts_with('/')).map(PathBuf::from);
            let xbel = dirs::data_dir().ok_or("no data dir")?.join("recently-used.xbel");
            let limit = req.get("limit").and_then(Value::as_u64).unwrap_or(200) as usize;
            Ok(json!({ "entries": recents::recents(state.as_deref(), &xbel, limit, flag(req, "hidden", false)) }))
        }
        // what one LocalSend device sent us (the shell's worker keeps the history in `state`), newest first
        "received" => {
            let state = path_arg(req, "state")?;
            let fp = req.get("fingerprint").and_then(Value::as_str).filter(|f| !f.is_empty()).ok_or("missing fingerprint")?;
            let limit = req.get("limit").and_then(Value::as_u64).unwrap_or(500) as usize;
            Ok(json!({ "entries": recents::received(&state.join("localsend/history.jsonl"), fp, limit, flag(req, "hidden", false)) }))
        }
        // Files opened `path`: remember it for the Recents list
        "recent_add" => {
            let state = path_arg(req, "state")?;
            let p = path_arg(req, "path")?;
            recents::add(&state, &p.to_string_lossy())?;
            Ok(json!({ "ok": true }))
        }
        "peek" => Ok(peek::peek(&path_arg(req, "path")?, flag(req, "hidden", false))),
        "places" => Ok(places::places()),
        "watch" => {
            let want = req.get("paths").and_then(Value::as_array).map(|a| a.iter().filter_map(Value::as_str).filter(|p| p.starts_with('/')).map(PathBuf::from).collect()).unwrap_or_default();
            Ok(json!({ "watching": st.watch.set(want) }))
        }
        "rename" => {
            let p = path_arg(req, "path")?;
            let name = req.get("name").and_then(Value::as_str).ok_or("missing name")?;
            let to = rename(&p, name)?;
            Ok(json!({ "path": to.to_string_lossy() }))
        }
        "mkdir" => {
            let p = mkdir(&path_arg(req, "path")?, req.get("name").and_then(Value::as_str).unwrap_or("untitled folder"))?;
            Ok(json!({ "path": p.to_string_lossy() }))
        }
        "mkfile" => {
            let p = mkfile(&path_arg(req, "path")?, req.get("name").and_then(Value::as_str).unwrap_or("untitled.txt"))?;
            Ok(json!({ "path": p.to_string_lossy() }))
        }
        // the Trash place: every trash's files/ (home + each disk's own) as one listing; `dirs` are those folders
        "trash_list" => {
            let home = trash::home_trash();
            let dirs = trash::all_files(&home);
            let hidden = flag(req, "hidden", false);
            let mut v = vec![];
            for d in &dirs {
                // a disk trash can go away under us (unmounted): the rest still lists
                if let Ok(mut e) = list::list(d, hidden, list::Key::Name, false, false) {
                    v.append(&mut e);
                }
            }
            let key = Key::parse(req.get("sort").and_then(Value::as_str).unwrap_or("name"));
            list::sort(&mut v, key, flag(req, "desc", false), flag(req, "foldersFirst", true));
            let (free, total) = list::space(&home).unwrap_or((0, 0));
            Ok(json!({ "dirs": dirs.iter().map(|d| d.to_string_lossy()).collect::<Vec<_>>(), "entries": v.iter().map(|e| e.json()).collect::<Vec<_>>(), "free": free, "total": total }))
        }
        // to the trash; each item says where it went so undo can bring it back
        "trash" => {
            let home = trash::home_trash();
            let (mut items, mut errors) = (vec![], vec![]);
            for p in paths_arg(req, "paths") {
                match trash::trash(&p, &home) {
                    Ok(t) => items.push(t.json()),
                    Err(e) => errors.push(json!({ "path": p.to_string_lossy(), "error": e })),
                }
            }
            Ok(json!({ "items": items, "errors": errors }))
        }
        // back out of the trash: [{file, info?, to?}] (without `to`, to where the info file says)
        "restore" => {
            let (mut done, mut errors) = (vec![], vec![]);
            for it in req.get("items").and_then(Value::as_array).cloned().unwrap_or_default() {
                let Some(file) = it.get("file").and_then(Value::as_str).filter(|p| p.starts_with('/')) else { continue };
                let info = it.get("info").and_then(Value::as_str).map(PathBuf::from);
                let to = it.get("to").or(it.get("from")).and_then(Value::as_str).filter(|p| p.starts_with('/')).map(PathBuf::from);
                match trash::restore(Path::new(file), info.as_deref(), to.as_deref()) {
                    Ok(p) => done.push(p.to_string_lossy().into_owned()),
                    Err(e) => errors.push(json!({ "path": file, "error": e })),
                }
            }
            Ok(json!({ "restored": done, "errors": errors }))
        }
        // gone for good (Shift+Delete after the confirm, or emptying from the Trash)
        "delete" => {
            let (mut n, mut errors) = (0, vec![]);
            for p in paths_arg(req, "paths") {
                match trash::delete(&p) {
                    Ok(()) => n += 1,
                    Err(e) => errors.push(json!({ "path": p.to_string_lossy(), "error": e })),
                }
            }
            Ok(json!({ "deleted": n, "errors": errors }))
        }
        // copy / move as a job: {job, mode, items: [{from, to}]} or {job, mode, sources, dest}; answers when done
        "transfer" => {
            let job = req.get("job").and_then(Value::as_u64).ok_or("missing job")?;
            let mode = match req.get("mode").and_then(Value::as_str) {
                Some("move") => Mode::Move,
                _ => Mode::Copy,
            };
            let mut items: Vec<(PathBuf, PathBuf)> = vec![];
            for it in req.get("items").and_then(Value::as_array).cloned().unwrap_or_default() {
                let (Some(f), Some(t)) = (it.get("from").and_then(Value::as_str), it.get("to").and_then(Value::as_str)) else { continue };
                if f.starts_with('/') && t.starts_with('/') {
                    items.push((PathBuf::from(f), PathBuf::from(t)));
                }
            }
            if req.get("dest").is_some() {
                let dest = path_arg(req, "dest")?;
                for f in paths_arg(req, "sources") {
                    if let Some(n) = f.file_name() {
                        items.push((f.clone(), dest.join(n)));
                    }
                }
            }
            if items.is_empty() {
                return Err("nothing to copy".into());
            }
            st.jobs.start(job, mode, items, st.out.clone(), req.get("id").cloned().unwrap_or(Value::Null));
            Ok(Value::Null)
        }
        // compress / extract as a job: {job, kind: "compress" | "extract", paths}; answers when done
        "archive" => {
            let job = req.get("job").and_then(Value::as_u64).ok_or("missing job")?;
            let paths = paths_arg(req, "paths");
            if paths.is_empty() {
                return Err("nothing to do".into());
            }
            let id = req.get("id").cloned().unwrap_or(Value::Null);
            match req.get("kind").and_then(Value::as_str) {
                Some("compress") => st.jobs.spawn(job, st.out.clone(), id, move |ctl, out| crate::archive::compress(job, &paths, ctl, out)),
                Some("extract") => st.jobs.spawn(job, st.out.clone(), id, move |ctl, out| crate::archive::extract(job, &paths, ctl, out)),
                _ => return Err("unknown archive job".into()),
            }
            Ok(Value::Null)
        }
        // media quick actions (tools.rs): {job, action, paths, opts?}; answers when done
        "tools_caps" => Ok(crate::tools::caps()),
        "tools" => {
            let job = req.get("job").and_then(Value::as_u64).ok_or("missing job")?;
            let action = req.get("action").and_then(Value::as_str).ok_or("missing action")?.to_string();
            let paths = paths_arg(req, "paths");
            if paths.is_empty() {
                return Err("nothing to do".into());
            }
            let opts = req.get("opts").cloned().unwrap_or_else(|| json!({}));
            let id = req.get("id").cloned().unwrap_or(Value::Null);
            st.jobs.spawn(job, st.out.clone(), id, move |ctl, out| crate::tools::run(job, &action, &paths, &opts, ctl, out));
            Ok(Value::Null)
        }
        "complete" => Ok(crate::archive::complete(req.get("typed").and_then(Value::as_str).unwrap_or(""), 12)),
        "answer" => {
            let job = req.get("job").and_then(Value::as_u64).ok_or("missing job")?;
            let choice = req.get("choice").and_then(Value::as_str).unwrap_or("skip");
            Ok(json!({ "ok": st.jobs.answer(job, choice, flag(req, "all", false)) }))
        }
        "cancel" => {
            let job = req.get("job").and_then(Value::as_u64).ok_or("missing job")?;
            Ok(json!({ "ok": st.jobs.cancel(job) }))
        }
        // the clipboard: {paths, cut} offers them (clip.rs); clip_get reads what a paste would bring
        "clip_set" => {
            crate::clip::set(&paths_arg(req, "paths"), flag(req, "cut", false))?;
            Ok(json!({}))
        }
        "clip_get" => Ok(crate::clip::get()),
        "clip_clear" => {
            crate::clip::clear();
            Ok(json!({}))
        }
        // which disk each path is on (st_dev, links followed: ~/Downloads may point to another disk). A drop
        // moves within one disk and copies across, as Finder and Nautilus do. Unreadable paths are left out.
        "devs" => Ok(json!({ "devs": devs(&paths_arg(req, "paths")) })),
        // which of these are folders (following links): a drag from another app onto the Favorites
        "dirs" => Ok(json!({ "dirs": paths_arg(req, "paths").iter().map(|p| (p.to_string_lossy().into_owned(), Value::Bool(p.is_dir()))).collect::<serde_json::Map<_, _>>() })),
        // the Favorites, written whole: [{ uri } as read, or { path } for a new pin; label]
        "bookmarks_set" => {
            let items = req.get("items").and_then(Value::as_array).cloned().unwrap_or_default();
            Ok(json!({ "pins": crate::bookmarks::write(&items)? }))
        }
        // recursive search under `path` (search.rs): the reply is just "started"; matches arrive as `search` events
        // carrying `sid`. A newer search or search_cancel ends the old walk.
        "search" => {
            let root = path_arg(req, "path")?;
            if !root.is_dir() {
                return Err("not a folder".into());
            }
            let sid = req.get("sid").and_then(Value::as_u64).ok_or("missing sid")?;
            st.search.start(sid, root, crate::search::Opts::from_req(req), st.out.clone());
            Ok(json!({ "started": true }))
        }
        // ---- Get Info (info.rs)
        "size" => {
            let sid = req.get("sid").and_then(Value::as_u64).ok_or("missing sid")?;
            st.sizer.start(sid, paths_arg(req, "paths"), st.out.clone());
            Ok(json!({ "started": true }))
        }
        "size_cancel" => {
            st.sizer.cancel();
            Ok(json!({}))
        }
        "stat_info" => Ok(crate::info::stat_info(&paths_arg(req, "paths"))),
        "chmod" => {
            let bits = |k: &str| req.get(k).and_then(Value::as_u64).unwrap_or(0) as u32 & 0o777;
            Ok(crate::info::chmod(&paths_arg(req, "paths"), bits("set"), bits("clear")))
        }
        "chmod_put" => Ok(crate::info::chmod_put(req.get("modes").and_then(Value::as_object).ok_or("missing modes")?)),
        "apps" => Ok(crate::info::apps(&paths_arg(req, "paths"))),
        "winrun" => crate::win::run(req, &st.out),
        "runners" => crate::win::runners(req),
        "winrunner" => crate::win::set_runner(req),
        "shortcut" => crate::win::shortcut(req),
        "winkill" => crate::win::winkill(req),
        "pe_info" => crate::win::pe_info(&path_arg(req, "path")?),
        "set_default" => {
            let s = |k: &str| req.get(k).and_then(Value::as_str).unwrap_or("").to_string();
            crate::info::set_default(&s("mime"), &s("app"))
        }
        "search_cancel" => {
            st.search.cancel();
            Ok(json!({}))
        }
        // ---- tags (tags.rs). tags_init {state} loads the index and walks $HOME once; the replies to edits carry
        // `before` (path -> tags, for Undo), `after`, `errors` and the new `counts` (tag -> files)
        "tags_init" => {
            let state = path_arg(req, "state")?;
            let home = dirs::home_dir().ok_or("no home")?;
            Ok(json!({ "counts": crate::tags::init(&state, &home, st.out.clone()) }))
        }
        "tags_counts" => Ok(json!({ "counts": crate::tags::counts() })),
        "tags_edit" => {
            let names = |k: &str| -> Vec<String> { req.get(k).and_then(Value::as_array).map(|a| a.iter().filter_map(Value::as_str).filter_map(crate::tags::clean).collect()).unwrap_or_default() };
            Ok(crate::tags::add_remove(&paths_arg(req, "paths"), &names("add"), &names("remove")))
        }
        // exactly these tags per path: {items: {path: [tags]}} (Undo)
        "tags_put" => {
            let items: Vec<(PathBuf, Vec<String>)> = req.get("items").and_then(Value::as_object).map(|o| o.iter().filter(|(p, _)| p.starts_with('/')).map(|(p, t)| (PathBuf::from(p), t.as_array().map(|a| a.iter().filter_map(Value::as_str).filter_map(crate::tags::clean).collect()).unwrap_or_default())).collect()).unwrap_or_default();
            Ok(crate::tags::put(&items))
        }
        "tags_rename" => {
            let from = req.get("from").and_then(Value::as_str).ok_or("missing from")?;
            let to = req.get("to").and_then(Value::as_str).and_then(crate::tags::clean).ok_or("A tag name can't be empty or hold a comma")?;
            Ok(crate::tags::rename(from, &to))
        }
        "tags_delete" => Ok(crate::tags::delete(req.get("tag").and_then(Value::as_str).ok_or("missing tag")?)),
        // everything with this tag, as listing entries in the folder sort
        "tags_files" => {
            let tag = req.get("tag").and_then(Value::as_str).ok_or("missing tag")?;
            let hidden = flag(req, "hidden", false);
            let mut v: Vec<list::Entry> = crate::tags::tagged(tag).iter().filter_map(|p| list::entry(p)).filter(|e| hidden || !e.hidden).collect();
            let key = Key::parse(req.get("sort").and_then(Value::as_str).unwrap_or("name"));
            list::sort(&mut v, key, flag(req, "desc", false), flag(req, "foldersFirst", true));
            let rows: Vec<Value> = v.iter().map(|e| {
                let mut j = e.json();
                j["parent"] = json!(Path::new(&e.path).parent().map(|p| p.to_string_lossy().into_owned()).unwrap_or_default());
                j
            }).collect();
            Ok(json!({ "entries": rows }))
        }
        // picture sizes (header only) and play lengths (ffprobe, remembered) for the media layouts
        "dims" => Ok(json!({ "dims": crate::media::dims_of(&paths_arg(req, "paths")) })),
        "heads" => Ok(json!({ "heads": peek::heads(&paths_arg(req, "paths")) })),
        "durations" => Ok(json!({ "durations": crate::media::durations(&paths_arg(req, "paths")) })),
        "thumb" => Ok(match st.thumbs.request(req.clone())? {
            Lookup::Ready(t) => json!({ "thumb": t }),
            Lookup::Failed => json!({ "none": true }),
            Lookup::Queued => Value::Null,
        }),
        // a new folder: thumbnails still queued for older ones are dropped
        "thumb_gen" => {
            st.thumbs.set_gen(req.get("gen").and_then(Value::as_u64).unwrap_or(0));
            Ok(json!({}))
        }
        // the Vault (vault.rs): passwords ride in the request, never logged
        "vault_status" => Ok(crate::vault::status()),
        "vault_create" => crate::vault::create(str_of(req, "password")),
        "vault_unlock" => crate::vault::unlock(str_of(req, "password"), str_of(req, "idle")),
        "vault_lock" => crate::vault::lock(),
        "vault_passwd" => crate::vault::passwd(str_of(req, "old"), str_of(req, "password")),
        "vault_adopt" => crate::vault::adopt(&path_arg(req, "from")?),
        "vault_recover" => crate::vault::recover(str_of(req, "key"), str_of(req, "password")),
        _ => Err(format!("unknown op: {op}")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rename_rules() {
        let d = std::env::temp_dir().join(format!("qsf-ren-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        fs::write(d.join("a.txt"), "a").unwrap();
        fs::write(d.join("b.txt"), "b").unwrap();
        assert!(rename(&d.join("a.txt"), "b.txt").is_err());
        assert!(rename(&d.join("a.txt"), "x/y").is_err());
        assert!(rename(&d.join("a.txt"), "..").is_err());
        assert_eq!(rename(&d.join("a.txt"), "c.txt").unwrap(), d.join("c.txt"));
        assert_eq!(fs::read_to_string(d.join("c.txt")).unwrap(), "a");
        assert_eq!(fs::read_to_string(d.join("b.txt")).unwrap(), "b");
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn devs_follow_links() {
        let d = std::env::temp_dir().join(format!("qsf-dev-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(d.join("a")).unwrap();
        std::os::unix::fs::symlink("/proc", d.join("l")).unwrap();
        let m = devs(&[d.join("a"), d.join("l"), d.join("missing")]);
        assert_eq!(m.len(), 2);
        // /proc is its own filesystem: the link reports where it leads
        assert_ne!(m[&d.join("a").to_string_lossy().into_owned()], m[&d.join("l").to_string_lossy().into_owned()]);
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn mkfile_rules() {
        let d = std::env::temp_dir().join(format!("qsf-mkf-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        let a = mkfile(&d, "untitled.txt").unwrap();
        assert_eq!(a, d.join("untitled.txt"));
        assert!(a.is_file());
        let b = mkfile(&d, "untitled.txt").unwrap();
        assert_eq!(b, d.join("untitled 2.txt"));
        assert!(b.is_file());
        assert!(mkfile(&d, "a/b").is_err());
        assert!(mkfile(&d, "..").is_err());
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn check_paths_rules() {
        let d = std::env::temp_dir().join(format!("qsf-chk-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(d.join("sub")).unwrap();
        fs::write(d.join("f.txt"), "hi").unwrap();
        let sub = d.join("sub");
        let file = d.join("f.txt");
        let miss = d.join("nope");
        let m = check_paths(&[sub.clone(), file.clone(), miss.clone()]);
        assert_eq!(m[&sub.to_string_lossy().into_owned()], json!({ "exists": true, "dir": true }));
        assert_eq!(m[&file.to_string_lossy().into_owned()], json!({ "exists": true, "dir": false }));
        assert_eq!(m[&miss.to_string_lossy().into_owned()], json!({ "exists": false, "dir": false }));
        fs::remove_dir_all(&d).unwrap();
    }
}
