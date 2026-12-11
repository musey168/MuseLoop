#!/usr/bin/env python3
"""重新生成 museloop 的全部品牌资产。

几何、配色和排版只有这一份来源：改这里，然后重跑本脚本，产物覆盖
`docusaurus/static/img/` 与 `docs/images/`。手改那些 SVG 会在下一次
重跑时丢掉。

    uv run --with fonttools python scripts/build_brand.py

依赖：

- ``fonttools``：把文字转成路径。转成路径之后，SVG 不再依赖访客机器上
  装了什么字体——SVG 里留 live text 的话，同一个文件在每台机器上会长得
  不一样。拉丁字形取系统自带的 Helvetica Neue，中文取 Hiragino Sans GB，
  两者都是 macOS 自带。
- ``rsvg-convert``：把 SVG 光栅化成 PNG。只影响 PNG 产物，SVG 本身不依赖它。

浅色与暗色两套配色就是本文件里的 ``LIGHT`` 与 ``DARK`` 两张表。SVG 里写的是
字面色值，暗色用 ``@media (prefers-color-scheme: dark)`` 覆盖成另一组字面值。
不用 CSS 变量，因为 librsvg 不解析 ``var()``，光栅化出来的 PNG 会变成一片黑。
"""

from __future__ import annotations

import functools
import math
import subprocess
import sys
from pathlib import Path

try:
    from fontTools.misc.transform import Transform
    from fontTools.pens.svgPathPen import SVGPathPen
    from fontTools.pens.transformPen import TransformPen
    from fontTools.ttLib import TTCollection
except ImportError:  # pragma: no cover - 依赖缺失时给出可执行的提示
    sys.exit("需要 fonttools：uv run --with fonttools python scripts/build_brand.py")

ROOT = Path(__file__).resolve().parent.parent
IMG = ROOT / "docusaurus" / "static" / "img"
DOC_IMG = ROOT / "docs" / "images"

HN = "/System/Library/Fonts/HelveticaNeue.ttc"
HG = "/System/Library/Fonts/Hiragino Sans GB.ttc"

LATIN = {"regular": (HN, 0), "medium": (HN, 10), "bold": (HN, 1)}
CJK = {"regular": (HG, 0), "bold": (HG, 2)}

LIGHT = {
    "ink": "#14130f", "muted": "#6b6862", "faint": "#9a968d", "accent": "#059669",
    "card": "#ffffff", "item": "#f5f3ee", "deep": "#14130f",
    "coreink": "#faf9f7", "coremuted": "#a29e95", "corechip": "#26241f",
    "coreline": "#3f3c35", "tint": "#ecf6f1", "tagbg": "#d8efe4",
    "plug": "#ffffff", "plugline": "#6b6862", "line": "#e3e0d8",
}
DARK = {
    "ink": "#f1efe9", "muted": "#a29e95", "faint": "#6f6b64", "accent": "#34d399",
    "card": "#1e1d1a", "item": "#262420", "deep": "#f1efe9",
    "coreink": "#14130f", "coremuted": "#57544d", "corechip": "#e6e3da",
    "coreline": "#cac5b9", "tint": "#1a2620", "tagbg": "#20382c",
    "plug": "#1e1d1a", "plugline": "#a29e95", "line": "#45433d",
}

# 标记：贝努利双纽线按法线偏移得到的环带，两瓣在中间交叠一次。
RIB_A, RIB_YS, RIB_W = 36.0, 1.62, 12.0
RIB_CX, RIB_CY = 64.0, 64.0
RIB_BOX_W = 72.0
RIB_BOX_H = 38.0


# --------------------------------------------------------------------------- 字体


@functools.lru_cache(maxsize=None)
def _faces(path: str, index: int):
    font = TTCollection(path, lazy=False).fonts[index]
    return font.getGlyphSet(), font["head"].unitsPerEm, font.getBestCmap(), font["hmtx"]


def _is_cjk(ch: str) -> bool:
    code = ord(ch)
    return (
        0x2E80 <= code <= 0x9FFF
        or 0xF900 <= code <= 0xFAFF
        or 0xFF00 <= code <= 0xFFEF
        or 0x3000 <= code <= 0x303F
    )


def text_path(content: str, size: float, weight: str = "regular", x: float = 0.0,
              baseline: float = 0.0, tracking: float = 0.0) -> tuple[str, float]:
    """把一段文字转成 path，返回 (路径 d, 宽度)。"""
    parts: list[str] = []
    cursor = x
    for ch in content:
        if ch == " ":
            cursor += size * 0.26 + tracking
            continue
        path, index = (CJK["bold" if weight == "bold" else "regular"]
                       if _is_cjk(ch) else LATIN[weight])
        glyphs, upm, cmap, hmtx = _faces(path, index)
        name = cmap.get(ord(ch))
        if name is None:
            continue
        scale = size / upm
        pen = SVGPathPen(glyphs)
        glyphs[name].draw(TransformPen(pen, Transform(scale, 0, 0, -scale, cursor, baseline)))
        parts.append(pen.getCommands())
        cursor += hmtx[name][0] * scale + tracking
    return " ".join(parts), cursor - x


# --------------------------------------------------------------------------- 图形


def loop_ribbon(samples: int = 360) -> str:
    def point(t: float) -> tuple[float, float]:
        cos, sin = math.cos(t), math.sin(t)
        d = 1 + sin * sin
        return RIB_CX + RIB_A * cos / d, RIB_CY + RIB_A * sin * cos / d * RIB_YS

    pts = [point(2 * math.pi * i / samples) for i in range(samples + 1)]
    normals = []
    for i in range(samples + 1):
        x0, y0 = pts[max(i - 1, 0)]
        x1, y1 = pts[min(i + 1, samples)]
        dx, dy = x1 - x0, y1 - y0
        length = math.hypot(dx, dy) or 1.0
        normals.append((-dy / length, dx / length))
    outer = [(pts[i][0] + normals[i][0] * RIB_W / 2,
              pts[i][1] + normals[i][1] * RIB_W / 2) for i in range(samples + 1)]
    inner = [(pts[i][0] - normals[i][0] * RIB_W / 2,
              pts[i][1] - normals[i][1] * RIB_W / 2) for i in range(samples + 1)]

    def ring(coords: list[tuple[float, float]]) -> str:
        return "M" + " L".join(f"{x:.2f} {y:.2f}" for x, y in coords)

    return (ring(outer) + " L" + ring(list(reversed(inner)))[1:] + " Z")


def mark_group(color: str, width: float, ox: float, oy: float) -> str:
    scale = width / RIB_BOX_W
    tx = ox + width / 2 - RIB_CX * scale
    ty = oy + (RIB_BOX_H * scale) / 2 - RIB_CY * scale
    return (f'<g transform="translate({tx:.2f} {ty:.2f}) scale({scale:.5f})">'
            f'<path d="{loop_ribbon()}" fill="{color}"/></g>')


def mark_height(width: float) -> float:
    return RIB_BOX_H * width / RIB_BOX_W


def stylesheet() -> str:
    fills = "".join(f".f-{k}{{fill:{v}}}" for k, v in LIGHT.items())
    strokes = "".join(f".s-{k}{{stroke:{v}}}" for k, v in LIGHT.items())
    dark = "".join(f".f-{k}{{fill:{v}}}" for k, v in DARK.items())
    dark += "".join(f".s-{k}{{stroke:{v}}}" for k, v in DARK.items())
    return (f"<style>{fills}{strokes}"
            f"@media (prefers-color-scheme:dark){{{dark}}}</style>")


def write(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")
    print(f"wrote {path.relative_to(ROOT)}")


def rasterize(svg: Path, png: Path, width: int, height: int | None = None) -> None:
    cmd = ["rsvg-convert", "-w", str(width)]
    if height:
        cmd += ["-h", str(height)]
    cmd += [str(svg), "-o", str(png)]
    subprocess.run(cmd, check=True)
    print(f"wrote {png.relative_to(ROOT)}")


# --------------------------------------------------------------------------- 资产


def build_marks() -> None:
    view_x = RIB_CX - RIB_BOX_W / 2 - 4
    view_y = RIB_CY - RIB_BOX_H / 2 - 4
    view = f"{view_x:.0f} {view_y:.0f} {RIB_BOX_W + 8:.0f} {RIB_BOX_H + 8:.0f}"
    ribbon = loop_ribbon()
    write(IMG / "museloop-mark.svg",
          f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{view}" role="img" aria-label="museloop">\n'
          f'<path d="{ribbon}" fill="{LIGHT["accent"]}"/>\n</svg>\n')
    write(IMG / "museloop-mark-dark.svg",
          f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{view}" role="img" aria-label="museloop">\n'
          f'<path d="{ribbon}" fill="{DARK["accent"]}"/>\n</svg>\n')
    scale = 104.0 / RIB_BOX_W
    tx, ty = 64 - RIB_CX * scale, 64 - RIB_CY * scale
    write(IMG / "favicon.svg",
          '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 128 128" role="img" aria-label="museloop">\n'
          f'<rect width="128" height="128" rx="30" fill="{LIGHT["deep"]}"/>\n'
          f'<g transform="translate({tx:.2f} {ty:.2f}) scale({scale:.5f})">'
          f'<path d="{ribbon}" fill="{LIGHT["coreink"]}"/></g>\n</svg>\n')


def build_lockup() -> None:
    for name, dark in (("museloop-lockup.svg", False), ("museloop-lockup-dark.svg", True)):
        mark_color = DARK["accent"] if dark else LIGHT["accent"]
        text_color = DARK["ink"] if dark else LIGHT["ink"]
        mark_w = 108.0
        mark_h = mark_height(mark_w)
        size = 96.0
        word, word_w = text_path("museloop", size, "bold", tracking=-2.6)
        cap = 0.717 * size
        height = int(mark_h + 40)
        baseline = (height - cap) / 2 + cap
        total_w = int(40 + mark_w + 30 + word_w + 40)
        write(IMG / name,
              f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {total_w} {height}" role="img" aria-label="museloop">\n'
              f'{mark_group(mark_color, mark_w, 40, (height - mark_h) / 2)}\n'
              f'<g transform="translate({40 + mark_w + 30} {baseline:.1f})">'
              f'<path d="{word}" fill="{text_color}"/></g>\n</svg>\n')


def build_social_card() -> None:
    width, height = 1280, 640
    word, _ = text_path("museloop", 104, "bold", tracking=-2.8)
    cap = 0.717 * 104
    mark_w = 150.0
    mark_h = mark_height(mark_w)
    tag, _ = text_path("本地优先的 Agent 控制面", 38, "regular", tracking=0.6)
    line1, _ = text_path("入口：Web 界面 · 命令行 · MCP", 21, "regular", tracking=0.3)
    line2, _ = text_path("执行：13 个命令行智能体，证据落进本地库，人只做判断和放行",
                         21, "regular", tracking=0.3)
    mark_y = 168.0
    baseline = mark_y + mark_h / 2 + cap / 2
    ghost = mark_group(LIGHT["deep"], 360, 830, 160).replace(
        f'fill="{LIGHT["deep"]}"', f'fill="{LIGHT["deep"]}" opacity="0.045"')
    write(IMG / "museloop-social-card.svg",
          f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">\n'
          f'<rect width="{width}" height="{height}" fill="{LIGHT["coreink"]}"/>\n'
          f'{ghost}\n'
          f'{mark_group(LIGHT["accent"], mark_w, 96, mark_y)}\n'
          f'<g transform="translate({96 + mark_w + 34} {baseline:.1f})"><path d="{word}" fill="{LIGHT["ink"]}"/></g>\n'
          f'<g transform="translate(96 {baseline + 62:.0f})"><path d="{tag}" fill="{LIGHT["muted"]}"/></g>\n'
          f'<path d="M96 {baseline + 104:.0f} H760" stroke="{LIGHT["line"]}" stroke-width="1"/>\n'
          f'<g transform="translate(96 {baseline + 148:.0f})"><path d="{line1}" fill="{LIGHT["faint"]}"/></g>\n'
          f'<g transform="translate(96 {baseline + 184:.0f})"><path d="{line2}" fill="{LIGHT["faint"]}"/></g>\n'
          f'</svg>\n')


def build_banner() -> None:
    width, height = 1280, 320
    parts: list[str] = [mark_group(LIGHT["accent"], 96, 80, 60)]
    word, _ = text_path("museloop", 56, "bold", tracking=-1.5)
    parts.append(f'<g class="f-ink" transform="translate({80 + 96 + 30} 105)"><path d="{word}"/></g>')
    for content, size, x, baseline, cls, tracking in (
        ("本地优先的 Agent 控制面", 24, 80, 158, "muted", 0.4),
        ("入口：Web 界面 · 命令行 · MCP", 15, 80, 232, "faint", 0.2),
        ("执行：13 个命令行智能体（Codex CLI、Claude Code、Kimi CLI 等）", 15, 80, 258, "faint", 0.2),
    ):
        path, _ = text_path(content, size, "regular", tracking=tracking)
        parts.append(f'<g class="f-{cls}" transform="translate({x} {baseline})"><path d="{path}"/></g>')
    parts.append('<path class="s-line" d="M80 192 H500" stroke-width="1" fill="none"/>')

    card_x, card_y, card_w, card_h = 636, 52, 564, 216
    parts.append(f'<rect class="f-card s-line" x="{card_x}" y="{card_y}" width="{card_w}" '
                 f'height="{card_h}" rx="16" stroke-width="1"/>')
    steps = ["任务", "派工", "终端里的智能体", "证据", "放行"]
    gap = 36.0
    widths = [text_path(step, 19, "medium", tracking=0.3)[1] for step in steps]
    total = sum(widths) + gap * (len(steps) - 1)
    x = card_x + (card_w - total) / 2
    chain_y = card_y + 76
    for index, step in enumerate(steps):
        path, w = text_path(step, 19, "medium", tracking=0.3)
        parts.append(f'<g class="f-ink" transform="translate({x:.1f} {chain_y})"><path d="{path}"/></g>')
        if index < len(steps) - 1:
            ax = x + w + 11
            parts.append(f'<path class="s-faint" d="M{ax:.1f} {chain_y - 6} H{ax + 12:.1f}" '
                         f'stroke-width="1.6" fill="none"/>')
            parts.append(f'<path class="f-faint" d="M{ax + 10:.1f} {chain_y - 9.5} '
                         f'L{ax + 14.5:.1f} {chain_y - 6} L{ax + 10:.1f} {chain_y - 2.5} Z"/>')
        x += w + gap
    start_x = card_x + (card_w - total) / 2
    end_x = start_x + total
    loop_y = card_y + 138
    parts.append(f'<path class="s-accent" d="M{end_x - 6:.1f} {chain_y + 14} V{loop_y} '
                 f'H{start_x + 8:.1f} V{chain_y + 16}" stroke-width="1.6" stroke-dasharray="5 4" fill="none"/>')
    parts.append(f'<path class="f-accent" d="M{start_x + 4:.1f} {chain_y + 22} '
                 f'L{start_x + 8:.1f} {chain_y + 13} L{start_x + 12:.1f} {chain_y + 22} Z"/>')
    label, label_w = text_path("放行后接着下一轮", 14, "regular", tracking=0.4)
    parts.append(f'<g class="f-accent" transform="translate({(start_x + end_x) / 2 - label_w / 2:.1f} '
                 f'{loop_y + 28})"><path d="{label}"/></g>')
    write(DOC_IMG / "museloop-banner.svg",
          f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" role="img" '
          f'aria-label="museloop：本地优先的 Agent 控制面">\n{stylesheet()}\n{"".join(parts)}\n</svg>\n')


def build_architecture() -> None:
    width, height = 1000, 680
    parts: list[str] = []

    def put(content: str, size: float, weight: str, x: float, baseline: float,
            cls: str, tracking: float = 0.0, anchor: str | None = None) -> float:
        path, w = text_path(content, size, weight, tracking=tracking)
        if anchor == "middle":
            x -= w / 2
        elif anchor == "end":
            x -= w
        parts.append(f'<g class="f-{cls}" transform="translate({x:.1f} {baseline:.1f})">'
                     f'<path d="{path}"/></g>')
        return w

    def rect(cls: str, x: float, y: float, w: float, h: float, rx: float, extra: str = "") -> None:
        parts.append(f'<rect class="{cls}" x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}"{extra}/>')

    def items(x: float, y: float, w: float, names: list[str], h: float = 36,
              gap: float = 10) -> None:
        for index, name in enumerate(names):
            yy = y + index * (h + gap)
            rect("f-item s-line", x, yy, w, h, 8, ' stroke-width="1"')
            put(name, 13.5, "regular", x + w / 2, yy + h / 2 + 5, "ink", 0.2, "middle")

    def dots(x: float, y: float, w: float) -> None:
        rect("f-item s-line", x, y, w, 32, 8, ' stroke-width="1" stroke-dasharray="4 4"')
        for offset in (-1, 0, 1):
            parts.append(f'<circle class="f-faint" cx="{x + w / 2 + offset * 12:.1f}" cy="{y + 16}" r="2.4"/>')

    def badge(cx: float, cy: float, number: int) -> None:
        parts.append(f'<circle class="f-accent" cx="{cx}" cy="{cy}" r="12"/>')
        put(str(number), 12.5, "bold", cx, cy + 4.5, "coreink", anchor="middle")

    parts.append('<path class="s-accent" d="M851 66 V30 H487 V63" stroke-width="1.8" '
                 'stroke-dasharray="6 4" fill="none"/>')
    rect("f-tint s-accent", 500, 15, 336, 30, 15, ' stroke-width="1.4"')
    put("闭环：证据回来 → 你放行 → 接着下一轮", 13, "bold", 668, 35, "accent", 0.3, "middle")

    rect("f-plug s-plugline", 22, 68, 178, 316, 14,
         ' stroke-width="1.3" stroke-dasharray="6 5"')
    put("任务来源", 17, "bold", 38, 100, "ink")
    put("任务从哪儿进来", 12.5, "regular", 38, 121, "muted")
    items(36, 140, 150, ["定时任务", "GitHub Issue", "MCP 调用", "手动派工"])
    dots(36, 330, 150)

    rect("f-deep s-accent", 250, 68, 450, 316, 22, ' stroke-width="2"')
    put("museloop 内核", 22, "bold", 272, 104, "coreink")
    put("本地 SQLite · 状态来自协议事件", 12, "regular", 678, 101, "coremuted", anchor="end")
    for index, (tag, desc) in enumerate([
        ("会话与状态", "会话、终端、任务与租约都记在本地库里"),
        ("证据与产出物", "产出物、结论、教训分开存，可回看"),
        ("审批与放行", "要人判断的事进同一张审批卡"),
        ("派工与终端", "按配置档案派给终端里的智能体"),
    ]):
        yy = 118 + index * 64
        rect("f-corechip s-coreline", 268, yy, 424, 54, 10, ' stroke-width="1"')
        rect("f-tagbg s-accent", 278, yy + 10, 96, 34, 7, ' stroke-width="1"')
        put(tag, 12.5, "bold", 326, yy + 32, "accent", anchor="middle")
        put(desc, 12, "regular", 388, yy + 32, "coremuted")

    rect("f-plug s-plugline", 770, 68, 208, 316, 14,
         ' stroke-width="1.3" stroke-dasharray="6 5"')
    put("执行环境", 17, "bold", 786, 100, "ink")
    put("终端里的命令行智能体", 12.5, "regular", 786, 121, "muted")
    items(784, 140, 180, ["Codex CLI", "Claude Code", "Kimi CLI", "Qwen CLI"])
    dots(784, 330, 180)

    parts.append('<path class="s-accent" d="M202 226 H246" stroke-width="2.1" fill="none"/>')
    badge(224, 203, 1)
    put("新任务", 12.5, "bold", 224, 246, "accent", anchor="middle")
    parts.append('<path class="s-accent" d="M704 186 H766" stroke-width="2.1" fill="none"/>')
    badge(735, 163, 2)
    put("派工", 12.5, "bold", 735, 206, "accent", anchor="middle")
    parts.append('<path class="s-accent" d="M766 262 H704" stroke-width="2.1" fill="none"/>')
    badge(735, 239, 3)
    put("交证据", 12.5, "bold", 735, 282, "accent", anchor="middle")

    parts.append('<path class="s-accent" d="M560 386 V448" stroke-width="2.1" fill="none"/>')
    badge(560, 417, 4)
    put("需要人判断时进审批卡", 13.5, "bold", 582, 422, "accent")
    rect("f-card s-line", 390, 452, 588, 92, 14, ' stroke-width="1.3"')
    put("统一审批卡", 17, "bold", 410, 480, "ink")
    put("谁要什么、动了哪些文件、为什么需要你", 12.5, "regular", 506, 480, "muted")
    for index, name in enumerate(["命令审批", "改文件审批", "权限审批", "Agent 提问"]):
        xx = 410 + index * 142
        rect("f-item s-line", xx, 494, 130, 36, 8, ' stroke-width="1"')
        put(name, 13.5, "regular", xx + 65, 517, "ink", 0.2, "middle")
    parts.append('<path class="s-accent" d="M388 498 H328" stroke-width="1.8" '
                 'stroke-dasharray="6 4" fill="none"/>')
    rect("f-tint s-accent", 172, 454, 152, 88, 26, ' stroke-width="2.4"')
    put("你", 20, "bold", 248, 494, "accent", anchor="middle")
    put("只做判断和放行", 13, "bold", 248, 518, "ink", anchor="middle")
    parts.append('<path class="s-accent" d="M248 452 V410 H400 V386" stroke-width="2.1" fill="none"/>')
    badge(324, 410, 5)
    put("放行后接着跑", 13.5, "bold", 230, 415, "accent", anchor="end")

    rect("f-card s-line", 22, 584, 956, 72, 14, ' stroke-width="1.3"')
    put("本地运行", 17, "bold", 40, 614, "ink")
    put("状态、证据、审批都在本机", 12.5, "regular", 130, 614, "muted")
    for index, (head, desc) in enumerate([
        ("状态", "本地 SQLite 一个库"),
        ("隔离", "一个任务一个 worktree"),
        ("证据", "产出物与结论落库"),
    ]):
        xx = 296 + index * 228
        rect("f-item s-line", xx, 602, 212, 36, 8, ' stroke-width="1"')
        w1 = put(head, 13.5, "bold", xx + 16, 625, "ink")
        put(desc, 12.5, "regular", xx + 16 + w1 + 10, 625, "muted")

    write(DOC_IMG / "museloop-architecture.svg",
          f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {width} {height}" role="img" '
          f'aria-label="museloop 架构图">\n{stylesheet()}\n{"".join(parts)}\n</svg>\n')


def build_pngs() -> None:
    rasterize(IMG / "museloop-lockup.svg", IMG / "museloop-lockup.png", 1800)
    rasterize(IMG / "museloop-lockup-dark.svg", IMG / "museloop-lockup-dark.png", 1800)
    rasterize(IMG / "museloop-social-card.svg", IMG / "museloop-social-card.png", 1280, 640)
    rasterize(DOC_IMG / "museloop-banner.svg", DOC_IMG / "museloop-banner.png", 1280)
    rasterize(DOC_IMG / "museloop-architecture.svg", DOC_IMG / "museloop-architecture.png", 1000)


def main() -> int:
    build_marks()
    build_lockup()
    build_social_card()
    build_banner()
    build_architecture()
    build_pngs()
    subprocess.run([sys.executable, str(ROOT / "scripts" / "build_favicon.py")], check=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
