//! Windows programs: start them through qs-winrun (files/winrun.sh), list the runners it knows, and read the
//! facts in a PE file's header (exiftool) for Get Info.
//!   winrun {path?, runner?, tool?}  answers {started: true} at once; when the run ends with an error within
//!                                   EARLY, pushes {"event": "winrun_failed", path, error} (the log's last line)
//!                                   when the Proton prefix is still held by an earlier program (Proton waits for
//!                                   it before starting), pushes winrun_waiting {path, name} at once and
//!                                   winrun_ready {path, name} when it is free
//!   winkill                          force-closes what holds the Proton prefix (its wineserver -k) → {killed}
//!   runners {path?}                  {runners: [{id, name, default?}], chosen} (chosen: the path's own runner or "")
//!   winrunner {path, runner}         that program's own runner ("" = the default) → {runner, was}
//!   pe_info {path}                   {description?, product?, company?, version?, copyright?, arch?, ui?}
//!   shortcut {path, action, kind?}   a launcher entry for the program: action "state" → {exists, name, kind},
//!                                    "add" → {name, kind} (writes ~/.local/share/applications/qs-win-<id>.desktop and
//!                                    its icon; kind "game" (default) or "app" files it under Games or Apps),
//!                                    "kind" → {name, kind} moves it, "remove" → {name, kind}
//! The program runs in its own process group with its output in ~/.cache/qs-files/winrun/<name>.log, so it
//! outlives Finder and a closed helper pipe can never kill it.

use std::fs::{self, File};
use std::os::unix::fs::MetadataExt;
use std::os::unix::net::UnixStream;
use std::os::unix::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::thread;
use std::time::{Duration, Instant};

use serde_json::{json, Map, Value};

use crate::proto::Out;

/// a run that fails later than this is the program's own business, not a launch problem
const EARLY: Duration = Duration::from_secs(8);

fn launcher() -> PathBuf {
    let local = dirs::home_dir().unwrap_or_default().join(".local/bin/qs-winrun");
    if local.exists() {
        local
    } else {
        PathBuf::from("qs-winrun")
    }
}

fn log_path(name: &str) -> PathBuf {
    let dir = dirs::cache_dir().unwrap_or_else(|| PathBuf::from("/tmp")).join("qs-files/winrun");
    let _ = fs::create_dir_all(&dir);
    let safe: String = name.chars().map(|c| if c == '/' { '_' } else { c }).collect();
    dir.join(format!("{safe}.log"))
}

/// the last line worth showing: not empty, trimmed, at most 160 chars
pub fn last_line(text: &str) -> String {
    let line = text.lines().rev().map(str::trim).find(|l| !l.is_empty()).unwrap_or("");
    let mut s: String = line.chars().take(160).collect();
    if line.chars().count() > 160 {
        s.push('…');
    }
    s
}

// ---- per-folder Proton prefixes under /mnt/GAME_DISK/prefixes (matching files/winrun.sh and TV mode)

const DEFAULT_PREFIX_ROOT: &str = "/mnt/GAME_DISK/prefixes";

fn prefix_root() -> PathBuf {
    if let Some(p) = std::env::var_os("QS_WINRUN_PREFIX_ROOT").filter(|s| !s.is_empty()) {
        return PathBuf::from(p);
    }
    PathBuf::from(DEFAULT_PREFIX_ROOT)
}

fn slug(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut dash = false;
    for b in s.bytes() {
        let c = b.to_ascii_lowercase();
        if c.is_ascii_alphanumeric() {
            if dash && !out.is_empty() {
                out.push('-');
            }
            out.push(c as char);
            dash = false;
        } else {
            dash = true;
        }
    }
    out
}

fn is_generic_dir(name: &str) -> bool {
    const GENERIC: &[&str] = &[
        "downloads",
        "desktop",
        "documents",
        "tmp",
        "bin",
        "programs",
        "program files",
        "program files (x86)",
        "drive_c",
        "pfx",
    ];
    GENERIC.iter().any(|g| g.eq_ignore_ascii_case(name))
}

pub fn prefix_for_in(path: &str, root: &Path, home: &Path) -> PathBuf {
    if path.is_empty() {
        return root.join("default");
    }
    let p = Path::new(path);
    let canon = fs::canonicalize(p).unwrap_or_else(|_| p.to_path_buf());
    if let Ok(rel) = canon.strip_prefix(root) {
        let mut comps = rel.components();
        if let (Some(first), Some(_)) = (comps.next(), comps.next()) {
            return root.join(first.as_os_str());
        }
    }
    let dir = canon.parent().unwrap_or_else(|| Path::new("/"));
    let folder = dir.file_name().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
    let stem = canon.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
    let (mut s, key) = if dir == home || dir == Path::new("/") || folder.is_empty() || is_generic_dir(&folder) {
        (slug(&stem), canon.to_string_lossy().into_owned())
    } else {
        (slug(&folder), dir.to_string_lossy().into_owned())
    };
    if s.is_empty() {
        let h = format!("{:x}", md5::compute(key.as_bytes()));
        s = format!("pfx-{}", &h[..12]);
    }
    root.join(s)
}

fn prefix_for(path: &str) -> PathBuf {
    if let Some(p) = std::env::var_os("QS_WINRUN_PREFIX").filter(|s| !s.is_empty()) {
        return PathBuf::from(p);
    }
    prefix_for_in(path, &prefix_root(), &dirs::home_dir().unwrap_or_default())
}

/// wine's per-prefix server folder: /tmp/.wine-<uid>/server-<dev>-<inode> (hex) of the prefix folder
fn server_dir(prefix: &Path) -> Option<PathBuf> {
    let m = fs::metadata(prefix).ok()?;
    Some(PathBuf::from(format!("/tmp/.wine-{}/server-{:x}-{:x}", m.uid(), m.dev(), m.ino())))
}
/// the wineserver holding `prefix` (it runs from its server folder), if one answers on its socket
fn holder(prefix: &Path) -> Option<u32> {
    let dir = server_dir(prefix)?;
    UnixStream::connect(dir.join("socket")).ok()?;
    fs::read_dir("/proc").ok()?.flatten().find_map(|e| {
        let pid: u32 = e.file_name().to_str()?.parse().ok()?;
        let comm = fs::read_to_string(e.path().join("comm")).ok()?;
        (comm.trim() == "wineserver" && fs::read_link(e.path().join("cwd")).ok()? == dir).then_some(pid)
    })
}

pub fn winkill(req: &Value) -> Result<Value, String> {
    let prefix = req
        .get("prefix")
        .and_then(Value::as_str)
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| prefix_for(req.get("path").and_then(Value::as_str).unwrap_or("")));
    let Some(pid) = holder(&prefix) else {
        return Ok(json!({ "killed": false }));
    };
    // its own binary, so the protocol matches; plain SIGKILL if that doesn't end it
    if let Ok(exe) = fs::read_link(format!("/proc/{pid}/exe")) {
        let _ = Command::new(exe).arg("-k").env("WINEPREFIX", &prefix).stdout(Stdio::null()).stderr(Stdio::null()).status();
    }
    let start = Instant::now();
    while Path::new(&format!("/proc/{pid}")).exists() && start.elapsed() < Duration::from_secs(3) {
        thread::sleep(Duration::from_millis(100));
    }
    if Path::new(&format!("/proc/{pid}")).exists() {
        unsafe {
            libc::kill(pid as i32, libc::SIGKILL);
        }
    }
    Ok(json!({ "killed": true }))
}

pub fn run(req: &Value, out: &Out) -> Result<Value, String> {
    let path = req.get("path").and_then(Value::as_str).unwrap_or("").to_string();
    let runner = req.get("runner").and_then(Value::as_str).unwrap_or("");
    let tool = req.get("tool").and_then(Value::as_str).unwrap_or("");
    if path.is_empty() && tool.is_empty() {
        return Err("nothing to run".into());
    }
    let mut cmd = Command::new(launcher());
    if !runner.is_empty() {
        cmd.args(["--runner", runner]);
    }
    if !tool.is_empty() {
        cmd.args(["--tool", tool]);
    }
    if !path.is_empty() {
        cmd.arg("--").arg(&path);
    }
    let name = if !tool.is_empty() { tool.to_string() } else { Path::new(&path).file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default() };
    let log = log_path(&name);
    let err = File::create(&log).map_err(|e| e.to_string())?;
    let mut child = cmd
        .stdin(Stdio::null())
        .stdout(err.try_clone().map_err(|e| e.to_string())?)
        .stderr(err)
        .process_group(0)
        .spawn()
        .map_err(|e| format!("qs-winrun: {e}"))?;
    // Proton runs wait for an earlier program's wineserver in the same prefix: say so, and when it ends
    let picked = if runner.is_empty() { choice(&path).unwrap_or_default() } else { runner.to_string() };
    let proton = picked.is_empty() || picked.starts_with("proton");
    let prefix = if proton { Some(prefix_for(&path)) } else { None };
    let mut held = prefix.as_deref().and_then(holder);
    if held.is_some() {
        out.event(
            "winrun_waiting",
            json!({ "path": path, "name": name, "prefix": prefix.as_deref().map(|p| p.to_string_lossy().into_owned()).unwrap_or_default() }),
        );
    }
    let out = out.clone();
    thread::spawn(move || {
        let mut start = Instant::now();
        while held.is_some() || start.elapsed() < EARLY {
            if let Some(pid) = held {
                if !Path::new(&format!("/proc/{pid}")).exists() {
                    held = None;
                    start = Instant::now();
                    out.event("winrun_ready", json!({ "path": path, "name": name }));
                }
            }
            match child.try_wait() {
                Ok(Some(status)) => {
                    if !status.success() {
                        let text = fs::read_to_string(&log).unwrap_or_default();
                        let mut error = last_line(&text);
                        if error.is_empty() {
                            error = format!("exited with code {}", status.code().unwrap_or(-1));
                        }
                        out.event("winrun_failed", json!({ "path": path, "error": error, "log": log.to_string_lossy() }));
                    }
                    return;
                }
                Ok(None) => thread::sleep(Duration::from_millis(150)),
                Err(_) => return,
            }
        }
        // still running: reap it whenever it ends, so it never lingers as a zombie
        let _ = child.wait();
    });
    Ok(json!({ "started": true }))
}

/// `path` (optional): also the runner picked for that program, "" for none
pub fn runners(req: &Value) -> Result<Value, String> {
    let o = Command::new(launcher()).arg("--list").output().map_err(|e| format!("qs-winrun: {e}"))?;
    let list: Vec<Value> = String::from_utf8_lossy(&o.stdout).lines().filter_map(|l| serde_json::from_str(l).ok()).collect();
    let chosen = req.get("path").and_then(Value::as_str).map(|p| choice(p).unwrap_or_default()).unwrap_or_default();
    Ok(json!({ "runners": list, "chosen": chosen }))
}

// ---- each program's own runner: qs-files/winrunners.tsv, `<real path>\t<runner id>`, read by qs-winrun too
fn choices_file() -> PathBuf {
    data_dir().join("qs-files/winrunners.tsv")
}
fn real(path: &str) -> String {
    fs::canonicalize(path).map(|p| p.to_string_lossy().into_owned()).unwrap_or_else(|_| path.to_string())
}
fn choice_in(text: &str, path: &str) -> Option<String> {
    text.lines().filter_map(|l| l.split_once('\t')).filter(|(p, _)| *p == path).last().map(|(_, r)| r.to_string())
}
fn with_choice(text: &str, path: &str, runner: &str) -> String {
    let mut out: String = text.lines().filter(|l| l.split_once('\t').is_none_or(|(p, _)| p != path)).map(|l| format!("{l}\n")).collect();
    if !runner.is_empty() {
        out.push_str(&format!("{path}\t{runner}\n"));
    }
    out
}
pub fn choice(path: &str) -> Option<String> {
    choice_in(&fs::read_to_string(choices_file()).ok()?, &real(path))
}
/// {path, runner}: pick the runner a program starts with ("" = back to the default)
pub fn set_runner(req: &Value) -> Result<Value, String> {
    let path = real(req.get("path").and_then(Value::as_str).ok_or("no path")?);
    let runner = req.get("runner").and_then(Value::as_str).unwrap_or("");
    if path.contains(['\t', '\n']) || runner.contains(['\t', '\n']) {
        return Err("this file's name can't hold a runner choice".into());
    }
    let file = choices_file();
    let was = fs::read_to_string(&file).unwrap_or_default();
    let _ = fs::create_dir_all(file.parent().unwrap());
    fs::write(&file, with_choice(&was, &path, runner)).map_err(|e| e.to_string())?;
    Ok(json!({ "runner": runner, "was": choice_in(&was, &path).unwrap_or_default() }))
}

/// exiftool's JSON for one file → the facts Get Info shows. MachineType and Subsystem come as numbers (`#`).
pub fn parse_pe(v: &Value) -> Value {
    let mut m = Map::new();
    let s = |k: &str| v.get(k).map(|x| match x {
        Value::String(s) => s.trim().to_string(),
        Value::Number(n) => n.to_string(),
        _ => String::new(),
    }).filter(|s| !s.is_empty());
    for (from, to) in [("FileDescription", "description"), ("ProductName", "product"), ("CompanyName", "company"), ("LegalCopyright", "copyright")] {
        if let Some(x) = s(from) {
            m.insert(to.into(), x.into());
        }
    }
    if let Some(x) = s("ProductVersion").or_else(|| s("FileVersion")) {
        m.insert("version".into(), x.into());
    }
    let arch = match v.get("MachineType").and_then(Value::as_u64) {
        Some(0x14c) => Some("32-bit"),
        Some(0x8664) => Some("64-bit"),
        Some(0xaa64) => Some("ARM 64-bit"),
        _ => None,
    };
    if let Some(a) = arch {
        m.insert("arch".into(), a.into());
    }
    let ui = match v.get("Subsystem").and_then(Value::as_u64) {
        Some(2) => Some("Windows app"),
        Some(3) => Some("Console"),
        _ => None,
    };
    if let Some(u) = ui {
        m.insert("ui".into(), u.into());
    }
    Value::Object(m)
}

pub fn pe_info(path: &Path) -> Result<Value, String> {
    let o = Command::new("exiftool")
        .args(["-j", "-FileDescription", "-ProductName", "-CompanyName", "-ProductVersion", "-FileVersion", "-LegalCopyright", "-MachineType#", "-Subsystem#", "--"])
        .arg(path)
        .output()
        .map_err(|e| format!("exiftool: {e}"))?;
    let v: Value = serde_json::from_slice(&o.stdout).map_err(|e| format!("exiftool: {e}"))?;
    Ok(v.get(0).map(parse_pe).unwrap_or_else(|| json!({})))
}

// ---- launcher shortcuts: one .desktop per program path, named after it, its icon pulled out of the exe

fn data_dir() -> PathBuf {
    dirs::data_dir().unwrap_or_else(|| dirs::home_dir().unwrap_or_default().join(".local/share"))
}
fn shortcut_id(path: &Path) -> String {
    let h = format!("{:x}", md5::compute(path.to_string_lossy().as_bytes()));
    format!("qs-win-{}", &h[..12])
}
fn shortcut_file(path: &Path) -> PathBuf {
    data_dir().join("applications").join(format!("{}.desktop", shortcut_id(path)))
}
fn icon_file(path: &Path) -> PathBuf {
    data_dir().join("qs-files/winicons").join(format!("{}.png", shortcut_id(path)))
}

/// the name a launcher shows: the program's own product name or description, else its folder's name (games
/// live in folders named after them), else the file name without its extension
pub fn shortcut_name(path: &Path, pe: &Value) -> String {
    for k in ["product", "description"] {
        if let Some(s) = pe.get(k).and_then(Value::as_str).filter(|s| !s.trim().is_empty()) {
            return s.trim().to_string();
        }
    }
    let stem = path.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
    let home = dirs::home_dir().unwrap_or_default();
    match path.parent() {
        Some(dir) if dir != home && dir.parent().is_some() => {
            let folder = dir.file_name().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
            let generic = ["Downloads", "Desktop", "Documents", "tmp", "bin", "Programs", "Program Files", "Program Files (x86)", "drive_c"];
            if folder.is_empty() || generic.iter().any(|g| g.eq_ignore_ascii_case(&folder)) {
                stem
            } else {
                folder
            }
        }
        _ => stem,
    }
}

/// a desktop-entry Exec argument: double-quoted, with the reserved characters escaped, % doubled
pub fn exec_arg(s: &str) -> String {
    let mut o = String::from("\"");
    for c in s.chars() {
        match c {
            '"' | '`' | '$' | '\\' => {
                o.push('\\');
                o.push(c);
            }
            '%' => o.push_str("%%"),
            _ => o.push(c),
        }
    }
    o.push('"');
    o
}
/// a desktop-entry string value: one line, backslashes escaped
fn entry_str(s: &str) -> String {
    s.replace('\\', "\\\\").replace('\n', " ").replace('\r', " ").replace('\t', " ")
}

/// the launcher files a shortcut under Games for Categories=Game, under Apps for anything else (Utility)
fn categories(kind: &str) -> &'static str {
    if kind == "app" { "Utility;" } else { "Game;" }
}
fn kind_of(text: &str) -> &'static str {
    let game = text.lines().find_map(|l| l.strip_prefix("Categories=")).is_some_and(|c| c.split(';').any(|c| c == "Game"));
    if game { "game" } else { "app" }
}
fn with_kind(text: &str, kind: &str) -> String {
    let mut out: Vec<String> = text.lines().filter(|l| !l.starts_with("Categories=")).map(str::to_string).collect();
    let at = out.iter().position(|l| l.starts_with("Icon=")).map_or(out.len(), |i| i + 1);
    out.insert(at, format!("Categories={}", categories(kind)));
    out.join("\n") + "\n"
}

fn read_name(file: &Path) -> Option<String> {
    fs::read_to_string(file).ok()?.lines().find_map(|l| l.strip_prefix("Name=").map(str::to_string))
}

/// upscale tiny (often pixel-art) icons by whole pixels and apply a rounded-square mask, keeping existing alpha
fn prepare_icon(icon: &Path) {
    let _ = Command::new("magick")
        .arg(icon)
        .args([
            "-filter",
            "point",
            "-resize",
            "128x128<",
            "-alpha",
            "set",
            "(",
            "+clone",
            "-alpha",
            "transparent",
            "-fill",
            "white",
            "-draw",
            "roundrectangle 0,0 %[fx:w-1],%[fx:h-1] %[fx:w*0.24],%[fx:h*0.24]",
            ")",
            "-compose",
            "DstIn",
            "-composite",
        ])
        .arg(icon)
        .status();
}

pub fn shortcut(req: &Value) -> Result<Value, String> {
    let path = PathBuf::from(req.get("path").and_then(Value::as_str).ok_or("no path")?);
    let action = req.get("action").and_then(Value::as_str).unwrap_or("state");
    let file = shortcut_file(&path);
    match action {
        "state" => {
            let name = read_name(&file);
            let kind = fs::read_to_string(&file).map(|t| kind_of(&t)).unwrap_or("game");
            Ok(json!({ "exists": name.is_some(), "name": name.unwrap_or_default(), "kind": kind }))
        }
        // move an existing shortcut between the launcher's Games and Apps
        "kind" => {
            let text = fs::read_to_string(&file).map_err(|e| e.to_string())?;
            let kind = req.get("kind").and_then(Value::as_str).unwrap_or("game");
            fs::write(&file, with_kind(&text, kind)).map_err(|e| e.to_string())?;
            Ok(json!({ "name": read_name(&file).unwrap_or_default(), "kind": kind_of(&with_kind(&text, kind)) }))
        }
        "remove" => {
            let name = read_name(&file).unwrap_or_default();
            let kind = fs::read_to_string(&file).map(|t| kind_of(&t)).unwrap_or("game");
            fs::remove_file(&file).map_err(|e| e.to_string())?;
            let _ = fs::remove_file(icon_file(&path));
            Ok(json!({ "name": name, "kind": kind }))
        }
        "add" => {
            if !path.is_file() {
                return Err(format!("no such file: {}", path.display()));
            }
            let pe = pe_info(&path).unwrap_or_else(|_| json!({}));
            let name = shortcut_name(&path, &pe);
            let icon = icon_file(&path);
            let _ = fs::create_dir_all(icon.parent().unwrap());
            let got_icon = Command::new("exe-thumbnailer")
                .args(["-s", "256"])
                .arg(&path)
                .arg(&icon)
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .map(|s| s.success() && icon.exists())
                .unwrap_or(false);
            if got_icon {
                prepare_icon(&icon);
            }
            let icon_value = if got_icon { icon.to_string_lossy().into_owned() } else { "wine".into() };
            let comment = pe.get("description").and_then(Value::as_str).filter(|d| *d != name).unwrap_or("Windows program");
            let kind = req.get("kind").and_then(Value::as_str).unwrap_or("game");
            let text = format!(
                "[Desktop Entry]\nType=Application\nName={}\nComment={}\nExec={} {}\nIcon={}\nCategories={}\nTerminal=false\nX-QS-Source={}\n",
                entry_str(&name),
                entry_str(comment),
                exec_arg(&launcher().to_string_lossy()),
                exec_arg(&path.to_string_lossy()),
                entry_str(&icon_value),
                categories(kind),
                entry_str(&path.to_string_lossy()),
            );
            let _ = fs::create_dir_all(file.parent().unwrap());
            fs::write(&file, &text).map_err(|e| e.to_string())?;
            Ok(json!({ "name": name, "kind": kind_of(&text) }))
        }
        _ => Err(format!("unknown action {action}")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pe_facts() {
        let v = json!({ "SourceFile": "a.exe", "MachineType": 332, "Subsystem": 2, "ProductName": "Touhou", "FileVersion": "1.00", "CompanyName": " " });
        let r = parse_pe(&v);
        assert_eq!(r["arch"], "32-bit");
        assert_eq!(r["ui"], "Windows app");
        assert_eq!(r["product"], "Touhou");
        assert_eq!(r["version"], "1.00");
        assert!(r.get("company").is_none());
        let bare = parse_pe(&json!({ "MachineType": 34404 }));
        assert_eq!(bare, json!({ "arch": "64-bit" }));
    }

    #[test]
    fn shortcut_names() {
        let none = json!({});
        assert_eq!(shortcut_name(Path::new("/mnt/G/Touhou 14/th14.exe"), &none), "Touhou 14");
        assert_eq!(shortcut_name(Path::new("/mnt/G/Downloads/setup.exe"), &none), "setup");
        assert_eq!(shortcut_name(Path::new("/x/Game/a.exe"), &json!({ "product": "Real Name" })), "Real Name");
    }

    #[test]
    fn shortcut_kinds() {
        let t = "[Desktop Entry]\nName=X\nIcon=wine\nCategories=Game;\nTerminal=false\n";
        assert_eq!(kind_of(t), "game");
        let a = with_kind(t, "app");
        assert_eq!(a, "[Desktop Entry]\nName=X\nIcon=wine\nCategories=Utility;\nTerminal=false\n");
        assert_eq!(kind_of(&a), "app");
        assert_eq!(with_kind(&a, "game"), t);
        assert_eq!(kind_of("[Desktop Entry]\nName=X\n"), "app");
    }

    #[test]
    fn runner_choices() {
        let t = with_choice("", "/a b.exe", "wine");
        assert_eq!(t, "/a b.exe\twine\n");
        let t = with_choice(&t, "/c.exe", "proton:GE-Proton10-1");
        assert_eq!(choice_in(&t, "/a b.exe").as_deref(), Some("wine"));
        let t = with_choice(&t, "/a b.exe", "bottles");
        assert_eq!(t, "/c.exe\tproton:GE-Proton10-1\n/a b.exe\tbottles\n");
        assert_eq!(with_choice(&t, "/c.exe", ""), "/a b.exe\tbottles\n");
        assert_eq!(choice_in(&t, "/x.exe"), None);
    }

    #[test]
    fn exec_quoting() {
        assert_eq!(exec_arg("/a b/100% \"x\" $y.exe"), "\"/a b/100%% \\\"x\\\" \\$y.exe\"");
    }

    #[test]
    fn last_lines() {
        assert_eq!(last_line("a\nerr: boom  \n\n"), "err: boom");
        assert_eq!(last_line(""), "");
        assert_eq!(last_line(&"x".repeat(200)).chars().count(), 161);
    }

    #[test]
    fn prefix_paths() {
        let root = Path::new("/mnt/GAME_DISK/prefixes");
        let home = Path::new("/home/niconico");
        assert_eq!(
            prefix_for_in("/mnt/GAME_DISK/Touhou 14 - Double-Dealing Character/th14.exe", root, home),
            PathBuf::from("/mnt/GAME_DISK/prefixes/touhou-14-double-dealing-character")
        );
        assert_eq!(
            prefix_for_in("/home/niconico/Downloads/Setup 1.0.exe", root, home),
            PathBuf::from("/mnt/GAME_DISK/prefixes/setup-1-0")
        );
        assert_eq!(
            prefix_for_in("/mnt/GAME_DISK/prefixes/dungeons/drive_c/Games/run.exe", root, home),
            PathBuf::from("/mnt/GAME_DISK/prefixes/dungeons")
        );
        assert_eq!(
            prefix_for_in("", root, home),
            PathBuf::from("/mnt/GAME_DISK/prefixes/default")
        );
        let jp = prefix_for_in("/mnt/GAME_DISK/東方紅魔郷/game.exe", root, home);
        assert!(jp.file_name().unwrap().to_string_lossy().starts_with("pfx-"));
        // two exes in the same non-ASCII folder share a prefix
        assert_eq!(jp, prefix_for_in("/mnt/GAME_DISK/東方紅魔郷/config.exe", root, home));
    }

    #[test]
    fn icon_mask_rounds_corners() {
        let p = std::env::temp_dir().join(format!("qs-winicon-test-{}.png", std::process::id()));
        let ok = Command::new("magick").args(["-size", "32x32", "xc:red"]).arg(&p).status().map(|s| s.success()).unwrap_or(false);
        if !ok {
            return;
        }
        prepare_icon(&p);
        let corner = Command::new("magick").arg(&p).args(["-format", "%[fx:p{0,0}.a]", "info:"]).output().unwrap();
        let center = Command::new("magick").arg(&p).args(["-format", "%[fx:p{64,64}.a]", "info:"]).output().unwrap();
        let _ = fs::remove_file(&p);
        assert_eq!(String::from_utf8_lossy(&corner.stdout).trim(), "0");
        assert_eq!(String::from_utf8_lossy(&center.stdout).trim(), "1");
    }
}
