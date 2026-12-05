//! Thumbnails per the freedesktop spec, shared with Nautilus and every other GNOME app:
//! $XDG_CACHE_HOME/thumbnails/{large,x-large}/<md5 of the file URI>.png (256 / 512 px) with Thumb::URI and
//! Thumb::MTime. Tiles ask for large; the preview pane and Quick Look ask for x-large.
//! Pictures are decoded here; everything else goes through the system thumbnailers in
//! /usr/share/thumbnailers. Failures are remembered in thumbnails/fail/qs-files so they aren't retried
//! until the file changes. Work runs on a small pool; a new folder (generation) drops what is queued.

use std::collections::HashMap;
use std::fs;
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant, UNIX_EPOCH};

use crossbeam_channel::{unbounded, Sender};
use serde_json::{json, Value};

use crate::proto::Out;

/// the spec's size folders this helper writes, and their edge in px
fn px(size: &str) -> u32 {
    if size == "x-large" { 512 } else { 256 }
}
/// a `cover` request asks for a folder's or archive's cover picture (its first page, the album art, ...)
fn cover_arg(req: &Value) -> bool {
    req.get("cover").and_then(Value::as_bool).unwrap_or(false)
}
/// covers keep their own fail markers: a plain request for the same archive failed for a different reason
fn fail_dir(cover: bool) -> &'static str {
    if cover { "fail/qs-files-cover" } else { "fail/qs-files" }
}
fn size_arg(req: &Value) -> &'static str {
    if req.get("size").and_then(Value::as_str) == Some("x-large") { "x-large" } else { "large" }
}

fn cache_root() -> PathBuf {
    std::env::var("XDG_CACHE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|_| dirs::home_dir().unwrap_or_default().join(".cache"))
        .join("thumbnails")
}

/// forget every cached thumbnail (and failure marker) of `path` in the shared cache: every size other apps
/// write and every fail folder (vault.rs, when files move into the Vault)
pub fn purge(path: &Path) {
    let root = cache_root();
    let name = hash_name(&uri(path));
    for size in ["normal", "large", "x-large", "xx-large"] {
        let _ = std::fs::remove_file(root.join(size).join(&name));
    }
    if let Ok(rd) = std::fs::read_dir(root.join("fail")) {
        for d in rd.flatten() {
            let _ = std::fs::remove_file(d.path().join(&name));
        }
    }
}

/// the shared cache, or RAM for the Vault's files (vault.rs)
pub(crate) fn root_for(path: &Path) -> PathBuf {
    if crate::vault::inside(path) { crate::vault::thumb_root() } else { cache_root() }
}

/// file:// URI the way GLib's g_filename_to_uri writes it (the hash must match other apps')
pub fn uri(path: &Path) -> String {
    use std::os::unix::ffi::OsStrExt;
    let mut s = String::from("file://");
    for &b in path.as_os_str().as_bytes() {
        if b.is_ascii_alphanumeric() || b"-._~!$&'()*+,;=:@/".contains(&b) {
            s.push(b as char);
        } else {
            s.push_str(&format!("%{b:02X}"));
        }
    }
    s
}

pub(crate) fn hash_name(uri: &str) -> String {
    format!("{:x}.png", md5::compute(uri.as_bytes()))
}

/// tEXt chunks of a PNG, read straight from the chunk list (no pixel decoding)
pub fn png_text(path: &Path) -> HashMap<String, String> {
    let mut out = HashMap::new();
    let Ok(b) = fs::read(path) else { return out };
    if b.len() < 8 || &b[..8] != b"\x89PNG\r\n\x1a\n" {
        return out;
    }
    let mut i = 8;
    while i + 8 <= b.len() {
        let len = u32::from_be_bytes([b[i], b[i + 1], b[i + 2], b[i + 3]]) as usize;
        let kind = &b[i + 4..i + 8];
        let end = i + 8 + len;
        if end > b.len() || kind == b"IEND" {
            break;
        }
        if kind == b"tEXt" {
            let d = &b[i + 8..end];
            if let Some(z) = d.iter().position(|&c| c == 0) {
                // Latin-1 by the PNG spec; the URI is ASCII after escaping
                let k: String = d[..z].iter().map(|&c| c as char).collect();
                let v: String = d[z + 1..].iter().map(|&c| c as char).collect();
                out.insert(k, v);
            }
        }
        i = end + 4;
    }
    out
}

fn mtime(path: &Path) -> Option<u64> {
    fs::metadata(path).ok()?.modified().ok()?.duration_since(UNIX_EPOCH).ok().map(|d| d.as_secs())
}

/// a cached thumbnail that is still current for this file
fn fresh(thumb: &Path, mt: u64) -> bool {
    thumb.is_file() && png_text(thumb).get("Thumb::MTime").and_then(|v| v.parse::<u64>().ok()) == Some(mt)
}

/// what our thumbnails say in their Software chunk; "2" = videos without ffmpegthumbnailer's film strip
const SOFTWARE: &str = "qs-files 2";

fn is_video(p: &Path) -> bool {
    crate::kind::of_ext(&ext_of(p)) == Some("video")
}

/// `fresh`, and a video's picture is one of ours without the film strip (older ones, and other apps', had
/// the sprocket holes down the side: they are made again once)
fn fresh_for(thumb: &Path, mt: u64, src: &Path) -> bool {
    fresh(thumb, mt) && (!is_video(src) || png_text(thumb).get("Software").map(|s| s.as_str()) == Some(SOFTWARE))
}

fn write_png(dest: &Path, img: &image::RgbaImage, uri: &str, mt: u64) -> Result<(), String> {
    let dir = dest.parent().ok_or("no dir")?;
    fs::create_dir_all(dir).map_err(|e| e.to_string())?;
    let _ = fs::set_permissions(dir, fs::Permissions::from_mode(0o700));
    let tmp = dir.join(format!(".qs-files-{}-{:?}.png", std::process::id(), std::thread::current().id()));
    {
        let f = fs::OpenOptions::new().write(true).create(true).truncate(true).mode(0o600).open(&tmp).map_err(|e| e.to_string())?;
        let mut enc = png::Encoder::new(std::io::BufWriter::new(f), img.width(), img.height());
        enc.set_color(png::ColorType::Rgba);
        enc.set_depth(png::BitDepth::Eight);
        for (k, v) in [("Thumb::URI", uri.to_string()), ("Thumb::MTime", mt.to_string()), ("Software", SOFTWARE.to_string())] {
            enc.add_text_chunk(k.into(), v).map_err(|e| e.to_string())?;
        }
        let mut w = enc.write_header().map_err(|e| e.to_string())?;
        w.write_image_data(img.as_raw()).map_err(|e| e.to_string())?;
        w.finish().map_err(|e| e.to_string())?;
    }
    fs::rename(&tmp, dest).map_err(|e| e.to_string())
}

fn scale(img: image::DynamicImage, size: u32) -> image::RgbaImage {
    if img.width() > size || img.height() > size {
        img.thumbnail(size, size).to_rgba8()
    } else {
        img.to_rgba8()
    }
}

// ---- system thumbnailers ----

struct Thumbnailer {
    exec: Vec<String>,
    mimes: Vec<String>,
}

fn in_path(bin: &str) -> bool {
    if bin.starts_with('/') {
        return Path::new(bin).is_file();
    }
    std::env::var("PATH").unwrap_or_default().split(':').any(|d| Path::new(d).join(bin).is_file())
}

fn thumbnailers() -> &'static Vec<Thumbnailer> {
    static T: OnceLock<Vec<Thumbnailer>> = OnceLock::new();
    T.get_or_init(|| {
        let mut v = Vec::new();
        for dir in ["/usr/share/thumbnailers", "/usr/local/share/thumbnailers"] {
            let Ok(rd) = fs::read_dir(dir) else { continue };
            for e in rd.flatten() {
                let Ok(text) = fs::read_to_string(e.path()) else { continue };
                let get = |k: &str| text.lines().find_map(|l| l.strip_prefix(k).map(|s| s.trim().to_string()));
                let (Some(exec), Some(mimes)) = (get("Exec="), get("MimeType=")) else { continue };
                if let Some(t) = get("TryExec=") {
                    if !in_path(&t) {
                        continue;
                    }
                }
                v.push(Thumbnailer {
                    exec: exec.split_whitespace().map(String::from).collect(),
                    mimes: mimes.split(';').filter(|m| !m.is_empty()).map(String::from).collect(),
                });
            }
        }
        v
    })
}

/// extension -> MIME type from the shared MIME database's glob list
fn mime_of(path: &Path) -> Option<String> {
    static G: OnceLock<HashMap<String, String>> = OnceLock::new();
    let g = G.get_or_init(|| {
        let mut m = HashMap::new();
        let text = fs::read_to_string("/usr/share/mime/globs2").unwrap_or_default();
        for l in text.lines() {
            // weight:mime:glob[:flags]; keep the highest weight per extension (the file is sorted by weight)
            let f: Vec<&str> = l.splitn(4, ':').collect();
            if f.len() >= 3 {
                if let Some(ext) = f[2].strip_prefix("*.") {
                    if !ext.contains(['*', '?', '[']) {
                        m.entry(ext.to_lowercase()).or_insert_with(|| f[1].to_string());
                    }
                }
            }
        }
        m
    });
    let name = path.file_name()?.to_string_lossy().to_lowercase();
    // longest suffix first: "tar.gz" before "gz"
    let mut i = 0;
    while let Some(dot) = name[i..].find('.') {
        let ext = &name[i + dot + 1..];
        if let Some(m) = g.get(ext) {
            return Some(m.clone());
        }
        i += dot + 1;
    }
    None
}

fn run_thumbnailer(path: &Path, uri: &str, size: u32) -> Result<image::RgbaImage, String> {
    let mime = mime_of(path).ok_or("unknown type")?;
    let t = thumbnailers().iter().find(|t| t.mimes.iter().any(|m| *m == mime)).ok_or("no thumbnailer")?;
    let out = std::env::temp_dir().join(format!("qs-files-thumb-{}-{:?}.png", std::process::id(), std::thread::current().id()));
    let _ = fs::remove_file(&out);
    // ffmpegthumbnailer's -f paints a film strip down the side, which looks dated on rounded tiles
    let film = t.exec[0].ends_with("ffmpegthumbnailer");
    let args: Vec<String> = t.exec[1..]
        .iter()
        .filter(|a| !(film && a.as_str() == "-f"))
        .map(|a| a.replace("%i", &path.to_string_lossy()).replace("%u", uri).replace("%o", &out.to_string_lossy()).replace("%s", &size.to_string()))
        .collect();
    let mut child = Command::new(&t.exec[0]).args(&args).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).spawn().map_err(|e| e.to_string())?;
    let start = Instant::now();
    loop {
        match child.try_wait() {
            Ok(Some(_)) => break,
            Ok(None) if start.elapsed() > Duration::from_secs(15) => {
                let _ = child.kill();
                let _ = child.wait();
                return Err("thumbnailer timed out".into());
            }
            Ok(None) => std::thread::sleep(Duration::from_millis(30)),
            Err(e) => return Err(e.to_string()),
        }
    }
    let img = image::open(&out).map_err(|e| e.to_string());
    let _ = fs::remove_file(&out);
    Ok(scale(img?, size))
}

// ---- covers: a folder's or an archive's picture ----

fn ext_of(p: &Path) -> String {
    p.extension().and_then(|e| e.to_str()).unwrap_or("").to_ascii_lowercase()
}
fn is_picture_name(n: &str) -> bool {
    matches!(ext_of(Path::new(n)).as_str(), "jpg" | "jpeg" | "png" | "webp" | "gif" | "bmp" | "avif")
}
/// archives that hold pages (manga volumes): the reader's cbz/zip/rar/7z family
pub fn is_comic(p: &Path) -> bool {
    matches!(ext_of(p).as_str(), "cbz" | "zip" | "cbr" | "rar" | "cb7" | "7z")
}
fn is_cover_name(n: &str) -> bool {
    let l = n.to_lowercase();
    is_picture_name(&l) && ["cover", "folder", "front", "album"].iter().any(|k| l.starts_with(k))
}

/// run a command and keep its stdout (up to `cap` bytes); None on failure or after `secs`
fn capture(cmd: &mut Command, secs: u64, cap: usize) -> Option<Vec<u8>> {
    let mut child = cmd.stdin(Stdio::null()).stdout(Stdio::piped()).stderr(Stdio::null()).spawn().ok()?;
    let mut so = child.stdout.take()?;
    let reader = std::thread::spawn(move || {
        let mut buf = Vec::new();
        let _ = std::io::Read::read_to_end(&mut std::io::Read::take(&mut so, cap as u64), &mut buf);
        // drain the rest so the child isn't left blocked on a full pipe
        let _ = std::io::copy(&mut so, &mut std::io::sink());
        buf
    });
    let start = Instant::now();
    loop {
        match child.try_wait() {
            Ok(Some(st)) => {
                let buf = reader.join().ok()?;
                return if st.success() && !buf.is_empty() { Some(buf) } else { None };
            }
            Ok(None) if start.elapsed() > Duration::from_secs(secs) => {
                let _ = child.kill();
                let _ = child.wait();
                return None;
            }
            Ok(None) => std::thread::sleep(Duration::from_millis(15)),
            Err(_) => return None,
        }
    }
}

/// the first page of a comic archive (zip, rar, 7z: libarchive's bsdtar reads them all)
pub fn archive_first_page(p: &Path) -> Option<image::DynamicImage> {
    let list = capture(Command::new("bsdtar").arg("-tf").arg(p), 15, 4 << 20)?;
    let mut names: Vec<&str> = std::str::from_utf8(&list).ok()?.lines().filter(|n| is_picture_name(n) && !n.contains("__MACOSX") && !n.rsplit('/').next().unwrap_or("").starts_with("._")).collect();
    names.sort_by(|a, b| natord::compare_ignore_case(a, b));
    let first = *names.first()?;
    // bsdtar reads the name as a glob: escape * ? [ ] \ so a page called "p[1].png" matches itself
    let pat: String = first.chars().flat_map(|c| if "*?[]\\".contains(c) { vec!['\\', c] } else { vec![c] }).collect();
    let bytes = capture(Command::new("bsdtar").arg("-xOf").arg(p).arg(pat), 20, 80 << 20)?;
    image::load_from_memory(&bytes).ok()
}

fn picture_of(p: &Path, px: u32) -> Option<image::DynamicImage> {
    match image::ImageReader::open(p).and_then(|r| r.with_guessed_format()).map_err(|e| e.to_string()).and_then(|r| r.decode().map_err(|e| e.to_string())) {
        Ok(i) => Some(i),
        Err(_) => run_thumbnailer(p, &uri(p), px).ok().map(image::DynamicImage::ImageRgba8),
    }
}

/// A folder's cover: a cover/folder/front/album picture, else its first picture, else the first volume
/// archive's first page, else the first track's embedded art, else the cover of its first subfolder
/// (a series folder shows its first volume).
pub fn cover_image(dir: &Path, depth: u32, px: u32) -> Option<image::DynamicImage> {
    let mut items: Vec<(String, PathBuf, bool)> = fs::read_dir(dir)
        .ok()?
        .flatten()
        .take(3000)
        .filter_map(|d| {
            let n = d.file_name().to_string_lossy().into_owned();
            if n.starts_with('.') {
                return None;
            }
            let p = d.path();
            let is_dir = p.is_dir();
            Some((n, p, is_dir))
        })
        .collect();
    items.sort_by(|a, b| natord::compare_ignore_case(&a.0, &b.0));
    let files = || items.iter().filter(|i| !i.2);
    if let Some(c) = files().find(|i| is_cover_name(&i.0)).and_then(|i| picture_of(&i.1, px)) {
        return Some(c);
    }
    if let Some(c) = files().filter(|i| is_picture_name(&i.0)).find_map(|i| picture_of(&i.1, px)) {
        return Some(c);
    }
    if let Some(c) = files().filter(|i| is_comic(&i.1)).take(3).find_map(|i| archive_first_page(&i.1)) {
        return Some(c);
    }
    if let Some(c) = files().filter(|i| crate::kind::of_ext(&ext_of(&i.1)) == Some("audio")).take(3).find_map(|i| run_thumbnailer(&i.1, &uri(&i.1), px).ok().map(image::DynamicImage::ImageRgba8)) {
        return Some(c);
    }
    if depth > 0 {
        return items.iter().filter(|i| i.2).take(6).find_map(|i| cover_image(&i.1, depth - 1, px));
    }
    None
}

// ---- the queue ----

pub struct Thumbs {
    tx: Sender<(Value, u64)>,
    gen: Arc<AtomicU64>,
}

pub enum Lookup {
    Ready(String),
    Failed,
    Queued,
}

impl Thumbs {
    pub fn start(out: Out) -> Thumbs {
        let (tx, rx) = unbounded::<(Value, u64)>();
        let gen = Arc::new(AtomicU64::new(0));
        for _ in 0..3 {
            let rx = rx.clone();
            let out = out.clone();
            let gen = gen.clone();
            std::thread::spawn(move || {
                for (req, g) in rx {
                    let id = req.get("id").cloned().unwrap_or(Value::Null);
                    // a folder change since this was asked: the tile is gone
                    if g < gen.load(Ordering::Relaxed) {
                        out.send(json!({ "id": id, "cancelled": true }));
                        continue;
                    }
                    let path = PathBuf::from(req.get("path").and_then(Value::as_str).unwrap_or(""));
                    let reply = match make(&path, size_arg(&req), cover_arg(&req)) {
                        Ok(t) => json!({ "id": id, "thumb": t }),
                        Err(e) => json!({ "id": id, "none": true, "why": e }),
                    };
                    out.send(reply);
                }
            });
        }
        Thumbs { tx, gen }
    }

    /// a newer folder: drop what is queued for the old one
    pub fn set_gen(&self, g: u64) {
        self.gen.fetch_max(g, Ordering::Relaxed);
    }

    /// cache hits and known failures answer at once; the rest is queued (the reply comes from the pool)
    pub fn request(&self, req: Value) -> Result<Lookup, String> {
        let path = PathBuf::from(req.get("path").and_then(Value::as_str).ok_or("missing path")?);
        let g = req.get("gen").and_then(Value::as_u64).unwrap_or(0);
        self.set_gen(g);
        let mt = mtime(&path).ok_or("no such file")?;
        let name = hash_name(&uri(&path));
        let root = root_for(&path);
        // a bigger one than asked for will do
        let sizes: &[&str] = if size_arg(&req) == "x-large" { &["x-large"] } else { &["large", "x-large"] };
        for size in sizes {
            let t = root.join(size).join(&name);
            if fresh_for(&t, mt, &path) {
                return Ok(Lookup::Ready(t.to_string_lossy().into_owned()));
            }
        }
        if fresh(&root.join(fail_dir(cover_arg(&req))).join(&name), mt) {
            return Ok(Lookup::Failed);
        }
        self.tx.send((req, g)).map_err(|e| e.to_string())?;
        Ok(Lookup::Queued)
    }
}

/// build one thumbnail (or record the failure); returns the thumbnail's path
fn make(path: &Path, size: &str, cover: bool) -> Result<String, String> {
    let mt = mtime(path).ok_or("no such file")?;
    let u = uri(path);
    let name = hash_name(&u);
    let root = root_for(path);
    let dest = root.join(size).join(&name);
    if fresh_for(&dest, mt, path) {
        return Ok(dest.to_string_lossy().into_owned());
    }
    let img = if path.is_dir() {
        // a folder only draws a cover when asked (the media layouts)
        if cover { cover_image(path, 2, px(size)).map(|i| scale(i, px(size))).ok_or_else(|| "no cover".to_string()) } else { Err("folder".to_string()) }
    } else if cover && is_comic(path) {
        archive_first_page(path).map(|i| scale(i, px(size))).ok_or_else(|| "no first page".to_string())
    } else {
        // pictures decode here; anything the image crate can't read goes to the system thumbnailers
        match image::ImageReader::open(path).and_then(|r| r.with_guessed_format()).map_err(|e| e.to_string()).and_then(|r| r.decode().map_err(|e| e.to_string())) {
            Ok(i) => Ok(scale(i, px(size))),
            Err(_) => run_thumbnailer(path, &u, px(size)),
        }
    };
    match img {
        Ok(i) => {
            write_png(&dest, &i, &u, mt)?;
            Ok(dest.to_string_lossy().into_owned())
        }
        Err(e) => {
            // a 1x1 marker, as the spec's fail folder asks
            let _ = write_png(&root.join(fail_dir(cover)).join(&name), &image::RgbaImage::new(1, 1), &u, mt);
            Err(e)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn uri_escaping() {
        assert_eq!(uri(Path::new("/home/me/My Pics/a#1 (2).png")), "file:///home/me/My%20Pics/a%231%20(2).png");
        assert_eq!(uri(Path::new("/tmp/日本.jpg")), "file:///tmp/%E6%97%A5%E6%9C%AC.jpg");
    }

    #[test]
    fn make_and_reuse() {
        let _env = crate::ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let d = std::env::temp_dir().join(format!("qsf-thumb-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(&d).unwrap();
        std::env::set_var("XDG_CACHE_HOME", d.join("cache"));
        let pic = d.join("pic.png");
        image::RgbaImage::from_pixel(600, 300, image::Rgba([200, 30, 30, 255])).save(&pic).unwrap();
        let t = PathBuf::from(make(&pic, "large", false).unwrap());
        assert!(t.starts_with(d.join("cache/thumbnails/large")));
        let txt = png_text(&t);
        assert_eq!(txt.get("Thumb::URI").map(String::as_str), Some(uri(&pic).as_str()));
        assert_eq!(txt.get("Thumb::MTime").and_then(|v| v.parse::<u64>().ok()), mtime(&pic));
        let (w, h) = image::image_dimensions(&t).unwrap();
        assert_eq!((w, h), (256, 128));
        // not a picture and no thumbnailer for it: a fail marker, and the next ask knows at once
        let junk = d.join("junk.qsfjunk");
        fs::write(&junk, b"nothing").unwrap();
        assert!(make(&junk, "large", false).is_err());
        assert!(fresh(&d.join("cache/thumbnails/fail/qs-files").join(hash_name(&uri(&junk))), mtime(&junk).unwrap()));
        fs::remove_dir_all(&d).unwrap();
    }

    #[test]
    fn covers_of_folders_and_archives() {
        let _env = crate::ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let d = std::env::temp_dir().join(format!("qsf-cover-{}", std::process::id()));
        let _ = fs::remove_dir_all(&d);
        fs::create_dir_all(d.join("series/vol 2")).unwrap();
        fs::create_dir_all(d.join("series/vol 1")).unwrap();
        std::env::set_var("XDG_CACHE_HOME", d.join("cache"));
        image::RgbaImage::from_pixel(80, 120, image::Rgba([10, 200, 10, 255])).save(d.join("series/vol 1/p[1].png")).unwrap();
        image::RgbaImage::from_pixel(80, 120, image::Rgba([200, 10, 10, 255])).save(d.join("series/vol 2/001.png")).unwrap();
        // a plain request for a folder is no thumbnail; a cover request is the first picture of the first subfolder
        assert!(make(&d.join("series"), "large", false).is_err());
        let t = PathBuf::from(make(&d.join("series"), "large", true).unwrap());
        let img = image::open(&t).unwrap().to_rgba8();
        assert_eq!(img.get_pixel(5, 5).0, [10, 200, 10, 255]);
        // an archive's first page, with a page name that has glob characters in it
        if Command::new("bsdtar").arg("--version").stdout(Stdio::null()).status().is_ok() {
            let z = d.join("vol.cbz");
            let st = Command::new("bsdtar").current_dir(d.join("series/vol 1")).args(["--format", "zip", "-cf"]).arg(&z).arg("p[1].png").status().unwrap();
            assert!(st.success());
            let t = PathBuf::from(make(&z, "large", true).unwrap());
            assert_eq!(image::open(&t).unwrap().to_rgba8().get_pixel(5, 5).0, [10, 200, 10, 255]);
        }
        fs::remove_dir_all(&d).unwrap();
    }
}
