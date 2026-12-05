//! The Vault: one gocryptfs folder. Its encrypted files live in `cipher_dir()` (~/.local/share/finder-vault) and
//! open at `mount_dir()` (~/Vault) while unlocked. Passwords and the recovery key come in on the request pipe and
//! go to gocryptfs on its stdin: never in argv, never in a file. gocryptfs `-idle` unmounts it after a quiet
//! spell; `lock` unmounts it now, or names the programs that still hold it. The helper locks it when it exits
//! (the Finder quit). Paths inside stay out of recents, search, the tags index and the shared thumbnail cache:
//! their thumbnails go to `thumb_root()` in $XDG_RUNTIME_DIR (RAM), wiped on lock.
//!
//! `adopt` moves a plain folder's files in (the old ~/.secrets). `watch` pushes {event: vault, open} on every change.
//!
//! Errors are short codes the Finder words itself: not-installed, not-created, exists, empty-password,
//! wrong-password, not-empty (files sit in ~/Vault while locked), bad-key, busy, failed: <gocryptfs's own words>.

use std::fs;
use std::io::Write;
use std::os::unix::fs::{DirBuilderExt, PermissionsExt};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};

use serde_json::{json, Value};

/// where it opens: ~/Vault (QS_FILES_VAULT for tests and scratch runs)
pub fn mount_dir() -> PathBuf {
    std::env::var_os("QS_FILES_VAULT").map(PathBuf::from).unwrap_or_else(|| dirs::home_dir().unwrap_or_default().join("Vault"))
}

/// the encrypted files (QS_FILES_VAULT_CIPHER for tests and scratch runs)
pub fn cipher_dir() -> PathBuf {
    std::env::var_os("QS_FILES_VAULT_CIPHER").map(PathBuf::from).unwrap_or_else(|| dirs::data_dir().unwrap_or_default().join("finder-vault"))
}

/// the vault itself or anything in it (by path, open or not)
pub fn inside(p: &Path) -> bool {
    p.starts_with(mount_dir())
}

pub fn inside_str(p: &str) -> bool {
    inside(Path::new(p))
}

/// thumbnails of the vault's files: RAM only, gone on lock or reboot
pub fn thumb_root() -> PathBuf {
    std::env::var_os("XDG_RUNTIME_DIR").map(PathBuf::from).unwrap_or_else(std::env::temp_dir).join("qs-files-vault").join("thumbnails")
}

fn installed() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| Command::new("gocryptfs").arg("-version").stdout(Stdio::null()).stderr(Stdio::null()).status().map(|s| s.success()).unwrap_or(false))
}

fn created() -> bool {
    cipher_dir().join("gocryptfs.conf").is_file()
}

/// /proc/self/mountinfo writes spaces, tabs, newlines and backslashes as \ooo
fn unescape(s: &str) -> String {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'\\' && i + 3 < b.len() && b[i + 1..i + 4].iter().all(|c| (b'0'..=b'7').contains(c)) {
            out.push((b[i + 1] - b'0') * 64 + (b[i + 2] - b'0') * 8 + (b[i + 3] - b'0'));
            i += 4;
        } else {
            out.push(b[i]);
            i += 1;
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// mounted right now (its own mount, not just the folder)
pub fn is_open() -> bool {
    let m = mount_dir();
    let Ok(text) = fs::read_to_string("/proc/self/mountinfo") else { return false };
    text.lines().any(|l| l.split(' ').nth(4).map(|f| Path::new(&unescape(f)) == m).unwrap_or(false))
}

fn has_files(d: &Path) -> bool {
    fs::read_dir(d).map(|mut r| r.next().is_some()).unwrap_or(false)
}

pub fn status() -> Value {
    let open = is_open();
    let m = mount_dir();
    json!({
        "installed": installed(),
        "created": created(),
        "open": open,
        "path": m.to_string_lossy(),
        // plain files left in the mount folder while locked: not encrypted, and they stop it from opening
        "stray": !open && has_files(&m),
    })
}

/// run gocryptfs with `lines` on its stdin; (exit code, its stderr)
fn run(args: &[&str], lines: &[&str]) -> Result<(i32, String), String> {
    let mut c = Command::new("gocryptfs").args(args).stdin(Stdio::piped()).stdout(Stdio::null()).stderr(Stdio::piped()).spawn().map_err(|e| {
        if e.kind() == std::io::ErrorKind::NotFound { "not-installed".to_string() } else { format!("failed: {e}") }
    })?;
    if let Some(mut si) = c.stdin.take() {
        let mut s = String::new();
        for l in lines {
            s.push_str(l);
            s.push('\n');
        }
        let _ = si.write_all(s.as_bytes());
    }
    let o = c.wait_with_output().map_err(|e| format!("failed: {e}"))?;
    Ok((o.status.code().unwrap_or(-1), String::from_utf8_lossy(&o.stderr).trim().to_string()))
}

/// gocryptfs's exit codes (man gocryptfs, EXIT CODES) as our error codes
fn code_error(code: i32, err: &str) -> String {
    match code {
        6 => "exists".into(),
        10 => "not-empty".into(),
        12 => "wrong-password".into(),
        22 => "empty-password".into(),
        23 => "not-created".into(),
        _ => format!("failed: {}", err.lines().last().unwrap_or("gocryptfs failed")),
    }
}

fn check_pw(pw: &str) -> Result<(), String> {
    if pw.is_empty() {
        return Err("empty-password".into());
    }
    // one line goes to gocryptfs; a newline inside would split it
    if pw.contains('\n') || pw.contains('\r') {
        return Err("failed: the password can't hold a line break".into());
    }
    Ok(())
}

fn private_dir(d: &Path) -> Result<(), String> {
    fs::DirBuilder::new().recursive(true).mode(0o700).create(d).map_err(|e| format!("failed: {e}"))?;
    fs::set_permissions(d, fs::Permissions::from_mode(0o700)).map_err(|e| format!("failed: {e}"))
}

/// the master key as the recovery key: 64 hex digits in groups of eight
fn group(hex: &str) -> String {
    hex.as_bytes().chunks(8).map(|c| String::from_utf8_lossy(c).into_owned()).collect::<Vec<_>>().join("-")
}

/// a typed-in recovery key back to bare hex (dashes, spaces and case don't matter)
fn parse_key(s: &str) -> Result<String, String> {
    let h: String = s.chars().filter(|c| !c.is_whitespace() && *c != '-').collect::<String>().to_ascii_lowercase();
    if h.len() == 64 && h.chars().all(|c| c.is_ascii_hexdigit()) {
        Ok(h)
    } else {
        Err("bad-key".into())
    }
}

fn master_key(pw: &str) -> Result<String, String> {
    let mut c = Command::new("gocryptfs-xray")
        .arg("-dumpmasterkey")
        .arg(cipher_dir().join("gocryptfs.conf"))
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("failed: {e}"))?;
    if let Some(mut si) = c.stdin.take() {
        let _ = si.write_all(format!("{pw}\n").as_bytes());
    }
    let o = c.wait_with_output().map_err(|e| format!("failed: {e}"))?;
    parse_key(String::from_utf8_lossy(&o.stdout).trim()).map_err(|_| "failed: couldn't read the recovery key".to_string())
}

/// make the vault; answers its recovery key, shown once
pub fn create(pw: &str) -> Result<Value, String> {
    create_with(pw, None)
}

fn create_with(pw: &str, scryptn: Option<u32>) -> Result<Value, String> {
    check_pw(pw)?;
    if created() {
        return Err("exists".into());
    }
    let c = cipher_dir();
    if has_files(&c) {
        return Err("exists".into());
    }
    private_dir(&c)?;
    let cs = c.to_string_lossy().into_owned();
    let n = scryptn.map(|n| n.to_string());
    let mut args = vec!["-q", "-init"];
    if let Some(n) = &n {
        args.extend(["-scryptn", n.as_str()]);
    }
    args.push(&cs);
    let (code, err) = run(&args, &[pw])?;
    if code != 0 {
        return Err(code_error(code, &err));
    }
    private_dir(&mount_dir())?;
    let key = master_key(pw)?;
    Ok(json!({ "created": true, "recovery": group(&key) }))
}

/// "15m", "90s", "2h"; "" or "0" = never
fn idle_arg(s: &str) -> Option<String> {
    let s = s.trim();
    if s.is_empty() || s == "0" {
        return None;
    }
    let (num, unit) = s.split_at(s.len() - 1);
    (matches!(unit, "s" | "m" | "h") && !num.is_empty() && num.chars().all(|c| c.is_ascii_digit()) && num != "0".repeat(num.len())).then(|| s.to_string())
}

pub fn unlock(pw: &str, idle: &str) -> Result<Value, String> {
    check_pw(pw)?;
    if !created() {
        return Err("not-created".into());
    }
    if is_open() {
        return Ok(json!({ "open": true }));
    }
    let m = mount_dir();
    private_dir(&m)?;
    if has_files(&m) {
        return Err("not-empty".into());
    }
    let (cs, ms) = (cipher_dir().to_string_lossy().into_owned(), m.to_string_lossy().into_owned());
    let idle = idle_arg(idle);
    let mut args = vec!["-q"];
    if let Some(i) = &idle {
        args.extend(["-idle", i.as_str()]);
    }
    args.extend([cs.as_str(), ms.as_str()]);
    let (code, err) = run(&args, &[pw])?;
    if code != 0 {
        return Err(code_error(code, &err));
    }
    Ok(json!({ "open": true }))
}

/// programs with a file, folder or working folder inside `m` (what keeps it from unmounting)
pub fn holders(m: &Path) -> Vec<Value> {
    let me = std::process::id();
    let mut out = Vec::new();
    let Ok(rd) = fs::read_dir("/proc") else { return out };
    for e in rd.flatten() {
        let Some(pid) = e.file_name().to_str().and_then(|s| s.parse::<u32>().ok()) else { continue };
        if pid == me {
            continue;
        }
        let base = e.path();
        let under = |l: &Path| fs::read_link(l).map(|t| t.starts_with(m)).unwrap_or(false);
        let mut hit = under(&base.join("cwd")) || under(&base.join("root"));
        if !hit {
            if let Ok(fds) = fs::read_dir(base.join("fd")) {
                hit = fds.flatten().any(|f| under(&f.path()));
            }
        }
        if hit {
            let name = fs::read_to_string(base.join("comm")).map(|s| s.trim().to_string()).unwrap_or_default();
            out.push(json!({ "pid": pid, "name": name }));
        }
    }
    out
}

fn wipe_thumbs() {
    let _ = fs::remove_dir_all(thumb_root());
}

/// unmount now; when something still holds it, answers {open: true, busy: true, holders} and leaves it open
pub fn lock() -> Result<Value, String> {
    if !is_open() {
        wipe_thumbs();
        return Ok(json!({ "open": false }));
    }
    let m = mount_dir();
    let o = Command::new("fusermount3").arg("-u").arg(&m).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::piped()).output().map_err(|e| format!("failed: {e}"))?;
    if o.status.success() && !is_open() {
        wipe_thumbs();
        return Ok(json!({ "open": false }));
    }
    let err = String::from_utf8_lossy(&o.stderr).trim().to_string();
    if err.contains("busy") {
        return Ok(json!({ "open": true, "busy": true, "holders": holders(&m) }));
    }
    Err(format!("failed: {}", if err.is_empty() { "fusermount3 failed".into() } else { err }))
}

/// the helper is closing (the Finder quit): lock if we can, quietly
pub fn lock_at_exit() {
    if is_open() {
        let _ = lock();
    } else {
        wipe_thumbs();
    }
}

/// Follow the mount table (the kernel marks /proc/self/mountinfo POLLPRI on every mount and unmount) and push
/// {"event": "vault", "open": bool} when the Vault opens or closes, also by gocryptfs's idle timer, which then
/// wipes its thumbnails here.
pub fn watch(out: crate::proto::Out) {
    std::thread::spawn(move || {
        use std::os::fd::AsRawFd;
        let Ok(f) = fs::File::open("/proc/self/mountinfo") else { return };
        let mut was = is_open();
        loop {
            let mut p = libc::pollfd { fd: f.as_raw_fd(), events: libc::POLLPRI, revents: 0 };
            let r = unsafe { libc::poll(&mut p, 1, -1) };
            if r < 0 {
                if std::io::Error::last_os_error().kind() == std::io::ErrorKind::Interrupted {
                    continue;
                }
                return;
            }
            let now = is_open();
            if now != was {
                was = now;
                if !now {
                    wipe_thumbs();
                }
                out.event("vault", json!({ "open": now }));
            }
        }
    });
}

/// copy one entry (file, folder, link) to `to`, never following links
fn copy_tree(from: &Path, to: &Path) -> std::io::Result<()> {
    let m = fs::symlink_metadata(from)?;
    if m.file_type().is_symlink() {
        std::os::unix::fs::symlink(fs::read_link(from)?, to)
    } else if m.is_dir() {
        fs::create_dir(to)?;
        for e in fs::read_dir(from)? {
            let e = e?;
            copy_tree(&e.path(), &to.join(e.file_name()))?;
        }
        fs::set_permissions(to, m.permissions())
    } else {
        fs::copy(from, to).map(|_| ())
    }
}

/// every path in a tree (for the thumbnail purge)
fn all_paths(p: &Path, out: &mut Vec<PathBuf>) {
    out.push(p.to_path_buf());
    if fs::symlink_metadata(p).map(|m| m.is_dir()).unwrap_or(false) {
        if let Ok(rd) = fs::read_dir(p) {
            for e in rd.flatten() {
                all_paths(&e.path(), out);
            }
        }
    }
}

/// a name not taken in `dir`: "a.jpg", then "a 2.jpg", ...
fn free_name(dir: &Path, name: &str) -> PathBuf {
    let first = dir.join(name);
    if fs::symlink_metadata(&first).is_err() {
        return first;
    }
    let (stem, ext) = match name.rfind('.') {
        Some(i) if i > 0 => (&name[..i], &name[i..]),
        _ => (name, ""),
    };
    (2..).map(|n| dir.join(format!("{stem} {n}{ext}"))).find(|p| fs::symlink_metadata(p).is_err()).unwrap()
}

/// Move what is in the folder `from` into the open Vault (a copy, then the plain originals are deleted, not
/// trashed), forget their thumbnails in the shared cache, and remove `from`. Nothing is deleted unless every
/// copy worked. Answers {moved: n}.
pub fn adopt(from: &Path) -> Result<Value, String> {
    if !is_open() {
        return Err("failed: the vault is locked".into());
    }
    let home = dirs::home_dir().unwrap_or_default();
    if from.as_os_str().is_empty() || inside(from) || mount_dir().starts_with(from) || from == home || from == Path::new("/") {
        return Err("failed: can't move that folder into the vault".into());
    }
    let m = fs::symlink_metadata(from).map_err(|e| format!("failed: {e}"))?;
    if !m.is_dir() {
        return Err("failed: not a folder".into());
    }
    let mut entries: Vec<_> = fs::read_dir(from).map_err(|e| format!("failed: {e}"))?.flatten().map(|e| e.path()).collect();
    entries.sort();
    let mut copied = Vec::new();
    for e in &entries {
        let name = e.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
        let to = free_name(&mount_dir(), &name);
        if let Err(err) = copy_tree(e, &to) {
            // undo the half-done move: the originals are all still there
            for c in &copied {
                let _ = if fs::symlink_metadata(c).map(|m: fs::Metadata| m.is_dir()).unwrap_or(false) { fs::remove_dir_all(c) } else { fs::remove_file(c) };
            }
            let _ = fs::remove_dir_all(&to);
            return Err(format!("failed: {}: {err}", name));
        }
        copied.push(to);
    }
    let mut gone = Vec::new();
    all_paths(from, &mut gone);
    fs::remove_dir_all(from).map_err(|e| format!("failed: copied, but the originals stay: {e}"))?;
    for p in &gone {
        crate::thumbs::purge(p);
    }
    Ok(json!({ "moved": entries.len() }))
}

pub fn passwd(old: &str, new: &str) -> Result<Value, String> {
    check_pw(old)?;
    check_pw(new)?;
    if !created() {
        return Err("not-created".into());
    }
    let cs = cipher_dir().to_string_lossy().into_owned();
    let (code, err) = run(&["-q", "-passwd", &cs], &[old, new])?;
    if code != 0 {
        return Err(code_error(code, &err));
    }
    Ok(json!({ "ok": true }))
}

/// forgot the password: the recovery key sets a new one. gocryptfs can't tell a wrong key here, so the key is
/// checked first by opening the vault with it (read-only, in a scratch folder).
pub fn recover(key: &str, new: &str) -> Result<Value, String> {
    let key = parse_key(key)?;
    check_pw(new)?;
    if !created() {
        return Err("not-created".into());
    }
    let cs = cipher_dir().to_string_lossy().into_owned();
    check_key(&key, &cs)?;
    let (code, err) = run(&["-q", "-passwd", "-masterkey=stdin", &cs], &[&key, new])?;
    if code != 0 {
        return Err(code_error(code, &err));
    }
    // gocryptfs keeps the old config as gocryptfs.conf.bak; the new password works, so the old one goes
    let _ = fs::remove_file(cipher_dir().join("gocryptfs.conf.bak"));
    Ok(json!({ "ok": true }))
}

/// a wrong master key still mounts, but no file name decrypts: list the root through it and look
fn check_key(key: &str, cs: &str) -> Result<(), String> {
    let probe = std::env::var_os("XDG_RUNTIME_DIR").map(PathBuf::from).unwrap_or_else(std::env::temp_dir).join(format!("qs-files-vault-probe-{}", std::process::id()));
    private_dir(&probe)?;
    let ps = probe.to_string_lossy().into_owned();
    let r = run(&["-q", "-ro", "-masterkey=stdin", cs, &ps], &[key]);
    let ok = match r {
        Ok((0, _)) => {
            // the cipher root holds gocryptfs.conf + gocryptfs.diriv; any other entry is a file whose name
            // must decrypt (an empty vault can't be told apart: then the key is taken as is)
            let entries = fs::read_dir(cipher_dir()).map(|r| r.flatten().filter(|e| !e.file_name().to_string_lossy().starts_with("gocryptfs.")).count()).unwrap_or(0);
            let shown = fs::read_dir(&probe).map(|r| r.flatten().count()).unwrap_or(0);
            let _ = Command::new("fusermount3").arg("-u").arg(&probe).stdout(Stdio::null()).stderr(Stdio::null()).status();
            entries == 0 || shown > 0
        }
        _ => false,
    };
    let _ = fs::remove_dir(&probe);
    if ok { Ok(()) } else { Err("bad-key".into()) }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn small_parts() {
        assert_eq!(unescape("/home/me/My\\040Vault"), "/home/me/My Vault");
        assert_eq!(idle_arg("15m").as_deref(), Some("15m"));
        assert_eq!(idle_arg("0"), None);
        assert_eq!(idle_arg("00m"), None);
        assert_eq!(idle_arg("m"), None);
        assert_eq!(idle_arg("5x"), None);
        let k = "0ef243b9cf6a0f7e0d8b3eb7627b4c9417b5adf8e1bec4ff8b7f0468c09a4e3a";
        assert_eq!(group(k).len(), 64 + 7);
        assert_eq!(parse_key(&group(k).to_uppercase()).unwrap(), k);
        assert_eq!(parse_key("abc").unwrap_err(), "bad-key");
        assert_eq!(code_error(12, ""), "wrong-password");
        assert!(check_pw("a\nb").is_err());
    }

    /// paths inside stay out of search, recents and the shared thumbnail cache (no mount needed: by path)
    #[test]
    fn privacy() {
        let _g = crate::ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let base = std::env::temp_dir().join(format!("qs-files-vault-priv-{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(base.join("Vault/deep")).unwrap();
        fs::create_dir_all(base.join("Other")).unwrap();
        fs::write(base.join("Vault/deep/plan.txt"), "x").unwrap();
        fs::write(base.join("Other/plan.txt"), "x").unwrap();
        std::env::set_var("QS_FILES_VAULT", base.join("Vault"));

        let o = crate::search::Opts { words: vec!["plan".into()], limit: 100, ..Default::default() };
        let names = |root: &Path| {
            let mut got = Vec::new();
            crate::search::walk(root, &o, &|| true, &mut |b| got.extend(b.into_iter().filter_map(|v| v["path"].as_str().map(str::to_string))));
            got
        };
        let from_out = names(&base);
        assert!(from_out.iter().any(|p| p.ends_with("Other/plan.txt")));
        assert!(!from_out.iter().any(|p| p.contains("/Vault/")), "{from_out:?}");
        assert_eq!(names(&base.join("Vault")).len(), 1, "a walk started inside stays allowed");

        let state = base.join("state");
        crate::recents::add(&state, &base.join("Vault/deep/plan.txt").to_string_lossy()).unwrap();
        assert!(!state.join("files-recents.json").exists());

        assert!(crate::thumbs::root_for(&base.join("Vault/deep/plan.txt")).starts_with(thumb_root()));
        assert!(!crate::thumbs::root_for(&base.join("Other/plan.txt")).starts_with(thumb_root()));

        std::env::remove_var("QS_FILES_VAULT");
        let _ = fs::remove_dir_all(&base);
    }

    /// the whole life of a vault against the real gocryptfs (skipped when it isn't installed)
    #[test]
    fn life() {
        if !installed() {
            eprintln!("gocryptfs not installed: skipped");
            return;
        }
        let _g = crate::ENV_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let base = std::env::temp_dir().join(format!("qs-files-vault-test-{}", std::process::id()));
        let _ = fs::remove_dir_all(&base);
        std::env::set_var("QS_FILES_VAULT", base.join("Vault"));
        std::env::set_var("QS_FILES_VAULT_CIPHER", base.join("cipher"));

        let s = status();
        assert_eq!((s["created"].as_bool(), s["open"].as_bool()), (Some(false), Some(false)));
        assert_eq!(unlock("pw", "").unwrap_err(), "not-created");
        assert_eq!(create_with("", Some(10)).unwrap_err(), "empty-password");
        let r = create_with("pw one", Some(10)).unwrap();
        let key = r["recovery"].as_str().unwrap().to_string();
        assert_eq!(key.len(), 71);
        assert_eq!(create_with("pw one", Some(10)).unwrap_err(), "exists");
        assert_eq!(fs::metadata(cipher_dir()).unwrap().permissions().mode() & 0o777, 0o700);

        assert_eq!(unlock("nope", "").unwrap_err(), "wrong-password");
        assert!(!is_open());
        unlock("pw one", "").unwrap();
        assert!(is_open());
        assert!(inside(&mount_dir().join("a/b.txt")));
        assert!(!inside(&base.join("Vaultish")));
        fs::write(mount_dir().join("secret.txt"), "hi").unwrap();

        // a plain folder moves in: copied, originals deleted, their cached thumbnails forgotten
        let plain = base.join(".secrets");
        fs::create_dir_all(plain.join("sub")).unwrap();
        fs::write(plain.join("photo.jpg"), "jpg").unwrap();
        fs::write(plain.join("sub/note.txt"), "n").unwrap();
        fs::write(mount_dir().join("photo.jpg"), "taken").unwrap();
        std::env::set_var("XDG_CACHE_HOME", base.join("cache"));
        let th = base.join("cache/thumbnails/large").join(crate::thumbs::hash_name(&crate::thumbs::uri(&plain.join("photo.jpg"))));
        fs::create_dir_all(th.parent().unwrap()).unwrap();
        fs::write(&th, "png").unwrap();
        assert!(adopt(&mount_dir().join("x")).is_err());
        assert_eq!(adopt(&plain).unwrap()["moved"].as_u64(), Some(2));
        std::env::remove_var("XDG_CACHE_HOME");
        assert!(!plain.exists());
        assert!(!th.exists());
        assert_eq!(fs::read_to_string(mount_dir().join("photo 2.jpg")).unwrap(), "jpg");
        assert_eq!(fs::read_to_string(mount_dir().join("photo.jpg")).unwrap(), "taken");
        assert_eq!(fs::read_to_string(mount_dir().join("sub/note.txt")).unwrap(), "n");

        // something working inside keeps it open, and is named
        let mut held = Command::new("sleep").arg("30").current_dir(mount_dir()).spawn().unwrap();
        let r = lock().unwrap();
        assert_eq!(r["busy"].as_bool(), Some(true));
        assert!(r["holders"].as_array().unwrap().iter().any(|h| h["pid"].as_u64() == Some(held.id() as u64)));
        held.kill().unwrap();
        held.wait().unwrap();
        assert_eq!(lock().unwrap()["open"].as_bool(), Some(false));
        assert!(!is_open());
        assert!(!has_files(&mount_dir()));
        fs::create_dir_all(base.join("plain2")).unwrap();
        assert!(adopt(&base.join("plain2")).is_err(), "locked: nothing moves");

        // stray plain files in the mount folder stop it opening
        fs::write(mount_dir().join("stray"), "x").unwrap();
        assert_eq!(status()["stray"].as_bool(), Some(true));
        assert_eq!(unlock("pw one", "").unwrap_err(), "not-empty");
        fs::remove_file(mount_dir().join("stray")).unwrap();

        // new password; then forgot it: the recovery key sets another, a wrong key is refused
        assert_eq!(passwd("wrong", "pw two").unwrap_err(), "wrong-password");
        passwd("pw one", "pw two").unwrap();
        assert_eq!(unlock("pw one", "").unwrap_err(), "wrong-password");
        let bad = group(&"1".repeat(64));
        assert_eq!(recover(&bad, "pw three").unwrap_err(), "bad-key");
        recover(&key, "pw three").unwrap();
        unlock("pw three", "2s").unwrap();
        assert_eq!(fs::read_to_string(mount_dir().join("secret.txt")).unwrap(), "hi");

        // the idle timer locks it by itself
        let t = std::time::Instant::now();
        while is_open() && t.elapsed().as_secs() < 30 {
            std::thread::sleep(std::time::Duration::from_millis(500));
        }
        assert!(!is_open(), "idle unmount");

        lock_at_exit();
        std::env::remove_var("QS_FILES_VAULT");
        std::env::remove_var("QS_FILES_VAULT_CIPHER");
        let _ = fs::remove_dir_all(&base);
    }
}
