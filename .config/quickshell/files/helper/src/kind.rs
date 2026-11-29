//! What a file is, for the icon and the special views: from the extension, else a look at its first bytes.

use std::fs::File;
use std::io::Read;
use std::path::Path;

pub fn of_ext(ext: &str) -> Option<&'static str> {
    let e = ext.to_ascii_lowercase();
    Some(match e.as_str() {
        "png" | "jpg" | "jpeg" | "gif" | "webp" | "svg" | "avif" | "bmp" | "tif" | "tiff" | "heic" | "jxl" | "ico" => "image",
        "mkv" | "mp4" | "webm" | "avi" | "mov" | "m4v" | "flv" | "wmv" | "ts" | "m2ts" => "video",
        "mp3" | "flac" | "ogg" | "opus" | "wav" | "m4a" | "aac" | "wma" => "audio",
        "pdf" => "pdf",
        "zip" | "tar" | "gz" | "tgz" | "xz" | "7z" | "rar" | "zst" | "bz2" | "cbz" | "cbr" | "cb7" | "lz4" => "archive",
        "qml" | "js" | "mjs" | "rs" | "c" | "cc" | "cpp" | "h" | "hpp" | "sh" | "zsh" | "fish" | "py" | "lua" | "json" | "toml"
        | "yaml" | "yml" | "go" | "java" | "kt" | "css" | "scss" | "html" | "xml" => "code",
        "txt" | "md" | "srt" | "ass" | "ssa" | "vtt" | "log" | "csv" | "ini" | "conf" | "cfg" => "text",
        "doc" | "docx" | "odt" | "rtf" | "epub" | "xls" | "xlsx" | "ods" | "ppt" | "pptx" | "odp" => "document",
        "ttf" | "otf" | "woff" | "woff2" => "font",
        "appimage" | "exe" | "msi" | "bat" | "cmd" | "lnk" | "deb" | "rpm" => "program",
        _ => return None,
    })
}

/// Magic bytes for files without a known extension. Reads only regular files (a FIFO would block).
pub fn sniff(path: &Path) -> &'static str {
    let mut buf = [0u8; 16];
    let n = match File::open(path).and_then(|mut f| f.read(&mut buf)) {
        Ok(n) => n,
        Err(_) => return "file",
    };
    let b = &buf[..n];
    if b.starts_with(b"\x89PNG") || b.starts_with(b"\xff\xd8\xff") || b.starts_with(b"GIF8") || (b.starts_with(b"RIFF") && b.get(8..12) == Some(b"WEBP")) {
        "image"
    } else if b.starts_with(b"%PDF") {
        "pdf"
    } else if b.starts_with(b"PK\x03\x04") || b.starts_with(b"\x1f\x8b") || b.starts_with(b"\xfd7zXZ") || b.starts_with(b"7z\xbc\xaf") || b.starts_with(b"\x28\xb5\x2f\xfd") {
        "archive"
    } else if b.starts_with(b"\x7fELF") || b.starts_with(b"MZ") {
        "program"
    } else if b.starts_with(b"#!") {
        "code"
    } else if b.get(4..8) == Some(b"ftyp") || b.starts_with(b"\x1a\x45\xdf\xa3") {
        "video"
    } else if b.starts_with(b"ID3") || b.starts_with(b"fLaC") || b.starts_with(b"OggS") {
        "audio"
    } else if n > 0 && std::str::from_utf8(b).is_ok() {
        "text"
    } else {
        "file"
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ext_and_sniff() {
        assert_eq!(of_ext("JPG"), Some("image"));
        assert_eq!(of_ext("weird"), None);
        let d = std::env::temp_dir().join(format!("qsf-kind-{}", std::process::id()));
        std::fs::create_dir_all(&d).unwrap();
        std::fs::write(d.join("pic"), b"\x89PNG\r\n\x1a\n0000").unwrap();
        std::fs::write(d.join("notes"), b"hello there").unwrap();
        std::fs::write(d.join("blob"), [0u8, 159, 146, 150]).unwrap();
        assert_eq!(sniff(&d.join("pic")), "image");
        assert_eq!(sniff(&d.join("notes")), "text");
        assert_eq!(sniff(&d.join("blob")), "file");
        std::fs::remove_dir_all(&d).unwrap();
    }
}
