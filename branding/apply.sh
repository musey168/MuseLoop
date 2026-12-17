#!/usr/bin/env bash
# MuseLoop 品牌化（亮色）+ 中文本地化 —— 只做两件事：换颜色、换语言。
#
# 原理：不改 CAO 源码、不改它的构建逻辑，只加两层覆盖：
#   1) museloop-light.css —— 颜色层：把 CAO 深色类名映射到 MuseLoop 亮色调色板
#   2) museloop-i18n.js   —— 语言层：运行时把界面文案换成中文
# 两个文件的源都在本目录，apply.sh 复制进 CAO 的 web_ui 目录。
# 跟上游：CAO 升级会替换整个 web_ui，重跑本脚本即可恢复；颜色层按新版构建产物重新生成。
set -euo pipefail

BRAND_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOL_ROOT="$(uv tool dir)/cli-agent-orchestrator"
WU="$(find "$TOOL_ROOT/lib" -maxdepth 4 -type d -name web_ui | head -1)"
APP_CSS="$(ls "$WU"/assets/index-*.css 2>/dev/null | head -1)"

[[ -z "$WU" || -z "$APP_CSS" ]] && { echo "找不到 CAO 的 web_ui / 打包 CSS，先装 CAO" >&2; exit 1; }
echo "==> CAO Web UI: $WU"

# ── 1. 生成颜色层（逐条扫描 CAO 打包 CSS 的选择器，按真实存在的规则覆盖）──
python3 - "$APP_CSS" "$BRAND_DIR/museloop-light.css" <<'PY'
import re, sys
src, dst = sys.argv[1], sys.argv[2]
css = open(src, encoding="utf-8", errors="ignore").read()

# MuseLoop 亮色设计令牌（:root[data-theme="light"]）
CANVAS = "oklch(0.985 0.002 85)"   # 页面底色
CARD   = "oklch(1 0 0)"            # 卡片
SUBTLE = "oklch(0.968 0.002 80)"   # 次级面
MUTED  = "oklch(0.945 0.002 80)"   # 弱化面
FG = {100: "oklch(0.180 0.002 70)", 200: "oklch(0.250 0.002 70)",
      300: "oklch(0.330 0.002 70)", 400: "oklch(0.430 0.003 70)",
      500: "oklch(0.520 0.003 70)", 600: "oklch(0.610 0.003 70)"}
BG = {300: "oklch(0.845 0.002 80)", 500: "oklch(0.905 0.002 80)",
      600: "oklch(0.930 0.002 80)", 700: MUTED, 800: SUBTLE,
      900: CARD, 950: CANVAS}
BORDER = {500: 11, 600: 10, 700: 9, 800: 8}   # 黑色不透明度百分比
BRAND, BRAND_TXT = "#338ad3", "#2f6da4"
# 浅色号在白底上看不清 → 压深一档
STATUS = ("red", "emerald", "amber", "orange", "yellow", "cyan", "sky",
          "violet", "purple", "indigo", "teal", "rose", "lime", "fuchsia")
# 彩色实底上的白字保持白色
ON_COLOR = ("bg-emerald-600", "bg-emerald-500", "bg-red-600", "bg-red-500",
            "bg-blue-600", "bg-blue-500", "bg-blue-700", "bg-amber-600",
            "bg-amber-500")

def with_alpha(color, pct):
    return f"color-mix(in oklab, {color} {pct}%, transparent)"

def rule_for(sel):
    """按选择器里出现的类名决定覆盖哪个属性；无匹配返回 None。"""
    # 任意值深色背景 / 文字
    m = re.search(r"\\\[\\#([0-9a-fA-F]{6})\\\]", sel)
    if m and re.search(r"(?:^|[\\:.])(?:bg|background)", sel):
        return "background-color", (CANVAS if m.group(1).lower() == "0f0f14" else CARD)
    if m and re.search(r"(?:^|[\\:.])(?:text|color)", sel):
        return "color", FG[200]
    # gray 色阶（支持 /NN 透明度变体与 hover: 等前缀）
    m = re.search(r"(?:^|[\\:.])(bg|text|border|divide)-gray-(\d{3})(?:\\?\/(\d+))?", sel)
    if m:
        kind, shade, alpha = m.group(1), int(m.group(2)), m.group(3)
        if kind == "bg":
            c = BG.get(shade, CARD)
            return "background-color", (with_alpha(c, int(alpha)) if alpha else c)
        if kind == "text":
            return "color", FG.get(shade, FG[400])
        a = BORDER.get(shade, 9) * (int(alpha) / 100 if alpha else 1)
        return "border-color", f"oklch(0 0 0 / {round(a, 1)}%)"
    # 品牌蓝
    m = re.search(r"(?:^|[\\:.])(bg|text|border)-blue-(\d{3})", sel)
    if m:
        kind, shade = m.group(1), int(m.group(2))
        if kind == "bg":
            return "background-color", {500: BRAND, 600: BRAND_TXT}.get(shade, "oklch(0.94 0.02 240)")
        if kind == "text":
            return "color", BRAND_TXT
        return "border-color", "oklch(0.86 0.03 240)"
    # 白字：亮底上变深；彩色实底上保持白色
    if re.search(r"(?:^|[\\:.])(text-white|\\\[color\\:white\\\])", sel):
        if any(re.search(r"(?:^|[\\:.])" + re.escape(c) + r"(?:[\\:.\[]|$)", sel) for c in ON_COLOR):
            return "color", "#fff"
        return "color", FG[100]
    # 状态色浅色号压深
    m = re.search(r"(?:^|[\\:.])(text)-(" + "|".join(STATUS) + r")-([23]\d{2})", sel)
    if m:
        return "color", f"var(--color-{m.group(2)}-600)"
    return None

selectors = []
for m in re.finditer(r"([^{}]+)\{([^{}]*)\}", css):
    for part in m.group(1).split(","):
        sel = part.strip()
        # divide-* 编译成 :where(.divide-x>:not(:last-child))，零优先级，
        # 必须按子选择器覆盖，否则分隔线保持深色
        if re.search(r"divide-", sel) and ":not(:last-child)" not in sel:
            sel = f":where({sel}>:not(:last-child))"
        if sel.startswith((".", ":")) and rule_for(sel) and sel not in selectors:
            selectors.append(sel)

# 渐变停靠色：Tailwind 把 from-/to-/via- 编译成 --tw-gradient-* 的硬编码深色十六进制，
# 类名里没有颜色信息，按声明里的色值判断是否需要提亮。
def is_dark(hexv):
    h = hexv.lstrip("#")[:6]
    r, g, b = (int(h[i:i+2], 16) / 255 for i in (0, 2, 4))
    return (0.2126 * r + 0.7152 * g + 0.0722 * b) < 0.5

gradient = {}
for m in re.finditer(r"([^{}]+)\{([^{}]*)\}", css):
    decls = m.group(2)
    for var in ("--tw-gradient-from", "--tw-gradient-to", "--tw-gradient-via"):
        vm = re.search(re.escape(var) + r"\s*:\s*#([0-9a-fA-F]{6,8})", decls)
        if not vm or not is_dark(vm.group(1)):
            continue
        for part in m.group(1).split(","):
            sel = part.strip()
            if not sel.startswith("."):
                continue
            if re.search(r"from-", sel):
                val = f"color-mix(in oklab, {SUBTLE} 80%, transparent)"
            elif re.search(r"to-", sel):
                val = f"color-mix(in oklab, {CARD} 80%, transparent)"
            else:
                val = SUBTLE
            gradient.setdefault(sel, []).append(f"{var}: {val}")

# :root 变量块：Tailwind 里 divide/ring/shadow 等通过 var(--color-gray-*) 取色，
# 统一改成亮色后这些用法一并生效
# 整体反转灰阶（暗色主题里高号=深底、低号=浅字；亮色主题正好相反），
# 这样所有走 var(--color-gray-*) 的用法（divide / ring / shadow 等）一并变成亮色
RAMP = {50: 0.180, 100: 0.250, 200: 0.330, 300: 0.430, 400: 0.520,
        500: 0.610, 600: 0.730, 700: 0.845, 800: 0.930, 900: 0.968, 950: 0.985}
root_vars = [f"  --color-gray-{shade}: oklch({l} 0.002 80);"
             for shade, l in RAMP.items()]

rules = [":root {\n" + "\n".join(root_vars) + "\n}"]
for sel in selectors:
    prop, val = rule_for(sel)
    rules.append(f"{sel} {{ {prop}: {val} !important; }}")
for sel, decls in gradient.items():
    rules.append(f"{sel} {{ {'; '.join(decls)} !important; }}")

header = """/* MuseLoop 亮色主题层 —— 由 apply.sh 按 CAO 当前构建产物自动生成，请勿手改
 * 调色板取自 MuseLoop 亮色设计令牌（:root[data-theme="light"]）
 * 只覆盖颜色，不改变任何结构与行为；CAO 升级后重跑 apply.sh 即可。
 */
"""
open(dst, "w", encoding="utf-8").write(header + "\n".join(rules) + "\n")
print(f"    生成颜色规则 {len(rules)} 条 -> {dst}")
PY

# ── 2. 复制颜色层与语言层 ──
cp "$BRAND_DIR/museloop-light.css" "$WU/museloop-light.css"
cp "$BRAND_DIR/museloop-i18n.js"   "$WU/museloop-i18n.js"
echo "==> 已注入 museloop-light.css / museloop-i18n.js"

# ── 3. 品牌图标 ──
[[ -f "$BRAND_DIR/museloop-logo.svg" ]] && cp "$BRAND_DIR/museloop-logo.svg" "$WU/favicon.svg"

# ── 4. 改写 index.html（幂等；原始文件备份为 index.html.orig）──
[[ -f "$WU/index.html.orig" ]] || cp "$WU/index.html" "$WU/index.html.orig"
python3 - "$WU/index.html" <<'PY'
import re, sys, time
p = sys.argv[1]; s = open(p, encoding="utf-8").read()
v = str(int(time.time()))          # 版本戳：改完立即生效，不必手动清浏览器缓存
s = s.replace('<html lang="en">', '<html lang="zh-CN">')
s = re.sub(r"<title>.*?</title>", "<title>MuseLoop</title>", s)
# 清掉旧版本残留
s = re.sub(r'\s*<link rel="stylesheet" href="/museloop-(?:theme|warm-override)\.css(?:\?v=\d+)?">', "", s)
s = re.sub(r'\s*<link rel="stylesheet" href="/museloop-light\.css(?:\?v=\d+)?">', "", s)
s = re.sub(r'\s*<script src="/museloop-i18n\.js(?:\?v=\d+)?"></script>', "", s)
s = s.replace("</head>", f'    <link rel="stylesheet" href="/museloop-light.css?v={v}">\n  </head>')
s = s.replace("</body>", f'    <script src="/museloop-i18n.js?v={v}"></script>\n  </body>')
open(p, "w", encoding="utf-8").write(s)
PY
echo "==> index.html 已更新（标题 MuseLoop / lang zh-CN）"

# ── 5. 重启服务 ──
if pgrep -f "cli-agent-orchestrator/bin/python" >/dev/null 2>&1; then
  pkill -f "cli-agent-orchestrator/bin/python" || true; sleep 2
  mkdir -p "$BRAND_DIR/../logs"
  nohup cao-server > "$BRAND_DIR/../logs/cao-server.log" 2>&1 &
  echo "==> cao-server 已重启"
else
  echo "==> cao-server 未运行，请手动执行 cao-server"
fi
sleep 4
curl -sf http://localhost:9889/health >/dev/null && echo "==> health OK" || echo "==> 服务未就绪"
echo "==> 打开 http://localhost:9889（首次请硬刷新 ⌘⇧R 清缓存）"
