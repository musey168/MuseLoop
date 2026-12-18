#!/usr/bin/env node
// 生成「旧 MuseLoop 主题系统」的派生 token 参考值。
//
// 来源（照搬，不自创）：
//   - 调色板：packages/shared/theme/palettes.ts
//   - 派生规则：frontend/src/renderer/lib/theme-tokens.ts
//   - 颜色数学：packages/shared/theme/color.ts
//
// 用法：node scripts/theme-token-reference.mjs [旧版源码目录] [输出 JSON]
// 默认旧版源码目录是本机副本 /Users/csb/Desktop/museloop-tasks/old-theme。
// 输出：app/Fixtures/theme/theme-tokens-reference.json（检查用它逐 token 对照）。

import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { dirname, resolve } from "node:path";

const sourceDir = process.argv[2] ?? "/Users/csb/Desktop/museloop-tasks/old-theme";
const outputPath = process.argv[3] ?? resolve("app/Fixtures/theme/theme-tokens-reference.json");

// ---- 调色板：从旧版 TypeScript 里读出来（不重新抄一份数值） ----
const palettesSource = readFileSync(resolve(sourceDir, "packages_shared_theme_palettes.ts"), "utf8");
const body = palettesSource.slice(
  palettesSource.indexOf("export const THEMES = ["),
  palettesSource.indexOf("] as const satisfies readonly ThemeDefinition[];")
);
const themes = body
  .split(/\n\t\{\n/)
  .slice(1)
  .map((block) => {
    const id = block.match(/id: "([^"]+)"/)[1];
    const label = block.match(/label: "([^"]+)"/)[1];
    const readMode = (mode) => {
      const section = block.match(new RegExp(mode + ": \\{([^}]*)\\}"))[1];
      const roles = {};
      for (const match of section.matchAll(/(\w+): "(#[0-9a-fA-F]{6})"/g)) {
        roles[match[1]] = match[2].toLowerCase();
      }
      return roles;
    };
    return { id, label, dark: readMode("dark"), light: readMode("light") };
  });

// ---- 颜色数学：packages/shared/theme/color.ts ----
const parseHex = (hex) => {
  const value = hex.replace("#", "");
  const full = value.length === 3 ? [...value].map((c) => c + c).join("") : value.slice(0, 6);
  return [0, 2, 4].map((i) => Number.parseInt(full.slice(i, i + 2), 16) / 255);
};
const toHex = ([r, g, b]) =>
  `#${[r, g, b]
    .map((c) => Math.round(Math.min(1, Math.max(0, c)) * 255).toString(16).padStart(2, "0"))
    .join("")}`;
const toLinear = (c) => (c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
const fromLinear = (c) => (c <= 0.0031308 ? c * 12.92 : 1.055 * c ** (1 / 2.4) - 0.055);
const rgbToOklab = (rgb) => {
  const [r, g, b] = rgb.map(toLinear);
  const l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
  const m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
  const s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
  return [
    0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.8086757662 * s,
  ];
};
const oklabToRgb = ([L, a, b]) => {
  const l = (L + 0.3963377774 * a + 0.2158037573 * b) ** 3;
  const m = (L - 0.1055613458 * a - 0.0638541728 * b) ** 3;
  const s = (L - 0.0894841775 * a - 1.291485548 * b) ** 3;
  return [
    4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
    -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s,
  ].map(fromLinear);
};
const mixColor = (from, to, amount) => {
  const a = rgbToOklab(parseHex(from));
  const b = rgbToOklab(parseHex(to));
  return toHex(oklabToRgb([0, 1, 2].map((i) => a[i] + (b[i] - a[i]) * amount)));
};
const withAlpha = (hex, alpha) => `${toHex(parseHex(hex))}${Math.round(alpha * 255).toString(16).padStart(2, "0")}`;
const relativeLuminance = (hex) => {
  const [r, g, b] = parseHex(hex).map(toLinear);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
};

// ---- 派生规则：frontend/src/renderer/lib/theme-tokens.ts ----
const textOn = (fill) => {
  const automatic = Math.sqrt(0.05 * 1.05) - 0.05;
  const cutoff = automatic + (1 - automatic) * 0.22;
  return relativeLuminance(fill) < cutoff ? "#ffffff" : "#000000";
};

const deriveThemeTokens = (p, mode) => {
  const dark = mode === "dark";
  const primary = p.primary ?? p.accent;
  const onPrimary = textOn(primary);
  const onAccent = textOn(p.accent);
  const popover = dark ? mixColor(p.panel, p.element, 0.6) : mixColor(p.panel, "#ffffff", 0.6);
  const fade = (amount) => mixColor(p.bg, p.text, amount);
  const bright = (color) => (dark ? mixColor(color, "#ffffff", 0.22) : mixColor(color, p.text, 0.22));
  const inReview = mixColor(p.orange, p.yellow, 0.5);
  const validating = mixColor(p.red, p.purple, 0.5);
  return {
    "--background": p.bg,
    "--foreground": p.text,
    "--card": p.panel,
    "--card-foreground": p.text,
    "--popover": popover,
    "--popover-foreground": p.text,
    "--primary": primary,
    "--primary-foreground": onPrimary,
    "--secondary": p.element,
    "--secondary-foreground": p.text,
    "--muted": p.element,
    "--muted-foreground": p.muted,
    "--accent": p.element,
    "--accent-foreground": p.text,
    "--destructive": "#fb4934",
    "--destructive-foreground": "#ffffff",
    "--border": withAlpha(p.text, dark ? 0.09 : 0.11),
    "--input": withAlpha(p.text, dark ? 0.06 : 0.07),
    "--ring": p.accent,
    "--chart-1": fade(0.85),
    "--chart-2": fade(0.65),
    "--chart-3": fade(0.5),
    "--chart-4": fade(0.38),
    "--chart-5": fade(0.22),
    "--sidebar": p.sidebar,
    "--sidebar-foreground": p.text,
    "--sidebar-primary": primary,
    "--sidebar-primary-foreground": onPrimary,
    "--sidebar-accent": p.element,
    "--sidebar-accent-foreground": p.text,
    "--sidebar-ring": p.accent,
    "--color-text-passive": fade(0.62),
    "--color-brand-logo": p.accent,
    "--color-brand-logo-bright": bright(p.accent),
    "--color-brand-logo-foreground": onAccent,
    "--color-brand-logo-text": p.accent,
    "--color-text-markdown-code": p.accent,
    "--color-text-markdown-link": p.accent,
    "--color-text-markdown-link-hover": bright(p.accent),
    "--color-status-working": p.blue,
    "--color-status-needs-you": p.orange,
    "--color-status-validating": validating,
    "--color-status-in-review": inReview,
    "--color-status-ready": p.green,
    "--color-status-merged": p.purple,
    "--color-project-accent-violet": p.purple,
    "--color-term-black": p.bg,
    "--color-term-red": p.red,
    "--color-term-green": p.green,
    "--color-term-yellow": p.yellow,
    "--color-term-blue": p.blue,
    "--color-term-magenta": p.purple,
    "--color-term-cyan": p.cyan,
    "--color-term-white": p.muted,
    "--color-term-bright-black": mixColor(p.muted, p.bg, 0.25),
    "--color-term-bright-red": bright(p.red),
    "--color-term-bright-green": bright(p.green),
    "--color-term-bright-yellow": bright(p.yellow),
    "--color-term-bright-blue": bright(p.blue),
    "--color-term-bright-magenta": bright(p.purple),
    "--color-term-bright-cyan": bright(p.cyan),
    "--color-term-bright-white": p.text,
    "--color-term-selection-dark": withAlpha(p.accent, 0.3),
    "--color-term-selection-light": withAlpha(p.accent, 0.25),
    "--color-term-selection-inactive": withAlpha(p.muted, 0.2),
    "--color-term-selection-inactive-light": withAlpha(p.muted, 0.15),
    "--color-interactive-hover": withAlpha(p.text, 0.04),
    "--color-interactive-active": withAlpha(p.text, 0.07),
  };
};

const output = {};
for (const theme of themes) {
  output[theme.id] = {
    label: theme.label,
    dark: deriveThemeTokens(theme.dark, "dark"),
    light: deriveThemeTokens(theme.light, "light"),
  };
}

mkdirSync(dirname(outputPath), { recursive: true });
writeFileSync(outputPath, JSON.stringify(output, null, 2) + "\n");
console.log(`参考 token 已写到 ${outputPath}（${themes.length} 个主题 × 深浅两套）`);
