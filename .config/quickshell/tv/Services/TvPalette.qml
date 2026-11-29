pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// Generalized Living Cinema Lighting palette engine (replaces Music-only ColorQuantizer).
// Quantizes local or remote artwork at 64 px (depth 3) with a 64-entry LRU cache so revisiting
// a focused item is instant. Outputs `tintHs: {h, s} | null` and harmonized dark-surface M3E roles.
Singleton {
    id: pal

    // Bound by TvState to the active non-hover focused art URL (Music, Game, Anime, Details, Ambient)
    property string sourceUrl: ""
    onSourceUrlChanged: _resolve()

    // Cached or live quantized { h, s } (null when sourceUrl is empty or art is near-grey)
    property var tintHs: null

    property string _quantFile: ""
    property string _quantForUrl: ""
    property var _cache: ({})
    property var _order: []
    readonly property int _maxCache: 64

    function _putCache(url, hs) {
        if (!url)
            return;
        _cache[url] = hs;
        const idx = _order.indexOf(url);
        if (idx >= 0)
            _order.splice(idx, 1);
        _order.push(url);
        while (_order.length > _maxCache) {
            const old = _order.shift();
            delete _cache[old];
        }
    }

    function _resolve() {
        const u = sourceUrl || "";
        if (!u) {
            tintHs = null;
            return;
        }
        if (_cache[u] !== undefined) {
            tintHs = _cache[u];
            return;
        }
        if (u.startsWith("file://") || u.startsWith("/")) {
            _quantForUrl = u;
            _quantFile = u.startsWith("/") ? "file://" + u : u;
            return;
        }
        // Remote URL: hash into <cache>/tv/palette-art so any source (Spotify, AniList, YT) caches safely
        let h = 5381;
        for (let i = 0; i < u.length; i++)
            h = ((h << 5) + h + u.charCodeAt(i)) >>> 0;
        const name = h.toString(16);
        fetcher.want = name;
        fetcher.wantUrl = u;
        fetcher.exec({
            command: ["sh", "-c",
                'f="$1/$2.img"; mkdir -p "$1" || exit 1; '
                + 'if [ ! -s "$f" ]; then curl -sfL --max-time 12 -o "$f.part" "$3" && mv "$f.part" "$f" || { rm -f "$f.part"; exit 1; }; fi; '
                + 'find "$1" -type f -mtime +7 -delete; printf "%s\\n" "$f"',
                "sh", Paths.cache + "/tv/palette-art", name, u]
        });
    }

    Process {
        id: fetcher
        property string want: ""
        property string wantUrl: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim();
                if (f !== "" && f.endsWith("/" + fetcher.want + ".img") && pal.sourceUrl === fetcher.wantUrl) {
                    pal._quantForUrl = fetcher.wantUrl;
                    pal._quantFile = "file://" + f;
                }
            }
        }
    }

    ColorQuantizer {
        id: quant
        source: pal._quantFile
        depth: 3
        rescaleSize: 64
        onColorsChanged: pal._pickFromQuant()
    }

    function _pickFromQuant() {
        const cs = quant.colors;
        if (!cs || cs.length === 0)
            return;
        let best = null, score = -1;
        for (let i = 0; i < cs.length; i++) {
            const c = cs[i];
            const l = c.hslLightness;
            const sc = c.hslSaturation * (1 - Math.abs(l - 0.5));
            if (sc > score) {
                score = sc;
                best = c;
            }
        }
        // A near-grey cover returns null so TV falls back cleanly to its section role color
        const hs = (best && best.hslSaturation >= 0.08)
            ? { h: best.hslHue, s: Math.min(0.75, best.hslSaturation) }
            : null;
        if (_quantForUrl)
            _putCache(_quantForUrl, hs);
        if (sourceUrl === _quantForUrl)
            tintHs = hs;
    }

    // Harmonized M3E dark-surface tonal colors (perceptual chroma clamping for >= 4.5:1 contrast).
    // IMPORTANT: Never name a property `on<Name>` next to `<name>` in QML — QML reads it back as #000000!
    readonly property color accent: tintHs
        ? Qt.hsla(tintHs.h, Math.max(0.28, Math.min(0.62, tintHs.s * 0.95)), 0.78, 1)
        : Colors.primary
    readonly property color fgAccent: tintHs
        ? Qt.hsla(tintHs.h, Math.min(0.55, tintHs.s * 0.8), 0.14, 1)
        : Colors.on_primary
    readonly property color accentContainer: tintHs
        ? Qt.hsla(tintHs.h, Math.max(0.18, Math.min(0.48, tintHs.s * 0.6)), 0.28, 1)
        : Colors.primary_container
    readonly property color fgAccentContainer: tintHs
        ? Qt.hsla(tintHs.h, Math.min(0.45, tintHs.s * 0.65), 0.92, 1)
        : Colors.on_primary_container
}
