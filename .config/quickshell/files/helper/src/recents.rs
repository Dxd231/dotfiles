//! Recents: the files opened lately, newest first. Two sources are merged: the freedesktop
//! `recently-used.xbel` that GTK apps and file managers keep, and a small list of our own
//! (`<state>/files-recents.json`, path → time) for what Files itself opened, since many openers (mpv, a
//! terminal) never write the xbel. Folders, missing files and anything under a dot folder or the trash
//! are left out.

use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use serde_json::{json, Value};

use crate::list;

const KEEP: usize = 300;

fn xml_unescape(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut rest = s;
    while let Some(i) = rest.find('&') {
        out.push_str(&rest[..i]);
        rest = &rest[i..];
        let Some(end) = rest.find(';') else { break };
        let ent = &rest[1..end];
        match ent {
            "amp" => out.push('&'),
            "lt" => out.push('<'),
            "gt" => out.push('>'),
            "quot" => out.push('"'),
            "apos" => out.push('\''),
            _ => {
                let code = ent.strip_prefix("#x").and_then(|h| u32::from_str_radix(h, 16).ok()).or_else(|| ent.strip_prefix('#').and_then(|d| d.parse().ok()));
                match code.and_then(char::from_u32) {
                    Some(c) => out.push(c),
                    None => out.push_str(&rest[..=end]),
                }
            }
        }
        rest = &rest[end + 1..];
    }
    out.push_str(rest);
    out
}

fn percent_decode(s: &str) -> Option<String> {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'%' {
            let h = std::str::from_utf8(b.get(i + 1..i + 3)?).ok()?;
            out.push(u8::from_str_radix(h, 16).ok()?);
            i += 3;
        } else {
            out.push(b[i]);
            i += 1;
        }
    }
    String::from_utf8(out).ok()
}

/// `2026-10-17T12:24:56.006434Z` → unix seconds (UTC; the xbel writes Z times)
fn iso_secs(s: &str) -> Option<i64> {
    let (date, time) = s.split_once('T')?;
    let mut d = date.split('-').map(|x| x.parse::<i64>());
    let (y, m, day) = (d.next()?.ok()?, d.next()?.ok()?, d.next()?.ok()?);
    let time = time.trim_end_matches('Z');
    let time = time.split(['.', '+']).next()?;
    let mut t = time.split(':').map(|x| x.parse::<i64>());
    let (hh, mm, ss) = (t.next()?.ok()?, t.next()?.ok()?, t.next()?.ok()?);
    // days since the epoch (Howard Hinnant's civil-from-days, inverted)
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + day - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146097 + doe - 719468;
    Some(days * 86400 + hh * 3600 + mm * 60 + ss)
}

fn attr<'a>(tag: &'a str, name: &str) -> Option<&'a str> {
    let key = format!(" {name}=\"");
    let i = tag.find(&key)? + key.len();
    let j = tag[i..].find('"')?;
    Some(&tag[i..i + j])
}

/// (path, opened) for every file:// bookmark of an xbel document
pub fn parse_xbel(text: &str) -> Vec<(String, i64)> {
    let mut out = Vec::new();
    let mut rest = text;
    while let Some(i) = rest.find("<bookmark ") {
        rest = &rest[i..];
        let Some(end) = rest.find('>') else { break };
        let tag = &rest[..end];
        rest = &rest[end..];
        let Some(href) = attr(tag, "href").map(xml_unescape) else { continue };
        let Some(path) = href.strip_prefix("file://").and_then(percent_decode) else { continue };
        let t = ["modified", "visited", "added"].iter().filter_map(|k| attr(tag, k).and_then(iso_secs)).max().unwrap_or(0);
        out.push((path, t));
    }
    out
}

fn own_file(state: &Path) -> PathBuf {
    state.join("files-recents.json")
}

fn read_own(state: &Path) -> HashMap<String, i64> {
    fs::read_to_string(own_file(state))
        .ok()
        .and_then(|s| serde_json::from_str::<HashMap<String, i64>>(&s).ok())
        .unwrap_or_default()
}

fn now() -> i64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0)
}

/// Note that Files opened `path` just now. Keeps the newest KEEP.
pub fn add(state: &Path, path: &str) -> Result<(), String> {
    if !path.starts_with('/') {
        return Err("not an absolute path".into());
    }
    // the Vault's files are never noted
    if crate::vault::inside_str(path) {
        return Ok(());
    }
    let mut m = read_own(state);
    m.insert(path.to_string(), now());
    if m.len() > KEEP {
        let mut v: Vec<(String, i64)> = m.into_iter().collect();
        v.sort_by(|a, b| b.1.cmp(&a.1));
        v.truncate(KEEP);
        m = v.into_iter().collect();
    }
    fs::create_dir_all(state).map_err(|e| e.to_string())?;
    // write beside, then rename, so a reader never sees half a file
    let tmp = state.join(format!("files-recents.json.{}", std::process::id()));
    fs::write(&tmp, serde_json::to_string(&m).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?;
    fs::rename(&tmp, own_file(state)).map_err(|e| e.to_string())
}

fn skip(path: &str, trash_dirs: &[String]) -> bool {
    // the Vault: other apps may have noted its files (recently-used.xbel); they don't show
    if crate::vault::inside_str(path) {
        return true;
    }
    if trash_dirs.iter().any(|t| path.starts_with(t.as_str())) {
        return true;
    }
    // anything under a dot folder (caches, configs) is not something the user opened; the home folder's own
    // place on disk doesn't count
    let rel = dirs::home_dir().and_then(|h| path.strip_prefix(&format!("{}/", h.to_string_lossy().trim_end_matches('/'))).map(str::to_string)).unwrap_or_else(|| path.to_string());
    rel.split('/').any(|c| c.starts_with('.'))
}

/// Merge the two sources into `limit` listing entries, newest opened first. `entry.mtime` is the time it was
/// opened (what the Recents list sorts and shows); `modified` keeps the file's own. `parent` is its folder.
pub fn recents(state: Option<&Path>, xbel: &Path, limit: usize, hidden: bool) -> Vec<Value> {
    let mut at: HashMap<String, i64> = HashMap::new();
    if let Ok(text) = fs::read_to_string(xbel) {
        for (p, t) in parse_xbel(&text) {
            let e = at.entry(p).or_insert(0);
            *e = (*e).max(t);
        }
    }
    if let Some(s) = state {
        for (p, t) in read_own(s) {
            let e = at.entry(p).or_insert(0);
            *e = (*e).max(t);
        }
    }
    let trash_dirs: Vec<String> = dirs::data_dir().map(|d| vec![d.join("Trash").to_string_lossy().into_owned() + "/"]).unwrap_or_default();
    let mut v: Vec<(String, i64)> = at.into_iter().filter(|(p, _)| p.starts_with('/') && !skip(p, &trash_dirs)).collect();
    v.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    let mut out = Vec::new();
    for (p, t) in v {
        if out.len() >= limit {
            break;
        }
        let Some(e) = list::entry(Path::new(&p)) else { continue };
        if e.dir || (e.hidden && !hidden) {
            continue;
        }
        let mut j = e.json();
        j["modified"] = json!(e.mtime);
        j["mtime"] = json!(t);
        j["parent"] = json!(Path::new(&p).parent().map(|d| d.to_string_lossy().into_owned()).unwrap_or_default());
        out.push(j);
    }
    out
}

/// What one LocalSend device sent us (`<state>/localsend/history.jsonl`, a line per finished receive:
/// {fingerprint, alias, at, paths}, written by the shell's scripts/localsend.py), newest first. `entry.mtime` is
/// when it arrived; `modified` keeps the file's own. Folders stay (a sent folder lands as one); what has since
/// been moved or deleted is left out.
pub fn received(history: &Path, fingerprint: &str, limit: usize, hidden: bool) -> Vec<Value> {
    let mut at: HashMap<String, i64> = HashMap::new();
    if let Ok(text) = fs::read_to_string(history) {
        for line in text.lines() {
            let Ok(v) = serde_json::from_str::<Value>(line) else { continue };
            if v.get("fingerprint").and_then(Value::as_str) != Some(fingerprint) {
                continue;
            }
            let t = v.get("at").and_then(Value::as_i64).unwrap_or(0);
            for p in v.get("paths").and_then(Value::as_array).into_iter().flatten().filter_map(Value::as_str) {
                let e = at.entry(p.to_string()).or_insert(0);
                *e = (*e).max(t);
            }
        }
    }
    let mut v: Vec<(String, i64)> = at.into_iter().filter(|(p, _)| p.starts_with('/')).collect();
    v.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    let mut out = Vec::new();
    for (p, t) in v {
        if out.len() >= limit {
            break;
        }
        let Some(e) = list::entry(Path::new(&p)) else { continue };
        if e.hidden && !hidden {
            continue;
        }
        let mut j = e.json();
        j["modified"] = json!(e.mtime);
        j["mtime"] = json!(t);
        j["parent"] = json!(Path::new(&p).parent().map(|d| d.to_string_lossy().into_owned()).unwrap_or_default());
        out.push(j);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn xbel_hrefs_and_times() {
        let doc = r#"<?xml version="1.0"?><xbel>
  <bookmark href="file:///home/me/A%20b%26c.txt" added="2026-06-17T14:38:10.872728Z" modified="2026-10-17T12:24:56.006434Z" visited="2026-06-17T14:38:10.872728Z">
  </bookmark>
  <bookmark href="file:///x&amp;y/z.png" added="2026-01-01T00:00:00Z" modified="2026-01-01T00:00:10Z" visited="2026-01-01T00:00:05Z"></bookmark>
  <bookmark href="https://example.com/" added="2026-01-01T00:00:00Z"></bookmark>
</xbel>"#;
        let v = parse_xbel(doc);
        assert_eq!(v.len(), 2);
        assert_eq!(v[0].0, "/home/me/A b&c.txt");
        assert_eq!(v[1].0, "/x&y/z.png");
        assert_eq!(iso_secs("1970-01-02T00:00:00Z"), Some(86400));
        assert_eq!(iso_secs("2026-10-17T12:24:56.006434Z"), Some(1792239896));
        assert_eq!(v[1].1, iso_secs("2026-01-01T00:00:10Z").unwrap());
    }

    #[test]
    fn merged_newest_first_without_dirs_and_dots() {
        let d = std::env::temp_dir().join(format!("qsf-rec-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(d.join("sub")).unwrap();
        fs::create_dir_all(d.join(".cache")).unwrap();
        for n in ["a.txt", "b.txt", "sub/c.txt", ".cache/d.txt"] {
            fs::write(d.join(n), "x").unwrap();
        }
        let xbel = d.join("r.xbel");
        let href = |n: &str| format!("file://{}/{}", d.to_string_lossy(), n);
        fs::write(
            &xbel,
            format!(
                "<xbel><bookmark href=\"{}\" modified=\"2026-01-01T00:00:00Z\"></bookmark><bookmark href=\"{}\" modified=\"2026-01-03T00:00:00Z\"></bookmark><bookmark href=\"{}\" modified=\"2026-01-04T00:00:00Z\"></bookmark><bookmark href=\"{}\" modified=\"2026-01-05T00:00:00Z\"></bookmark><bookmark href=\"{}\" modified=\"2026-01-06T00:00:00Z\"></bookmark></xbel>",
                href("a.txt"), href("sub/c.txt"), href("sub"), href(".cache/d.txt"), href("gone.txt")
            ),
        )
        .unwrap();
        // our own list: b.txt opened after everything in the xbel, and a.txt again
        add(&d, &format!("{}/b.txt", d.to_string_lossy())).unwrap();
        let v = recents(Some(&d), &xbel, 10, false);
        let names: Vec<&str> = v.iter().map(|e| e["name"].as_str().unwrap()).collect();
        assert_eq!(names, ["b.txt", "c.txt", "a.txt"]);
        assert_eq!(v[1]["parent"].as_str().unwrap(), d.join("sub").to_string_lossy());
        assert_eq!(recents(None, &xbel, 1, false).len(), 1);
        fs::remove_dir_all(&d).unwrap();
    }
    #[test]
    fn received_by_device_newest_first() {
        let d = std::env::temp_dir().join(format!("qsf-recv-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(d.join("pics")).unwrap();
        for n in ["a.txt", "b.txt", "pics/c.png"] {
            fs::write(d.join(n), "x").unwrap();
        }
        let p = |n: &str| d.join(n).to_string_lossy().into_owned();
        let h = d.join("history.jsonl");
        let line = |fp: &str, at: i64, ps: &[String]| json!({ "fingerprint": fp, "alias": "x", "at": at, "paths": ps }).to_string();
        fs::write(&h, [
            line("AA", 10, &[p("a.txt")]),
            line("BB", 20, &[p("b.txt")]),
            "not json".to_string(),
            line("AA", 30, &[p("pics"), p("gone.txt")]),
        ].join("\n")).unwrap();
        let v = received(&h, "AA", 10, false);
        let names: Vec<&str> = v.iter().map(|e| e["name"].as_str().unwrap()).collect();
        assert_eq!(names, ["pics", "a.txt"]);
        assert_eq!(v[0]["mtime"].as_i64(), Some(30));
        assert!(received(&h, "CC", 10, false).is_empty());
        assert!(received(&d.join("nope"), "AA", 10, false).is_empty());
        fs::remove_dir_all(&d).unwrap();
    }
}
