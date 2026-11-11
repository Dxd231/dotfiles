//! Facts the media layouts need: picture sizes (the justified picture grid keeps aspect ratios) and play
//! lengths (the duration pill on video and music tiles). Sizes come from the file header (no decoding).
//! Lengths come from ffprobe and are remembered in $XDG_CACHE_HOME/qs-files/durations.json, keyed by path and
//! checked against the file's mtime and size, so a folder is probed once.

use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant, UNIX_EPOCH};

use serde_json::{json, Value};

/// (width, height) of a picture, read from its header; None when the format isn't known
pub fn dims(path: &Path) -> Option<(usize, usize)> {
    imagesize::size(path).ok().map(|s| (s.width, s.height)).filter(|(w, h)| *w > 0 && *h > 0)
}

pub fn dims_of(paths: &[PathBuf]) -> serde_json::Map<String, Value> {
    paths.iter().filter_map(|p| dims(p).map(|(w, h)| (p.to_string_lossy().into_owned(), json!([w, h])))).collect()
}

type Cache = HashMap<String, (u64, u64, f64)>;

fn cache_file() -> PathBuf {
    std::env::var("XDG_CACHE_HOME").map(PathBuf::from).unwrap_or_else(|_| dirs::home_dir().unwrap_or_default().join(".cache")).join("qs-files/durations.json")
}

fn cache() -> &'static Mutex<Cache> {
    static C: OnceLock<Mutex<Cache>> = OnceLock::new();
    C.get_or_init(|| {
        let mut m = Cache::new();
        if let Some(Value::Object(o)) = fs::read_to_string(cache_file()).ok().and_then(|t| serde_json::from_str(&t).ok()) {
            for (k, v) in o {
                if let (Some(mt), Some(sz), Some(d)) = (v.get(0).and_then(Value::as_u64), v.get(1).and_then(Value::as_u64), v.get(2).and_then(Value::as_f64)) {
                    m.insert(k, (mt, sz, d));
                }
            }
        }
        Mutex::new(m)
    })
}

fn save(c: &Cache) {
    let f = cache_file();
    if let Some(d) = f.parent() {
        let _ = fs::create_dir_all(d);
    }
    let o: serde_json::Map<String, Value> = c.iter().map(|(k, (mt, sz, d))| (k.clone(), json!([mt, sz, d]))).collect();
    let tmp = f.with_extension(format!("tmp{}", std::process::id()));
    if fs::write(&tmp, Value::Object(o).to_string()).is_ok() {
        let _ = fs::rename(&tmp, &f);
    }
}

fn stamp(p: &Path) -> Option<(u64, u64)> {
    let m = fs::metadata(p).ok()?;
    Some((m.modified().ok()?.duration_since(UNIX_EPOCH).ok()?.as_secs(), m.len()))
}

fn probe(p: &Path) -> Option<f64> {
    let mut child = Command::new("ffprobe")
        .args(["-v", "error", "-show_entries", "format=duration", "-of", "default=nw=1:nk=1"])
        .arg(p)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .ok()?;
    let start = Instant::now();
    loop {
        match child.try_wait() {
            Ok(Some(_)) => break,
            Ok(None) if start.elapsed() > Duration::from_secs(10) => {
                let _ = child.kill();
                let _ = child.wait();
                return None;
            }
            Ok(None) => std::thread::sleep(Duration::from_millis(10)),
            Err(_) => return None,
        }
    }
    let mut s = String::new();
    std::io::Read::read_to_string(&mut child.stdout.take()?, &mut s).ok()?;
    s.trim().parse::<f64>().ok().filter(|d| d.is_finite() && *d >= 0.0)
}

/// seconds per path (paths with no readable length are left out); `known` answers from the cache only
pub fn durations(paths: &[PathBuf]) -> serde_json::Map<String, Value> {
    let mut out = serde_json::Map::new();
    let mut todo: Vec<(PathBuf, u64, u64)> = Vec::new();
    {
        let c = cache().lock().unwrap();
        for p in paths {
            let Some((mt, sz)) = stamp(p) else { continue };
            let key = p.to_string_lossy().into_owned();
            match c.get(&key) {
                Some(&(m, s, d)) if m == mt && s == sz => {
                    out.insert(key, json!(d));
                }
                _ => todo.push((p.clone(), mt, sz)),
            }
        }
    }
    if todo.is_empty() {
        return out;
    }
    // a few probes at a time
    let found: Mutex<Vec<(PathBuf, u64, u64, f64)>> = Mutex::new(Vec::new());
    let next = Mutex::new(0usize);
    std::thread::scope(|s| {
        for _ in 0..4.min(todo.len()) {
            s.spawn(|| loop {
                let i = {
                    let mut n = next.lock().unwrap();
                    let i = *n;
                    *n += 1;
                    i
                };
                let Some((p, mt, sz)) = todo.get(i) else { break };
                if let Some(d) = probe(p) {
                    found.lock().unwrap().push((p.clone(), *mt, *sz, d));
                }
            });
        }
    });
    let found = found.into_inner().unwrap();
    if !found.is_empty() {
        let mut c = cache().lock().unwrap();
        for (p, mt, sz, d) in found {
            let key = p.to_string_lossy().into_owned();
            out.insert(key.clone(), json!(d));
            c.insert(key, (mt, sz, d));
        }
        save(&c);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn picture_sizes_from_headers() {
        let d = std::env::temp_dir().join(format!("qsf-media-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        image::RgbaImage::new(40, 20).save(d.join("a.png")).unwrap();
        fs::write(d.join("b.txt"), "no").unwrap();
        let m = dims_of(&[d.join("a.png"), d.join("b.txt"), d.join("missing.png")]);
        assert_eq!(m.len(), 1);
        assert_eq!(m[&d.join("a.png").to_string_lossy().into_owned()], json!([40, 20]));
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn lengths_are_cached() {
        let _env = crate::ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        if Command::new("ffmpeg").arg("-version").stdout(Stdio::null()).stderr(Stdio::null()).status().is_err() {
            return;
        }
        let d = std::env::temp_dir().join(format!("qsf-dur-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        std::env::set_var("XDG_CACHE_HOME", d.join("cache"));
        let f = d.join("tone.wav");
        let ok = Command::new("ffmpeg").args(["-v", "error", "-f", "lavfi", "-i", "sine=duration=2"]).arg(&f).status().map(|s| s.success()).unwrap_or(false);
        if ok {
            let r = durations(&[f.clone()]);
            let secs = r[&f.to_string_lossy().into_owned()].as_f64().unwrap();
            assert!((secs - 2.0).abs() < 0.1);
            assert!(cache_file().is_file());
            // the second ask comes from the cache (ffprobe not needed)
            assert_eq!(durations(&[f.clone()]).len(), 1);
        }
        fs::remove_dir_all(&d).unwrap();
    }
}
