.pragma library

// Shared palette, width/fade presets, and exact geometry helpers for Screen Annotate.
// Matches scripts/annotate.py math so on-screen previews equal the flattened PNG.

const swatches = [
    { id: "", name: "Theme primary", hex: "" },
    { id: "#ef4444", name: "Red", hex: "#ef4444" },
    { id: "#f59e0b", name: "Amber", hex: "#f59e0b" },
    { id: "#22c55e", name: "Green", hex: "#22c55e" },
    { id: "#3b82f6", name: "Blue", hex: "#3b82f6" },
    { id: "#ffffff", name: "White", hex: "#ffffff" },
    { id: "#18181b", name: "Black", hex: "#18181b" }
];

const widths = [2, 4, 8, 14];
const fadeOptions = [
    { secs: 0, label: "Off" },
    { secs: 5, label: "5s" },
    { secs: 10, label: "10s" }
];

const toolMeta = {
    select:    { icon: "arrow_selector_tool", label: "Select",      key: "V" },
    pen:       { icon: "draw",                label: "Pen",         key: "P" },
    highlight: { icon: "ink_highlighter",     label: "Highlighter", key: "H" },
    line:      { icon: "horizontal_rule",     label: "Line",        key: "L" },
    arrow:     { icon: "north_east",          label: "Arrow",       key: "A" },
    rect:      { icon: "rectangle",           label: "Rectangle",   key: "R" },
    ellipse:   { icon: "circle",              label: "Ellipse",     key: "O" },
    text:      { icon: "title",               label: "Text",        key: "T" },
    step:      { icon: "counter_1",           label: "Step badge",  key: "N" },
    blur:      { icon: "blur_on",             label: "Blur",        key: "B" },
    pixelate:  { icon: "grid_on",             label: "Pixelate",    key: "X" },
    eraser:    { icon: "ink_eraser",          label: "Eraser",      key: "E" },
    crop:      { icon: "crop",                label: "Crop",        key: "C" }
};

function resolveColor(c, primaryColor) {
    return (c && String(c).length > 0) ? String(c) : String(primaryColor);
}

// Contrast text color matching scripts/annotate.py d_step()
function contrastOn(qtColor) {
    if (!qtColor)
        return "#ffffff";
    const lum = 0.2126 * qtColor.r + 0.7152 * qtColor.g + 0.0722 * qtColor.b;
    return lum > 0.55 ? "#000000" : "#ffffff";
}

// Exact arrow geometry matching scripts/annotate.py d_line(..., arrow=True)
function arrowGeometry(ax, ay, bx, by, w) {
    const L = Math.hypot(bx - ax, by - ay);
    if (L < 0.001) {
        return { shaftEndX: ax + 0.1, shaftEndY: ay, hasHead: false, p1x: bx, p1y: by, p2x: bx, p2y: by };
    }
    const head = Math.min(Math.max(4 * w, 14), L * 0.6);
    const ux = (bx - ax) / L;
    const uy = (by - ay) / L;
    const half = head * 0.55;
    const nx = -uy;
    const ny = ux;
    const bx0 = bx - ux * head;
    const by0 = by - uy * head;
    return {
        shaftEndX: bx - ux * head * 0.8,
        shaftEndY: by - uy * head * 0.8,
        hasHead: true,
        p1x: bx0 + nx * half,
        p1y: by0 + ny * half,
        p2x: bx0 - nx * half,
        p2y: by0 - ny * half
    };
}

// Convert flat [x0, y0, x1, y1, ...] into Qt.point array scaled by s
function toPoints(flat, s) {
    const out = [];
    if (!flat)
        return out;
    const scale = s || 1;
    for (let i = 0; i + 1 < flat.length; i += 2)
        out.push(Qt.point(flat[i] * scale, flat[i + 1] * scale));
    if (out.length === 1)
        out.push(Qt.point(out[0].x + 0.1, out[0].y));
    return out;
}
