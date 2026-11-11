.pragma library

// Anki field HTML turned into plain text for the shell's own faces (the review card and the browser's editor).

function strip(h) {
    return (h || "").replace(/<style[\s\S]*?<\/style>/gi, "").replace(/\[sound:[^\]]*\]/g, "")
        .replace(/<br\s*\/?>/gi, "\n").replace(/<[^>]*>/g, "").replace(/&nbsp;/g, " ").replace(/&lt;/g, "<")
        .replace(/&gt;/g, ">").replace(/&quot;/g, "\"").replace(/&#39;/g, "'").replace(/&amp;/g, "&").trim();
}

// Yomitan's glossary HTML: one <li data-dictionary> per sense (or a bare div for a single one), an <i>(tags)</i>
// and the glosses as <li>s or "|"-separated spans
function parseSenses(html) {
    const h = (html || "").replace(/<style[\s\S]*?<\/style>/gi, "");
    const parts = /data-dictionary/.test(h) ? h.split(/<li[^>]*data-dictionary[^>]*>/i).slice(1) : [h];
    const out = [];
    for (let p of parts) {
        let tags = [];
        const tm = p.match(/<i>\(([^)]*)\)<\/i>/i);
        if (tm) {
            // the leading number is the sense's popularity rank and the last item the dictionary's name
            tags = tm[1].split(",").map(s => s.trim()).filter(s => s !== "" && !/^\d+$/.test(s) && !/\[|JMdict/i.test(s));
            p = p.replace(tm[0], "");
        }
        const gloss = strip(p.replace(/<span[^>]*>\s*\|\s*<\/span>/gi, "\u0001").replace(/<\/li>/gi, "\u0001"))
            .split("\u0001").map(s => s.trim()).filter(s => s !== "");
        if (gloss.length > 0)
            out.push({ tags: tags, gloss: gloss });
    }
    if (out.length === 0 && strip(html) !== "")
        out.push({ tags: [], gloss: [strip(html)] });
    return out;
}
