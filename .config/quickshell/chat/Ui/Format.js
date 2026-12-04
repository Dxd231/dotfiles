.pragma library

// HTML-safe roleplay message formatter for QtQuick Text / TextEdit (Text.RichText):
//   - Escapes &, <, >
//   - **bold** -> <b>...</b>
//   - *narration / action* -> <i style="color: <narrationColor>">...</i>
//   - Double newlines -> spaced paragraphs; single newlines -> <br/>
function escapeHtml(s) {
    return (s || "")
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;");
}

function formatInline(text, narrationColor) {
    let out = escapeHtml(text);
    // Bold first (**...**), using a sentinel so single-* regex doesn't touch it
    out = out.replace(/\*\*([^\n*][^\n]*?[^\n*]|[^\n*])\*\*/g, "<b>$1</b>");
    // Italic narration (*...*) in muted narration color
    const col = narrationColor || "#b5b0a4";
    out = out.replace(/\*([^\n*]+?)\*/g, "<i style=\"color:" + col + ";\">$1</i>");
    // Single newlines within a paragraph
    out = out.replace(/\n/g, "<br/>");
    return out;
}

function formatMessage(raw, narrationColor) {
    const src = (raw || "").replace(/\r\n/g, "\n").trim();
    if (src === "")
        return "";
    const paras = src.split(/\n{2,}/);
    const parts = [];
    for (let i = 0; i < paras.length; i++) {
        const p = paras[i].trim();
        if (p === "")
            continue;
        const style = i === 0 ? "margin-top:0px;margin-bottom:0px;" : "margin-top:10px;margin-bottom:0px;";
        parts.push("<p style=\"" + style + "\">" + formatInline(p, narrationColor) + "</p>");
    }
    return parts.join("");
}

function formatTimestamp(tsSec) {
    if (!tsSec || tsSec <= 0)
        return "";
    const now = Date.now() / 1000;
    const diff = Math.max(0, Math.floor(now - tsSec));
    if (diff < 60)
        return "Just now";
    if (diff < 3600)
        return Math.floor(diff / 60) + "m ago";
    const d = new Date(tsSec * 1000);
    if (diff < 86400) {
        const hh = ("0" + d.getHours()).slice(-2);
        const mm = ("0" + d.getMinutes()).slice(-2);
        return hh + ":" + mm;
    }
    const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
    return months[d.getMonth()] + " " + d.getDate();
}
