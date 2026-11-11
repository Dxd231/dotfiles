.pragma library

// What a file is, from its name, and the glyph for each kind. Shared by the shell (Launcher, Downloads,
// Quick Look) and Files (whose helper also sniffs files without an extension and adds document, font,
// program and link). Services-free, so FilePreview can use it in either instance.

function of(name) {
    const ext = (name.match(/\.([^.]+)$/) || [, ""])[1].toLowerCase();
    if (/^(png|jpe?g|gif|webp|svg|avif|bmp|tiff?|heic|jxl)$/.test(ext)) return "image";
    if (/^(mkv|mp4|webm|avi|mov|m4v|flv|wmv)$/.test(ext)) return "video";
    if (/^(mp3|flac|ogg|opus|wav|m4a|aac)$/.test(ext)) return "audio";
    if (ext === "pdf") return "pdf";
    if (/^(zip|tar|gz|xz|7z|rar|zst|bz2|cbz|cbr)$/.test(ext)) return "archive";
    if (/^(qml|js|ts|py|rs|c|cc|cpp|h|hpp|sh|lua|json|toml|ya?ml|go|java)$/.test(ext)) return "code";
    return "text";
}

function glyph(kind) {
    return ({
        folder: "folder", image: "image", video: "movie", audio: "music_note", pdf: "picture_as_pdf",
        archive: "folder_zip", code: "code", text: "description", document: "article", font: "font_download",
        program: "terminal", link: "link_off"
    })[kind] || "draft";
}
