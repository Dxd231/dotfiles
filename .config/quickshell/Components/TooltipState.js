.pragma library
// Shared between every Tooltip: when the last one closed. Moving from one button to the next within
// `warmMs` shows the next tooltip at once instead of waiting for a new hover rest (desktop convention).
var lastHide = 0;
var warmMs = 400;
