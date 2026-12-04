.pragma library
// Shared between every Tooltip and RichTooltip.
// lastHide: when the last one closed. Moving from one button to the next within `warmMs` shows the next
// tooltip at once instead of waiting for a new hover rest (desktop convention).
var lastHide = 0;
var warmMs = 400;
// the rich tooltip that is open (one at a time, like BasicTooltipDefaults.GlobalMutatorMutex)
var rich = null;

// Where a bubble of w × h goes next to `anchor`, in `host`'s coordinates (androidx TooltipPositionProviderImpl):
// position above | below | left | right | start | end, flipped to the other side when it doesn't fit, centred
// on the anchor across the other axis and clamped to the host (4 px from its sides [shell]). `gap` is the
// space between anchor and bubble. `radius` and `caretW` keep the caret clear of the corners (TooltipCaretShape).
// Returns { x, y, side (after flipping: above | below | left | right), caretAt (caret centre along its edge) }.
function place(anchor, host, w, h, position, gap, radius, caretW) {
    const p = anchor.mapToItem(host, 0, 0);
    const W = host.width, H = host.height;
    const clampX = v => Math.max(4, Math.min(W - w - 4, v));
    const clampY = v => Math.max(0, Math.min(H - h, v));
    let pos = position === "start" ? "left" : position === "end" ? "right" : position;
    let x, y, side;
    if (pos === "left" || pos === "right") {
        const leftX = p.x - w - gap, rightX = p.x + anchor.width + gap;
        if (pos === "left")
            side = leftX < 0 ? "right" : "left";
        else
            side = rightX + w > W ? "left" : "right";
        x = clampX(side === "left" ? leftX : rightX);
        y = clampY(p.y + (anchor.height - h) / 2);
    } else {
        const upY = p.y - h - gap, downY = p.y + anchor.height + gap;
        if (pos === "below")
            side = downY + h > H ? "above" : "below";
        else
            side = upY < 0 ? "below" : "above";
        x = clampX(p.x + (anchor.width - w) / 2);
        y = clampY(side === "above" ? upY : downY);
    }
    x = Math.round(x);
    y = Math.round(y);
    let caretAt = h / 2;
    if (side === "above" || side === "below") {
        // caretX(): the anchor's middle, clamped to the bubble, then clear of the rounded corners
        const mid = p.x + anchor.width / 2 - x, half = caretW / 2;
        caretAt = Math.max(radius + half, Math.min(w - radius - half, mid));
    }
    return { x: x, y: y, side: side, caretAt: caretAt };
}
