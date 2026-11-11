.pragma library
.import "../Components/FileKind.js" as FileKind

// Sizes the way Finder and Nautilus show them (powers of 1000).
function size(b) {
    if (b < 1000)
        return b + (b === 1 ? " byte" : " bytes");
    const u = ["kB", "MB", "GB", "TB", "PB"];
    let v = b / 1000, i = 0;
    while (v >= 1000 && i < u.length - 1) {
        v /= 1000;
        i++;
    }
    return (v < 10 ? v.toFixed(1) : Math.round(v)) + " " + u[i];
}

const _months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
function _hm(d) {
    return d.getHours() + ":" + String(d.getMinutes()).padStart(2, "0");
}
// "Today 14:03", "Yesterday 09:12", "3 Nov 14:03", "3 Nov 2024"
function date(secs) {
    if (!secs)
        return "";
    const d = new Date(secs * 1000), now = new Date();
    const day = x => new Date(x.getFullYear(), x.getMonth(), x.getDate()).getTime();
    const diff = Math.round((day(now) - day(d)) / 86400000);
    if (diff === 0)
        return "Today " + _hm(d);
    if (diff === 1)
        return "Yesterday " + _hm(d);
    if (d.getFullYear() === now.getFullYear())
        return d.getDate() + " " + _months[d.getMonth()] + " " + _hm(d);
    return d.getDate() + " " + _months[d.getMonth()] + " " + d.getFullYear();
}

function glyph(kind) {
    return FileKind.glyph(kind);
}

function kindName(kind) {
    return ({
        folder: "Folder", image: "Picture", video: "Video", audio: "Audio", pdf: "PDF", archive: "Archive",
        code: "Code", text: "Text", document: "Document", font: "Font", program: "Program", link: "Broken link"
    })[kind] || "File";
}

// which colour family a kind's icon well uses: [container, on-container] role names. Big previews draw
// folders as a tonal folder (Thumb), so this well is the small one; reading kinds (text, code, documents)
// sit on tertiary, bundles and sound on secondary, the rest stays neutral.
function tone(kind) {
    switch (kind) {
    case "folder":
        return ["surface_container_high", "primary"];
    case "image":
    case "video":
    case "text":
    case "code":
    case "pdf":
    case "document":
        return ["tertiary_container", "on_tertiary_container"];
    case "audio":
    case "archive":
        return ["secondary_container", "on_secondary_container"];
    default:
        return ["surface_container_highest", "on_surface_variant"];
    }
}

// the name without its extension, for the part rename selects first
function stemLength(name, dir) {
    if (dir)
        return name.length;
    const i = name.lastIndexOf(".");
    return i > 0 ? i : name.length;
}

function _esc(s) {
    return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}
// A name as styled text with the words of a search marked (bold in `color`). Case-insensitive; the marks
// of overlapping words merge. Plain escaped text when there are no words or case-folding changes the length.
function mark(name, words, color) {
    if (!words || !words.length)
        return _esc(name);
    const low = name.toLowerCase();
    if (low.length !== name.length)
        return _esc(name);
    const hit = new Array(name.length).fill(false);
    words.forEach(w => {
        if (!w)
            return;
        let i = low.indexOf(w);
        while (i >= 0) {
            for (let k = i; k < i + w.length; k++)
                hit[k] = true;
            i = low.indexOf(w, i + w.length);
        }
    });
    let out = "", run = "", on = false;
    const flush = () => {
        if (run !== "")
            out += on ? "<font color=\"" + color + "\"><b>" + _esc(run) + "</b></font>" : _esc(run);
        run = "";
    };
    for (let k = 0; k < name.length; k++) {
        if (hit[k] !== on) {
            flush();
            on = hit[k];
        }
        run += name[k];
    }
    flush();
    return out;
}

// a folder path as people read it: the home folder as ~
function shortPath(p, home) {
    if (home && p === home)
        return "~";
    if (home && p.startsWith(home + "/"))
        return "~" + p.slice(home.length);
    return p;
}
