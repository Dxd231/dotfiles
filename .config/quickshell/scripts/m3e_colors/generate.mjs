#!/usr/bin/env node
/**
 * Quickshell Material 3 Expressive (SPEC_2025 / SPEC_2021) color generator.
 *
 * Usage:
 *   node scripts/m3e_colors/generate.mjs <image-path>
 *     [--mode dark|light|smart]
 *     [--scheme scheme-content|scheme-expressive|...|scheme-smart|a,b,c]
 *     [--spec 2025|2021]
 *     [--contrast -1.0..1.0]
 *     [--prefer lightness|darkness|saturation|less-saturation|score]
 *     [--dry-run]
 *     [--apply]
 */
import { execFileSync, spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import {
  DynamicScheme,
  Hct,
  MaterialDynamicColors,
  Platform,
  QuantizerCelebi,
  Score,
  SpecVersion,
  Variant,
  argbFromRgb,
  hexFromArgb,
} from "@materialx/material-color-utilities";

const VARIANT_MAP = {
  "scheme-content": Variant.CONTENT,
  "scheme-expressive": Variant.EXPRESSIVE,
  "scheme-fidelity": Variant.FIDELITY,
  "scheme-fruit-salad": Variant.FRUIT_SALAD,
  "scheme-monochrome": Variant.MONOCHROME,
  "scheme-neutral": Variant.NEUTRAL,
  "scheme-rainbow": Variant.RAINBOW,
  "scheme-tonal-spot": Variant.TONAL_SPOT,
  "scheme-vibrant": Variant.VIBRANT,
};

const mdc = new MaterialDynamicColors();

// Exact 50-key schema expected by Colors.qml (49 M3 roles + source_color)
const ROLE_GETTERS = [
  ["background", () => mdc.background()],
  ["error", () => mdc.error()],
  ["error_container", () => mdc.errorContainer()],
  ["inverse_on_surface", () => mdc.inverseOnSurface()],
  ["inverse_primary", () => mdc.inversePrimary()],
  ["inverse_surface", () => mdc.inverseSurface()],
  ["on_background", () => mdc.onBackground()],
  ["on_error", () => mdc.onError()],
  ["on_error_container", () => mdc.onErrorContainer()],
  ["on_primary", () => mdc.onPrimary()],
  ["on_primary_container", () => mdc.onPrimaryContainer()],
  ["on_primary_fixed", () => mdc.onPrimaryFixed()],
  ["on_primary_fixed_variant", () => mdc.onPrimaryFixedVariant()],
  ["on_secondary", () => mdc.onSecondary()],
  ["on_secondary_container", () => mdc.onSecondaryContainer()],
  ["on_secondary_fixed", () => mdc.onSecondaryFixed()],
  ["on_secondary_fixed_variant", () => mdc.onSecondaryFixedVariant()],
  ["on_surface", () => mdc.onSurface()],
  ["on_surface_variant", () => mdc.onSurfaceVariant()],
  ["on_tertiary", () => mdc.onTertiary()],
  ["on_tertiary_container", () => mdc.onTertiaryContainer()],
  ["on_tertiary_fixed", () => mdc.onTertiaryFixed()],
  ["on_tertiary_fixed_variant", () => mdc.onTertiaryFixedVariant()],
  ["outline", () => mdc.outline()],
  ["outline_variant", () => mdc.outlineVariant()],
  ["primary", () => mdc.primary()],
  ["primary_container", () => mdc.primaryContainer()],
  ["primary_fixed", () => mdc.primaryFixed()],
  ["primary_fixed_dim", () => mdc.primaryFixedDim()],
  ["scrim", () => mdc.scrim()],
  ["secondary", () => mdc.secondary()],
  ["secondary_container", () => mdc.secondaryContainer()],
  ["secondary_fixed", () => mdc.secondaryFixed()],
  ["secondary_fixed_dim", () => mdc.secondaryFixedDim()],
  ["shadow", () => mdc.shadow()],
  ["surface", () => mdc.surface()],
  ["surface_bright", () => mdc.surfaceBright()],
  ["surface_container", () => mdc.surfaceContainer()],
  ["surface_container_high", () => mdc.surfaceContainerHigh()],
  ["surface_container_highest", () => mdc.surfaceContainerHighest()],
  ["surface_container_low", () => mdc.surfaceContainerLow()],
  ["surface_container_lowest", () => mdc.surfaceContainerLowest()],
  ["surface_dim", () => mdc.surfaceDim()],
  ["surface_tint", () => mdc.surfaceTint()],
  ["surface_variant", () => mdc.surfaceVariant()],
  ["tertiary", () => mdc.tertiary()],
  ["tertiary_container", () => mdc.tertiaryContainer()],
  ["tertiary_fixed", () => mdc.tertiaryFixed()],
  ["tertiary_fixed_dim", () => mdc.tertiaryFixedDim()],
];

function parseArgs(argv) {
  const opts = {
    image: "",
    mode: "dark",
    scheme: "scheme-content",
    spec: "2025",
    contrast: 0.0,
    prefer: "score",
    dryRun: false,
    apply: false,
  };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === "--mode" || a === "-m") {
      opts.mode = argv[++i] ?? "dark";
    } else if (a === "--scheme" || a === "--type" || a === "-t") {
      opts.scheme = argv[++i] ?? "scheme-content";
    } else if (a === "--spec") {
      opts.spec = argv[++i] ?? "2025";
    } else if (a === "--contrast") {
      const v = Number.parseFloat(argv[++i] ?? "0");
      opts.contrast = Number.isFinite(v) ? Math.max(-1, Math.min(1, v)) : 0;
    } else if (a === "--prefer") {
      opts.prefer = argv[++i] ?? "lightness";
    } else if (a === "--dry-run") {
      opts.dryRun = true;
    } else if (a === "--apply") {
      opts.apply = true;
    } else if (!a.startsWith("-") && !opts.image) {
      opts.image = a;
    }
  }
  if (!opts.image) {
    console.error("Usage: generate.mjs <image-path> [--mode dark|light|smart] [--scheme ...] [--spec 2025|2021] [--contrast N] [--prefer ...] [--dry-run] [--apply]");
    process.exit(2);
  }
  return opts;
}

function decodeImage128(imagePath) {
  // Fast 128x128 RGBA decode via PIL (handles PNG/JPG/WebP/JXL/AVIF/etc.)
  const py = [
    "import sys",
    "from PIL import Image",
    "im = Image.open(sys.argv[1])",
    "im.draft('RGB', (256, 256))",
    "im = im.convert('RGBA')",
    "im.thumbnail((128, 128), Image.Resampling.BILINEAR)",
    "sys.stdout.buffer.write(im.tobytes())",
  ].join("; ");
  const buf = execFileSync("python3", ["-I", "-c", py, imagePath], {
    maxBuffer: 1024 * 1024,
  });
  const pixels = [];
  let lumaSum = 0;
  for (let i = 0; i + 3 < buf.length; i += 4) {
    const r = buf[i];
    const g = buf[i + 1];
    const b = buf[i + 2];
    const a = buf[i + 3];
    if (a < 255) continue;
    pixels.push(argbFromRgb(r, g, b));
    lumaSum += (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255;
  }
  const meanLuma = pixels.length > 0 ? lumaSum / pixels.length : 0;
  return { pixels, meanLuma };
}

function pickSeedColor(pixels, prefer) {
  if (pixels.length === 0) return 0xff6750a4;
  const counts = QuantizerCelebi.quantize(pixels, 128);
  const ranked = Score.score(counts, {
    desired: 4,
    fallbackColorARGB: 0xff6750a4,
    filter: true,
  });
  if (ranked.length <= 1 || prefer === "score" || prefer === "closest") {
    return ranked[0] ?? 0xff6750a4;
  }
  const hcts = ranked.map((argb) => ({ argb, hct: Hct.fromInt(argb) }));
  if (prefer === "lightness") {
    hcts.sort((a, b) => b.hct.tone - a.hct.tone);
  } else if (prefer === "darkness") {
    hcts.sort((a, b) => a.hct.tone - b.hct.tone);
  } else if (prefer === "saturation") {
    hcts.sort((a, b) => b.hct.chroma - a.hct.chroma);
  } else if (prefer === "less-saturation") {
    hcts.sort((a, b) => a.hct.chroma - b.hct.chroma);
  }
  return hcts[0].argb;
}

function resolveVariant(schemeName, sourceHct) {
  if (schemeName === "scheme-smart") {
    if (sourceHct.chroma < 12) return Variant.NEUTRAL;
    if (sourceHct.chroma >= 44) return Variant.EXPRESSIVE;
    return Variant.TONAL_SPOT;
  }
  return VARIANT_MAP[schemeName] ?? Variant.TONAL_SPOT;
}

function buildPalette(sourceArgb, schemeName, isDark, contrastLevel, spec) {
  const sourceColorHct = Hct.fromInt(sourceArgb);
  const variant = resolveVariant(schemeName, sourceColorHct);
  const specVersion = spec === "2021" ? SpecVersion.SPEC_2021 : SpecVersion.SPEC_2025;
  const scheme = DynamicScheme.from({
    sourceColorHct,
    isDark,
    contrastLevel,
    variant,
    specVersion,
    platform: Platform.PHONE,
  });

  const out = {};
  for (const [key, getter] of ROLE_GETTERS) {
    out[key] = hexFromArgb(getter().getArgb(scheme)).toLowerCase();
  }
  out.source_color = hexFromArgb(sourceArgb).toLowerCase();
  return out;
}

function atomicWriteColors(palette) {
  const stateHome = process.env.XDG_STATE_HOME || path.join(os.homedir(), ".local", "state");
  const dir = path.join(stateHome, "quickshell");
  fs.mkdirSync(dir, { recursive: true });
  const target = path.join(dir, "colors.json");
  const tmp = `${target}.${process.pid}.tmp`;
  fs.writeFileSync(tmp, JSON.stringify(palette, null, 2) + "\n", "utf8");
  fs.renameSync(tmp, target);

  // Trigger SDDM theme sync in the background (ignore errors if unwritable)
  const syncScript = path.join(os.homedir(), ".config", "quickshell", "sddm", "sync.sh");
  if (fs.existsSync(syncScript)) {
    try {
      const child = spawn(syncScript, [], { stdio: "ignore", detached: true });
      child.unref();
    } catch {
      // ignore
    }
  }
}

function main() {
  const opts = parseArgs(process.argv.slice(2));
  const { pixels, meanLuma } = decodeImage128(opts.image);
  const isDark = opts.mode === "smart" ? meanLuma <= 0.62 : opts.mode !== "light";
  const sourceArgb = pickSeedColor(pixels, opts.prefer);
  const schemes = opts.scheme.split(",").map((s) => s.trim()).filter(Boolean);

  if (schemes.length > 1) {
    const batch = {};
    for (const sc of schemes) {
      batch[sc] = buildPalette(sourceArgb, sc, isDark, opts.contrast, opts.spec);
    }
    process.stdout.write(JSON.stringify(batch) + "\n");
    return;
  }

  const palette = buildPalette(sourceArgb, schemes[0] ?? "scheme-content", isDark, opts.contrast, opts.spec);

  if (opts.apply) {
    atomicWriteColors(palette);
  }
  if (opts.dryRun || !opts.apply) {
    process.stdout.write(JSON.stringify(palette, null, 2) + "\n");
  }
}

main();
