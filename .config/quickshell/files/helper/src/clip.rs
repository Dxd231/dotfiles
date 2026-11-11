//! The Wayland clipboard for files (wl-clipboard-rs). Copy/cut offers the paths the way GNOME apps
//! read them (`x-special/gnome-copied-files`: "copy" or "cut", then one URI per line), plus
//! `text/uri-list` for browsers and chats and plain paths for text fields. The library serves pastes from
//! its own thread until something else is copied, so the clipboard lasts as long as this helper does.

use std::io::Read;
use std::path::{Path, PathBuf};

use serde_json::{json, Value};
use wl_clipboard_rs::{copy, paste};

use crate::thumbs::uri;
use crate::trash;

const GNOME: &str = "x-special/gnome-copied-files";

/// The three payloads for `paths`: gnome-copied-files, uri-list, plain text.
pub fn payloads(paths: &[PathBuf], cut: bool) -> (String, String, String) {
    let uris: Vec<String> = paths.iter().map(|p| uri(p)).collect();
    let gnome = format!("{}\n{}", if cut { "cut" } else { "copy" }, uris.join("\n"));
    let list = uris.iter().map(|u| format!("{u}\r\n")).collect::<String>();
    let text = paths.iter().map(|p| p.to_string_lossy().into_owned()).collect::<Vec<_>>().join("\n");
    (gnome, list, text)
}

pub fn set(paths: &[PathBuf], cut: bool) -> Result<(), String> {
    if paths.is_empty() {
        return Err("nothing to copy".into());
    }
    let (gnome, list, text) = payloads(paths, cut);
    let src = |s: String, m: &str| copy::MimeSource { source: copy::Source::Bytes(s.into_bytes().into_boxed_slice()), mime_type: copy::MimeType::Specific(m.into()) };
    copy::Options::new()
        .copy_multi(vec![src(gnome, GNOME), src(list, "text/uri-list"), src(text, "text/plain;charset=utf-8")])
        .map_err(|e| e.to_string())
}

/// Empty the clipboard (after a cut has been pasted, as Nautilus does).
pub fn clear() {
    let _ = copy::clear(copy::ClipboardType::Regular, copy::Seat::All);
}

fn read(mime: &str) -> Option<String> {
    let (mut pipe, _) = paste::get_contents(paste::ClipboardType::Regular, paste::Seat::Unspecified, paste::MimeType::Specific(mime)).ok()?;
    let mut s = String::new();
    pipe.read_to_string(&mut s).ok()?;
    Some(s)
}

/// file:// URI → path (other schemes are left out)
fn from_uri(u: &str) -> Option<PathBuf> {
    let rest = u.trim().strip_prefix("file://")?;
    // file://host/path: only the local host
    let rest = if rest.starts_with('/') { rest } else { &rest[rest.find('/')?..] };
    Some(trash::decode(rest))
}

/// Parse a gnome-copied-files or uri-list payload: (cut, paths).
pub fn parse(s: &str, gnome: bool) -> (bool, Vec<PathBuf>) {
    let mut lines = s.lines().map(str::trim).filter(|l| !l.is_empty());
    let mut cut = false;
    if gnome {
        match lines.next() {
            Some("cut") => cut = true,
            Some("copy") => {}
            Some(l) => return (false, from_uri(l).into_iter().chain(lines.filter_map(from_uri)).collect()),
            None => return (false, vec![]),
        }
    }
    (cut, lines.filter(|l| !l.starts_with('#')).filter_map(from_uri).collect())
}

/// What a paste would bring: {mode: "copy"|"cut", paths} (paths empty when there are no files).
pub fn get() -> Value {
    let (cut, paths) = match read(GNOME) {
        Some(s) => parse(&s, true),
        None => read("text/uri-list").map(|s| parse(&s, false)).unwrap_or((false, vec![])),
    };
    let paths: Vec<String> = paths.iter().filter(|p| Path::new(p).is_absolute()).map(|p| p.to_string_lossy().into_owned()).collect();
    json!({ "mode": if cut { "cut" } else { "copy" }, "paths": paths })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn round_trip() {
        let p = vec![PathBuf::from("/tmp/a b/ü.txt"), PathBuf::from("/tmp/x%y")];
        let (g, l, t) = payloads(&p, true);
        assert!(g.starts_with("cut\nfile:///tmp/a%20b/"));
        assert_eq!(parse(&g, true), (true, p.clone()));
        assert_eq!(parse(&l, false), (false, p.clone()));
        assert_eq!(t, "/tmp/a b/ü.txt\n/tmp/x%y");
        // a uri-list with a comment and a host, and a gnome payload without the verb line
        assert_eq!(parse("# c\r\nfile://localhost/tmp/q\r\nhttps://x\r\n", false).1, vec![PathBuf::from("/tmp/q")]);
        assert_eq!(parse("file:///tmp/q", true), (false, vec![PathBuf::from("/tmp/q")]));
    }
}
