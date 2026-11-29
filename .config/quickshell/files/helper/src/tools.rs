//! Finder Quick Actions for images and videos, run as cancellable jobs (like archive.rs):
//!   img_convert  - format conversion, resize, quality, strip EXIF, optional replace (magick)
//!   img_rmbg     - background removal to transparent PNG (rembg)
//!   img_rotate   - rotate 90 / -90 / 180 degrees (magick)
//!   img_flip     - flip horizontal (-flop) or vertical (-flip) (magick)
//!   img_optimize - strip metadata + smart compression (magick)
//!   img_pdf      - combine one or more images into a PDF (magick)
//!   vid_convert  - convert / compress to mp4 / webm / mkv with optional downscale & mute (ffmpeg)
//!   vid_audio    - extract audio to mp3 / m4a / flac / wav (ffmpeg)
//!   vid_gif      - palettegen/paletteuse animated GIF with optional trim/fps/width (ffmpeg)
//!   vid_trim     - trim video by start/end timestamps, fast stream copy or re-encode (ffmpeg)
//!
//! Nothing is written under its final name until the tool succeeds: outputs land in a hidden temp file
//! beside the source and are renamed on completion (or deleted on cancel/error). When `replace: true`
//! is set, the original is moved to the freedesktop Trash after conversion succeeds and returned in
//! `replaced` so Undo can trash the output and restore the original.

use std::ffi::OsString;
use std::fs;
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::atomic::Ordering;
use std::time::{Duration, Instant};

use serde_json::{json, Value};

use crate::proto::Out;
use crate::trash;
use crate::xfer::Ctl;

/// Find a CLI tool on PATH, falling back to ~/.local/bin (important when Finder is D-Bus/desktop launched).
pub fn find_bin(name: &str) -> Option<PathBuf> {
    if let Ok(path_var) = std::env::var("PATH") {
        for dir in std::env::split_paths(&path_var) {
            let p = dir.join(name);
            if p.is_file() {
                return Some(p);
            }
        }
    }
    if let Some(home) = dirs::home_dir() {
        let p = home.join(".local/bin").join(name);
        if p.is_file() {
            return Some(p);
        }
    }
    None
}

/// List model directory names already downloaded in ~/.rembg/models/.
fn cached_rembg_models() -> Vec<String> {
    let Some(home) = dirs::home_dir() else { return vec![] };
    let dir = home.join(".rembg/models");
    let Ok(rd) = fs::read_dir(dir) else { return vec![] };
    let mut out = Vec::new();
    for e in rd.flatten() {
        if e.path().is_dir() {
            if let Ok(inner) = fs::read_dir(e.path()) {
                let has_model = inner.flatten().any(|f| {
                    let n = f.file_name().to_string_lossy().into_owned();
                    !n.starts_with("tmp") && f.path().is_file()
                });
                if has_model {
                    out.push(e.file_name().to_string_lossy().into_owned());
                }
            }
        }
    }
    out.sort();
    out
}

/// Which external media CLI tools are installed on this machine.
pub fn caps() -> Value {
    json!({
        "magick": find_bin("magick").is_some(),
        "ffmpeg": find_bin("ffmpeg").is_some(),
        "rembg": find_bin("rembg").is_some(),
        "rembgModels": cached_rembg_models(),
    })
}

/// "name.ext" → "name 2.ext" … the first free one in `dir`.
fn free_name(dir: &Path, stem: &str, ext: &str) -> PathBuf {
    let join = |n: &str| if ext.is_empty() { n.to_string() } else { format!("{n}.{ext}") };
    let first = dir.join(join(stem));
    if fs::symlink_metadata(&first).is_err() {
        return first;
    }
    (2..)
        .map(|i| dir.join(join(&format!("{stem} {i}"))))
        .find(|p| fs::symlink_metadata(p).is_err())
        .unwrap()
}

fn file_stem_str(p: &Path) -> String {
    p.file_stem().map(|s| s.to_string_lossy().into_owned()).filter(|s| !s.is_empty()).unwrap_or_else(|| "output".into())
}

fn file_ext_lower(p: &Path) -> String {
    p.extension().map(|s| s.to_string_lossy().to_ascii_lowercase()).unwrap_or_default()
}

fn temp_path(dir: &Path, job: u64, idx: usize, ext: &str) -> PathBuf {
    let pid = std::process::id();
    let name = if ext.is_empty() {
        format!(".qs-tool-{pid}-{job}-{idx}")
    } else {
        format!(".qs-tool-{pid}-{job}-{idx}.{ext}")
    };
    dir.join(name)
}

fn clean_err(line: &str, fallback: &str) -> String {
    let s = line.trim();
    if s.is_empty() {
        fallback.into()
    } else {
        s.chars().take(200).collect()
    }
}

/// Run a child process, checking `ctl.cancel` every 50 ms so Cancel kills it promptly.
/// Returns Ok(true) on success, Ok(false) on cancel, Err(msg) on non-zero exit.
fn run_child(bin: &Path, args: &[OsString], ctl: &Ctl) -> Result<bool, String> {
    let mut child: Child = Command::new(bin)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("Failed to start {}: {e}", bin.display()))?;
    let (tx, rx) = crossbeam_channel::unbounded::<String>();
    let err = child.stderr.take().unwrap();
    let reader = std::thread::spawn(move || {
        for line in BufReader::new(err).split(b'\n').flatten() {
            let _ = tx.send(String::from_utf8_lossy(&line).into_owned());
        }
    });
    let mut last_line = String::new();
    let res = loop {
        if ctl.cancel.load(Ordering::SeqCst) {
            let _ = child.kill();
            let _ = child.wait();
            break Ok(false);
        }
        match rx.recv_timeout(Duration::from_millis(50)) {
            Ok(l) => {
                if !l.trim().is_empty() {
                    last_line = l;
                }
            }
            Err(crossbeam_channel::RecvTimeoutError::Timeout) => {}
            Err(_) => {
                let st = child.wait().map_err(|e| e.to_string());
                break match st {
                    Ok(s) if s.success() => Ok(true),
                    Ok(_) => {
                        let s = last_line.trim();
                        Err(if s.is_empty() { "The tool exited with an error".into() } else { s.to_string() })
                    }
                    Err(e) => Err(e),
                };
            }
        }
    };
    let _ = reader.join();
    res
}

fn probe_duration_ms(p: &Path) -> u64 {
    let Some(ffprobe) = find_bin("ffprobe") else { return 0 };
    let out = Command::new(ffprobe)
        .args(["-v", "error", "-show_entries", "format=duration", "-of", "default=nw=1:nk=1"])
        .arg(p)
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output();
    match out {
        Ok(o) if o.status.success() => String::from_utf8_lossy(&o.stdout)
            .trim()
            .parse::<f64>()
            .ok()
            .filter(|d| d.is_finite() && *d > 0.0)
            .map(|d| (d * 1000.0) as u64)
            .unwrap_or(0),
        _ => 0,
    }
}

/// Run ffmpeg with `-progress pipe:1`, emitting progress events against `total_ms` (when > 0).
fn run_ffmpeg(bin: &Path, args: &[OsString], job: u64, idx: usize, count: usize, name: &str, total_ms: u64, ctl: &Ctl, out: &Out) -> Result<bool, String> {
    let mut full: Vec<OsString> = vec!["-hide_banner".into(), "-nostdin".into(), "-y".into(), "-loglevel".into(), "error".into(), "-progress".into(), "pipe:1".into()];
    full.extend(args.iter().cloned());

    let mut child: Child = Command::new(bin)
        .args(&full)
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("Failed to start ffmpeg: {e}"))?;

    let (tx_out, rx_out) = crossbeam_channel::unbounded::<String>();
    let stdout = child.stdout.take().unwrap();
    let out_reader = std::thread::spawn(move || {
        for line in BufReader::new(stdout).split(b'\n').flatten() {
            let _ = tx_out.send(String::from_utf8_lossy(&line).into_owned());
        }
    });

    let stderr = child.stderr.take().unwrap();
    let err_reader = std::thread::spawn(move || {
        let mut last = String::new();
        for line in BufReader::new(stderr).split(b'\n').flatten() {
            let s = String::from_utf8_lossy(&line).into_owned();
            if !s.trim().is_empty() {
                last = s;
            }
        }
        last
    });

    let mut last_emit = Instant::now() - Duration::from_secs(1);
    let cancelled = loop {
        if ctl.cancel.load(Ordering::SeqCst) {
            let _ = child.kill();
            let _ = child.wait();
            break true;
        }
        match rx_out.recv_timeout(Duration::from_millis(50)) {
            Ok(line) => {
                if total_ms > 0 && count == 1 {
                    if let Some(us_str) = line.strip_prefix("out_time_us=").or_else(|| line.strip_prefix("out_time_ms=")) {
                        if let Ok(us) = us_str.trim().parse::<u64>() {
                            // ffmpeg writes microseconds for both out_time_us and out_time_ms
                            let cur_ms = (us / 1000).min(total_ms);
                            if last_emit.elapsed() >= Duration::from_millis(120) {
                                last_emit = Instant::now();
                                out.event("progress", json!({ "job": job, "done": cur_ms, "total": total_ms, "index": idx, "count": count, "name": name }));
                            }
                        }
                    }
                }
            }
            Err(crossbeam_channel::RecvTimeoutError::Timeout) => {}
            Err(_) => break false,
        }
    };
    let st = child.wait().map_err(|e| e.to_string())?;
    let _ = out_reader.join();
    let err_msg = err_reader.join().unwrap_or_default();
    if cancelled {
        return Ok(false);
    }
    if !st.success() {
        return Err(clean_err(&err_msg, "ffmpeg failed"));
    }
    Ok(true)
}

/// Move temp file to its final location. If `replace` is true, trashes `src` first and appends to `replaced`.
fn finalize(tmp: &Path, src: &Path, dir: &Path, stem: &str, ext: &str, replace: bool, replaced: &mut Vec<Value>) -> Result<PathBuf, String> {
    if replace {
        let home = trash::home_trash();
        match trash::trash(src, &home) {
            Ok(t) => replaced.push(t.json()),
            Err(e) => {
                let _ = fs::remove_file(tmp);
                return Err(format!("Could not trash original: {e}"));
            }
        }
    }
    let target = free_name(dir, stem, ext);
    fs::rename(tmp, &target).map_err(|e| {
        let _ = fs::remove_file(tmp);
        e.to_string()
    })?;
    Ok(target)
}

fn s_opt<'a>(opts: &'a Value, key: &str, def: &'a str) -> &'a str {
    opts.get(key).and_then(Value::as_str).unwrap_or(def)
}

fn u_opt(opts: &Value, key: &str, def: u64) -> u64 {
    opts.get(key).and_then(Value::as_u64).unwrap_or(def)
}

fn b_opt(opts: &Value, key: &str, def: bool) -> bool {
    opts.get(key).and_then(Value::as_bool).unwrap_or(def)
}

pub fn run(job: u64, action: &str, paths: &[PathBuf], opts: &Value, ctl: &Ctl, out: &Out) -> Value {
    if paths.is_empty() {
        return json!({ "done": [], "replaced": [], "cancelled": false, "error": "Nothing selected" });
    }
    if action == "img_pdf" {
        return run_img_pdf(job, paths, ctl, out);
    }

    let count = paths.len();
    let mut done: Vec<Value> = Vec::new();
    let mut replaced: Vec<Value> = Vec::new();
    let mut cancelled = false;
    let mut first_err: Option<String> = None;
    let mut rmbg_cpu = false;

    for (idx, src) in paths.iter().enumerate() {
        if ctl.cancel.load(Ordering::SeqCst) {
            cancelled = true;
            break;
        }
        let name = src.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
        out.event("progress", json!({ "job": job, "done": 0, "total": 0, "index": idx, "count": count, "name": name }));

        let res = match action {
            "img_convert" => do_img_convert(job, idx, src, opts, ctl, &mut replaced),
            "img_rmbg" => do_img_rmbg(job, idx, src, opts, ctl, &mut replaced, &mut rmbg_cpu),
            "img_rotate" => do_img_rotate(job, idx, src, opts, ctl, &mut replaced),
            "img_flip" => do_img_flip(job, idx, src, opts, ctl, &mut replaced),
            "img_optimize" => do_img_optimize(job, idx, src, opts, ctl, &mut replaced),
            "vid_convert" => do_vid_convert(job, idx, count, &name, src, opts, ctl, out, &mut replaced),
            "vid_audio" => do_vid_audio(job, idx, count, &name, src, opts, ctl, out),
            "vid_gif" => do_vid_gif(job, idx, count, &name, src, opts, ctl, out),
            "vid_trim" => do_vid_trim(job, idx, count, &name, src, opts, ctl, out),
            _ => Err(format!("Unknown tool: {action}")),
        };
        match res {
            Ok(Some(target)) => done.push(json!({ "from": src.to_string_lossy(), "to": target.to_string_lossy() })),
            Ok(None) => {
                cancelled = true;
                break;
            }
            Err(e) => {
                if first_err.is_none() {
                    first_err = Some(clean_err(&e, "The tool exited with an error"));
                }
            }
        }
    }

    let mut reply = json!({ "done": done, "replaced": replaced, "cancelled": cancelled });
    if let Some(e) = first_err {
        reply["error"] = json!(e);
    }
    reply
}

fn do_img_convert(job: u64, idx: usize, src: &Path, opts: &Value, ctl: &Ctl, replaced: &mut Vec<Value>) -> Result<Option<PathBuf>, String> {
    let magick = find_bin("magick").ok_or("ImageMagick (magick) is not installed")?;
    let dir = src.parent().ok_or("no parent folder")?;
    let stem = file_stem_str(src);
    let fmt = match s_opt(opts, "format", "webp").to_ascii_lowercase().as_str() {
        "png" => "png",
        "jpg" | "jpeg" => "jpg",
        "webp" => "webp",
        "avif" => "avif",
        "heic" | "heif" => "heic",
        "jxl" => "jxl",
        other => return Err(format!("Unsupported image format: {other}")),
    };
    let quality = u_opt(opts, "quality", 88).clamp(1, 100);
    let max_side = u_opt(opts, "maxSide", 0);
    let strip = b_opt(opts, "strip", false);
    let replace = b_opt(opts, "replace", false);

    let tmp = temp_path(dir, job, idx, fmt);
    let mut args: Vec<OsString> = vec![src.as_os_str().into(), "-auto-orient".into()];
    if strip {
        args.push("-strip".into());
    }
    if max_side > 0 {
        args.push("-resize".into());
        args.push(format!("{max_side}x{max_side}>").into());
    }
    if fmt != "png" {
        args.push("-quality".into());
        args.push(quality.to_string().into());
    }
    args.push(tmp.as_os_str().into());

    if !run_child(&magick, &args, ctl)? {
        let _ = fs::remove_file(&tmp);
        return Ok(None);
    }
    Ok(Some(finalize(&tmp, src, dir, &stem, fmt, replace, replaced)?))
}

fn is_gpu_oom_err(msg: &str) -> bool {
    let l = msg.to_ascii_lowercase();
    l.contains("bfc_arena")
        || l.contains("failed to allocate memory")
        || l.contains("out of memory")
        || l.contains("cuda")
        || l.contains("cudnn")
}

fn do_img_rmbg(job: u64, idx: usize, src: &Path, opts: &Value, ctl: &Ctl, replaced: &mut Vec<Value>, force_cpu: &mut bool) -> Result<Option<PathBuf>, String> {
    let rembg = find_bin("rembg").ok_or("rembg is not installed")?;
    let dir = src.parent().ok_or("no parent folder")?;
    let stem = file_stem_str(src);
    let model = s_opt(opts, "model", "");
    let decontaminate = b_opt(opts, "decontaminate", false);
    let replace = b_opt(opts, "replace", false);

    let tmp = temp_path(dir, job, idx, "png");
    let build_args = |cpu_only: bool| -> Vec<OsString> {
        let mut args: Vec<OsString> = vec!["i".into()];
        if !model.is_empty() {
            args.push("-m".into());
            args.push(model.into());
        }
        if decontaminate {
            args.push("-dc".into());
        }
        if cpu_only {
            args.push("-x".into());
            args.push(r#"{"providers":["CPUExecutionProvider"]}"#.into());
        }
        args.push(src.as_os_str().into());
        args.push(tmp.as_os_str().into());
        args
    };

    let ran = match run_child(&rembg, &build_args(*force_cpu), ctl) {
        Ok(ok) => ok,
        Err(e) if !*force_cpu && is_gpu_oom_err(&e) => {
            let _ = fs::remove_file(&tmp);
            *force_cpu = true;
            run_child(&rembg, &build_args(true), ctl)?
        }
        Err(e) => {
            let _ = fs::remove_file(&tmp);
            return Err(clean_err(&e, "rembg failed"));
        }
    };
    if !ran {
        let _ = fs::remove_file(&tmp);
        return Ok(None);
    }
    let out_stem = if replace { stem } else { format!("{stem}_nobg") };
    Ok(Some(finalize(&tmp, src, dir, &out_stem, "png", replace, replaced)?))
}

fn do_img_rotate(job: u64, idx: usize, src: &Path, opts: &Value, ctl: &Ctl, replaced: &mut Vec<Value>) -> Result<Option<PathBuf>, String> {
    let magick = find_bin("magick").ok_or("ImageMagick (magick) is not installed")?;
    let dir = src.parent().ok_or("no parent folder")?;
    let stem = file_stem_str(src);
    let ext = match file_ext_lower(src).as_str() {
        "" => "png".to_string(),
        e => e.to_string(),
    };
    let deg = match s_opt(opts, "dir", "right") {
        "left" => "-90",
        "180" => "180",
        _ => "90",
    };
    let replace = b_opt(opts, "replace", false);

    let tmp = temp_path(dir, job, idx, &ext);
    let args: Vec<OsString> = vec![src.as_os_str().into(), "-auto-orient".into(), "-rotate".into(), deg.into(), tmp.as_os_str().into()];
    if !run_child(&magick, &args, ctl)? {
        let _ = fs::remove_file(&tmp);
        return Ok(None);
    }
    let out_stem = if replace { stem } else { format!("{stem}_rot") };
    Ok(Some(finalize(&tmp, src, dir, &out_stem, &ext, replace, replaced)?))
}

fn do_img_flip(job: u64, idx: usize, src: &Path, opts: &Value, ctl: &Ctl, replaced: &mut Vec<Value>) -> Result<Option<PathBuf>, String> {
    let magick = find_bin("magick").ok_or("ImageMagick (magick) is not installed")?;
    let dir = src.parent().ok_or("no parent folder")?;
    let stem = file_stem_str(src);
    let ext = match file_ext_lower(src).as_str() {
        "" => "png".to_string(),
        e => e.to_string(),
    };
    let op = if s_opt(opts, "axis", "horizontal") == "vertical" { "-flip" } else { "-flop" };
    let replace = b_opt(opts, "replace", false);

    let tmp = temp_path(dir, job, idx, &ext);
    let args: Vec<OsString> = vec![src.as_os_str().into(), "-auto-orient".into(), op.into(), tmp.as_os_str().into()];
    if !run_child(&magick, &args, ctl)? {
        let _ = fs::remove_file(&tmp);
        return Ok(None);
    }
    let out_stem = if replace { stem } else { format!("{stem}_flip") };
    Ok(Some(finalize(&tmp, src, dir, &out_stem, &ext, replace, replaced)?))
}

fn do_img_optimize(job: u64, idx: usize, src: &Path, opts: &Value, ctl: &Ctl, replaced: &mut Vec<Value>) -> Result<Option<PathBuf>, String> {
    let magick = find_bin("magick").ok_or("ImageMagick (magick) is not installed")?;
    let dir = src.parent().ok_or("no parent folder")?;
    let stem = file_stem_str(src);
    let ext = match file_ext_lower(src).as_str() {
        "" => "png".to_string(),
        e => e.to_string(),
    };
    let replace = b_opt(opts, "replace", false);

    let tmp = temp_path(dir, job, idx, &ext);
    let mut args: Vec<OsString> = vec![src.as_os_str().into(), "-auto-orient".into(), "-strip".into()];
    if matches!(ext.as_str(), "jpg" | "jpeg" | "webp" | "avif" | "heic" | "heif") {
        args.push("-interlace".into());
        args.push("Plane".into());
        args.push("-quality".into());
        args.push("82".into());
    }
    args.push(tmp.as_os_str().into());
    if !run_child(&magick, &args, ctl)? {
        let _ = fs::remove_file(&tmp);
        return Ok(None);
    }
    let out_stem = if replace { stem } else { format!("{stem}_opt") };
    Ok(Some(finalize(&tmp, src, dir, &out_stem, &ext, replace, replaced)?))
}

fn run_img_pdf(job: u64, paths: &[PathBuf], ctl: &Ctl, out: &Out) -> Value {
    let Some(magick) = find_bin("magick") else {
        return json!({ "done": [], "replaced": [], "cancelled": false, "error": "ImageMagick (magick) is not installed" });
    };
    let Some(dir) = paths[0].parent() else {
        return json!({ "done": [], "replaced": [], "cancelled": false, "error": "no parent folder" });
    };
    let stem = if paths.len() == 1 { file_stem_str(&paths[0]) } else { "Images".into() };
    let out_name = format!("{stem}.pdf");
    out.event("progress", json!({ "job": job, "done": 0, "total": 0, "index": 0, "count": paths.len(), "name": out_name }));

    let tmp = temp_path(dir, job, 0, "pdf");
    let mut args: Vec<OsString> = paths.iter().map(|p| p.as_os_str().into()).collect();
    args.push("-auto-orient".into());
    args.push(tmp.as_os_str().into());

    match run_child(&magick, &args, ctl) {
        Ok(true) => {
            let target = free_name(dir, &stem, "pdf");
            match fs::rename(&tmp, &target) {
                Ok(()) => json!({ "done": [{ "from": paths[0].to_string_lossy(), "to": target.to_string_lossy() }], "replaced": [], "cancelled": false }),
                Err(e) => {
                    let _ = fs::remove_file(&tmp);
                    json!({ "done": [], "replaced": [], "cancelled": false, "error": e.to_string() })
                }
            }
        }
        Ok(false) => {
            let _ = fs::remove_file(&tmp);
            json!({ "done": [], "replaced": [], "cancelled": true })
        }
        Err(e) => {
            let _ = fs::remove_file(&tmp);
            json!({ "done": [], "replaced": [], "cancelled": false, "error": e })
        }
    }
}

fn do_vid_convert(job: u64, idx: usize, count: usize, name: &str, src: &Path, opts: &Value, ctl: &Ctl, out: &Out, replaced: &mut Vec<Value>) -> Result<Option<PathBuf>, String> {
    let ffmpeg = find_bin("ffmpeg").ok_or("ffmpeg is not installed")?;
    let dir = src.parent().ok_or("no parent folder")?;
    let stem = file_stem_str(src);
    let fmt = match s_opt(opts, "format", "mp4").to_ascii_lowercase().as_str() {
        "mp4" => "mp4",
        "webm" => "webm",
        "mkv" => "mkv",
        other => return Err(format!("Unsupported video format: {other}")),
    };
    let preset = s_opt(opts, "preset", "medium");
    let max_h = u_opt(opts, "maxHeight", 0);
    let mute = b_opt(opts, "mute", false);
    let replace = b_opt(opts, "replace", false);

    let total_ms = probe_duration_ms(src);
    let tmp = temp_path(dir, job, idx, fmt);
    let mut args: Vec<OsString> = vec!["-i".into(), src.as_os_str().into()];
    if max_h > 0 {
        args.push("-vf".into());
        args.push(format!("scale=-2:'min(ih,{max_h})'").into());
    }
    match fmt {
        "mp4" => {
            let crf = match preset { "high" => "18", "small" => "28", _ => "23" };
            args.extend(["-c:v", "libx264", "-preset", "medium", "-crf", crf, "-pix_fmt", "yuv420p", "-movflags", "+faststart"].map(OsString::from));
            if mute { args.push("-an".into()); } else { args.extend(["-c:a", "aac", "-b:a", "192k"].map(OsString::from)); }
        }
        "webm" => {
            let crf = match preset { "high" => "24", "small" => "38", _ => "32" };
            args.extend(["-c:v", "libvpx-vp9", "-crf", crf, "-b:v", "0", "-row-mt", "1"].map(OsString::from));
            if mute { args.push("-an".into()); } else { args.extend(["-c:a", "libopus", "-b:a", "128k"].map(OsString::from)); }
        }
        _ => {
            let crf = match preset { "high" => "20", "small" => "30", _ => "26" };
            args.extend(["-c:v", "libx265", "-preset", "medium", "-crf", crf, "-pix_fmt", "yuv420p"].map(OsString::from));
            if mute { args.push("-an".into()); } else { args.extend(["-c:a", "aac", "-b:a", "192k"].map(OsString::from)); }
        }
    }
    args.push(tmp.as_os_str().into());

    if !run_ffmpeg(&ffmpeg, &args, job, idx, count, name, total_ms, ctl, out)? {
        let _ = fs::remove_file(&tmp);
        return Ok(None);
    }
    Ok(Some(finalize(&tmp, src, dir, &stem, fmt, replace, replaced)?))
}

fn do_vid_audio(job: u64, idx: usize, count: usize, name: &str, src: &Path, opts: &Value, ctl: &Ctl, out: &Out) -> Result<Option<PathBuf>, String> {
    let ffmpeg = find_bin("ffmpeg").ok_or("ffmpeg is not installed")?;
    let dir = src.parent().ok_or("no parent folder")?;
    let stem = file_stem_str(src);
    let fmt = match s_opt(opts, "format", "mp3").to_ascii_lowercase().as_str() {
        "mp3" => "mp3",
        "m4a" => "m4a",
        "flac" => "flac",
        "wav" => "wav",
        other => return Err(format!("Unsupported audio format: {other}")),
    };
    let total_ms = probe_duration_ms(src);
    let tmp = temp_path(dir, job, idx, fmt);
    let mut args: Vec<OsString> = vec!["-i".into(), src.as_os_str().into(), "-vn".into()];
    match fmt {
        "mp3" => args.extend(["-c:a", "libmp3lame", "-q:a", "2"].map(OsString::from)),
        "m4a" => args.extend(["-c:a", "aac", "-b:a", "192k"].map(OsString::from)),
        "flac" => args.extend(["-c:a", "flac"].map(OsString::from)),
        _ => args.extend(["-c:a", "pcm_s16le"].map(OsString::from)),
    }
    args.push(tmp.as_os_str().into());

    if !run_ffmpeg(&ffmpeg, &args, job, idx, count, name, total_ms, ctl, out)? {
        let _ = fs::remove_file(&tmp);
        return Ok(None);
    }
    let mut unused = Vec::new();
    Ok(Some(finalize(&tmp, src, dir, &stem, fmt, false, &mut unused)?))
}

fn do_vid_gif(job: u64, idx: usize, count: usize, name: &str, src: &Path, opts: &Value, ctl: &Ctl, out: &Out) -> Result<Option<PathBuf>, String> {
    let ffmpeg = find_bin("ffmpeg").ok_or("ffmpeg is not installed")?;
    let dir = src.parent().ok_or("no parent folder")?;
    let stem = file_stem_str(src);
    let fps = u_opt(opts, "fps", 15).clamp(5, 30);
    let width = u_opt(opts, "width", 480).clamp(160, 1920);
    let start = s_opt(opts, "start", "").trim();
    let end = s_opt(opts, "end", "").trim();

    let total_ms = probe_duration_ms(src);
    let tmp = temp_path(dir, job, idx, "gif");
    let mut args: Vec<OsString> = Vec::new();
    if !start.is_empty() {
        args.push("-ss".into());
        args.push(start.into());
    }
    if !end.is_empty() {
        args.push("-to".into());
        args.push(end.into());
    }
    args.push("-i".into());
    args.push(src.as_os_str().into());
    args.push("-vf".into());
    args.push(format!("fps={fps},scale={width}:-1:flags=lanczos,split[s0][s1];[s0]palettegen[p];[s1][p]paletteuse").into());
    args.push(tmp.as_os_str().into());

    if !run_ffmpeg(&ffmpeg, &args, job, idx, count, name, total_ms, ctl, out)? {
        let _ = fs::remove_file(&tmp);
        return Ok(None);
    }
    let mut unused = Vec::new();
    Ok(Some(finalize(&tmp, src, dir, &stem, "gif", false, &mut unused)?))
}

fn do_vid_trim(job: u64, idx: usize, count: usize, name: &str, src: &Path, opts: &Value, ctl: &Ctl, out: &Out) -> Result<Option<PathBuf>, String> {
    let ffmpeg = find_bin("ffmpeg").ok_or("ffmpeg is not installed")?;
    let dir = src.parent().ok_or("no parent folder")?;
    let stem = file_stem_str(src);
    let ext = match file_ext_lower(src).as_str() {
        "" => "mp4".to_string(),
        e => e.to_string(),
    };
    let start = s_opt(opts, "start", "").trim();
    let end = s_opt(opts, "end", "").trim();
    let reencode = b_opt(opts, "reencode", false);
    if start.is_empty() && end.is_empty() {
        return Err("Enter a start or end time to trim".into());
    }

    let total_ms = probe_duration_ms(src);
    let tmp = temp_path(dir, job, idx, &ext);
    let mut args: Vec<OsString> = Vec::new();
    if !start.is_empty() {
        args.push("-ss".into());
        args.push(start.into());
    }
    if !end.is_empty() {
        args.push("-to".into());
        args.push(end.into());
    }
    args.push("-i".into());
    args.push(src.as_os_str().into());
    if reencode {
        args.extend(["-c:v", "libx264", "-preset", "fast", "-crf", "20", "-pix_fmt", "yuv420p", "-c:a", "aac", "-b:a", "192k"].map(OsString::from));
    } else {
        args.extend(["-c", "copy", "-avoid_negative_ts", "make_zero"].map(OsString::from));
    }
    args.push(tmp.as_os_str().into());

    if !run_ffmpeg(&ffmpeg, &args, job, idx, count, name, total_ms, ctl, out)? {
        let _ = fs::remove_file(&tmp);
        return Ok(None);
    }
    let mut unused = Vec::new();
    Ok(Some(finalize(&tmp, src, dir, &format!("{stem}_trim"), &ext, false, &mut unused)?))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn caps_reports_booleans() {
        let c = caps();
        assert!(c["magick"].is_boolean());
        assert!(c["ffmpeg"].is_boolean());
        assert!(c["rembg"].is_boolean());
    }

    #[test]
    fn image_convert_rotate_flip_optimize_and_pdf() {
        if find_bin("magick").is_none() {
            return;
        }
        let d = std::env::temp_dir().join(format!("qsf-tools-img-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        let src = d.join("sample.png");
        image::RgbaImage::new(80, 40).save(&src).unwrap();

        let ctl = Ctl::default();
        let out = Out::new();

        // convert + resize to webp
        let r = run(1, "img_convert", &[src.clone()], &json!({ "format": "webp", "maxSide": 40, "quality": 80, "strip": true }), &ctl, &out);
        assert!(r.get("error").is_none(), "{r}");
        let webp = PathBuf::from(r["done"][0]["to"].as_str().unwrap());
        assert!(webp.is_file());
        assert_eq!(crate::media::dims(&webp), Some((40, 20)));

        // rotate right (80x40 -> 40x80)
        let r = run(2, "img_rotate", &[src.clone()], &json!({ "dir": "right" }), &ctl, &out);
        assert!(r.get("error").is_none(), "{r}");
        let rot = PathBuf::from(r["done"][0]["to"].as_str().unwrap());
        assert_eq!(crate::media::dims(&rot), Some((40, 80)));

        // flip horizontal
        let r = run(3, "img_flip", &[src.clone()], &json!({ "axis": "horizontal" }), &ctl, &out);
        assert!(r.get("error").is_none(), "{r}");
        assert!(PathBuf::from(r["done"][0]["to"].as_str().unwrap()).is_file());

        // optimize
        let r = run(4, "img_optimize", &[src.clone()], &json!({}), &ctl, &out);
        assert!(r.get("error").is_none(), "{r}");
        assert!(PathBuf::from(r["done"][0]["to"].as_str().unwrap()).is_file());

        // pdf from 2 images
        let r = run(5, "img_pdf", &[src.clone(), rot.clone()], &json!({}), &ctl, &out);
        assert!(r.get("error").is_none(), "{r}");
        let pdf = PathBuf::from(r["done"][0]["to"].as_str().unwrap());
        assert_eq!(pdf.file_name().unwrap(), "Images.pdf");
        assert!(pdf.is_file());

        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn video_convert_audio_gif_and_trim() {
        let Some(ffmpeg) = find_bin("ffmpeg") else { return };
        let d = std::env::temp_dir().join(format!("qsf-tools-vid-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        let src = d.join("clip.mp4");
        let made = Command::new(&ffmpeg)
            .args(["-v", "error", "-f", "lavfi", "-i", "testsrc=duration=2:size=160x120:rate=15", "-f", "lavfi", "-i", "sine=frequency=440:duration=2", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest"])
            .arg(&src)
            .status()
            .map(|s| s.success())
            .unwrap_or(false);
        if !made {
            let _ = fs::remove_dir_all(&d);
            return;
        }

        let ctl = Ctl::default();
        let out = Out::new();

        // extract audio
        let r = run(10, "vid_audio", &[src.clone()], &json!({ "format": "mp3" }), &ctl, &out);
        assert!(r.get("error").is_none(), "{r}");
        assert!(PathBuf::from(r["done"][0]["to"].as_str().unwrap()).is_file());

        // gif
        let r = run(11, "vid_gif", &[src.clone()], &json!({ "fps": 10, "width": 160, "start": "0", "end": "1" }), &ctl, &out);
        assert!(r.get("error").is_none(), "{r}");
        assert!(PathBuf::from(r["done"][0]["to"].as_str().unwrap()).is_file());

        // trim
        let r = run(12, "vid_trim", &[src.clone()], &json!({ "start": "0", "end": "1" }), &ctl, &out);
        assert!(r.get("error").is_none(), "{r}");
        assert!(PathBuf::from(r["done"][0]["to"].as_str().unwrap()).is_file());

        // convert to mp4 (downscale + mute)
        let r = run(13, "vid_convert", &[src.clone()], &json!({ "format": "mp4", "preset": "small", "maxHeight": 90, "mute": true }), &ctl, &out);
        assert!(r.get("error").is_none(), "{r}");
        assert!(PathBuf::from(r["done"][0]["to"].as_str().unwrap()).is_file());

        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn detects_gpu_oom_errors() {
        assert!(is_gpu_oom_err("onnxruntime.capi.onnxruntime_pybind11_state.Fail: [ONNXRuntimeError] : 1 : FAIL : Status Message: /onnxruntime_src/onnxruntime/core/framework/bfc_arena.cc:360 Failed to allocate memory for requested buffer of size 822083584"));
        assert!(is_gpu_oom_err("CUDA out of memory"));
        assert!(!is_gpu_oom_err("PIL.UnidentifiedImageError: cannot identify image file"));
    }
}
