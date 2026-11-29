.pragma library

// Show names from file paths: a copy of m3e-mpv's qml/library/Library.js, itself a port of the shell's
// Immersion.parsePath, so the keys match the AniList matches the shell stored. Keep the three in step.

function stripTags(s) {
    let t = String(s).replace(/\[[^\]]*\]|\([^)]*\)|【[^】]*】/g, " ").replace(/[_]+/g, " ").replace(/\s+/g, " ").trim();
    // "Some.Show.S02E03.1080p": dots stand in for spaces when there are no spaces at all
    if (t.indexOf(" ") < 0 && (t.match(/\./g) || []).length >= 2)
        t = t.replace(/\./g, " ").replace(/\s+/g, " ").trim();
    return t;
}

function parsePath(path, title, home) {
    path = String(path || "");
    title = String(title || "");
    if (path === "")
        return {name: "Unknown", key: "unknown", episode: "", epNum: 0, season: 0};
    if (/^[a-z]+:\/\//i.test(path)) {
        const n = stripTags(title) || path;
        return {name: n, key: n.toLowerCase(), episode: "", epNum: 0, season: 0};
    }
    const parts = path.split("/").filter(p => p !== "");
    const file = stripTags((parts[parts.length - 1] || "").replace(/\.[A-Za-z0-9]{2,4}$/, ""));
    let season = 0, ep = "", token = "", m;
    if ((m = file.match(/\bS(\d{1,2})\s*E(\d{1,3})(?:v\d)?\b/i))) {
        season = Number(m[1]);
        ep = String(Number(m[2]));
        token = m[0];
    } else if ((m = file.match(/(?:^|[\s.\-])(?:EP|E|Episode)\s*\.?(\d{1,3})\b/i))) {
        ep = String(Number(m[1]));
        token = m[0];
    } else if ((m = file.match(/\s[-–]\s*(\d{1,3})(?:v\d)?(?=\s|$)/))) {
        ep = String(Number(m[1]));
        token = m[0];
    }
    const seasonRe = /^(season\s*\d+|\d+(?:st|nd|rd|th)\s+season|s\d+|specials?|extras?|ova|oad|movies?)$/i;
    const genericRe = /^(videos?|downloads?|animes?|tv|tmp|anime|media|shows?)$/i;
    let folder = stripTags(parts.length >= 2 ? parts[parts.length - 2] : "");
    const folderSeason = folder.match(/(?:^|[\s\-–]+)(?:(?:S|Season\s*)(\d{1,2})|(\d{1,2})(?:st|nd|rd|th)\s+Season)$/i);
    if (folderSeason && season === 0)
        season = Number(folderSeason[1] || folderSeason[2]);
    folder = folder.replace(/(?:^|[\s\-–]+)(?:(?:S|Season\s*)\d{1,2}|\d{1,2}(?:st|nd|rd|th)\s+Season)$/i, "").trim();
    if ((folder === "" || seasonRe.test(folder)) && parts.length >= 3) {
        const up = stripTags(parts[parts.length - 3]);
        folder = up.replace(/(?:^|[\s\-–]+)(?:(?:S|Season\s*)\d{1,2}|\d{1,2}(?:st|nd|rd|th)\s+Season)$/i, "").trim();
    }
    let name;
    if (ep !== "" && folder !== "" && !genericRe.test(folder) && folder !== home && !seasonRe.test(folder))
        name = folder;
    else
        name = file.replace(token, " ").replace(/[\s\-–.]+$/, "").replace(/\s+/g, " ").trim() || file;
    if (name === "") {
        // everything sat in brackets ("[Group][Show][01][1080p]"): take the longest group that isn't a tag
        const raw = parts.slice(-3).reverse().find(x => stripTags(x) === "" && /\[[^\]]*[A-Za-z]{3}/.test(x)) || "";
        const groups = (raw.match(/\[[^\]]*\]/g) || []).map(g => g.slice(1, -1))
            .filter(g => /[A-Za-z]{3}/.test(g) && !/^(DBD|BD|BDRip)/i.test(g) && !/\d{3,4}p/i.test(g));
        const best = groups.sort((x, y) => y.length - x.length)[0];
        if (best)
            name = best;
    }
    const label = ep === "" ? "" : (season > 0 ? "S" + season + "E" + ep : "E" + ep);
    return {name: name, key: name.toLowerCase(), episode: label, epNum: Number(ep) || 0, season: season};
}

// "just now", "5 min ago", "3 h ago", "yesterday", "4 days ago", "3 weeks ago"
function ago(epoch, now) {
    const s = Math.max(0, now - epoch);
    if (s < 90) return "just now";
    if (s < 3600) return Math.round(s / 60) + " min ago";
    if (s < 86400) return Math.round(s / 3600) + " h ago";
    const d = Math.floor(s / 86400);
    if (d === 1) return "yesterday";
    if (d < 14) return d + " days ago";
    if (d < 60) return Math.floor(d / 7) + " weeks ago";
    return Math.floor(d / 30) + " months ago";
}

// release folders like "Show S01 1080p BDRip x265-GROUP": the title ends at the first tag (the shell's Immersion.showName)
function showName(n) {
    return String(n).replace(/\s+(S\d{1,2}(-S?\d{1,2})?|\d{3,4}p|BDRip|WEBRip|Dual Audio)\b.*$/i, "").trim() || String(n);
}
