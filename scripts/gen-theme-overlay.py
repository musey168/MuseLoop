#!/usr/bin/env python3
"""按 CAO **当前构建产物** 生成 MuseLoop 的两套主题覆盖层（亮 / 暗）。

用法：
  python3 scripts/gen-theme-overlay.py --css <CAO 打包的 index-*.css> \
      --out-dir app/Sources/MuseLoopKit/Resources/WebOverlay [--mode light|dark|both]

为什么必须是脚本而不是手写 CSS：CAO 每次升级都会换掉整个 web_ui，类名与颜色会变。
覆盖层只对**产物里真实存在的选择器**生成规则，升级后重跑即可，不靠猜。

两套调色板都来自旧 MuseLoop 的 Orchestrate 主题（theme-palettes.ts / tokens.css）。
除了颜色映射，脚本还负责三件「不靠肉眼」的事：
  1. 角色：CAO 用实心 emerald 当主按钮，MuseLoop 的主按钮是中性色（primary）——绿色只留给状态；
  2. 对比度：所有文字色对画布 / 面板 / 元素三种面都算过 WCAG，不足 4.5:1 就自动往文字色收；
  3. 实心色块上的白字：按对比度自动选白字还是深字，不留「白字压在亮黄上」这种洞。

只覆盖颜色，不改结构与行为；不改上游任何文件（覆盖层由 App 注入到 WebView）。
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

# ── 颜色工具（OKLab 混色 + WCAG 对比度）─────────────────────────────────────────


def hex_to_rgb(value: str) -> tuple[float, float, float]:
    h = value.lstrip("#")
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))  # type: ignore[return-value]


def rgb_to_hex(rgb: tuple[float, float, float]) -> str:
    return "#" + "".join(f"{round(max(0.0, min(1.0, c)) * 255):02x}" for c in rgb)


def _to_linear(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _from_linear(c: float) -> float:
    return 12.92 * c if c <= 0.0031308 else 1.055 * (c ** (1 / 2.4)) - 0.055


def to_oklab(value: str) -> tuple[float, float, float]:
    r, g, b = (_to_linear(c) for c in hex_to_rgb(value))
    l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
    l, m, s = (x ** (1 / 3) if x > 0 else 0.0 for x in (l, m, s))
    return (
        0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
        1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
        0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    )


def from_oklab(lab: tuple[float, float, float]) -> str:
    l, a, b = lab
    l_ = (l + 0.3963377774 * a + 0.2158037573 * b) ** 3
    m_ = (l - 0.1055613458 * a - 0.0638541728 * b) ** 3
    s_ = (l - 0.0894841775 * a - 1.2914855480 * b) ** 3
    r = +4.0767416621 * l_ - 3.3077115913 * m_ + 0.2309699292 * s_
    g = -1.2684380046 * l_ + 2.6097574011 * m_ - 0.3413193965 * s_
    bb = -0.0041960863 * l_ - 0.7034186147 * m_ + 1.7076147010 * s_
    return rgb_to_hex((_from_linear(r), _from_linear(g), _from_linear(bb)))  # type: ignore[arg-type]


def mix(a: str, b: str, t: float) -> str:
    """在 OKLab 里把 a 往 b 混 t（0 = 全 a，1 = 全 b）。"""
    la, lb = to_oklab(a), to_oklab(b)
    return from_oklab(tuple(x + (y - x) * t for x, y in zip(la, lb)))  # type: ignore[arg-type]


def luminance(value: str) -> float:
    r, g, b = (_to_linear(c) for c in hex_to_rgb(value))
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(fg: str, bg: str) -> float:
    a, b = luminance(fg), luminance(bg)
    hi, lo = max(a, b), min(a, b)
    return (hi + 0.05) / (lo + 0.05)


def ensure_contrast(fg: str, backgrounds: list[str], toward: str, floor: float = 4.5) -> str:
    """文字色对所有底面都要 ≥ floor；不够就往 toward（该模式的文字色）收，直到达标。"""
    color = fg
    for _ in range(24):
        if all(contrast(color, bg) >= floor for bg in backgrounds):
            return color
        color = mix(color, toward, 0.08)
    raise SystemExit(f"对比度压不上去：{fg}（底面 {backgrounds}）")


def with_alpha(color: str, pct: float) -> str:
    if pct >= 99.5:
        return color
    return f"color-mix(in oklab, {color} {round(pct, 1)}%, transparent)"


# ── 两套调色板（旧 MuseLoop 的 Orchestrate 主题）────────────────────────────────

LIGHT = {
    "canvas": "#fbfaf9", "inset": "#f5f4f3", "panel": "#ffffff", "element": "#f1f0ef",
    "text": "#121111", "muted": "#5f5d5c",
    "accent": "#338ad3", "accent_text": "#2f6da4",
    "primary": "#201f1e", "on_primary": "#ffffff",
    "red": "#e7000b", "orange": "#c2412d", "yellow": "#ca8a04", "green": "#16a34a",
    "blue": "#2563eb", "purple": "#9333ea", "cyan": "#3d7a7a",
    "border": {500: 11, 600: 10, 700: 9, 800: 8}, "border_rgb": "0 0 0",
    "bg_steps": {300: 0.30, 500: 0.10, 600: 0.06, 700: 0.03},
    "text_steps": {200: 0.25, 300: 0.50, 500: 0.06, 600: 0.10},
    "scroll": "#d5d4d3", "white": "#ffffff", "bright": 0.0,
}

DARK = {
    "canvas": "#1c1b1a", "inset": "#151413", "panel": "#252423", "element": "#2f2e2d",
    "text": "#f6f5f4", "muted": "#a9a7a6",
    "accent": "#338ad3", "accent_text": "#66a4de",
    "primary": "#e0dfde", "on_primary": "#1c1b1a",
    "red": "#ff6467", "orange": "#f06445", "yellow": "#facc15", "green": "#4ade80",
    "blue": "#60a5fa", "purple": "#c084fc", "cyan": "#56b6c2",
    "border": {500: 16, 600: 13, 700: 11, 800: 9}, "border_rgb": "1 0 0",
    "bg_steps": {300: 0.55, 500: 0.20, 600: 0.12, 700: 0.06},
    "text_steps": {200: 0.25, 300: 0.50, 500: 0.06, 600: 0.10},
    "scroll": "#403f3e", "white": "#f6f5f4", "bright": 0.22,
}

# xterm 的画布颜色由 CAO 的 JS 主题决定（#0d1117），CSS 改不了；终端相关的面保持同色。
TERMINAL = "#0d1117"

STATUS = ("red", "emerald", "amber", "orange", "yellow", "cyan", "sky", "violet",
          "purple", "indigo", "teal", "rose", "lime", "fuchsia", "green")

BG_TINT = {100: 1.0, 200: 1.0, 300: 1.0, 400: 1.0, 500: 1.0, 600: 1.0,
           700: 0.7, 800: 0.5, 900: 0.4, 950: 0.3}
LINE_TINT = {100: 1.0, 200: 1.0, 300: 1.0, 400: 1.0, 500: 1.0,
             600: 0.75, 700: 0.5, 800: 0.4, 900: 0.3, 950: 0.25}


class Theme:
    """一套主题的全部派生角色。构造时就把对比度算掉。"""

    def __init__(self, name: str, p: dict[str, object]) -> None:
        self.name = name
        self.p = p
        self._solid: dict[tuple[str, int], str] = {}
        self.surfaces = [p["canvas"], p["panel"], p["element"]]  # type: ignore[list-item]

        self.hues = {
            "red": p["red"], "rose": mix(p["red"], p["purple"], 0.35),  # type: ignore[arg-type]
            "orange": p["orange"], "amber": mix(p["orange"], p["yellow"], 0.5),  # type: ignore[arg-type]
            "yellow": p["yellow"], "lime": mix(p["green"], p["yellow"], 0.5),  # type: ignore[arg-type]
            "emerald": p["green"], "green": p["green"],
            "teal": mix(p["green"], p["cyan"], 0.5), "cyan": p["cyan"],  # type: ignore[arg-type]
            "sky": mix(p["blue"], p["cyan"], 0.4),  # type: ignore[arg-type]
            "indigo": mix(p["blue"], p["purple"], 0.35),  # type: ignore[arg-type]
            "violet": p["purple"], "purple": p["purple"],
            "fuchsia": mix(p["purple"], p["red"], 0.5),  # type: ignore[arg-type]
        }
        self.semantic = {
            "accent": p["purple"], "danger": p["red"], "info": p["blue"],
            "neutral": p["muted"], "success": p["green"], "warning": self.hues["amber"],
        }

        ts = p["text_steps"]  # type: ignore[index]
        raw_text = {
            100: p["text"],
            200: mix(p["text"], p["muted"], ts[200]),  # type: ignore[index,arg-type]
            300: mix(p["text"], p["muted"], ts[300]),  # type: ignore[index,arg-type]
            400: p["muted"],
            500: mix(p["muted"], p["canvas"], ts[500]),  # type: ignore[index,arg-type]
            600: mix(p["muted"], p["canvas"], ts[600]),  # type: ignore[index,arg-type]
        }
        self.text_ramp = {k: ensure_contrast(v, self.surfaces, p["text"])  # type: ignore[arg-type]
                          for k, v in raw_text.items()}

        bs = p["bg_steps"]  # type: ignore[index]
        self.bg_ramp = {
            300: mix(p["element"], p["text"], bs[300]),  # type: ignore[index,arg-type]
            500: mix(p["element"], p["text"], bs[500]),  # type: ignore[index,arg-type]
            600: mix(p["element"], p["text"], bs[600]),  # type: ignore[index,arg-type]
            700: mix(p["element"], p["text"], bs[700]),  # type: ignore[index,arg-type]
            800: p["element"], 900: p["panel"], 950: p["canvas"],
        }

        # 文字色：暗色往白里提（旧 App 的 theme-tokens.ts 就是这么做的），再统一过对比度
        self.hue_text = {h: ensure_contrast(self._bright(c), self.surfaces, p["text"])  # type: ignore[arg-type]
                         for h, c in self.hues.items()}
        self.semantic_text = {k: ensure_contrast(self._bright(c), self.surfaces, p["text"])  # type: ignore[arg-type]
                              for k, c in self.semantic.items()}
        self.accent_text = ensure_contrast(p["accent_text"], self.surfaces, p["text"])  # type: ignore[arg-type]

        self.hex_bg = {
            "0f0f14": p["canvas"], "0a0d12": p["canvas"], "080b10": p["inset"],
            "0b1016": p["panel"], "0b1017": p["panel"], "0c1118": p["panel"], "0d131b": p["panel"],
            "0d1117": TERMINAL,
            "0f151d": p["element"], "131b25": p["element"], "18212d": p["element"],
            "0a1322": mix(p["accent"], p["canvas"], 0.80),  # 步骤圆点：运行中
            "0f1828": mix(p["accent"], p["canvas"], 0.82),  # 选中的步骤行
            "10233f": mix(p["accent"], p["canvas"], 0.70),
            "15305a": mix(p["accent"], p["canvas"], 0.62),  # 悬停
            "1a1306": mix(self.hues["amber"], p["canvas"], 0.80),
            "170e06": mix(self.hues["amber"], p["canvas"], 0.80),
            "07140d": mix(p["green"], p["canvas"], 0.80),
        }

    def _bright(self, color: str) -> str:
        amount = self.p["bright"]  # type: ignore[index]
        return mix(color, "#ffffff", amount) if amount else color  # type: ignore[arg-type]

    # —— 通用映射 ——

    def fill(self, base: str, shade: int, alpha: str | None) -> str:
        if shade <= 200:
            return mix(base, self.p["text"], 0.6)  # 浅色号：开关滑块这类「亮的小块」
        if shade == 300:
            return mix(base, self.p["text"], 0.35)
        if alpha:
            return with_alpha(base, int(alpha) * BG_TINT.get(shade, 1.0))
        return self.solid(base, shade)

    def solid(self, base: str, shade: int) -> str:
        """实心填充色：先按色阶取色，再保证上面压白字或深字时至少有一个够 4.5:1。"""
        key = (base, shade)
        if key not in self._solid:
            raw = base if shade <= 600 else mix(base, self.p["canvas"],  # type: ignore[arg-type]
                                               {700: 0.18, 800: 0.32, 900: 0.5, 950: 0.6}.get(shade, 0.5))
            self._solid[key] = self.on_color(raw)[1]
        return self._solid[key]

    def line(self, base: str, shade: int, alpha: str | None) -> str:
        tint = LINE_TINT.get(shade, 1.0) * (int(alpha) / 100 if alpha else 1) * 100
        return with_alpha(base, tint)

    def rule(self, sel: str) -> tuple[str, str] | None:
        p = self.p
        # 任意值背景 / 文字
        m = re.search(r"\\\[\\#([0-9a-fA-F]{6})\\\](?:\\?/(\d+))?", sel)
        if m and re.search(r"(?:^|[\\:.])(?:bg|background)", sel):
            hexv = m.group(1).lower()
            color = self.hex_bg.get(hexv)
            if color is None:
                print(f"    ! 未登记的任意值背景 #{hexv}，按面板色处理（{sel}）", file=sys.stderr)
                color = p["panel"]  # type: ignore[assignment]
            return "background-color", (with_alpha(color, int(m.group(2))) if m.group(2) else color)  # type: ignore[arg-type]
        if m and re.search(r"(?:^|[\\:.])(?:text|color)", sel):
            return "color", p["text"]  # type: ignore[return-value]

        # 灰阶
        m = re.search(r"(?:^|[\\:.])(bg|text|border|divide|ring|placeholder|outline)-gray-(\d{3})(?:\\?/(\d+))?", sel)
        if m:
            kind, shade, alpha = m.group(1), int(m.group(2)), m.group(3)
            if kind == "bg":
                c = self.bg_ramp.get(shade, p["panel"])  # type: ignore[arg-type]
                return "background-color", (with_alpha(c, int(alpha)) if alpha else c)  # type: ignore[arg-type]
            if kind in ("text", "placeholder"):
                return "color", self.text_ramp.get(shade, p["muted"])  # type: ignore[return-value]
            a = p["border"].get(shade, 11) * (int(alpha) / 100 if alpha else 1)  # type: ignore[index]
            prop = {"ring": "--tw-ring-color", "outline": "outline-color"}.get(kind, "border-color")
            return prop, f"oklch({p['border_rgb']} / {round(a, 1)}%)"  # type: ignore[index]

        # CAO 语义色
        m = re.search(r"(?:^|[\\:.])(bg|text|border|ring|outline)-cao-([a-z]+)(?:\\?/(\d+))?", sel)
        if m:
            kind, name, alpha = m.group(1), m.group(2), m.group(3)
            if name not in self.semantic:
                return None
            if kind == "bg":
                fill = self.solid(self.semantic[name], 500)
                return "background-color", (with_alpha(fill, int(alpha)) if alpha else fill)
            if kind == "text":
                return "color", (with_alpha(self.semantic_text[name], int(alpha)) if alpha else self.semantic_text[name])
            prop = {"ring": "--tw-ring-color", "outline": "outline-color"}.get(kind, "border-color")
            return prop, (with_alpha(self.semantic[name], int(alpha)) if alpha else self.semantic[name])

        # 品牌蓝
        m = re.search(r"(?:^|[\\:.])(bg|text|border|ring|outline|divide)-blue-(\d{3})(?:\\?/(\d+))?", sel)
        if m:
            kind, shade, alpha = m.group(1), int(m.group(2)), m.group(3)
            accent = p["accent"]  # type: ignore[assignment]
            if kind == "bg":
                return "background-color", self.fill(accent, shade, alpha)  # type: ignore[arg-type]
            if kind == "text":
                return "color", (with_alpha(self.accent_text, int(alpha)) if alpha else self.accent_text)
            prop = {"ring": "--tw-ring-color", "outline": "outline-color"}.get(kind, "border-color")
            return prop, self.line(accent, shade, alpha)  # type: ignore[arg-type]

        # 其余色相
        m = re.search(r"(?:^|[\\:.])(bg|text|border|ring|outline|divide)-(" + "|".join(STATUS) + r")-(\d{3})(?:\\?/(\d+))?", sel)
        if m:
            kind, hue, shade, alpha = m.group(1), m.group(2), int(m.group(3)), m.group(4)
            base = self.hues[hue]
            if kind == "bg":
                return "background-color", self.fill(base, shade, alpha)
            if kind == "text":
                return "color", (with_alpha(self.hue_text[hue], int(alpha)) if alpha else self.hue_text[hue])
            prop = {"ring": "--tw-ring-color", "outline": "outline-color"}.get(kind, "border-color")
            return prop, self.line(base, shade, alpha)

        # 白
        if re.search(r"(?:^|[\\:.])(text-white|\\\[color\\:white\\\])", sel):
            return "color", p["text"]  # type: ignore[return-value]
        m = re.search(r"(?:^|[\\:.])(bg-white)(?:\\?/(\d+))?", sel)
        if m:
            return "background-color", (with_alpha(p["white"], int(m.group(2))) if m.group(2) else p["white"])  # type: ignore[index,arg-type]
        return None

    # —— 角色层：主按钮、实心色块上的字 ——

    def role_rules(self) -> list[str]:
        p = self.p
        primary, on_primary = p["primary"], p["on_primary"]  # type: ignore[misc]
        hover = mix(primary, p["canvas"] if self.name == "dark" else "#ffffff", 0.12)  # type: ignore[arg-type]
        green = p["green"]  # type: ignore[assignment]
        rules = [
            # 1. 实心色块上的白字：按对比度自动选白字还是深字
        ]
        for token, fill in self._solid_fills().items():
            chosen, _ = self.on_color(fill)
            rules.append(f'[class~="{token}"][class~="text-white"] {{ color: {chosen} !important; }}')

        rules += [
            # 2. CAO 的实心 emerald 是主按钮 / 选中态，不是状态色：换成 MuseLoop 的 primary
            f'[class~="bg-emerald-600"], [class~="bg-emerald-700"] {{ background-color: {primary} !important; }}',
            f'[class~="hover:bg-emerald-500"]:hover, [class~="hover:bg-emerald-600"]:hover {{ background-color: {hover} !important; }}',
            f'[class~="bg-emerald-600"][class~="text-white"], [class~="bg-emerald-700"][class~="text-white"] {{ color: {on_primary} !important; }}',
            f'[class~="from-emerald-600"] {{ --tw-gradient-from: {primary} !important; }}',
            f'[class~="to-emerald-500"] {{ --tw-gradient-to: {primary} !important; }}',
            f'[class~="from-emerald-600"][class~="text-white"] {{ color: {on_primary} !important; }}',
            f'[class~="shadow-emerald-500/20"] {{ --tw-shadow-color: oklch(0 0 0 / {"35%" if self.name == "dark" else "12%"}) !important; }}',
            # 3. 成功提示条（实心绿 + 绿边）保持绿色，别被主按钮规则带走
            f'[class~="bg-emerald-600"][class~="border-emerald-500"] {{ background-color: {self.solid(green, 600)} !important; }}',
            f'[class~="bg-emerald-600"][class~="border-emerald-500"][class~="text-white"] {{ color: {self.on_color(self.solid(green, 600))[0]} !important; }}',
        ]
        return rules

    def _solid_fills(self) -> dict[str, str]:
        """实心色块类 → 实际填充色（只收没有透明度的）。"""
        fills: dict[str, str] = {}
        for hue, base in self.hues.items():
            for shade in (400, 500, 600, 700):
                fills[f"bg-{hue}-{shade}"] = self.solid(base, shade)
        for shade in (500, 600, 700):
            fills[f"bg-blue-{shade}"] = self.solid(self.p["accent"], shade)  # type: ignore[arg-type]
        for name, base in self.semantic.items():
            fills[f"bg-cao-{name}"] = self.solid(base, 500)
        return fills

    def on_color(self, fill: str) -> tuple[str, str]:
        """实心色块上该用什么颜色的字：白字与「对面色」里对比度高的那个；
        两边都不到 4.5:1 就把色块本身往对的方向压一档，保证可读。返回（字色, 调整后的填充色）。"""
        opposite = self.p["canvas"] if self.name == "dark" else self.p["text"]  # type: ignore[index]
        fill_now = fill
        for _ in range(24):
            white, dark = contrast("#ffffff", fill_now), contrast(opposite, fill_now)  # type: ignore[arg-type]
            if max(white, dark) >= 4.5:
                return ("#ffffff" if white >= dark else opposite), fill_now  # type: ignore[return-value]
            fill_now = mix(fill_now, "#000000" if white >= dark else "#ffffff", 0.08)
        return ("#ffffff" if white >= dark else opposite), fill_now  # type: ignore[return-value]


THEMES = {"light": Theme("light", LIGHT), "dark": Theme("dark", DARK)}


# ── 扫描与生成 ────────────────────────────────────────────────────────────────

BLOCK = re.compile(r"([^{}]+)\{([^{}]*)\}")
# 选择器里的逗号可能被转义（.shadow-\[0_0_0_3px_rgba\(52\,211\,153…），不能按裸逗号切
SPLIT_SELECTORS = re.compile(r"(?<!\\),")


def is_dark_hex(hexv: str) -> bool:
    r, g, b = (int(hexv[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return (0.2126 * r + 0.7152 * g + 0.0722 * b) < 0.5


SHADOW_HEX_MAP = {
    "34d399": "green", "10b981": "green", "3b82f6": "accent", "facc15": "yellow",
}


def remap_shadow_color(theme: Theme, decls: str) -> str | None:
    """从 --tw-shadow 声明里取出 var(--tw-shadow-color, <写死的颜色>)，换成 MuseLoop 的角色色。"""
    m = re.search(r"var\(--tw-shadow-color,\s*([^)]+)\)", decls)
    if not m:
        return None
    value = m.group(1).strip()
    if value.startswith("#"):
        h = value[1:].lower()
        role = SHADOW_HEX_MAP.get(h[:6])
        if role is None or len(h) not in (6, 8):
            return None
        base = theme.p[role] if role != "accent" else theme.p["accent"]  # type: ignore[index]
        alpha = int(h[6:8], 16) / 255 * 100 if len(h) == 8 else 100
        return with_alpha(base, alpha)  # type: ignore[arg-type]
    rgb = re.fullmatch(r"rgba?\((\d+),(\d+),(\d+),([0-9.]+)\)", value)
    if rgb:
        key = f"{int(rgb.group(1)):02x}{int(rgb.group(2)):02x}{int(rgb.group(3)):02x}"
        role = SHADOW_HEX_MAP.get(key)
        if role is None:
            return None
        return with_alpha(theme.p[role], float(rgb.group(4)) * 100)  # type: ignore[index,arg-type]
    return None


def generate(css: str, theme: Theme) -> str:
    p = theme.p
    selectors: list[str] = []
    for m in BLOCK.finditer(css):
        for part in SPLIT_SELECTORS.split(m.group(1)):
            sel = part.strip()
            if re.search(r"divide-", sel) and ":not(:last-child)" not in sel:
                sel = f":where({sel}>:not(:last-child))"
            if sel.startswith((".", ":")) and theme.rule(sel) and sel not in selectors:
                selectors.append(sel)

    rules: list[str] = []

    # :root 变量块：divide / ring / shadow / placeholder 这些走 var(--color-gray-*) 的用法一并生效
    ramp = {
        50: mix(p["text"], p["white"], 0.5),  # type: ignore[arg-type]
        100: theme.text_ramp[100], 200: theme.text_ramp[200], 300: theme.text_ramp[300],
        400: theme.text_ramp[400], 500: theme.text_ramp[500], 600: theme.text_ramp[600],
        700: theme.bg_ramp[700], 800: theme.bg_ramp[800], 900: theme.bg_ramp[900], 950: theme.bg_ramp[950],
    }
    rules.append(":root {\n" + "\n".join(f"  --color-gray-{s}: {v};" for s, v in ramp.items()) + "\n}")

    for sel in selectors:
        prop, val = theme.rule(sel)  # type: ignore[misc]
        rules.append(f"{sel} {{ {prop}: {val} !important; }}")

    # 渐变停靠色
    gradient: dict[str, list[str]] = {}
    for m in BLOCK.finditer(css):
        decls = m.group(2)
        for var in ("--tw-gradient-from", "--tw-gradient-to", "--tw-gradient-via"):
            vm = re.search(re.escape(var) + r"\s*:\s*#([0-9a-fA-F]{6,8})", decls)
            if not vm or not is_dark_hex(vm.group(1)):
                continue
            for part in SPLIT_SELECTORS.split(m.group(1)):
                sel = part.strip()
                if not sel.startswith("."):
                    continue
                if re.search(r"from-", sel):
                    val = with_alpha(theme.bg_ramp[800], 80)
                elif re.search(r"to-", sel):
                    val = with_alpha(theme.bg_ramp[900], 80)
                else:
                    val = theme.bg_ramp[800]
                gradient.setdefault(sel, []).append(f"{var}: {val}")

    # 走 var(--color-*) 的渐变类（from-emerald-600 之类）声明里没有色值，按类名补
    for m in BLOCK.finditer(css):
        for part in SPLIT_SELECTORS.split(m.group(1)):
            sel = part.strip()
            if not sel.startswith("."):
                continue
            gm = re.search(r"(?:^|[\\:.])(from|to|via)-(gray|blue|" + "|".join(STATUS) + r")-(\d{3})(?:\\?/(\d+))?", sel)
            if not gm or sel in gradient:
                continue
            stop, name, shade, alpha = gm.group(1), gm.group(2), int(gm.group(3)), gm.group(4)
            base = (theme.bg_ramp.get(shade, p["panel"]) if name == "gray"  # type: ignore[arg-type]
                    else p["accent"] if name == "blue" else theme.hues[name])  # type: ignore[index]
            gradient.setdefault(sel, []).append(f"--tw-gradient-{stop}: {with_alpha(base, int(alpha)) if alpha else base}")  # type: ignore[arg-type]

    for sel, decls in gradient.items():
        rules.append(f"{sel} {{ {'; '.join(decls)} !important; }}")

    # 阴影颜色：shadow-<色>-<号>/<透明度> 与任意值里的写死颜色
    for m in BLOCK.finditer(css):
        for part in SPLIT_SELECTORS.split(m.group(1)):
            sel = part.strip()
            if not sel.startswith("."):
                continue
            sm = re.search(r"(?:^|[\\:.])(shadow)-(gray|blue|" + "|".join(STATUS) + r")-(\d{3})(?:\\?/(\d+))?", sel)
            if sm:
                name, shade, alpha = sm.group(2), int(sm.group(3)), sm.group(4)
                base = (theme.bg_ramp.get(shade, p["panel"]) if name == "gray"  # type: ignore[arg-type]
                        else p["accent"] if name == "blue" else theme.hues[name])  # type: ignore[index]
                rules.append(f"{sel} {{ --tw-shadow-color: {with_alpha(base, int(alpha)) if alpha else base} !important; }}")  # type: ignore[arg-type]
                continue
            if "shadow-\\[" not in sel:
                continue
            remapped = remap_shadow_color(theme, m.group(2))
            if remapped:
                rules.append(f"{sel} {{ --tw-shadow-color: {remapped} !important; }}")

    # 角色层（放在最后：同优先级下后写的赢）
    rules += theme.role_rules()

    # 全局：页面底色、滚动条、焦点环、默认边框色（CAO 写死的，不在类名里）
    rules.append(f"body {{ background: {p['canvas']} !important; }}")
    rules.append(f"::-webkit-scrollbar-thumb {{ background: {p['scroll']} !important; }}")
    rules.append(f":focus-visible {{ outline-color: {p['accent']} !important; }}")
    if theme.name == "dark":
        # Tailwind 的 reset 用 var(--color-gray-200) 当默认边框色（亮灰），暗色下必须压成细边；
        # 不加 !important：显式的 border-* 类（0,1,0）仍然优先。
        rules.append(f"*, ::before, ::after, ::backdrop {{ border-color: oklch({p['border_rgb']} / 9%); --tw-ring-offset-color: {p['canvas']}; }}")
    else:
        rules.append(f"*, ::before, ::after, ::backdrop {{ border-color: oklch({p['border_rgb']} / 9%); }}")

    label = "亮色" if theme.name == "light" else "暗色"
    header = (
        f"/* MuseLoop {label}主题层 —— 由 scripts/gen-theme-overlay.py 按 CAO 当前构建产物自动生成，请勿手改\n"
        f" * 调色板取自旧 MuseLoop 的 Orchestrate {label}调色板（画布 {p['canvas']} / 面板 {p['panel']} / 元素 {p['element']}）\n"
        f" * 只覆盖颜色，不改变任何结构与行为；CAO 升级后重跑脚本即可。\n"
        f" */\n"
    )
    seen: set[str] = set()
    unique = [r for r in rules if not (r in seen or seen.add(r))]  # type: ignore[func-returns-value]
    return header + "\n".join(unique) + "\n"


def check(theme: Theme) -> None:
    """生成前把硬标准算掉：文字 ≥ 4.5:1；主按钮与其上的字也要够。"""
    p = theme.p
    bad: list[str] = []
    texts = {f"gray-{s}": c for s, c in theme.text_ramp.items()}
    texts["品牌文字"] = theme.accent_text
    texts.update({h: c for h, c in theme.hue_text.items()})
    texts.update({f"cao-{k}": c for k, c in theme.semantic_text.items()})
    for name, fg in texts.items():
        for bg in theme.surfaces:
            ratio = contrast(fg, bg)
            if ratio < 4.5:
                bad.append(f"{name} {fg} on {bg} = {ratio:.2f}:1")
    ratio = contrast(p["on_primary"], p["primary"])  # type: ignore[arg-type]
    if ratio < 4.5:
        bad.append(f"主按钮文字 {p['on_primary']} on {p['primary']} = {ratio:.2f}:1")
    for token, fill in theme._solid_fills().items():
        on, _ = theme.on_color(fill)
        ratio = contrast(on, fill)
        if ratio < 4.5:
            bad.append(f"{token} 上的字 {on} on {fill} = {ratio:.2f}:1")
    if bad:
        raise SystemExit(f"[{theme.name}] 对比度不达标：\n  " + "\n  ".join(bad))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--css", required=True, help="CAO 打包的 index-*.css")
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--mode", choices=("light", "dark", "both"), default="both")
    args = ap.parse_args()

    css = Path(args.css).read_text(encoding="utf-8", errors="ignore")
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    modes = ("light", "dark") if args.mode == "both" else (args.mode,)
    for mode in modes:
        theme = THEMES[mode]
        check(theme)
        text = generate(css, theme)
        path = out_dir / f"museloop-{mode}.css"
        path.write_text(text, encoding="utf-8")
        print(f"    {path}: {text.count('{')} 条规则")


if __name__ == "__main__":
    main()
