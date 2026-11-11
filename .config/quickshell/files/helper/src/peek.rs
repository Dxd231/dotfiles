//! What the preview pane and Quick Look show beside the picture: the facts about one path (kind, size,
//! dates, permissions, owner, picture size) and a look inside it (a text file's first 4 KB, a folder's
//! first entries). Cheap enough to answer on the main thread: one stat, a header read, one read_dir.

use std::fs;
use std::io::Read;
use std::os::unix::fs::{MetadataExt, PermissionsExt};
use std::path::Path;
use std::time::UNIX_EPOCH;

use serde_json::{json, Value};

use crate::list;

const TEXT_BYTES: usize = 4096;
const DIR_ENTRIES: usize = 20;
/// how many entries a folder's preview grid gets in full (path, kind, mtime for their thumbnails)
const DIR_ITEMS: usize = 12;
/// a text tile's page: enough for its first lines
const HEAD_BYTES: usize = 512;

/// "rwxr-xr-x"
fn mode_string(mode: u32) -> String {
    let mut s = String::with_capacity(9);
    for shift in [6, 3, 0] {
        let b = (mode >> shift) & 7;
        s.push(if b & 4 != 0 { 'r' } else { '-' });
        s.push(if b & 2 != 0 { 'w' } else { '-' });
        s.push(if b & 1 != 0 { 'x' } else { '-' });
    }
    s
}

pub fn user_name(uid: u32) -> String {
    let mut pw: libc::passwd = unsafe { std::mem::zeroed() };
    let mut out: *mut libc::passwd = std::ptr::null_mut();
    let mut buf = vec![0 as libc::c_char; 4096];
    let ok = unsafe { libc::getpwuid_r(uid, &mut pw, buf.as_mut_ptr(), buf.len(), &mut out) } == 0 && !out.is_null();
    if ok {
        unsafe { std::ffi::CStr::from_ptr(pw.pw_name) }.to_string_lossy().into_owned()
    } else {
        uid.to_string()
    }
}

/// the first 4 KB when it reads as text (no NUL, valid UTF-8 up to a character cut at the end)
fn text_head(path: &Path) -> Option<(String, bool)> {
    head_of(path, TEXT_BYTES)
}

fn head_of(path: &Path, bytes: usize) -> Option<(String, bool)> {
    let mut f = fs::File::open(path).ok()?;
    let mut buf = vec![0u8; bytes + 1];
    let mut n = 0;
    while n < buf.len() {
        match f.read(&mut buf[n..]) {
            Ok(0) => break,
            Ok(k) => n += k,
            Err(_) => return None,
        }
    }
    let more = n > bytes;
    let b = &buf[..n.min(bytes)];
    if b.contains(&0) {
        return None;
    }
    match std::str::from_utf8(b) {
        Ok(s) => Some((s.to_string(), more)),
        // a multi-byte character cut by the edge is fine; anything earlier isn't text
        Err(e) if more && e.error_len().is_none() => Some((String::from_utf8_lossy(&b[..e.valid_up_to()]).into_owned(), more)),
        Err(_) => None,
    }
}

/// a folder's item count, its first entries, folders first (a folder's name ends in /), and the first
/// DIR_ITEMS of them in full for a preview grid
fn dir_head(path: &Path, hidden: bool) -> (usize, Vec<String>, Vec<Value>) {
    let Ok(v) = list::list(path, hidden, list::Key::parse("name"), false, true) else { return (0, vec![], vec![]) };
    let names = v.iter().take(DIR_ENTRIES).map(|e| if e.dir { format!("{}/", e.name) } else { e.name.clone() }).collect();
    let items = v.iter().take(DIR_ITEMS).map(list::Entry::json).collect();
    (v.len(), names, items)
}

/// text tiles' pages: the first HEAD_BYTES of each path that reads as text (others are left out)
pub fn heads(paths: &[std::path::PathBuf]) -> serde_json::Map<String, Value> {
    paths
        .iter()
        .filter(|p| p.is_file())
        .filter_map(|p| head_of(p, HEAD_BYTES).map(|(t, _)| (p.to_string_lossy().into_owned(), Value::from(t))))
        .collect()
}

pub fn peek(path: &Path, hidden: bool) -> Value {
    let Some(e) = list::entry(path) else { return json!({ "path": path.to_string_lossy(), "exists": false }) };
    let mut v = e.json();
    v["exists"] = true.into();
    let meta = fs::metadata(path).or_else(|_| fs::symlink_metadata(path));
    if let Ok(m) = &meta {
        v["mode"] = mode_string(m.permissions().mode()).into();
        v["owner"] = user_name(m.uid()).into();
        v["writable"] = (unsafe { libc::access(std::ffi::CString::new(path.as_os_str().as_encoded_bytes()).unwrap_or_default().as_ptr(), libc::W_OK) } == 0).into();
        if let Some(c) = m.created().ok().and_then(|t| t.duration_since(UNIX_EPOCH).ok()) {
            v["created"] = c.as_secs().into();
        }
    }
    if e.link {
        if let Ok(t) = fs::read_link(path) {
            v["target"] = t.to_string_lossy().into();
        }
    }
    if e.dir {
        let (count, entries, items) = dir_head(path, hidden);
        v["count"] = count.into();
        v["entries"] = entries.into();
        v["items"] = items.into();
    } else if e.kind == "image" {
        if let Ok((w, h)) = image::image_dimensions(path) {
            v["width"] = w.into();
            v["height"] = h.into();
        }
    } else if matches!(e.kind, "text" | "code" | "file") {
        if let Some((t, more)) = text_head(path) {
            v["text"] = t.into();
            v["more"] = more.into();
        }
    }
    v
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn peeks() {
        let d = std::env::temp_dir().join(format!("qsf-peek-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(d.join("sub")).unwrap();
        fs::write(d.join("a.txt"), "hello\n").unwrap();
        fs::write(d.join("bin.dat"), [0u8, 1, 2]).unwrap();
        // a 3-byte character straddling the 4 KB edge
        let mut long = "x".repeat(TEXT_BYTES - 1);
        long.push('日');
        fs::write(d.join("long.txt"), &long).unwrap();
        image::RgbaImage::new(30, 20).save(d.join("p.png")).unwrap();

        let v = peek(&d.join("a.txt"), false);
        assert_eq!(v["text"], "hello\n");
        assert_eq!(v["more"], false);
        assert_eq!(v["mode"].as_str().unwrap().len(), 9);
        assert!(peek(&d.join("bin.dat"), false).get("text").is_none());
        let v = peek(&d.join("long.txt"), false);
        assert_eq!(v["more"], true);
        assert_eq!(v["text"].as_str().unwrap().len(), TEXT_BYTES - 1);
        let v = peek(&d.join("p.png"), false);
        assert_eq!((v["width"].as_u64(), v["height"].as_u64()), (Some(30), Some(20)));
        let v = peek(&d, false);
        assert_eq!(v["count"], 5);
        assert_eq!(v["entries"][0], "sub/");
        assert_eq!(v["items"][0]["dir"], true);
        assert_eq!(v["items"].as_array().unwrap().len(), 5);
        let h = heads(&[d.join("a.txt"), d.join("bin.dat"), d.join("sub")]);
        assert_eq!(h.len(), 1);
        assert_eq!(h[&d.join("a.txt").to_string_lossy().into_owned()], "hello\n");
        assert_eq!(peek(&d.join("nope"), false)["exists"], false);
        let _ = fs::remove_dir_all(&d);
    }

    #[test]
    fn modes() {
        assert_eq!(mode_string(0o754), "rwxr-xr--");
    }
}
