//! The user's Favorites: GTK's bookmarks file ($XDG_CONFIG_HOME/gtk-3.0/bookmarks), so GTK file dialogs and
//! Nautilus see the same pins. One bookmark per line: a URI (percent-encoded), then optionally one space and a
//! label (which may hold spaces); GTK splits at the first space (gtkbookmarksmanager.c). Lines that aren't
//! local folders (sftp://, smb://, ...) are kept as they are when the file is written back.

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::mpsc::{channel, RecvTimeoutError};
use std::sync::Mutex;
use std::time::Duration;

use notify::{RecommendedWatcher, RecursiveMode, Watcher};
use serde_json::{json, Value};

use crate::proto::Out;

pub fn file() -> PathBuf {
    dirs::config_dir().unwrap_or_else(|| PathBuf::from("/")).join("gtk-3.0/bookmarks")
}

/// file:///a%20b -> /a b (None for other schemes and hosts)
pub fn path_of(uri: &str) -> Option<String> {
    let rest = uri.strip_prefix("file://")?;
    let rest = rest.strip_prefix("localhost").unwrap_or(rest);
    if !rest.starts_with('/') {
        return None;
    }
    let b = rest.as_bytes();
    let hex = |c: u8| (c as char).to_digit(16).map(|d| d as u8);
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'%' && i + 2 < b.len() {
            if let (Some(h), Some(l)) = (hex(b[i + 1]), hex(b[i + 2])) {
                out.push(h * 16 + l);
                i += 3;
                continue;
            }
        }
        out.push(b[i]);
        i += 1;
    }
    let p = String::from_utf8(out).ok()?;
    let t = p.trim_end_matches('/');
    Some(if t.is_empty() { "/".into() } else { t.into() })
}

/// /a b -> file:///a%20b, escaping like g_file_get_uri (unreserved and the path's allowed reserved characters stay)
pub fn uri_of(path: &str) -> String {
    let mut s = String::from("file://");
    for &c in path.as_bytes() {
        if c.is_ascii_alphanumeric() || b"-._~!$&'()*+,;=:@/".contains(&c) {
            s.push(c as char);
        } else {
            s.push_str(&format!("%{c:02X}"));
        }
    }
    s
}

/// [{ uri, label, path (null when not a local file), name, exists }]
pub fn parse(text: &str) -> Vec<Value> {
    text.lines()
        .map(|l| l.trim_end_matches('\r'))
        .filter(|l| !l.is_empty())
        .map(|l| {
            let (uri, label) = match l.split_once(' ') {
                Some((u, lb)) => (u, lb),
                None => (l, ""),
            };
            let path = path_of(uri);
            let name = if !label.is_empty() {
                label.to_string()
            } else {
                match &path {
                    Some(p) if p == "/" => "/".into(),
                    Some(p) => p.rsplit('/').next().unwrap_or(p).to_string(),
                    None => uri.to_string(),
                }
            };
            let exists = path.as_deref().map(|p| Path::new(p).is_dir()).unwrap_or(false);
            json!({ "uri": uri, "label": label, "path": path, "name": name, "exists": exists })
        })
        .collect()
}

pub fn read() -> Vec<Value> {
    parse(&fs::read_to_string(file()).unwrap_or_default())
}

/// The lines for `items` ({ uri } kept as is, or { path } for a new pin; optional label)
pub fn render(items: &[Value]) -> String {
    let mut s = String::new();
    for it in items {
        let uri = match (it.get("uri").and_then(Value::as_str), it.get("path").and_then(Value::as_str)) {
            (Some(u), _) if !u.is_empty() => u.to_string(),
            (_, Some(p)) if p.starts_with('/') => uri_of(p),
            _ => continue,
        };
        // a label can't hold a line break
        let label = it.get("label").and_then(Value::as_str).unwrap_or("").replace(['\n', '\r'], " ");
        let label = label.trim();
        s.push_str(&uri);
        if !label.is_empty() {
            s.push(' ');
            s.push_str(label);
        }
        s.push('\n');
    }
    s
}

/// Write the whole list (atomically: a temp file next to it, then a rename; a symlinked file is written
/// through to its target)
pub fn write(items: &[Value]) -> Result<Vec<Value>, String> {
    let f = file();
    let target = fs::canonicalize(&f).unwrap_or(f.clone());
    let dir = target.parent().ok_or("no folder")?;
    fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    let tmp = dir.join(".bookmarks.qs-files");
    fs::write(&tmp, render(items)).map_err(|e| e.to_string())?;
    fs::rename(&tmp, &target).map_err(|e| e.to_string())?;
    WATCH.lock().unwrap().as_ref().map(|w| w.rearm());
    Ok(read())
}

/// Follow the file (another app pinning, or our own write): {"event":"bookmarks"} after 150 ms of quiet
struct Watched {
    w: Mutex<RecommendedWatcher>,
    dir: Mutex<Option<PathBuf>>,
}
impl Watched {
    // watch gtk-3.0 once it exists (else the config folder, to see it appear)
    fn rearm(&self) {
        let f = file();
        let want = f.parent().filter(|d| d.is_dir()).map(Path::to_path_buf).or_else(|| dirs::config_dir());
        let mut dir = self.dir.lock().unwrap();
        if *dir == want {
            return;
        }
        let mut w = self.w.lock().unwrap();
        if let Some(old) = dir.take() {
            let _ = w.unwatch(&old);
        }
        if let Some(d) = &want {
            if w.watch(d, RecursiveMode::NonRecursive).is_ok() {
                *dir = want;
            }
        }
    }
}
static WATCH: Mutex<Option<Watched>> = Mutex::new(None);

pub fn watch(out: Out) {
    let (tx, rx) = channel::<notify::Event>();
    let Ok(w) = notify::recommended_watcher(move |ev: notify::Result<notify::Event>| {
        if let Ok(e) = ev {
            let _ = tx.send(e);
        }
    }) else {
        return;
    };
    let watched = Watched { w: Mutex::new(w), dir: Mutex::new(None) };
    watched.rearm();
    *WATCH.lock().unwrap() = Some(watched);
    let hits = |e: &notify::Event| !matches!(e.kind, notify::EventKind::Access(_)) && e.paths.iter().any(|p| p.file_name().is_some_and(|n| n == "bookmarks" || n == "gtk-3.0"));
    std::thread::spawn(move || loop {
        let Ok(first) = rx.recv() else { return };
        let mut hit = hits(&first);
        loop {
            match rx.recv_timeout(Duration::from_millis(150)) {
                Ok(e) => hit |= hits(&e),
                Err(RecvTimeoutError::Timeout) => break,
                Err(RecvTimeoutError::Disconnected) => return,
            }
        }
        if hit {
            WATCH.lock().unwrap().as_ref().map(|w| w.rearm());
            out.event("bookmarks", json!({}));
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trip() {
        let t = "file:///home/me/My%20Stuff Stuff and more\nsftp://host/x Server\nfile:///home/me/plain\n\nfile:///\n";
        let v = parse(t);
        assert_eq!(v.len(), 4);
        assert_eq!(v[0]["path"], "/home/me/My Stuff");
        assert_eq!(v[0]["name"], "Stuff and more");
        assert_eq!(v[1]["path"], Value::Null);
        assert_eq!(v[2]["name"], "plain");
        assert_eq!(v[3]["path"], "/");
        assert_eq!(render(&v), "file:///home/me/My%20Stuff Stuff and more\nsftp://host/x Server\nfile:///home/me/plain\nfile:///\n");
    }

    #[test]
    fn escapes() {
        assert_eq!(uri_of("/a b/100%/日本"), "file:///a%20b/100%25/%E6%97%A5%E6%9C%AC");
        assert_eq!(path_of(&uri_of("/a b/100%/日本#?")).unwrap(), "/a b/100%/日本#?");
        assert_eq!(path_of("file://localhost/x%20y").unwrap(), "/x y");
        assert_eq!(path_of("smb://h/x"), None);
        let new = render(&[json!({ "path": "/x y", "label": "  Two\nlines " })]);
        assert_eq!(new, "file:///x%20y Two lines\n");
    }

    #[test]
    fn write_keeps_links_and_other_lines() {
        let _g = crate::ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let root = std::env::temp_dir().join(format!("qsf-bm-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(root.join("cfg/gtk-3.0")).unwrap();
        fs::create_dir_all(root.join("real")).unwrap();
        fs::write(root.join("real/bookmarks"), "sftp://h/x Server\n").unwrap();
        std::os::unix::fs::symlink(root.join("real/bookmarks"), root.join("cfg/gtk-3.0/bookmarks")).unwrap();
        let old = std::env::var("XDG_CONFIG_HOME").ok();
        std::env::set_var("XDG_CONFIG_HOME", root.join("cfg"));
        let mut items = read();
        items.insert(0, json!({ "path": root.join("real").to_string_lossy(), "label": "" }));
        let back = write(&items).unwrap();
        match old {
            Some(o) => std::env::set_var("XDG_CONFIG_HOME", o),
            None => std::env::remove_var("XDG_CONFIG_HOME"),
        }
        assert!(fs::symlink_metadata(root.join("cfg/gtk-3.0/bookmarks")).unwrap().file_type().is_symlink());
        assert_eq!(back.len(), 2);
        assert_eq!(back[0]["name"], "real");
        assert_eq!(back[0]["exists"], true);
        assert!(fs::read_to_string(root.join("real/bookmarks")).unwrap().ends_with("sftp://h/x Server\n"));
        let _ = fs::remove_dir_all(&root);
    }
}
