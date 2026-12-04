.pragma library

// Geometry of screen-annotate items (Services/Annotate.qml), in the document's logical pixels.
// Item kinds and fields are documented in scripts/annotate.py.

function segDist(px, py, ax, ay, bx, by) {
    const dx = bx - ax, dy = by - ay;
    const l = dx * dx + dy * dy;
    const t = l > 0 ? Math.max(0, Math.min(1, ((px - ax) * dx + (py - ay) * dy) / l)) : 0;
    const cx = ax + t * dx - px, cy = ay + t * dy - py;
    return Math.sqrt(cx * cx + cy * cy);
}

// a rect with a negative size (dragged up/left) made positive
function norm(r) {
    let x = r[0], y = r[1], w = r[2], h = r[3];
    if (w < 0) { x += w; w = -w; }
    if (h < 0) { y += h; h = -h; }
    return [x, y, w, h];
}

// the measured size of a text item (the UI reports it), else a guess from its length
function textSize(it, sizes) {
    const s = sizes && sizes[it.id];
    if (s)
        return s;
    const size = it.size || 24, lines = String(it.t || "").split("\n");
    const pad = it.bg ? [16, 8] : [0, 0];
    const w = it.width || Math.max.apply(null, lines.map(l => l.length)) * size * 0.6;
    return { w: w + 2 * pad[0], h: lines.length * size * 1.3 + 2 * pad[1] };
}

// [x, y, w, h] around the item, stroke included
function bounds(it, sizes) {
    const h = (it.w || 0) / 2;
    switch (it.kind) {
    case "pen":
    case "highlight": {
        const p = it.p;
        let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
        for (let k = 0; k + 1 < p.length; k += 2) {
            x0 = Math.min(x0, p[k]); x1 = Math.max(x1, p[k]);
            y0 = Math.min(y0, p[k + 1]); y1 = Math.max(y1, p[k + 1]);
        }
        return [x0 - h, y0 - h, x1 - x0 + 2 * h, y1 - y0 + 2 * h];
    }
    case "line":
    case "arrow": {
        const e = it.kind === "arrow" ? Math.max(h, Math.max(4 * (it.w || 4), 14) * 0.55) : h;
        const x0 = Math.min(it.a[0], it.b[0]), y0 = Math.min(it.a[1], it.b[1]);
        return [x0 - e, y0 - e, Math.abs(it.b[0] - it.a[0]) + 2 * e, Math.abs(it.b[1] - it.a[1]) + 2 * e];
    }
    case "rect":
    case "ellipse": {
        const r = norm(it.r);
        return [r[0] - h, r[1] - h, r[2] + 2 * h, r[3] + 2 * h];
    }
    case "blur":
    case "pixelate":
        return norm(it.r);
    case "text": {
        const s = textSize(it, sizes);
        return [it.x, it.y, s.w, s.h];
    }
    case "step": {
        const d = it.size || 32;
        return [it.x - d / 2, it.y - d / 2, d, d];
    }
    }
    return [0, 0, 0, 0];
}

function inRect(x, y, r, tol) {
    return x >= r[0] - tol && y >= r[1] - tol && x <= r[0] + r[2] + tol && y <= r[1] + r[3] + tol;
}

// is (x, y) on the item, within `tol` px of what is drawn
function hits(it, x, y, tol, sizes) {
    const reach = (it.w || 0) / 2 + tol;
    switch (it.kind) {
    case "pen":
    case "highlight": {
        const p = it.p;
        if (!inRect(x, y, bounds(it), tol))
            return false;
        if (p.length === 2)
            return Math.hypot(x - p[0], y - p[1]) <= reach;
        for (let k = 0; k + 3 < p.length; k += 2)
            if (segDist(x, y, p[k], p[k + 1], p[k + 2], p[k + 3]) <= reach)
                return true;
        return false;
    }
    case "line":
    case "arrow":
        return segDist(x, y, it.a[0], it.a[1], it.b[0], it.b[1]) <= reach;
    case "rect": {
        const r = norm(it.r);
        if (it.fill)
            return inRect(x, y, r, tol);
        if (!inRect(x, y, r, reach))
            return false;
        const dx = Math.min(Math.abs(x - r[0]), Math.abs(x - r[0] - r[2]));
        const dy = Math.min(Math.abs(y - r[1]), Math.abs(y - r[1] - r[3]));
        const inside = inRect(x, y, r, 0);
        return inside ? Math.min(dx, dy) <= reach : true;
    }
    case "ellipse": {
        const r = norm(it.r);
        const rx = r[2] / 2, ry = r[3] / 2;
        if (rx <= 0 || ry <= 0)
            return inRect(x, y, r, reach);
        const nx = (x - r[0] - rx) / rx, ny = (y - r[1] - ry) / ry;
        const d = Math.sqrt(nx * nx + ny * ny);
        return it.fill ? d <= 1 + tol / Math.min(rx, ry) : Math.abs(d - 1) * Math.min(rx, ry) <= reach;
    }
    case "blur":
    case "pixelate":
    case "text":
        return inRect(x, y, bounds(it, sizes), tol);
    case "step":
        return Math.hypot(x - it.x, y - it.y) <= (it.size || 32) / 2 + tol;
    }
    return false;
}

// the item shifted by dx, dy (a new object)
function moved(it, dx, dy) {
    const o = Object.assign({}, it);
    switch (it.kind) {
    case "pen":
    case "highlight":
        o.p = it.p.map((v, k) => k % 2 ? v + dy : v + dx);
        break;
    case "line":
    case "arrow":
        o.a = [it.a[0] + dx, it.a[1] + dy];
        o.b = [it.b[0] + dx, it.b[1] + dy];
        break;
    case "rect":
    case "ellipse":
    case "blur":
    case "pixelate":
        o.r = [it.r[0] + dx, it.r[1] + dy, it.r[2], it.r[3]];
        break;
    default:
        o.x = it.x + dx;
        o.y = it.y + dy;
    }
    return o;
}

const kinds = ["pen", "highlight", "line", "arrow", "rect", "ellipse", "text", "step", "blur", "pixelate"];

// the reason an item is not drawable, or "" when it is fine
function invalid(it) {
    if (!it || typeof it !== "object")
        return "not an object";
    if (kinds.indexOf(it.kind) < 0)
        return "unknown kind " + it.kind;
    const nums = a => Array.isArray(a) && a.every(v => typeof v === "number" && isFinite(v));
    switch (it.kind) {
    case "pen":
    case "highlight":
        return nums(it.p) && it.p.length >= 2 && it.p.length % 2 === 0 ? "" : "bad p";
    case "line":
    case "arrow":
        return nums(it.a) && it.a.length === 2 && nums(it.b) && it.b.length === 2 ? "" : "bad a/b";
    case "rect":
    case "ellipse":
    case "blur":
    case "pixelate":
        return nums(it.r) && it.r.length === 4 ? "" : "bad r";
    case "text":
        return typeof it.t === "string" && nums([it.x, it.y]) ? "" : "bad text";
    case "step":
        return nums([it.x, it.y]) ? "" : "bad step";
    }
    return "";
}
