pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs

// Cached MPRIS cover-art palette engine for the main shell (MprisPopupView, MprisModule).
// Reuses Spotify.coverHs directly when Soloist is the active player; otherwise quantizes local
// or remote artwork at 64 px (depth 3) with a 32-entry LRU cache. Outputs dark/light-aware
// harmonized M3E roles (`accent`, `textOnAccent`, `accentContainer`, `textOnAccentContainer`).
Singleton {
    id: pal

    // Bound by shell.qml to the active MPRIS player's artwork URL and Soloist state
    property string sourceUrl: ""
    property bool useSpotify: false

    // Optional IPC probe override for headless/scratch testing without breaking shell.qml bindings
    property bool _probeActive: false
    property string _probeUrl: ""

    readonly property string _effectiveUrl: _probeActive ? _probeUrl : sourceUrl
    readonly property bool _effectiveSpotify: !_probeActive && useSpotify

    on_EffectiveUrlChanged: _resolve()
    on_EffectiveSpotifyChanged: _resolve()

    // Non-Spotify quantized { h, s } (null when empty or near-grey)
    property var _localTintHs: null

    // Effective { h, s } | null
    readonly property var tintHs: {
        if (_effectiveSpotify) {
            if (Spotify.artFile === "" || !Spotify.coverHs || Spotify.coverHs.s < 0.08)
                return null;
            return { h: Spotify.coverHs.h, s: Math.min(0.75, Spotify.coverHs.s) };
        }
        return _localTintHs;
    }
    readonly property bool hasTint: tintHs !== null

    property string _quantFile: ""
    property string _quantForUrl: ""
    property var _cache: ({})
    property var _order: []
    readonly property int _maxCache: 32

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
        if (_effectiveSpotify)
            return;
        const u = _effectiveUrl || "";
        if (!u) {
            _localTintHs = null;
            return;
        }
        if (_cache[u] !== undefined) {
            _localTintHs = _cache[u];
            return;
        }
        if (u.startsWith("file://") || u.startsWith("/")) {
            _quantForUrl = u;
            _quantFile = u.startsWith("/") ? "file://" + u : u;
            return;
        }
        if (!u.startsWith("http://") && !u.startsWith("https://")) {
            _localTintHs = null;
            return;
        }
        // Remote URL: DJB2 hash into <cache>/media-palette so any MPRIS player caches safely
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
                "sh", Paths.cache + "/media-palette", name, u]
        });
    }

    Process {
        id: fetcher
        property string want: ""
        property string wantUrl: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim();
                if (f !== "" && f.endsWith("/" + fetcher.want + ".img")
                        && !pal._effectiveSpotify && pal._effectiveUrl === fetcher.wantUrl) {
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
        // A near-grey cover returns null so UI falls back cleanly to Colors.primary*
        const hs = (best && best.hslSaturation >= 0.08)
            ? { h: Math.max(0, best.hslHue), s: Math.min(0.75, best.hslSaturation) }
            : null;
        if (_quantForUrl)
            _putCache(_quantForUrl, hs);
        if (!_effectiveSpotify && _effectiveUrl === _quantForUrl)
            _localTintHs = hs;
    }

    // Harmonized M3E tonal colors (dark & light mode aware, >= 4.5:1 contrast).
    // IMPORTANT: Never name a property `on<Name>` next to `<name>` in QML — QML reads it back as #000000!
    readonly property bool _lightMode: Colors.surface.hslLightness > 0.5

    readonly property color accent: tintHs
        ? (_lightMode
            ? Qt.hsla(tintHs.h, Math.max(0.32, Math.min(0.68, tintHs.s * 0.90)), 0.36, 1)
            : Qt.hsla(tintHs.h, Math.max(0.28, Math.min(0.68, tintHs.s * 0.95)), 0.78, 1))
        : Colors.primary

    readonly property color textOnAccent: tintHs
        ? (_lightMode
            ? Qt.hsla(tintHs.h, Math.min(0.35, tintHs.s * 0.50), 0.97, 1)
            : Qt.hsla(tintHs.h, Math.min(0.55, tintHs.s * 0.80), 0.14, 1))
        : Colors.on_primary

    readonly property color accentContainer: tintHs
        ? (_lightMode
            ? Qt.hsla(tintHs.h, Math.max(0.25, Math.min(0.60, tintHs.s * 0.65)), 0.86, 1)
            : Qt.hsla(tintHs.h, Math.max(0.20, Math.min(0.52, tintHs.s * 0.65)), 0.28, 1))
        : Colors.primary_container

    readonly property color textOnAccentContainer: tintHs
        ? (_lightMode
            ? Qt.hsla(tintHs.h, Math.min(0.65, tintHs.s * 0.85), 0.16, 1)
            : Qt.hsla(tintHs.h, Math.min(0.45, tintHs.s * 0.65), 0.92, 1))
        : Colors.on_primary_container

    IpcHandler {
        target: "mediapalette"
        function state(): string {
            return JSON.stringify({
                sourceUrl: pal._effectiveUrl,
                useSpotify: pal._effectiveSpotify,
                lightMode: pal._lightMode,
                hasTint: pal.hasTint,
                tintHs: pal.tintHs,
                accent: "" + pal.accent,
                textOnAccent: "" + pal.textOnAccent,
                accentContainer: "" + pal.accentContainer,
                textOnAccentContainer: "" + pal.textOnAccentContainer,
                cacheSize: pal._order.length
            });
        }
        function probe(url: string): void {
            pal._probeActive = true;
            pal._probeUrl = url;
        }
        function clearProbe(): void {
            pal._probeActive = false;
            pal._probeUrl = "";
        }
    }
}
