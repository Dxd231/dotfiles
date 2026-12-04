pragma Singleton
import QtQuick

// Material 3 Expressive type scale (baseline + emphasized), values from
// androidx compose material3 TypeScaleTokens. Sizes/line heights in px (1dp = 1px at scale 1).
// Google Sans Flex is the M3 Expressive typeface (variable: opsz follows the rendered size, ROND 0).
// "classic" keeps the static Google Sans as a switchable fallback (`qs ipc call font toggle`).
// Rounded-X Mgen+ 1c (~/.local/share/fonts/rounded-x-mgenplus) is used for Japanese-heavy text (track titles, artists, lyrics).
QtObject {
    id: typography

    // "flex" | "classic"
    property string fontSet: "flex"
    readonly property bool flex: fontSet === "flex"

    readonly property string family: flex ? "Google Sans Flex" : "Google Sans"
    readonly property string familyDisplay: family
    readonly property string familyBrand: family
    readonly property string familyNumbers: family
    readonly property string familyMono: "JetBrains Mono NF"
    readonly property string familyJp: "Rounded-X Mgen+ 1c"

    readonly property int weightRegular: boldText ? 500 : 400
    readonly property int weightMedium: boldText ? 700 : 500
    readonly property int weightSemiBold: 600
    readonly property int weightBold: 700

    // role: [size, lineHeight, tracking, weight, emphasizedTracking, emphasizedWeight]
    readonly property var scale: ({
        displayLarge:   [57, 64, -0.2, 400, 0,    500],
        displayMedium:  [45, 52, 0,    400, 0,    500],
        displaySmall:   [36, 44, 0,    400, 0,    500],
        headlineLarge:  [32, 40, 0,    400, 0,    500],
        headlineMedium: [28, 36, 0,    400, 0,    500],
        headlineSmall:  [24, 32, 0,    400, 0,    500],
        titleLarge:     [22, 28, 0,    400, 0,    500],
        titleMedium:    [16, 24, 0.2,  500, 0.15, 700],
        titleSmall:     [14, 20, 0.1,  500, 0.1,  700],
        bodyLarge:      [16, 24, 0.5,  400, 0.15, 500],
        bodyMedium:     [14, 20, 0.2,  400, 0.25, 500],
        bodySmall:      [12, 16, 0.4,  400, 0.4,  500],
        labelLarge:     [14, 20, 0.1,  500, 0.1,  700],
        labelMedium:    [12, 16, 0.5,  500, 0.5,  700],
        labelSmall:     [11, 16, 0.5,  500, 0.5,  700]
    })

    // Heavier rendering of the scale: regular → medium, medium → bold. Nothing renders below 500.
    // Flex follows the M3E weights as specified (400/500/700); classic keeps the heavy floor.
    readonly property bool boldText: !flex

    // Variable-font axes for Google Sans Flex (opsz 6..144, wdth 25..151, wght 1..1000, GRAD 0..100, ROND 0..100, slnt -10..0).
    // GRAD 65 thickens strokes without widening glyphs so text reads plump and crisp on the dark palette.
    readonly property int grade: 65

    // Android 16 Editorial + Playful expressive presets (opt-in via StyledText/RollingDigits `preset`).
    readonly property var presets: ({
        hero:         { wdth: 126, ROND: 70,  wght: 860, GRAD: 70, slnt: 0,  tracking: -0.4 },
        cinematic:    { wdth: 132, ROND: 16,  wght: 950, GRAD: 100, slnt: 0,  tracking: -0.6 },
        cinematicSub: { wdth: 112, ROND: 20,  wght: 520, GRAD: 45, slnt: 0,  tracking: 0.5  },
        clock:        { wdth: 120, ROND: 100, wght: 860, GRAD: 60, slnt: 0,  tracking: -0.5 },
        editorial:    { wdth: 116, ROND: 45,  wght: 820, GRAD: 65, slnt: 0,  tracking: -0.2 },
        eyebrow:      { wdth: 92,  ROND: 40,  wght: 800, GRAD: 70, slnt: 0,  tracking: 0.9  },
        badge:        { wdth: 98,  ROND: 100, wght: 820, GRAD: 75, slnt: 0,  tracking: 0.25 },
        live:         { wdth: 106, ROND: 80,  wght: 840, GRAD: 90, slnt: -6, tracking: 0.2  }
    })

    // Per-role baseline + emphasized expressive axis defaults: [wdth, ROND, GRAD, emphWdth, emphROND, emphGRAD, emphWght]
    readonly property var roleExpressive: ({
        displayLarge:   [114, 50, 65, 120, 75, 70, 820],
        displayMedium:  [114, 50, 65, 120, 75, 70, 820],
        displaySmall:   [112, 45, 65, 118, 70, 70, 800],
        headlineLarge:  [108, 35, 65, 114, 55, 75, 780],
        headlineMedium: [107, 30, 65, 112, 50, 75, 780],
        headlineSmall:  [106, 30, 65, 110, 45, 75, 760],
        titleLarge:     [104, 25, 65, 110, 45, 75, 740],
        titleMedium:    [103, 20, 65, 105, 45, 80, 0],
        titleSmall:     [103, 20, 65, 105, 45, 80, 0],
        bodyLarge:      [102, 0,  65, 103, 15, 80, 0],
        bodyMedium:     [102, 0,  65, 103, 15, 80, 0],
        bodySmall:      [102, 0,  65, 103, 15, 80, 0],
        labelLarge:     [103, 60, 70, 104, 85, 85, 0],
        labelMedium:    [103, 60, 70, 104, 85, 85, 0],
        labelSmall:     [102, 65, 70, 102, 90, 85, 0]
    })

    function _clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)); }

    function axes(px, opts) {
        if (!flex) return ({});
        const o = opts || ({});
        const res = {
            "opsz": _clamp(px, 6, 144),
            "ROND": _clamp(o.ROND !== undefined ? o.ROND : 0, 0, 100),
            "GRAD": _clamp(o.GRAD !== undefined ? o.GRAD : grade, 0, 100)
        };
        if (o.wdth !== undefined) res["wdth"] = _clamp(o.wdth, 25, 151);
        if (o.wght !== undefined && o.wght > 0) res["wght"] = _clamp(o.wght, 1, 1000);
        if (o.slnt !== undefined && o.slnt !== 0) res["slnt"] = _clamp(o.slnt, -10, 0);
        return res;
    }

    // Role-aware expressive axes with optional preset, smooth emphT (0..1) and tactile activeT (0..1) morphs.
    function roleAxes(role, emphasized, preset, overrides) {
        if (!flex) return ({});
        const ov = overrides || ({});
        const px = ov.px > 0 ? ov.px : (scale[role] ? scale[role][0] : 14);
        const p = preset && presets[preset] ? presets[preset] : null;
        const r = roleExpressive[role] || roleExpressive.bodyMedium;
        const et = ov.emphT !== undefined ? _clamp(ov.emphT, 0, 1) : (emphasized ? 1 : 0);

        const baseWght = weight(role, false, false) + 80;
        const targetEmphWght = r[6] > 0 ? r[6] : (weight(role, true, false) + 60);

        let wdth = p ? p.wdth : (r[0] + (r[3] - r[0]) * et);
        let rond = p ? p.ROND : (r[1] + (r[4] - r[1]) * et);
        let grad = p ? p.GRAD : (r[2] + (r[5] - r[2]) * et);
        let wght = p ? p.wght : (baseWght + (targetEmphWght - baseWght) * et);
        let slnt = p ? p.slnt : 0;

        if (ov.wdth !== undefined && ov.wdth >= 0) wdth = ov.wdth;
        if (ov.ROND !== undefined && ov.ROND >= 0) rond = ov.ROND;
        if (ov.GRAD !== undefined && ov.GRAD >= 0) grad = ov.GRAD;
        if (ov.wght !== undefined && ov.wght > 0) wght = ov.wght;
        if (ov.slnt !== undefined && ov.slnt !== 0) slnt = ov.slnt;

        // Tactile state morph: layout-safe GRAD + ROND lift, in quarter steps: every distinct axes set is a
        // new font instance and a re-shape of the text, so a continuous lift built ~20 of them per row per
        // selection change; five steps are cached after the first use and look the same in motion.
        const act = ov.activeT > 0 ? Math.round(_clamp(ov.activeT, 0, 1) * 4) / 4 : 0;
        if (act > 0) {
            grad = _clamp(grad + act * 40, 0, 100);
            rond = _clamp(rond + act * 35, 0, 100);
        }

        const out = {
            "opsz": _clamp(px, 6, 144),
            "wdth": _clamp(Math.round(wdth * 2) / 2, 25, 151),
            "ROND": _clamp(Math.round(rond), 0, 100),
            "GRAD": _clamp(Math.round(grad), 0, 100),
            "wght": _clamp(Math.round(wght), 1, 1000)
        };
        if (slnt !== 0) out["slnt"] = _clamp(slnt, -10, 0);
        return out;
    }

    function size(role) { return scale[role][0]; }
    function lineHeight(role) { return scale[role][1]; }
    function tracking(role, emphasized) { return scale[role][emphasized ? 4 : 2]; }
    function trackingFor(role, emphasized, preset) {
        if (flex && preset && presets[preset] && presets[preset].tracking !== undefined)
            return presets[preset].tracking;
        return tracking(role, emphasized);
    }
    function lerpTracking(role, emphT, preset) {
        if (flex && preset && presets[preset] && presets[preset].tracking !== undefined)
            return presets[preset].tracking;
        const s = scale[role];
        const et = _clamp(emphT, 0, 1);
        return s[2] + (s[4] - s[2]) * et;
    }
    // Rounded-X Mgen+ 1c (static: Thin..Black, no grade) is merged into Google Sans Flex via
    // ~/.config/fontconfig/fonts.conf. Flex's glyphs follow the `wght`/`GRAD` axes, the Japanese ones take the
    // static weight in font.weight, so `fallbackWeight(axes)` picks the Mgen+ weight whose stem matches Flex's.
    // Measured 2026-11-30 ('l' stems at 300 px): Mgen+ 500 ≈ Flex wght 490, 700 ≈ 630, 800 ≈ 760, 900 ≈ 890;
    // GRAD adds about half its value. Emphasized titles (wght 740-760) need Heavy, not Bold, or ASCII ?() in
    // Japanese lines look heavier. Floor 500: JP Regular read thin (user, 2026-11-11). Heavy/Black carry the
    // bold style flag, so Qt doesn't synthesize them.
    function fallbackWeight(axes) {
        const a = axes || ({});
        const eq = (a.wght > 0 ? a.wght : 400) + 0.5 * (a.GRAD > 0 ? a.GRAD : 0);
        if (eq >= 825)
            return 900;
        if (eq >= 695)
            return 800;
        if (eq >= 560)
            return 700;
        return 500;
    }
    // Text holding Japanese (`hasJp`, or `jp: true`) bends Flex to that Mgen+ step instead: the Flex `wght` that
    // reads as heavy as it, with GRAD 0, so Latin, digits and ASCII ?() sit level with the kana. Matched by eye at
    // 14 and 22 px (2026-11-30): equal stems were not enough, the kanji's thin dense strokes read lighter.
    readonly property var _mgenFlexWght: ({ "500": 480, "700": 540, "800": 600, "900": 660 })
    function hasJp(s) {
        return /[\u3000-\u30ff\u3400-\u9fff\uf900-\ufaff\uff00-\uffef]/.test(s || "");
    }
    function jpAxes(axes) {
        const out = Object.assign({}, axes || ({}));
        out["wght"] = _mgenFlexWght[String(fallbackWeight(axes))];
        out["GRAD"] = 0;
        return out;
    }
    function weight(role, emphasized, jp) {
        const w = scale[role][emphasized ? 5 : 3];
        if (jp)
            return w >= 500 ? 700 : 500;
        return boldText ? (w >= 500 ? 700 : 500) : w;
    }
    function lerpWeight(role, emphT, jp) {
        const w0 = weight(role, false, jp);
        const w1 = weight(role, true, jp);
        return Math.round(w0 + (w1 - w0) * _clamp(emphT, 0, 1));
    }

    // Flat size accessors (legacy call sites).
    readonly property int displayLarge: 57
    readonly property int displayMedium: 45
    readonly property int displaySmall: 36
    readonly property int headlineLarge: 32
    readonly property int headlineMedium: 28
    readonly property int headlineSmall: 24
    readonly property int titleLarge: 22
    readonly property int titleMedium: 16
    readonly property int titleSmall: 14
    readonly property int bodyLarge: 16
    readonly property int bodyMedium: 14
    readonly property int bodySmall: 12
    readonly property int labelLarge: 14
    readonly property int labelMedium: 12
    readonly property int labelSmall: 11
    readonly property int labelExtraSmall: 11

    readonly property real trackingTight: -0.2
    readonly property real trackingDisplay: -0.2
    readonly property real trackingHeadline: 0
    readonly property real trackingTitle: 0
    readonly property real trackingNormal: 0
    readonly property real trackingLabel: 0.1
    readonly property real trackingWide: 0.5
}
