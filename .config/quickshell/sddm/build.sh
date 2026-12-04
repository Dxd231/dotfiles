#!/bin/sh
# Assembles the SDDM theme from the shell's core M3E components, so the two can't drift apart:
# Components/*.qml + Motion/Typography/Shapes are copied with `qs` imports dropped (the greeter
# has no Quickshell), and an icon table trimmed to the glyphs used is embedded as IconPaths.qml.
# Output: ~/.cache/quickshell-sddm/theme (or $1)
set -e
SRC="$(cd "$(dirname "$0")" && pwd)"
SHELL_DIR="$SRC/.."
OUT="${1:-$HOME/.cache/quickshell-sddm/theme}"
rm -rf "$OUT"; mkdir -p "$OUT/state"

for c in SpringValue Fade ColorFade Elevation StateLayer Clickable Icon StyledText IconButton \
         ShapeBadge MorphShape MaterialShape LoadingIndicator Collapse Tooltip KeyCap SwapText; do
    grep -v '^import qs' "$SHELL_DIR/Components/$c.qml" > "$OUT/$c.qml"
done
cp "$SHELL_DIR/Components/TooltipState.js" "$OUT/"
for s in Motion Typography Shapes; do
    cp "$SHELL_DIR/$s.qml" "$OUT/$s.qml"
done
# Shapes.qml imports the shape port from Components/ next to it
mkdir -p "$OUT/Components"
cp "$SHELL_DIR/Components/GraphicsShapes.js" "$SHELL_DIR/Components/MaterialShapes.js" "$OUT/Components/"
# the greeter can't read ~/.local/share/fonts (where Google Sans Flex lives), so keep static Google Sans
sed -i 's/property string fontSet: "flex"/property string fontSet: "classic"/' "$OUT/Typography.qml"
cp "$SRC"/Main.qml "$SRC"/GreeterView.qml "$SRC"/metadata.desktop "$SRC"/theme.conf "$OUT/"

python3 - "$SHELL_DIR/Components/icons.json" "$OUT/IconPaths.qml" <<'PY'
import json, sys
src, dst = sys.argv[1:]
d = json.load(open(src))
keep = [
    "person", "swap_horiz", "arrow_forward", "check", "error",
    "keyboard_capslock", "desktop_windows",
    "bedtime", "restart_alt", "power_settings_new"
]
def pick(key, fallback):
    tbl = d.get(key) or d[fallback]
    return {n: tbl[n] for n in keep if n in tbl}
out = {
    "filled": pick("filled", "filled"),
    "outlined": pick("outlined", "outlined"),
    "filledSmall": pick("filledSmall", "filled"),
    "outlinedSmall": pick("outlinedSmall", "outlined"),
}
open(dst, "w").write(
    "pragma Singleton\nimport QtQuick\n\nQtObject {\n"
    "    readonly property var filled: (%s)\n"
    "    readonly property var outlined: (%s)\n"
    "    readonly property var filledSmall: (%s)\n"
    "    readonly property var outlinedSmall: (%s)\n"
    "}\n" % (json.dumps(out["filled"]), json.dumps(out["outlined"]), json.dumps(out["filledSmall"]), json.dumps(out["outlinedSmall"]))
)
PY

cat > "$OUT/qmldir" <<'Q'
singleton Colors state/Colors.qml
singleton Motion Motion.qml
singleton Typography Typography.qml
singleton Shapes Shapes.qml
singleton IconPaths IconPaths.qml
Q
# Icon.qml is the only component that does `import qs.Components`; it is already stripped above.
